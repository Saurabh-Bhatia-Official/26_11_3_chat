package com.chatgen.backend.repository;

import com.chatgen.backend.model.MessageReaction;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.Collection;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

@Repository
public interface MessageReactionRepository extends JpaRepository<MessageReaction, UUID> {
    List<MessageReaction> findByMessageIdOrderByCreatedAtAsc(UUID messageId);
    List<MessageReaction> findByMessageIdInOrderByCreatedAtAsc(Collection<UUID> messageIds);
    Optional<MessageReaction> findByMessageIdAndUserIdAndEmoji(UUID messageId, UUID userId, String emoji);
    List<MessageReaction> findByMessageIdAndUserId(UUID messageId, UUID userId);
    void deleteByMessageIdAndUserId(UUID messageId, UUID userId);
    void deleteByMessageId(UUID messageId);
}
