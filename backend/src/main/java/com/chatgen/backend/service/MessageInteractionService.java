package com.chatgen.backend.service;

import com.chatgen.backend.model.*;
import com.chatgen.backend.repository.*;
import org.springframework.http.HttpStatus;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.Instant;
import java.util.*;
import java.util.stream.Collectors;

@Service
public class MessageInteractionService {

    private final MessageRepository messageRepository;
    private final ConversationRepository conversationRepository;
    private final ConversationMemberRepository memberRepository;
    private final MessageReactionRepository reactionRepository;
    private final MessageReadReceiptRepository readReceiptRepository;
    private final UserRepository userRepository;
    private final ConversationMembershipService membershipService;
    private final ChatPreferenceService preferenceService;
    private final CloudinaryService cloudinaryService;
    private final FileRepository fileRepository;
    private final FileService fileService;
    private final SimpMessagingTemplate messagingTemplate;

    public MessageInteractionService(
            MessageRepository messageRepository,
            ConversationRepository conversationRepository,
            ConversationMemberRepository memberRepository,
            MessageReactionRepository reactionRepository,
            MessageReadReceiptRepository readReceiptRepository,
            UserRepository userRepository,
            ConversationMembershipService membershipService,
            ChatPreferenceService preferenceService,
            CloudinaryService cloudinaryService,
            FileRepository fileRepository,
            FileService fileService,
            SimpMessagingTemplate messagingTemplate
    ) {
        this.messageRepository = messageRepository;
        this.conversationRepository = conversationRepository;
        this.memberRepository = memberRepository;
        this.reactionRepository = reactionRepository;
        this.readReceiptRepository = readReceiptRepository;
        this.userRepository = userRepository;
        this.membershipService = membershipService;
        this.preferenceService = preferenceService;
        this.cloudinaryService = cloudinaryService;
        this.fileRepository = fileRepository;
        this.fileService = fileService;
        this.messagingTemplate = messagingTemplate;
    }

    /**
     * Batch-populates reactions and per-participant read/delivery receipts without N+1 queries.
     */
    public void enrichMessages(List<Message> messages) {
        if (messages == null || messages.isEmpty()) return;

        List<UUID> msgIds = messages.stream()
                .map(Message::getId)
                .filter(Objects::nonNull)
                .toList();
        if (msgIds.isEmpty()) return;

        List<MessageReaction> allReactions = reactionRepository.findByMessageIdInOrderByCreatedAtAsc(msgIds);
        List<MessageReadReceipt> allReceipts = readReceiptRepository.findByMessageIdIn(msgIds);
        List<FileMetadata> linkedFiles = fileRepository.findByMessageIdInAndIsDeletedFalse(msgIds);
        Map<UUID, FileMetadata> filesByMsg = new HashMap<>();
        for (FileMetadata fm : linkedFiles) {
            if (fm.getMessageId() != null) {
                filesByMsg.putIfAbsent(fm.getMessageId(), fm);
            }
        }

        Set<UUID> reactionUserIds = allReactions.stream()
                .map(MessageReaction::getUserId)
                .collect(Collectors.toSet());
        Map<UUID, User> usersById = new HashMap<>();
        if (!reactionUserIds.isEmpty()) {
            userRepository.findAllById(reactionUserIds).forEach(u -> usersById.put(u.getId(), u));
        }

        Map<UUID, List<MessageReaction>> reactionsByMsg = allReactions.stream()
                .collect(Collectors.groupingBy(MessageReaction::getMessageId));
        Map<UUID, List<MessageReadReceipt>> receiptsByMsg = allReceipts.stream()
                .collect(Collectors.groupingBy(MessageReadReceipt::getMessageId));

        for (Message msg : messages) {
            if (Boolean.TRUE.equals(msg.getIsDeleted())) {
                msg.setContent("This message was deleted");
                msg.setMediaUrl(null);
                msg.setMediaPublicId(null);
                msg.setMediaBytes(null);
                msg.setFileId(null);
                msg.setReactions(Collections.emptyList());
                msg.setReactionCounts(Collections.emptyMap());
            } else {
                FileMetadata linked = filesByMsg.get(msg.getId());
                if (linked != null) {
                    if (msg.getFileId() == null) {
                        msg.setFileId(linked.getId());
                    }
                    if (msg.getMediaUrl() == null || msg.getMediaUrl().isBlank() || msg.getMediaUrl().contains("cloudinary.com")) {
                        msg.setMediaUrl("/api/files/" + linked.getId() + "/preview");
                    }
                }
                List<MessageReaction> msgReactions = reactionsByMsg.getOrDefault(msg.getId(), Collections.emptyList());
                applyReactionsToMessage(msg, msgReactions, usersById);
            }

            List<MessageReadReceipt> msgReceipts = receiptsByMsg.getOrDefault(msg.getId(), Collections.emptyList());
            List<UUID> readBy = new ArrayList<>();
            List<UUID> deliveredTo = new ArrayList<>();
            for (MessageReadReceipt r : msgReceipts) {
                if (r.getDeliveredAt() != null) deliveredTo.add(r.getUserId());
                if (r.getReadAt() != null) readBy.add(r.getUserId());
            }
            msg.setReadByUserIds(readBy);
            msg.setDeliveredToUserIds(deliveredTo);
        }
    }

