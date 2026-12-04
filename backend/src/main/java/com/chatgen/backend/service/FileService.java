package com.chatgen.backend.service;

import com.chatgen.backend.dto.FileResponseDto;
import com.chatgen.backend.model.Conversation;
import com.chatgen.backend.model.FileMetadata;
import com.chatgen.backend.model.User;
import com.chatgen.backend.repository.ConversationRepository;
import com.chatgen.backend.repository.FileRepository;
import com.chatgen.backend.repository.UserRepository;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.web.server.ResponseStatusException;

import java.io.IOException;
import java.time.Instant;
import java.util.*;

@Service
public class FileService {

    private static final int MAX_BATCH_FILES = 10;

    private final FileRepository fileRepository;
    private final UserRepository userRepository;
    private final ConversationRepository conversationRepository;
    private final ConversationMembershipService membershipService;
    private final CloudinaryService cloudinaryService;

    public FileService(
            FileRepository fileRepository,
            UserRepository userRepository,
            ConversationRepository conversationRepository,
            ConversationMembershipService membershipService,
            CloudinaryService cloudinaryService
    ) {
        this.fileRepository = fileRepository;
        this.userRepository = userRepository;
        this.conversationRepository = conversationRepository;
        this.membershipService = membershipService;
        this.cloudinaryService = cloudinaryService;
    }

    public record DownloadedFile(FileMetadata metadata, byte[] bytes) {}

    @Transactional
    public FileResponseDto uploadFile(
            MultipartFile file,
            UUID uploaderId,
            UUID conversationId,
            UUID messageId,
            String folder
    ) throws IOException {
        if (conversationId != null) {
            membershipService.requireMembership(conversationId, uploaderId);
        }

        User uploader = userRepository.findById(uploaderId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED, "User not found"));

        Map<String, Object> uploaded = cloudinaryService.uploadFile(file, folder);
        String originalFilename = String.valueOf(uploaded.get("original_filename"));
        String ext = cloudinaryService.extractExtension(originalFilename);
        String contentType = String.valueOf(uploaded.get("content_type"));

        FileMetadata entity = new FileMetadata();
        entity.setConversationId(conversationId);
        entity.setMessageId(messageId);
        entity.setUploaderId(uploaderId);
        entity.setUploaderName(uploader.getDisplayName());
        entity.setOriginalFilename(originalFilename);
        entity.setDisplayName(originalFilename);
        entity.setContentType(contentType);
        entity.setFileExtension(ext);
        entity.setFileCategory(String.valueOf(uploaded.get("category")));
        Object bytesObj = uploaded.get("bytes");
        entity.setFileSize(bytesObj instanceof Number n ? n.longValue() : file.getSize());
        entity.setCloudinaryPublicId(uploaded.get("public_id") != null ? uploaded.get("public_id").toString() : null);
        entity.setCloudinaryResourceType(uploaded.get("resource_type") != null ? uploaded.get("resource_type").toString() : "raw");
        entity.setCloudinaryUrl(String.valueOf(uploaded.get("url")));
        entity.setIsDeleted(false);
        entity.setCreatedAt(Instant.now());
        entity.setUpdatedAt(Instant.now());

