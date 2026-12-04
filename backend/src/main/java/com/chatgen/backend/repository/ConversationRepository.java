package com.chatgen.backend.repository;

import com.chatgen.backend.model.Conversation;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

@Repository
public interface ConversationRepository extends JpaRepository<Conversation, UUID> {
    List<Conversation> findAllByOrderByLastMessageAtDesc();
    List<Conversation> findByParticipant1IdOrParticipant2IdOrderByLastMessageAtDesc(UUID p1, UUID p2);
    Optional<Conversation> findFirstByParticipant1IdAndParticipant2Id(UUID p1, UUID p2);

    @Query("""
        SELECT c FROM Conversation c
        WHERE (
            c.participant1Id = :userId
            OR c.participant2Id = :userId
            OR c.createdBy = :userId
            OR EXISTS (
                SELECT 1 FROM ConversationMember cm
                WHERE cm.conversationId = c.id AND cm.userId = :userId
            )
            OR (c.isGroup = true AND (
                COALESCE(c.participantIds, '') LIKE CONCAT('%', :userIdStr, '%')
                OR COALESCE(c.groupAdminIds, '') LIKE CONCAT('%', :userIdStr, '%')
            ))
        )
        ORDER BY c.lastMessageAt DESC
    """)
    List<Conversation> findVisibleForUser(@Param("userId") UUID userId, @Param("userIdStr") String userIdStr);

    @Query("""
        SELECT c FROM Conversation c
        WHERE (
            c.participant1Id = :userId
            OR c.participant2Id = :userId
            OR c.createdBy = :userId
            OR EXISTS (
                SELECT 1 FROM ConversationMember cm
                WHERE cm.conversationId = c.id AND cm.userId = :userId
            )
            OR (c.isGroup = true AND (
                COALESCE(c.participantIds, '') LIKE CONCAT('%', :userIdStr, '%')
                OR COALESCE(c.groupAdminIds, '') LIKE CONCAT('%', :userIdStr, '%')
            ))
        )
        AND (
            LOWER(COALESCE(c.title, '')) LIKE LOWER(CONCAT('%', :q, '%'))
            OR LOWER(COALESCE(c.description, '')) LIKE LOWER(CONCAT('%', :q, '%'))
            OR LOWER(COALESCE(c.participant1Name, '')) LIKE LOWER(CONCAT('%', :q, '%'))
            OR LOWER(COALESCE(c.participant2Name, '')) LIKE LOWER(CONCAT('%', :q, '%'))
        )
        ORDER BY c.lastMessageAt DESC
    """)
    Page<Conversation> searchForUser(
            @Param("userId") UUID userId,
            @Param("userIdStr") String userIdStr,
            @Param("q") String query,
            Pageable pageable
    );
}
