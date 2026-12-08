package com.chatgen.backend;

import com.chatgen.backend.controller.CallController;
import com.chatgen.backend.model.CallSession;
import com.chatgen.backend.model.Conversation;
import com.chatgen.backend.model.User;
import com.chatgen.backend.repository.CallSessionRepository;
import com.chatgen.backend.repository.MessageRepository;
import com.chatgen.backend.repository.UserRepository;
import com.chatgen.backend.service.ConversationMembershipService;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.util.ReflectionTestUtils;

import java.security.Principal;
import java.time.Instant;
import java.util.*;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

public class CallControllerTest {

    private CallSessionRepository callSessionRepository;
    private ConversationMembershipService membershipService;
    private MessageRepository messageRepository;
    private UserRepository userRepository;
    private SimpMessagingTemplate messagingTemplate;
    private CallController callController;

    private UUID callerId;
    private UUID receiverId;
    private UUID conversationId;
    private Conversation oneToOneConv;

    @BeforeEach
    void setUp() {
        callSessionRepository = mock(CallSessionRepository.class);
        membershipService = mock(ConversationMembershipService.class);
        messageRepository = mock(MessageRepository.class);
        userRepository = mock(UserRepository.class);
        messagingTemplate = mock(SimpMessagingTemplate.class);

        callController = new CallController(
                callSessionRepository,
                membershipService,
                messageRepository,
                userRepository,
                messagingTemplate
        );

        callerId = UUID.randomUUID();
        receiverId = UUID.randomUUID();
        conversationId = UUID.randomUUID();

        oneToOneConv = new Conversation();
        oneToOneConv.setId(conversationId);
        oneToOneConv.setIsGroup(false);
        oneToOneConv.setParticipant1Id(callerId);
        oneToOneConv.setParticipant2Id(receiverId);

        when(membershipService.requireMembership(eq(conversationId), eq(callerId))).thenReturn(oneToOneConv);
        when(membershipService.isMember(eq(oneToOneConv), eq(receiverId))).thenReturn(true);

        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken(callerId, null, List.of())
        );

        User caller = new User();
        caller.setId(callerId);
        caller.setDisplayName("Alice");
        caller.setAvatarUrl("https://example.com/alice.png");

        User receiver = new User();
        receiver.setId(receiverId);
        receiver.setDisplayName("Bob");

