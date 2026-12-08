package com.chatgen.backend.repository;

import com.chatgen.backend.model.Message;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.time.Instant;
import java.util.Collection;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

@Repository
public interface MessageRepository extends JpaRepository<Message, UUID> {
    List<Message> findByConversationIdOrderByCreatedAtAsc(UUID conversationId);
    List<Message> findByConversationIdAndContentContainingIgnoreCase(UUID conversationId, String query);
    List<Message> findByConversationIdAndIsPinnedTrueAndIsDeletedFalseOrderByPinnedAtDesc(UUID conversationId);
    long countByMediaPublicIdAndIsDeletedFalse(String mediaPublicId);

    @Query("""
        SELECT m FROM Message m
        WHERE m.conversationId = :conversationId
          AND COALESCE(m.deletedForUserIds, '') NOT LIKE CONCAT('%', :userIdStr, '%')
        ORDER BY m.createdAt DESC
    """)
    Page<Message> findPagedByConversationId(
            @Param("conversationId") UUID conversationId,
            @Param("userIdStr") String userIdStr,
            Pageable pageable
    );

    Optional<Message> findFirstBySenderIdAndConversationIdAndClientRequestId(
            UUID senderId,
            UUID conversationId,
            String clientRequestId
    );

    @Query("""
        SELECT m FROM Message m
        WHERE m.conversationId = :conversationId
          AND m.senderId <> :userId
          AND COALESCE(m.isDeleted, false) = false
          AND COALESCE(m.type, 'TEXT') <> 'SYSTEM'
          AND NOT EXISTS (
              SELECT 1 FROM MessageReadReceipt r
              WHERE r.messageId = m.id AND r.userId = :userId AND r.readAt IS NOT NULL
          )
        ORDER BY m.createdAt ASC
    """)
    List<Message> findUnreadMessagesForUserInConversation(
            @Param("conversationId") UUID conversationId,
            @Param("userId") UUID userId
    );

    @Query("""
        SELECT m FROM Message m
        WHERE m.conversationId = :conversationId
          AND m.senderId <> :userId
          AND COALESCE(m.isDeleted, false) = false
          AND COALESCE(m.type, 'TEXT') <> 'SYSTEM'
          AND NOT EXISTS (
              SELECT 1 FROM MessageReadReceipt r
              WHERE r.messageId = m.id AND r.userId = :userId AND r.deliveredAt IS NOT NULL
          )
        ORDER BY m.createdAt ASC
    """)
    List<Message> findUndeliveredMessagesForUserInConversation(
            @Param("conversationId") UUID conversationId,
            @Param("userId") UUID userId
    );

    @Query("""
        SELECT m.conversationId, COUNT(m) FROM Message m
        WHERE m.conversationId IN :conversationIds
          AND m.senderId <> :userId
          AND COALESCE(m.isDeleted, false) = false
          AND COALESCE(m.type, 'TEXT') <> 'SYSTEM'
          AND COALESCE(m.deletedForUserIds, '') NOT LIKE CONCAT('%', :userIdStr, '%')
          AND NOT EXISTS (
              SELECT 1 FROM MessageReadReceipt r
              WHERE r.messageId = m.id AND r.userId = :userId AND r.readAt IS NOT NULL
          )
        GROUP BY m.conversationId
    """)
    List<Object[]> countUnreadByConversationIds(
            @Param("conversationIds") Collection<UUID> conversationIds,
            @Param("userId") UUID userId,
            @Param("userIdStr") String userIdStr
    );

    @Query("""
        SELECT m FROM Message m
        WHERE m.conversationId IN :permittedConversationIds
          AND COALESCE(m.isDeleted, false) = false
          AND COALESCE(m.type, 'TEXT') <> 'SYSTEM'
          AND COALESCE(m.deletedForUserIds, '') NOT LIKE CONCAT('%', :userIdStr, '%')
          AND LOWER(m.content) LIKE LOWER(CONCAT('%', :q, '%'))
          AND (:fromDate IS NULL OR m.createdAt >= :fromDate)
          AND (:toDate IS NULL OR m.createdAt <= :toDate)
        ORDER BY m.createdAt DESC
    """)
    Page<Message> searchPermittedMessages(
            @Param("permittedConversationIds") Collection<UUID> permittedConversationIds,
            @Param("userIdStr") String userIdStr,
            @Param("q") String query,
            @Param("fromDate") Instant fromDate,
            @Param("toDate") Instant toDate,
            Pageable pageable
    );
}
