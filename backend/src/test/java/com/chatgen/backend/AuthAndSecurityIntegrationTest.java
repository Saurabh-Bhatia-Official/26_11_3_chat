package com.chatgen.backend;

import com.chatgen.backend.model.User;
import com.chatgen.backend.repository.UserRepository;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;

import java.util.Optional;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class AuthAndSecurityIntegrationTest {

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private ObjectMapper objectMapper;

    @Autowired
    private UserRepository userRepository;

    @Test
    @DisplayName("Signup, login, authenticated profile check, and logout token revocation")
    void authLifecycleAndRevocation() throws Exception {
        String suffix = UUID.randomUUID().toString().substring(0, 8);
        String username = "secuser_" + suffix;

        // 1. Protected endpoints reject unauthenticated callers with 401
        mockMvc.perform(get("/api/chat/conversations"))
                .andExpect(status().isUnauthorized());

        mockMvc.perform(get("/api/auth/me"))
                .andExpect(status().isUnauthorized());

        // 2. Signup returns 201 Created with JWT and user
        MvcResult signupRes = mockMvc.perform(post("/api/auth/signup")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(java.util.Map.of(
                                "username", username,
                                "displayName", "Security Tester",
                                "email", username + "@company.com",
                                "password", "StrongPass123!"
                        ))))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.token").isNotEmpty())
                .andExpect(jsonPath("$.user.username").value(username))
                .andReturn();

        JsonNode signupJson = objectMapper.readTree(signupRes.getResponse().getContentAsString());
        String token = signupJson.get("token").asText();

        // 3. Invalid password returns 401
        mockMvc.perform(post("/api/auth/login")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(java.util.Map.of(
                                "username", username,
                                "password", "WrongPass"
                        ))))
                .andExpect(status().isUnauthorized());

        // 4. Valid token accesses /api/auth/me and /api/auth/users
        mockMvc.perform(get("/api/auth/me")
                        .header("Authorization", "Bearer " + token))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.authenticated").value(true));

        // 5. Non-admin cannot modify global system branding (403 Forbidden)
        mockMvc.perform(post("/api/system/branding")
                        .header("Authorization", "Bearer " + token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"softwareName\":\"Hijacked\"}"))
                .andExpect(status().isForbidden());

        // 6. Logout revokes existing JWT
        Thread.sleep(1100); // Ensure Instant precision > JWT iat second granularity
        mockMvc.perform(post("/api/auth/logout")
                        .header("Authorization", "Bearer " + token))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true));

        // 7. Revoked token is rejected with 401
        mockMvc.perform(get("/api/auth/me")
                        .header("Authorization", "Bearer " + token))
                .andExpect(status().isUnauthorized());

        Optional<User> saved = userRepository.findByUsername(username);
        assertTrue(saved.isPresent());
        userRepository.delete(saved.get());
    }
}