    private void applyReactionsToMessage(
            Message msg,
            List<MessageReaction> msgReactions,
            Map<UUID, User> usersById
    ) {
        Map<String, List<MessageReaction>> byEmoji = new LinkedHashMap<>();
        for (MessageReaction r : msgReactions) {
            byEmoji.computeIfAbsent(r.getEmoji(), k -> new ArrayList<>()).add(r);
        }

        List<Map<String, Object>> reactionList = new ArrayList<>();
        Map<String, Integer> counts = new LinkedHashMap<>();

        for (Map.Entry<String, List<MessageReaction>> entry : byEmoji.entrySet()) {
            String emoji = entry.getKey();
            List<MessageReaction> list = entry.getValue();
            counts.put(emoji, list.size());

            List<String> userIds = new ArrayList<>();
            List<Map<String, Object>> users = new ArrayList<>();
            for (MessageReaction r : list) {
                userIds.add(r.getUserId().toString());
                User u = usersById.get(r.getUserId());
                Map<String, Object> uInfo = new HashMap<>();
                uInfo.put("id", r.getUserId().toString());
                uInfo.put("username", u != null ? u.getUsername() : "user");
                uInfo.put("displayName", u != null ? u.getDisplayName() : "User");
                users.add(uInfo);
            }

            Map<String, Object> item = new LinkedHashMap<>();
            item.put("emoji", emoji);
            item.put("count", list.size());
            item.put("userIds", userIds);
            item.put("users", users);
            reactionList.add(item);
        }

        msg.setReactions(reactionList);
        msg.setReactionCounts(counts);
    }

    /**
     * Marks incoming messages in a conversation as DELIVERED for the authenticated user.
     */
    @Transactional
    public Map<String, Object> markConversationDelivered(UUID conversationId, UUID userId) {
        Conversation conv = membershipService.requireMembership(conversationId, userId);
        List<Message> undelivered = messageRepository.findUndeliveredMessagesForUserInConversation(conversationId, userId);
        if (undelivered.isEmpty()) {
            return Map.of("conversationId", conversationId.toString(), "updatedCount", 0);
        }

        Instant now = Instant.now();
        List<UUID> updatedMessageIds = new ArrayList<>();
        for (Message msg : undelivered) {
            MessageReadReceipt receipt = readReceiptRepository
                    .findByMessageIdAndUserId(msg.getId(), userId)
                    .orElseGet(() -> {
                        MessageReadReceipt r = new MessageReadReceipt();
                        r.setMessageId(msg.getId());
                        r.setConversationId(conversationId);
                        r.setUserId(userId);
                        r.setCreatedAt(now);
                        return r;
                    });
            if (receipt.getDeliveredAt() == null) {
                receipt.setDeliveredAt(now);
                readReceiptRepository.save(receipt);
                updatedMessageIds.add(msg.getId());
            }
            if ("SENT".equalsIgnoreCase(msg.getDeliveryStatus())) {
                msg.setDeliveryStatus("DELIVERED");
                messageRepository.save(msg);
            }
        }

        if (!updatedMessageIds.isEmpty()) {
            Map<String, Object> event = new HashMap<>();
            event.put("action", "DELIVERY_RECEIPT");
            event.put("conversationId", conversationId.toString());
            event.put("userId", userId.toString());
            event.put("messageIds", updatedMessageIds.stream().map(UUID::toString).toList());
            event.put("deliveredAt", now.toString());
            try {
                messagingTemplate.convertAndSend("/topic/conversation." + conversationId, event);
            } catch (Exception ignored) {}
        }

        return Map.of(
                "conversationId", conversationId.toString(),
                "updatedCount", updatedMessageIds.size(),
                "messageIds", updatedMessageIds
        );
    }

