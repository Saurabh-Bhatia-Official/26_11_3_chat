package com.chatgen.backend.config;

import com.chatgen.backend.model.User;
import com.chatgen.backend.repository.UserRepository;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.CommandLineRunner;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Component;

import java.time.Instant;

/**
 * Optional demo account seeder. Disabled by default in production; enable via APP_SEED_DEMO_USERS=true.
 */
@Component
public class DataInitializer implements CommandLineRunner {

    private static final Logger log = LoggerFactory.getLogger(DataInitializer.class);

    private final UserRepository userRepository;
    private final PasswordEncoder passwordEncoder;

    @Value("${app.seed-demo-users:false}")
    private boolean seedDemoUsers;

    public DataInitializer(UserRepository userRepository, PasswordEncoder passwordEncoder) {
        this.userRepository = userRepository;
        this.passwordEncoder = passwordEncoder;
    }

    @Override
    public void run(String... args) {
        if (!seedDemoUsers) {
            return;
        }
        if (userRepository.count() == 0) {
            log.info("Seeding default demo users with BCrypt-hashed passwords");

            createUser("alice", "Alice", "alice@chat.io", "password", false,
                    "https://images.unsplash.com/photo-1494790108377-be9c29b29330?w=150");

            createUser("bob", "Bob", "bob@chat.io", "password", false,
                    "https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=150");

            createUser("charlie", "Charlie", "charlie@chat.io", "password", false,
                    "https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=150");

            createUser("admin", "Administrator", "admin@chat.io", "admin123", true,
                    "https://images.unsplash.com/photo-1570295999919-56ceb5ecca61?w=150");
        }
    }

    private void createUser(
            String username,
            String displayName,
            String email,
            String rawPassword,
            boolean isAdmin,
            String avatarUrl
    ) {
        User u = new User();
        u.setUsername(username);
        u.setDisplayName(displayName);
        u.setEmail(email);
        u.setPassword(passwordEncoder.encode(rawPassword));
        u.setAvatarUrl(avatarUrl);
        u.setIsAdmin(isAdmin);
        u.setIsVerified(true);
        u.setSafetyScore(98);
        u.setStatusMessage("Available to chat");
        u.setCreatedAt(Instant.now());
        u.setLastSeen(Instant.now());
        userRepository.save(u);
    }
}
