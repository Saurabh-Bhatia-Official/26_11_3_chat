package com.chatgen.backend.controller;

import com.chatgen.backend.config.SecurityUtils;
import com.chatgen.backend.model.User;
import com.chatgen.backend.repository.UserRepository;
import com.chatgen.backend.service.CloudinaryService;
import com.chatgen.backend.service.JwtService;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.web.bind.annotation.*;

import java.time.Instant;
import java.util.*;

@RestController
@RequestMapping("/api/auth")
public class AuthController {

    private final UserRepository userRepository;
    private final JwtService jwtService;
    private final CloudinaryService cloudinaryService;
    private final PasswordEncoder passwordEncoder;

    public AuthController(
            UserRepository userRepository,
            JwtService jwtService,
            CloudinaryService cloudinaryService,
            PasswordEncoder passwordEncoder
    ) {
        this.userRepository = userRepository;
        this.jwtService = jwtService;
        this.cloudinaryService = cloudinaryService;
        this.passwordEncoder = passwordEncoder;
    }

    @PostMapping("/login")
    public ResponseEntity<?> login(@RequestBody Map<String, String> credentials) {
        String username = credentials.get("username");
        String password = credentials.get("password");

        if (username == null || username.isBlank()) {
            return ResponseEntity.badRequest().body(Map.of("error", "Username is required"));
        }

        Optional<User> existing = userRepository.findByUsername(username.trim());
        if (existing.isEmpty()) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                    .body(Map.of("error", "User not found. Please sign up."));
        }

