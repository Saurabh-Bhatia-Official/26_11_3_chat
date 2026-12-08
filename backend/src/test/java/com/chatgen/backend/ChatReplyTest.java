package com.chatgen.backend;

import com.chatgen.backend.controller.ChatController;
import com.chatgen.backend.model.Conversation;
import com.chatgen.backend.model.Message;
import com.chatgen.backend.repository.*;
import com.chatgen.backend.service.*;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.context.SecurityContextHolder;

import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.*;

class ChatReplyTest {
    private MessageRepository messageRepository;
    private ChatController chatController;
    private UUID conversationId;
    private UUID originalMessageId;
    private UUID senderId;

    @BeforeEach
    void setUp() {
        ConversationRepository conversationRepository = mock(ConversationRepository.class);
        ConversationMemberRepository memberRepository = mock(ConversationMemberRepository.class);
        messageRepository = mock(MessageRepository.class);
        MessageReadReceiptRepository readReceiptRepository = mock(MessageReadReceiptRepository.class);
        UserRepository userRepository = mock(UserRepository.class);
        FileRepository fileRepository = mock(FileRepository.class);
        SafetyAnalyzerService safetyAnalyzerService = mock(SafetyAnalyzerService.class);
        SimpMessagingTemplate messagingTemplate = mock(SimpMessagingTemplate.class);
        CloudinaryService cloudinaryService = mock(CloudinaryService.class);
        ConversationMembershipService membershipService = mock(ConversationMembershipService.class);
        ChatPreferenceService preferenceService = mock(ChatPreferenceService.class);
        MessageInteractionService interactionService = mock(MessageInteractionService.class);
        ChatSearchService searchService = mock(ChatSearchService.class);

        chatController = new ChatController(
                conversationRepository,
                memberRepository,
                messageRepository,
                readReceiptRepository,
                userRepository,
                fileRepository,
                safetyAnalyzerService,
                messagingTemplate,
                cloudinaryService,
                membershipService,
                preferenceService,
                interactionService,
                searchService
        );
        conversationId = UUID.randomUUID();
        originalMessageId = UUID.randomUUID();
        senderId = UUID.randomUUID();

        Conversation conv = new Conversation();
        conv.setId(conversationId);
        conv.setParticipant1Id(senderId);
        when(membershipService.requireMembership(conversationId, senderId)).thenReturn(conv);

        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken(senderId, null, List.of())
        );

        when(safetyAnalyzerService.analyzeContentSafety(any(), anyString()))
                .thenReturn(Map.of("hasThreat", false));
        when(messageRepository.save(any(Message.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));
    }

    @AfterEach
    void tearDown() {
        SecurityContextHolder.clearContext();
    }

    @Test
    void acceptsReplyToMessageInSameConversation() {
        Message original = new Message();
        original.setId(originalMessageId);
        original.setConversationId(conversationId);
        when(messageRepository.findById(originalMessageId)).thenReturn(Optional.of(original));

        ResponseEntity<Message> response = chatController.sendMessageRest(
                conversationId.toString(),
                Map.of(
                        "senderName", "Alice",
                        "content", "Following up",
                        "replyToId", originalMessageId.toString()
                )
        );

        assertEquals(HttpStatus.OK, response.getStatusCode());
        assertNotNull(response.getBody());
        assertEquals(originalMessageId, response.getBody().getReplyToId());
        verify(messageRepository).save(any(Message.class));
    }

    @Test
    void rejectsReplyToMessageFromAnotherConversation() {
        Message original = new Message();
        original.setId(originalMessageId);
        original.setConversationId(UUID.randomUUID());
        when(messageRepository.findById(originalMessageId)).thenReturn(Optional.of(original));

        ResponseEntity<Message> response = chatController.sendMessageRest(
                conversationId.toString(),
                Map.of(
                        "content", "Following up",
                        "replyToId", originalMessageId.toString()
                )
        );

        assertEquals(HttpStatus.BAD_REQUEST, response.getStatusCode());
        verify(messageRepository, never()).save(any(Message.class));
    }
}
