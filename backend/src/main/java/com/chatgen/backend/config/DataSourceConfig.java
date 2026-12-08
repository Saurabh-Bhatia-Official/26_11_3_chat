package com.chatgen.backend.config;

import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Primary;

import javax.sql.DataSource;
import java.net.URI;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

@Configuration
public class DataSourceConfig {

    private static final Logger log = LoggerFactory.getLogger(DataSourceConfig.class);

    public static final String DEFAULT_PROJECT_REF = "vtxwvilrvtiklqmnbenh";
    public static final String DEFAULT_POOLER_HOST = "aws-0-ap-northeast-1.pooler.supabase.com";

    private static final Pattern DIRECT_SUPABASE_PATTERN =
            Pattern.compile("db\\.([a-zA-Z0-9_-]+)\\.supabase\\.co", Pattern.CASE_INSENSITIVE);

    @Value("${SUPABASE_DB_URL:${DATABASE_URL:${spring.datasource.url:}}}")
    private String dbUrl;

    @Value("${spring.datasource.username:${DB_USER:}}")
    private String dbUser;

    @Value("${spring.datasource.password:${DB_PASSWORD:}}")
    private String dbPassword;

    @Value("${DB_HOST:}")
    private String dbHost;

    @Value("${DB_PORT:5432}")
    private String dbPort;

    @Value("${DB_NAME:postgres}")
    private String dbName;

    @Value("${spring.datasource.driver-class-name:org.postgresql.Driver}")
    private String driverClassName;

    @Value("${spring.datasource.hikari.maximum-pool-size:10}")
    private int maximumPoolSize;

    @Value("${spring.datasource.hikari.minimum-idle:2}")
    private int minimumIdle;

    @Value("${spring.datasource.hikari.connection-timeout:15000}")
    private long connectionTimeout;

    @Value("${spring.datasource.hikari.idle-timeout:180000}")
    private long idleTimeout;

    @Value("${spring.datasource.hikari.max-lifetime:300000}")
    private long maxLifetime;

    @Value("${spring.datasource.hikari.keepalive-time:60000}")
    private long keepaliveTime;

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
        String finalJdbcUrl = (dbUrl != null && !dbUrl.isBlank()) ? dbUrl.trim() : null;
        String finalUser = (dbUser != null && !dbUser.isBlank()) ? dbUser.trim() : "";
        String finalPassword = dbPassword != null ? dbPassword : "";
        String detectedProjectRef = extractTenantFromUsername(finalUser);

        // Support H2 in-memory URLs cleanly for isolated unit/integration tests
        if (finalJdbcUrl != null && finalJdbcUrl.startsWith("jdbc:h2:")) {
            return new ResolvedDataSourceConfig(
                    finalJdbcUrl,
                    finalUser.isBlank() ? "sa" : finalUser,
                    finalPassword
            );
        }

        // 1. Extract credentials if embedded in a raw postgres:// or postgresql:// URI
        if (finalJdbcUrl != null && (finalJdbcUrl.startsWith("postgres://")
                || (finalJdbcUrl.startsWith("postgresql://") && !finalJdbcUrl.startsWith("jdbc:")))) {
            try {
                String uriString = finalJdbcUrl.startsWith("postgres://")
                        ? finalJdbcUrl.replaceFirst("postgres://", "http://")
                        : finalJdbcUrl.replaceFirst("postgresql://", "http://");
                URI uri = new URI(uriString);
                String host = uri.getHost();
                int port = uri.getPort() == -1 ? 5432 : uri.getPort();
                String path = (uri.getPath() != null && !uri.getPath().isEmpty()) ? uri.getPath() : "/postgres";
                String query = uri.getQuery();

                finalJdbcUrl = "jdbc:postgresql://" + host + ":" + port + path;
                if (query != null && !query.isEmpty()) {
                    finalJdbcUrl += "?" + query;
                }

                if (uri.getUserInfo() != null) {
                    String[] userParts = uri.getUserInfo().split(":", 2);
                    if (userParts.length > 0 && !userParts[0].isBlank()) {
                        finalUser = userParts[0];
                        String fromUser = extractTenantFromUsername(finalUser);
                        if (fromUser != null) detectedProjectRef = fromUser;
                    }
                    if (userParts.length > 1) {
                        finalPassword = userParts[1];
                    }
                }
            } catch (Exception e) {
                log.warn("Could not parse raw PostgreSQL URL; falling back to host/port properties");
            }
        }

        // 2. Extract credentials if embedded inside jdbc:postgresql://user:pass@host:port/db
        if (finalJdbcUrl != null && finalJdbcUrl.startsWith("jdbc:postgresql://") && finalJdbcUrl.contains("@")) {
            try {
                String withoutPrefix = finalJdbcUrl.substring("jdbc:postgresql://".length());
                int atIndex = withoutPrefix.indexOf('@');
                if (atIndex > 0) {
                    String userPass = withoutPrefix.substring(0, atIndex);
                    String rest = withoutPrefix.substring(atIndex + 1);
                    String[] userParts = userPass.split(":", 2);
                    if (userParts.length > 0 && !userParts[0].isBlank()) {
                        finalUser = userParts[0];
                        String fromUser = extractTenantFromUsername(finalUser);
                        if (fromUser != null) detectedProjectRef = fromUser;
                    }
                    if (userParts.length > 1) {
                        finalPassword = userParts[1];
                    }
                    finalJdbcUrl = "jdbc:postgresql://" + rest;
                }
            } catch (Exception e) {
                log.warn("Could not extract embedded credentials from JDBC URL");
            }
        }