        User user = existing.get();
        String storedPassword = user.getPassword();
        if (storedPassword == null || storedPassword.isBlank()) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                    .body(Map.of("error", "Account password is not configured"));
        }
        if (password == null || password.isBlank()) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                    .body(Map.of("error", "Password is required"));
        }
        if (isBcryptHash(storedPassword)) {
            if (!passwordEncoder.matches(password, storedPassword)) {
                return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                        .body(Map.of("error", "Incorrect password"));
            }
        } else {
            // Legacy plaintext password check with transparent upgrade to BCrypt
            if (!storedPassword.equals(password)) {
                return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                        .body(Map.of("error", "Incorrect password"));
            }
            user.setPassword(passwordEncoder.encode(password));
        }

        user.setLastSeen(Instant.now());
        userRepository.save(user);

        String token = jwtService.generateToken(user);

        Map<String, Object> response = new HashMap<>();
        response.put("token", token);
        response.put("tokenType", "Bearer");
        response.put("expiresInMs", jwtService.getExpirationMs());
        response.put("user", user);
        return ResponseEntity.ok(response);
    }

    private boolean isBcryptHash(String value) {
        return value.startsWith("$2a$") || value.startsWith("$2b$") || value.startsWith("$2y$");
    }

    @PostMapping("/signup")
    public ResponseEntity<?> signup(@RequestBody Map<String, String> payload) {
        String username = payload.get("username");
        String displayName = payload.get("displayName");
        String email = payload.get("email");
        String password = payload.get("password");

        if (username == null || username.isBlank()) {
            return ResponseEntity.badRequest().body(Map.of("error", "Username is required"));
        }
        String cleanUsername = username.trim();
        if (cleanUsername.length() < 2 || cleanUsername.length() > 50) {
            return ResponseEntity.badRequest().body(Map.of("error", "Username must be between 2 and 50 characters"));
        }
        if (password == null || password.length() < 4) {
            return ResponseEntity.badRequest().body(Map.of("error", "Password must be at least 4 characters"));
        }

        if (userRepository.findByUsername(cleanUsername).isPresent()) {
            return ResponseEntity.status(HttpStatus.CONFLICT)
                    .body(Map.of("error", "Username is already registered"));
        }

        String cleanEmail = (email != null && !email.isBlank()) ? email.trim() : cleanUsername + "@chat.io";
        if (userRepository.findByEmail(cleanEmail).isPresent()) {
            return ResponseEntity.status(HttpStatus.CONFLICT)
                    .body(Map.of("error", "Email is already registered"));
        }

        User newUser = new User();
        newUser.setUsername(cleanUsername);
        newUser.setDisplayName(displayName != null && !displayName.isBlank() ? displayName.trim() : cleanUsername);
        newUser.setEmail(cleanEmail);
        newUser.setPassword(passwordEncoder.encode(password));
        newUser.setAvatarUrl("https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=150");
        newUser.setIsVerified(true);
        newUser.setIsAdmin(false);
        newUser.setSafetyScore(95);
        newUser.setCreatedAt(Instant.now());
        newUser.setLastSeen(Instant.now());

        User saved = userRepository.save(newUser);
        String token = jwtService.generateToken(saved);

        Map<String, Object> response = new HashMap<>();
        response.put("token", token);
        response.put("tokenType", "Bearer");
        response.put("expiresInMs", jwtService.getExpirationMs());
        response.put("user", saved);
        return ResponseEntity.status(HttpStatus.CREATED).body(response);
    }

    @PostMapping("/register")
    public ResponseEntity<?> register(@RequestBody Map<String, String> payload) {
        return signup(payload);
    }

    @PostMapping("/logout")
    public ResponseEntity<?> logout() {
        UUID userId = SecurityUtils.requireCurrentUserId();
        userRepository.findById(userId).ifPresent(user -> {
            user.setTokenValidAfter(Instant.now());
            user.setLastSeen(Instant.now());
            userRepository.save(user);
        });
        return ResponseEntity.ok(Map.of(
                "success", true,
                "message", "Logged out and existing tokens revoked"
        ));
    }

    @PostMapping("/refresh")
    public ResponseEntity<?> refreshToken(
            @RequestHeader(value = "Authorization", required = false) String authHeader,
            @RequestBody(required = false) Map<String, String> payload
    ) {
        String rawToken = jwtService.extractToken(authHeader);
        if (rawToken == null && payload != null) {
            rawToken = payload.get("token");
        }
        if (rawToken == null || rawToken.isBlank()) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED).body(Map.of("error", "No token provided"));
        }
        UUID userId = jwtService.getUserIdFromTokenAllowExpired(rawToken);
        if (userId == null) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED).body(Map.of("error", "Invalid or unrecognized token"));
        }
        final String tokenToCheck = rawToken;
        return userRepository.findById(userId).map(user -> {
            if (!jwtService.isTokenNotRevoked(tokenToCheck, user.getTokenValidAfter())) {
                return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                        .body(Map.of("error", "Session has been revoked. Please sign in again."));
            }
            user.setLastSeen(Instant.now());
            userRepository.save(user);

            String newToken = jwtService.generateToken(user);
            Map<String, Object> resp = new HashMap<>();
            resp.put("token", newToken);
            resp.put("tokenType", "Bearer");
            resp.put("expiresInMs", jwtService.getExpirationMs());
            resp.put("user", user);
            return ResponseEntity.ok(resp);
        }).orElse(ResponseEntity.status(HttpStatus.UNAUTHORIZED).body(Map.of("error", "User not found")));
    }

    @GetMapping({"/account", "/me"})
    public ResponseEntity<?> getCurrentAccount() {
        UUID userId = SecurityUtils.requireCurrentUserId();
        return userRepository.findById(userId).map(user -> {
            user.setLastSeen(Instant.now());
            userRepository.save(user);

            Map<String, Object> resp = new HashMap<>();
            resp.put("authenticated", true);
            resp.put("user", user);
            return ResponseEntity.ok(resp);
        }).orElse(ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of("error", "User account not found")));
    }

    @PutMapping("/account")
    public ResponseEntity<?> updateCurrentAccount(@RequestBody Map<String, Object> updates) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        return applyProfileUpdates(userId, updates);
    }

    @GetMapping("/users")
    public ResponseEntity<List<Map<String, Object>>> getAllUsers() {
        SecurityUtils.requireCurrentUserId();
        List<User> all = userRepository.findAll();
        List<Map<String, Object>> sanitized = new ArrayList<>(all.size());
        for (User u : all) {
            sanitized.add(toPublicUserMap(u));
        }
        return ResponseEntity.ok(sanitized);
    }

    @GetMapping("/profile/{id}")
    public ResponseEntity<?> getProfile(@PathVariable UUID id) {
        UUID callerId = SecurityUtils.requireCurrentUserId();
        return userRepository.findById(id)
                .map(u -> callerId.equals(id) ? ResponseEntity.ok(u) : ResponseEntity.ok(toPublicUserMap(u)))
                .orElse(ResponseEntity.notFound().build());
    }

    @PutMapping("/profile/{id}")
    public ResponseEntity<?> updateProfile(@PathVariable UUID id, @RequestBody Map<String, Object> updates) {
        UUID callerId = SecurityUtils.requireCurrentUserId();
        if (!callerId.equals(id)) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN)
                    .body(Map.of("error", "You can only update your own profile"));
        }
        return applyProfileUpdates(id, updates);
    }

    private ResponseEntity<?> applyProfileUpdates(UUID id, Map<String, Object> updates) {
        return userRepository.findById(id).map(user -> {
            if (updates.containsKey("displayName") && updates.get("displayName") != null) {
                String dn = updates.get("displayName").toString().trim();
                if (!dn.isEmpty()) user.setDisplayName(dn);
            }
            if (updates.containsKey("username") && updates.get("username") != null) {
                String nextUsername = updates.get("username").toString().trim();
                if (!nextUsername.isEmpty() && !nextUsername.equals(user.getUsername())) {
                    if (userRepository.findByUsername(nextUsername).isPresent()) {
                        return ResponseEntity.status(HttpStatus.CONFLICT)
                                .body(Map.of("error", "Username is already taken"));
                    }
                    user.setUsername(nextUsername);
                }
            }
            if (updates.containsKey("email")) user.setEmail((String) updates.get("email"));
            if (updates.containsKey("phone")) user.setPhone((String) updates.get("phone"));
            if (updates.containsKey("statusMessage")) user.setStatusMessage((String) updates.get("statusMessage"));
            if (updates.containsKey("bio")) user.setBio((String) updates.get("bio"));
            if (updates.containsKey("avatarUrl")) {
                String newAvatar = (String) updates.get("avatarUrl");
                String oldAvatar = user.getAvatarUrl();
                if (oldAvatar != null && !oldAvatar.equals(newAvatar) && oldAvatar.contains("cloudinary.com")) {
                    cloudinaryService.deleteFileByUrl(oldAvatar);
                }
                user.setAvatarUrl(newAvatar);
            }
            if (updates.containsKey("themePreference")) user.setThemePreference((String) updates.get("themePreference"));
            if (updates.containsKey("appIconPreference")) user.setAppIconPreference((String) updates.get("appIconPreference"));
            if (updates.containsKey("softwareName")) user.setSoftwareName((String) updates.get("softwareName"));
            if (updates.containsKey("customLogoUrl")) {
                String newLogo = (String) updates.get("customLogoUrl");
                String oldLogo = user.getCustomLogoUrl();
                if (oldLogo != null && !oldLogo.equals(newLogo) && oldLogo.contains("cloudinary.com")) {
                    cloudinaryService.deleteFileByUrl(oldLogo);
                }
                user.setCustomLogoUrl(newLogo);
            }
            if (updates.containsKey("isPrivate")) {
                Object val = updates.get("isPrivate");
                if (val instanceof Boolean b) {
                    user.setIsPrivate(b);
                } else if (val != null) {
                    user.setIsPrivate(Boolean.parseBoolean(val.toString()));
                }
            }
            user.setLastSeen(Instant.now());
            return ResponseEntity.ok(userRepository.save(user));
        }).orElse(ResponseEntity.notFound().build());
    }

    @GetMapping("/search")
    public ResponseEntity<List<Map<String, Object>>> searchUsers(
            @RequestParam(required = false, defaultValue = "") String query
    ) {
        UUID excludeId = SecurityUtils.requireCurrentUserId();
        if (query == null || query.trim().isBlank()) {
            return ResponseEntity.ok(Collections.emptyList());
        }

        String cleanQuery = query.trim().toLowerCase().replace("@", "");
        List<User> matched = userRepository.searchByUsernameOrDisplayName(cleanQuery, excludeId);
        List<Map<String, Object>> sanitizedResults = new ArrayList<>(matched.size());
        for (User u : matched) {
            sanitizedResults.add(toPublicUserMap(u));
        }
        return ResponseEntity.ok(sanitizedResults);
    }

    private Map<String, Object> toPublicUserMap(User u) {
        Map<String, Object> safe = new HashMap<>();
        safe.put("id", u.getId());
        safe.put("username", u.getUsername());
        safe.put("displayName", u.getDisplayName());
        safe.put("avatarUrl", u.getAvatarUrl());
        safe.put("statusMessage", u.getStatusMessage() != null ? u.getStatusMessage() : "Available");
        safe.put("isPrivate", u.getIsPrivate());
        safe.put("isVerified", Boolean.TRUE.equals(u.getIsVerified()));
        safe.put("isAdmin", Boolean.TRUE.equals(u.getIsAdmin()));
        safe.put("lastSeen", u.getLastSeen());
        return safe;
    }
}