    /**
     * Marks messages in a conversation as READ for the authenticated user.
     * In group chats, tracks each participant individually and only transitions the aggregate
     * message.deliveryStatus to READ once every non-sender participant has read the message.
     */
    @Transactional
    public Map<String, Object> markConversationRead(UUID conversationId, UUID userId, List<UUID> requestedIds) {
        Conversation conv = membershipService.requireMembership(conversationId, userId);
        List<Message> unread = messageRepository.findUnreadMessagesForUserInConversation(conversationId, userId);

        if (requestedIds != null && !requestedIds.isEmpty()) {
            Set<UUID> filter = new HashSet<>(requestedIds);
            unread = unread.stream().filter(m -> filter.contains(m.getId())).toList();
        }

        Instant now = Instant.now();
        List<UUID> newlyReadIds = new ArrayList<>();
        Map<String, String> statusByMessageId = new HashMap<>();
        Set<UUID> allParticipants = membershipService.getParticipantUserIds(conv);

        for (Message msg : unread) {
            MessageReadReceipt receipt = readReceiptRepository
                    .findByMessageIdAndUserId(msg.getId(), userId)
                    .orElseGet(() -> {
                        MessageReadReceipt r = new MessageReadReceipt();
                        r.setMessageId(msg.getId());
                        r.setConversationId(conversationId);
                        r.setUserId(userId);
                        r.setCreatedAt(now);
                        return r;
                    });
            if (receipt.getReadAt() == null) {
                if (receipt.getDeliveredAt() == null) {
                    receipt.setDeliveredAt(now);
                }
                receipt.setReadAt(now);
                readReceiptRepository.save(receipt);
                newlyReadIds.add(msg.getId());
            }

            // Determine aggregate deliveryStatus accurately for 1:1 vs Group
            String nextStatus = computeAggregateDeliveryStatus(conv, msg, allParticipants);
            if (!nextStatus.equalsIgnoreCase(msg.getDeliveryStatus())) {
                msg.setDeliveryStatus(nextStatus);
                messageRepository.save(msg);
            }
            statusByMessageId.put(msg.getId().toString(), msg.getDeliveryStatus());
        }

        // Update member read cursor
        ConversationMember member = preferenceService.ensureMemberRow(conv, userId,
                membershipService.isGroupAdmin(conv, userId) ? "ADMIN" : "MEMBER");
        member.setLastReadAt(now);
        if (!unread.isEmpty()) {
            member.setLastReadMessageId(unread.get(unread.size() - 1).getId());
        }
        memberRepository.save(member);

        if (!newlyReadIds.isEmpty()) {
            Map<String, Object> convEvent = new HashMap<>();
            convEvent.put("action", "READ_RECEIPT");
            convEvent.put("conversationId", conversationId.toString());
            convEvent.put("readerId", userId.toString());
            convEvent.put("readAt", now.toString());
            convEvent.put("messageIds", newlyReadIds.stream().map(UUID::toString).toList());
            convEvent.put("statusByMessageId", statusByMessageId);
            try {
                messagingTemplate.convertAndSend("/topic/conversation." + conversationId, convEvent);
            } catch (Exception ignored) {}

            // Notify all logged-in devices of this user so unread badges sync immediately
            Map<String, Object> userEvent = new HashMap<>();
            userEvent.put("action", "UNREAD_UPDATED");
            userEvent.put("conversationId", conversationId.toString());
            userEvent.put("unreadCount", 0);
            try {
                messagingTemplate.convertAndSend("/topic/user." + userId, userEvent);
            } catch (Exception ignored) {}
        }

        return Map.of(
                "conversationId", conversationId.toString(),
                "readCount", newlyReadIds.size(),
                "messageIds", newlyReadIds,
                "statusByMessageId", statusByMessageId
        );
    }

