package com.chatgen.backend.model;

import jakarta.persistence.*;
import java.time.Instant;
import java.util.UUID;

@Entity
@Table(
    name = "conversation_members",
    uniqueConstraints = @UniqueConstraint(columnNames = {"conversation_id", "user_id"})
)
public class ConversationMember {

    @Id
    @GeneratedValue(strategy = GenerationType.UUID)
    private UUID id;

    @Column(name = "conversation_id", nullable = false)
    private UUID conversationId;

    @Column(name = "user_id", nullable = false)
    private UUID userId;

    @Column(length = 20)
    private String role = "MEMBER";

    @Column(nullable = false)
    private Boolean muted = false;

    private Instant mutedUntil;

    @Column(nullable = false)
    private Boolean pinned = false;

    private Instant pinnedAt;

    @Column(nullable = false)
    private Boolean archived = false;

    private Instant archivedAt;

    private Instant lastReadAt;

    private UUID lastReadMessageId;

    @Column(name = "wallpaper_type", length = 30, nullable = false)
    private String wallpaperType = "DEFAULT";

    @Column(name = "wallpaper_value", columnDefinition = "TEXT")
    private String wallpaperValue;

    @Column(name = "chat_accent_color", length = 30)
    private String chatAccentColor;

    private Instant joinedAt = Instant.now();

    public ConversationMember() {}

    public UUID getId() { return id; }
    public void setId(UUID id) { this.id = id; }

    public UUID getConversationId() { return conversationId; }
    public void setConversationId(UUID conversationId) { this.conversationId = conversationId; }

    public UUID getUserId() { return userId; }
    public void setUserId(UUID userId) { this.userId = userId; }

    public String getRole() { return role; }
    public void setRole(String role) { this.role = role; }

    public Boolean getMuted() { return muted != null && muted; }
    public void setMuted(Boolean muted) { this.muted = muted != null && muted; }

    public Instant getMutedUntil() { return mutedUntil; }
    public void setMutedUntil(Instant mutedUntil) { this.mutedUntil = mutedUntil; }

    @Transient
    public boolean isCurrentlyMuted() {
        if (!Boolean.TRUE.equals(muted)) return false;
        return mutedUntil == null || mutedUntil.isAfter(Instant.now());
    }

    public Boolean getPinned() { return pinned != null && pinned; }
    public void setPinned(Boolean pinned) { this.pinned = pinned != null && pinned; }

    public Instant getPinnedAt() { return pinnedAt; }
    public void setPinnedAt(Instant pinnedAt) { this.pinnedAt = pinnedAt; }

    public Boolean getArchived() { return archived != null && archived; }
    public void setArchived(Boolean archived) { this.archived = archived != null && archived; }

    public Instant getArchivedAt() { return archivedAt; }
    public void setArchivedAt(Instant archivedAt) { this.archivedAt = archivedAt; }

    public Instant getLastReadAt() { return lastReadAt; }
    public void setLastReadAt(Instant lastReadAt) { this.lastReadAt = lastReadAt; }

    public UUID getLastReadMessageId() { return lastReadMessageId; }
    public void setLastReadMessageId(UUID lastReadMessageId) { this.lastReadMessageId = lastReadMessageId; }

    public String getWallpaperType() { return wallpaperType != null ? wallpaperType : "DEFAULT"; }
    public void setWallpaperType(String wallpaperType) { this.wallpaperType = wallpaperType != null ? wallpaperType : "DEFAULT"; }

    public String getWallpaperValue() { return wallpaperValue; }
    public void setWallpaperValue(String wallpaperValue) { this.wallpaperValue = wallpaperValue; }

    public String getChatAccentColor() { return chatAccentColor; }
    public void setChatAccentColor(String chatAccentColor) { this.chatAccentColor = chatAccentColor; }

    public Instant getJoinedAt() { return joinedAt; }
    public void setJoinedAt(Instant joinedAt) { this.joinedAt = joinedAt; }
}
