package com.chatgen.backend.config;

import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Primary;

import javax.sql.DataSource;
import java.net.URI;
import java.net.URISyntaxException;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

@Configuration
public class DataSourceConfig {

    public static final String DEFAULT_PROJECT_REF = "vtxwvilrvtiklqmnbenh";
    public static final String DEFAULT_POOLER_HOST = "aws-0-ap-northeast-1.pooler.supabase.com";

    private static final Pattern DIRECT_SUPABASE_PATTERN =
            Pattern.compile("^db\\.([a-zA-Z0-9_-]+)\\.supabase\\.co$", Pattern.CASE_INSENSITIVE);

    @Value("${spring.datasource.url:}")
    private String dbUrl;

    @Value("${DATABASE_URL:}")
    private String databaseUrl;

    @Value("${SUPABASE_DB_URL:}")
    private String supabaseDbUrl;

    @Value("${spring.datasource.username:}")
    private String dbUser;

    @Value("${spring.datasource.password:}")
    private String dbPassword;

    @Value("${DB_HOST:}")
    private String dbHost;

    @Value("${DB_PORT:5432}")
    private String dbPort = "5432";

    @Value("${DB_NAME:postgres}")
    private String dbName = "postgres";

    @Value("${DB_USER:}")
    private String envDbUser;

    @Value("${DB_PASSWORD:}")
    private String envDbPassword;

    @Value("${SUPABASE_POOLER_HOST:}")
    private String supabasePoolerHost;

    @Value("${SUPABASE_PROJECT_REF:}")
    private String supabaseProjectRef;

    @Value("${spring.datasource.driver-class-name:org.postgresql.Driver}")
    private String driverClassName = "org.postgresql.Driver";

    public static class ResolvedDataSourceConfig {
        public final String jdbcUrl;
        public final String username;
        public final String password;

        public ResolvedDataSourceConfig(String jdbcUrl, String username, String password) {
            this.jdbcUrl = jdbcUrl;
            this.username = username;
            this.password = password;
        }
    }

