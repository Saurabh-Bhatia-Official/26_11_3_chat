package com.chatgen.backend.service;

import com.chatgen.backend.model.Conversation;
import com.chatgen.backend.model.ConversationMember;
import com.chatgen.backend.repository.ConversationMemberRepository;
import com.chatgen.backend.repository.MessageRepository;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.*;

@Service
public class ChatPreferenceService {

    private final ConversationMemberRepository memberRepository;
    private final MessageRepository messageRepository;
    private final ConversationMembershipService membershipService;
    private final SimpMessagingTemplate messagingTemplate;

    public ChatPreferenceService(
            ConversationMemberRepository memberRepository,
            MessageRepository messageRepository,
            ConversationMembershipService membershipService,
            SimpMessagingTemplate messagingTemplate
    ) {
        this.memberRepository = memberRepository;
        this.messageRepository = messageRepository;
        this.membershipService = membershipService;
        this.messagingTemplate = messagingTemplate;
    }

    @Transactional
    public ConversationMember ensureMemberRow(Conversation conv, UUID userId, String defaultRole) {
        return memberRepository.findByConversationIdAndUserId(conv.getId(), userId)
                .orElseGet(() -> {
                    ConversationMember member = new ConversationMember();
                    member.setConversationId(conv.getId());
                    member.setUserId(userId);
                    member.setRole(defaultRole != null ? defaultRole : "MEMBER");
                    member.setJoinedAt(Instant.now());
                    return memberRepository.save(member);
                });
    }

    @Transactional
    public void ensureAllParticipantRows(Conversation conv) {
        if (conv == null || conv.getId() == null) return;
        for (UUID pid : membershipService.getParticipantUserIds(conv)) {
            String role = membershipService.isGroupAdmin(conv, pid) ? "ADMIN" : "MEMBER";
            ensureMemberRow(conv, pid, role);
        }
    }

    @Transactional
    public ConversationMember setPinned(UUID conversationId, UUID userId, boolean pinned) {
        Conversation conv = membershipService.requireMembership(conversationId, userId);
        ConversationMember member = ensureMemberRow(conv, userId,
                membershipService.isGroupAdmin(conv, userId) ? "ADMIN" : "MEMBER");
        member.setPinned(pinned);
        member.setPinnedAt(pinned ? Instant.now() : null);
        ConversationMember saved = memberRepository.save(member);
        notifyPreferenceChange(userId, saved);
        return saved;
    }

    @Transactional
    public ConversationMember setMuted(UUID conversationId, UUID userId, boolean muted, Integer durationMinutes) {
        Conversation conv = membershipService.requireMembership(conversationId, userId);
        ConversationMember member = ensureMemberRow(conv, userId,
                membershipService.isGroupAdmin(conv, userId) ? "ADMIN" : "MEMBER");
        member.setMuted(muted);
        if (muted && durationMinutes != null && durationMinutes > 0) {
            member.setMutedUntil(Instant.now().plusSeconds(durationMinutes.longValue() * 60L));
        } else {
            member.setMutedUntil(null);
        }
        ConversationMember saved = memberRepository.save(member);
        notifyPreferenceChange(userId, saved);
        return saved;
    }

    @Transactional
    public ConversationMember setArchived(UUID conversationId, UUID userId, boolean archived) {
        Conversation conv = membershipService.requireMembership(conversationId, userId);
        ConversationMember member = ensureMemberRow(conv, userId,
                membershipService.isGroupAdmin(conv, userId) ? "ADMIN" : "MEMBER");
        member.setArchived(archived);
        member.setArchivedAt(archived ? Instant.now() : null);
        ConversationMember saved = memberRepository.save(member);
        notifyPreferenceChange(userId, saved);
        return saved;
    }

    /**
     * Archive policy for new incoming messages:
     * - Unmuted archived conversations are automatically unarchived when a new message arrives.
     * - Muted archived conversations remain archived until the user unarchives them manually.
     */
    @Transactional
    public void handleNewMessageArchivePolicy(Conversation conv, UUID senderId) {
        if (conv == null || conv.getId() == null) return;
        List<ConversationMember> members = memberRepository.findByConversationId(conv.getId());
        for (ConversationMember member : members) {
            if (senderId != null && senderId.equals(member.getUserId())) {
                continue;
            }
            if (Boolean.TRUE.equals(member.getArchived()) && !member.isCurrentlyMuted()) {
                member.setArchived(false);
                member.setArchivedAt(null);
                memberRepository.save(member);
                notifyPreferenceChange(member.getUserId(), member);
            }
        }
    }

    public List<Conversation> enrichAndSortConversations(List<Conversation> conversations, UUID viewerId) {
        if (conversations.isEmpty() || viewerId == null) {
            return conversations;
        }

        List<ConversationMember> memberPrefs = memberRepository.findByUserId(viewerId);
        Map<UUID, ConversationMember> prefMap = new HashMap<>();
        for (ConversationMember cm : memberPrefs) {
            prefMap.put(cm.getConversationId(), cm);
        }

        List<UUID> convIds = conversations.stream().map(Conversation::getId).toList();
        Map<UUID, Integer> unreadMap = new HashMap<>();
        List<Object[]> counts = messageRepository.countUnreadByConversationIds(convIds, viewerId, viewerId.toString());
        for (Object[] row : counts) {
            if (row[0] instanceof UUID cid && row[1] instanceof Number cnt) {
                unreadMap.put(cid, cnt.intValue());
            }
        }

        for (Conversation conv : conversations) {
            conv.setUnreadCount(unreadMap.getOrDefault(conv.getId(), 0));
            ConversationMember pref = prefMap.get(conv.getId());
            if (pref != null) {
                conv.setPinned(Boolean.TRUE.equals(pref.getPinned()));
                conv.setPinnedAt(pref.getPinnedAt());
                boolean currentlyMuted = pref.isCurrentlyMuted();
                conv.setMuted(currentlyMuted);
                conv.setMutedUntil(currentlyMuted ? pref.getMutedUntil() : null);
                conv.setArchived(Boolean.TRUE.equals(pref.getArchived()));
                conv.setArchivedAt(pref.getArchivedAt());
            }
        }

        List<Conversation> sorted = new ArrayList<>(conversations);
        sorted.sort((a, b) -> {
            int pinCmp = Boolean.compare(b.isPinned(), a.isPinned());
            if (pinCmp != 0) return pinCmp;
            if (a.isPinned() && b.isPinned()) {
                Instant pa = a.getPinnedAt();
                Instant pb = b.getPinnedAt();
                if (pa != null && pb != null) {
                    int paCmp = pb.compareTo(pa);
                    if (paCmp != 0) return paCmp;
                }
            }
            Instant la = a.getLastMessageAt();
            Instant lb = b.getLastMessageAt();
            if (la != null && lb != null) return lb.compareTo(la);
            if (lb != null) return 1;
            if (la != null) return -1;
            return 0;
        });

        return sorted;
    }

    private void notifyPreferenceChange(UUID userId, ConversationMember pref) {
        Map<String, Object> event = new HashMap<>();
        event.put("action", "CONVERSATION_PREF_UPDATED");
        event.put("conversationId", pref.getConversationId().toString());
        event.put("isPinned", pref.getPinned());
        event.put("pinnedAt", pref.getPinnedAt());
        event.put("isMuted", pref.isCurrentlyMuted());
        event.put("mutedUntil", pref.getMutedUntil());
        event.put("isArchived", pref.getArchived());
        event.put("archivedAt", pref.getArchivedAt());
        try {
            messagingTemplate.convertAndSend("/topic/user." + userId, event);
        } catch (Exception ignored) {}
    }
}
