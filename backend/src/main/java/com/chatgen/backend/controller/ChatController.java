package com.chatgen.backend.controller;

import com.chatgen.backend.config.SecurityUtils;
import com.chatgen.backend.model.Conversation;
import com.chatgen.backend.model.ConversationMember;
import com.chatgen.backend.model.Message;
import com.chatgen.backend.repository.*;
import com.chatgen.backend.service.*;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.messaging.handler.annotation.MessageMapping;
import org.springframework.messaging.handler.annotation.Payload;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

import java.nio.charset.StandardCharsets;
import java.security.Principal;
import java.time.Duration;
import java.time.Instant;
import java.util.*;

@RestController
@RequestMapping("/api/chat")
public class ChatController {

    private final ConversationRepository conversationRepository;
    private final ConversationMemberRepository memberRepository;
    private final MessageRepository messageRepository;
    private final MessageReadReceiptRepository readReceiptRepository;
    private final UserRepository userRepository;
    private final FileRepository fileRepository;
    private final SafetyAnalyzerService safetyAnalyzerService;
    private final SimpMessagingTemplate messagingTemplate;
    private final CloudinaryService cloudinaryService;
    private final ConversationMembershipService membershipService;
    private final ChatPreferenceService preferenceService;
    private final MessageInteractionService interactionService;
    private final ChatSearchService searchService;

    public ChatController(
            ConversationRepository conversationRepository,
            ConversationMemberRepository memberRepository,
            MessageRepository messageRepository,
            MessageReadReceiptRepository readReceiptRepository,
            UserRepository userRepository,
            FileRepository fileRepository,
            SafetyAnalyzerService safetyAnalyzerService,
            SimpMessagingTemplate messagingTemplate,
            CloudinaryService cloudinaryService,
            ConversationMembershipService membershipService,
            ChatPreferenceService preferenceService,
            MessageInteractionService interactionService,
            ChatSearchService searchService
    ) {
        this.conversationRepository = conversationRepository;
        this.memberRepository = memberRepository;
        this.messageRepository = messageRepository;
        this.readReceiptRepository = readReceiptRepository;
        this.userRepository = userRepository;
        this.fileRepository = fileRepository;
        this.safetyAnalyzerService = safetyAnalyzerService;
        this.messagingTemplate = messagingTemplate;
        this.cloudinaryService = cloudinaryService;
        this.membershipService = membershipService;
        this.preferenceService = preferenceService;
        this.interactionService = interactionService;
        this.searchService = searchService;
    }

    private UUID parseOrGenerateUuid(String raw) {
        if (raw == null || raw.isBlank()) {
            return UUID.randomUUID();
        }
        try {
            return UUID.fromString(raw.trim());
        } catch (IllegalArgumentException e) {
            return UUID.nameUUIDFromBytes(raw.trim().getBytes(StandardCharsets.UTF_8));
        }
    }

