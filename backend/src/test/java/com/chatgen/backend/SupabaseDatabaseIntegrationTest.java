package com.chatgen.backend;

import com.chatgen.backend.model.Conversation;
import com.chatgen.backend.model.FileMetadata;
import com.chatgen.backend.model.Message;
import com.chatgen.backend.model.User;
import com.chatgen.backend.repository.ConversationRepository;
import com.chatgen.backend.repository.FileRepository;
import com.chatgen.backend.repository.MessageRepository;
import com.chatgen.backend.repository.UserRepository;
import com.chatgen.backend.service.CloudinaryService;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.context.ActiveProfiles;

import javax.sql.DataSource;
import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.Statement;
import java.time.Instant;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest
@ActiveProfiles("test")
public class SupabaseDatabaseIntegrationTest {

    @Autowired
    private DataSource dataSource;

    @Autowired
    private UserRepository userRepository;

    @Autowired
    private ConversationRepository conversationRepository;

    @Autowired
    private MessageRepository messageRepository;

    @Autowired
    private FileRepository fileRepository;

    @Autowired
    private CloudinaryService cloudinaryService;

    @Test
    @DisplayName("1. Verify PostgreSQL-Compatible DataSource Connection")
    void testDatabaseConnection() throws Exception {
        assertNotNull(dataSource, "DataSource bean should not be null");
        try (Connection conn = dataSource.getConnection()) {
            assertNotNull(conn, "Connection should be established");
            assertTrue(conn.isValid(5), "Connection should be valid");

            try (Statement stmt = conn.createStatement();
                 ResultSet rs = stmt.executeQuery("SELECT 1")) {
                assertTrue(rs.next(), "Query should return result");
                assertEquals(1, rs.getInt(1));
            }
        }
    }

    @Test
    @DisplayName("2. Verify User CRUD Operations")
    void testUserCrudOperations() {
        String uniqueSuffix = UUID.randomUUID().toString().substring(0, 8);
        String username = "testuser_" + uniqueSuffix;

        User user = new User();
        user.setUsername(username);
        user.setDisplayName("Test User " + uniqueSuffix);
        user.setEmail(username + "@whisper.test");
        user.setPassword("HashedTestSecret123!");
        user.setSafetyScore(95);
        user.setStatusMessage("Testing persistence");
        user.setCreatedAt(Instant.now());

        User saved = userRepository.save(user);
        assertNotNull(saved.getId(), "Generated UUID should not be null");

        Optional<User> found = userRepository.findById(saved.getId());
        assertTrue(found.isPresent(), "User should be found in database");
        assertEquals(username, found.get().getUsername());

        found.get().setStatusMessage("Updated status");
        User updated = userRepository.save(found.get());
        assertEquals("Updated status", updated.getStatusMessage());

        userRepository.deleteById(saved.getId());
        assertTrue(userRepository.findById(saved.getId()).isEmpty(), "User should be deleted");
    }

    @Test
    @DisplayName("3. Verify Conversation, Message & FileMetadata Persistence")
    void testConversationMessageAndFileMetadataFlow() {
        User sender = new User();
        sender.setUsername("tester_" + UUID.randomUUID().toString().substring(0, 8));
        sender.setDisplayName("Tester 1");
        sender = userRepository.save(sender);

        Conversation conv = new Conversation();
        conv.setTitle("Integration Test Chat");
        conv.setIsGroup(false);
        conv.setParticipant1Id(sender.getId());
        conv.setParticipant1Name(sender.getDisplayName());
        conv.setParticipant2Id(UUID.randomUUID());
        conv.setParticipant2Name("Tester 2");
        conv.setCreatedAt(Instant.now());
        conv.setLastMessageAt(Instant.now());
        Conversation savedConv = conversationRepository.save(conv);

        Message msg = new Message();
        msg.setConversationId(savedConv.getId());
        msg.setSenderId(sender.getId());
        msg.setSenderName(sender.getDisplayName());
        msg.setContent("report.pdf");
        msg.setType("FILE");
        msg.setMediaUrl("https://res.cloudinary.com/demo/raw/upload/v1729000000/chatgen/attachments/report.pdf");
        msg.setMediaPublicId("chatgen/attachments/report.pdf");
        msg.setMediaBytes(45678L);
        msg.setCreatedAt(Instant.now());
        Message savedMsg = messageRepository.save(msg);

        FileMetadata fileMeta = new FileMetadata();
        fileMeta.setConversationId(savedConv.getId());
        fileMeta.setMessageId(savedMsg.getId());
        fileMeta.setUploaderId(sender.getId());
        fileMeta.setUploaderName(sender.getDisplayName());
        fileMeta.setOriginalFilename("report.pdf");
        fileMeta.setDisplayName("report.pdf");
        fileMeta.setContentType("application/pdf");
        fileMeta.setFileExtension("pdf");
        fileMeta.setFileCategory("PDF");
        fileMeta.setFileSize(45678L);
        fileMeta.setCloudinaryPublicId("chatgen/attachments/report.pdf");
        fileMeta.setCloudinaryResourceType("raw");
        fileMeta.setCloudinaryUrl(savedMsg.getMediaUrl());
        FileMetadata savedFile = fileRepository.save(fileMeta);

        assertNotNull(savedFile.getId());
        assertEquals("chatgen/attachments/report.pdf",
                cloudinaryService.extractPublicIdFromUrl(savedMsg.getMediaUrl()));

        fileRepository.delete(savedFile);
        messageRepository.delete(savedMsg);
        conversationRepository.delete(savedConv);
        userRepository.delete(sender);
    }

    @Test
    @EnabledIfEnvironmentVariable(named = "RUN_LIVE_CLOUDINARY_TESTS", matches = "true")
    @DisplayName("4. Verify Live Cloudinary Upload, Extraction, and Deletion (Opt-in)")
    void testCloudinaryFullLifecycle() throws Exception {
        byte[] validPngBytes = java.util.Base64.getDecoder().decode(
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
        );
        MockMultipartFile file = new MockMultipartFile(
                "file", "integration_test.png", "image/png", validPngBytes
        );

        Map<String, Object> uploadResult = cloudinaryService.uploadFile(file, "integration_tests");
        String url = (String) uploadResult.get("url");
        String publicId = (String) uploadResult.get("public_id");
        assertNotNull(url);
        assertNotNull(publicId);
        assertEquals(publicId, cloudinaryService.extractPublicIdFromUrl(url));
        assertTrue(cloudinaryService.deleteFile(publicId));
    }
}
