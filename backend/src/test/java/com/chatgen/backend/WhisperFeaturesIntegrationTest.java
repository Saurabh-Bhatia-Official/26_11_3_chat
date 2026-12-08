package com.chatgen.backend;

import com.chatgen.backend.model.User;
import com.chatgen.backend.repository.UserRepository;
import com.chatgen.backend.service.CloudinaryService;
import com.chatgen.backend.service.JwtService;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.web.multipart.MultipartFile;

import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class WhisperFeaturesIntegrationTest {

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private ObjectMapper objectMapper;

    @Autowired
    private UserRepository userRepository;

    @Autowired
    private JwtService jwtService;

    @MockitoBean
    private CloudinaryService cloudinaryService;

    private User createUser(String prefix) {
        User u = new User();
        u.setUsername(prefix + "_" + UUID.randomUUID().toString().substring(0, 6));
        u.setDisplayName(prefix.toUpperCase());
        u.setEmail(u.getUsername() + "@whisper.local");
        u.setPassword("$2a$10$dummyhashedpasswordvaluefortestingonly123456789012");
        return userRepository.save(u);
    }

    @Test
    @DisplayName("Reactions, Delete Me/Everyone, Multi-Pin, Forward Attachment Isolation, Group Removal, Chat Pin Sorting, and Per-User Appearance")
    void fullFeatureVerification() throws Exception {
        User alice = createUser("alice");
        User bob = createUser("bob");
        User carol = createUser("carol");

        String aliceToken = jwtService.generateToken(alice);
        String bobToken = jwtService.generateToken(bob);
        String carolToken = jwtService.generateToken(carol);

        byte[] samplePdfBytes = "%PDF-1.4 sample quarterly report".getBytes(StandardCharsets.UTF_8);
        when(cloudinaryService.extractExtension(anyString())).thenCallRealMethod();
        when(cloudinaryService.sanitizeFilename(anyString())).thenCallRealMethod();
        when(cloudinaryService.uploadFile(any(MultipartFile.class), anyString()))
                .thenReturn(Map.of(
                        "url", "https://res.cloudinary.com/whisper/raw/upload/v1/report.pdf",
                        "public_id", "whisper/report-" + UUID.randomUUID(),
                        "bytes", (long) samplePdfBytes.length,
                        "format", "pdf",
                        "resource_type", "raw",
                        "content_type", "application/pdf",
                        "original_filename", "report.pdf",
                        "category", "PDF"
                ));
        when(cloudinaryService.fetchFileBytes(anyString(), anyString(), anyString()))
                .thenReturn(samplePdfBytes);
        when(cloudinaryService.deleteFile(anyString(), anyString())).thenReturn(true);

        // 1. Create Group A (alice=creator/admin, bob=member) and 1:1 Chat B (alice <-> carol)
        MvcResult groupRes = mockMvc.perform(post("/api/chat/groups")
                        .header("Authorization", "Bearer " + aliceToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of(
                                "title", "Alpha Project",
                                "memberIds", List.of(bob.getId().toString())
                        ))))
                .andExpect(status().isOk())
                .andReturn();
        String groupId = objectMapper.readTree(groupRes.getResponse().getContentAsString()).get("id").asText();

        MvcResult dmRes = mockMvc.perform(post("/api/chat/conversations")
                        .header("Authorization", "Bearer " + aliceToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of(
                                "participant2Id", carol.getId().toString(),
                                "isGroup", false
                        ))))
                .andExpect(status().isOk())
                .andReturn();
        String dmId = objectMapper.readTree(dmRes.getResponse().getContentAsString()).get("id").asText();

        // 2. Upload PDF to Group A & link it to a message
        MockMultipartFile pdfPart = new MockMultipartFile(
                "file", "report.pdf", "application/pdf", samplePdfBytes);
        MvcResult uploadRes = mockMvc.perform(multipart("/api/files/upload")
                        .file(pdfPart)
                        .param("conversationId", groupId)
                        .header("Authorization", "Bearer " + aliceToken))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.fileCategory").value("PDF"))
                .andReturn();
        String origFileId = objectMapper.readTree(uploadRes.getResponse().getContentAsString()).get("id").asText();

        MvcResult msg1Res = mockMvc.perform(post("/api/chat/conversations/" + groupId + "/messages")
                        .header("Authorization", "Bearer " + aliceToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of(
                                "content", "Q4 Financial Report",
                                "type", "FILE",
                                "fileId", origFileId,
                                "mediaUrl", "/api/files/" + origFileId + "/preview"
                        ))))
                .andExpect(status().isOk())
                .andReturn();
        String msg1Id = objectMapper.readTree(msg1Res.getResponse().getContentAsString()).get("id").asText();

        MvcResult msg2Res = mockMvc.perform(post("/api/chat/conversations/" + groupId + "/messages")
                        .header("Authorization", "Bearer " + bobToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of(
                                "content", "Received, reviewing now",
                                "type", "TEXT",
                                "replyToId", msg1Id
                        ))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.replyToId").value(msg1Id))
                .andReturn();
        String msg2Id = objectMapper.readTree(msg2Res.getResponse().getContentAsString()).get("id").asText();

        // 3. Reactions: multi-user, change, remove, no duplicates
        mockMvc.perform(post("/api/chat/messages/" + msg2Id + "/reactions")
                        .header("Authorization", "Bearer " + aliceToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of("emoji", "👍", "mode", "ADD"))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.reactionCounts['👍']").value(1));

        // Duplicate ADD by alice does not increment count
        mockMvc.perform(post("/api/chat/messages/" + msg2Id + "/reactions")
                        .header("Authorization", "Bearer " + aliceToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of("emoji", "👍", "mode", "ADD"))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.reactionCounts['👍']").value(1));

        // Alice CHANGEs reaction to ❤️
        mockMvc.perform(post("/api/chat/messages/" + msg2Id + "/reactions")
                        .header("Authorization", "Bearer " + aliceToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of("emoji", "❤️", "mode", "CHANGE"))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.reactionCounts['❤️']").value(1));

        // Bob also reacts ❤️ -> count = 2
        mockMvc.perform(post("/api/chat/messages/" + msg2Id + "/reactions")
                        .header("Authorization", "Bearer " + bobToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of("emoji", "❤️", "mode", "ADD"))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.reactionCounts['❤️']").value(2));

        // Alice REMOVEs ❤️ -> count = 1
        mockMvc.perform(post("/api/chat/messages/" + msg2Id + "/reactions")
                        .header("Authorization", "Bearer " + aliceToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of("emoji", "❤️", "mode", "REMOVE"))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.reactionCounts['❤️']").value(1));

        // 4. Forward message with attachment to Carol's 1:1 DM
        MvcResult fwdRes = mockMvc.perform(post("/api/chat/messages/forward")
                        .header("Authorization", "Bearer " + aliceToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of(
                                "messageIds", List.of(msg1Id),
                                "targetConversationIds", List.of(dmId)
                        ))))
                .andExpect(status().isOk())
                .andReturn();
        JsonNode fwdRoot = objectMapper.readTree(fwdRes.getResponse().getContentAsString());
        assertEquals(1, fwdRoot.get("forwardedCount").asInt());
        JsonNode fwdArray = fwdRoot.get("messages");
        assertEquals(1, fwdArray.size());
        JsonNode fwdMsg = fwdArray.get(0);
        assertTrue(fwdMsg.get("isForwarded").asBoolean());
        assertEquals("ALICE", fwdMsg.get("forwardedFromName").asText());
        String clonedFileId = fwdMsg.get("fileId").asText();
        assertNotEquals(origFileId, clonedFileId);

        // Carol (DM B member) CAN access cloned file, CANNOT access original Group A file
        mockMvc.perform(get("/api/files/" + clonedFileId + "/download")
                        .header("Authorization", "Bearer " + carolToken))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/files/" + origFileId + "/download")
                        .header("Authorization", "Bearer " + carolToken))
                .andExpect(status().isForbidden());
        // Bob (Group A member, DM B outsider) CANNOT access cloned DM file
        mockMvc.perform(get("/api/files/" + clonedFileId + "/download")
                        .header("Authorization", "Bearer " + bobToken))
                .andExpect(status().isForbidden());

        // 5. Accessible file organizer endpoint returns PDF for Alice
        mockMvc.perform(get("/api/files/accessible")
                        .param("category", "PDF")
                        .param("q", "report")
                        .header("Authorization", "Bearer " + aliceToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(2));

        // 6. Multi-pin messages & unpin & permission checks
        mockMvc.perform(put("/api/chat/conversations/" + groupId + "/pin-message")
                        .header("Authorization", "Bearer " + bobToken) // non-admin
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of("messageId", msg1Id, "pinned", true))))
                .andExpect(status().isForbidden());

        mockMvc.perform(put("/api/chat/conversations/" + groupId + "/pin-message")
                        .header("Authorization", "Bearer " + aliceToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of("messageId", msg1Id, "pinned", true))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.pinnedCount").value(1));

        mockMvc.perform(put("/api/chat/conversations/" + groupId + "/pin-message")
                        .header("Authorization", "Bearer " + aliceToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of("messageId", msg2Id, "pinned", true))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.pinnedCount").value(2));

        mockMvc.perform(get("/api/chat/conversations/" + groupId + "/pinned-messages")
                        .header("Authorization", "Bearer " + bobToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(2));

        // 7. Delete for me hides only for Bob; Alice still sees msg2
        mockMvc.perform(delete("/api/chat/messages/" + msg2Id + "/me")
                        .header("Authorization", "Bearer " + bobToken))
                .andExpect(status().isOk());

        MvcResult bobMsgsRes = mockMvc.perform(get("/api/chat/conversations/" + groupId + "/messages")
                        .header("Authorization", "Bearer " + bobToken))
                .andExpect(status().isOk())
                .andReturn();
        assertFalse(bobMsgsRes.getResponse().getContentAsString().contains(msg2Id));

        MvcResult aliceMsgsRes = mockMvc.perform(get("/api/chat/conversations/" + groupId + "/messages")
                        .header("Authorization", "Bearer " + aliceToken))
                .andExpect(status().isOk())
                .andReturn();
        assertTrue(aliceMsgsRes.getResponse().getContentAsString().contains(msg2Id));

        // 8. Delete msg1 for everyone: shared Cloudinary asset preserved because forwarded copy still references it,
        // while origFileId becomes 404 and msg1 shows placeholder & unpins
        mockMvc.perform(delete("/api/chat/messages/" + msg1Id + "/everyone")
                        .header("Authorization", "Bearer " + aliceToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.content").value("This message was deleted"))
                .andExpect(jsonPath("$.isDeleted").value(true));

        verify(cloudinaryService, never()).deleteFile(anyString());
        mockMvc.perform(get("/api/files/" + origFileId + "/preview")
                        .header("Authorization", "Bearer " + aliceToken))
                .andExpect(status().isNotFound());
        // Carol's forwarded file still works!
        mockMvc.perform(get("/api/files/" + clonedFileId + "/download")
                        .header("Authorization", "Bearer " + carolToken))
                .andExpect(status().isOk());

        // 9. Chat Pin Sorting (pinned chat comes first despite older lastMessageAt) & Per-User Appearance Isolation
        mockMvc.perform(put("/api/chat/conversations/" + groupId + "/pin")
                        .header("Authorization", "Bearer " + aliceToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of("pinned", true))))
                .andExpect(status().isOk());

        // Send newer message in DM so DM has newer timestamp than Group A
        mockMvc.perform(post("/api/chat/conversations/" + dmId + "/messages")
                        .header("Authorization", "Bearer " + aliceToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of("content", "Newer DM message", "type", "TEXT"))))
                .andExpect(status().isOk());

        MvcResult convListRes = mockMvc.perform(get("/api/chat/conversations")
                        .header("Authorization", "Bearer " + aliceToken))
                .andExpect(status().isOk())
                .andReturn();
        JsonNode convList = objectMapper.readTree(convListRes.getResponse().getContentAsString());
        assertEquals(groupId, convList.get(0).get("id").asText());
        assertTrue(convList.get(0).get("isPinned").asBoolean());

        // Per-chat appearance: Alice sets solid color + accent on DM; Carol remains DEFAULT
        mockMvc.perform(put("/api/chat/conversations/" + dmId + "/appearance")
                        .header("Authorization", "Bearer " + aliceToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of(
                                "wallpaperType", "SOLID_COLOR",
                                "wallpaperValue", "#1E293B",
                                "chatAccentColor", "#10B981"
                        ))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.wallpaperType").value("SOLID_COLOR"))
                .andExpect(jsonPath("$.chatAccentColor").value("#10B981"));

        mockMvc.perform(get("/api/chat/conversations/" + dmId + "/appearance")
                        .header("Authorization", "Bearer " + carolToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.wallpaperType").value("DEFAULT"));

        mockMvc.perform(delete("/api/chat/conversations/" + dmId + "/appearance")
                        .header("Authorization", "Bearer " + aliceToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.wallpaperType").value("DEFAULT"));

        // 10. Group creator removal revokes creator's access & admin rights
        mockMvc.perform(delete("/api/chat/groups/" + groupId + "/members/" + alice.getId())
                        .header("Authorization", "Bearer " + aliceToken))
                .andExpect(status().isOk());

        mockMvc.perform(get("/api/chat/conversations/" + groupId + "/messages")
                        .header("Authorization", "Bearer " + aliceToken))
                .andExpect(status().isForbidden());
        mockMvc.perform(put("/api/chat/groups/" + groupId)
                        .header("Authorization", "Bearer " + aliceToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of("title", "Hijacked"))))
                .andExpect(status().isForbidden());
        // Remaining member (bob) was auto-promoted to admin and can still update group
        mockMvc.perform(put("/api/chat/groups/" + groupId)
                        .header("Authorization", "Bearer " + bobToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of("title", "Bob Owned Group"))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.title").value("Bob Owned Group"));
    }
}