    public ResolvedDataSourceConfig resolveConfig() {
        String rawUrl = firstNonBlank(dbUrl, databaseUrl, supabaseDbUrl);
        String finalUser = firstNonBlank(dbUser, envDbUser);
        String finalPassword = firstNonBlankAllowEmpty(dbPassword, envDbPassword);
        String detectedProjectRef = null;

        // 1. Construct JDBC URL from individual DB_* properties only when no URL was provided
        if (rawUrl == null) {
            if (isBlank(dbHost)) {
                throw new IllegalStateException(
                        "No database configuration found. Set DATABASE_URL, spring.datasource.url, or DB_HOST."
                );
            }
            String port = !isBlank(dbPort) ? dbPort.trim() : "5432";
            String name = !isBlank(dbName) ? dbName.trim() : "postgres";
            rawUrl = "jdbc:postgresql://" + dbHost.trim() + ":" + port + "/" + name;
        }

        String finalJdbcUrl = rawUrl.trim();

        // 2. Normalize postgres:// or postgresql:// URI and extract embedded credentials
        if (finalJdbcUrl.startsWith("postgres://")
                || (finalJdbcUrl.startsWith("postgresql://") && !finalJdbcUrl.startsWith("jdbc:"))) {
            ParsedUri parsed = parsePostgresUri(finalJdbcUrl);
            finalJdbcUrl = parsed.jdbcUrl;
            if (!isBlank(parsed.username)) {
                finalUser = parsed.username;
            }
            if (parsed.password != null) {
                finalPassword = parsed.password;
            }
        } else if (finalJdbcUrl.startsWith("jdbc:postgresql://") && hasEmbeddedCredentials(finalJdbcUrl)) {
            // 3. Extract credentials if embedded inside jdbc:postgresql://user:pass@host:port/db
            ParsedUri parsed = parsePostgresUri(finalJdbcUrl.substring("jdbc:".length()));
            finalJdbcUrl = parsed.jdbcUrl;
            if (!isBlank(parsed.username)) {
                finalUser = parsed.username;
            }
            if (parsed.password != null) {
                finalPassword = parsed.password;
            }
        }

        // 3b. Respect user/password query parameters in JDBC URLs so fallback defaults do not overwrite them
        if (finalJdbcUrl.startsWith("jdbc:postgresql://") && finalJdbcUrl.contains("?")) {
            String queryUser = extractQueryParam(finalJdbcUrl, "user");
            String queryPassword = extractQueryParam(finalJdbcUrl, "password");
            if (!isBlank(queryUser)) {
                finalUser = queryUser;
            }
            if (queryPassword != null) {
                finalPassword = queryPassword;
            }
        }

        String host = extractHost(finalJdbcUrl);

        // 4. Supabase-specific IPv4 pooler handling (strictly scoped to Supabase hosts only)
        if (!isBlank(host)) {
            Matcher directMatcher = DIRECT_SUPABASE_PATTERN.matcher(host);
            if (directMatcher.matches()) {
                detectedProjectRef = directMatcher.group(1);
                String targetPoolerHost = !isBlank(supabasePoolerHost)
                        ? supabasePoolerHost.trim()
                        : (DEFAULT_PROJECT_REF.equalsIgnoreCase(detectedProjectRef) ? DEFAULT_POOLER_HOST : null);

                if (targetPoolerHost != null) {
                    System.out.println(">>> [SUPABASE IPV4 ADAPTER] Translating direct Supabase host '" + host
                            + "' to IPv4-compatible pooler: " + targetPoolerHost);
                    finalJdbcUrl = replaceHost(finalJdbcUrl, host, targetPoolerHost);
                    host = targetPoolerHost;
                }
            }
        }

        // 5. Supavisor pooler tenant suffix ONLY for Supabase pooler hosts (*.pooler.supabase.com)
        if (!isBlank(host) && host.toLowerCase(Locale.ROOT).endsWith(".pooler.supabase.com")) {
            String projectRef = firstNonBlank(detectedProjectRef, supabaseProjectRef);
            if (projectRef == null && DEFAULT_POOLER_HOST.equalsIgnoreCase(host)) {
                projectRef = DEFAULT_PROJECT_REF;
            }
            if (projectRef != null) {
                if (isBlank(finalUser) || "postgres".equalsIgnoreCase(finalUser)) {
                    System.out.println(">>> [SUPABASE POOLER] Updating bare username to 'postgres." + projectRef + "' for Supabase pooler routing");
                    finalUser = "postgres." + projectRef;
                } else if (!finalUser.contains(".")) {
                    System.out.println(">>> [SUPABASE POOLER] Appending Supabase project reference to pooler username");
                    finalUser = finalUser + "." + projectRef;
                }
            }
        }

        // 6. Ensure sslmode=require for cloud PostgreSQL hosts (never force SSL on localhost)
        if (!isLocalHost(host) && !finalJdbcUrl.contains("sslmode=")) {
            finalJdbcUrl += (finalJdbcUrl.contains("?") ? "&" : "?") + "sslmode=require";
        }

        return new ResolvedDataSourceConfig(finalJdbcUrl, finalUser, finalPassword);
    }

    @Bean
    @Primary
    public DataSource dataSource() {
        HikariConfig config = new HikariConfig();

        ResolvedDataSourceConfig resolved = resolveConfig();

        config.setJdbcUrl(resolved.jdbcUrl);
        if (!isBlank(resolved.username)) {
            config.setUsername(resolved.username);
        }
        if (resolved.password != null) {
            config.setPassword(resolved.password);
        }
        config.setDriverClassName(!isBlank(driverClassName) ? driverClassName : "org.postgresql.Driver");

        // Hikari pool tuning suitable for Neon (including cold-start wakeups), Supabase, and local PostgreSQL
        config.setMaximumPoolSize(15);
        config.setMinimumIdle(3);
        config.setIdleTimeout(300000);
        config.setMaxLifetime(1200000);
        config.setConnectionTimeout(30000);

        String host = extractHost(resolved.jdbcUrl);
        String provider = detectProviderLabel(host);
        System.out.println(">>> [DATABASE] Connecting to " + provider + ": " + sanitizeJdbcUrl(resolved.jdbcUrl)
                + " (User: " + (resolved.username != null ? resolved.username : "<none>") + ")");

        return new HikariDataSource(config);
    }

