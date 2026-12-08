package com.chatgen.backend.service;

import com.chatgen.backend.dto.FileResponseDto;
import com.chatgen.backend.model.Conversation;
import com.chatgen.backend.model.FileMetadata;
import com.chatgen.backend.model.Message;
import com.chatgen.backend.model.User;
import com.chatgen.backend.repository.ConversationRepository;
import com.chatgen.backend.repository.FileRepository;
import com.chatgen.backend.repository.MessageRepository;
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
    private final MessageRepository messageRepository;
    private final ConversationMembershipService membershipService;
    private final CloudinaryService cloudinaryService;

    public FileService(
            FileRepository fileRepository,
            UserRepository userRepository,
            ConversationRepository conversationRepository,
            MessageRepository messageRepository,
            ConversationMembershipService membershipService,
            CloudinaryService cloudinaryService
    ) {
        this.fileRepository = fileRepository;
        this.userRepository = userRepository;
        this.conversationRepository = conversationRepository;
        this.messageRepository = messageRepository;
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
        List<FileMetadata> files = fileRepository.findByConversationIdAndIsDeletedFalseOrderByCreatedAtDesc(conversationId);
        return filterOutDeletedMessageFiles(files, requesterId).stream()
                .map(FileResponseDto::fromEntity)
                .toList();
    }

    public List<FileResponseDto> listMyFiles(UUID uploaderId) {
        return listAccessibleFiles(uploaderId, null, null, null, "date", "desc");
    }

    public List<FileResponseDto> listAccessibleFiles(
            UUID requesterId,
            String category,
            UUID conversationId,
            String query,
            String sortBy,
            String sortDir
    ) {
        List<FileMetadata> candidates;
        if (conversationId != null) {
            membershipService.requireMembership(conversationId, requesterId);
            candidates = fileRepository.findByConversationIdAndIsDeletedFalseOrderByCreatedAtDesc(conversationId);
        } else {
            List<UUID> permittedConvIds = conversationRepository.findVisibleForUser(requesterId, requesterId.toString())
                    .stream()
                    .filter(c -> membershipService.isMember(c, requesterId))
                    .map(Conversation::getId)
                    .toList();
            Map<UUID, FileMetadata> merged = new LinkedHashMap<>();
            if (!permittedConvIds.isEmpty()) {
                for (FileMetadata fm : fileRepository.findByConversationIdInAndIsDeletedFalseOrderByCreatedAtDesc(permittedConvIds)) {
                    merged.put(fm.getId(), fm);
                }
            }
            for (FileMetadata fm : fileRepository.findByUploaderIdAndIsDeletedFalseOrderByCreatedAtDesc(requesterId)) {
                if (fm.getConversationId() == null) {
                    merged.putIfAbsent(fm.getId(), fm);
                }
            }
            candidates = new ArrayList<>(merged.values());
        }

        List<FileMetadata> visible = filterOutDeletedMessageFiles(candidates, requesterId);

        String catFilter = category != null ? category.trim().toUpperCase(Locale.ROOT) : "";
        String qFilter = query != null ? query.trim().toLowerCase(Locale.ROOT) : "";

        List<FileMetadata> filtered = new ArrayList<>();
        for (FileMetadata f : visible) {
            if (!catFilter.isEmpty() && !"ALL".equals(catFilter)) {
                String fc = f.getFileCategory() != null ? f.getFileCategory().toUpperCase(Locale.ROOT) : "OTHER";
                if ("DOCUMENTS".equals(catFilter)) {
                    if (!Set.of("DOCUMENT", "SPREADSHEET", "PRESENTATION").contains(fc)) continue;
                } else if ("IMAGES".equals(catFilter)) {
                    if (!"IMAGE".equals(fc)) continue;
                } else if ("VIDEOS".equals(catFilter)) {
                    if (!"VIDEO".equals(fc)) continue;
                } else if ("PDFS".equals(catFilter)) {
                    if (!"PDF".equals(fc)) continue;
                } else if ("OTHER_FILES".equals(catFilter)) {
                    if (!Set.of("OTHER", "SPREADSHEET", "PRESENTATION").contains(fc)) continue;
                } else if (!catFilter.equals(fc)) {
                    continue;
                }
            }
            if (!qFilter.isEmpty()) {
                String name = f.getDisplayName() != null ? f.getDisplayName().toLowerCase(Locale.ROOT) : "";
                String ext = f.getFileExtension() != null ? f.getFileExtension().toLowerCase(Locale.ROOT) : "";
                if (!name.contains(qFilter) && !ext.contains(qFilter)) continue;
            }
            filtered.add(f);
        }

        boolean asc = "asc".equalsIgnoreCase(sortDir);
        String sortKey = sortBy != null ? sortBy.trim().toLowerCase(Locale.ROOT) : "date";
        Comparator<FileMetadata> cmp = switch (sortKey) {
            case "name" -> Comparator.comparing(
                    f -> f.getDisplayName() != null ? f.getDisplayName().toLowerCase(Locale.ROOT) : "");
            case "type" -> Comparator.comparing(
                    (FileMetadata f) -> f.getFileCategory() != null ? f.getFileCategory() : "")
                    .thenComparing(f -> f.getFileExtension() != null ? f.getFileExtension() : "")
                    .thenComparing(f -> f.getDisplayName() != null ? f.getDisplayName().toLowerCase(Locale.ROOT) : "");
            default -> Comparator.comparing(
                    (FileMetadata f) -> f.getCreatedAt() != null ? f.getCreatedAt() : Instant.EPOCH);
        };
        if (!asc) {
            cmp = cmp.reversed();
        }
        filtered.sort(cmp);
        return filtered.stream().map(FileResponseDto::fromEntity).toList();
    }

    private List<FileMetadata> filterOutDeletedMessageFiles(List<FileMetadata> files, UUID requesterId) {
        if (files.isEmpty()) return files;
        Set<UUID> msgIds = files.stream()
                .map(FileMetadata::getMessageId)
                .filter(Objects::nonNull)
                .collect(java.util.stream.Collectors.toSet());
        Map<UUID, Message> msgById = new HashMap<>();
        if (!msgIds.isEmpty()) {
            messageRepository.findAllById(msgIds).forEach(m -> msgById.put(m.getId(), m));
        }
        String uidStr = requesterId.toString();
        List<FileMetadata> result = new ArrayList<>(files.size());
        for (FileMetadata fm : files) {
            if (fm.getMessageId() != null) {
                Message m = msgById.get(fm.getMessageId());
                if (m != null && (Boolean.TRUE.equals(m.getIsDeleted()) || m.getDeletedForUserIds().contains(uidStr))) {
                    continue;
                }
            }
            result.add(fm);
        }
        return result;
    }

    @Transactional
    public FileMetadata cloneAttachmentForForward(Message srcMsg, UUID senderId, UUID targetConvId, UUID newMessageId) {
        Optional<FileMetadata> sourceOpt = Optional.empty();
        if (srcMsg.getFileId() != null) {
            sourceOpt = fileRepository.findByIdAndIsDeletedFalse(srcMsg.getFileId());
        }
        if (sourceOpt.isEmpty() && srcMsg.getId() != null) {
            List<FileMetadata> linked = fileRepository.findByMessageIdAndIsDeletedFalse(srcMsg.getId());
            if (!linked.isEmpty()) {
                sourceOpt = Optional.of(linked.get(0));
            }
        }
        if (sourceOpt.isEmpty() && srcMsg.getMediaUrl() != null && !srcMsg.getMediaUrl().isBlank()) {
            sourceOpt = fileRepository.findFirstByCloudinaryUrlAndIsDeletedFalse(srcMsg.getMediaUrl());
        }
        if (sourceOpt.isEmpty()) {
            return null;
        }
        FileMetadata srcFile = sourceOpt.get();
        String senderName = userRepository.findById(senderId).map(User::getDisplayName).orElse(srcFile.getUploaderName());

        FileMetadata clone = new FileMetadata();
        clone.setConversationId(targetConvId);
        clone.setMessageId(newMessageId);
        clone.setUploaderId(senderId);
        clone.setUploaderName(senderName);
        clone.setOriginalFilename(srcFile.getOriginalFilename());
        clone.setDisplayName(srcFile.getDisplayName());
        clone.setContentType(srcFile.getContentType());
        clone.setFileExtension(srcFile.getFileExtension());
        clone.setFileCategory(srcFile.getFileCategory());
        clone.setFileSize(srcFile.getFileSize());
        clone.setCloudinaryPublicId(srcFile.getCloudinaryPublicId());
        clone.setCloudinaryResourceType(srcFile.getCloudinaryResourceType());
        clone.setCloudinaryUrl(srcFile.getCloudinaryUrl());
        clone.setIsDeleted(false);
        clone.setCreatedAt(Instant.now());
        clone.setUpdatedAt(Instant.now());
        return fileRepository.save(clone);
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

        String pubId = file.getCloudinaryPublicId();
        boolean sharedBlob = pubId != null && !pubId.isBlank()
                && fileRepository.countByCloudinaryPublicIdAndIsDeletedFalse(pubId) > 1;
        if (!sharedBlob) {
            if (pubId != null && !pubId.isBlank()) {
                cloudinaryService.deleteFile(pubId, file.getCloudinaryResourceType());
            } else if (file.getCloudinaryUrl() != null) {
                cloudinaryService.deleteFileByUrl(file.getCloudinaryUrl());
            }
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

        if (file.getMessageId() != null) {
            Message linked = messageRepository.findById(file.getMessageId()).orElse(null);
            if (linked != null && (Boolean.TRUE.equals(linked.getIsDeleted())
                    || linked.getDeletedForUserIds().contains(requesterId.toString()))) {
                throw new ResponseStatusException(HttpStatus.NOT_FOUND, "File has been deleted");
            }
        }
        if (file.getConversationId() != null) {
            membershipService.requireMembership(file.getConversationId(), requesterId);
            return file;
        }
        if (requesterId.equals(file.getUploaderId())) {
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