        when(userRepository.findById(callerId)).thenReturn(Optional.of(caller));
        when(userRepository.findById(receiverId)).thenReturn(Optional.of(receiver));
    }

    @AfterEach
    void tearDown() {
        SecurityContextHolder.clearContext();
    }

    @Test
    void testInitiateCall_Success() {
        when(callSessionRepository.findActiveSessionsForUser(eq(receiverId), anyCollection()))
                .thenReturn(Collections.emptyList());

        when(callSessionRepository.save(any(CallSession.class))).thenAnswer(invocation -> {
            CallSession s = invocation.getArgument(0);
            s.setId(UUID.randomUUID());
            return s;
        });

        Map<String, Object> payload = Map.of(
                "conversationId", conversationId.toString(),
                "receiverId", receiverId.toString(),
                "callType", "VIDEO"
        );

        ResponseEntity<?> response = callController.initiateCall(payload);
        assertEquals(HttpStatus.OK, response.getStatusCode());

        CallSession result = (CallSession) response.getBody();
        assertNotNull(result);
        assertEquals("RINGING", result.getStatus());
        assertEquals("VIDEO", result.getCallType());
        assertEquals("Alice", result.getCallerName());

        verify(messagingTemplate).convertAndSend(eq("/topic/call.user." + receiverId), any(Map.class));
    }

    @Test
    void testInitiateCall_RejectsGroupCalls() {
        Conversation groupConv = new Conversation();
        groupConv.setId(conversationId);
        groupConv.setIsGroup(true);
        when(membershipService.requireMembership(eq(conversationId), eq(callerId))).thenReturn(groupConv);

        Map<String, Object> payload = Map.of(
                "conversationId", conversationId.toString(),
                "receiverId", receiverId.toString(),
                "callType", "VIDEO"
        );

        ResponseEntity<?> response = callController.initiateCall(payload);
        assertEquals(HttpStatus.BAD_REQUEST, response.getStatusCode());
    }

    @Test
    void testInitiateCall_BusyRecipient() {
        CallSession existingCall = new CallSession();
        existingCall.setStatus("CONNECTED");
        when(callSessionRepository.findActiveSessionsForUser(eq(receiverId), anyCollection()))
                .thenReturn(List.of(existingCall));

        when(callSessionRepository.save(any(CallSession.class))).thenAnswer(invocation -> {
            CallSession s = invocation.getArgument(0);
            s.setId(UUID.randomUUID());
            return s;
        });

        Map<String, Object> payload = Map.of(
                "conversationId", conversationId.toString(),
                "receiverId", receiverId.toString(),
                "callType", "AUDIO"
        );

        ResponseEntity<?> response = callController.initiateCall(payload);
        assertEquals(HttpStatus.CONFLICT, response.getStatusCode());

        CallSession result = (CallSession) response.getBody();
        assertNotNull(result);
        assertEquals("BUSY", result.getStatus());
        assertEquals("BUSY", result.getTerminationReason());

        verify(messagingTemplate).convertAndSend(eq("/topic/call.user." + callerId), any(Map.class));
    }

    @Test
    void testAcceptCall() {
        UUID callId = UUID.randomUUID();
        CallSession session = new CallSession();
        session.setId(callId);
        session.setCallerId(callerId);
        session.setReceiverId(receiverId);
        session.setConversationId(conversationId);
        session.setStatus("RINGING");

        when(callSessionRepository.findById(callId)).thenReturn(Optional.of(session));
        when(callSessionRepository.save(any(CallSession.class))).thenAnswer(invocation -> invocation.getArgument(0));

        ResponseEntity<?> response = callController.acceptCall(callId);
        assertEquals(HttpStatus.OK, response.getStatusCode());

        CallSession result = (CallSession) response.getBody();
        assertNotNull(result);
        assertEquals("ACCEPTED", result.getStatus());
        assertNotNull(result.getAnsweredAt());

        verify(messagingTemplate).convertAndSend(eq("/topic/call.user." + callerId), any(Map.class));
    }

    @Test
    void testRejectCall() {
        UUID callId = UUID.randomUUID();
        CallSession session = new CallSession();
        session.setId(callId);
        session.setCallerId(callerId);
        session.setReceiverId(receiverId);
        session.setConversationId(conversationId);
        session.setStatus("RINGING");

        when(callSessionRepository.findById(callId)).thenReturn(Optional.of(session));
        when(callSessionRepository.save(any(CallSession.class))).thenAnswer(invocation -> invocation.getArgument(0));

        ResponseEntity<?> response = callController.rejectCall(callId);
        assertEquals(HttpStatus.OK, response.getStatusCode());

        CallSession result = (CallSession) response.getBody();
        assertNotNull(result);
        assertEquals("REJECTED", result.getStatus());
        assertEquals("REJECTED", result.getTerminationReason());
        assertNotNull(result.getEndedAt());
    }

    @Test
    void testCancelCall() {
        UUID callId = UUID.randomUUID();
        CallSession session = new CallSession();
        session.setId(callId);
        session.setCallerId(callerId);
        session.setReceiverId(receiverId);
        session.setConversationId(conversationId);
        session.setStatus("RINGING");

        when(callSessionRepository.findById(callId)).thenReturn(Optional.of(session));
        when(callSessionRepository.save(any(CallSession.class))).thenAnswer(invocation -> invocation.getArgument(0));

        ResponseEntity<?> response = callController.cancelCall(callId);
        assertEquals(HttpStatus.OK, response.getStatusCode());

        CallSession result = (CallSession) response.getBody();
        assertNotNull(result);
        assertEquals("CANCELLED", result.getStatus());
        assertEquals("CANCELLED", result.getTerminationReason());

        verify(messagingTemplate).convertAndSend(eq("/topic/call.user." + receiverId), any(Map.class));
    }

    @Test
    void testEndCall() {
        UUID callId = UUID.randomUUID();
        CallSession session = new CallSession();
        session.setId(callId);
        session.setCallerId(callerId);
        session.setReceiverId(receiverId);
        session.setConversationId(conversationId);
        session.setCallType("AUDIO");
        session.setStatus("ACCEPTED");
        session.setStartedAt(Instant.now().minusSeconds(45));
        session.setAnsweredAt(Instant.now().minusSeconds(40));

        when(callSessionRepository.findById(callId)).thenReturn(Optional.of(session));
        when(callSessionRepository.save(any(CallSession.class))).thenAnswer(invocation -> invocation.getArgument(0));

        ResponseEntity<?> response = callController.endCall(callId, null);
        assertEquals(HttpStatus.OK, response.getStatusCode());

        CallSession result = (CallSession) response.getBody();
        assertNotNull(result);
        assertEquals("ENDED", result.getStatus());
        assertTrue(result.getDurationSeconds() >= 39);

        verify(messageRepository).save(any());
        verify(messagingTemplate).convertAndSend(eq("/topic/call.user." + callerId), any(Map.class));
        verify(messagingTemplate).convertAndSend(eq("/topic/call.user." + receiverId), any(Map.class));
    }

    @Test
    void testGetTurnCredentials_GeneratesValidHMAC() {
        ReflectionTestUtils.setField(callController, "coturnHost", "turn.example.com");
        ReflectionTestUtils.setField(callController, "coturnSecret", "test_coturn_secret_key");

        ResponseEntity<List<Map<String, Object>>> response = callController.getTurnCredentials(null);
        assertEquals(HttpStatus.OK, response.getStatusCode());

        List<Map<String, Object>> iceServers = response.getBody();
        assertNotNull(iceServers);
        assertFalse(iceServers.isEmpty());

        boolean hasStun = iceServers.stream().anyMatch(s -> {
            List<?> urls = (List<?>) s.get("urls");
            return urls != null && urls.get(0).toString().startsWith("stun:");
        });
        assertTrue(hasStun);

        Optional<Map<String, Object>> turnServer = iceServers.stream()
                .filter(s -> s.containsKey("username") && s.containsKey("credential"))
                .findFirst();

        assertTrue(turnServer.isPresent());
        String username = (String) turnServer.get().get("username");
        String credential = (String) turnServer.get().get("credential");

        assertTrue(username.contains(":" + callerId));
        assertNotNull(credential);
        assertFalse(credential.isEmpty());
    }

    @Test
    void testHandleWebRtcSignal() {
        Map<String, Object> signal = Map.of(
                "type", "WEBRTC_OFFER",
                "sdp", "v=0...",
                "targetUserId", receiverId.toString(),
                "conversationId", conversationId.toString()
        );
        Principal principal = () -> callerId.toString();

        callController.handleWebRtcSignal(signal, principal);

        verify(membershipService).requireMembership(conversationId, callerId);
        verify(messagingTemplate).convertAndSend(eq("/topic/call.user." + receiverId), argThat((Map<String, Object> m) ->
                callerId.toString().equals(m.get("senderId")) && "WEBRTC_OFFER".equals(m.get("type"))));
        verify(messagingTemplate).convertAndSend(eq("/topic/call." + conversationId), argThat((Map<String, Object> m) ->
                callerId.toString().equals(m.get("senderId"))));
    }

    @Test
    void testInitiateCall_RecoversStaleRingingSession() {
        CallSession staleRinging = new CallSession();
        staleRinging.setId(UUID.randomUUID());
        staleRinging.setConversationId(conversationId);
        staleRinging.setCallerId(UUID.randomUUID());
        staleRinging.setReceiverId(receiverId);
        staleRinging.setStatus("RINGING");
        staleRinging.setStartedAt(Instant.now().minusSeconds(120));

        when(callSessionRepository.findActiveSessionsForUser(eq(callerId), anyCollection()))
                .thenReturn(Collections.emptyList());
        when(callSessionRepository.findActiveSessionsForUser(eq(receiverId), anyCollection()))
                .thenReturn(List.of(staleRinging));
        when(callSessionRepository.save(any(CallSession.class))).thenAnswer(inv -> {
            CallSession s = inv.getArgument(0);
            if (s.getId() == null) s.setId(UUID.randomUUID());
            return s;
        });

        ResponseEntity<?> response = callController.initiateCall(Map.of(
                "conversationId", conversationId.toString(),
                "receiverId", receiverId.toString(),
                "callType", "AUDIO"
        ));

        assertEquals(HttpStatus.OK, response.getStatusCode());
        assertEquals("MISSED", staleRinging.getStatus());
        assertEquals("TIMEOUT", staleRinging.getTerminationReason());
        CallSession created = (CallSession) response.getBody();
        assertNotNull(created);
        assertEquals("RINGING", created.getStatus());
    }

    @Test
    void testInitiateCall_RejectsSelfCall() {
        ResponseEntity<?> response = callController.initiateCall(Map.of(
                "conversationId", conversationId.toString(),
                "receiverId", callerId.toString(),
                "callType", "AUDIO"
        ));
        assertEquals(HttpStatus.BAD_REQUEST, response.getStatusCode());
    }

    @Test
    void testInitiateCall_RejectsDuplicateActiveCallerCall() {
        CallSession activeCallerCall = new CallSession();
        activeCallerCall.setId(UUID.randomUUID());
        activeCallerCall.setStatus("CONNECTED");
        activeCallerCall.setLastHeartbeatAt(Instant.now());
        when(callSessionRepository.findActiveSessionsForUser(eq(callerId), anyCollection()))
                .thenReturn(List.of(activeCallerCall));

        ResponseEntity<?> response = callController.initiateCall(Map.of(
                "conversationId", conversationId.toString(),
                "receiverId", receiverId.toString(),
                "callType", "AUDIO"
        ));
        assertEquals(HttpStatus.CONFLICT, response.getStatusCode());
    }

    @Test
    void testHeartbeat_TransitionsAcceptedToConnected() {
        UUID callId = UUID.randomUUID();
        CallSession session = new CallSession();
        session.setId(callId);
        session.setCallerId(callerId);
        session.setReceiverId(receiverId);
        session.setConversationId(conversationId);
        session.setStatus("ACCEPTED");

        when(callSessionRepository.findById(callId)).thenReturn(Optional.of(session));
        when(callSessionRepository.save(any(CallSession.class))).thenAnswer(inv -> inv.getArgument(0));

        ResponseEntity<?> response = callController.heartbeat(callId);
        assertEquals(HttpStatus.OK, response.getStatusCode());
        CallSession updated = (CallSession) response.getBody();
        assertNotNull(updated);
        assertEquals("CONNECTED", updated.getStatus());
        assertNotNull(updated.getLastHeartbeatAt());
    }

    @Test
    void testEndCall_IsIdempotentAndCancelsWhenRinging() {
        UUID ringingId = UUID.randomUUID();
        CallSession ringing = new CallSession();
        ringing.setId(ringingId);
        ringing.setCallerId(callerId);
        ringing.setReceiverId(receiverId);
        ringing.setConversationId(conversationId);
        ringing.setStatus("RINGING");
        ringing.setStartedAt(Instant.now());

        when(callSessionRepository.findById(ringingId)).thenReturn(Optional.of(ringing));
        when(callSessionRepository.save(any(CallSession.class))).thenAnswer(inv -> inv.getArgument(0));

        ResponseEntity<?> firstEnd = callController.endCall(ringingId, null);
        assertEquals(HttpStatus.OK, firstEnd.getStatusCode());
        assertEquals("CANCELLED", ((CallSession) firstEnd.getBody()).getStatus());

        // Second call to endCall is idempotent and does not write system message again
        ResponseEntity<?> secondEnd = callController.endCall(ringingId, null);
        assertEquals(HttpStatus.OK, secondEnd.getStatusCode());
        verify(messageRepository, never()).save(any());
    }
}