    private static class ParsedUri {
        final String jdbcUrl;
        final String username;
        final String password;

        ParsedUri(String jdbcUrl, String username, String password) {
            this.jdbcUrl = jdbcUrl;
            this.username = username;
            this.password = password;
        }
    }

    private ParsedUri parsePostgresUri(String rawPostgresUri) {
        String withoutScheme;
        if (rawPostgresUri.startsWith("postgres://")) {
            withoutScheme = rawPostgresUri.substring("postgres://".length());
        } else if (rawPostgresUri.startsWith("postgresql://")) {
            withoutScheme = rawPostgresUri.substring("postgresql://".length());
        } else {
            return new ParsedUri(rawPostgresUri, null, null);
        }

        try {
            URI uri = new URI("http://" + withoutScheme);
            if (!isBlank(uri.getHost())) {
                String host = uri.getHost();
                int port = uri.getPort() == -1 ? 5432 : uri.getPort();
                String path = (uri.getRawPath() != null && !uri.getRawPath().isEmpty() && !"/".equals(uri.getRawPath()))
                        ? uri.getRawPath()
                        : "/postgres";
                String query = uri.getRawQuery();

                StringBuilder jdbc = new StringBuilder("jdbc:postgresql://")
                        .append(host).append(":").append(port).append(path);
                if (!isBlank(query)) {
                    jdbc.append("?").append(query);
                }

                String user = null;
                String pass = null;
                if (uri.getUserInfo() != null) {
                    String[] userParts = uri.getUserInfo().split(":", 2);
                    if (userParts.length > 0 && !isBlank(userParts[0])) {
                        user = userParts[0];
                    }
                    if (userParts.length > 1) {
                        pass = userParts[1];
                    }
                }
                return new ParsedUri(jdbc.toString(), user, pass);
            }
        } catch (URISyntaxException ignored) {
            // Fall through to manual authority parsing (handles unencoded special characters in passwords)
        }

        int slashIdx = withoutScheme.indexOf('/');
        int queryIdx = withoutScheme.indexOf('?');
        int pathStart = -1;
        if (slashIdx >= 0 && queryIdx >= 0) {
            pathStart = Math.min(slashIdx, queryIdx);
        } else {
            pathStart = Math.max(slashIdx, queryIdx);
        }

        String authority = pathStart >= 0 ? withoutScheme.substring(0, pathStart) : withoutScheme;
        String suffix = pathStart >= 0 ? withoutScheme.substring(pathStart) : "/postgres";
        if (suffix.startsWith("?") || suffix.equals("/")) {
            suffix = "/postgres" + (suffix.startsWith("?") ? suffix : "");
        }

        String user = null;
        String pass = null;
        String hostPort = authority;
        int atIdx = authority.lastIndexOf('@');
        if (atIdx >= 0) {
            String userInfo = authority.substring(0, atIdx);
            hostPort = authority.substring(atIdx + 1);
            String[] userParts = userInfo.split(":", 2);
            if (userParts.length > 0 && !isBlank(userParts[0])) {
                user = userParts[0];
            }
            if (userParts.length > 1) {
                pass = userParts[1];
            }
        }

        if (!hostPort.contains(":")) {
            hostPort = hostPort + ":5432";
        }
        return new ParsedUri("jdbc:postgresql://" + hostPort + suffix, user, pass);
    }

    private static boolean hasEmbeddedCredentials(String jdbcUrl) {
        if (!jdbcUrl.startsWith("jdbc:postgresql://")) {
            return false;
        }
        String rest = jdbcUrl.substring("jdbc:postgresql://".length());
        int slashIdx = rest.indexOf('/');
        int queryIdx = rest.indexOf('?');
        int endIdx = rest.length();
        if (slashIdx >= 0) endIdx = Math.min(endIdx, slashIdx);
        if (queryIdx >= 0) endIdx = Math.min(endIdx, queryIdx);
        return rest.substring(0, endIdx).contains("@");
    }

