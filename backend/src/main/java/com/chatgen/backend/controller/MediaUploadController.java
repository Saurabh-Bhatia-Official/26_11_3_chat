package com.chatgen.backend.controller;

import com.chatgen.backend.config.SecurityUtils;
import com.chatgen.backend.dto.FileResponseDto;
import com.chatgen.backend.service.FileService;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.util.Map;
import java.util.UUID;

/**
 * Legacy-compatible media upload controller delegating to FileService with full auth,
 * validation, and PostgreSQL FileMetadata persistence.
 */
@RestController
@RequestMapping("/api/media")
public class MediaUploadController {

    private final FileService fileService;

    public MediaUploadController(FileService fileService) {
        this.fileService = fileService;
    }

    @PostMapping(value = "/upload", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public ResponseEntity<FileResponseDto> uploadMedia(
            @RequestParam("file") MultipartFile file,
            @RequestParam(value = "conversationId", required = false) UUID conversationId,
            @RequestParam(value = "folder", defaultValue = "attachments") String folder
    ) throws IOException {
        UUID uploaderId = SecurityUtils.requireCurrentUserId();
        FileResponseDto result = fileService.uploadFile(file, uploaderId, conversationId, null, folder);
        return ResponseEntity.ok(result);
    }

    @DeleteMapping
    public ResponseEntity<?> deleteMedia(
            @RequestParam(value = "publicId", required = false) String publicId,
            @RequestParam(value = "url", required = false) String url,
            @RequestParam(value = "resourceType", required = false) String resourceType
    ) {
        UUID callerId = SecurityUtils.requireCurrentUserId();
        if ((publicId == null || publicId.isBlank()) && (url == null || url.isBlank())) {
            return ResponseEntity.badRequest().body(Map.of("error", "Either 'publicId' or 'url' must be provided."));
        }
        fileService.deleteAuthorizedByUrlOrPublicId(publicId, url, resourceType, callerId);
        return ResponseEntity.ok(Map.of(
                "success", true,
                "message", "Asset successfully removed from Cloudinary."
        ));
    }
}