    private UUID parseUuidOrBadRequest(String raw, String field) {
        if (raw == null || raw.isBlank()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, field + " is required");
        }
        try {
            return UUID.fromString(raw.trim());
        } catch (IllegalArgumentException e) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid UUID for " + field);
        }
    }

    private UUID resolvePrincipalUserId(Principal principal) {
        if (principal == null || principal.getName() == null) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "WebSocket authentication required");
        }
        try {
            return UUID.fromString(principal.getName());
        } catch (IllegalArgumentException e) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Invalid WebSocket principal");
        }
    }

    @GetMapping("/conversations")
    public ResponseEntity<List<Conversation>> getConversations(
            @RequestParam(required = false, defaultValue = "true") boolean includeArchived
    ) {
        UUID uid = SecurityUtils.requireCurrentUserId();
        List<Conversation> visible = conversationRepository.findVisibleForUser(uid, uid.toString())
                .stream()
                .filter(c -> membershipService.isMember(c, uid))
                .toList();

        List<Conversation> formatted = new ArrayList<>(visible.size());
        for (Conversation conv : visible) {
            ensureParticipantMetadata(conv);
            formatted.add(formatForViewer(conv, uid));
        }
        formatted = preferenceService.enrichAndSortConversations(formatted, uid);
        if (!includeArchived) {
            formatted = formatted.stream().filter(c -> !c.isArchived()).toList();
        }

        return ResponseEntity.ok()
                .header(HttpHeaders.CACHE_CONTROL, "no-cache, no-store, must-revalidate")
                .header(HttpHeaders.PRAGMA, "no-cache")
                .header(HttpHeaders.EXPIRES, "0")
                .body(formatted);
    }

    @PostMapping("/conversations")
    @Transactional
    public ResponseEntity<Conversation> createConversation(@RequestBody Map<String, Object> payload) {
        UUID callerId = SecurityUtils.requireCurrentUserId();
        boolean isGroup = Boolean.parseBoolean(String.valueOf(payload.getOrDefault("isGroup", "false")));

        UUID p1 = callerId;
        UUID p2 = payload.get("participant2Id") != null
                ? parseOrGenerateUuid(payload.get("participant2Id").toString())
                : null;
        if (p2 == null && payload.get("participant1Id") != null) {
            UUID candidate = parseOrGenerateUuid(payload.get("participant1Id").toString());
            if (!candidate.equals(callerId)) {
                p2 = candidate;
            }
        }

        if (!isGroup && p2 != null) {
            Optional<Conversation> existing1 = conversationRepository.findFirstByParticipant1IdAndParticipant2Id(p1, p2);
            if (existing1.isPresent()) {
                Conversation c = existing1.get();
                ensureParticipantMetadata(c);
                preferenceService.ensureAllParticipantRows(c);
                Conversation view = preferenceService.enrichAndSortConversations(List.of(formatForViewer(c, callerId)), callerId).get(0);
                return ResponseEntity.ok()
                        .header(HttpHeaders.CACHE_CONTROL, "no-cache, no-store, must-revalidate")
                        .body(view);
            }

            Optional<Conversation> existing2 = conversationRepository.findFirstByParticipant1IdAndParticipant2Id(p2, p1);
            if (existing2.isPresent()) {
                Conversation c = existing2.get();
                ensureParticipantMetadata(c);
                preferenceService.ensureAllParticipantRows(c);
                Conversation view = preferenceService.enrichAndSortConversations(List.of(formatForViewer(c, callerId)), callerId).get(0);
                return ResponseEntity.ok()
                        .header(HttpHeaders.CACHE_CONTROL, "no-cache, no-store, must-revalidate")
                        .body(view);
            }
        }

        Conversation conversation = new Conversation();
        conversation.setTitle(payload.get("title") != null ? payload.get("title").toString() : "Chat");
        conversation.setIsGroup(isGroup);
        if (payload.get("avatarUrl") != null) conversation.setAvatarUrl(payload.get("avatarUrl").toString());
        conversation.setCreatedBy(callerId);
        conversation.setParticipant1Id(p1);
        conversation.setParticipant2Id(isGroup ? null : p2);
        if (isGroup) {
            List<String> memberList = new ArrayList<>();
            memberList.add(callerId.toString());
            if (payload.get("memberIds") instanceof List<?> rawMembers) {
                for (Object m : rawMembers) {
                    if (m != null && !m.toString().isBlank()) {
                        UUID memberUuid = parseUuidOrBadRequest(m.toString(), "memberIds");
                        String mStr = memberUuid.toString();
                        if (!memberList.contains(mStr)) memberList.add(mStr);
                    }
                }
            }
            conversation.setGroupAdminIds(callerId.toString());
            conversation.setParticipantIds(String.join(",", memberList));
        }
        if (payload.get("participant2Name") != null) conversation.setParticipant2Name(payload.get("participant2Name").toString());
        if (payload.get("participant2Avatar") != null) conversation.setParticipant2Avatar(payload.get("participant2Avatar").toString());

        userRepository.findById(p1).ifPresent(u -> {
            conversation.setParticipant1Name(u.getDisplayName());
            conversation.setParticipant1Avatar(u.getAvatarUrl());
        });
        if (!isGroup && p2 != null) {
            userRepository.findById(p2).ifPresent(u -> {
                conversation.setParticipant2Name(u.getDisplayName());
                if (conversation.getParticipant2Avatar() == null) {
                    conversation.setParticipant2Avatar(u.getAvatarUrl());
                }
            });
        }

        conversation.setCreatedAt(Instant.now());
        conversation.setLastMessageAt(Instant.now());
        Conversation saved = conversationRepository.save(conversation);
        preferenceService.ensureAllParticipantRows(saved);

        Conversation view = preferenceService.enrichAndSortConversations(List.of(formatForViewer(saved, callerId)), callerId).get(0);
        return ResponseEntity.ok()
                .header(HttpHeaders.CACHE_CONTROL, "no-cache, no-store, must-revalidate")
                .body(view);
    }

    @PutMapping("/conversations/{id}/pin")
    public ResponseEntity<?> pinConversation(
            @PathVariable UUID id,
            @RequestBody(required = false) Map<String, Object> payload
    ) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        boolean pinned = payload == null || !payload.containsKey("pinned") || Boolean.parseBoolean(String.valueOf(payload.get("pinned")));
        ConversationMember pref = preferenceService.setPinned(id, userId, pinned);
        return ResponseEntity.ok(Map.of(
                "conversationId", id.toString(),
                "isPinned", pref.getPinned(),
                "pinnedAt", pref.getPinnedAt() != null ? pref.getPinnedAt().toString() : ""
        ));
    }

    @GetMapping("/conversations/{id}/pinned-messages")
    public ResponseEntity<List<Message>> getPinnedMessages(@PathVariable UUID id) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        membershipService.requireMembership(id, userId);
        String uidStr = userId.toString();
        List<Message> pinned = messageRepository
                .findByConversationIdAndIsPinnedTrueAndIsDeletedFalseOrderByPinnedAtDesc(id)
                .stream()
                .filter(m -> !m.getDeletedForUserIds().contains(uidStr))
                .toList();
        interactionService.enrichMessages(pinned);
        return ResponseEntity.ok()
                .header(HttpHeaders.CACHE_CONTROL, "no-cache, no-store, must-revalidate")
                .body(pinned);
    }

    @PutMapping("/conversations/{id}/pin-message")
    @Transactional
    public ResponseEntity<?> pinMessageInConversation(
            @PathVariable UUID id,
            @RequestBody(required = false) Map<String, Object> payload
    ) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        Conversation conv = membershipService.requireMembership(id, userId);
        if (Boolean.TRUE.equals(conv.getIsGroup()) && !membershipService.isGroupAdmin(conv, userId)) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN)
                    .body(Map.of("error", "Only group admins can pin or unpin messages."));
        }

        UUID targetMessageId = null;
        boolean pinnedFlag = payload == null || !payload.containsKey("pinned")
                || Boolean.parseBoolean(String.valueOf(payload.get("pinned")));

        if (payload != null && payload.get("messageId") != null && !payload.get("messageId").toString().isBlank()) {
            targetMessageId = parseUuidOrBadRequest(payload.get("messageId").toString(), "messageId");
            Message msg = messageRepository.findById(targetMessageId)
                    .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Message not found"));
            if (!id.equals(msg.getConversationId())) {
                throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Message does not belong to this conversation");
            }
            if (Boolean.TRUE.equals(msg.getIsDeleted())) {
                throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Deleted messages cannot be pinned");
            }
            msg.setIsPinned(pinnedFlag);
            msg.setPinnedAt(pinnedFlag ? Instant.now() : null);
            msg.setPinnedById(pinnedFlag ? userId : null);
            messageRepository.save(msg);
        } else {
            List<Message> existingPinned = messageRepository
                    .findByConversationIdAndIsPinnedTrueAndIsDeletedFalseOrderByPinnedAtDesc(id);
            for (Message pm : existingPinned) {
                pm.setIsPinned(false);
                pm.setPinnedAt(null);
                pm.setPinnedById(null);
            }
            if (!existingPinned.isEmpty()) {
                messageRepository.saveAll(existingPinned);
            }
            pinnedFlag = false;
        }

        List<Message> remainingPinned = messageRepository
                .findByConversationIdAndIsPinnedTrueAndIsDeletedFalseOrderByPinnedAtDesc(id);
        UUID latestPinnedId = remainingPinned.isEmpty() ? null : remainingPinned.get(0).getId();
        conv.setPinnedMessageId(latestPinnedId);
        conversationRepository.save(conv);
        interactionService.enrichMessages(remainingPinned);

        Map<String, Object> event = new HashMap<>();
        event.put("action", "MESSAGE_PINNED");
        event.put("conversationId", id.toString());
        event.put("messageId", targetMessageId != null ? targetMessageId.toString() : "");
        event.put("isPinned", pinnedFlag);
        event.put("pinnedMessageId", latestPinnedId != null ? latestPinnedId.toString() : "");
        event.put("pinnedMessages", remainingPinned);
        try {
            messagingTemplate.convertAndSend("/topic/conversation." + id, event);
        } catch (Exception ignored) {}
        for (UUID pid : membershipService.getParticipantUserIds(conv)) {
            try {
                messagingTemplate.convertAndSend("/topic/user." + pid, event);
            } catch (Exception ignored) {}
        }

        return ResponseEntity.ok(Map.of(
                "conversationId", id.toString(),
                "messageId", targetMessageId != null ? targetMessageId.toString() : "",
                "isPinned", pinnedFlag,
                "pinnedMessageId", latestPinnedId != null ? latestPinnedId.toString() : "",
                "pinnedCount", remainingPinned.size()
        ));
    }

    @GetMapping("/conversations/{id}/appearance")
    public ResponseEntity<Map<String, Object>> getConversationAppearance(@PathVariable UUID id) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        return ResponseEntity.ok(preferenceService.getAppearance(id, userId));
    }

    @PutMapping("/conversations/{id}/appearance")
    public ResponseEntity<?> updateConversationAppearance(
            @PathVariable UUID id,
            @RequestBody(required = false) Map<String, Object> payload
    ) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        String wallpaperType = payload != null && payload.get("wallpaperType") != null
                ? payload.get("wallpaperType").toString()
                : "DEFAULT";
        String wallpaperValue = payload != null && payload.get("wallpaperValue") != null
                ? payload.get("wallpaperValue").toString()
                : null;
        String chatAccentColor = payload != null && payload.get("chatAccentColor") != null
                ? payload.get("chatAccentColor").toString()
                : null;
        try {
            return ResponseEntity.ok(preferenceService.setAppearance(id, userId, wallpaperType, wallpaperValue, chatAccentColor));
        } catch (IllegalArgumentException e) {
            return ResponseEntity.badRequest().body(Map.of("error", e.getMessage()));
        }
    }

    @DeleteMapping("/conversations/{id}/appearance")
    public ResponseEntity<Map<String, Object>> resetConversationAppearance(@PathVariable UUID id) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        return ResponseEntity.ok(preferenceService.resetAppearance(id, userId));
    }

    @PutMapping("/conversations/{id}/mute")
    public ResponseEntity<?> muteConversation(
            @PathVariable UUID id,
            @RequestBody(required = false) Map<String, Object> payload
    ) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        boolean muted = payload == null || !payload.containsKey("muted") || Boolean.parseBoolean(String.valueOf(payload.get("muted")));
        Integer durationMinutes = null;
        if (payload != null && payload.get("durationMinutes") != null) {
            try {
                durationMinutes = Integer.parseInt(payload.get("durationMinutes").toString());
            } catch (NumberFormatException ignored) {}
        }
        ConversationMember pref = preferenceService.setMuted(id, userId, muted, durationMinutes);
        Map<String, Object> resp = new LinkedHashMap<>();
        resp.put("conversationId", id.toString());
        resp.put("isMuted", pref.isCurrentlyMuted());
        resp.put("mutedUntil", pref.getMutedUntil());
        return ResponseEntity.ok(resp);
    }

    @PutMapping("/conversations/{id}/archive")
    public ResponseEntity<?> archiveConversation(
            @PathVariable UUID id,
            @RequestBody(required = false) Map<String, Object> payload
    ) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        boolean archived = payload == null || !payload.containsKey("archived") || Boolean.parseBoolean(String.valueOf(payload.get("archived")));
        ConversationMember pref = preferenceService.setArchived(id, userId, archived);
        Map<String, Object> resp = new LinkedHashMap<>();
        resp.put("conversationId", id.toString());
        resp.put("isArchived", pref.getArchived());
        resp.put("archivedAt", pref.getArchivedAt());
        return ResponseEntity.ok(resp);
    }

    @PostMapping("/conversations/{id}/delivered")
    public ResponseEntity<?> markConversationDelivered(@PathVariable UUID id) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        return ResponseEntity.ok(interactionService.markConversationDelivered(id, userId));
    }

    @PostMapping("/conversations/{id}/read")
    public ResponseEntity<?> markConversationRead(
            @PathVariable UUID id,
            @RequestBody(required = false) Map<String, Object> payload
    ) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        List<UUID> messageIds = null;
        if (payload != null && payload.get("messageIds") instanceof List<?> rawList) {
            messageIds = new ArrayList<>();
            for (Object item : rawList) {
                if (item != null) {
                    try {
                        messageIds.add(UUID.fromString(item.toString()));
                    } catch (IllegalArgumentException ignored) {}
                }
            }
        }
        return ResponseEntity.ok(interactionService.markConversationRead(id, userId, messageIds));
    }

    @DeleteMapping("/conversations/{id}")
    @Transactional
    public ResponseEntity<?> deleteConversation(@PathVariable String id) {
        UUID callerId = SecurityUtils.requireCurrentUserId();
        UUID convId = parseUuidOrBadRequest(id, "id");
        Conversation conv = membershipService.requireMembership(convId, callerId);
        if (Boolean.TRUE.equals(conv.getIsGroup()) && !membershipService.isGroupAdmin(conv, callerId)) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN)
                    .body(Map.of("error", "Only group admins can delete this group."));
        }

        List<Message> msgs = messageRepository.findByConversationIdOrderByCreatedAtAsc(convId);
        if (!msgs.isEmpty()) {
            for (Message m : msgs) {
                String pubId = m.getMediaPublicId();
                boolean shared = pubId != null && !pubId.isBlank()
                        && (messageRepository.countByMediaPublicIdAndIsDeletedFalse(pubId) > 1
                        || fileRepository.countByCloudinaryPublicIdAndIsDeletedFalse(pubId) > 1);
                if (!shared) {
                    if (pubId != null && !pubId.isBlank()) {
                        cloudinaryService.deleteFile(pubId);
                    } else if (m.getMediaUrl() != null && !m.getMediaUrl().isBlank()
                            && !m.getMediaUrl().startsWith("/api/files/")) {
                        cloudinaryService.deleteFileByUrl(m.getMediaUrl());
                    }
                }
            }
            readReceiptRepository.deleteByConversationId(convId);
            messageRepository.deleteAll(msgs);
        }
        if (fileRepository != null) {
            fileRepository.findByConversationIdAndIsDeletedFalseOrderByCreatedAtDesc(convId).forEach(f -> {
                f.setIsDeleted(true);
                f.setUpdatedAt(Instant.now());
                fileRepository.save(f);
            });
        }
        if (conv.getAvatarUrl() != null && !conv.getAvatarUrl().isBlank()) {
            cloudinaryService.deleteFileByUrl(conv.getAvatarUrl());
        }
        memberRepository.deleteByConversationId(convId);
        conversationRepository.delete(conv);

        return ResponseEntity.ok()
                .header(HttpHeaders.CACHE_CONTROL, "no-cache, no-store, must-revalidate")
                .body(Map.of("success", true, "message", "Conversation deleted successfully"));
    }

    @GetMapping("/conversations/{id}/messages")
    public ResponseEntity<List<Message>> getMessages(@PathVariable String id) {
        UUID callerId = SecurityUtils.requireCurrentUserId();
        UUID convId = parseUuidOrBadRequest(id, "id");
        membershipService.requireMembership(convId, callerId);

        List<Message> messages = messageRepository.findByConversationIdOrderByCreatedAtAsc(convId);
        String uidStr = callerId.toString();
        List<Message> filtered = new ArrayList<>(messages.size());
        for (Message m : messages) {
            if (!m.getDeletedForUserIds().contains(uidStr)) {
                filtered.add(m);
            }
        }
        interactionService.enrichMessages(filtered);

        return ResponseEntity.ok()
                .header(HttpHeaders.CACHE_CONTROL, "no-cache, no-store, must-revalidate")
                .header(HttpHeaders.PRAGMA, "no-cache")
                .header(HttpHeaders.EXPIRES, "0")
                .body(filtered);
    }

    @GetMapping("/conversations/{id}/messages/paged")
    public ResponseEntity<Map<String, Object>> getMessagesPaged(
            @PathVariable String id,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "40") int size
    ) {
        UUID callerId = SecurityUtils.requireCurrentUserId();
        UUID convId = parseUuidOrBadRequest(id, "id");
        membershipService.requireMembership(convId, callerId);

        int safePage = Math.max(0, page);
        int safeSize = Math.min(100, Math.max(1, size));
        Page<Message> resultPage = messageRepository.findPagedByConversationId(
                convId, callerId.toString(), PageRequest.of(safePage, safeSize));

        List<Message> chronological = new ArrayList<>(resultPage.getContent());
        Collections.reverse(chronological);
        interactionService.enrichMessages(chronological);

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("content", chronological);
        response.put("page", resultPage.getNumber());
        response.put("size", resultPage.getSize());
        response.put("totalElements", resultPage.getTotalElements());
        response.put("totalPages", resultPage.getTotalPages());
        response.put("hasNext", resultPage.hasNext());
        return ResponseEntity.ok()
                .header(HttpHeaders.CACHE_CONTROL, "no-cache, no-store, must-revalidate")
                .body(response);
    }

    @PutMapping("/messages/{id}")
    public ResponseEntity<?> editMessage(@PathVariable UUID id, @RequestBody Map<String, Object> payload) {
        UUID callerId = SecurityUtils.requireCurrentUserId();
        return messageRepository.findById(id).map(message -> {
            membershipService.requireMembership(message.getConversationId(), callerId);
            if (Boolean.TRUE.equals(message.getIsDeleted())) {
                return ResponseEntity.badRequest()
                        .body(Map.of("error", "Deleted messages cannot be edited."));
            }
            if (!callerId.equals(message.getSenderId())) {
                return ResponseEntity.status(HttpStatus.FORBIDDEN)
                        .body(Map.of("error", "Only the original sender can edit this message."));
            }

            if (message.getCreatedAt() != null) {
                long minutesElapsed = Duration.between(message.getCreatedAt(), Instant.now()).toMinutes();
                if (minutesElapsed >= 5) {
                    return ResponseEntity.status(HttpStatus.BAD_REQUEST)
                            .body(Map.of("error", "Messages can only be edited within 5 minutes of sending."));
                }
            }

            String newContent = payload.getOrDefault("content", "").toString();
            if (newContent.isBlank()) {
                return ResponseEntity.badRequest().body(Map.of("error", "Message content cannot be empty."));
            }

            message.setContent(newContent);
            message.setIsEdited(true);
            message.setEditedAt(Instant.now());
            Message saved = messageRepository.save(message);
            interactionService.enrichMessages(List.of(saved));

            Map<String, Object> event = new HashMap<>();
            event.put("action", "EDIT_MESSAGE");
            event.put("message", saved);
            try {
                messagingTemplate.convertAndSend("/topic/conversation." + saved.getConversationId(), event);
            } catch (Exception ignored) {}

            return ResponseEntity.ok(saved);
        }).orElse(ResponseEntity.notFound().build());
    }

    @DeleteMapping("/messages/{id}/me")
    public ResponseEntity<?> deleteMessageForMe(@PathVariable UUID id) {
        UUID callerId = SecurityUtils.requireCurrentUserId();
        String userId = callerId.toString();
        return messageRepository.findById(id).map(message -> {
            membershipService.requireMembership(message.getConversationId(), callerId);
            String current = message.getDeletedForUserIds();
            if (!current.contains(userId)) {
                message.setDeletedForUserIds(current.isEmpty() ? userId : current + "," + userId);
                messageRepository.save(message);
            }
            return ResponseEntity.ok(Map.of("success", true, "messageId", id, "action", "DELETE_FOR_ME"));
        }).orElse(ResponseEntity.notFound().build());
    }

    @DeleteMapping("/messages/{id}/everyone")
    @Transactional
    public ResponseEntity<?> deleteMessageForEveryone(@PathVariable UUID id) {
        UUID callerId = SecurityUtils.requireCurrentUserId();
        return ResponseEntity.ok(interactionService.deleteMessageForEveryone(callerId, id));
    }

    @PostMapping("/messages/{id}/reactions")
    public ResponseEntity<?> reactToMessage(
            @PathVariable UUID id,
            @RequestBody Map<String, Object> payload
    ) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        String emoji = payload.get("emoji") != null ? payload.get("emoji").toString() : null;
        String mode = payload.get("mode") != null ? payload.get("mode").toString() : "TOGGLE";
        Message updated = interactionService.reactToMessage(id, userId, emoji, mode);
        return ResponseEntity.ok(updated);
    }

    @DeleteMapping("/messages/{id}/reactions")
    public ResponseEntity<?> removeReaction(
            @PathVariable UUID id,
            @RequestParam String emoji
    ) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        Message updated = interactionService.reactToMessage(id, userId, emoji, "REMOVE");
        return ResponseEntity.ok(updated);
    }

    @PostMapping("/messages/forward")
    public ResponseEntity<?> forwardMessages(@RequestBody Map<String, Object> payload) {
        UUID senderId = SecurityUtils.requireCurrentUserId();
        List<UUID> messageIds = parseUuidList(payload.get("messageIds"));
        List<UUID> targetConvIds = parseUuidList(payload.get("targetConversationIds"));
        String clientRequestId = payload.get("clientRequestId") != null ? payload.get("clientRequestId").toString() : null;

        List<Message> forwarded = interactionService.forwardMessages(senderId, messageIds, targetConvIds, clientRequestId);
        return ResponseEntity.ok(Map.of(
                "forwardedCount", forwarded.size(),
                "messages", forwarded
        ));
    }

    @PostMapping("/messages/bulk-delete")
    public ResponseEntity<?> bulkDeleteMessages(@RequestBody Map<String, Object> payload) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        List<UUID> messageIds = parseUuidList(payload.get("messageIds"));
        String scope = payload.get("scope") != null ? payload.get("scope").toString() : "ME";
        return ResponseEntity.ok(interactionService.bulkDeleteMessages(userId, messageIds, scope));
    }

    @GetMapping("/search/conversations")
    public ResponseEntity<?> searchConversations(
            @RequestParam(defaultValue = "") String q,
            @RequestParam(defaultValue = "true") boolean includeArchived,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size
    ) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        return ResponseEntity.ok(searchService.searchConversations(userId, q, includeArchived, page, size));
    }

    @GetMapping("/search/messages")
    public ResponseEntity<?> searchMessages(
            @RequestParam(defaultValue = "") String q,
            @RequestParam(required = false) UUID conversationId,
            @RequestParam(required = false) String from,
            @RequestParam(required = false) String to,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size
    ) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        Instant fromInstant = parseOptionalInstant(from, "from");
        Instant toInstant = parseOptionalInstant(to, "to");
        return ResponseEntity.ok(searchService.searchMessages(userId, q, conversationId, fromInstant, toInstant, page, size));
    }

    @PostMapping("/groups")
    @Transactional
    public ResponseEntity<?> createGroup(@RequestBody Map<String, Object> payload) {
        UUID adminId = SecurityUtils.requireCurrentUserId();
        String title = payload.get("title") != null ? payload.get("title").toString().trim() : "New Group";
        if (title.isEmpty()) title = "New Group";
        String description = payload.get("description") != null ? payload.get("description").toString().trim() : "";
        String avatarUrl = payload.get("avatarUrl") != null ? payload.get("avatarUrl").toString().trim() : "";

        List<String> memberList = new ArrayList<>();
        memberList.add(adminId.toString());
        if (payload.get("memberIds") instanceof List<?> rawMembers) {
            for (Object m : rawMembers) {
                if (m != null && !m.toString().isBlank()) {
                    UUID memberUuid = parseUuidOrBadRequest(m.toString(), "memberIds");
                    if (!userRepository.existsById(memberUuid)) {
                        throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Member user not found: " + memberUuid);
                    }
                    String mStr = memberUuid.toString();
                    if (!memberList.contains(mStr)) {
                        memberList.add(mStr);
                    }
                }
            }
        }

        Conversation group = new Conversation();
        group.setTitle(title);
        group.setDescription(description);
        group.setAvatarUrl(avatarUrl.isBlank() ? null : avatarUrl);
        group.setIsGroup(true);
        group.setCreatedBy(adminId);
        group.setParticipant1Id(adminId);
        group.setGroupAdminIds(adminId.toString());
        group.setParticipantIds(String.join(",", memberList));
        group.setCreatedAt(Instant.now());
        group.setLastMessageAt(Instant.now());

        String adminName = "Admin";
        var adminUser = userRepository.findById(adminId);
        if (adminUser.isPresent()) {
            adminName = adminUser.get().getDisplayName();
            group.setParticipant1Name(adminName);
            group.setParticipant1Avatar(adminUser.get().getAvatarUrl());
        } else {
            group.setParticipant1Name(adminName);
        }

        Conversation saved = conversationRepository.save(group);
        preferenceService.ensureAllParticipantRows(saved);

        try {
            Message sysMsg = new Message();
            sysMsg.setConversationId(saved.getId());
            sysMsg.setSenderId(adminId);
            sysMsg.setSenderName("System");
            sysMsg.setContent(adminName + " created the group \"" + title + "\"");
            sysMsg.setType("SYSTEM");
            sysMsg.setCreatedAt(Instant.now());
            Message savedMsg = processAndSaveMessage(sysMsg, saved);

            saved.setLastMessagePreview(savedMsg.getContent());
            conversationRepository.save(saved);
            interactionService.broadcastNewMessage(saved, savedMsg);
        } catch (Exception e) {
            saved.setLastMessagePreview(adminName + " created the group \"" + title + "\"");
            conversationRepository.save(saved);
        }

        preferenceService.enrichAndSortConversations(List.of(saved), adminId);
        broadcastGroupUpdate(saved, Set.of());
        return ResponseEntity.ok()
                .header(HttpHeaders.CACHE_CONTROL, "no-cache, no-store, must-revalidate")
                .body(saved);
    }

    @GetMapping("/groups/{id}/members")
    public ResponseEntity<?> getGroupMembers(@PathVariable String id) {
        UUID callerId = SecurityUtils.requireCurrentUserId();
        UUID convId = parseUuidOrBadRequest(id, "id");
        Conversation conv = membershipService.requireMembership(convId, callerId);

        if (!Boolean.TRUE.equals(conv.getIsGroup())) {
            return ResponseEntity.badRequest().body(Map.of("error", "Conversation is not a group."));
        }
        List<Map<String, Object>> members = new ArrayList<>();

        for (UUID uid : membershipService.getParticipantUserIds(conv)) {
            userRepository.findById(uid).ifPresent(u -> {
                Map<String, Object> m = new HashMap<>();
                m.put("id", u.getId());
                m.put("username", u.getUsername());
                m.put("displayName", u.getDisplayName());
                m.put("avatarUrl", u.getAvatarUrl());
                m.put("statusMessage", u.getStatusMessage());
                m.put("isAdmin", membershipService.isGroupAdmin(conv, u.getId()));
                members.add(m);
            });
        }
        return ResponseEntity.ok(members);
    }

    @PostMapping("/groups/{id}/members")
    @Transactional
    public ResponseEntity<?> addGroupMember(@PathVariable String id, @RequestBody Map<String, Object> payload) {
        UUID requesterUuid = SecurityUtils.requireCurrentUserId();
        UUID convId = parseUuidOrBadRequest(id, "id");
        Conversation conv = membershipService.requireMembership(convId, requesterUuid);

        if (!Boolean.TRUE.equals(conv.getIsGroup())) {
            return ResponseEntity.badRequest().body(Map.of("error", "Conversation is not a group."));
        }
        if (!membershipService.isGroupAdmin(conv, requesterUuid)) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN).body(Map.of("error", "Only group admins can add members."));
        }

        String newUserId = payload.get("userId") != null ? payload.get("userId").toString().trim() : "";
        UUID targetUuid = parseUuidOrBadRequest(newUserId, "userId");
        var targetUser = userRepository.findById(targetUuid)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Target user not found"));

        List<String> tokens = parseCsvTokens(conv.getParticipantIds());
        String targetStr = targetUuid.toString();
        boolean alreadyMember = tokens.stream().anyMatch(t -> t.equalsIgnoreCase(targetStr));
        if (!alreadyMember) {
            tokens.add(targetStr);
            conv.setParticipantIds(String.join(",", tokens));
            conversationRepository.save(conv);
            preferenceService.ensureMemberRow(conv, targetUuid, "MEMBER");

            String addedName = targetUser.getDisplayName();
            String adminName = userRepository.findById(requesterUuid).map(u -> u.getDisplayName()).orElse("Admin");

            Message sysMsg = new Message();
            sysMsg.setConversationId(conv.getId());
            sysMsg.setSenderId(requesterUuid);
            sysMsg.setSenderName("System");
            sysMsg.setContent(adminName + " added " + addedName + " to the group");
            sysMsg.setType("SYSTEM");
            try {
                Message savedMsg = processAndSaveMessage(sysMsg, conv);
                interactionService.broadcastNewMessage(conv, savedMsg);
            } catch (Exception ignored) {}

            broadcastGroupUpdate(conv, Set.of(targetUuid));
        }
        return ResponseEntity.ok(conv);
    }

    @PutMapping("/groups/{id}/members/{userId}/role")
    @Transactional
    public ResponseEntity<?> updateGroupMemberRole(
            @PathVariable String id,
            @PathVariable String userId,
            @RequestBody Map<String, Object> payload
    ) {
        UUID requesterUuid = SecurityUtils.requireCurrentUserId();
        UUID convId = parseUuidOrBadRequest(id, "id");
        UUID targetUuid = parseUuidOrBadRequest(userId, "userId");
        Conversation conv = membershipService.requireMembership(convId, requesterUuid);

        if (!Boolean.TRUE.equals(conv.getIsGroup())) {
            return ResponseEntity.badRequest().body(Map.of("error", "Conversation is not a group."));
        }
        if (!membershipService.isGroupAdmin(conv, requesterUuid)) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN).body(Map.of("error", "Only group admins can manage member roles."));
        }
        if (!membershipService.isMember(conv, targetUuid)) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of("error", "User is not a member of this group."));
        }

        boolean makeAdmin = Boolean.parseBoolean(String.valueOf(payload.getOrDefault("isAdmin", "true")));
        if (!makeAdmin && targetUuid.equals(conv.getCreatedBy())) {
            return ResponseEntity.badRequest().body(Map.of("error", "Group creator cannot be demoted."));
        }

        List<String> adminTokens = parseCsvTokens(conv.getGroupAdminIds());
        String targetStr = targetUuid.toString();
        adminTokens.removeIf(t -> t.equalsIgnoreCase(targetStr));
        if (makeAdmin) {
            adminTokens.add(targetStr);
        }
        conv.setGroupAdminIds(String.join(",", adminTokens));
        conversationRepository.save(conv);

        ConversationMember memberRow = preferenceService.ensureMemberRow(conv, targetUuid, makeAdmin ? "ADMIN" : "MEMBER");
        memberRow.setRole(makeAdmin ? "ADMIN" : "MEMBER");
        memberRepository.save(memberRow);

        broadcastGroupUpdate(conv, Set.of());
        return ResponseEntity.ok(Map.of("success", true, "userId", targetStr, "isAdmin", makeAdmin));
    }

    @DeleteMapping("/groups/{id}/members/{userId}")
    @Transactional
    public ResponseEntity<?> removeGroupMember(
            @PathVariable String id,
            @PathVariable String userId
    ) {
        UUID requesterUuid = SecurityUtils.requireCurrentUserId();
        UUID convId = parseUuidOrBadRequest(id, "id");
        UUID targetUuid = parseUuidOrBadRequest(userId, "userId");
        Conversation conv = membershipService.requireMembership(convId, requesterUuid);
        if (!Boolean.TRUE.equals(conv.getIsGroup())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Members can only be removed from group conversations");
        }

        boolean isLeavingSelf = requesterUuid.equals(targetUuid);
        boolean isAdmin = membershipService.isGroupAdmin(conv, requesterUuid);
        if (!isLeavingSelf && !isAdmin) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN).body(Map.of("error", "Only admins can remove other members."));
        }

        List<String> remaining = parseCsvTokens(conv.getParticipantIds());
        remaining.removeIf(pid -> pid.equalsIgnoreCase(targetUuid.toString()));
        conv.setParticipantIds(String.join(",", remaining));

        List<String> remainingAdmins = parseCsvTokens(conv.getGroupAdminIds());
        remainingAdmins.removeIf(pid -> pid.equalsIgnoreCase(targetUuid.toString()));
        if (targetUuid.equals(conv.getCreatedBy())) {
            conv.setCreatedBy(null);
        }
        if (targetUuid.equals(conv.getParticipant1Id())) {
            conv.setParticipant1Id(remaining.isEmpty() ? null : UUID.fromString(remaining.get(0)));
        }
        if (remainingAdmins.isEmpty() && !remaining.isEmpty()) {
            String promotedId = remaining.get(0);
            remainingAdmins.add(promotedId);
            memberRepository.findByConversationIdAndUserId(convId, UUID.fromString(promotedId)).ifPresent(mRow -> {
                mRow.setRole("ADMIN");
                memberRepository.save(mRow);
            });
        }
        conv.setGroupAdminIds(String.join(",", remainingAdmins));

        conversationRepository.save(conv);
        memberRepository.deleteByConversationIdAndUserId(convId, targetUuid);

        String userName = userRepository.findById(targetUuid).map(u -> u.getDisplayName()).orElse("Member");
        String content = isLeavingSelf ? (userName + " left the group") : ("Admin removed " + userName + " from the group");
        Message sysMsg = new Message();
        sysMsg.setConversationId(conv.getId());
        sysMsg.setSenderId(requesterUuid);
        sysMsg.setSenderName("System");
        sysMsg.setContent(content);
        sysMsg.setType("SYSTEM");
        try {
            Message savedMsg = processAndSaveMessage(sysMsg, conv);
            interactionService.broadcastNewMessage(conv, savedMsg);
        } catch (Exception ignored) {}

        Map<String, Object> removedEvent = new HashMap<>();
        removedEvent.put("action", "GROUP_REMOVED");
        removedEvent.put("conversationId", conv.getId().toString());
        removedEvent.put("userId", targetUuid.toString());
        try {
            messagingTemplate.convertAndSend("/topic/user." + targetUuid, removedEvent);
        } catch (Exception ignored) {}

        broadcastGroupUpdate(conv, Set.of(targetUuid));
        return ResponseEntity.ok(Map.of("success", true, "userId", targetUuid.toString()));
    }

    @PutMapping("/groups/{id}")
    @Transactional
    public ResponseEntity<?> updateGroup(@PathVariable String id, @RequestBody Map<String, Object> payload) {
        UUID requesterUuid = SecurityUtils.requireCurrentUserId();
        UUID convId = parseUuidOrBadRequest(id, "id");
        Conversation conv = membershipService.requireMembership(convId, requesterUuid);

        if (!membershipService.isGroupAdmin(conv, requesterUuid)) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN).body(Map.of("error", "Only group admins can update group info."));
        }
        if (payload.containsKey("title") && payload.get("title") != null) {
            String title = payload.get("title").toString().trim();
            if (!title.isEmpty()) conv.setTitle(title);
        }
        if (payload.containsKey("description")) {
            conv.setDescription(payload.get("description") != null ? payload.get("description").toString().trim() : "");
        }
        if (payload.containsKey("avatarUrl")) {
            conv.setAvatarUrl(payload.get("avatarUrl") != null ? payload.get("avatarUrl").toString().trim() : null);
        }
        Conversation saved = conversationRepository.save(conv);
        broadcastGroupUpdate(saved, Set.of());
        return ResponseEntity.ok(saved);
    }

    @PostMapping("/conversations/{id}/messages")
    @Transactional
    public ResponseEntity<Message> sendMessageRest(@PathVariable String id, @RequestBody Map<String, Object> payload) {
        UUID senderId = SecurityUtils.requireCurrentUserId();
        UUID convId = parseUuidOrBadRequest(id, "id");
        Conversation conv = membershipService.requireMembership(convId, senderId);

        String clientRequestId = payload.get("clientRequestId") != null ? payload.get("clientRequestId").toString().trim() : null;
        if (clientRequestId != null && !clientRequestId.isEmpty()) {
            Optional<Message> duplicate = messageRepository.findFirstBySenderIdAndConversationIdAndClientRequestId(
                    senderId, convId, clientRequestId);
            if (duplicate.isPresent()) {
                Message existing = duplicate.get();
                interactionService.enrichMessages(List.of(existing));
                return ResponseEntity.ok()
                        .header(HttpHeaders.CACHE_CONTROL, "no-cache, no-store, must-revalidate")
                        .body(existing);
            }
        }

        Message message = new Message();
        message.setConversationId(convId);
        message.setSenderId(senderId);
        message.setClientRequestId(clientRequestId != null && !clientRequestId.isEmpty() ? clientRequestId : null);
        if (payload.get("senderName") != null) {
            message.setSenderName(payload.get("senderName").toString());
        }
        if (payload.get("senderAvatarUrl") != null) {
            message.setSenderAvatarUrl(payload.get("senderAvatarUrl").toString());
        }
        if (payload.get("content") != null) {
            message.setContent(payload.get("content").toString());
        }
        if (payload.get("type") != null) {
            message.setType(payload.get("type").toString());
        }
        if (payload.get("replyToId") != null && !payload.get("replyToId").toString().isBlank()) {
            UUID replyToId;
            try {
                replyToId = UUID.fromString(payload.get("replyToId").toString());
            } catch (IllegalArgumentException e) {
                return ResponseEntity.badRequest().build();
            }
            Optional<Message> original = messageRepository.findById(replyToId);
            if (original.isEmpty() || !convId.equals(original.get().getConversationId())) {
                return ResponseEntity.badRequest().build();
            }
            message.setReplyToId(replyToId);
        }
        if (payload.get("mediaUrl") != null) {
            String mUrl = payload.get("mediaUrl").toString();
            message.setMediaUrl(mUrl);
            if (message.getMediaPublicId() == null) {
                message.setMediaPublicId(cloudinaryService.extractPublicIdFromUrl(mUrl));
            }
        }
        if (payload.get("mediaPublicId") != null) {
            message.setMediaPublicId(payload.get("mediaPublicId").toString());
        }
        if (payload.get("mediaBytes") != null) {
            try {
                message.setMediaBytes(Long.parseLong(payload.get("mediaBytes").toString()));
            } catch (Exception ignored) {}
        }

        Message saved = processAndSaveMessage(message, conv);
        linkFileMetadata(saved, payload.get("fileId"));
        interactionService.enrichMessages(List.of(saved));
        preferenceService.handleNewMessageArchivePolicy(conv, senderId);
        interactionService.broadcastNewMessage(conv, saved);

        return ResponseEntity.ok()
                .header(HttpHeaders.CACHE_CONTROL, "no-cache, no-store, must-revalidate")
                .body(saved);
    }

    @MessageMapping("/chat.sendMessage")
    @Transactional
    public void sendMessageWebSocket(@Payload Message message, Principal principal) {
        UUID senderId = resolvePrincipalUserId(principal);
        if (message.getConversationId() == null) return;
        Conversation conv = membershipService.requireMembership(message.getConversationId(), senderId);

        String clientRequestId = message.getClientRequestId() != null ? message.getClientRequestId().trim() : null;
        if (clientRequestId != null && !clientRequestId.isEmpty()) {
            Optional<Message> duplicate = messageRepository.findFirstBySenderIdAndConversationIdAndClientRequestId(
                    senderId, conv.getId(), clientRequestId);
            if (duplicate.isPresent()) {
                return;
            }
        }
        if (message.getReplyToId() != null) {
            Optional<Message> original = messageRepository.findById(message.getReplyToId());
            if (original.isEmpty() || !conv.getId().equals(original.get().getConversationId())) {
                message.setReplyToId(null);
            }
        }

        UUID rawFileId = message.getFileId();
        message.setId(null);
        message.setSenderId(senderId);
        message.setClientRequestId(clientRequestId != null && !clientRequestId.isEmpty() ? clientRequestId : null);
        message.setIsDeleted(false);
        message.setIsEdited(false);
        message.setEditedAt(null);
        message.setIsForwarded(false);
        message.setIsPinned(false);
        message.setPinnedAt(null);
        message.setPinnedById(null);
        message.setSafetyFlagged(false);

        Message saved = processAndSaveMessage(message, conv);
        linkFileMetadata(saved, rawFileId);
        interactionService.enrichMessages(List.of(saved));
        preferenceService.handleNewMessageArchivePolicy(conv, senderId);
        interactionService.broadcastNewMessage(conv, saved);
    }

    @MessageMapping("/chat.delivered")
    public void handleDeliveredWebSocket(@Payload Map<String, Object> payload, Principal principal) {
        UUID userId = resolvePrincipalUserId(principal);
        if (payload.get("conversationId") == null) return;
        UUID convId = parseUuidOrBadRequest(payload.get("conversationId").toString(), "conversationId");
        interactionService.markConversationDelivered(convId, userId);
    }

    @MessageMapping("/chat.read")
    public void handleReadWebSocket(@Payload Map<String, Object> payload, Principal principal) {
        UUID userId = resolvePrincipalUserId(principal);
        if (payload.get("conversationId") == null) return;
        UUID convId = parseUuidOrBadRequest(payload.get("conversationId").toString(), "conversationId");
        List<UUID> msgIds = parseUuidList(payload.get("messageIds"));
        interactionService.markConversationRead(convId, userId, msgIds.isEmpty() ? null : msgIds);
    }

    @MessageMapping("/chat.react")
    public void handleReactWebSocket(@Payload Map<String, Object> payload, Principal principal) {
        UUID userId = resolvePrincipalUserId(principal);
        if (payload.get("messageId") == null || payload.get("emoji") == null) return;
        UUID msgId = parseUuidOrBadRequest(payload.get("messageId").toString(), "messageId");
        String emoji = payload.get("emoji").toString();
        String mode = payload.get("mode") != null ? payload.get("mode").toString() : "TOGGLE";
        interactionService.reactToMessage(msgId, userId, emoji, mode);
    }

    @MessageMapping("/chat.typing")
    public void handleTyping(@Payload Map<String, Object> typingEvent, Principal principal) {
        UUID userId = resolvePrincipalUserId(principal);
        String conversationId = typingEvent.get("conversationId") != null ? typingEvent.get("conversationId").toString() : null;
        if (conversationId != null) {
            UUID convId = parseUuidOrBadRequest(conversationId, "conversationId");
            membershipService.requireMembership(convId, userId);
            Map<String, Object> safeEvent = new HashMap<>(typingEvent);
            safeEvent.put("userId", userId.toString());
            messagingTemplate.convertAndSend("/topic/conversation." + convId + ".typing", safeEvent);
        }
    }

    @MessageMapping("/chat.callSignal")
    public void handleCallSignal(@Payload Map<String, Object> signal, Principal principal) {
        UUID userId = resolvePrincipalUserId(principal);
        String conversationId = signal.get("conversationId") != null ? signal.get("conversationId").toString() : null;
        if (conversationId != null) {
            UUID convId = parseUuidOrBadRequest(conversationId, "conversationId");
            membershipService.requireMembership(convId, userId);
            messagingTemplate.convertAndSend("/topic/call." + convId, signal);
        }
    }

    private void linkFileMetadata(Message saved, Object rawFileId) {
        if (fileRepository == null || saved == null) return;
        try {
            if (rawFileId != null && !rawFileId.toString().isBlank()) {
                UUID fid = UUID.fromString(rawFileId.toString().trim());
                fileRepository.findByIdAndIsDeletedFalse(fid).ifPresent(f -> {
                    f.setMessageId(saved.getId());
                    f.setConversationId(saved.getConversationId());
                    f.setUpdatedAt(Instant.now());
                    fileRepository.save(f);
                    saved.setFileId(f.getId());
                    if (saved.getMediaUrl() == null || saved.getMediaUrl().isBlank()
                            || saved.getMediaUrl().contains("cloudinary.com")) {
                        saved.setMediaUrl("/api/files/" + f.getId() + "/preview");
                    }
                    messageRepository.save(saved);
                });
                return;
            }
            if (saved.getMediaUrl() != null && !saved.getMediaUrl().isBlank()) {
                fileRepository.findFirstByCloudinaryUrlAndIsDeletedFalse(saved.getMediaUrl()).ifPresent(f -> {
                    if (f.getMessageId() == null) {
                        f.setMessageId(saved.getId());
                        if (f.getConversationId() == null) {
                            f.setConversationId(saved.getConversationId());
                        }
                        f.setUpdatedAt(Instant.now());
                        fileRepository.save(f);
                    }
                    if (saved.getFileId() == null) {
                        saved.setFileId(f.getId());
                        saved.setMediaUrl("/api/files/" + f.getId() + "/preview");
                        messageRepository.save(saved);
                    }
                });
            }
        } catch (Exception ignored) {}
    }

    private void broadcastGroupUpdate(Conversation conv, Set<UUID> extraUserIds) {
        if (conv == null || conv.getId() == null) return;
        Map<String, Object> event = new HashMap<>();
        event.put("action", "GROUP_UPDATED");
        event.put("conversationId", conv.getId().toString());
        event.put("conversation", conv);
        try {
            messagingTemplate.convertAndSend("/topic/conversation." + conv.getId(), event);
        } catch (Exception ignored) {}

        Set<UUID> recipients = new LinkedHashSet<>(membershipService.getParticipantUserIds(conv));
        if (extraUserIds != null) {
            recipients.addAll(extraUserIds);
        }
        for (UUID uid : recipients) {
            try {
                messagingTemplate.convertAndSend("/topic/user." + uid, event);
            } catch (Exception ignored) {}
        }
    }

    private List<String> parseCsvTokens(String csv) {
        List<String> list = new ArrayList<>();
        if (csv == null || csv.isBlank()) return list;
        for (String token : csv.split(",")) {
            String trimmed = token.trim();
            if (!trimmed.isEmpty() && !list.contains(trimmed)) {
                list.add(trimmed);
            }
        }
        return list;
    }

    private Message processAndSaveMessage(Message message, Conversation conv) {
        message.setCreatedAt(Instant.now());
        if (message.getDeliveryStatus() == null || message.getDeliveryStatus().isBlank()) {
            message.setDeliveryStatus("SENT");
        }

        if (message.getMediaPublicId() == null && message.getMediaUrl() != null) {
            message.setMediaPublicId(cloudinaryService.extractPublicIdFromUrl(message.getMediaUrl()));
        }

        if (message.getSenderId() != null && (message.getSenderAvatarUrl() == null || message.getSenderAvatarUrl().isBlank() || message.getSenderName() == null || message.getSenderName().isBlank())) {
            userRepository.findById(message.getSenderId()).ifPresent(u -> {
                if (message.getSenderAvatarUrl() == null || message.getSenderAvatarUrl().isBlank()) {
                    message.setSenderAvatarUrl(u.getAvatarUrl());
                }
                if (message.getSenderName() == null || message.getSenderName().isBlank()) {
                    message.setSenderName(u.getDisplayName());
                }
            });
        }

        if (message.getContent() != null && !message.getContent().isBlank()) {
            Map<String, Object> safetyReport = safetyAnalyzerService.analyzeContentSafety(
                    message.getSenderId(), message.getContent()
            );
            if ((boolean) safetyReport.get("hasThreat")) {
                message.setSafetyFlagged(true);
            }
        }

        Message saved = messageRepository.save(message);

        if (conv != null) {
            conv.setLastMessagePreview(message.getContent());
            conv.setLastMessageAt(saved.getCreatedAt());
            ensureParticipantMetadata(conv);
            conversationRepository.save(conv);
        }

        return saved;
    }

    private void ensureParticipantMetadata(Conversation conv) {
        boolean changed = false;
        if (conv.getParticipant1Id() != null && (conv.getParticipant1Name() == null || conv.getParticipant1Avatar() == null)) {
            var uOpt = userRepository.findById(conv.getParticipant1Id());
            if (uOpt.isPresent()) {
                var u = uOpt.get();
                if (conv.getParticipant1Name() == null) conv.setParticipant1Name(u.getDisplayName());
                if (conv.getParticipant1Avatar() == null) conv.setParticipant1Avatar(u.getAvatarUrl());
                changed = true;
            }
        }
        if (conv.getParticipant2Id() != null && (conv.getParticipant2Name() == null || conv.getParticipant2Avatar() == null)) {
            var uOpt = userRepository.findById(conv.getParticipant2Id());
            if (uOpt.isPresent()) {
                var u = uOpt.get();
                if (conv.getParticipant2Name() == null) conv.setParticipant2Name(u.getDisplayName());
                if (conv.getParticipant2Avatar() == null) conv.setParticipant2Avatar(u.getAvatarUrl());
                changed = true;
            }
        }
        if (changed) {
            conversationRepository.save(conv);
        }
    }

    private Conversation formatForViewer(Conversation source, UUID viewerId) {
        if (Boolean.TRUE.equals(source.getIsGroup()) || viewerId == null) {
            return source;
        }
        Conversation copy = new Conversation();
        copy.setId(source.getId());
        copy.setIsGroup(source.getIsGroup());
        copy.setDescription(source.getDescription());
        copy.setGroupAdminIds(source.getGroupAdminIds());
        copy.setParticipantIds(source.getParticipantIds());
        copy.setCreatedBy(source.getCreatedBy());
        copy.setParticipant1Id(source.getParticipant1Id());
        copy.setParticipant1Name(source.getParticipant1Name());
        copy.setParticipant1Avatar(source.getParticipant1Avatar());
        copy.setParticipant2Id(source.getParticipant2Id());
        copy.setParticipant2Name(source.getParticipant2Name());
        copy.setParticipant2Avatar(source.getParticipant2Avatar());
        copy.setLastMessagePreview(source.getLastMessagePreview());
        copy.setLastMessageAt(source.getLastMessageAt());
        copy.setCreatedAt(source.getCreatedAt());
        copy.setPinnedMessageId(source.getPinnedMessageId());
        copy.setWallpaperType(source.getWallpaperType());
        copy.setWallpaperValue(source.getWallpaperValue());
        copy.setChatAccentColor(source.getChatAccentColor());

        if (viewerId.equals(source.getParticipant1Id())) {
            copy.setTitle(source.getParticipant2Name() != null && !source.getParticipant2Name().isBlank()
                    ? source.getParticipant2Name() : source.getTitle());
            copy.setAvatarUrl(source.getParticipant2Avatar() != null && !source.getParticipant2Avatar().isBlank()
                    ? source.getParticipant2Avatar() : source.getAvatarUrl());
        } else if (viewerId.equals(source.getParticipant2Id())) {
            copy.setTitle(source.getParticipant1Name() != null && !source.getParticipant1Name().isBlank()
                    ? source.getParticipant1Name() : source.getTitle());
            copy.setAvatarUrl(source.getParticipant1Avatar() != null && !source.getParticipant1Avatar().isBlank()
                    ? source.getParticipant1Avatar() : source.getAvatarUrl());
        } else {
            copy.setTitle(source.getTitle());
            copy.setAvatarUrl(source.getAvatarUrl());
        }
        return copy;
    }

    private List<UUID> parseUuidList(Object raw) {
        if (!(raw instanceof List<?> list)) return Collections.emptyList();
        List<UUID> result = new ArrayList<>();
        for (Object item : list) {
            if (item != null) {
                try {
                    result.add(UUID.fromString(item.toString().trim()));
                } catch (IllegalArgumentException e) {
                    throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid UUID in list: " + item);
                }
            }
        }
        return result;
    }

    private Instant parseOptionalInstant(String raw, String name) {
        if (raw == null || raw.isBlank()) return null;
        try {
            return Instant.parse(raw.trim());
        } catch (Exception e) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid ISO-8601 timestamp for " + name);
        }
    }
}
