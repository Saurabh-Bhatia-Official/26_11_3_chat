package com.chatgen.backend.repository;

import com.chatgen.backend.model.FileMetadata;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

@Repository
public interface FileRepository extends JpaRepository<FileMetadata, UUID> {
    Optional<FileMetadata> findByIdAndIsDeletedFalse(UUID id);
    List<FileMetadata> findByConversationIdAndIsDeletedFalseOrderByCreatedAtDesc(UUID conversationId);
    List<FileMetadata> findByUploaderIdAndIsDeletedFalseOrderByCreatedAtDesc(UUID uploaderId);
    List<FileMetadata> findByMessageIdAndIsDeletedFalse(UUID messageId);
    Optional<FileMetadata> findFirstByCloudinaryUrlAndIsDeletedFalse(String cloudinaryUrl);
    Optional<FileMetadata> findFirstByCloudinaryPublicIdAndIsDeletedFalse(String cloudinaryPublicId);
}
