package com.chatgen.backend.controller;

import com.chatgen.backend.config.SecurityUtils;
import com.chatgen.backend.model.CallSession;
import com.chatgen.backend.model.Conversation;
import com.chatgen.backend.model.Message;
import com.chatgen.backend.repository.CallSessionRepository;
import com.chatgen.backend.repository.MessageRepository;
import com.chatgen.backend.repository.UserRepository;
import com.chatgen.backend.service.ConversationMembershipService;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.messaging.handler.annotation.MessageMapping;
import org.springframework.messaging.handler.annotation.Payload;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;
import java.security.Principal;
import java.time.Duration;
import java.time.Instant;
import java.util.*;

@RestController
@RequestMapping("/api/calls")
public class CallController {

    private final CallSessionRepository callSessionRepository;
    private final ConversationMembershipService membershipService;
    private final MessageRepository messageRepository;
    private final UserRepository userRepository;
    private final SimpMessagingTemplate messagingTemplate;

    @Value("${COTURN_HOST:}")
    private String coturnHost = "";

    @Value("${COTURN_PORT:3478}")
    private String coturnPort = "3478";

    @Value("${COTURN_TLS_PORT:5349}")
    private String coturnTlsPort = "5349";

    @Value("${COTURN_SECRET:}")
    private String coturnSecret = "";

    public CallController(
            CallSessionRepository callSessionRepository,
            ConversationMembershipService membershipService,
            MessageRepository messageRepository,
            UserRepository userRepository,
            SimpMessagingTemplate messagingTemplate
    ) {
        this.callSessionRepository = callSessionRepository;
        this.membershipService = membershipService;
        this.messageRepository = messageRepository;
        this.userRepository = userRepository;
        this.messagingTemplate = messagingTemplate;
    }

