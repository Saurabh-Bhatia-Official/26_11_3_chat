package com.chatgen.backend.config;

import com.chatgen.backend.model.User;
import com.chatgen.backend.repository.ConversationRepository;
import com.chatgen.backend.repository.UserRepository;
import com.chatgen.backend.service.ConversationMembershipService;
import com.chatgen.backend.service.JwtService;
import org.springframework.messaging.Message;
import org.springframework.messaging.MessageChannel;
import org.springframework.messaging.simp.stomp.StompCommand;
import org.springframework.messaging.simp.stomp.StompHeaderAccessor;
import org.springframework.messaging.support.ChannelInterceptor;
import org.springframework.messaging.support.MessageHeaderAccessor;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.stereotype.Component;

import java.security.Principal;
import java.util.List;
import java.util.UUID;

/**
 * Authenticates STOMP CONNECT frames via JWT (including revocation check)
 * and enforces conversation/user destination membership on SUBSCRIBE.
 */
@Component
public class WebSocketAuthChannelInterceptor implements ChannelInterceptor {

    private final JwtService jwtService;
    private final UserRepository userRepository;
    private final ConversationRepository conversationRepository;
    private final ConversationMembershipService membershipService;

    public WebSocketAuthChannelInterceptor(
            JwtService jwtService,
            UserRepository userRepository,
            ConversationRepository conversationRepository,
            ConversationMembershipService membershipService
    ) {
        this.jwtService = jwtService;
        this.userRepository = userRepository;
        this.conversationRepository = conversationRepository;
        this.membershipService = membershipService;
    }

    @Override
    public Message<?> preSend(Message<?> message, MessageChannel channel) {
        StompHeaderAccessor accessor = MessageHeaderAccessor.getAccessor(message, StompHeaderAccessor.class);
        if (accessor == null || accessor.getCommand() == null) {
            return message;
        }

        if (StompCommand.CONNECT.equals(accessor.getCommand())) {
            String rawAuth = accessor.getFirstNativeHeader("Authorization");
            if (rawAuth == null || rawAuth.isBlank()) {
                rawAuth = accessor.getFirstNativeHeader("authorization");
            }
            if (rawAuth == null || rawAuth.isBlank()) {
                rawAuth = accessor.getFirstNativeHeader("token");
            }
            String token = jwtService.extractToken(rawAuth);
            if (token == null || !jwtService.validateToken(token)) {
                throw new IllegalArgumentException("Valid JWT Authorization header required for WebSocket CONNECT");
            }
            UUID userId = jwtService.getUserIdFromToken(token);
            if (userId == null) {
                throw new IllegalArgumentException("Invalid JWT subject");
            }
            User user = userRepository.findById(userId).orElse(null);
            if (user == null || !jwtService.isTokenNotRevoked(token, user.getTokenValidAfter())) {
                throw new IllegalArgumentException("JWT session revoked or user not found");
            }
            accessor.setUser(new UsernamePasswordAuthenticationToken(userId.toString(), null, List.of()));
        } else if (StompCommand.SUBSCRIBE.equals(accessor.getCommand())) {
            Principal user = accessor.getUser();
            if (user == null) {
                throw new IllegalArgumentException("Unauthenticated WebSocket SUBSCRIBE");
            }
            UUID userId;
            try {
                userId = UUID.fromString(user.getName());
            } catch (IllegalArgumentException e) {
                throw new IllegalArgumentException("Invalid WebSocket principal");
            }

            String dest = accessor.getDestination();
            if (dest != null) {
                authorizeSubscription(dest, userId);
            }
        } else if (StompCommand.SEND.equals(accessor.getCommand())) {
            Principal user = accessor.getUser();
            if (user == null) {
                throw new IllegalArgumentException("Unauthenticated WebSocket SEND");
            }
        }

        return message;
    }

    private void authorizeSubscription(String dest, UUID userId) {
        if (dest.startsWith("/topic/user.") || dest.startsWith("/topic/call.user.")) {
            String suffix = dest.startsWith("/topic/call.user.")
                    ? dest.substring("/topic/call.user.".length())
                    : dest.substring("/topic/user.".length());
            int dot = suffix.indexOf('.');
            String targetIdStr = dot != -1 ? suffix.substring(0, dot) : suffix;
            if (!userId.toString().equalsIgnoreCase(targetIdStr)) {
                throw new IllegalArgumentException("Forbidden subscription to another user's topic");
            }
            return;
        }

        if (dest.startsWith("/topic/conversation.") || dest.startsWith("/topic/call.")) {
            String suffix = dest.startsWith("/topic/conversation.")
                    ? dest.substring("/topic/conversation.".length())
                    : dest.substring("/topic/call.".length());
            int dot = suffix.indexOf('.');
            String convIdStr = dot != -1 ? suffix.substring(0, dot) : suffix;
            UUID convId = UUID.fromString(convIdStr);
            var conv = conversationRepository.findById(convId).orElse(null);
            if (conv == null || !membershipService.isMember(conv, userId)) {
                throw new IllegalArgumentException("Forbidden subscription to non-member conversation");
            }
        }
    }
}
