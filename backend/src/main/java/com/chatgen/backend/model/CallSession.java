package com.chatgen.backend.model;

import jakarta.persistence.*;
import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "call_sessions")
public class CallSession {

    @Id
    @GeneratedValue(strategy = GenerationType.UUID)
    private UUID id;

    @Column(nullable = false)
    private UUID conversationId;

    @Column(nullable = false)
    private UUID callerId;

    private String callerName;

    @Column(columnDefinition = "TEXT")
    private String callerAvatarUrl;

    @Column(nullable = false)
    private UUID receiverId;

    private String receiverName;

    @Column(name = "receiver_avatar_url", columnDefinition = "TEXT")
    private String receiverAvatarUrl;

    @Column(length = 20)
    private String callType = "AUDIO"; // AUDIO, VIDEO

    @Column(length = 30)
    private String status = "RINGING"; // RINGING, ACCEPTED, REJECTED, ENDED, MISSED

    private Instant startedAt;

    private Instant answeredAt;

    private Instant endedAt;

    @Column(name = "last_heartbeat_at")
    private Instant lastHeartbeatAt;

    private Integer durationSeconds = 0;

    @Column(length = 50)
    private String terminationReason; // NORMAL, CANCELLED, REJECTED, BUSY, TIMEOUT, FAILED

    private Instant createdAt = Instant.now();

    public CallSession() {}

    public UUID getId() { return id; }
    public void setId(UUID id) { this.id = id; }

    public UUID getConversationId() { return conversationId; }
    public void setConversationId(UUID conversationId) { this.conversationId = conversationId; }

    public UUID getCallerId() { return callerId; }
    public void setCallerId(UUID callerId) { this.callerId = callerId; }

    public String getCallerName() { return callerName; }
    public void setCallerName(String callerName) { this.callerName = callerName; }

    public String getCallerAvatarUrl() { return callerAvatarUrl; }
    public void setCallerAvatarUrl(String callerAvatarUrl) { this.callerAvatarUrl = callerAvatarUrl; }

    public UUID getReceiverId() { return receiverId; }
    public void setReceiverId(UUID receiverId) { this.receiverId = receiverId; }

    public String getReceiverName() { return receiverName; }
    public void setReceiverName(String receiverName) { this.receiverName = receiverName; }

    public String getReceiverAvatarUrl() { return receiverAvatarUrl; }
    public void setReceiverAvatarUrl(String receiverAvatarUrl) { this.receiverAvatarUrl = receiverAvatarUrl; }

    public String getCallType() { return callType; }
    public void setCallType(String callType) { this.callType = callType; }

    public String getStatus() { return status; }
    public void setStatus(String status) { this.status = status; }

    public Instant getStartedAt() { return startedAt; }
    public void setStartedAt(Instant startedAt) { this.startedAt = startedAt; }

    public Instant getAnsweredAt() { return answeredAt; }
    public void setAnsweredAt(Instant answeredAt) { this.answeredAt = answeredAt; }

    public Instant getEndedAt() { return endedAt; }
    public void setEndedAt(Instant endedAt) { this.endedAt = endedAt; }

    public Instant getLastHeartbeatAt() { return lastHeartbeatAt; }
    public void setLastHeartbeatAt(Instant lastHeartbeatAt) { this.lastHeartbeatAt = lastHeartbeatAt; }

    public Integer getDurationSeconds() { return durationSeconds != null ? durationSeconds : 0; }
    public void setDurationSeconds(Integer durationSeconds) { this.durationSeconds = durationSeconds; }

    public String getTerminationReason() { return terminationReason; }
    public void setTerminationReason(String terminationReason) { this.terminationReason = terminationReason; }

    public Instant getCreatedAt() { return createdAt; }
    public void setCreatedAt(Instant createdAt) { this.createdAt = createdAt; }
}
