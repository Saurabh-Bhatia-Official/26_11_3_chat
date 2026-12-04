package com.chatgen.backend;

import com.chatgen.backend.model.Conversation;
import com.chatgen.backend.model.User;
import com.chatgen.backend.repository.ConversationRepository;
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
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.web.multipart.MultipartFile;

import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.UUID;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class FileManagementIntegrationTest {

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private ObjectMapper objectMapper;

    @Autowired
    private UserRepository userRepository;

    @Autowired
    private ConversationRepository conversationRepository;

    @Autowired
    private JwtService jwtService;

    @MockitoBean
    private CloudinaryService cloudinaryService;

    @Test
    @DisplayName("Complete file lifecycle: upload, list, download, preview, rename, isolation, and delete")
    void fullFileManagementLifecycle() throws Exception {
        User owner = createUser("fowner_" + UUID.randomUUID().toString().substring(0, 6));
        User outsider = createUser("foutsider_" + UUID.randomUUID().toString().substring(0, 6));
        String ownerToken = jwtService.generateToken(owner);
        String outsiderToken = jwtService.generateToken(outsider);

        Conversation conv = new Conversation();
        conv.setTitle("Project Docs");
        conv.setIsGroup(false);
        conv.setParticipant1Id(owner.getId());
        conv.setParticipant2Id(UUID.randomUUID());
        conv = conversationRepository.save(conv);

        byte[] pdfBytes = "%PDF-1.4\nSample PDF content".getBytes(StandardCharsets.UTF_8);

        when(cloudinaryService.extractExtension(anyString())).thenCallRealMethod();
        when(cloudinaryService.sanitizeFilename(anyString())).thenCallRealMethod();
        when(cloudinaryService.uploadFile(any(MultipartFile.class), anyString())).thenReturn(Map.of(
                "url", "https://res.cloudinary.com/demo/raw/upload/v1/chatgen/attachments/quarterly_report.pdf",
                "public_id", "chatgen/attachments/quarterly_report.pdf",
                "bytes", (long) pdfBytes.length,
                "format", "pdf",
                "resource_type", "raw",
                "content_type", "application/pdf",
                "original_filename", "quarterly_report.pdf",
                "category", "PDF"
        ));
        when(cloudinaryService.fetchFileBytes(anyString(), anyString(), anyString())).thenReturn(pdfBytes);
        when(cloudinaryService.deleteFile(anyString(), anyString())).thenReturn(true);

        // 1. Upload PDF
        MockMultipartFile pdfPart = new MockMultipartFile(
                "file", "quarterly_report.pdf", "application/pdf", pdfBytes
        );
        MvcResult uploadRes = mockMvc.perform(multipart("/api/files/upload")
                        .file(pdfPart)
                        .param("conversationId", conv.getId().toString())
                        .header("Authorization", "Bearer " + ownerToken))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.displayName").value("quarterly_report.pdf"))
                .andExpect(jsonPath("$.fileCategory").value("PDF"))
                .andExpect(jsonPath("$.fileSize").value(pdfBytes.length))
                .andReturn();

        JsonNode fileJson = objectMapper.readTree(uploadRes.getResponse().getContentAsString());
        String fileId = fileJson.get("id").asText();

        // 2. Outsider cannot access metadata or download (403 Forbidden)
        mockMvc.perform(get("/api/files/" + fileId)
                        .header("Authorization", "Bearer " + outsiderToken))
                .andExpect(status().isForbidden());

        mockMvc.perform(get("/api/files/" + fileId + "/download")
                        .header("Authorization", "Bearer " + outsiderToken))
                .andExpect(status().isForbidden());

        // 3. Download returns attachment header and PDF bytes
        mockMvc.perform(get("/api/files/" + fileId + "/download")
                        .header("Authorization", "Bearer " + ownerToken))
                .andExpect(status().isOk())
                .andExpect(header().string(HttpHeaders.CONTENT_DISPOSITION, org.hamcrest.Matchers.containsString("attachment")))
                .andExpect(content().contentType(MediaType.APPLICATION_PDF))
                .andExpect(content().bytes(pdfBytes));

        // 4. Preview returns inline header
        mockMvc.perform(get("/api/files/" + fileId + "/preview")
                        .header("Authorization", "Bearer " + ownerToken))
                .andExpect(status().isOk())
                .andExpect(header().string(HttpHeaders.CONTENT_DISPOSITION, org.hamcrest.Matchers.containsString("inline")));

        // 5. Rename preserves extension
        mockMvc.perform(patch("/api/files/" + fileId + "/rename")
                        .header("Authorization", "Bearer " + ownerToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"name\":\"Q4_Final_Report\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.displayName").value("Q4_Final_Report.pdf"));

        // 6. List conversation files
        mockMvc.perform(get("/api/files/conversation/" + conv.getId())
                        .header("Authorization", "Bearer " + ownerToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[0].id").value(fileId));

        // 7. Delete file
        mockMvc.perform(delete("/api/files/" + fileId)
                        .header("Authorization", "Bearer " + ownerToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true));

        // 8. Deleted file returns 404
        mockMvc.perform(get("/api/files/" + fileId)
                        .header("Authorization", "Bearer " + ownerToken))
                .andExpect(status().isNotFound());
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
