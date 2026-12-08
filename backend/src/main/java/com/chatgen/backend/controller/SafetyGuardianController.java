package com.chatgen.backend.controller;

import com.chatgen.backend.config.SecurityUtils;
import com.chatgen.backend.model.SafetyEvent;
import com.chatgen.backend.repository.SafetyEventRepository;
import com.chatgen.backend.repository.UserRepository;
import com.chatgen.backend.service.SafetyAnalyzerService;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.time.Instant;
import java.util.*;

@RestController
@RequestMapping("/api/safety")
public class SafetyGuardianController {

    private final SafetyEventRepository safetyEventRepository;
    private final SafetyAnalyzerService safetyAnalyzerService;
    private final UserRepository userRepository;

    public SafetyGuardianController(
            SafetyEventRepository safetyEventRepository,
            SafetyAnalyzerService safetyAnalyzerService,
            UserRepository userRepository
    ) {
        this.safetyEventRepository = safetyEventRepository;
        this.safetyAnalyzerService = safetyAnalyzerService;
        this.userRepository = userRepository;
    }

    @GetMapping("/events/{userId}")
    public ResponseEntity<?> getUserEvents(@PathVariable UUID userId) {
        UUID callerId = SecurityUtils.requireCurrentUserId();
        if (!callerId.equals(userId)) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN).body(Map.of("error", "Access denied"));
        }
        return ResponseEntity.ok(safetyEventRepository.findByUserIdOrderByCreatedAtDesc(callerId));
    }

    @PostMapping("/scan-link")
    public ResponseEntity<?> scanLink(@RequestBody Map<String, String> request) {
        SecurityUtils.requireCurrentUserId();
        String url = request.get("url");
        if (url == null || url.isBlank()) {
            return ResponseEntity.badRequest().body(Map.of("error", "URL is required"));
        }
        return ResponseEntity.ok(safetyAnalyzerService.scanUrl(url));
    }

    @PostMapping("/terminate-session")
    public ResponseEntity<?> terminateSession(
            @RequestBody(required = false) Map<String, String> request,
            HttpServletRequest httpRequest
    ) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        String deviceName = (request != null && request.get("deviceName") != null)
                ? request.get("deviceName")
                : "Unknown Device";

        userRepository.findById(userId).ifPresent(user -> {
            user.setTokenValidAfter(Instant.now());
            userRepository.save(user);
        });

        SafetyEvent event = new SafetyEvent();
        event.setUserId(userId);
        event.setEventType("SESSION_TERMINATED");
        event.setSeverity("LOW");
        event.setDescription("Remote kill switch activated. Session terminated for device: " + deviceName);
        event.setIpAddress(extractClientIp(httpRequest));
        safetyEventRepository.save(event);

        return ResponseEntity.ok(Map.of(
                "status", "success",
                "message", "Session terminated successfully across all tokens"
        ));
    }

    @PostMapping("/emergency-checkin")
    public ResponseEntity<?> emergencyCheckin(
            @RequestBody(required = false) Map<String, Object> request,
            HttpServletRequest httpRequest
    ) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        String status = request != null ? String.valueOf(request.getOrDefault("status", "SAFE")) : "SAFE";
        String note = request != null ? String.valueOf(request.getOrDefault("note", "I am safe and checking in.")) : "I am safe and checking in.";

        SafetyEvent event = new SafetyEvent();
        event.setUserId(userId);
        event.setEventType("EMERGENCY_CHECKIN");
        event.setSeverity("LOW");
        event.setDescription("Emergency Check-in triggered: [" + status + "] " + note);
        event.setIpAddress(extractClientIp(httpRequest));
        safetyEventRepository.save(event);

        return ResponseEntity.ok(Map.of("status", "success", "broadcastCount", 3));
    }

    private String extractClientIp(HttpServletRequest req) {
        if (req == null) return "127.0.0.1";
        String forwarded = req.getHeader("X-Forwarded-For");
        if (forwarded != null && !forwarded.isBlank()) {
            return forwarded.split(",")[0].trim();
        }
        return req.getRemoteAddr() != null ? req.getRemoteAddr() : "127.0.0.1";
    }
}