        // 3. Detect project reference from direct Supabase host and translate IPv6 host to IPv4 pooler
        if (finalJdbcUrl != null) {
            Matcher matcher = DIRECT_SUPABASE_PATTERN.matcher(finalJdbcUrl);
            if (matcher.find()) {
                detectedProjectRef = matcher.group(1);
                String targetPooler = (dbHost != null && !dbHost.isBlank() && dbHost.contains("pooler.supabase.com"))
                        ? dbHost.trim()
                        : DEFAULT_POOLER_HOST;
                log.info("Translating direct Supabase host to IPv4-compatible pooler: {}", targetPooler);
                finalJdbcUrl = matcher.replaceAll(targetPooler);
            }
        }

        // 4. Construct URL from DB_HOST / DB_PORT / DB_NAME if URL is missing
        if (finalJdbcUrl == null || finalJdbcUrl.isBlank()) {
            String host = (dbHost != null && !dbHost.isBlank()) ? dbHost.trim() : DEFAULT_POOLER_HOST;
            String port = (dbPort != null && !dbPort.isBlank()) ? dbPort.trim() : "5432";
            String database = (dbName != null && !dbName.isBlank()) ? dbName.trim() : "postgres";
            finalJdbcUrl = "jdbc:postgresql://" + host + ":" + port + "/" + database + "?sslmode=require";
        }

        // 5. Enforce Supavisor tenant identifier suffix for pooler routing
        if (finalJdbcUrl.contains("pooler.supabase.com")) {
            String projectRef = (detectedProjectRef != null && !detectedProjectRef.isBlank())
                    ? detectedProjectRef
                    : DEFAULT_PROJECT_REF;
            if (finalUser.isBlank() || finalUser.equalsIgnoreCase("postgres")) {
                finalUser = "postgres." + projectRef;
            } else if (!finalUser.contains(".")) {
                finalUser = finalUser + "." + projectRef;
            }
        } else if (finalUser.isBlank()) {
            finalUser = "postgres";
        }

        // 6. Ensure sslmode=require for non-local cloud PostgreSQL
        if (!finalJdbcUrl.contains("localhost") && !finalJdbcUrl.contains("127.0.0.1") && !finalJdbcUrl.contains("sslmode=")) {
            finalJdbcUrl += (finalJdbcUrl.contains("?") ? "&" : "?") + "sslmode=require";
        }

        // 7. Disable server-side prepared statements automatically when using Supavisor transaction pooler (port 6543)
        if (finalJdbcUrl.contains(":6543/") && !finalJdbcUrl.contains("prepareThreshold=")) {
            finalJdbcUrl += (finalJdbcUrl.contains("?") ? "&" : "?") + "prepareThreshold=0";
        }

        return new ResolvedDataSourceConfig(finalJdbcUrl, finalUser, finalPassword);
    }

    private String extractTenantFromUsername(String username) {
        if (username == null || !username.contains(".")) return null;
        int dot = username.indexOf('.');
        String suffix = username.substring(dot + 1).trim();
        return suffix.isBlank() ? null : suffix;
    }

    @Bean
    @Primary
    public DataSource dataSource() {
        HikariConfig config = new HikariConfig();

        ResolvedDataSourceConfig resolved = resolveConfig();

        config.setJdbcUrl(resolved.jdbcUrl);
        config.setUsername(resolved.username);
        config.setPassword(resolved.password);

        boolean isH2 = resolved.jdbcUrl.startsWith("jdbc:h2:");
        config.setDriverClassName(isH2
                ? "org.h2.Driver"
                : (driverClassName != null && !driverClassName.isBlank() ? driverClassName : "org.postgresql.Driver"));

        config.setMaximumPoolSize(isH2 ? 10 : Math.max(2, maximumPoolSize));
        config.setMinimumIdle(isH2 ? 1 : Math.max(1, minimumIdle));
        config.setIdleTimeout(idleTimeout);
        config.setMaxLifetime(maxLifetime);
        config.setKeepaliveTime(keepaliveTime);
        config.setConnectionTimeout(connectionTimeout);
        config.setInitializationFailTimeout(-1);

        if (!isH2) {
            config.addDataSourceProperty("tcpKeepAlive", "true");
            config.addDataSourceProperty("connectTimeout", "10");
            config.addDataSourceProperty("socketTimeout", "30");
        }

        String safeUrl = resolved.jdbcUrl.replaceAll(":[^/@]+@", ":***@");
        log.info("Configured DataSource: {} (User: {}, maxPool={})", safeUrl, resolved.username, config.getMaximumPoolSize());

        return new HikariDataSource(config);
    }
}