    @PostMapping(value = {"", "/initiate"})
    public ResponseEntity<?> initiateCall(@RequestBody Map<String, Object> payload) {
        if (payload.get("conversationId") == null || payload.get("receiverId") == null) {
            return ResponseEntity.badRequest().body(Map.of("error", "conversationId and receiverId are required"));
        }

        UUID callerId = SecurityUtils.requireCurrentUserId();
        UUID conversationId = UUID.fromString(payload.get("conversationId").toString());
        UUID receiverId = UUID.fromString(payload.get("receiverId").toString());
        String callType = payload.getOrDefault("callType", "AUDIO").toString().toUpperCase();

        Conversation conv = membershipService.requireMembership(conversationId, callerId);
        if (Boolean.TRUE.equals(conv.getIsGroup())) {
            return ResponseEntity.badRequest().body(Map.of("error", "Group calling is not supported; only 1-to-1 calls are enabled."));
        }
        if (!membershipService.isMember(conv, receiverId)) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN).body(Map.of("error", "Receiver is not a member of this conversation"));
        }

        List<CallSession> activeSessions = callSessionRepository.findActiveSessionsForUser(
                receiverId, List.of("RINGING", "ACCEPTED", "CONNECTED"));

        if (!activeSessions.isEmpty()) {
            CallSession busySession = new CallSession();
            busySession.setConversationId(conversationId);
            busySession.setCallerId(callerId);
            busySession.setReceiverId(receiverId);
            busySession.setCallType(callType);
            busySession.setStatus("BUSY");
            busySession.setTerminationReason("BUSY");
            busySession.setStartedAt(Instant.now());
            busySession.setEndedAt(Instant.now());

            userRepository.findById(callerId).ifPresent(u -> {
                busySession.setCallerName(u.getDisplayName());
                busySession.setCallerAvatarUrl(u.getAvatarUrl());
            });
            userRepository.findById(receiverId).ifPresent(u -> busySession.setReceiverName(u.getDisplayName()));

            CallSession savedBusy = callSessionRepository.save(busySession);

            Map<String, Object> busySignal = new HashMap<>();
            busySignal.put("type", "CALL_BUSY");
            busySignal.put("callSession", savedBusy);
            busySignal.put("message", "User is currently busy on another call");
            busySignal.put("conversationId", conversationId.toString());

            try {
                messagingTemplate.convertAndSend("/topic/call.user." + callerId, busySignal);
            } catch (Exception ignored) {}

            return ResponseEntity.status(HttpStatus.CONFLICT).body(savedBusy);
        }

        CallSession session = new CallSession();
        session.setConversationId(conversationId);
        session.setCallerId(callerId);
        session.setReceiverId(receiverId);
        session.setCallType(callType);
        session.setStatus("RINGING");
        session.setStartedAt(Instant.now());

        userRepository.findById(callerId).ifPresent(u -> {
            session.setCallerName(u.getDisplayName());
            session.setCallerAvatarUrl(u.getAvatarUrl());
        });
        userRepository.findById(receiverId).ifPresent(u -> session.setReceiverName(u.getDisplayName()));

        CallSession saved = callSessionRepository.save(session);

        Map<String, Object> signal = new HashMap<>();
        signal.put("type", "CALL_INCOMING");
        signal.put("callSession", saved);
        signal.put("conversationId", conversationId.toString());

        try {
            messagingTemplate.convertAndSend("/topic/call.user." + receiverId, signal);
            messagingTemplate.convertAndSend("/topic/call." + conversationId, signal);
        } catch (Exception ignored) {}

        return ResponseEntity.ok(saved);
    }

    @PostMapping("/{id}/accept")
    public ResponseEntity<?> acceptCall(@PathVariable UUID id) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        return callSessionRepository.findById(id).map(session -> {
            if (!userId.equals(session.getReceiverId()) && !userId.equals(session.getCallerId())) {
                return ResponseEntity.status(HttpStatus.FORBIDDEN).build();
            }
            session.setStatus("ACCEPTED");
            Instant now = Instant.now();
            session.setAnsweredAt(now);
            if (session.getStartedAt() == null) {
                session.setStartedAt(now);
            }
            CallSession saved = callSessionRepository.save(session);

            Map<String, Object> signal = new HashMap<>();
            signal.put("type", "CALL_ACCEPT");
            signal.put("callSession", saved);
            signal.put("conversationId", saved.getConversationId().toString());

            try {
                messagingTemplate.convertAndSend("/topic/call.user." + saved.getCallerId(), signal);
                messagingTemplate.convertAndSend("/topic/call." + saved.getConversationId(), signal);
            } catch (Exception ignored) {}

            return ResponseEntity.ok(saved);
        }).orElse(ResponseEntity.notFound().build());
    }

    @PostMapping("/{id}/reject")
    public ResponseEntity<?> rejectCall(@PathVariable UUID id) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        return callSessionRepository.findById(id).map(session -> {
            if (!userId.equals(session.getReceiverId()) && !userId.equals(session.getCallerId())) {
                return ResponseEntity.status(HttpStatus.FORBIDDEN).build();
            }
            session.setStatus("REJECTED");
            session.setTerminationReason("REJECTED");
            session.setEndedAt(Instant.now());
            CallSession saved = callSessionRepository.save(session);

            Map<String, Object> signal = new HashMap<>();
            signal.put("type", "CALL_REJECT");
            signal.put("callSession", saved);
            signal.put("conversationId", saved.getConversationId().toString());

            try {
                messagingTemplate.convertAndSend("/topic/call.user." + saved.getCallerId(), signal);
                messagingTemplate.convertAndSend("/topic/call." + saved.getConversationId(), signal);
            } catch (Exception ignored) {}

            return ResponseEntity.ok(saved);
        }).orElse(ResponseEntity.notFound().build());
    }

    @PostMapping("/{id}/cancel")
    public ResponseEntity<?> cancelCall(@PathVariable UUID id) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        return callSessionRepository.findById(id).map(session -> {
            if (!userId.equals(session.getCallerId()) && !userId.equals(session.getReceiverId())) {
                return ResponseEntity.status(HttpStatus.FORBIDDEN).build();
            }
            session.setStatus("CANCELLED");
            session.setTerminationReason("CANCELLED");
            session.setEndedAt(Instant.now());
            CallSession saved = callSessionRepository.save(session);

            Map<String, Object> signal = new HashMap<>();
            signal.put("type", "CALL_CANCEL");
            signal.put("callSession", saved);
            signal.put("conversationId", saved.getConversationId().toString());

            try {
                messagingTemplate.convertAndSend("/topic/call.user." + saved.getReceiverId(), signal);
                messagingTemplate.convertAndSend("/topic/call." + saved.getConversationId(), signal);
            } catch (Exception ignored) {}

            return ResponseEntity.ok(saved);
        }).orElse(ResponseEntity.notFound().build());
    }

    @PostMapping("/{id}/timeout")
    public ResponseEntity<?> timeoutCall(@PathVariable UUID id) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        return callSessionRepository.findById(id).map(session -> {
            if (!userId.equals(session.getCallerId()) && !userId.equals(session.getReceiverId())) {
                return ResponseEntity.status(HttpStatus.FORBIDDEN).build();
            }
            session.setStatus("MISSED");
            session.setTerminationReason("TIMEOUT");
            session.setEndedAt(Instant.now());
            CallSession saved = callSessionRepository.save(session);

            Map<String, Object> signal = new HashMap<>();
            signal.put("type", "CALL_TIMEOUT");
            signal.put("callSession", saved);
            signal.put("conversationId", saved.getConversationId().toString());

            try {
                messagingTemplate.convertAndSend("/topic/call.user." + saved.getCallerId(), signal);
                messagingTemplate.convertAndSend("/topic/call.user." + saved.getReceiverId(), signal);
                messagingTemplate.convertAndSend("/topic/call." + saved.getConversationId(), signal);
            } catch (Exception ignored) {}

            return ResponseEntity.ok(saved);
        }).orElse(ResponseEntity.notFound().build());
    }

    @PostMapping("/{id}/end")
    public ResponseEntity<?> endCall(@PathVariable UUID id, @RequestBody(required = false) Map<String, Object> payload) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        return callSessionRepository.findById(id).map(session -> {
            if (!userId.equals(session.getCallerId()) && !userId.equals(session.getReceiverId())) {
                return ResponseEntity.status(HttpStatus.FORBIDDEN).build();
            }
            session.setStatus("ENDED");
            if (session.getTerminationReason() == null) {
                session.setTerminationReason("NORMAL");
            }
            Instant now = Instant.now();
            session.setEndedAt(now);

            Instant startTime = session.getAnsweredAt() != null ? session.getAnsweredAt() : session.getStartedAt();
            if (startTime != null) {
                int duration = (int) Duration.between(startTime, now).getSeconds();
                session.setDurationSeconds(Math.max(0, duration));
            }
            CallSession saved = callSessionRepository.save(session);

            int dur = saved.getDurationSeconds();
            String durStr = String.format("%02d:%02d", dur / 60, dur % 60);
            String icon = "VIDEO".equalsIgnoreCase(saved.getCallType()) ? "🎥 Video call" : "📞 Audio call";
            Message sysMsg = new Message();
            sysMsg.setConversationId(saved.getConversationId());
            sysMsg.setSenderId(saved.getCallerId());
            sysMsg.setSenderName("System");
            sysMsg.setContent(icon + " ended • " + durStr);
            sysMsg.setType("SYSTEM");
            sysMsg.setCreatedAt(Instant.now());
            messageRepository.save(sysMsg);

            Map<String, Object> signal = new HashMap<>();
            signal.put("type", "CALL_END");
            signal.put("callSession", saved);
            signal.put("conversationId", saved.getConversationId().toString());

            try {
                messagingTemplate.convertAndSend("/topic/call.user." + saved.getCallerId(), signal);
                messagingTemplate.convertAndSend("/topic/call.user." + saved.getReceiverId(), signal);
                messagingTemplate.convertAndSend("/topic/call." + saved.getConversationId(), signal);
                messagingTemplate.convertAndSend("/topic/conversation." + saved.getConversationId(), sysMsg);
            } catch (Exception ignored) {}

            return ResponseEntity.ok(saved);
        }).orElse(ResponseEntity.notFound().build());
    }

    @GetMapping("/{id}")
    public ResponseEntity<?> getCallSession(@PathVariable UUID id) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        return callSessionRepository.findById(id)
                .map(s -> (userId.equals(s.getCallerId()) || userId.equals(s.getReceiverId()))
                        ? ResponseEntity.ok(s)
                        : ResponseEntity.status(HttpStatus.FORBIDDEN).build())
                .orElse(ResponseEntity.notFound().build());
    }

    @GetMapping("/active")
    public ResponseEntity<?> getActiveCall() {
        UUID uid = SecurityUtils.requireCurrentUserId();
        List<CallSession> active = callSessionRepository.findActiveSessionsForUser(
                uid, List.of("RINGING", "ACCEPTED", "CONNECTED"));
        if (!active.isEmpty()) {
            return ResponseEntity.ok(active.get(0));
        }
        return ResponseEntity.ok(Collections.emptyMap());
    }

    @GetMapping(value = {"/turn-credentials", "/ice-servers"})
    public ResponseEntity<List<Map<String, Object>>> getTurnCredentials(@RequestParam(required = false) String userId) {
        UUID authUid = SecurityUtils.getCurrentUserIdOrNull();
        List<Map<String, Object>> iceServers = new ArrayList<>();

        String host = (coturnHost != null && !coturnHost.isBlank()) ? coturnHost.trim() : System.getenv().getOrDefault("COTURN_HOST", "");
        String port = (coturnPort != null && !coturnPort.isBlank()) ? coturnPort.trim() : System.getenv().getOrDefault("COTURN_PORT", "3478");
        String tlsPort = (coturnTlsPort != null && !coturnTlsPort.isBlank()) ? coturnTlsPort.trim() : System.getenv().getOrDefault("COTURN_TLS_PORT", "5349");
        String secret = (coturnSecret != null && !coturnSecret.isBlank()) ? coturnSecret.trim() : System.getenv().getOrDefault("COTURN_SECRET", "");

        if (!host.isBlank()) {
            Map<String, Object> selfStun = new HashMap<>();
            selfStun.put("urls", List.of("stun:" + host + ":" + port));
            iceServers.add(selfStun);

            if (!secret.isBlank()) {
                long expiryTimestamp = Instant.now().getEpochSecond() + 86400;
                String safeUser = authUid != null ? authUid.toString() : ((userId != null && !userId.isBlank()) ? userId : UUID.randomUUID().toString().substring(0, 8));
                String ephemeralUsername = expiryTimestamp + ":" + safeUser;
                String ephemeralPassword = calculateHmacSha1(ephemeralUsername, secret);

                if (ephemeralPassword != null && !ephemeralPassword.isEmpty()) {
                    Map<String, Object> turnUdp = new HashMap<>();
                    turnUdp.put("urls", List.of("turn:" + host + ":" + port + "?transport=udp"));
                    turnUdp.put("username", ephemeralUsername);
                    turnUdp.put("credential", ephemeralPassword);
                    iceServers.add(turnUdp);

                    Map<String, Object> turnTcp = new HashMap<>();
                    turnTcp.put("urls", List.of("turn:" + host + ":" + port + "?transport=tcp"));
                    turnTcp.put("username", ephemeralUsername);
                    turnTcp.put("credential", ephemeralPassword);
                    iceServers.add(turnTcp);

                    Map<String, Object> turnTls = new HashMap<>();
                    turnTls.put("urls", List.of("turns:" + host + ":" + tlsPort + "?transport=tcp"));
                    turnTls.put("username", ephemeralUsername);
                    turnTls.put("credential", ephemeralPassword);
                    iceServers.add(turnTls);
                }
            }
        }

        Map<String, Object> fallbackStun = new HashMap<>();
        fallbackStun.put("urls", List.of("stun:stun.l.google.com:19302", "stun:stun1.l.google.com:19302"));
        iceServers.add(fallbackStun);

        return ResponseEntity.ok(iceServers);
    }

    @GetMapping("/history")
    public ResponseEntity<List<CallSession>> getCallHistory() {
        UUID uid = SecurityUtils.requireCurrentUserId();
        return ResponseEntity.ok(callSessionRepository.findByCallerIdOrReceiverIdOrderByCreatedAtDesc(uid, uid));
    }

    @MessageMapping("/call.signal")
    public void handleWebRtcSignal(@Payload Map<String, Object> signal, Principal principal) {
        if (signal == null || principal == null || principal.getName() == null) return;

        UUID senderId;
        try {
            senderId = UUID.fromString(principal.getName());
        } catch (IllegalArgumentException e) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Invalid WebSocket principal");
        }

        String targetUserId = (String) signal.get("targetUserId");
        String conversationId = (String) signal.get("conversationId");
        String type = (String) signal.get("type");
        if (type == null) return;

        if (conversationId != null && !conversationId.isBlank()) {
            UUID convId = UUID.fromString(conversationId.trim());
            membershipService.requireMembership(convId, senderId);
        }

        Map<String, Object> enriched = new HashMap<>(signal);
        enriched.put("senderId", senderId.toString());

        if (targetUserId != null && !targetUserId.isBlank()) {
            messagingTemplate.convertAndSend("/topic/call.user." + targetUserId, enriched);
        }
        if (conversationId != null && !conversationId.isBlank()) {
            messagingTemplate.convertAndSend("/topic/call." + conversationId, enriched);
        }
    }

    private String calculateHmacSha1(String data, String key) {
        try {
            SecretKeySpec signingKey = new SecretKeySpec(key.getBytes(StandardCharsets.UTF_8), "HmacSHA1");
            Mac mac = Mac.getInstance("HmacSHA1");
            mac.init(signingKey);
            byte[] rawHmac = mac.doFinal(data.getBytes(StandardCharsets.UTF_8));
            return Base64.getEncoder().encodeToString(rawHmac);
        } catch (Exception e) {
            return null;
        }
    }
}
