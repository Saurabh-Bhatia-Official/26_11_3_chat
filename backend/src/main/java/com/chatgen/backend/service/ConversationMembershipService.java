package com.chatgen.backend.service;

import com.chatgen.backend.model.Conversation;
import com.chatgen.backend.repository.ConversationMemberRepository;
import com.chatgen.backend.repository.ConversationRepository;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import java.util.*;

/**
 * Centralized conversation membership and participant resolution helper.
 */
@Service
public class ConversationMembershipService {

    private final ConversationRepository conversationRepository;
    private final ConversationMemberRepository conversationMemberRepository;

    public ConversationMembershipService(
            ConversationRepository conversationRepository,
            ConversationMemberRepository conversationMemberRepository
    ) {
        this.conversationRepository = conversationRepository;
        this.conversationMemberRepository = conversationMemberRepository;
    }

    /**
     * Checks whether the given user belongs to the conversation.
     */
    public boolean isMember(Conversation conv, UUID userId) {
        if (conv == null || userId == null) {
            return false;
        }
        String uidStr = userId.toString();

        if (Boolean.TRUE.equals(conv.getIsGroup())) {
            boolean inCsv = containsUuidToken(conv.getParticipantIds(), uidStr)
                    || containsUuidToken(conv.getGroupAdminIds(), uidStr);
            if (inCsv) {
                return true;
            }
            if (conv.getId() != null && conversationMemberRepository.existsByConversationIdAndUserId(conv.getId(), userId)) {
                return true;
            }
            // Legacy fallback only when no explicit member list/rows exist yet
            boolean hasExplicitMemberTracking = (conv.getParticipantIds() != null && !conv.getParticipantIds().isBlank())
                    || (conv.getGroupAdminIds() != null && !conv.getGroupAdminIds().isBlank())
                    || (conv.getId() != null && !conversationMemberRepository.findByConversationId(conv.getId()).isEmpty());
            if (!hasExplicitMemberTracking) {
                return userId.equals(conv.getCreatedBy()) || userId.equals(conv.getParticipant1Id());
            }
            return false;
        }

        if (userId.equals(conv.getParticipant1Id()) || userId.equals(conv.getParticipant2Id())) {
            return true;
        }
        return conversationMemberRepository.existsByConversationIdAndUserId(conv.getId(), userId);
    }

    /**
     * Loads a conversation and verifies membership, throwing 404 or 403 otherwise.
     */
    public Conversation requireMembership(UUID conversationId, UUID userId) {
        Conversation conv = conversationRepository.findById(conversationId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Conversation not found"));
        if (!isMember(conv, userId)) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "You do not have access to this conversation");
        }
        return conv;
    }

    /**
     * Returns all distinct participant UUIDs for a conversation.
     */
    public Set<UUID> getParticipantUserIds(Conversation conv) {
        Set<UUID> participants = new LinkedHashSet<>();
        if (conv == null) return participants;

        if (Boolean.TRUE.equals(conv.getIsGroup())) {
            parseUuidTokens(conv.getParticipantIds(), participants);
            parseUuidTokens(conv.getGroupAdminIds(), participants);
            if (conv.getId() != null) {
                conversationMemberRepository.findByConversationId(conv.getId())
                        .forEach(m -> participants.add(m.getUserId()));
            }
            if (participants.isEmpty()) {
                if (conv.getCreatedBy() != null) participants.add(conv.getCreatedBy());
                if (conv.getParticipant1Id() != null) participants.add(conv.getParticipant1Id());
            }
            return participants;
        }

        if (conv.getParticipant1Id() != null) participants.add(conv.getParticipant1Id());
        if (conv.getParticipant2Id() != null) participants.add(conv.getParticipant2Id());
        if (conv.getId() != null) {
            conversationMemberRepository.findByConversationId(conv.getId())
                    .forEach(m -> participants.add(m.getUserId()));
        }
        return participants;
    }

    /**
     * Checks whether the user is a group admin or creator.
     */
    public boolean isGroupAdmin(Conversation conv, UUID userId) {
        if (conv == null || userId == null || !Boolean.TRUE.equals(conv.getIsGroup())) {
            return false;
        }
        String uidStr = userId.toString();
        if (userId.equals(conv.getCreatedBy())) return true;
        if (containsUuidToken(conv.getGroupAdminIds(), uidStr)) return true;
        return conversationMemberRepository.findByConversationIdAndUserId(conv.getId(), userId)
                .map(m -> "OWNER".equalsIgnoreCase(m.getRole()) || "ADMIN".equalsIgnoreCase(m.getRole()))
                .orElse(false);
    }

    private boolean containsUuidToken(String csv, String target) {
        if (csv == null || csv.isBlank() || target == null) return false;
        for (String token : csv.split(",")) {
            if (token.trim().equalsIgnoreCase(target)) {
                return true;
            }
        }
        return false;
    }

    private void parseUuidTokens(String csv, Set<UUID> out) {
        if (csv == null || csv.isBlank()) return;
        for (String token : csv.split(",")) {
            String trimmed = token.trim();
            if (!trimmed.isEmpty()) {
                try {
                    out.add(UUID.fromString(trimmed));
                } catch (IllegalArgumentException ignored) {}
            }
        }
    }
}
