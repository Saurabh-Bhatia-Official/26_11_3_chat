package com.chatgen.backend;

import com.chatgen.backend.model.User;
import com.chatgen.backend.repository.UserRepository;
import com.chatgen.backend.service.JwtService;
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

import java.util.List;
import java.util.Map;
import java.util.UUID;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class ChatAndGroupIsolationIntegrationTest {

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private ObjectMapper objectMapper;

    @Autowired
    private UserRepository userRepository;

    @Autowired
    private JwtService jwtService;

    @Test
    @DisplayName("Group membership isolation, messaging, reactions, pinning, and pagination")
    void chatAndGroupIsolationLifecycle() throws Exception {
        User admin = createUser("gadmin_" + UUID.randomUUID().toString().substring(0, 6));
        User member = createUser("gmem_" + UUID.randomUUID().toString().substring(0, 6));
        User outsider = createUser("gout_" + UUID.randomUUID().toString().substring(0, 6));

        String adminToken = jwtService.generateToken(admin);
        String memberToken = jwtService.generateToken(member);
        String outsiderToken = jwtService.generateToken(outsider);

        // 1. Admin creates group with member
        MvcResult groupRes = mockMvc.perform(post("/api/chat/groups")
                        .header("Authorization", "Bearer " + adminToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of(
                                "title", "Engineering Core",
                                "description", "Internal engineering room",
                                "memberIds", List.of(member.getId().toString())
                        ))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.title").value("Engineering Core"))
                .andReturn();

        String groupId = objectMapper.readTree(groupRes.getResponse().getContentAsString()).get("id").asText();

        // 2. Outsider cannot read group messages or members (403)
        mockMvc.perform(get("/api/chat/conversations/" + groupId + "/messages")
                        .header("Authorization", "Bearer " + outsiderToken))
                .andExpect(status().isForbidden());

        mockMvc.perform(get("/api/chat/groups/" + groupId + "/members")
                        .header("Authorization", "Bearer " + outsiderToken))
                .andExpect(status().isForbidden());

        // 3. Member sends idempotent message
        String clientReqId = "req-" + UUID.randomUUID();
        MvcResult msgRes = mockMvc.perform(post("/api/chat/conversations/" + groupId + "/messages")
                        .header("Authorization", "Bearer " + memberToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of(
                                "content", "Deploy checklist ready",
                                "type", "TEXT",
                                "clientRequestId", clientReqId
                        ))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.content").value("Deploy checklist ready"))
                .andReturn();

        String msgId = objectMapper.readTree(msgRes.getResponse().getContentAsString()).get("id").asText();

        // Duplicate send with same clientRequestId returns same message ID
        MvcResult dupRes = mockMvc.perform(post("/api/chat/conversations/" + groupId + "/messages")
                        .header("Authorization", "Bearer " + memberToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of(
                                "content", "Deploy checklist ready",
                                "type", "TEXT",
                                "clientRequestId", clientReqId
                        ))))
                .andExpect(status().isOk())
                .andReturn();
        JsonNode dupJson = objectMapper.readTree(dupRes.getResponse().getContentAsString());
        org.junit.jupiter.api.Assertions.assertEquals(msgId, dupJson.get("id").asText());

        // 4. Admin reacts to and pins message
        mockMvc.perform(post("/api/chat/messages/" + msgId + "/reactions")
                        .header("Authorization", "Bearer " + adminToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"emoji\":\"🚀\",\"mode\":\"ADD\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.reactionCounts['🚀']").value(1));

        mockMvc.perform(put("/api/chat/conversations/" + groupId + "/pin-message")
                        .header("Authorization", "Bearer " + adminToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"messageId\":\"" + msgId + "\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.pinnedMessageId").value(msgId));

        // 5. Paged messages endpoint returns paginated structure
        mockMvc.perform(get("/api/chat/conversations/" + groupId + "/messages/paged?page=0&size=20")
                        .header("Authorization", "Bearer " + memberToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.content").isArray())
                .andExpect(jsonPath("$.page").value(0));

        // 6. Admin removes member -> removed member immediately gets 403
        mockMvc.perform(delete("/api/chat/groups/" + groupId + "/members/" + member.getId())
                        .header("Authorization", "Bearer " + adminToken))
                .andExpect(status().isOk());

        mockMvc.perform(get("/api/chat/conversations/" + groupId + "/messages")
                        .header("Authorization", "Bearer " + memberToken))
                .andExpect(status().isForbidden());
    }

    private User createUser(String username) {
        User u = new User();
        u.setUsername(username);
        u.setDisplayName(username);
        u.setEmail(username + "@company.com");
        u.setPassword("hashed");
        return userRepository.save(u);
    }
}
