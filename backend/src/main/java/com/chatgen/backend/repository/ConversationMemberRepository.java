package com.chatgen.backend.repository;

import com.chatgen.backend.model.ConversationMember;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

@Repository
public interface ConversationMemberRepository extends JpaRepository<ConversationMember, UUID> {
    Optional<ConversationMember> findByConversationIdAndUserId(UUID conversationId, UUID userId);
    List<ConversationMember> findByConversationId(UUID conversationId);
    List<ConversationMember> findByUserId(UUID userId);
    boolean existsByConversationIdAndUserId(UUID conversationId, UUID userId);
    void deleteByConversationId(UUID conversationId);
    void deleteByConversationIdAndUserId(UUID conversationId, UUID userId);
}
