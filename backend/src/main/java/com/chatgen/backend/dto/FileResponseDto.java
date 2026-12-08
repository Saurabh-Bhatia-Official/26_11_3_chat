package com.chatgen.backend.dto;

import com.chatgen.backend.model.FileMetadata;
import com.fasterxml.jackson.annotation.JsonProperty;

import java.time.Instant;
import java.util.UUID;

/**
 * Public API response DTO for stored file metadata and secure access URLs.
 */
public class FileResponseDto {

    private UUID id;
    private UUID conversationId;
    private UUID messageId;
    private UUID uploaderId;
    private String uploaderName;
    private String originalFilename;
    private String displayName;
    private String contentType;
    private String fileExtension;
    private String fileCategory;
    private long fileSize;
    private String url;
    private String downloadUrl;
    private String previewUrl;
    private String publicId;
    private String resourceType;
    private Instant createdAt;
    private Instant updatedAt;

    public static FileResponseDto fromEntity(FileMetadata entity) {
        FileResponseDto dto = new FileResponseDto();
        dto.setId(entity.getId());
        dto.setConversationId(entity.getConversationId());
        dto.setMessageId(entity.getMessageId());
        dto.setUploaderId(entity.getUploaderId());
        dto.setUploaderName(entity.getUploaderName());
        dto.setOriginalFilename(entity.getOriginalFilename());
        dto.setDisplayName(entity.getDisplayName());
        dto.setContentType(entity.getContentType());
        dto.setFileExtension(entity.getFileExtension());
        dto.setFileCategory(entity.getFileCategory());
        dto.setFileSize(entity.getFileSize() != null ? entity.getFileSize() : 0L);
        String protectedPath = "/api/files/" + entity.getId() + "/preview";
        dto.setUrl(entity.getConversationId() != null ? protectedPath : entity.getCloudinaryUrl());
        dto.setDownloadUrl("/api/files/" + entity.getId() + "/download");
        dto.setPreviewUrl(protectedPath);
        dto.setPublicId(entity.getConversationId() != null ? null : entity.getCloudinaryPublicId());
        dto.setResourceType(entity.getCloudinaryResourceType());
        dto.setCreatedAt(entity.getCreatedAt());
        dto.setUpdatedAt(entity.getUpdatedAt());
        return dto;
    }

    public UUID getId() { return id; }
    public void setId(UUID id) { this.id = id; }

    public UUID getConversationId() { return conversationId; }
    public void setConversationId(UUID conversationId) { this.conversationId = conversationId; }

    public UUID getMessageId() { return messageId; }
    public void setMessageId(UUID messageId) { this.messageId = messageId; }

    public UUID getUploaderId() { return uploaderId; }
    public void setUploaderId(UUID uploaderId) { this.uploaderId = uploaderId; }

    public String getUploaderName() { return uploaderName; }
    public void setUploaderName(String uploaderName) { this.uploaderName = uploaderName; }

    public String getOriginalFilename() { return originalFilename; }
    public void setOriginalFilename(String originalFilename) { this.originalFilename = originalFilename; }

    public String getDisplayName() { return displayName; }
    public void setDisplayName(String displayName) { this.displayName = displayName; }

    public String getContentType() { return contentType; }
    public void setContentType(String contentType) { this.contentType = contentType; }

    public String getFileExtension() { return fileExtension; }
    public void setFileExtension(String fileExtension) { this.fileExtension = fileExtension; }

    public String getFileCategory() { return fileCategory; }
    public void setFileCategory(String fileCategory) { this.fileCategory = fileCategory; }

    public long getFileSize() { return fileSize; }
    public void setFileSize(long fileSize) { this.fileSize = fileSize; }

    public long getBytes() { return fileSize; }

    public String getUrl() { return url; }
    public void setUrl(String url) { this.url = url; }

    public String getDownloadUrl() { return downloadUrl; }
    public void setDownloadUrl(String downloadUrl) { this.downloadUrl = downloadUrl; }

    public String getPreviewUrl() { return previewUrl; }
    public void setPreviewUrl(String previewUrl) { this.previewUrl = previewUrl; }

    @JsonProperty("public_id")
    public String getPublicId() { return publicId; }
    public void setPublicId(String publicId) { this.publicId = publicId; }

    @JsonProperty("resource_type")
    public String getResourceType() { return resourceType; }
    public void setResourceType(String resourceType) { this.resourceType = resourceType; }

    public String getFormat() { return fileExtension; }

    public Instant getCreatedAt() { return createdAt; }
    public void setCreatedAt(Instant createdAt) { this.createdAt = createdAt; }

    public Instant getUpdatedAt() { return updatedAt; }
    public void setUpdatedAt(Instant updatedAt) { this.updatedAt = updatedAt; }
}
