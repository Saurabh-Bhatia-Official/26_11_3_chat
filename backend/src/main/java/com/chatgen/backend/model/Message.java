package com.chatgen.backend.model;

import com.fasterxml.jackson.annotation.JsonProperty;
import jakarta.persistence.*;
import java.time.Instant;
import java.util.*;

@Entity
@Table(name = "messages")
public class Message {

    @Id
    @GeneratedValue(strategy = GenerationType.UUID)
    private UUID id;

    @Column(nullable = false)
    private UUID conversationId;

    @Column(nullable = false)
    private UUID senderId;

    private String senderName;
    private String senderAvatarUrl;

    @Column(columnDefinition = "TEXT", nullable = false)
    private String content;

    @Column(length = 30)
    private String type = "TEXT"; // TEXT, IMAGE, AUDIO, VIDEO, FILE, SYSTEM

    @Column(columnDefinition = "TEXT")
    private String mediaUrl;

    private String mediaPublicId;

    private Long mediaBytes;

    @Column(name = "file_id")
    private UUID fileId;

    private UUID replyToId;

    private Boolean isEdited = false;

    private Boolean isDeleted = false;

    @Column(columnDefinition = "TEXT")
    private String deletedForUserIds = "";

    @Column(name = "is_pinned", nullable = false)
    private Boolean isPinned = false;

    @Column(name = "pinned_at")
    private Instant pinnedAt;

    @Column(name = "pinned_by_id")
    private UUID pinnedById;

    private Instant editedAt;

    private Boolean safetyFlagged = false;

    private String deliveryStatus = "SENT"; // SENT, DELIVERED, READ

    @Column(nullable = false)
    private Boolean isForwarded = false;

    private UUID forwardedFromMessageId;

    private UUID forwardedFromUserId;

    @Column(length = 100)
    private String forwardedFromName;

    @Column(length = 120)
    private String clientRequestId;

    private Instant createdAt = Instant.now();

    // Transient enriched metadata populated by ChatController/ChatStateService
    @Transient
    private List<Map<String, Object>> reactions = new ArrayList<>();

    @Transient
    private Map<String, Integer> reactionCounts = new LinkedHashMap<>();

    @Transient
    private List<UUID> readByUserIds = new ArrayList<>();

    @Transient
    private List<UUID> deliveredToUserIds = new ArrayList<>();

    public Message() {}

    public UUID getId() { return id; }
    public void setId(UUID id) { this.id = id; }

    public UUID getConversationId() { return conversationId; }
    public void setConversationId(UUID conversationId) { this.conversationId = conversationId; }

    public UUID getSenderId() { return senderId; }
    public void setSenderId(UUID senderId) { this.senderId = senderId; }

    public String getSenderName() { return senderName; }
    public void setSenderName(String senderName) { this.senderName = senderName; }

    public String getSenderAvatarUrl() { return senderAvatarUrl; }
    public void setSenderAvatarUrl(String senderAvatarUrl) { this.senderAvatarUrl = senderAvatarUrl; }

    public String getContent() { return content; }
    public void setContent(String content) { this.content = content; }

    public String getType() { return type; }
    public void setType(String type) { this.type = type; }

    public String getMediaUrl() { return mediaUrl; }
    public void setMediaUrl(String mediaUrl) { this.mediaUrl = mediaUrl; }

    public String getMediaPublicId() { return mediaPublicId; }
    public void setMediaPublicId(String mediaPublicId) { this.mediaPublicId = mediaPublicId; }

    public Long getMediaBytes() { return mediaBytes; }
    public void setMediaBytes(Long mediaBytes) { this.mediaBytes = mediaBytes; }

    public UUID getFileId() { return fileId; }
    public void setFileId(UUID fileId) { this.fileId = fileId; }

    public UUID getReplyToId() { return replyToId; }
    public void setReplyToId(UUID replyToId) { this.replyToId = replyToId; }

    public Boolean getIsEdited() { return isEdited; }
    public void setIsEdited(Boolean edited) { isEdited = edited; }

    public Boolean getIsDeleted() { return isDeleted; }
    public void setIsDeleted(Boolean deleted) { isDeleted = deleted; }

    public String getDeletedForUserIds() { return deletedForUserIds != null ? deletedForUserIds : ""; }
    public void setDeletedForUserIds(String deletedForUserIds) { this.deletedForUserIds = deletedForUserIds; }

    @JsonProperty("isPinned")
    public Boolean getIsPinned() { return isPinned != null && isPinned; }
    @JsonProperty("isPinned")
    public void setIsPinned(Boolean isPinned) { this.isPinned = isPinned != null && isPinned; }

    public Instant getPinnedAt() { return pinnedAt; }
    public void setPinnedAt(Instant pinnedAt) { this.pinnedAt = pinnedAt; }

    public UUID getPinnedById() { return pinnedById; }
    public void setPinnedById(UUID pinnedById) { this.pinnedById = pinnedById; }

    public Instant getEditedAt() { return editedAt; }
    public void setEditedAt(Instant editedAt) { this.editedAt = editedAt; }

    public Boolean getSafetyFlagged() { return safetyFlagged; }
    public void setSafetyFlagged(Boolean safetyFlagged) { this.safetyFlagged = safetyFlagged; }

    public String getDeliveryStatus() { return deliveryStatus; }
    public void setDeliveryStatus(String deliveryStatus) { this.deliveryStatus = deliveryStatus; }

    @JsonProperty("isForwarded")
    public Boolean getIsForwarded() { return isForwarded != null && isForwarded; }
    @JsonProperty("isForwarded")
    public void setIsForwarded(Boolean forwarded) { isForwarded = forwarded != null && forwarded; }

    public UUID getForwardedFromMessageId() { return forwardedFromMessageId; }
    public void setForwardedFromMessageId(UUID forwardedFromMessageId) { this.forwardedFromMessageId = forwardedFromMessageId; }

    public UUID getForwardedFromUserId() { return forwardedFromUserId; }
    public void setForwardedFromUserId(UUID forwardedFromUserId) { this.forwardedFromUserId = forwardedFromUserId; }

    public String getForwardedFromName() { return forwardedFromName; }
    public void setForwardedFromName(String forwardedFromName) { this.forwardedFromName = forwardedFromName; }

    public String getClientRequestId() { return clientRequestId; }
    public void setClientRequestId(String clientRequestId) { this.clientRequestId = clientRequestId; }

    public Instant getCreatedAt() { return createdAt; }
    public void setCreatedAt(Instant createdAt) { this.createdAt = createdAt; }

    public List<Map<String, Object>> getReactions() { return reactions; }
    public void setReactions(List<Map<String, Object>> reactions) { this.reactions = reactions; }

    public Map<String, Integer> getReactionCounts() { return reactionCounts; }
    public void setReactionCounts(Map<String, Integer> reactionCounts) { this.reactionCounts = reactionCounts; }

    public List<UUID> getReadByUserIds() { return readByUserIds; }
    public void setReadByUserIds(List<UUID> readByUserIds) { this.readByUserIds = readByUserIds; }

    public List<UUID> getDeliveredToUserIds() { return deliveredToUserIds; }
    public void setDeliveredToUserIds(List<UUID> deliveredToUserIds) { this.deliveredToUserIds = deliveredToUserIds; }
}
