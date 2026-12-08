package com.chatgen.backend.service;

import com.chatgen.backend.config.AppProperties;
import com.chatgen.backend.model.User;
import io.jsonwebtoken.Claims;
import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.security.Keys;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;

import javax.crypto.SecretKey;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.time.Instant;
import java.util.Date;
import java.util.UUID;

@Service
public class JwtService {

    private static final Logger log = LoggerFactory.getLogger(JwtService.class);

    private final SecretKey key;
    private final long expirationMs;

    public JwtService(AppProperties appProperties) {
        String secret = appProperties.getJwt() != null ? appProperties.getJwt().getSecret() : null;
        if (secret == null || secret.isBlank()) {
            log.warn("JWT_SECRET environment variable is not set. Generating an ephemeral 256-bit key for this instance. Set JWT_SECRET in production!");
            byte[] randomBytes = new byte[32];
            new SecureRandom().nextBytes(randomBytes);
            this.key = Keys.hmacShaKeyFor(randomBytes);
        } else {
            byte[] secretBytes = secret.trim().getBytes(StandardCharsets.UTF_8);
            if (secretBytes.length < 32) {
                byte[] padded = new byte[32];
                System.arraycopy(secretBytes, 0, padded, 0, secretBytes.length);
                this.key = Keys.hmacShaKeyFor(padded);
            } else {
                this.key = Keys.hmacShaKeyFor(secretBytes);
            }
        }

        Long exp = appProperties.getJwt() != null ? appProperties.getJwt().getExpirationMs() : null;
        this.expirationMs = (exp != null && exp > 0) ? exp : 86400000L; // 24 hours
    }

    /**
     * Generates a signed JWT token containing user identity and role claims.
     */
    public String generateToken(User user) {
        Date now = new Date();
        Date expiryDate = new Date(now.getTime() + expirationMs);

        return Jwts.builder()
                .id(UUID.randomUUID().toString())
                .subject(user.getId().toString())
                .claim("username", user.getUsername())
                .claim("displayName", user.getDisplayName())
                .claim("email", user.getEmail() != null ? user.getEmail() : "")
                .claim("role", Boolean.TRUE.equals(user.getIsAdmin()) ? "ADMIN" : "USER")
                .issuedAt(now)
                .expiration(expiryDate)
                .signWith(key)
                .compact();
    }

    public long getExpirationMs() {
        return expirationMs;
    }

    /**
     * Validates whether a token is authentic and not expired.
     */
    public boolean validateToken(String token) {
        if (token == null || token.isBlank()) return false;
        try {
            Jwts.parser()
                    .verifyWith(key)
                    .build()
                    .parseSignedClaims(token.trim());
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    /**
     * Checks whether a token was issued at or after the user's tokenValidAfter revocation timestamp.
     */
    public boolean isTokenNotRevoked(String token, Instant tokenValidAfter) {
        if (tokenValidAfter == null) {
            return true;
        }
        Instant issuedAt = getIssuedAtFromToken(token);
        if (issuedAt == null) {
            return false;
        }
        return !issuedAt.isBefore(tokenValidAfter);
    }

    public Instant getIssuedAtFromToken(String token) {
        if (token == null || token.isBlank()) return null;
        try {
            Claims claims = Jwts.parser()
                    .verifyWith(key)
                    .build()
                    .parseSignedClaims(token.trim())
                    .getPayload();
            Date iat = claims.getIssuedAt();
            return iat != null ? iat.toInstant() : null;
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * Extracts user UUID from signed JWT claims, allowing expired tokens during session refresh.
     */
    public UUID getUserIdFromTokenAllowExpired(String token) {
        if (token == null || token.isBlank()) return null;
        try {
            Claims claims = Jwts.parser()
                    .verifyWith(key)
                    .build()
                    .parseSignedClaims(token.trim())
                    .getPayload();
            return UUID.fromString(claims.getSubject());
        } catch (io.jsonwebtoken.ExpiredJwtException e) {
            try {
                return UUID.fromString(e.getClaims().getSubject());
            } catch (Exception ignored) {
                return null;
            }
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * Extracts user UUID from signed JWT claims.
     */
    public UUID getUserIdFromToken(String token) {
        if (token == null || token.isBlank()) return null;
        try {
            Claims claims = Jwts.parser()
                    .verifyWith(key)
                    .build()
                    .parseSignedClaims(token.trim())
                    .getPayload();
            return UUID.fromString(claims.getSubject());
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * Extracts role claim from signed JWT claims.
     */
    public String getRoleFromToken(String token) {
        if (token == null || token.isBlank()) return "USER";
        try {
            Claims claims = Jwts.parser()
                    .verifyWith(key)
                    .build()
                    .parseSignedClaims(token.trim())
                    .getPayload();
            Object role = claims.get("role");
            return role != null ? role.toString() : "USER";
        } catch (Exception e) {
            return "USER";
        }
    }

    /**
     * Extracts username from signed JWT claims.
     */
    public String getUsernameFromToken(String token) {
        if (token == null || token.isBlank()) return null;
        try {
            Claims claims = Jwts.parser()
                    .verifyWith(key)
                    .build()
                    .parseSignedClaims(token.trim())
                    .getPayload();
            Object username = claims.get("username");
            return username != null ? username.toString() : null;
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * Strips 'Bearer ' prefix if present.
     */
    public String extractToken(String bearerOrToken) {
        if (bearerOrToken == null || bearerOrToken.isBlank()) return null;
        String trimmed = bearerOrToken.trim();
        if (trimmed.regionMatches(true, 0, "Bearer ", 0, 7)) {
            return trimmed.substring(7).trim();
        }
        return trimmed;
    }
}
