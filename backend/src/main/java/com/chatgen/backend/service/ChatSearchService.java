package com.chatgen.backend.service;

import com.chatgen.backend.model.Conversation;
import com.chatgen.backend.model.Message;
import com.chatgen.backend.repository.ConversationRepository;
import com.chatgen.backend.repository.MessageRepository;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import java.time.Instant;
import java.util.*;

@Service
public class ChatSearchService {

    private final ConversationRepository conversationRepository;
    private final MessageRepository messageRepository;
    private final ConversationMembershipService membershipService;
    private final ChatPreferenceService preferenceService;

    public ChatSearchService(
            ConversationRepository conversationRepository,
            MessageRepository messageRepository,
            ConversationMembershipService membershipService,
            ChatPreferenceService preferenceService
    ) {
        this.conversationRepository = conversationRepository;
        this.messageRepository = messageRepository;
        this.membershipService = membershipService;
        this.preferenceService = preferenceService;
    }

    public Map<String, Object> searchConversations(
            UUID userId,
            String rawQuery,
            boolean includeArchived,
            int page,
            int size
    ) {
        String query = normalizeQuery(rawQuery);
        if (query.isEmpty()) {
            return emptyPageResponse(page, size);
        }
        int safePage = Math.max(0, page);
        int safeSize = Math.min(50, Math.max(1, size));
        Pageable pageable = PageRequest.of(safePage, safeSize);

        Page<Conversation> resultPage = conversationRepository.searchForUser(
                userId, userId.toString(), query, pageable
        );
        List<Conversation> content = preferenceService.enrichAndSortConversations(
                new ArrayList<>(resultPage.getContent()), userId
        );

        if (!includeArchived) {
            content = content.stream().filter(c -> !c.isArchived()).toList();
        }

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("content", content);
        response.put("page", resultPage.getNumber());
        response.put("size", resultPage.getSize());
        response.put("totalElements", resultPage.getTotalElements());
        response.put("totalPages", resultPage.getTotalPages());
        response.put("hasNext", resultPage.hasNext());
        return response;
    }

    public Map<String, Object> searchMessages(
            UUID userId,
            String rawQuery,
            UUID conversationId,
            Instant fromDate,
            Instant toDate,
            int page,
            int size
    ) {
        String query = normalizeQuery(rawQuery);
        if (query.isEmpty()) {
            return emptyPageResponse(page, size);
        }
        if (fromDate != null && toDate != null && fromDate.isAfter(toDate)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "'from' timestamp must be before 'to' timestamp");
        }

        int safePage = Math.max(0, page);
        int safeSize = Math.min(50, Math.max(1, size));
        Pageable pageable = PageRequest.of(safePage, safeSize);

        List<Conversation> permittedConversations;
        if (conversationId != null) {
            Conversation conv = membershipService.requireMembership(conversationId, userId);
            permittedConversations = List.of(conv);
        } else {
            permittedConversations = conversationRepository.findVisibleForUser(userId, userId.toString())
                    .stream()
                    .filter(c -> membershipService.isMember(c, userId))
                    .toList();
        }

        if (permittedConversations.isEmpty()) {
            return emptyPageResponse(safePage, safeSize);
        }

        Map<UUID, Conversation> convById = new HashMap<>();
        for (Conversation c : permittedConversations) {
            convById.put(c.getId(), c);
        }

        Page<Message> messagePage = messageRepository.searchPermittedMessages(
                convById.keySet(),
                userId.toString(),
                query,
                fromDate,
                toDate,
                pageable
        );

        List<Map<String, Object>> items = new ArrayList<>();
        for (Message m : messagePage.getContent()) {
            Conversation c = convById.get(m.getConversationId());
            Map<String, Object> item = new LinkedHashMap<>();
            item.put("messageId", m.getId());
            item.put("conversationId", m.getConversationId());
            item.put("conversationTitle", resolveConversationTitle(c, userId));
            item.put("isGroup", c != null && Boolean.TRUE.equals(c.getIsGroup()));
            item.put("senderId", m.getSenderId());
            item.put("senderName", m.getSenderName());
            item.put("senderAvatarUrl", m.getSenderAvatarUrl());
            item.put("content", m.getContent());
            item.put("type", m.getType());
            item.put("isForwarded", Boolean.TRUE.equals(m.getIsForwarded()));
            item.put("forwardedFromName", m.getForwardedFromName());
            item.put("createdAt", m.getCreatedAt());
            items.add(item);
        }

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("content", items);
        response.put("page", messagePage.getNumber());
        response.put("size", messagePage.getSize());
        response.put("totalElements", messagePage.getTotalElements());
        response.put("totalPages", messagePage.getTotalPages());
        response.put("hasNext", messagePage.hasNext());
        return response;
    }

    private String resolveConversationTitle(Conversation c, UUID viewerId) {
        if (c == null) return "Chat";
        if (Boolean.TRUE.equals(c.getIsGroup())) {
            return c.getTitle() != null ? c.getTitle() : "Group Chat";
        }
        if (viewerId.equals(c.getParticipant1Id()) && c.getParticipant2Name() != null && !c.getParticipant2Name().isBlank()) {
            return c.getParticipant2Name();
        }
        if (viewerId.equals(c.getParticipant2Id()) && c.getParticipant1Name() != null && !c.getParticipant1Name().isBlank()) {
            return c.getParticipant1Name();
        }
        return c.getTitle() != null ? c.getTitle() : "Chat";
    }

    private String normalizeQuery(String raw) {
        if (raw == null) return "";
        String trimmed = raw.trim();
        if (trimmed.length() > 200) {
            trimmed = trimmed.substring(0, 200);
        }
        return trimmed;
    }

    private Map<String, Object> emptyPageResponse(int page, int size) {
        Map<String, Object> empty = new LinkedHashMap<>();
        empty.put("content", Collections.emptyList());
        empty.put("page", Math.max(0, page));
        empty.put("size", Math.min(50, Math.max(1, size)));
        empty.put("totalElements", 0L);
        empty.put("totalPages", 0);
        empty.put("hasNext", false);
        return empty;
    }
}