    private static String extractHost(String jdbcUrl) {
        if (isBlank(jdbcUrl) || !jdbcUrl.startsWith("jdbc:postgresql://")) {
            return null;
        }
        String rest = jdbcUrl.substring("jdbc:postgresql://".length());
        int slashIdx = rest.indexOf('/');
        int queryIdx = rest.indexOf('?');
        int endIdx = rest.length();
        if (slashIdx >= 0) endIdx = Math.min(endIdx, slashIdx);
        if (queryIdx >= 0) endIdx = Math.min(endIdx, queryIdx);
        String authority = rest.substring(0, endIdx);
        int atIdx = authority.lastIndexOf('@');
        if (atIdx >= 0) {
            authority = authority.substring(atIdx + 1);
        }
        if (authority.startsWith("[")) {
            int closeBracket = authority.indexOf(']');
            return closeBracket >= 0 ? authority.substring(0, closeBracket + 1) : authority;
        }
        int colonIdx = authority.indexOf(':');
        return colonIdx >= 0 ? authority.substring(0, colonIdx) : authority;
    }

    private static String replaceHost(String jdbcUrl, String oldHost, String newHost) {
        int prefixLen = "jdbc:postgresql://".length();
        int idx = jdbcUrl.indexOf(oldHost, prefixLen);
        if (idx < 0) {
            return jdbcUrl;
        }
        return jdbcUrl.substring(0, idx) + newHost + jdbcUrl.substring(idx + oldHost.length());
    }

    private static boolean isLocalHost(String host) {
        if (isBlank(host)) {
            return false;
        }
        return "localhost".equalsIgnoreCase(host)
                || "127.0.0.1".equals(host)
                || "::1".equals(host)
                || "[::1]".equals(host);
    }

    private static String detectProviderLabel(String host) {
        if (isBlank(host)) {
            return "PostgreSQL";
        }
        String lower = host.toLowerCase(Locale.ROOT);
        if (lower.endsWith(".neon.tech") || lower.contains("neon.tech")) {
            return "Neon PostgreSQL";
        }
        if (lower.endsWith(".supabase.co") || lower.endsWith(".supabase.com")) {
            return "Supabase PostgreSQL";
        }
        if (isLocalHost(host)) {
            return "Local PostgreSQL";
        }
        return "PostgreSQL";
    }

    private static String extractQueryParam(String jdbcUrl, String key) {
        int qIdx = jdbcUrl.indexOf('?');
        if (qIdx < 0 || qIdx == jdbcUrl.length() - 1) {
            return null;
        }
        String query = jdbcUrl.substring(qIdx + 1);
        for (String pair : query.split("&")) {
            int eqIdx = pair.indexOf('=');
            if (eqIdx > 0) {
                String paramName = pair.substring(0, eqIdx);
                if (key.equalsIgnoreCase(paramName)) {
                    return pair.substring(eqIdx + 1);
                }
            }
        }
        return null;
    }

    private static String sanitizeJdbcUrl(String jdbcUrl) {
        if (jdbcUrl == null) {
            return "";
        }
        return jdbcUrl
                .replaceAll(":[^/@]+@", ":***@")
                .replaceAll("(?i)([?&]password=)[^&]+", "$1***");
    }

    private static String firstNonBlank(String... values) {
        if (values == null) {
            return null;
        }
        for (String v : values) {
            if (!isBlank(v)) {
                return v.trim();
            }
        }
        return null;
    }

    private static String firstNonBlankAllowEmpty(String primary, String fallback) {
        if (primary != null && !primary.isEmpty()) {
            return primary;
        }
        return fallback;
    }

    private static boolean isBlank(String s) {
        return s == null || s.trim().isEmpty();
    }
}
