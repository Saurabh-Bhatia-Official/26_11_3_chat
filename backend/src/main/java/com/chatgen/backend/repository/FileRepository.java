package com.chatgen.backend.repository;

import com.chatgen.backend.model.FileMetadata;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.Collection;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

@Repository
public interface FileRepository extends JpaRepository<FileMetadata, UUID> {
    Optional<FileMetadata> findByIdAndIsDeletedFalse(UUID id);
    List<FileMetadata> findByConversationIdAndIsDeletedFalseOrderByCreatedAtDesc(UUID conversationId);
    List<FileMetadata> findByConversationIdInAndIsDeletedFalseOrderByCreatedAtDesc(Collection<UUID> conversationIds);
    List<FileMetadata> findByUploaderIdAndIsDeletedFalseOrderByCreatedAtDesc(UUID uploaderId);
    List<FileMetadata> findByMessageIdAndIsDeletedFalse(UUID messageId);
    List<FileMetadata> findByMessageIdInAndIsDeletedFalse(Collection<UUID> messageIds);
    long countByCloudinaryPublicIdAndIsDeletedFalse(String cloudinaryPublicId);
    Optional<FileMetadata> findFirstByCloudinaryUrlAndIsDeletedFalse(String cloudinaryUrl);
    Optional<FileMetadata> findFirstByCloudinaryPublicIdAndIsDeletedFalse(String cloudinaryPublicId);
}
