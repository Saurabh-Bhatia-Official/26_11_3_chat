package com.chatgen.backend.controller;

import com.chatgen.backend.config.SecurityUtils;
import com.chatgen.backend.dto.FileResponseDto;
import com.chatgen.backend.service.FileService;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.core.io.Resource;
import org.springframework.http.*;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import java.util.UUID;

@RestController
@RequestMapping("/api/files")
public class FileUploadController {

    private final FileService fileService;

    public FileUploadController(FileService fileService) {
        this.fileService = fileService;
    }

    @PostMapping(value = "/upload", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public ResponseEntity<FileResponseDto> uploadFile(
            @RequestParam("file") MultipartFile file,
            @RequestParam(value = "conversationId", required = false) UUID conversationId,
            @RequestParam(value = "messageId", required = false) UUID messageId,
            @RequestParam(value = "folder", defaultValue = "attachments") String folder
    ) throws IOException {
        UUID uploaderId = SecurityUtils.requireCurrentUserId();
        FileResponseDto dto = fileService.uploadFile(file, uploaderId, conversationId, messageId, folder);
        return ResponseEntity.status(HttpStatus.CREATED).body(dto);
    }

    @PostMapping(value = "/upload-multiple", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public ResponseEntity<Map<String, Object>> uploadMultipleFiles(
            @RequestParam("files") List<MultipartFile> files,
            @RequestParam(value = "conversationId", required = false) UUID conversationId,
            @RequestParam(value = "folder", defaultValue = "attachments") String folder
    ) throws IOException {
        UUID uploaderId = SecurityUtils.requireCurrentUserId();
        List<FileResponseDto> uploaded = fileService.uploadMultipleFiles(files, uploaderId, conversationId, folder);
        return ResponseEntity.status(HttpStatus.CREATED).body(Map.of(
                "count", uploaded.size(),
                "files", uploaded
        ));
    }

    @GetMapping("/conversation/{conversationId}")
    public ResponseEntity<List<FileResponseDto>> listConversationFiles(@PathVariable UUID conversationId) {
        UUID requesterId = SecurityUtils.requireCurrentUserId();
        return ResponseEntity.ok(fileService.listConversationFiles(conversationId, requesterId));
    }

    @GetMapping("/me")
    public ResponseEntity<List<FileResponseDto>> listMyFiles() {
        UUID requesterId = SecurityUtils.requireCurrentUserId();
        return ResponseEntity.ok(fileService.listMyFiles(requesterId));
    }

    @GetMapping("/accessible")
    public ResponseEntity<List<FileResponseDto>> listAccessibleFiles(
            @RequestParam(required = false) String category,
            @RequestParam(required = false) UUID conversationId,
            @RequestParam(required = false) String q,
            @RequestParam(defaultValue = "date") String sortBy,
            @RequestParam(defaultValue = "desc") String sortDir
    ) {
        UUID requesterId = SecurityUtils.requireCurrentUserId();
        return ResponseEntity.ok(
                fileService.listAccessibleFiles(requesterId, category, conversationId, q, sortBy, sortDir)
        );
    }

    @GetMapping("/{id}")
    public ResponseEntity<FileResponseDto> getFileMetadata(@PathVariable UUID id) {
        UUID requesterId = SecurityUtils.requireCurrentUserId();
        return ResponseEntity.ok(fileService.getMetadata(id, requesterId));
    }

    @GetMapping("/{id}/download")
    public ResponseEntity<Resource> downloadFile(@PathVariable UUID id) {
        UUID requesterId = SecurityUtils.requireCurrentUserId();
        FileService.DownloadedFile downloaded = fileService.downloadFile(id, requesterId);
        return buildFileStreamResponse(downloaded, true);
    }

    @GetMapping("/{id}/preview")
    public ResponseEntity<Resource> previewFile(@PathVariable UUID id) {
        UUID requesterId = SecurityUtils.requireCurrentUserId();
        FileService.DownloadedFile downloaded = fileService.downloadFile(id, requesterId);
        return buildFileStreamResponse(downloaded, false);
    }

    @PatchMapping("/{id}/rename")
    public ResponseEntity<FileResponseDto> renameFilePatch(
            @PathVariable UUID id,
            @RequestBody Map<String, String> payload
    ) {
        UUID requesterId = SecurityUtils.requireCurrentUserId();
        return ResponseEntity.ok(fileService.renameFile(id, requesterId, payload.get("name")));
    }

    @PutMapping("/{id}/rename")
    public ResponseEntity<FileResponseDto> renameFilePut(
            @PathVariable UUID id,
            @RequestBody Map<String, String> payload
    ) {
        UUID requesterId = SecurityUtils.requireCurrentUserId();
        return ResponseEntity.ok(fileService.renameFile(id, requesterId, payload.get("name")));
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<Map<String, Object>> deleteFile(@PathVariable UUID id) {
        UUID requesterId = SecurityUtils.requireCurrentUserId();
        fileService.deleteFile(id, requesterId);
        return ResponseEntity.ok(Map.of("success", true, "id", id.toString()));
    }

    private ResponseEntity<Resource> buildFileStreamResponse(
            FileService.DownloadedFile downloaded,
            boolean forceAttachment
    ) {
        String filename = downloaded.metadata().getDisplayName();
        ContentDisposition disposition = (forceAttachment
                ? ContentDisposition.attachment()
                : ContentDisposition.inline())
                .filename(filename, StandardCharsets.UTF_8)
                .build();

        MediaType mediaType;
        try {
            mediaType = MediaType.parseMediaType(downloaded.metadata().getContentType());
        } catch (Exception e) {
            mediaType = MediaType.APPLICATION_OCTET_STREAM;
        }

        return ResponseEntity.ok()
                .header(HttpHeaders.CONTENT_DISPOSITION, disposition.toString())
                .header(HttpHeaders.CACHE_CONTROL, "private, max-age=300")
                .header("X-Content-Type-Options", "nosniff")
                .contentType(mediaType)
                .contentLength(downloaded.bytes().length)
                .body(new ByteArrayResource(downloaded.bytes()));
    }
}
