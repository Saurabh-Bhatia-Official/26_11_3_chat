import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'api_service.dart';

/// Authenticated STOMP WebSocket client for real-time chat messages,
/// typing indicators, reactions, read receipts, and group membership updates.
class RealtimeService {
  static final RealtimeService _instance = RealtimeService._internal();
  factory RealtimeService() => _instance;
  RealtimeService._internal();

  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _reconnectTimer;
  Timer? _heartbeatTimer;

  bool _isConnected = false;
  bool _isConnecting = false;
  String? _userId;
  String? _activeConversationId;
  final Set<String> _subscribedDestinations = {};

  final _eventController = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get onEvent => _eventController.stream;

  final ValueNotifier<bool> connectedNotifier = ValueNotifier<bool>(false);
  bool get isConnected => _isConnected;

  void connect(String userId) {
    if (userId.isEmpty || userId == 'u_default') return;
    _userId = userId;
    if (_isConnected) {
      _subscribe('/topic/user.$userId');
      return;
    }
    _openSocket();
  }

  void subscribeConversation(String conversationId) {
    final prev = _activeConversationId;
    if (prev != null && prev != conversationId && _isConnected) {
      _unsubscribe('/topic/conversation.$prev');
      _unsubscribe('/topic/conversation.$prev.typing');
    }
    _activeConversationId = conversationId;
    if (_isConnected) {
      _subscribe('/topic/conversation.$conversationId');
      _subscribe('/topic/conversation.$conversationId.typing');
    }
  }

  void sendTyping(String conversationId, bool isTyping) {
    if (!_isConnected) return;
    _sendStompFrame(
      'SEND',
      {
        'destination': '/app/chat.typing',
        'content-type': 'application/json',
      },
      jsonEncode({
        'conversationId': conversationId,
        'isTyping': isTyping,
        'displayName': ApiService.currentUser.displayName,
      }),
    );
  }

  void _openSocket() {
    if (_isConnected || _isConnecting) return;
    final token = ApiService.authToken;
    if (token == null || token.isEmpty) return;

    _isConnecting = true;
    try {
      final wsUrl = _buildWsUrl();
      _channel = WebSocketChannel.connect(Uri.parse(wsUrl));
      unawaited(_channel!.ready.catchError((_) {}));
      _sub = _channel!.stream.listen(
        _onFrame,
        onDone: _onDisconnected,
        onError: (_) => _onDisconnected(),
        cancelOnError: true,
      );

      _sendStompFrame('CONNECT', {
        'accept-version': '1.1,1.2',
        'heart-beat': '10000,10000',
        'Authorization': 'Bearer $token',
      });
    } catch (e) {
      debugPrint('[RealtimeService] Connect error: $e');
      _onDisconnected();
    }
  }

  String _buildWsUrl() {
    final base = ApiService.baseUrl;
    String hostUrl;
    if (base.startsWith('https://')) {
      hostUrl = base.replaceFirst('https://', 'wss://');
    } else if (base.startsWith('http://')) {
      hostUrl = base.replaceFirst('http://', 'ws://');
    } else {
      hostUrl = 'ws://$base';
    }
    if (hostUrl.endsWith('/api')) {
      hostUrl = hostUrl.substring(0, hostUrl.length - 4);
    }
    return '$hostUrl/ws-raw';
  }

  void _onFrame(dynamic raw) {
    final str = raw.toString();
    if (str.startsWith('CONNECTED')) {
      _isConnected = true;
      _isConnecting = false;
      connectedNotifier.value = true;
      _subscribedDestinations.clear();

      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (_isConnected) {
          try {
            _channel?.sink.add('\n');
          } catch (_) {}
        }
      });

      if (_userId != null) {
        _subscribe('/topic/user.$_userId');
      }
      if (_activeConversationId != null) {
        _subscribe('/topic/conversation.$_activeConversationId');
        _subscribe('/topic/conversation.$_activeConversationId.typing');
      }
    } else if (str.startsWith('MESSAGE')) {
      final normalized = str.replaceAll('\r\n', '\n');
      final headerEnd = normalized.indexOf('\n\n');
      if (headerEnd == -1) return;
      final headersBlock = normalized.substring(0, headerEnd);
      var body = normalized.substring(headerEnd + 2);
      if (body.endsWith('\x00')) {
        body = body.substring(0, body.length - 1);
      }
      String destination = '';
      for (final line in headersBlock.split('\n')) {
        if (line.startsWith('destination:')) {
          destination = line.substring('destination:'.length).trim();
          break;
        }
      }

      try {
        final decoded = jsonDecode(body.trim());
        if (decoded is Map<String, dynamic>) {
          decoded['_destination'] = destination;
          _eventController.add(decoded);
        }
      } catch (_) {}
    }
  }

  void _subscribe(String destination) {
    if (_subscribedDestinations.contains(destination)) return;
    _subscribedDestinations.add(destination);
    _sendStompFrame('SUBSCRIBE', {
      'id': 'rt-${destination.hashCode}',
      'destination': destination,
    });
  }

  void _unsubscribe(String destination) {
    if (!_subscribedDestinations.contains(destination)) return;
    _subscribedDestinations.remove(destination);
    _sendStompFrame('UNSUBSCRIBE', {
      'id': 'rt-${destination.hashCode}',
    });
  }

  void _sendStompFrame(
    String command,
    Map<String, String> headers, [
    String body = '',
  ]) {
    final buf = StringBuffer();
    buf.write('$command\n');
    headers.forEach((k, v) => buf.write('$k:$v\n'));
    buf.write('\n');
    buf.write(body);
    buf.write('\x00');
    try {
      _channel?.sink.add(buf.toString());
    } catch (_) {}
  }

  void _onDisconnected() {
    _isConnected = false;
    _isConnecting = false;
    connectedNotifier.value = false;
    _subscribedDestinations.clear();
    _heartbeatTimer?.cancel();
    _sub?.cancel();
    _channel = null;

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 3), () {
      if (_userId != null && ApiService.authToken != null) {
        _openSocket();
      }
    });
  }

  void disconnect() {
    _userId = null;
    _activeConversationId = null;
    _reconnectTimer?.cancel();
    _heartbeatTimer?.cancel();
    _sub?.cancel();
    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    _isConnected = false;
    _isConnecting = false;
    connectedNotifier.value = false;
    _subscribedDestinations.clear();
  }
}
