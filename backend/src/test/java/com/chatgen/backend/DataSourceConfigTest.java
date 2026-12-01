package com.chatgen.backend;

import com.chatgen.backend.config.DataSourceConfig;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;

import static org.junit.jupiter.api.Assertions.*;

public class DataSourceConfigTest {

    @Test
    @DisplayName("1. User 'postgres' in pooler URL is automatically appended with tenant reference")
    void testPoolerUrlWithBarePostgresUser() {
        DataSourceConfig config = new DataSourceConfig();
        ReflectionTestUtils.setField(config, "dbUrl", "postgresql://postgres:JtZfEtX4eX0c8vtJ@aws-0-ap-northeast-1.pooler.supabase.com:5432/postgres");
        ReflectionTestUtils.setField(config, "dbUser", "postgres");
        ReflectionTestUtils.setField(config, "dbPassword", "JtZfEtX4eX0c8vtJ");

        DataSourceConfig.ResolvedDataSourceConfig resolved = config.resolveConfig();

        assertEquals("postgres.vtxwvilrvtiklqmnbenh", resolved.username);
        assertTrue(resolved.jdbcUrl.contains("aws-0-ap-northeast-1.pooler.supabase.com"));
        assertTrue(resolved.jdbcUrl.contains("sslmode=require"));
        assertFalse(resolved.jdbcUrl.contains("postgres:JtZfEtX4eX0c8vtJ@")); // Embedded credentials stripped
    }

    @Test
    @DisplayName("2. Direct IPv6 Supabase URL is translated to IPv4 pooler and gets tenant reference")
    void testDirectSupabaseUrlWithBarePostgresUser() {
        DataSourceConfig config = new DataSourceConfig();
        ReflectionTestUtils.setField(config, "dbUrl", "postgresql://postgres:JtZfEtX4eX0c8vtJ@db.vtxwvilrvtiklqmnbenh.supabase.co:5432/postgres?sslmode=require");
        ReflectionTestUtils.setField(config, "dbUser", "postgres");

        DataSourceConfig.ResolvedDataSourceConfig resolved = config.resolveConfig();

        assertEquals("postgres.vtxwvilrvtiklqmnbenh", resolved.username);
        assertTrue(resolved.jdbcUrl.contains("aws-0-ap-northeast-1.pooler.supabase.com"));
        assertFalse(resolved.jdbcUrl.contains("db.vtxwvilrvtiklqmnbenh.supabase.co"));
    }

    @Test
    @DisplayName("3. When no URL is given and DB_USER is bare 'postgres', tenant reference is added")
    void testIndividualPropertiesWithBarePostgresUser() {
        DataSourceConfig config = new DataSourceConfig();
        ReflectionTestUtils.setField(config, "dbUrl", "");
        ReflectionTestUtils.setField(config, "dbHost", "aws-0-ap-northeast-1.pooler.supabase.com");
        ReflectionTestUtils.setField(config, "dbPort", "5432");
        ReflectionTestUtils.setField(config, "dbName", "postgres");
        ReflectionTestUtils.setField(config, "dbUser", "postgres");

        DataSourceConfig.ResolvedDataSourceConfig resolved = config.resolveConfig();

        assertEquals("postgres.vtxwvilrvtiklqmnbenh", resolved.username);
        assertTrue(resolved.jdbcUrl.contains("aws-0-ap-northeast-1.pooler.supabase.com:5432/postgres"));
    }

    @Test
    @DisplayName("4. When username already has tenant reference, it is preserved without duplication")
    void testPreserveExistingTenantReference() {
        DataSourceConfig config = new DataSourceConfig();
        ReflectionTestUtils.setField(config, "dbUrl", "postgresql://postgres.vtxwvilrvtiklqmnbenh:JtZfEtX4eX0c8vtJ@aws-0-ap-northeast-1.pooler.supabase.com:5432/postgres");
        ReflectionTestUtils.setField(config, "dbUser", "postgres.vtxwvilrvtiklqmnbenh");

        DataSourceConfig.ResolvedDataSourceConfig resolved = config.resolveConfig();

        assertEquals("postgres.vtxwvilrvtiklqmnbenh", resolved.username);
    }

    @Test
    @DisplayName("5. Neon postgresql:// URL connects directly to Neon without redirecting to Supabase or modifying username")
    void testNeonPostgresUrlPreservedWithoutSupabaseRedirect() {
        DataSourceConfig config = new DataSourceConfig();
        ReflectionTestUtils.setField(config, "dbUrl",
                "postgresql://neondb_owner:npg_secret123@ep-proud-pond-123456-pooler.us-east-1.aws.neon.tech/neondb?sslmode=require&channel_binding=require");
        ReflectionTestUtils.setField(config, "dbUser", "postgres.vtxwvilrvtiklqmnbenh");
        ReflectionTestUtils.setField(config, "dbPassword", "fallback_password");
        ReflectionTestUtils.setField(config, "dbHost", "aws-0-ap-northeast-1.pooler.supabase.com");

        DataSourceConfig.ResolvedDataSourceConfig resolved = config.resolveConfig();

        assertEquals(
                "jdbc:postgresql://ep-proud-pond-123456-pooler.us-east-1.aws.neon.tech:5432/neondb?sslmode=require&channel_binding=require",
                resolved.jdbcUrl
        );
        assertEquals("neondb_owner", resolved.username);
        assertEquals("npg_secret123", resolved.password);
        assertFalse(resolved.jdbcUrl.contains("supabase"));
        assertFalse(resolved.username.contains("vtxwvilrvtiklqmnbenh"));
    }

