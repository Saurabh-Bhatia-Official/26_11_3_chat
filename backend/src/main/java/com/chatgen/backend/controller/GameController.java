package com.chatgen.backend.controller;

import com.chatgen.backend.config.SecurityUtils;
import com.chatgen.backend.model.GameRoom;
import com.chatgen.backend.repository.GameRoomRepository;
import com.chatgen.backend.service.ConversationMembershipService;
import com.chatgen.backend.service.GameEngineService;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.messaging.handler.annotation.MessageMapping;
import org.springframework.messaging.handler.annotation.Payload;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

import java.security.Principal;
import java.util.Map;
import java.util.UUID;

@RestController
@RequestMapping("/api/games")
public class GameController {

    private final GameEngineService gameEngineService;
    private final GameRoomRepository gameRoomRepository;
    private final SimpMessagingTemplate messagingTemplate;
    private final ConversationMembershipService membershipService;

    public GameController(
            GameEngineService gameEngineService,
            GameRoomRepository gameRoomRepository,
            SimpMessagingTemplate messagingTemplate,
            ConversationMembershipService membershipService
    ) {
        this.gameEngineService = gameEngineService;
        this.gameRoomRepository = gameRoomRepository;
        this.messagingTemplate = messagingTemplate;
        this.membershipService = membershipService;
    }

    @GetMapping("/active/{conversationId}")
    public ResponseEntity<?> getActiveGame(@PathVariable UUID conversationId) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        membershipService.requireMembership(conversationId, userId);
        return gameRoomRepository.findTopByConversationIdAndStatusOrderByCreatedAtDesc(conversationId, "ACTIVE")
                .map(ResponseEntity::ok)
                .orElse(ResponseEntity.noContent().build());
    }

    @PostMapping("/create")
    public ResponseEntity<GameRoom> createGame(@RequestBody Map<String, String> payload) {
        UUID hostId = SecurityUtils.requireCurrentUserId();
        if (payload.get("conversationId") == null || payload.get("gameType") == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "conversationId and gameType are required");
        }
        UUID conversationId = UUID.fromString(payload.get("conversationId"));
        membershipService.requireMembership(conversationId, hostId);

        String gameType = payload.get("gameType");
        UUID opponentId = payload.containsKey("opponentUserId") && payload.get("opponentUserId") != null
                ? UUID.fromString(payload.get("opponentUserId")) : null;

        GameRoom room = gameEngineService.createGame(conversationId, gameType, hostId, opponentId);
        messagingTemplate.convertAndSend("/topic/conversation." + conversationId + ".game", room);
        return ResponseEntity.status(HttpStatus.CREATED).body(room);
    }

    @PostMapping("/{roomId}/move")
    public ResponseEntity<GameRoom> makeMoveRest(@PathVariable UUID roomId, @RequestBody Map<String, Object> payload) {
        UUID userId = SecurityUtils.requireCurrentUserId();
        GameRoom room = gameRoomRepository.findById(roomId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Game room not found"));
        membershipService.requireMembership(room.getConversationId(), userId);

        GameRoom updatedRoom = gameEngineService.makeMove(roomId, userId, payload);
        messagingTemplate.convertAndSend("/topic/game." + roomId, updatedRoom);
        return ResponseEntity.ok(updatedRoom);
    }

    @MessageMapping("/game.move")
    public void makeMoveWebSocket(@Payload Map<String, Object> payload, Principal principal) {
        if (principal == null || principal.getName() == null) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "WebSocket authentication required");
        }
        UUID userId = UUID.fromString(principal.getName());
        if (payload.get("roomId") == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "roomId is required");
        }
        UUID roomId = UUID.fromString(payload.get("roomId").toString());
        GameRoom room = gameRoomRepository.findById(roomId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Game room not found"));
        membershipService.requireMembership(room.getConversationId(), userId);

        GameRoom updatedRoom = gameEngineService.makeMove(roomId, userId, payload);
        messagingTemplate.convertAndSend("/topic/game." + roomId, updatedRoom);
    }
}
