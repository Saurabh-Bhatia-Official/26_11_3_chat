package com.chatgen.backend.service;

import com.cloudinary.Cloudinary;
import com.cloudinary.utils.ObjectUtils;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.web.server.ResponseStatusException;

import java.io.IOException;
import java.net.URI;
import java.net.URLDecoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.*;

@Service
public class CloudinaryService {

    private static final Logger log = LoggerFactory.getLogger(CloudinaryService.class);
    private static final long MAX_UPLOAD_BYTES = 50L * 1024 * 1024; // 50 MB

    private static final Set<String> IMAGE_EXTS = Set.of("jpg", "jpeg", "png", "gif", "webp", "bmp", "svg", "heic");
    private static final Set<String> AUDIO_EXTS = Set.of("mp3", "wav", "ogg", "webm", "m4a", "aac", "flac", "opus");
    private static final Set<String> VIDEO_EXTS = Set.of("mp4", "mov", "avi", "mkv", "m4v", "3gp");
    private static final Set<String> DOC_EXTS = Set.of(
            "pdf", "doc", "docx", "xls", "xlsx", "csv", "ppt", "pptx",
            "txt", "rtf", "md", "json", "xml", "zip", "rar", "7z", "tar", "gz"
    );

    private static final Map<String, String> MIME_BY_EXT = Map.ofEntries(
            Map.entry("jpg", "image/jpeg"),
            Map.entry("jpeg", "image/jpeg"),
            Map.entry("png", "image/png"),
            Map.entry("gif", "image/gif"),
            Map.entry("webp", "image/webp"),
            Map.entry("bmp", "image/bmp"),
            Map.entry("svg", "image/svg+xml"),
            Map.entry("pdf", "application/pdf"),
            Map.entry("doc", "application/msword"),
            Map.entry("docx", "application/vnd.openxmlformats-officedocument.wordprocessingml.document"),
            Map.entry("xls", "application/vnd.ms-excel"),
            Map.entry("xlsx", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"),
            Map.entry("csv", "text/csv"),
            Map.entry("ppt", "application/vnd.ms-powerpoint"),
            Map.entry("pptx", "application/vnd.openxmlformats-officedocument.presentationml.presentation"),
            Map.entry("txt", "text/plain"),
            Map.entry("json", "application/json"),
            Map.entry("xml", "application/xml"),
            Map.entry("mp3", "audio/mpeg"),
            Map.entry("wav", "audio/wav"),
            Map.entry("ogg", "audio/ogg"),
            Map.entry("webm", "audio/webm"),
            Map.entry("m4a", "audio/mp4"),
            Map.entry("aac", "audio/aac"),
            Map.entry("mp4", "video/mp4"),
            Map.entry("mov", "video/quicktime"),
            Map.entry("avi", "video/x-msvideo"),
            Map.entry("mkv", "video/x-matroska"),
            Map.entry("zip", "application/zip")
    );

    private final Cloudinary cloudinary;
    private final HttpClient httpClient;

    public CloudinaryService(Cloudinary cloudinary) {
        this.cloudinary = cloudinary;
        this.httpClient = HttpClient.newBuilder()
                .followRedirects(HttpClient.Redirect.NORMAL)
                .connectTimeout(Duration.ofSeconds(10))
                .build();
    }

    public Map<String, Object> uploadFile(MultipartFile file, String folder) throws IOException {
        if (file == null || file.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Uploaded file cannot be empty");
        }
        if (file.getSize() > MAX_UPLOAD_BYTES) {
            throw new ResponseStatusException(HttpStatus.PAYLOAD_TOO_LARGE, "File exceeds maximum allowed size of 50 MB");
        }

        String originalFilename = sanitizeFilename(file.getOriginalFilename());
        String ext = extractExtension(originalFilename);
        String resolvedContentType = resolveContentType(file.getContentType(), ext);

        if (!isSupportedFile(ext, resolvedContentType)) {
            throw new ResponseStatusException(
                    HttpStatus.UNSUPPORTED_MEDIA_TYPE,
                    "Unsupported file type: " + (ext.isEmpty() ? resolvedContentType : "." + ext)
            );
        }

        String safeFolder = sanitizeFolder(folder);
        String resourceType = resolveCloudinaryResourceType(ext, resolvedContentType);

        log.info("Uploading '{}' ({} bytes, type={}, resourceType={}) to Cloudinary folder 'chatgen/{}'",
                originalFilename, file.getSize(), resolvedContentType, resourceType, safeFolder);

        try {
            Map<String, Object> options = new HashMap<>();
            options.put("folder", "chatgen/" + safeFolder);
            options.put("resource_type", resourceType);
            options.put("use_filename", true);
            options.put("unique_filename", true);
            options.put("access_mode", "public");

            Map<?, ?> uploadResult = cloudinary.uploader().upload(file.getBytes(), options);

            String secureUrl = (String) uploadResult.get("secure_url");
            if (secureUrl == null || secureUrl.isBlank()) {
                secureUrl = (String) uploadResult.get("url");
            }
            if (secureUrl == null || secureUrl.isBlank()) {
                throw new IOException("Cloudinary did not return a valid asset URL");
            }

            Map<String, Object> response = new HashMap<>();
            response.put("url", secureUrl);
            response.put("public_id", uploadResult.get("public_id"));
            response.put("bytes", uploadResult.get("bytes") != null ? uploadResult.get("bytes") : file.getSize());
            response.put("format", uploadResult.get("format") != null ? uploadResult.get("format") : ext);
            response.put("resource_type", uploadResult.get("resource_type") != null ? uploadResult.get("resource_type") : resourceType);
            response.put("content_type", resolvedContentType);
            response.put("original_filename", originalFilename);
            response.put("category", resolveCategory(ext, resolvedContentType));
            return response;
        } catch (ResponseStatusException rse) {
            throw rse;
        } catch (Exception ex) {
            log.error("Cloudinary upload failed for '{}': {}", originalFilename, ex.getMessage());
            throw new IOException("Cloud file upload failed. Please check Cloudinary configuration and try again.", ex);
        }
    }

    /**
     * Downloads raw file bytes from Cloudinary, automatically falling back to a signed delivery URL
     * if the direct CDN URL returns 401/403.
     */
    public byte[] fetchFileBytes(String url, String publicId, String resourceType) throws IOException {
        List<String> candidateUrls = new ArrayList<>();
        if (url != null && !url.isBlank()) {
            candidateUrls.add(url.trim());
        }
        if (publicId != null && !publicId.isBlank()) {
            String resType = (resourceType != null && !resourceType.isBlank()) ? resourceType : "raw";
            try {
                String signedUrl = cloudinary.url()
                        .resourceType(resType)
                        .secure(true)
                        .signed(true)
                        .generate(publicId.trim());
                if (signedUrl != null && !signedUrl.isBlank() && !candidateUrls.contains(signedUrl)) {
                    candidateUrls.add(signedUrl);
                }
            } catch (Exception e) {
                log.debug("Could not generate signed fallback URL for {}: {}", publicId, e.getMessage());
            }
        }

        IOException lastError = null;
        for (String candidate : candidateUrls) {
            try {
                HttpRequest req = HttpRequest.newBuilder()
                        .uri(URI.create(candidate))
                        .timeout(Duration.ofSeconds(30))
                        .GET()
                        .build();
                HttpResponse<byte[]> resp = httpClient.send(req, HttpResponse.BodyHandlers.ofByteArray());
                if (resp.statusCode() >= 200 && resp.statusCode() < 300 && resp.body() != null) {
                    return resp.body();
                }
                lastError = new IOException("Upstream storage returned HTTP " + resp.statusCode());
            } catch (InterruptedException ie) {
                Thread.currentThread().interrupt();
                throw new IOException("Interrupted while downloading file", ie);
            } catch (Exception ex) {
                lastError = new IOException("Failed to fetch file from cloud storage", ex);
            }
        }
        throw lastError != null ? lastError : new IOException("File is unavailable in cloud storage");
    }

    /**
     * Deletes an asset from Cloudinary using its public_id, trying image, video, and raw.
     */
    public boolean deleteFile(String publicId) {
        if (publicId == null || publicId.trim().isEmpty()) {
            return false;
        }
        String cleanId = publicId.trim();
        for (String type : List.of("image", "video", "raw")) {
            if (deleteFile(cleanId, type)) {
                return true;
            }
        }
        return false;
    }

    /**
     * Deletes an asset given a specific resourceType ("image", "video", "raw").
     */
    public boolean deleteFile(String publicId, String resourceType) {
        if (publicId == null || publicId.trim().isEmpty()) {
            return false;
        }
        try {
            Map<?, ?> result = cloudinary.uploader().destroy(publicId.trim(), ObjectUtils.asMap(
                    "resource_type", (resourceType != null && !resourceType.isBlank()) ? resourceType : "image",
                    "invalidate", true
            ));
            String status = String.valueOf(result.get("result"));
            return "ok".equalsIgnoreCase(status);
        } catch (Exception ex) {
            log.warn("Failed to delete asset '{}' ({}) from Cloudinary: {}", publicId, resourceType, ex.getMessage());
            return false;
        }
    }

    /**
     * Extracts Cloudinary publicId from a secure URL.
     * Preserves file extension for /raw/upload/ assets because Cloudinary raw public IDs include it.
     */
    public String extractPublicIdFromUrl(String url) {
        if (url == null || !url.contains("cloudinary.com")) {
            return null;
        }
        try {
            boolean isRaw = url.contains("/raw/upload/");
            int uploadIdx = url.indexOf("/upload/");
            if (uploadIdx == -1) return null;
            String path = url.substring(uploadIdx + 8);
            int queryIdx = path.indexOf('?');
            if (queryIdx != -1) {
                path = path.substring(0, queryIdx);
            }
            // Skip signature token s--...--/ if present
            if (path.startsWith("s--") && path.contains("--/")) {
                path = path.substring(path.indexOf("--/") + 3);
            }
            // Skip version parameter like v1234567890/
            if (path.startsWith("v") && path.indexOf('/') != -1) {
                int slash = path.indexOf('/');
                String ver = path.substring(1, slash);
                if (!ver.isEmpty() && ver.chars().allMatch(Character::isDigit)) {
                    path = path.substring(slash + 1);
                }
            }
            path = URLDecoder.decode(path, StandardCharsets.UTF_8);
            if (!isRaw) {
                int dot = path.lastIndexOf('.');
                if (dot != -1) {
                    path = path.substring(0, dot);
                }
            }
            return path;
        } catch (Exception ignored) {
            return null;
        }
    }

    public boolean deleteFileByUrl(String url) {
        String publicId = extractPublicIdFromUrl(url);
        if (publicId == null) {
            return false;
        }
        if (url.contains("/raw/upload/")) {
            return deleteFile(publicId, "raw");
        }
        if (url.contains("/video/upload/")) {
            return deleteFile(publicId, "video");
        }
        return deleteFile(publicId);
    }

    public String sanitizeFilename(String raw) {
        if (raw == null || raw.isBlank()) return "file";
        String base = raw.replace('\\', '/');
        int slash = base.lastIndexOf('/');
        if (slash != -1) base = base.substring(slash + 1);
        base = base.replaceAll("[\\r\\n\\t\"<>|*?]", "_").trim();
        return base.isEmpty() ? "file" : base;
    }

    public String extractExtension(String filename) {
        if (filename == null) return "";
        int dot = filename.lastIndexOf('.');
        if (dot == -1 || dot == filename.length() - 1) return "";
        return filename.substring(dot + 1).toLowerCase(Locale.ROOT);
    }

    public String resolveContentType(String suppliedType, String ext) {
        if (ext != null && MIME_BY_EXT.containsKey(ext)) {
            if (suppliedType == null || suppliedType.isBlank()
                    || "application/octet-stream".equalsIgnoreCase(suppliedType)) {
                return MIME_BY_EXT.get(ext);
            }
        }
        if (suppliedType != null && !suppliedType.isBlank()) {
            return suppliedType.split(";")[0].trim().toLowerCase(Locale.ROOT);
        }
        return "application/octet-stream";
    }

    public String resolveCloudinaryResourceType(String ext, String contentType) {
        if ((contentType != null && contentType.startsWith("image/") && !"image/svg+xml".equals(contentType))
                || (IMAGE_EXTS.contains(ext) && !"svg".equals(ext))) {
            return "image";
        }
        if ((contentType != null && (contentType.startsWith("video/") || contentType.startsWith("audio/")))
                || AUDIO_EXTS.contains(ext) || VIDEO_EXTS.contains(ext)) {
            return "video";
        }
        return "raw";
    }

    public String resolveCategory(String ext, String contentType) {
        if (IMAGE_EXTS.contains(ext) || (contentType != null && contentType.startsWith("image/"))) return "IMAGE";
        if ("pdf".equals(ext) || "application/pdf".equals(contentType)) return "PDF";
        if ("doc".equals(ext) || "docx".equals(ext)) return "DOCUMENT";
        if ("xls".equals(ext) || "xlsx".equals(ext) || "csv".equals(ext)) return "SPREADSHEET";
        if ("ppt".equals(ext) || "pptx".equals(ext)) return "PRESENTATION";
        if (AUDIO_EXTS.contains(ext) || (contentType != null && contentType.startsWith("audio/"))) return "AUDIO";
        if (VIDEO_EXTS.contains(ext) || (contentType != null && contentType.startsWith("video/"))) return "VIDEO";
        return "OTHER";
    }

    private boolean isSupportedFile(String ext, String contentType) {
        if (!ext.isEmpty()) {
            return IMAGE_EXTS.contains(ext)
                    || AUDIO_EXTS.contains(ext)
                    || VIDEO_EXTS.contains(ext)
                    || DOC_EXTS.contains(ext);
        }
        return contentType != null && (
                contentType.startsWith("image/")
                        || contentType.startsWith("audio/")
                        || contentType.startsWith("video/")
                        || contentType.equals("application/pdf")
                        || contentType.startsWith("text/")
                        || contentType.contains("officedocument")
                        || contentType.equals("application/msword")
                        || contentType.equals("application/vnd.ms-excel")
                        || contentType.equals("application/vnd.ms-powerpoint")
        );
    }

    private String sanitizeFolder(String folder) {
        if (folder == null || folder.isBlank()) return "attachments";
        String clean = folder.trim().replaceAll("[^a-zA-Z0-9_/-]", "_");
        return clean.isEmpty() ? "attachments" : clean;
    }
}