    @Test
    @DisplayName("6. Neon JDBC URL with separate credentials connects directly to Neon and adds sslmode=require")
    void testNeonJdbcUrlWithSeparateCredentials() {
        DataSourceConfig config = new DataSourceConfig();
        ReflectionTestUtils.setField(config, "dbUrl",
                "jdbc:postgresql://ep-shiny-meadow-999999.eu-central-1.aws.neon.tech:5432/whisper");
        ReflectionTestUtils.setField(config, "dbUser", "whisper_user");
        ReflectionTestUtils.setField(config, "dbPassword", "neon_pass");

        DataSourceConfig.ResolvedDataSourceConfig resolved = config.resolveConfig();

        assertEquals(
                "jdbc:postgresql://ep-shiny-meadow-999999.eu-central-1.aws.neon.tech:5432/whisper?sslmode=require",
                resolved.jdbcUrl
        );
        assertEquals("whisper_user", resolved.username);
        assertEquals("neon_pass", resolved.password);
    }

    @Test
    @DisplayName("7. Localhost PostgreSQL URL connects directly without forcing sslmode=require or altering username")
    void testLocalhostUrlPreserved() {
        DataSourceConfig config = new DataSourceConfig();
        ReflectionTestUtils.setField(config, "dbUrl", "postgresql://postgres:localpass@localhost:5432/chatdb");

        DataSourceConfig.ResolvedDataSourceConfig resolved = config.resolveConfig();

        assertEquals("jdbc:postgresql://localhost:5432/chatdb", resolved.jdbcUrl);
        assertEquals("postgres", resolved.username);
        assertEquals("localpass", resolved.password);
    }

    @Test
    @DisplayName("8. DATABASE_URL takes precedence when spring.datasource.url is blank")
    void testDatabaseUrlFallbackWhenSpringUrlBlank() {
        DataSourceConfig config = new DataSourceConfig();
        ReflectionTestUtils.setField(config, "dbUrl", "");
        ReflectionTestUtils.setField(config, "databaseUrl",
                "postgresql://neondb_owner:pass456@ep-test-123.us-west-2.aws.neon.tech/neondb?sslmode=require");
        ReflectionTestUtils.setField(config, "supabaseDbUrl",
                "jdbc:postgresql://aws-0-ap-northeast-1.pooler.supabase.com:5432/postgres?sslmode=require");

        DataSourceConfig.ResolvedDataSourceConfig resolved = config.resolveConfig();

        assertTrue(resolved.jdbcUrl.contains("ep-test-123.us-west-2.aws.neon.tech"));
        assertEquals("neondb_owner", resolved.username);
        assertEquals("pass456", resolved.password);
    }

    @Test
    @DisplayName("9. Missing all database settings fails explicitly instead of silently redirecting")
    void testMissingDatabaseConfigThrowsException() {
        DataSourceConfig config = new DataSourceConfig();
        ReflectionTestUtils.setField(config, "dbUrl", "");
        ReflectionTestUtils.setField(config, "databaseUrl", "");
        ReflectionTestUtils.setField(config, "supabaseDbUrl", "");
        ReflectionTestUtils.setField(config, "dbHost", "");

        assertThrows(IllegalStateException.class, config::resolveConfig);
    }

    @Test
    @DisplayName("10. Neon JDBC URL with query-param credentials preserves user and password over fallback defaults")
    void testNeonJdbcUrlWithQueryCredentials() {
        DataSourceConfig config = new DataSourceConfig();
        ReflectionTestUtils.setField(config, "dbUrl",
                "jdbc:postgresql://ep-morning-hall-a7zmmwgk-pooler.ap-southeast-2.aws.neon.tech:5432/neondb?user=neondb_owner&password=neon_query_pass&sslmode=require");
        ReflectionTestUtils.setField(config, "dbUser", "postgres.vtxwvilrvtiklqmnbenh");
        ReflectionTestUtils.setField(config, "dbPassword", "fallback_pw");

        DataSourceConfig.ResolvedDataSourceConfig resolved = config.resolveConfig();

        assertEquals("neondb_owner", resolved.username);
        assertEquals("neon_query_pass", resolved.password);
        assertTrue(resolved.jdbcUrl.contains("ep-morning-hall-a7zmmwgk-pooler.ap-southeast-2.aws.neon.tech:5432/neondb"));
    }
}
