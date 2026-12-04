package com.chatgen.backend.repository;

import com.chatgen.backend.model.MessageReadReceipt;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.util.Collection;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

@Repository
public interface MessageReadReceiptRepository extends JpaRepository<MessageReadReceipt, UUID> {
    Optional<MessageReadReceipt> findByMessageIdAndUserId(UUID messageId, UUID userId);
    List<MessageReadReceipt> findByMessageIdIn(Collection<UUID> messageIds);
    List<MessageReadReceipt> findByConversationIdAndUserId(UUID conversationId, UUID userId);

    @Query("""
        SELECT r.messageId FROM MessageReadReceipt r
        WHERE r.conversationId = :conversationId AND r.userId = :userId AND r.readAt IS NOT NULL
    """)
    List<UUID> findReadMessageIdsInConversation(@Param("conversationId") UUID conversationId, @Param("userId") UUID userId);

    void deleteByConversationId(UUID conversationId);
}