    private String computeAggregateDeliveryStatus(Conversation conv, Message msg, Set<UUID> allParticipants) {
        List<MessageReadReceipt> receipts = readReceiptRepository.findByMessageIdIn(List.of(msg.getId()));
        Set<UUID> readUsers = new HashSet<>();
        boolean anyDelivered = false;
        for (MessageReadReceipt r : receipts) {
            if (r.getDeliveredAt() != null) anyDelivered = true;
            if (r.getReadAt() != null && !r.getUserId().equals(msg.getSenderId())) {
                readUsers.add(r.getUserId());
            }
        }

        Set<UUID> expectedRecipients = allParticipants.stream()
                .filter(pid -> !pid.equals(msg.getSenderId()))
                .collect(Collectors.toSet());

        if (!Boolean.TRUE.equals(conv.getIsGroup())) {
            return !readUsers.isEmpty() ? "READ" : (anyDelivered ? "DELIVERED" : "SENT");
        }

        if (!expectedRecipients.isEmpty() && readUsers.containsAll(expectedRecipients)) {
            return "READ";
        }
        return (anyDelivered || !readUsers.isEmpty()) ? "DELIVERED" : "SENT";
    }

    /**
     * Add, toggle, change, or remove an emoji reaction on a message.
     */
    @Transactional
    public Message reactToMessage(UUID messageId, UUID userId, String rawEmoji, String mode) {
        if (rawEmoji == null || rawEmoji.isBlank()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Emoji is required");
        }
        String emoji = rawEmoji.trim();
        if (emoji.length() > 32) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Emoji exceeds maximum length");
        }

        Message msg = messageRepository.findById(messageId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Message not found"));
        membershipService.requireMembership(msg.getConversationId(), userId);

        if (Boolean.TRUE.equals(msg.getIsDeleted())
                || msg.getDeletedForUserIds().contains(userId.toString())
                || "SYSTEM".equalsIgnoreCase(msg.getType())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Cannot react to deleted or system messages");
        }

        String op = (mode != null && !mode.isBlank()) ? mode.trim().toUpperCase() : "TOGGLE";
        Optional<MessageReaction> existingSame = reactionRepository.findByMessageIdAndUserIdAndEmoji(messageId, userId, emoji);

        switch (op) {
            case "REMOVE" -> {
                existingSame.ifPresent(reactionRepository::delete);
                reactionRepository.flush();
            }
            case "ADD" -> {
                if (existingSame.isEmpty()) {
                    MessageReaction r = new MessageReaction();
                    r.setMessageId(messageId);
                    r.setUserId(userId);
                    r.setEmoji(emoji);
                    r.setCreatedAt(Instant.now());
                    reactionRepository.save(r);
                    reactionRepository.flush();
                }
            }
            case "CHANGE", "SET" -> {
                List<MessageReaction> userExisting = reactionRepository.findByMessageIdAndUserId(messageId, userId);
                boolean alreadyOnlyThis = userExisting.size() == 1 && emoji.equals(userExisting.get(0).getEmoji());
                if (!alreadyOnlyThis) {
                    reactionRepository.deleteByMessageIdAndUserId(messageId, userId);
                    reactionRepository.flush();
                    MessageReaction r = new MessageReaction();
                    r.setMessageId(messageId);
                    r.setUserId(userId);
                    r.setEmoji(emoji);
                    r.setCreatedAt(Instant.now());
                    reactionRepository.save(r);
                    reactionRepository.flush();
                }
            }
            case "TOGGLE" -> {
                if (existingSame.isPresent()) {
                    reactionRepository.delete(existingSame.get());
                } else {
                    MessageReaction r = new MessageReaction();
                    r.setMessageId(messageId);
                    r.setUserId(userId);
                    r.setEmoji(emoji);
                    r.setCreatedAt(Instant.now());
                    reactionRepository.save(r);
                }
                reactionRepository.flush();
            }
            default -> throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid reaction mode: " + op);
        }

        enrichMessages(List.of(msg));

        Map<String, Object> event = new HashMap<>();
        event.put("action", "REACTION_UPDATED");
        event.put("conversationId", msg.getConversationId().toString());
        event.put("messageId", msg.getId().toString());
        event.put("userId", userId.toString());
        event.put("reactions", msg.getReactions());
        event.put("reactionCounts", msg.getReactionCounts());
        try {
            messagingTemplate.convertAndSend("/topic/conversation." + msg.getConversationId(), event);
        } catch (Exception ignored) {}

        return msg;
    }