        FileMetadata saved = fileRepository.save(entity);
        return FileResponseDto.fromEntity(saved);
    }

    @Transactional
    public List<FileResponseDto> uploadMultipleFiles(
            List<MultipartFile> files,
            UUID uploaderId,
            UUID conversationId,
            String folder
    ) throws IOException {
        if (files == null || files.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "At least one file is required");
        }
        if (files.size() > MAX_BATCH_FILES) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Maximum " + MAX_BATCH_FILES + " files allowed per upload");
        }
        if (conversationId != null) {
            membershipService.requireMembership(conversationId, uploaderId);
        }

        List<FileResponseDto> results = new ArrayList<>(files.size());
        for (MultipartFile file : files) {
            results.add(uploadFile(file, uploaderId, conversationId, null, folder));
        }
        return results;
    }

    public FileResponseDto getMetadata(UUID fileId, UUID requesterId) {
        FileMetadata file = requireAuthorizedFile(fileId, requesterId);
        return FileResponseDto.fromEntity(file);
    }

    public List<FileResponseDto> listConversationFiles(UUID conversationId, UUID requesterId) {
        membershipService.requireMembership(conversationId, requesterId);
        return fileRepository.findByConversationIdAndIsDeletedFalseOrderByCreatedAtDesc(conversationId)
                .stream()
                .map(FileResponseDto::fromEntity)
                .toList();
    }

    public List<FileResponseDto> listMyFiles(UUID uploaderId) {
        return fileRepository.findByUploaderIdAndIsDeletedFalseOrderByCreatedAtDesc(uploaderId)
                .stream()
                .map(FileResponseDto::fromEntity)
                .toList();
    }

    public DownloadedFile downloadFile(UUID fileId, UUID requesterId) {
        FileMetadata file = requireAuthorizedFile(fileId, requesterId);
        try {
            byte[] data = cloudinaryService.fetchFileBytes(
                    file.getCloudinaryUrl(),
                    file.getCloudinaryPublicId(),
                    file.getCloudinaryResourceType()
            );
            return new DownloadedFile(file, data);
        } catch (IOException e) {
            throw new ResponseStatusException(
                    HttpStatus.NOT_FOUND,
                    "File content is currently unavailable or expired in cloud storage"
            );
        }
    }

    @Transactional
    public FileResponseDto renameFile(UUID fileId, UUID requesterId, String rawNewName) {
        if (rawNewName == null || rawNewName.isBlank()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "New filename is required");
        }
        FileMetadata file = requireAuthorizedFile(fileId, requesterId);
        enforceModifyPermission(file, requesterId);

        String cleanName = cloudinaryService.sanitizeFilename(rawNewName);
        if (file.getFileExtension() != null && !file.getFileExtension().isBlank() && !cleanName.contains(".")) {
            cleanName = cleanName + "." + file.getFileExtension();
        }
        file.setDisplayName(cleanName);
        file.setUpdatedAt(Instant.now());
        return FileResponseDto.fromEntity(fileRepository.save(file));
    }

    @Transactional
    public void deleteFile(UUID fileId, UUID requesterId) {
        FileMetadata file = requireAuthorizedFile(fileId, requesterId);
        enforceModifyPermission(file, requesterId);

        if (file.getCloudinaryPublicId() != null && !file.getCloudinaryPublicId().isBlank()) {
            cloudinaryService.deleteFile(file.getCloudinaryPublicId(), file.getCloudinaryResourceType());
        } else if (file.getCloudinaryUrl() != null) {
            cloudinaryService.deleteFileByUrl(file.getCloudinaryUrl());
        }

        file.setIsDeleted(true);
        file.setUpdatedAt(Instant.now());
        fileRepository.save(file);
    }

    @Transactional
    public void deleteAuthorizedByUrlOrPublicId(String publicId, String url, String resourceType, UUID requesterId) {
        Optional<FileMetadata> found = Optional.empty();
        if (publicId != null && !publicId.isBlank()) {
            found = fileRepository.findFirstByCloudinaryPublicIdAndIsDeletedFalse(publicId.trim());
        } else if (url != null && !url.isBlank()) {
            found = fileRepository.findFirstByCloudinaryUrlAndIsDeletedFalse(url.trim());
        }

        if (found.isPresent()) {
            deleteFile(found.get().getId(), requesterId);
            return;
        }

        // Fallback check for legacy avatars/uploads without a FileMetadata row:
        // Only allow admins or matching user avatar owners
        User requester = userRepository.findById(requesterId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED, "User not found"));
        boolean ownsLegacyUrl = url != null && (url.equals(requester.getAvatarUrl()) || url.equals(requester.getCustomLogoUrl()));
        if (!Boolean.TRUE.equals(requester.getIsAdmin()) && !ownsLegacyUrl) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "You do not have permission to delete this media asset");
        }

        if (publicId != null && !publicId.isBlank()) {
            if (resourceType != null && !resourceType.isBlank()) {
                cloudinaryService.deleteFile(publicId.trim(), resourceType.trim());
            } else {
                cloudinaryService.deleteFile(publicId.trim());
            }
        } else if (url != null && !url.isBlank()) {
            cloudinaryService.deleteFileByUrl(url.trim());
        }
    }

    public FileMetadata requireAuthorizedFile(UUID fileId, UUID requesterId) {
        FileMetadata file = fileRepository.findByIdAndIsDeletedFalse(fileId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "File not found"));

        if (requesterId.equals(file.getUploaderId())) {
            return file;
        }
        if (file.getConversationId() != null) {
            membershipService.requireMembership(file.getConversationId(), requesterId);
            return file;
        }
        throw new ResponseStatusException(HttpStatus.FORBIDDEN, "You do not have access to this file");
    }

    private void enforceModifyPermission(FileMetadata file, UUID requesterId) {
        if (requesterId.equals(file.getUploaderId())) {
            return;
        }
        if (file.getConversationId() != null) {
            Conversation conv = conversationRepository.findById(file.getConversationId()).orElse(null);
            if (conv != null && membershipService.isGroupAdmin(conv, requesterId)) {
                return;
            }
        }
        User requester = userRepository.findById(requesterId).orElse(null);
        if (requester != null && Boolean.TRUE.equals(requester.getIsAdmin())) {
            return;
        }
        throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Only the uploader or an administrator can modify this file");
    }
}
