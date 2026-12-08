import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import 'network_service.dart';

class OutboxOperation {
  final String id;
  final String kind; // SEND_MESSAGE
  final String userId;
  final String conversationId;
  final Map<String, dynamic> payload;
  final int retryCount;
  final DateTime createdAt;

  OutboxOperation({
    required this.id,
    required this.kind,
    required this.userId,
    required this.conversationId,
    required this.payload,
    this.retryCount = 0,
    required this.createdAt,
  });

  OutboxOperation incrementRetry() => OutboxOperation(
    id: id,
    kind: kind,
    userId: userId,
    conversationId: conversationId,
    payload: payload,
    retryCount: retryCount + 1,
    createdAt: createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'userId': userId,
    'conversationId': conversationId,
    'payload': payload,
    'retryCount': retryCount,
    'createdAt': createdAt.toIso8601String(),
  };

  factory OutboxOperation.fromJson(Map<String, dynamic> json) {
    return OutboxOperation(
      id: json['id']?.toString() ?? '',
      kind: json['kind']?.toString() ?? 'SEND_MESSAGE',
      userId: json['userId']?.toString() ?? '',
      conversationId: json['conversationId']?.toString() ?? '',
      payload: Map<String, dynamic>.from(json['payload'] as Map? ?? {}),
      retryCount: (json['retryCount'] as num?)?.toInt() ?? 0,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}

/// Persistent local cache and automatic background outbox synchronizer.
/// Stores conversations, messages, and pending operations locally and
/// automatically syncs when internet/server connectivity returns.
class OfflineSyncService {
  static const String _keyOutbox = 'whisper_offline_outbox_v1';
  static String _convCacheKey(String userId) => 'whisper_cache_convs_$userId';
  static String _msgCacheKey(String userId, String convId) =>
      'whisper_cache_msgs_${userId}_$convId';

  static final ValueNotifier<int> pendingCountNotifier = ValueNotifier<int>(0);
  static final ValueNotifier<bool> isSyncingNotifier = ValueNotifier<bool>(
    false,
  );

  static Future<bool> Function(OutboxOperation op)? _syncHandler;
  static VoidCallback? _onSyncedCallback;
  static Timer? _retryTimer;
  static bool _listenerAttached = false;
  static bool _isFlushing = false;

  static void initialize({
    required Future<bool> Function(OutboxOperation op) onSyncOperation,
    VoidCallback? onSyncCompleted,
  }) {
    _syncHandler = onSyncOperation;
    _onSyncedCallback = onSyncCompleted;

    if (!_listenerAttached) {
      _listenerAttached = true;
      NetworkService.conditionNotifier.addListener(_onNetworkConditionChanged);
    }

    _refreshPendingCount();
  }

  static void _syncRetryTimer(int pendingCount) {
    if (pendingCount == 0) {
      _retryTimer?.cancel();
      _retryTimer = null;
      return;
    }
    _retryTimer ??= Timer.periodic(const Duration(seconds: 12), (_) {
      if (NetworkService.currentCondition == NetworkCondition.connected) {
        flushOutbox();
      }
    });
  }

  static void _onNetworkConditionChanged() {
    if (NetworkService.currentCondition == NetworkCondition.connected) {
      flushOutbox();
    }
  }

  static Future<void> _refreshPendingCount() async {
    final ops = await loadOutbox();
    pendingCountNotifier.value = ops.length;
    _syncRetryTimer(ops.length);
  }

  static Future<void> saveConversationsCache(
    String userId,
    List<ConversationModel> conversations,
  ) async {
    if (userId.isEmpty || userId == 'u_default') return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(conversations.map((c) => c.toJson()).toList());
      await prefs.setString(_convCacheKey(userId), encoded);
    } catch (_) {}
  }

  static Future<List<ConversationModel>> loadConversationsCache(
    String userId,
  ) async {
    if (userId.isEmpty || userId == 'u_default') return [];
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_convCacheKey(userId));
      if (raw == null || raw.isEmpty) return [];
      final List list = jsonDecode(raw);
      return list
          .map((e) => ConversationModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveMessagesCache(
    String userId,
    String conversationId,
    List<MessageModel> messages,
  ) async {
    if (userId.isEmpty || userId == 'u_default') return;
    try {
      final prefs = await SharedPreferences.getInstance();
      // Keep most recent 200 messages cached per conversation for fast loads
      final tail = messages.length > 200
          ? messages.sublist(messages.length - 200)
          : messages;
      final encoded = jsonEncode(tail.map((m) => m.toJson()).toList());
      await prefs.setString(_msgCacheKey(userId, conversationId), encoded);
    } catch (_) {}
  }

  static Future<List<MessageModel>> loadMessagesCache(
    String userId,
    String conversationId,
  ) async {
    if (userId.isEmpty || userId == 'u_default') return [];
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_msgCacheKey(userId, conversationId));
      if (raw == null || raw.isEmpty) return [];
      final List list = jsonDecode(raw);
      return list
          .map((e) => MessageModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<List<OutboxOperation>> loadOutbox() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_keyOutbox);
      if (raw == null || raw.isEmpty) return [];
      final List list = jsonDecode(raw);
      return list
          .map((e) => OutboxOperation.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _saveOutbox(List<OutboxOperation> ops) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _keyOutbox,
        jsonEncode(ops.map((e) => e.toJson()).toList()),
      );
      pendingCountNotifier.value = ops.length;
      _syncRetryTimer(ops.length);
    } catch (_) {}
  }

  static Future<void> enqueueOperation(OutboxOperation op) async {
    final ops = await loadOutbox();
    final alreadyQueued = ops.any((existing) => existing.id == op.id);
    if (!alreadyQueued) {
      ops.add(op);
      await _saveOutbox(ops);
    }
  }

  static Future<void> removeOperation(String opId) async {
    final ops = await loadOutbox();
    ops.removeWhere((o) => o.id == opId);
    await _saveOutbox(ops);
  }

  static Future<void> flushOutbox() async {
    if (_isFlushing || _syncHandler == null) return;
    final ops = await loadOutbox();
    if (ops.isEmpty) return;

    _isFlushing = true;
    isSyncingNotifier.value = true;
    bool anySucceeded = false;

    try {
      final remaining = <OutboxOperation>[];
      for (final op in ops) {
        if (op.retryCount >= 12) {
          continue; // Drop permanently unrecoverable items after max retries
        }
        try {
          final ok = await _syncHandler!(op);
          if (ok) {
            anySucceeded = true;
          } else {
            remaining.add(op.incrementRetry());
          }
        } catch (_) {
          remaining.add(op.incrementRetry());
        }
      }
      await _saveOutbox(remaining);
      if (anySucceeded) {
        _onSyncedCallback?.call();
      }
    } finally {
      _isFlushing = false;
      isSyncingNotifier.value = false;
    }
  }

  static Future<void> clearForLogout() async {
    await _saveOutbox([]);
  }

  static Future<void> clearUserCache(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final prefix = _convCacheKey(userId);
      final msgPrefix = 'whisper_cache_msgs_${userId}_';
      final keysToRemove = prefs
          .getKeys()
          .where((k) => k == prefix || k.startsWith(msgPrefix))
          .toList();
      for (final k in keysToRemove) {
        await prefs.remove(k);
      }
    } catch (_) {}
  }
}