    /**
     * Forwards one or more permitted messages into one or more permitted target conversations.
     */
    @Transactional
    public List<Message> forwardMessages(
            UUID senderId,
            List<UUID> messageIds,
            List<UUID> targetConversationIds,
            String clientRequestId
    ) {
        if (messageIds == null || messageIds.isEmpty() || targetConversationIds == null || targetConversationIds.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "messageIds and targetConversationIds are required");
        }
        if (messageIds.size() > 25 || targetConversationIds.size() > 20) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Batch forward limit exceeded");
        }

        User sender = userRepository.findById(senderId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED, "User not found"));

        // Preserve order while deduplicating IDs
        List<UUID> uniqueMsgIds = new ArrayList<>(new LinkedHashSet<>(messageIds));
        List<UUID> uniqueTargetIds = new ArrayList<>(new LinkedHashSet<>(targetConversationIds));

        List<Message> sourceMessages = new ArrayList<>();
        for (UUID mid : uniqueMsgIds) {
            Message src = messageRepository.findById(mid)
                    .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Source message not found: " + mid));
            membershipService.requireMembership(src.getConversationId(), senderId);
            if (Boolean.TRUE.equals(src.getIsDeleted()) || src.getDeletedForUserIds().contains(senderId.toString())) {
                throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Deleted messages cannot be forwarded");
            }
            if ("SYSTEM".equalsIgnoreCase(src.getType())) {
                throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "System messages cannot be forwarded");
            }
            sourceMessages.add(src);
        }

        List<Conversation> targetConversations = new ArrayList<>();
        for (UUID tid : uniqueTargetIds) {
            targetConversations.add(membershipService.requireMembership(tid, senderId));
        }

        List<Message> createdMessages = new ArrayList<>();
        String cleanClientReq = (clientRequestId != null && !clientRequestId.isBlank()) ? clientRequestId.trim() : null;

        for (Conversation targetConv : targetConversations) {
            for (Message src : sourceMessages) {
                String perItemKey = cleanClientReq != null
                        ? (cleanClientReq + ":" + src.getId() + ":" + targetConv.getId())
                        : null;
                if (perItemKey != null) {
                    if (perItemKey.length() > 120) {
                        perItemKey = UUID.nameUUIDFromBytes(perItemKey.getBytes()).toString();
                    }
                    Optional<Message> existing = messageRepository.findFirstBySenderIdAndConversationIdAndClientRequestId(
                            senderId, targetConv.getId(), perItemKey);
                    if (existing.isPresent()) {
                        createdMessages.add(existing.get());
                        continue;
                    }
                }

                Message fwd = new Message();
                fwd.setConversationId(targetConv.getId());
                fwd.setSenderId(senderId);
                fwd.setSenderName(sender.getDisplayName());
                fwd.setSenderAvatarUrl(sender.getAvatarUrl());
                fwd.setContent(src.getContent());
                fwd.setType(src.getType());
                fwd.setMediaUrl(src.getMediaUrl());
                fwd.setMediaPublicId(src.getMediaPublicId());
                fwd.setMediaBytes(src.getMediaBytes());
                fwd.setSafetyFlagged(src.getSafetyFlagged());
                fwd.setDeliveryStatus("SENT");
                fwd.setIsForwarded(true);
                fwd.setForwardedFromMessageId(src.getId());
                fwd.setForwardedFromUserId(src.getForwardedFromUserId() != null ? src.getForwardedFromUserId() : src.getSenderId());
                fwd.setForwardedFromName(
                        (src.getForwardedFromName() != null && !src.getForwardedFromName().isBlank())
                                ? src.getForwardedFromName()
                                : src.getSenderName()
                );
                fwd.setClientRequestId(perItemKey);
                fwd.setCreatedAt(Instant.now());

                Message saved = messageRepository.save(fwd);
                FileMetadata clonedFile = fileService.cloneAttachmentForForward(
                        src, senderId, targetConv.getId(), saved.getId()
                );
                if (clonedFile != null) {
                    saved.setFileId(clonedFile.getId());
                    saved.setMediaUrl("/api/files/" + clonedFile.getId() + "/preview");
                    saved = messageRepository.save(saved);
                }
                createdMessages.add(saved);

                String previewText = (saved.getContent() != null && !saved.getContent().isBlank())
                        ? saved.getContent()
                        : (clonedFile != null ? clonedFile.getDisplayName() : saved.getType());
                targetConv.setLastMessagePreview("Forwarded: " + previewText);
                targetConv.setLastMessageAt(saved.getCreatedAt());
                conversationRepository.save(targetConv);

                preferenceService.handleNewMessageArchivePolicy(targetConv, senderId);
                broadcastNewMessage(targetConv, saved);
            }
        }

        enrichMessages(createdMessages);
        return createdMessages;
    }

    @Transactional
    public Message deleteMessageForEveryone(UUID userId, UUID messageId) {
        Message msg = messageRepository.findById(messageId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Message not found: " + messageId));
        Conversation conv = membershipService.requireMembership(msg.getConversationId(), userId);
        boolean isSender = userId.equals(msg.getSenderId());
        boolean isAdmin = membershipService.isGroupAdmin(conv, userId);
        if (!isSender && !isAdmin) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN,
                    "You do not have permission to delete this message for everyone.");
        }
        return performDeleteForEveryone(msg, conv);
    }

    private Message performDeleteForEveryone(Message msg, Conversation conv) {
        String pubId = msg.getMediaPublicId();
        boolean sharedBlob = pubId != null && !pubId.isBlank()
                && (messageRepository.countByMediaPublicIdAndIsDeletedFalse(pubId) > 1
                || fileRepository.countByCloudinaryPublicIdAndIsDeletedFalse(pubId) > 1);
        if (!sharedBlob) {
            if (pubId != null && !pubId.isBlank()) {
                cloudinaryService.deleteFile(pubId);
            } else if (msg.getMediaUrl() != null && !msg.getMediaUrl().isBlank()
                    && !msg.getMediaUrl().startsWith("/api/files/")) {
                cloudinaryService.deleteFileByUrl(msg.getMediaUrl());
            }
        }

        List<FileMetadata> linkedFiles = fileRepository.findByMessageIdAndIsDeletedFalse(msg.getId());
        if (!linkedFiles.isEmpty()) {
            Instant now = Instant.now();
            for (FileMetadata fm : linkedFiles) {
                fm.setIsDeleted(true);
                fm.setUpdatedAt(now);
            }
            fileRepository.saveAll(linkedFiles);
        }
        if (msg.getFileId() != null) {
            fileRepository.findByIdAndIsDeletedFalse(msg.getFileId()).ifPresent(fm -> {
                fm.setIsDeleted(true);
                fm.setUpdatedAt(Instant.now());
                fileRepository.save(fm);
            });
        }

        reactionRepository.deleteByMessageId(msg.getId());
        msg.setIsDeleted(true);
        msg.setContent("This message was deleted");
        msg.setMediaUrl(null);
        msg.setMediaPublicId(null);
        msg.setMediaBytes(null);
        msg.setFileId(null);
        msg.setIsPinned(false);
        msg.setPinnedAt(null);
        msg.setPinnedById(null);
        msg.setReactions(Collections.emptyList());
        msg.setReactionCounts(Collections.emptyMap());
        Message saved = messageRepository.save(msg);

        if (conv != null && saved.getId().equals(conv.getPinnedMessageId())) {
            List<Message> remainingPinned = messageRepository
                    .findByConversationIdAndIsPinnedTrueAndIsDeletedFalseOrderByPinnedAtDesc(conv.getId());
            conv.setPinnedMessageId(remainingPinned.isEmpty() ? null : remainingPinned.get(0).getId());
            conversationRepository.save(conv);
        }

        Map<String, Object> event = new HashMap<>();
        event.put("action", "DELETE_FOR_EVERYONE");
        event.put("conversationId", saved.getConversationId().toString());
        event.put("messageId", saved.getId().toString());
        event.put("message", saved);
        try {
            messagingTemplate.convertAndSend("/topic/conversation." + saved.getConversationId(), event);
        } catch (Exception ignored) {}
        if (conv != null) {
            for (UUID pid : membershipService.getParticipantUserIds(conv)) {
                try {
                    messagingTemplate.convertAndSend("/topic/user." + pid, event);
                } catch (Exception ignored) {}
            }
        }
        return saved;
    }

    /**
     * Bulk delete messages strictly enforcing membership and per-message permissions.
     */
    @Transactional
    public Map<String, Object> bulkDeleteMessages(UUID userId, List<UUID> messageIds, String scope) {
        if (messageIds == null || messageIds.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "messageIds are required");
        }
        if (messageIds.size() > 50) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Maximum 50 messages per bulk delete");
        }
        String normalizedScope = (scope != null && !scope.isBlank()) ? scope.trim().toUpperCase() : "ME";
        if (!"ME".equals(normalizedScope) && !"EVERYONE".equals(normalizedScope)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid delete scope: " + scope);
        }

        List<UUID> uniqueIds = new ArrayList<>(new LinkedHashSet<>(messageIds));
        List<Message> targets = new ArrayList<>();
        Map<UUID, Conversation> convCache = new HashMap<>();

        // Validate permissions for ALL selected messages before applying any mutation
        for (UUID mid : uniqueIds) {
            Message msg = messageRepository.findById(mid)
                    .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Message not found: " + mid));
            Conversation conv = convCache.computeIfAbsent(msg.getConversationId(),
                    cid -> membershipService.requireMembership(cid, userId));

            if ("EVERYONE".equals(normalizedScope)) {
                boolean isSender = userId.equals(msg.getSenderId());
                boolean isAdmin = membershipService.isGroupAdmin(conv, userId);
                if (!isSender && !isAdmin) {
                    throw new ResponseStatusException(HttpStatus.FORBIDDEN,
                            "You do not have permission to delete one or more selected messages for everyone");
                }
            }
            targets.add(msg);
        }

        List<UUID> deletedIds = new ArrayList<>();
        for (Message msg : targets) {
            if ("ME".equals(normalizedScope)) {
                String current = msg.getDeletedForUserIds();
                String uidStr = userId.toString();
                if (!current.contains(uidStr)) {
                    msg.setDeletedForUserIds(current.isEmpty() ? uidStr : current + "," + uidStr);
                    messageRepository.save(msg);
                }
                deletedIds.add(msg.getId());
            } else {
                Conversation conv = convCache.get(msg.getConversationId());
                Message saved = performDeleteForEveryone(msg, conv);
                deletedIds.add(saved.getId());
            }
        }

        return Map.of(
                "success", true,
                "scope", normalizedScope,
                "deletedCount", deletedIds.size(),
                "messageIds", deletedIds
        );
    }

    public void broadcastNewMessage(Conversation conv, Message saved) {
        try {
            messagingTemplate.convertAndSend("/topic/conversation." + saved.getConversationId(), saved);
        } catch (Exception ignored) {}

        if (conv != null) {
            Set<UUID> participants = membershipService.getParticipantUserIds(conv);
            for (UUID pid : participants) {
                Map<String, Object> userEvent = new HashMap<>();
                userEvent.put("action", "NEW_MESSAGE");
                userEvent.put("conversationId", saved.getConversationId().toString());
                userEvent.put("message", saved);
                try {
                    messagingTemplate.convertAndSend("/topic/user." + pid, userEvent);
                } catch (Exception ignored) {}
            }
        }
    }
}
