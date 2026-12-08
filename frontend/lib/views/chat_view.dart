import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/file_picker_helper.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/file_service.dart';
import '../services/realtime_service.dart';
import '../theme/app_typography.dart';
import '../theme/app_appearance.dart';
import '../services/voice_recorder/voice_recorder.dart';
import '../widgets/avatar_badge.dart';
import '../widgets/call_modal.dart';
import '../widgets/file_preview_modal.dart';
import '../widgets/glass_container.dart';
import '../widgets/message_bubble.dart';
import '../widgets/network_status_banner.dart';
import '../widgets/camera_capture_dialog.dart';
import '../widgets/group_icon_picker_modal.dart';
import '../services/group_icon_helper.dart';
import '../services/permission_service.dart';

class ChatView extends StatefulWidget {
  final ConversationModel conversation;
  final VoidCallback? onActivity;
  final VoidCallback? onDeleteChat;
  final VoidCallback? onBack;

  const ChatView({
    super.key,
    required this.conversation,
    this.onActivity,
    this.onDeleteChat,
    this.onBack,
  });

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> with WidgetsBindingObserver {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  List<MessageModel> _messages = [];
  bool _isLoading = true;
  bool _isPolling = false;
  Timer? _pollingTimer;

  bool _isInCall = false;
  bool _isCallVideo = true;
  CallSessionModel? _activeCallSession;
  MessageModel? _editingMessage;
  MessageModel? _selectedMessage;
  MessageModel? _replyingToMessage;
  final TextEditingController _messageSearchController =
      TextEditingController();
  String _messageSearchQuery = '';
  bool _isSearchingMessages = false;

  // Pending image picker state (without auto-uploading)
  Uint8List? _pendingImageBytes;
  String? _pendingImageName;
  int? _pendingImageSize;

  // Pending document picker state (without auto-uploading)
  Uint8List? _pendingDocumentBytes;
  String? _pendingDocumentName;
  int? _pendingDocumentSize;
  bool _isUploading = false;
  double? _uploadProgress;

  // Real-time WebSocket, typing, pagination & pinned message state
  StreamSubscription? _realtimeSub;
  String? _typingUser;
  Timer? _typingResetTimer;
  Timer? _typingDebounceTimer;
  String? _pinnedMessageId;
  List<MessageModel> _pinnedMessages = [];
  bool _hasMoreMessages = false;
  bool _isLoadingOlder = false;
  int _loadedPage = 0;

  // Per-conversation customized wallpaper & accent color (per user)
  late String _wallpaperType;
  String? _wallpaperValue;
  String? _chatAccentColor;

  // Upload error retry & jump-to-message state
  String? _failedUploadError;
  VoidCallback? _failedUploadRetry;
  final Map<String, GlobalKey> _messageKeys = {};
  String? _highlightedMessageId;
  Timer? _highlightTimer;

  // Real Microphone Voice Recording State
  bool _isRecordingVoice = false;
  Timer? _recordingTimer;
  int _recordingSeconds = 0;
  RecordedAudio? _pendingVoiceAudio;
  bool _isPreviewPlaying = false;
  Duration _previewPosition = Duration.zero;
  bool _isSendingVoice = false;

  // Independent UI session draft cache per conversation
  static final Map<String, String> _conversationDrafts = {};

  void _onDraftChanged() {
    _conversationDrafts[widget.conversation.id] = _textController.text;
    _typingDebounceTimer?.cancel();
    if (_textController.text.trim().isNotEmpty) {
      RealtimeService().sendTyping(widget.conversation.id, true);
      _typingDebounceTimer = Timer(const Duration(seconds: 2), () {
        RealtimeService().sendTyping(widget.conversation.id, false);
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pinnedMessageId = widget.conversation.pinnedMessageId;
    _wallpaperType = widget.conversation.wallpaperType;
    _wallpaperValue = widget.conversation.wallpaperValue;
    _chatAccentColor = widget.conversation.chatAccentColor;
    final savedDraft = _conversationDrafts[widget.conversation.id];
    if (savedDraft != null && savedDraft.isNotEmpty) {
      _textController.text = savedDraft;
    }
    _textController.addListener(_onDraftChanged);
    AppAppearancePreferences.current.addListener(_onAppearanceChanged);
    _scrollController.addListener(_onScrollPositionChanged);
    _initRealtime();
    _loadMessages();
    _loadPinnedMessages();
    _loadConversationAppearance();
    _startPolling();
  }

  Future<void> _loadPinnedMessages() async {
    try {
      final list = await ApiService.getPinnedMessages(widget.conversation.id);
      if (mounted) {
        setState(() {
          _pinnedMessages = list;
          if (list.isNotEmpty) {
            _pinnedMessageId ??= list.first.id;
          } else {
            _pinnedMessageId = null;
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _loadConversationAppearance() async {
    try {
      final data = await ApiService.getConversationAppearance(
        widget.conversation.id,
      );
      if (mounted) {
        setState(() {
          _wallpaperType = data['wallpaperType']?.toString() ?? 'DEFAULT';
          _wallpaperValue = data['wallpaperValue']?.toString();
          _chatAccentColor = data['chatAccentColor']?.toString();
        });
      }
    } catch (_) {}
  }

  Color? _parseHexColor(String? hex) {
    if (hex == null || hex.isEmpty) return null;
    final clean = hex.replaceAll('#', '').trim();
    if (clean.length == 6) {
      final val = int.tryParse('FF$clean', radix: 16);
      return val != null ? Color(val) : null;
    }
    if (clean.length == 8) {
      final val = int.tryParse(clean, radix: 16);
      return val != null ? Color(val) : null;
    }
    return null;
  }

  void _initRealtime() {
    final rt = RealtimeService();
    rt.connect(ApiService.currentUser.id);
    rt.subscribeConversation(widget.conversation.id);
    _realtimeSub?.cancel();
    _realtimeSub = rt.onEvent.listen(_handleRealtimeEvent);
  }

  void _handleRealtimeEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final convId = event['conversationId']?.toString() ??
        (event['message'] is Map
            ? (event['message'] as Map)['conversationId']?.toString()
            : null);
    final dest = event['_destination']?.toString() ?? '';
    final isTypingTopic = dest.endsWith('.typing');

    if (isTypingTopic &&
        (convId == null || convId == widget.conversation.id)) {
      final uid = event['userId']?.toString();
      if (uid != null && uid != ApiService.currentUser.id) {
        final isTyping = event['isTyping'] != false;
        setState(() {
          _typingUser = isTyping
              ? (event['displayName']?.toString() ?? 'Someone')
              : null;
        });
        _typingResetTimer?.cancel();
        if (isTyping) {
          _typingResetTimer = Timer(const Duration(seconds: 3), () {
            if (mounted) setState(() => _typingUser = null);
          });
        }
      }
      return;
    }

    final action = event['action']?.toString();
    if (action == 'CONVERSATION_APPEARANCE_UPDATED' &&
        convId == widget.conversation.id) {
      setState(() {
        _wallpaperType = event['wallpaperType']?.toString() ?? 'DEFAULT';
        _wallpaperValue = event['wallpaperValue']?.toString();
        _chatAccentColor = event['chatAccentColor']?.toString();
      });
      return;
    }

    if (convId != null && convId != widget.conversation.id) return;

    if (action == 'GROUP_REMOVED') {
      widget.onActivity?.call();
      widget.onBack?.call();
      return;
    }

    if (action == 'MESSAGE_PINNED') {
      final pid = event['pinnedMessageId']?.toString();
      final targetMsgId = event['messageId']?.toString();
      final pinState = event['isPinned'] == true;
      final rawList = event['pinnedMessages'];
      setState(() {
        _pinnedMessageId = (pid != null && pid.isNotEmpty) ? pid : null;
        if (rawList is List) {
          _pinnedMessages = rawList
              .whereType<Map>()
              .map((m) => MessageModel.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
        if (targetMsgId != null && targetMsgId.isNotEmpty) {
          final idx = _messages.indexWhere((m) => m.id == targetMsgId);
          if (idx != -1) {
            final map = _messages[idx].toJson();
            map['isPinned'] = pinState;
            _messages[idx] = MessageModel.fromJson(map);
          }
        } else if (!pinState) {
          _pinnedMessages = [];
        }
      });
      if (rawList is! List) _loadPinnedMessages();
      return;
    }

    if (action == 'GROUP_UPDATED') {
      widget.onActivity?.call();
      _pollMessages();
      return;
    }

    if (action == 'REACTION_UPDATED') {
      final targetId = event['messageId']?.toString();
      if (targetId != null) {
        final idx = _messages.indexWhere((m) => m.id == targetId);
        if (idx != -1) {
          final json = _messages[idx].toJson();
          json['reactionCounts'] = event['reactionCounts'] ?? {};
          json['reactions'] = event['reactions'] ?? [];
          final updated = MessageModel.fromJson(json);
          setState(() => _messages[idx] = updated);
        }
      }
      return;
    }

    if (action == 'DELETE_FOR_EVERYONE') {
      final targetId = event['messageId']?.toString();
      if (event['message'] is Map) {
        final deletedMsg = MessageModel.fromJson(
          Map<String, dynamic>.from(event['message'] as Map),
        );
        _upsertRealtimeMessage(deletedMsg);
      } else if (targetId != null) {
        final idx = _messages.indexWhere((m) => m.id == targetId);
        if (idx != -1) {
          final json = _messages[idx].toJson();
          json['isDeleted'] = true;
          json['content'] = 'This message was deleted';
          json['mediaUrl'] = null;
          json['fileId'] = null;
          json['isPinned'] = false;
          json['reactionCounts'] = {};
          json['reactions'] = [];
          setState(() => _messages[idx] = MessageModel.fromJson(json));
        }
      }
      if (targetId != null) {
        setState(() {
          _pinnedMessages.removeWhere((p) => p.id == targetId);
          if (_pinnedMessageId == targetId) {
            _pinnedMessageId =
                _pinnedMessages.isNotEmpty ? _pinnedMessages.first.id : null;
          }
        });
      }
      return;
    }

    if (event.containsKey('id') && event.containsKey('content')) {
      final incoming = MessageModel.fromJson(event);
      _upsertRealtimeMessage(incoming);
      if (incoming.senderId != ApiService.currentUser.id) {
        ApiService.markConversationRead(widget.conversation.id);
      }
      return;
    }

    if (event['message'] is Map) {
      final msg = MessageModel.fromJson(
        Map<String, dynamic>.from(event['message'] as Map),
      );
      _upsertRealtimeMessage(msg);
    } else if (action == 'READ_RECEIPT' || action == 'DELIVERY_RECEIPT') {
      _pollMessages();
    }
  }

  void _upsertRealtimeMessage(MessageModel msg) {
    setState(() {
      final idx = _messages.indexWhere(
        (m) =>
            m.id == msg.id ||
            (msg.clientRequestId != null &&
                m.clientRequestId == msg.clientRequestId),
      );
      if (idx != -1) {
        _messages[idx] = msg;
      } else {
        _messages.add(msg);
        _messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        _scrollToBottom();
      }
    });
    widget.onActivity?.call();
  }

  void _onScrollPositionChanged() {
    if (_scrollController.hasClients &&
        _scrollController.position.pixels <= 60 &&
        _hasMoreMessages &&
        !_isLoadingOlder) {
      _loadOlderMessages();
    }
  }

  Future<void> _loadOlderMessages() async {
    if (_isLoadingOlder || !_hasMoreMessages) return;
    setState(() => _isLoadingOlder = true);
    try {
      final nextPage = _loadedPage + 1;
      final res = await ApiService.getMessagesPaged(
        widget.conversation.id,
        page: nextPage,
        size: 40,
      );
      final older = res['messages'] as List<MessageModel>;
      if (mounted) {
        setState(() {
          _loadedPage = nextPage;
          _hasMoreMessages = res['hasNext'] == true;
          final existingIds = _messages.map((m) => m.id).toSet();
          final toPrepend =
              older.where((m) => !existingIds.contains(m.id)).toList();
          _messages = [...toPrepend, ..._messages];
          _messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoadingOlder = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _pollMessages();
    }
  }

  @override
  void didUpdateWidget(covariant ChatView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversation.id != widget.conversation.id) {
      _conversationDrafts[oldWidget.conversation.id] = _textController.text;
      _textController.text = _conversationDrafts[widget.conversation.id] ?? '';
      _pinnedMessageId = widget.conversation.pinnedMessageId;
      _pinnedMessages = [];
      _wallpaperType = widget.conversation.wallpaperType;
      _wallpaperValue = widget.conversation.wallpaperValue;
      _chatAccentColor = widget.conversation.chatAccentColor;
      _failedUploadError = null;
      _failedUploadRetry = null;
      _messageKeys.clear();
      _typingUser = null;
      _loadedPage = 0;
      _hasMoreMessages = false;
      RealtimeService().subscribeConversation(widget.conversation.id);
      _loadMessages();
      _loadPinnedMessages();
      _loadConversationAppearance();
      _startPolling();
      _replyingToMessage = null;
      _selectedMessage = null;
      _messageSearchController.clear();
      _messageSearchQuery = '';
    }
  }

  void _onAppearanceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppAppearancePreferences.current.removeListener(_onAppearanceChanged);
    _textController.removeListener(_onDraftChanged);
    _scrollController.removeListener(_onScrollPositionChanged);
    _realtimeSub?.cancel();
    _typingResetTimer?.cancel();
    _typingDebounceTimer?.cancel();
    _pollingTimer?.cancel();
    _recordingTimer?.cancel();
    _highlightTimer?.cancel();
    VoiceRecorderService.stopAudio();
    VoiceRecorderService.cancelRecording();
    _textController.dispose();
    _messageSearchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _startPolling() {
    _pollingTimer?.cancel();
    // Lightweight fallback poll: 12s when WebSocket is connected, 3s when offline/disconnected
    _pollingTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!RealtimeService().isConnected) {
        _pollMessages();
      }
    });
  }

  void _pollMessages() async {
    if (!mounted || _isPolling) return;
    _isPolling = true;
    try {
      final msgs = await ApiService.getMessages(widget.conversation.id);
      if (!mounted) return;

      bool hasChanges = msgs.length != _messages.length;
      if (!hasChanges) {
        for (int i = 0; i < msgs.length; i++) {
          final a = msgs[i];
          final b = _messages[i];
          if (a.id != b.id ||
              a.content != b.content ||
              a.mediaUrl != b.mediaUrl ||
              a.fileId != b.fileId ||
              a.deliveryStatus != b.deliveryStatus ||
              a.isDeleted != b.isDeleted ||
              a.isEdited != b.isEdited ||
              a.isPinned != b.isPinned ||
              a.reactions.length != b.reactions.length ||
              a.reactionUsers.length != b.reactionUsers.length) {
            hasChanges = true;
            break;
          }
        }
      }

      if (hasChanges) {
        final hadMessagesBefore = _messages.isNotEmpty;
        final lastIdBefore = hadMessagesBefore ? _messages.last.id : '';
        setState(() {
          _messages = List<MessageModel>.from(msgs);
        });

        // Automatically scroll to bottom if new incoming message was received
        if (!hadMessagesBefore ||
            (msgs.isNotEmpty && msgs.last.id != lastIdBefore)) {
          _scrollToBottom();
        }

        widget.onActivity?.call();
      }
    } catch (_) {
      // Ignore background network transient errors
    } finally {
      _isPolling = false;
    }
  }

  String? _messagesError;

  void _loadMessages() async {
    final cached = ApiService.getCachedMessagesSync(widget.conversation.id);
    setState(() {
      if (cached.isNotEmpty) {
        _messages = cached;
        _isLoading = false;
      } else {
        _isLoading = true;
      }
      _messagesError = null;
    });
    try {
      final paged = await ApiService.getMessagesPaged(
        widget.conversation.id,
        page: 0,
        size: 40,
      );
      final msgs = paged['messages'] as List<MessageModel>;
      if (mounted) {
        setState(() {
          _messages = List<MessageModel>.from(msgs);
          _hasMoreMessages = paged['hasNext'] == true;
          _loadedPage = 0;
          _messagesError = null;
          _isLoading = false;
        });
        _scrollToBottom();
        ApiService.markConversationRead(widget.conversation.id);
      }
    } catch (_) {
      // Fallback to legacy endpoint if paged fails
      try {
        final msgs = await ApiService.getMessages(widget.conversation.id);
        if (mounted) {
          setState(() {
            _messages = List<MessageModel>.from(msgs);
            _messagesError = null;
            _isLoading = false;
          });
          _scrollToBottom();
          ApiService.markConversationRead(widget.conversation.id);
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _messagesError = _messages.isEmpty
                ? e.toString().replaceAll('Exception: ', '').trim()
                : null;
            _isLoading = false;
          });
        }
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  List<MessageModel> _deduplicateMessages(List<MessageModel> list) {
    final seen = <String>{};
    final res = <MessageModel>[];
    for (final m in list) {
      if (!seen.add(m.id)) continue;
      // Only fuzzy match against temporary optimistic local client messages
      final hasDup = res.any(
        (ex) =>
            (ex.id.startsWith('msg_') || m.id.startsWith('msg_')) &&
            ex.senderId == m.senderId &&
            ex.content == m.content &&
            ex.createdAt.difference(m.createdAt).abs().inSeconds <= 3,
      );
      if (!hasDup) {
        res.add(m);
      }
    }
    return res;
  }

  List<MessageModel> get _displayMessages {
    final visible = _deduplicateMessages(_messages);
    final query = _messageSearchQuery.trim().toLowerCase();
    if (query.isEmpty) return visible;
    return visible
        .where(
          (message) =>
              message.content.toLowerCase().contains(query) ||
              message.senderName.toLowerCase().contains(query),
        )
        .toList();
  }

  Future<bool> _sendMessage({
    MessageType type = MessageType.text,
    String? mediaUrl,
    String? mediaPublicId,
    int? mediaBytes,
    String? fileId,
    String? customContent,
  }) async {
    final text = customContent ?? _textController.text.trim();
    if (text.isEmpty && mediaUrl == null) return false;

    final content = text.isNotEmpty
        ? text
        : (type == MessageType.image ? "Shared an image" : "Shared media");

    try {
      final sent = await ApiService.sendMessage(
        widget.conversation.id,
        content,
        type: type,
        mediaUrl: mediaUrl,
        mediaPublicId: mediaPublicId,
        mediaBytes: mediaBytes,
        fileId: fileId,
        replyToMessageId: _replyingToMessage?.id,
      );

      if (mounted) {
        setState(() {
          final exists = _messages.any(
            (m) =>
                m.id == sent.id ||
                ((m.id.startsWith('msg_') || sent.id.startsWith('msg_')) &&
                    m.senderId == sent.senderId &&
                    m.content == sent.content &&
                    m.createdAt.difference(sent.createdAt).abs().inSeconds <=
                        3),
          );
          if (!exists) {
            _messages.add(sent);
          }
          _replyingToMessage = null;
        });
        if (customContent == null) {
          _textController.clear();
        }
        _scrollToBottom();
        widget.onActivity?.call();
      }
      return true;
    } catch (e) {
      if (mounted) {
        final errorMsg = e.toString().replaceAll('Exception: ', '');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(
                  errorMsg.contains('Internet')
                      ? Icons.wifi_off_rounded
                      : Icons.dns_rounded,
                  color: Colors.white,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(errorMsg)),
              ],
            ),
            backgroundColor: const Color(0xFFEF4444),
            duration: const Duration(seconds: 4),
          ),
        );
      }
      return false;
    }
  }

  void _capturePhotoWithCamera() async {
    final result = await CameraCaptureHelper.captureWithCamera(
      context,
      onFallbackGallery: _pickImageFromDevice,
    );
    if (result != null && mounted) {
      final err = FileService.validateUploadInput(
        result.bytes.length,
        result.filename,
      );
      if (err != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(err), backgroundColor: const Color(0xFFEF4444)),
        );
        return;
      }
      setState(() {
        _pendingImageBytes = result.bytes;
        _pendingImageName = result.filename;
        _pendingImageSize = result.bytes.length;
        _failedUploadError = null;
        _failedUploadRetry = null;
      });
    }
  }

  void _pickImageFromDevice() async {
    final hasPerm = await PermissionService.requestPermission(
      context,
      AppPermissionType.photos,
      showRationale: true,
    );
    if (!hasPerm) return;

    try {
      final picked = await FilePickerHelper.pickImage(context: context);
      if (picked != null && mounted) {
        final err = FileService.validateUploadInput(picked.size, picked.name);
        if (err != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(err), backgroundColor: const Color(0xFFEF4444)),
          );
          return;
        }
        setState(() {
          _pendingImageBytes = picked.bytes;
          _pendingImageName = picked.name;
          _pendingImageSize = picked.size;
          _failedUploadError = null;
          _failedUploadRetry = null;
        });
      }
    } catch (e) {
      debugPrint('Error picking image: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to pick image: $e'),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  void _discardPendingImage() {
    setState(() {
      _pendingImageBytes = null;
      _pendingImageName = null;
      _pendingImageSize = null;
      _failedUploadError = null;
      _failedUploadRetry = null;
    });
  }

  void _pickDocumentFromDevice() async {
    final hasPerm = await PermissionService.requestPermission(
      context,
      AppPermissionType.photos,
      showRationale: true,
    );
    if (!hasPerm) return;

    try {
      final picked = await FilePickerHelper.pickDocument();
      if (picked != null && mounted) {
        final err = FileService.validateUploadInput(picked.size, picked.name);
        if (err != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(err), backgroundColor: const Color(0xFFEF4444)),
          );
          return;
        }
        setState(() {
          _pendingDocumentBytes = picked.bytes;
          _pendingDocumentName = picked.name;
          _pendingDocumentSize = picked.size;
          _failedUploadError = null;
          _failedUploadRetry = null;
        });
      }
    } catch (e) {
      debugPrint('Error picking document: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to pick document: $e'),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  void _discardPendingDocument() {
    setState(() {
      _pendingDocumentBytes = null;
      _pendingDocumentName = null;
      _pendingDocumentSize = null;
      _failedUploadError = null;
      _failedUploadRetry = null;
    });
  }

  void _pickMultipleFilesFromDevice() async {
    try {
      final picked = await FilePickerHelper.pickMultipleFiles(maxFiles: 10);
      if (picked.isEmpty || !mounted) return;
      for (final file in picked) {
        final err = FileService.validateUploadInput(file.size, file.name);
        if (err != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(err), backgroundColor: const Color(0xFFEF4444)),
          );
          return;
        }
      }
      if (picked.length == 1) {
        final single = picked.first;
        const imgExts = {'jpg', 'jpeg', 'png', 'webp', 'gif'};
        if (imgExts.contains(single.resolvedExtension)) {
          setState(() {
            _pendingImageBytes = single.bytes;
            _pendingImageName = single.name;
            _pendingImageSize = single.size;
            _failedUploadError = null;
            _failedUploadRetry = null;
          });
        } else {
          setState(() {
            _pendingDocumentBytes = single.bytes;
            _pendingDocumentName = single.name;
            _pendingDocumentSize = single.size;
            _failedUploadError = null;
            _failedUploadRetry = null;
          });
        }
        return;
      }

      await _uploadMultiplePickedFiles(picked);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  Future<void> _uploadMultiplePickedFiles(List<PickedFileData> picked) async {
    setState(() {
      _isUploading = true;
      _uploadProgress = 0.1;
      _failedUploadError = null;
      _failedUploadRetry = null;
    });
    try {
      final uploaded = await FileService.uploadMultipleFiles(
        picked,
        conversationId: widget.conversation.id,
        onProgress: (done, total) {
          if (mounted) {
            setState(() => _uploadProgress = done / total);
          }
        },
      );
      for (final file in uploaded) {
        final msgType = switch (file.fileCategory) {
          'IMAGE' => MessageType.image,
          'AUDIO' => MessageType.audio,
          'VIDEO' => MessageType.video,
          _ => MessageType.file,
        };
        await _sendMessage(
          type: msgType,
          mediaUrl: file.url,
          mediaPublicId: file.publicId,
          mediaBytes: file.fileSize,
          fileId: file.id,
          customContent: file.displayName,
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Uploaded ${uploaded.length} files successfully'),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      final errText = e.toString().replaceAll('Exception: ', '');
      if (mounted) {
        setState(() {
          _failedUploadError = 'Multi-file upload failed: $errText';
          _failedUploadRetry = () => _uploadMultiplePickedFiles(picked);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errText),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isUploading = false;
          _uploadProgress = null;
        });
      }
    }
  }

  void _pickVideoFromDevice() async {
    try {
      final picked = await FilePickerHelper.pickVideo();
      if (picked != null && mounted) {
        final err = FileService.validateUploadInput(picked.size, picked.name);
        if (err != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(err), backgroundColor: const Color(0xFFEF4444)),
          );
          return;
        }
        setState(() {
          _pendingDocumentBytes = picked.bytes;
          _pendingDocumentName = picked.name;
          _pendingDocumentSize = picked.size;
          _failedUploadError = null;
          _failedUploadRetry = null;
        });
      }
    } catch (e) {
      debugPrint('Error picking video: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to pick video: $e'),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  void _startVoiceRecording() async {
    // Check browser support
    if (!VoiceRecorderService.isSupported && kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Microphone recording is not supported in this browser. Try Chrome, Edge, or Firefox.',
          ),
          backgroundColor: Color(0xFFEF4444),
        ),
      );
      return;
    }

    try {
      _discardPendingVoice();
      _discardPendingImage();

      setState(() {
        _isRecordingVoice = true;
        _recordingSeconds = 0;
      });

      _recordingTimer?.cancel();
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _isRecordingVoice) {
          setState(() => _recordingSeconds++);
        }
      });

      await VoiceRecorderService.startRecording();
    } catch (e) {
      _recordingTimer?.cancel();
      if (mounted) {
        setState(() => _isRecordingVoice = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: const Color(0xFFEF4444),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }
  }

  void _stopVoiceRecording() async {
    _recordingTimer?.cancel();
    try {
      final audio = await VoiceRecorderService.stopRecording();
      if (mounted) {
        setState(() {
          _isRecordingVoice = false;
          _pendingVoiceAudio = audio;
        });

        if (audio == null || audio.bytes.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Recording was too short or empty. Please try again.',
              ),
              backgroundColor: Color(0xFFF59E0B),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isRecordingVoice = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to finalize voice recording: $e'),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  void _cancelVoiceRecording() async {
    _recordingTimer?.cancel();
    await VoiceRecorderService.cancelRecording();
    if (mounted) {
      setState(() {
        _isRecordingVoice = false;
        _recordingSeconds = 0;
      });
    }
  }

  void _togglePreviewPlay() {
    if (_pendingVoiceAudio == null) return;

    if (_isPreviewPlaying) {
      VoiceRecorderService.pauseAudio();
      setState(() => _isPreviewPlaying = false);
    } else {
      final url =
          _pendingVoiceAudio!.blobUrl ??
          'data:${_pendingVoiceAudio!.mimeType};base64,${base64Encode(_pendingVoiceAudio!.bytes)}';
      setState(() => _isPreviewPlaying = true);
      VoiceRecorderService.playAudio(
        url,
        onEnded: () {
          if (mounted) {
            setState(() {
              _isPreviewPlaying = false;
              _previewPosition = Duration.zero;
            });
          }
        },
        onProgress: (pos, dur) {
          if (mounted) {
            setState(() {
              _previewPosition = pos;
            });
          }
        },
      );
    }
  }

  void _discardPendingVoice() {
    VoiceRecorderService.stopAudio();
    setState(() {
      _pendingVoiceAudio = null;
      _isPreviewPlaying = false;
      _previewPosition = Duration.zero;
    });
  }

  void _pickAudioFileFromDevice() async {
    final hasPerm = await PermissionService.requestPermission(
      context,
      AppPermissionType.photos,
      showRationale: true,
    );
    if (!hasPerm) return;

    try {
      final picked = await FilePickerHelper.pickAudio();
      if (picked != null && picked.bytes.isNotEmpty && mounted) {
        final ext = picked.extension ?? 'webm';
        final mime = ext == 'mp3'
            ? 'audio/mp3'
            : (ext == 'wav'
                  ? 'audio/wav'
                  : (ext == 'ogg' ? 'audio/ogg' : 'audio/webm'));
        setState(() {
          _pendingVoiceAudio = RecordedAudio(
            bytes: picked.bytes,
            mimeType: mime,
            durationSeconds: 4,
          );
        });
      }
    } catch (e) {
      debugPrint('Error picking audio file: $e');
    }
  }

  void _handleSend() async {
    final text = _textController.text.trim();
    if (text.isEmpty &&
        _pendingImageBytes == null &&
        _pendingVoiceAudio == null &&
        _pendingDocumentBytes == null)
      return;

    // Handle Editing Existing Message (Enforces 5-minute limit)
    if (_editingMessage != null) {
      if (text.isEmpty) return;
      final msgToEdit = _editingMessage!;
      if (!msgToEdit.canEdit(ApiService.currentUser.id)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Cannot edit message: 5-minute time limit has expired.',
            ),
            backgroundColor: Color(0xFFEF4444),
          ),
        );
        setState(() {
          _editingMessage = null;
          _textController.clear();
        });
        return;
      }

      setState(() => _editingMessage = null);
      _textController.clear();

      try {
        final updated = await ApiService.editMessage(msgToEdit.id, text);
        if (mounted && updated != null) {
          setState(() {
            final idx = _messages.indexWhere((m) => m.id == updated.id);
            if (idx != -1) {
              _messages[idx] = updated;
            }
          });
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error editing message: $e'),
              backgroundColor: const Color(0xFFEF4444),
            ),
          );
        }
      }
      return;
    }

    // 1. Send Actual Voice Message
    if (_pendingVoiceAudio != null) {
      setState(() => _isSendingVoice = true);
      final audio = _pendingVoiceAudio!;
      final caption = text;

      try {
        final ext = audio.mimeType.contains('ogg')
            ? 'ogg'
            : (audio.mimeType.contains('mp4') ? 'mp4' : 'webm');
        final filename = 'voice_${DateTime.now().millisecondsSinceEpoch}.$ext';
        final mediaUrl = await ApiService.uploadMedia(audio.bytes, filename);
        final sent = await _sendMessage(
          type: MessageType.audio,
          mediaUrl: mediaUrl,
          customContent: caption.isNotEmpty
              ? caption
              : '🎙️ Voice note (${audio.formattedDuration})',
        );
        if (sent && mounted) {
          _textController.clear();
          _discardPendingVoice();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(e.toString().replaceAll('Exception: ', '')),
              backgroundColor: const Color(0xFFEF4444),
            ),
          );
        }
      } finally {
        if (mounted) {
          setState(() => _isSendingVoice = false);
        }
      }
      return;
    }

    // 2. Send Image Message
    if (_pendingImageBytes != null) {
      final bytes = _pendingImageBytes!;
      final filename = _pendingImageName ?? 'image.png';
      final validationError = FileService.validateUploadInput(bytes.length, filename);
      if (validationError != null) {
        setState(() => _failedUploadError = validationError);
        return;
      }
      setState(() {
        _isUploading = true;
        _uploadProgress = 0.1;
        _failedUploadError = null;
        _failedUploadRetry = null;
      });
      final caption = text;

      try {
        final uploaded = await FileService.uploadFile(
          bytes,
          filename,
          conversationId: widget.conversation.id,
          onProgress: (p) {
            if (mounted) setState(() => _uploadProgress = p);
          },
        );
        final sent = await _sendMessage(
          type: MessageType.image,
          mediaUrl: uploaded.url,
          mediaPublicId: uploaded.publicId,
          mediaBytes: uploaded.fileSize,
          fileId: uploaded.id,
          customContent: caption.isNotEmpty ? caption : 'Shared an image',
        );
        if (sent && mounted) {
          _textController.clear();
          _discardPendingImage();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Image uploaded and sent'),
              backgroundColor: Color(0xFF10B981),
              duration: Duration(seconds: 2),
            ),
          );
        } else if (mounted) {
          setState(() {
            _failedUploadError = 'Failed to send uploaded image "$filename"';
            _failedUploadRetry = _handleSend;
          });
        }
      } catch (e) {
        final errText = e.toString().replaceAll('Exception: ', '');
        if (mounted) {
          setState(() {
            _failedUploadError = 'Failed to upload "$filename": $errText';
            _failedUploadRetry = _handleSend;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(errText),
              backgroundColor: const Color(0xFFEF4444),
            ),
          );
        }
      } finally {
        if (mounted) {
          setState(() {
            _isUploading = false;
            _uploadProgress = null;
          });
        }
      }
      return;
    }

    // 3. Send Document / Media Message
    if (_pendingDocumentBytes != null) {
      final bytes = _pendingDocumentBytes!;
      final filename = _pendingDocumentName ?? 'document.pdf';
      final validationError = FileService.validateUploadInput(bytes.length, filename);
      if (validationError != null) {
        setState(() => _failedUploadError = validationError);
        return;
      }
      setState(() {
        _isUploading = true;
        _uploadProgress = 0.1;
        _failedUploadError = null;
        _failedUploadRetry = null;
      });
      final caption = text;

      try {
        final uploaded = await FileService.uploadFile(
          bytes,
          filename,
          conversationId: widget.conversation.id,
          onProgress: (p) {
            if (mounted) setState(() => _uploadProgress = p);
          },
        );
        final msgType = switch (uploaded.fileCategory) {
          'IMAGE' => MessageType.image,
          'AUDIO' => MessageType.audio,
          'VIDEO' => MessageType.video,
          _ => MessageType.file,
        };
        final sent = await _sendMessage(
          type: msgType,
          mediaUrl: uploaded.url,
          mediaPublicId: uploaded.publicId,
          mediaBytes: uploaded.fileSize,
          fileId: uploaded.id,
          customContent: caption.isNotEmpty ? caption : uploaded.displayName,
        );
        if (sent && mounted) {
          _textController.clear();
          _discardPendingDocument();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${uploaded.displayName} uploaded successfully'),
              backgroundColor: const Color(0xFF10B981),
              duration: const Duration(seconds: 2),
            ),
          );
        } else if (mounted) {
          setState(() {
            _failedUploadError = 'Failed to send uploaded file "$filename"';
            _failedUploadRetry = _handleSend;
          });
        }
      } catch (e) {
        final errText = e.toString().replaceAll('Exception: ', '');
        if (mounted) {
          setState(() {
            _failedUploadError = 'Failed to upload "$filename": $errText';
            _failedUploadRetry = _handleSend;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(errText),
              backgroundColor: const Color(0xFFEF4444),
            ),
          );
        }
      } finally {
        if (mounted) {
          setState(() {
            _isUploading = false;
            _uploadProgress = null;
          });
        }
      }
      return;
    }

    // 4. Send Text Message
    _sendMessage(type: MessageType.text);
  }

  void _handleEndCall(int durationSeconds) async {
    if (!mounted || !_isInCall) return;
    _activeCallSession = null;
    setState(() => _isInCall = false);
  }

  void _startEditingMessage(MessageModel msg) {
    if (!msg.canEdit(ApiService.currentUser.id)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Cannot edit message: 5-minute time limit has expired.',
          ),
          backgroundColor: Color(0xFFEF4444),
        ),
      );
      return;
    }
    setState(() {
      _editingMessage = msg;
      _textController.text = msg.content;
    });
  }

  void _cancelEditingMessage() {
    setState(() {
      _editingMessage = null;
      _textController.clear();
    });
  }

  void _deleteMessageForMe(MessageModel message) async {
    setState(() {
      _messages.removeWhere((m) => m.id == message.id);
    });
    final ok = await ApiService.deleteMessageForMe(
      message.id,
      widget.conversation.id,
    );
    if (!ok && mounted) {
      _loadMessages();
    }
  }

  void _deleteMessageForEveryone(MessageModel message) async {
    setState(() {
      final idx = _messages.indexWhere((m) => m.id == message.id);
      if (idx != -1) {
        final old = _messages[idx];
        _messages[idx] = MessageModel(
          id: old.id,
          conversationId: old.conversationId,
          senderId: old.senderId,
          senderName: old.senderName,
          senderAvatarUrl: old.senderAvatarUrl,
          content: 'This message was deleted',
          type: old.type,
          mediaUrl: null,
          replyToId: old.replyToId,
          isDeleted: true,
          isEdited: old.isEdited,
          editedAt: old.editedAt,
          deletedForUserIds: old.deletedForUserIds,
          deliveryStatus: old.deliveryStatus,
          createdAt: old.createdAt,
        );
      }
    });
    try {
      await ApiService.deleteMessageForEveryone(
        message.id,
        widget.conversation.id,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error deleting message: $e'),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
        _loadMessages();
      }
    }
  }

  Future<void> _reactToMessage(MessageModel msg, String emoji) async {
    final myId = ApiService.currentUser.id;
    final alreadySame = msg.hasUserReacted(myId, emoji);
    final existingOther = msg.getUserReaction(myId);
    final mode = alreadySame
        ? 'REMOVE'
        : (existingOther != null ? 'CHANGE' : 'ADD');
    try {
      final updated = await ApiService.reactToMessage(
        msg.id,
        emoji,
        mode: mode,
      );
      if (updated != null && mounted) {
        setState(() {
          final idx = _messages.indexWhere((m) => m.id == updated.id);
          if (idx != -1) _messages[idx] = updated;
        });
      }
    } catch (_) {}
  }

  void _jumpToMessage(String messageId) {
    final key = _messageKeys[messageId];
    if (key?.currentContext != null) {
      Scrollable.ensureVisible(
        key!.currentContext!,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
        alignment: 0.35,
      );
    } else {
      final idx = _displayMessages.indexWhere((m) => m.id == messageId);
      if (idx != -1 && _scrollController.hasClients) {
        final ratio = idx / _displayMessages.length.clamp(1, 10000);
        final targetOffset =
            ratio * _scrollController.position.maxScrollExtent;
        _scrollController.animateTo(
          targetOffset.clamp(0.0, _scrollController.position.maxScrollExtent),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeInOut,
        );
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Original message is older or was deleted.'),
          ),
        );
        return;
      }
    }
    setState(() => _highlightedMessageId = messageId);
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _highlightedMessageId = null);
    });
  }

  Future<void> _pinMessage(MessageModel msg) async {
    final targetPinned = !msg.isPinned;
    try {
      await ApiService.pinMessageInConversation(
        widget.conversation.id,
        msg.id,
        pinned: targetPinned,
      );
      await _loadPinnedMessages();
      if (mounted) {
        setState(() {
          final idx = _messages.indexWhere((m) => m.id == msg.id);
          if (idx != -1) {
            final map = _messages[idx].toJson();
            map['isPinned'] = targetPinned;
            _messages[idx] = MessageModel.fromJson(map);
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              targetPinned
                  ? 'Message pinned to conversation'
                  : 'Message unpinned',
            ),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  Future<void> _forwardMessage(MessageModel msg) async {
    final convs = await ApiService.getConversations();
    if (!mounted) return;
    final me = ApiService.currentUser;
    final selectedIds = <String>{};
    String filter = '';
    final isLight = Theme.of(context).brightness == Brightness.light;
    final dlgBg = isLight ? Colors.white : const Color(0xFF131D2E);
    final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
    final sub = isLight ? const Color(0xFF64748B) : Colors.white60;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final visible = convs.where((c) {
            if (filter.trim().isEmpty) return true;
            return c
                .getTitleForUser(me)
                .toLowerCase()
                .contains(filter.trim().toLowerCase());
          }).toList();
          return AlertDialog(
            backgroundColor: dlgBg,
            title: Text(
              'Forward Message',
              style: TextStyle(color: fg, fontWeight: FontWeight.bold),
            ),
            content: SizedBox(
              width: 380,
              height: 360,
              child: Column(
                children: [
                  TextField(
                    style: TextStyle(color: fg, fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: 'Search chats & groups...',
                      prefixIcon: Icon(Icons.search, size: 18),
                      isDense: true,
                    ),
                    onChanged: (v) => setDlgState(() => filter = v),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: visible.isEmpty
                        ? Center(
                            child: Text(
                              'No matching conversations',
                              style: TextStyle(color: sub),
                            ),
                          )
                        : ListView.builder(
                            itemCount: visible.length,
                            itemBuilder: (_, i) {
                              final c = visible[i];
                              final checked = selectedIds.contains(c.id);
                              return CheckboxListTile(
                                value: checked,
                                title: Text(
                                  c.getTitleForUser(me),
                                  style: TextStyle(color: fg, fontSize: 13.5),
                                ),
                                subtitle: Text(
                                  c.isGroup ? 'Group conversation' : 'Direct chat',
                                  style: TextStyle(color: sub, fontSize: 11),
                                ),
                                onChanged: (v) {
                                  setDlgState(() {
                                    if (v == true) {
                                      selectedIds.add(c.id);
                                    } else {
                                      selectedIds.remove(c.id);
                                    }
                                  });
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text('Cancel', style: TextStyle(color: sub)),
              ),
              ElevatedButton(
                onPressed: selectedIds.isEmpty
                    ? null
                    : () => Navigator.pop(ctx, true),
                child: Text(
                  selectedIds.isEmpty
                      ? 'Forward'
                      : 'Forward (${selectedIds.length})',
                ),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed == true && selectedIds.isNotEmpty) {
      try {
        final count = await ApiService.forwardMessages(
          messageIds: [msg.id],
          targetConversationIds: selectedIds.toList(),
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Forwarded to $count chat(s)'),
              backgroundColor: const Color(0xFF10B981),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(e.toString().replaceAll('Exception: ', '')),
              backgroundColor: const Color(0xFFEF4444),
            ),
          );
        }
      }
    }
  }

  void _showPinnedMessagesSheet() {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final bg = isLight ? Colors.white : const Color(0xFF0F172A);
    final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
    final sub = isLight ? const Color(0xFF64748B) : Colors.white60;
    final isAdminOrDm = !widget.conversation.isGroup ||
        widget.conversation.isAdmin(ApiService.currentUser.id);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(Icons.push_pin, color: Color(0xFF06B6D4), size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Pinned Messages (${_pinnedMessages.length})',
                      style: TextStyle(
                        color: fg,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close, color: sub),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const Divider(),
              if (_pinnedMessages.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'No pinned messages in this chat.',
                    style: TextStyle(color: sub),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _pinnedMessages.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final pm = _pinnedMessages[i];
                      return ListTile(
                        title: Text(
                          pm.senderName,
                          style: TextStyle(
                            color: Theme.of(context).primaryColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          pm.content.isNotEmpty
                              ? pm.content
                              : '[${pm.type.name.toUpperCase()}]',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: fg, fontSize: 13),
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          _jumpToMessage(pm.id);
                        },
                        trailing: isAdminOrDm
                            ? IconButton(
                                tooltip: 'Unpin',
                                icon: const Icon(
                                  Icons.push_pin_outlined,
                                  color: Color(0xFFF59E0B),
                                  size: 18,
                                ),
                                onPressed: () async {
                                  await ApiService.pinMessageInConversation(
                                    widget.conversation.id,
                                    pm.id,
                                    pinned: false,
                                  );
                                  await _loadPinnedMessages();
                                  setSheetState(() {});
                                },
                              )
                            : null,
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPinnedMessageBanner() {
    final pinned = _pinnedMessages.isNotEmpty
        ? _pinnedMessages.first
        : _messages.cast<MessageModel?>().firstWhere(
            (m) => m?.id == _pinnedMessageId,
            orElse: () => null,
          );
    if (pinned == null && _pinnedMessageId == null) {
      return const SizedBox.shrink();
    }
    final isLight = Theme.of(context).brightness == Brightness.light;
    final previewText = pinned == null
        ? 'Pinned message'
        : (pinned.isDeleted
            ? 'Deleted message'
            : (pinned.content.isNotEmpty
                ? pinned.content
                : '[${pinned.type.name.toUpperCase()} Attachment]'));
    final countLabel = _pinnedMessages.length > 1
        ? 'Pinned Messages (${_pinnedMessages.length})'
        : 'Pinned Message';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: isLight ? const Color(0xFFE0F2FE) : const Color(0xFF0F172A),
        border: Border(
          bottom: BorderSide(
            color: const Color(0xFF06B6D4).withValues(alpha: 0.28),
          ),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.push_pin, color: Color(0xFF06B6D4), size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              onTap: () {
                if (_pinnedMessages.length > 1) {
                  _showPinnedMessagesSheet();
                } else if (pinned != null) {
                  _jumpToMessage(pinned.id);
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    countLabel,
                    style: const TextStyle(
                      color: Color(0xFF06B6D4),
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    previewText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isLight ? const Color(0xFF0F172A) : Colors.white70,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_pinnedMessages.length > 1)
            TextButton(
              onPressed: _showPinnedMessagesSheet,
              child: const Text('View all', style: TextStyle(fontSize: 11.5)),
            ),
          if (!widget.conversation.isGroup ||
              widget.conversation.isAdmin(ApiService.currentUser.id))
            IconButton(
              icon: Icon(
                Icons.close,
                size: 16,
                color: isLight ? const Color(0xFF475569) : Colors.white54,
              ),
              tooltip: 'Unpin message',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              onPressed: () async {
                final targetId = pinned?.id ?? _pinnedMessageId;
                try {
                  await ApiService.pinMessageInConversation(
                    widget.conversation.id,
                    targetId,
                    pinned: false,
                  );
                  await _loadPinnedMessages();
                } catch (_) {}
              },
            ),
        ],
      ),
    );
  }

  void _openGroupInfoDialog() {
    showDialog(
      context: context,
      builder: (ctx) => _GroupInfoDialog(
        conversation: widget.conversation,
        onGroupUpdated: () {
          setState(() {});
          widget.onActivity?.call();
        },
        onLeftGroup: () {
          widget.onDeleteChat?.call();
        },
      ),
    );
  }

  String? _resolveWallpaperImageUrl(String? rawValue) {
    if (rawValue == null || rawValue.trim().isEmpty) return null;
    final v = rawValue.trim();
    if (v.startsWith('file:')) {
      return FileService.buildPreviewUrl(fileId: v.substring(5), fallbackUrl: '');
    }
    return FileService.buildPreviewUrl(fallbackUrl: v);
  }

  List<Color> _presetWallpaperGradient(String? presetName, bool isLight) {
    final key = (presetName ?? '').toLowerCase();
    if (isLight) {
      return switch (key) {
        'ocean' => const [Color(0xFFE0F2FE), Color(0xFFF0F9FF)],
        'graphite' => const [Color(0xFFF8FAFC), Color(0xFFE2E8F0)],
        'dawn' => const [Color(0xFFFCE7F3), Color(0xFFEDE9FE)],
        'emerald' => const [Color(0xFFECFDF5), Color(0xFFD1FAE5)],
        'amber' => const [Color(0xFFFFFBEB), Color(0xFFFEF3C7)],
        _ => const [Color(0xFFF1F5F9), Color(0xFFE2E8F0)],
      };
    }
    return switch (key) {
      'ocean' => const [Color(0xFF082F49), Color(0xFF0F172A)],
      'graphite' => const [Color(0xFF111827), Color(0xFF1F2937)],
      'dawn' => const [Color(0xFF3B1D36), Color(0xFF201B35)],
      'emerald' => const [Color(0xFF064E3B), Color(0xFF0F172A)],
      'amber' => const [Color(0xFF451A03), Color(0xFF1C1917)],
      _ => const [Color(0xFF101A2D), Color(0xFF131D2E)],
    };
  }

  Future<void> _openChatWallpaperDialog() async {
    String selectedType = _wallpaperType;
    String? selectedValue = _wallpaperValue;
    String? selectedAccent = _chatAccentColor;
    bool isSaving = false;
    bool isUploadingBg = false;

    const presets = [
      ('aurora', 'Aurora', Color(0xFF1D4ED8)),
      ('ocean', 'Ocean', Color(0xFF0284C7)),
      ('graphite', 'Graphite', Color(0xFF475569)),
      ('dawn', 'Dawn', Color(0xFF9333EA)),
      ('emerald', 'Emerald', Color(0xFF059669)),
      ('amber', 'Amber', Color(0xFFD97706)),
    ];
    const solidColors = [
      '#0F172A',
      '#1E293B',
      '#172554',
      '#3B0764',
      '#064E3B',
      '#F1F5F9',
      '#E0F2FE',
      '#ECFDF5',
      '#FEF3C7',
      '#FCE7F3',
    ];
    const accentColors = [
      '#06B6D4',
      '#3B82F6',
      '#8B5CF6',
      '#10B981',
      '#EC4899',
      '#F59E0B',
    ];

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isLight = Theme.of(ctx).brightness == Brightness.light;
          final bg = isLight ? Colors.white : const Color(0xFF0F172A);
          final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
          final sub = isLight ? const Color(0xFF475569) : Colors.white70;
          final cardBg =
              isLight ? const Color(0xFFF8FAFC) : const Color(0xFF1E293B);

          return AlertDialog(
            backgroundColor: bg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            title: Row(
              children: [
                const Icon(Icons.wallpaper_rounded, color: Color(0xFF06B6D4)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Chat Wallpaper & Colors',
                    style: TextStyle(
                      color: fg,
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Applies only to this conversation for your account.',
                      style: TextStyle(color: sub, fontSize: 12),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Preset Wallpapers',
                      style: TextStyle(
                        color: fg,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Default'),
                          selected: selectedType == 'DEFAULT',
                          onSelected: (_) => setDialogState(() {
                            selectedType = 'DEFAULT';
                            selectedValue = null;
                          }),
                        ),
                        ...presets.map(
                          (p) => ChoiceChip(
                            avatar: CircleAvatar(
                              backgroundColor: p.$3,
                              radius: 7,
                            ),
                            label: Text(p.$2),
                            selected:
                                selectedType == 'PRESET' &&
                                selectedValue == p.$1,
                            onSelected: (_) => setDialogState(() {
                              selectedType = 'PRESET';
                              selectedValue = p.$1;
                            }),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Solid Background Colors',
                      style: TextStyle(
                        color: fg,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: solidColors.map((hex) {
                        final col = _parseHexColor(hex) ?? Colors.grey;
                        final active =
                            selectedType == 'SOLID_COLOR' &&
                            selectedValue?.toUpperCase() == hex;
                        return InkWell(
                          onTap: () => setDialogState(() {
                            selectedType = 'SOLID_COLOR';
                            selectedValue = hex;
                          }),
                          borderRadius: BorderRadius.circular(18),
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: col,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: active
                                    ? const Color(0xFF06B6D4)
                                    : (isLight
                                          ? Colors.black26
                                          : Colors.white24),
                                width: active ? 2.5 : 1,
                              ),
                            ),
                            child: active
                                ? const Icon(
                                    Icons.check,
                                    size: 16,
                                    color: Color(0xFF06B6D4),
                                  )
                                : null,
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Custom Gallery Wallpaper',
                      style: TextStyle(
                        color: fg,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              selectedType == 'CUSTOM_IMAGE' &&
                                      selectedValue != null
                                  ? 'Custom image selected'
                                  : 'Choose an image from your device',
                              style: TextStyle(color: sub, fontSize: 12),
                            ),
                          ),
                          ElevatedButton.icon(
                            onPressed: isUploadingBg
                                ? null
                                : () async {
                                    final picked =
                                        await FilePickerHelper.pickImage(
                                      context: ctx,
                                    );
                                    if (picked == null) return;
                                    final err = FileService.validateUploadInput(
                                      picked.size,
                                      picked.name,
                                    );
                                    if (err != null) {
                                      if (mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(err),
                                            backgroundColor: const Color(
                                              0xFFEF4444,
                                            ),
                                          ),
                                        );
                                      }
                                      return;
                                    }
                                    setDialogState(() => isUploadingBg = true);
                                    try {
                                      final uploaded =
                                          await FileService.uploadFile(
                                        picked.bytes,
                                        picked.name,
                                        conversationId: widget.conversation.id,
                                      );
                                      setDialogState(() {
                                        selectedType = 'CUSTOM_IMAGE';
                                        selectedValue = 'file:${uploaded.id}';
                                      });
                                    } catch (e) {
                                      if (mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Wallpaper upload failed: $e',
                                            ),
                                            backgroundColor: const Color(
                                              0xFFEF4444,
                                            ),
                                          ),
                                        );
                                      }
                                    } finally {
                                      if (ctx.mounted) {
                                        setDialogState(
                                          () => isUploadingBg = false,
                                        );
                                      }
                                    }
                                  },
                            icon: isUploadingBg
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.photo_library, size: 16),
                            label: Text(
                              isUploadingBg ? 'Uploading...' : 'Choose Image',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Chat Bubble Accent Color',
                      style: TextStyle(
                        color: fg,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ChoiceChip(
                          label: const Text('Default'),
                          selected: selectedAccent == null,
                          onSelected: (_) =>
                              setDialogState(() => selectedAccent = null),
                        ),
                        ...accentColors.map((hex) {
                          final col = _parseHexColor(hex) ?? Colors.cyan;
                          final active =
                              selectedAccent?.toUpperCase() == hex;
                          return InkWell(
                            onTap: () =>
                                setDialogState(() => selectedAccent = hex),
                            borderRadius: BorderRadius.circular(18),
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: col,
                                shape: BoxShape.circle,
                                border: active
                                    ? Border.all(color: fg, width: 2.5)
                                    : null,
                              ),
                              child: active
                                  ? const Icon(
                                      Icons.check,
                                      size: 14,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                          );
                        }),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving
                    ? null
                    : () async {
                        setDialogState(() => isSaving = true);
                        try {
                          final data =
                              await ApiService.resetConversationAppearance(
                            widget.conversation.id,
                          );
                          if (mounted) {
                            setState(() {
                              _wallpaperType =
                                  data['wallpaperType']?.toString() ?? 'DEFAULT';
                              _wallpaperValue =
                                  data['wallpaperValue']?.toString();
                              _chatAccentColor =
                                  data['chatAccentColor']?.toString();
                            });
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                        } catch (e) {
                          if (ctx.mounted) {
                            setDialogState(() => isSaving = false);
                          }
                        }
                      },
                child: const Text('Reset Default'),
              ),
              TextButton(
                onPressed: isSaving ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: (isSaving || isUploadingBg)
                    ? null
                    : () async {
                        setDialogState(() => isSaving = true);
                        try {
                          final data =
                              await ApiService.updateConversationAppearance(
                            widget.conversation.id,
                            wallpaperType: selectedType,
                            wallpaperValue: selectedValue,
                            chatAccentColor: selectedAccent,
                          );
                          if (mounted) {
                            setState(() {
                              _wallpaperType =
                                  data['wallpaperType']?.toString() ??
                                  selectedType;
                              _wallpaperValue =
                                  data['wallpaperValue']?.toString() ??
                                  selectedValue;
                              _chatAccentColor =
                                  data['chatAccentColor']?.toString() ??
                                  selectedAccent;
                            });
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                        } catch (e) {
                          if (ctx.mounted) {
                            setDialogState(() => isSaving = false);
                          }
                        }
                      },
                child: Text(isSaving ? 'Saving...' : 'Apply'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _startCall(bool isVideo) async {
    final me = ApiService.currentUser;
    final conv = widget.conversation;
    if (conv.isGroup) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Group calls are not supported by the current call service.',
          ),
        ),
      );
      return;
    }

    String otherId = '';
    String otherName = _contactName;

    if (conv.participant1Id != null && conv.participant2Id != null) {
      otherId = (conv.participant1Id == me.id)
          ? conv.participant2Id!
          : conv.participant1Id!;
    }

    if (otherId.isEmpty || otherId == me.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not identify the other participant for this call.',
          ),
        ),
      );
      return;
    }

    try {
      final session = await ApiService.initiateCall(
        conversationId: conv.id,
        receiverId: otherId,
        receiverName: otherName,
        callType: isVideo ? 'VIDEO' : 'AUDIO',
      );
      if (session.status == 'BUSY') {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$otherName is currently busy on another call.'),
              backgroundColor: const Color(0xFFEF4444),
            ),
          );
        }
        return;
      }

      if (mounted) {
        setState(() {
          _activeCallSession = session;
          _isInCall = true;
          _isCallVideo = isVideo;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not start call: ${e.toString().replaceAll('Exception: ', '')}',
            ),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  String get _contactName {
    final me = ApiService.currentUser;
    if (!widget.conversation.isGroup) {
      final otherMsg = _messages.cast<MessageModel?>().firstWhere(
        (m) => m != null && m.senderId != me.id && m.senderName.isNotEmpty,
        orElse: () => null,
      );
      if (otherMsg != null) return otherMsg.senderName;
    }
    return widget.conversation.getTitleForUser(me);
  }

  String? get _contactAvatar {
    final me = ApiService.currentUser;
    if (!widget.conversation.isGroup) {
      final otherMsg = _messages.cast<MessageModel?>().firstWhere(
        (m) =>
            m != null &&
            m.senderId != me.id &&
            m.senderAvatarUrl != null &&
            m.senderAvatarUrl!.isNotEmpty,
        orElse: () => null,
      );
      if (otherMsg != null) return otherMsg.senderAvatarUrl;
    }
    return widget.conversation.getAvatarForUser(me);
  }

  @override
  Widget build(BuildContext context) {
    if (_isInCall) {
      return CallModal(
        title: _contactName,
        avatarUrl:
            _contactAvatar ??
            'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=150',
        isVideo: _isCallVideo,
        session: _activeCallSession,
        isIncoming: false,
        onEndCallWithDuration: _handleEndCall,
      );
    }

    return Column(
      children: [
        NetworkStatusBanner(onRetry: _loadMessages),
        _buildHeaderBar(),
        if (_pinnedMessages.isNotEmpty || _pinnedMessageId != null)
          _buildPinnedMessageBanner(),
        if (_uploadProgress != null)
          LinearProgressIndicator(
            value: _uploadProgress,
            minHeight: 3,
            color: _parseHexColor(_chatAccentColor) ?? const Color(0xFF06B6D4),
          ),
        Expanded(
          child: Column(
            children: [
              Expanded(child: _buildMessageList()),
              if (_failedUploadError != null) _buildFailedUploadBanner(),
              if (_selectedMessage != null)
                _buildSelectedMessageInfoBanner(_selectedMessage!),
              if (_pendingImageBytes != null) _buildPendingImageBar(),
              if (_pendingDocumentBytes != null) _buildPendingDocumentBar(),
              if (_pendingVoiceAudio != null) _buildPendingVoiceBar(),
              if (_replyingToMessage != null) _buildReplyPreviewBar(),
              if (_editingMessage != null) _buildEditingMessageBar(),
              _isRecordingVoice
                  ? _buildActiveRecordingBar()
                  : _buildComposerBar(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFailedUploadBanner() {
    final isLight = Theme.of(context).brightness == Brightness.light;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isLight
            ? const Color(0xFFFEE2E2)
            : const Color(0xFF450A0A).withValues(alpha: 0.9),
        border: Border(
          top: BorderSide(
            color: const Color(0xFFEF4444).withValues(alpha: 0.5),
          ),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Color(0xFFEF4444), size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _failedUploadError ?? 'Upload failed',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isLight ? const Color(0xFF991B1B) : Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (_failedUploadRetry != null)
            TextButton(
              onPressed: () {
                final retry = _failedUploadRetry;
                setState(() {
                  _failedUploadError = null;
                  _failedUploadRetry = null;
                });
                retry?.call();
              },
              child: const Text('Retry', style: TextStyle(fontSize: 12)),
            ),
          IconButton(
            icon: Icon(
              Icons.close,
              size: 16,
              color: isLight ? const Color(0xFF7F1D1D) : Colors.white70,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: () => setState(() {
              _failedUploadError = null;
              _failedUploadRetry = null;
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderBar() {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
    final sub = isLight ? const Color(0xFF475569) : Colors.white70;
    final muted = isLight ? const Color(0xFF64748B) : Colors.white54;
    final accent =
        _parseHexColor(_chatAccentColor) ?? Theme.of(context).primaryColor;

    return GlassContainer(
      borderRadius: 0,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          if (widget.onBack != null) ...[
            IconButton(
              icon: Icon(Icons.arrow_back, color: fg, size: 22),
              tooltip: 'Back to chats',
              padding: const EdgeInsets.only(right: 8),
              constraints: const BoxConstraints(),
              onPressed: widget.onBack,
            ),
          ],
          AvatarBadge(
            avatarUrl: _contactAvatar,
            name: _contactName,
            radius: 20,
            isGroup: widget.conversation.isGroup,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _isSearchingMessages
                ? TextField(
                    controller: _messageSearchController,
                    autofocus: true,
                    onChanged: (value) =>
                        setState(() => _messageSearchQuery = value),
                    style: TextStyle(color: fg, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'Search this conversation',
                      hintStyle: TextStyle(color: muted),
                      border: InputBorder.none,
                      isDense: true,
                      suffixIcon: IconButton(
                        tooltip: 'Close search',
                        icon: Icon(Icons.close, color: sub),
                        onPressed: () {
                          setState(() {
                            _isSearchingMessages = false;
                            _messageSearchQuery = '';
                            _messageSearchController.clear();
                          });
                        },
                      ),
                    ),
                  )
                : InkWell(
                    onTap: widget.conversation.isGroup
                        ? _openGroupInfoDialog
                        : null,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 2,
                        horizontal: 4,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  _contactName,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: fg,
                                  ),
                                ),
                              ),
                              if (widget.conversation.isGroup) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(
                                      0xFF8B5CF6,
                                    ).withOpacity(0.18),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'Group',
                                    style: TextStyle(
                                      color: Color(0xFF7C3AED),
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              const Icon(
                                Icons.shield_outlined,
                                size: 12,
                                color: Color(0xFF10B981),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  _typingUser != null
                                      ? '$_typingUser is typing...'
                                      : (widget.conversation.isGroup
                                            ? 'Tap to view group details & members'
                                            : 'Protected by Smart Safety Guardian'),
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: _typingUser != null
                                        ? const Color(0xFF10B981)
                                        : muted,
                                    fontSize: 11,
                                    fontWeight: _typingUser != null
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
          ),

          if (!_isSearchingMessages)
            IconButton(
              icon: Icon(Icons.search, color: sub),
              tooltip: 'Search messages',
              onPressed: () => setState(() => _isSearchingMessages = true),
            ),

          IconButton(
            icon: Icon(Icons.wallpaper_rounded, color: accent),
            tooltip: 'Chat Wallpaper & Colors',
            onPressed: _openChatWallpaperDialog,
          ),

          IconButton(
            icon: const Icon(Icons.folder_open_rounded, color: Color(0xFF06B6D4)),
            tooltip: 'Shared Files',
            onPressed: () => ConversationFilesSheet.show(
              context,
              conversationId: widget.conversation.id,
              isAdmin: widget.conversation.isAdmin(ApiService.currentUser.id),
            ),
          ),

          if (widget.conversation.isGroup)
            IconButton(
              icon: const Icon(Icons.group_outlined, color: Color(0xFF8B5CF6)),
              tooltip: 'Group Information & Members',
              onPressed: _openGroupInfoDialog,
            ),

          // Voice Call
          IconButton(
            icon: Icon(Icons.phone, color: sub),
            tooltip: 'Start Voice Call',
            onPressed: () => _startCall(false),
          ),

          // Video Call
          IconButton(
            icon: Icon(Icons.videocam, color: sub),
            tooltip: 'Start Video Call',
            onPressed: () => _startCall(true),
          ),

          // Delete Chat Action
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Color(0xFFEF4444)),
            tooltip: 'Delete Chat',
            onPressed: _confirmDeleteChat,
          ),
        ],
      ),
    );
  }

  void _confirmDeleteChat() {
    showDialog(
      context: context,
      builder: (ctx) {
        final isLight = Theme.of(ctx).brightness == Brightness.light;
        final bg = isLight ? Colors.white : const Color(0xFF0F172A);
        final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
        final sub = isLight ? const Color(0xFF475569) : Colors.white70;
        return AlertDialog(
          backgroundColor: bg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.delete_forever, color: Color(0xFFEF4444), size: 24),
              const SizedBox(width: 10),
              Text(
                'Delete Chat?',
                style: TextStyle(
                  color: fg,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          content: Text(
            'Are you sure you want to delete this chat with $_contactName? All messages and attachments will be permanently removed for you.',
            style: TextStyle(color: sub, fontSize: 13),
          ),
          actions: [
            TextButton(
              child: Text('Cancel', style: TextStyle(color: sub)),
              onPressed: () => Navigator.pop(ctx),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: const Icon(Icons.delete_forever, size: 16),
              label: const Text('Delete Chat'),
              onPressed: () async {
                Navigator.pop(ctx);
                final ok = await ApiService.deleteConversation(
                  widget.conversation.id,
                );
                if (ok) {
                  widget.onDeleteChat?.call();
                }
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildMessageList() {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
    final muted = isLight ? const Color(0xFF64748B) : Colors.white60;

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_messagesError != null && _messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                _messagesError!.contains('internet')
                    ? Icons.wifi_off_rounded
                    : Icons.dns_outlined,
                size: 40,
                color: _messagesError!.contains('internet')
                    ? const Color(0xFFEF4444)
                    : const Color(0xFFF59E0B),
              ),
              const SizedBox(height: 12),
              Text(
                _messagesError!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF06B6D4),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                ),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Try Again'),
                onPressed: _loadMessages,
              ),
            ],
          ),
        ),
      );
    }
    final displayList = _displayMessages;
    if (displayList.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _messageSearchQuery.isEmpty
                ? 'No messages yet. Start the conversation.'
                : 'No messages match “$_messageSearchQuery”.',
            textAlign: TextAlign.center,
            style: TextStyle(color: muted, fontSize: 14),
          ),
        ),
      );
    }

    final appearance = AppAppearancePreferences.current.value;
    final customAccent = _parseHexColor(_chatAccentColor);
    final customBgImage = _wallpaperType == 'CUSTOM_IMAGE'
        ? _resolveWallpaperImageUrl(_wallpaperValue)
        : null;
    final solidBgColor = _wallpaperType == 'SOLID_COLOR'
        ? _parseHexColor(_wallpaperValue)
        : null;

    BoxDecoration wallpaperDecoration;
    if (customBgImage != null && customBgImage.isNotEmpty) {
      wallpaperDecoration = BoxDecoration(
        image: DecorationImage(
          image: NetworkImage(customBgImage),
          fit: BoxFit.cover,
          colorFilter: ColorFilter.mode(
            (isLight ? Colors.white : Colors.black).withValues(alpha: 0.35),
            isLight ? BlendMode.lighten : BlendMode.darken,
          ),
        ),
      );
    } else if (solidBgColor != null) {
      wallpaperDecoration = BoxDecoration(color: solidBgColor);
    } else {
      final presetName = _wallpaperType == 'PRESET'
          ? _wallpaperValue
          : appearance.wallpaper.name;
      wallpaperDecoration = BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _presetWallpaperGradient(presetName, isLight),
        ),
      );
    }

    final showLoadOlder = _hasMoreMessages && _messageSearchQuery.isEmpty;
    return DecoratedBox(
      decoration: wallpaperDecoration,
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.symmetric(vertical: 14),
        itemCount: displayList.length + (showLoadOlder ? 1 : 0),
        itemBuilder: (context, index) {
          if (showLoadOlder && index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Center(
                child: _isLoadingOlder
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : TextButton.icon(
                        onPressed: _loadOlderMessages,
                        icon: const Icon(Icons.history, size: 16),
                        label: const Text('Load earlier messages'),
                      ),
              ),
            );
          }
          final msgIndex = showLoadOlder ? index - 1 : index;
          final msg = displayList[msgIndex];
          final isMe = msg.senderId == ApiService.currentUser.id;
          final msgKey = _messageKeys.putIfAbsent(msg.id, () => GlobalKey());
          return KeyedSubtree(
            key: msgKey,
            child: ChatFontScale(
              child: MessageBubble(
                key: ValueKey(msg.id),
                message: msg,
                replyToMessage: msg.replyToId == null
                    ? null
                    : _messages.cast<MessageModel?>().firstWhere(
                        (item) => item?.id == msg.replyToId,
                        orElse: () => null,
                      ),
                isMe: isMe,
                onReply: () => setState(() => _replyingToMessage = msg),
                isSelected:
                    _selectedMessage?.id == msg.id ||
                    _highlightedMessageId == msg.id,
                accentColor: customAccent,
                onJumpToReply: msg.replyToId != null
                    ? () => _jumpToMessage(msg.replyToId!)
                    : null,
                onSelect: () {
                  setState(() {
                    _selectedMessage = (_selectedMessage?.id == msg.id)
                        ? null
                        : msg;
                  });
                },
                canDeleteEveryone: widget.conversation.isAdmin(
                  ApiService.currentUser.id,
                ),
                onEdit: _startEditingMessage,
                onDeleteForMe: _deleteMessageForMe,
                onDeleteForEveryone: _deleteMessageForEveryone,
                onReact: _reactToMessage,
                onForward: _forwardMessage,
                onPin: _pinMessage,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildReplyPreviewBar() {
    final message = _replyingToMessage!;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final bg = isLight ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final sub = isLight ? const Color(0xFF475569) : Colors.white70;
    final muted = isLight ? const Color(0xFF64748B) : Colors.white60;
    final accent = _parseHexColor(_chatAccentColor) ?? const Color(0xFF06B6D4);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: bg,
        border: Border(
          left: BorderSide(color: accent, width: 3),
          top: BorderSide(
            color: (isLight ? Colors.black : Colors.white).withValues(alpha: 0.08),
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.reply, color: accent, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Replying to ${message.senderName}',
                  style: TextStyle(
                    color: accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  message.isDeleted
                      ? 'Deleted message'
                      : (message.content.isNotEmpty
                            ? message.content
                            : '[${message.type.name.toUpperCase()} Attachment]'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: sub, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Cancel reply',
            icon: Icon(Icons.close, color: muted, size: 18),
            onPressed: () => setState(() => _replyingToMessage = null),
          ),
        ],
      ),
    );
  }

  Widget _buildPendingImageBar() {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final bg = isLight ? const Color(0xFFF1F5F9) : const Color(0xFF131D2E);
    final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
    final muted = isLight ? const Color(0xFF64748B) : Colors.white54;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        border: Border(
          top: BorderSide(
            color: (isLight ? Colors.black : Colors.white).withValues(alpha: 0.08),
          ),
        ),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(
              _pendingImageBytes!,
              width: 48,
              height: 48,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _pendingImageName ?? 'Selected image',
                  style: TextStyle(
                    color: fg,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    if (_pendingImageSize != null)
                      Text(
                        '${(_pendingImageSize! / 1024).toStringAsFixed(1)} KB • ',
                        style: TextStyle(color: muted, fontSize: 11),
                      ),
                    const Text(
                      'Ready to send (Tap Send to upload)',
                      style: TextStyle(
                        color: Color(0xFF06B6D4),
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, color: muted, size: 20),
            tooltip: 'Discard image',
            onPressed: _discardPendingImage,
          ),
        ],
      ),
    );
  }

  Widget _buildPendingDocumentBar() {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final bg = isLight ? const Color(0xFFF1F5F9) : const Color(0xFF131D2E);
    final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
    final muted = isLight ? const Color(0xFF64748B) : Colors.white54;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        border: Border(
          top: BorderSide(color: const Color(0xFF8B5CF6).withOpacity(0.3)),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF8B5CF6).withOpacity(0.2),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.description,
              color: Color(0xFF8B5CF6),
              size: 26,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _pendingDocumentName ?? 'Selected Document',
                  style: TextStyle(
                    color: fg,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    if (_pendingDocumentSize != null)
                      Text(
                        '${(_pendingDocumentSize! / 1024).toStringAsFixed(1)} KB • ',
                        style: TextStyle(color: muted, fontSize: 11),
                      ),
                    const Text(
                      'Document attached (Tap Send to upload)',
                      style: TextStyle(
                        color: Color(0xFF8B5CF6),
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, color: muted, size: 20),
            tooltip: 'Discard document',
            onPressed: _discardPendingDocument,
          ),
        ],
      ),
    );
  }

  Widget _buildPendingVoiceBar() {
    final audio = _pendingVoiceAudio!;
    final posSec = _previewPosition.inSeconds;
    final posStr =
        '${(posSec ~/ 60).toString().padLeft(2, '0')}:${(posSec % 60).toString().padLeft(2, '0')}';
    final isLight = Theme.of(context).brightness == Brightness.light;
    final bg = isLight ? const Color(0xFFF1F5F9) : const Color(0xFF131D2E);
    final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
    final sub = isLight ? const Color(0xFF475569) : Colors.white70;
    final muted = isLight ? const Color(0xFF64748B) : Colors.white54;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        border: Border(
          top: BorderSide(
            color: const Color(0xFF10B981).withValues(alpha: 0.3),
          ),
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 19,
            backgroundColor: const Color(0xFF10B981).withValues(alpha: 0.2),
            child: IconButton(
              padding: EdgeInsets.zero,
              icon: Icon(
                _isPreviewPlaying ? Icons.pause : Icons.play_arrow,
                color: const Color(0xFF10B981),
                size: 22,
              ),
              tooltip: _isPreviewPlaying
                  ? 'Pause preview'
                  : 'Listen to preview',
              onPressed: _togglePreviewPlay,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      'Voice Note Recorded',
                      style: TextStyle(
                        color: fg,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        audio.formattedSize,
                        style: const TextStyle(
                          color: Color(0xFF10B981),
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Text(
                      _isPreviewPlaying
                          ? '$posStr / ${audio.formattedDuration}'
                          : 'Duration: ${audio.formattedDuration}',
                      style: TextStyle(color: sub, fontSize: 11),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '• Tap Send to send this voice message',
                      style: TextStyle(color: muted, fontSize: 11),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, color: muted, size: 20),
            tooltip: 'Discard voice note',
            onPressed: _discardPendingVoice,
          ),
        ],
      ),
    );
  }

  Widget _buildEditingMessageBar() {
    if (_editingMessage == null) return const SizedBox.shrink();
    final isLight = Theme.of(context).brightness == Brightness.light;
    final bg = isLight ? const Color(0xFFF1F5F9) : const Color(0xFF131D2E);
    final sub = isLight ? const Color(0xFF475569) : Colors.white70;
    final muted = isLight ? const Color(0xFF64748B) : Colors.white54;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        border: Border(
          top: BorderSide(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.4),
          ),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.edit, color: Color(0xFFF59E0B), size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Text(
                      'Editing Message',
                      style: TextStyle(
                        color: Color(0xFFF59E0B),
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '(Within 5-min limit)',
                      style: TextStyle(color: muted, fontSize: 10),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  _editingMessage!.content,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: sub, fontSize: 11),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, color: muted, size: 18),
            tooltip: 'Cancel Edit',
            onPressed: _cancelEditingMessage,
          ),
        ],
      ),
    );
  }

  Widget _buildActiveRecordingBar() {
    final m = (_recordingSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (_recordingSeconds % 60).toString().padLeft(2, '0');
    final timerText = '$m:$s';

    return GlassContainer(
      borderRadius: 0,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          // Red Pulsing REC Indicator
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFFEF4444).withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFFEF4444).withValues(alpha: 0.5),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: Color(0xFFEF4444),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                const Text(
                  'REC',
                  style: TextStyle(
                    color: Color(0xFFEF4444),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),

          // Live Timer
          Text(
            timerText,
            style: TextStyle(
              color: Theme.of(context).brightness == Brightness.light
                  ? const Color(0xFF0F172A)
                  : Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(width: 14),

          // Animated Audio Visualizer wave bars
          Expanded(
            child: SizedBox(
              height: 24,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(16, (i) {
                  final height = ((i + _recordingSeconds) % 5 + 1) * 3.8 + 4;
                  return Container(
                    width: 3,
                    height: height,
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  );
                }),
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Discard Button
          IconButton(
            icon: const Icon(
              Icons.delete_outline,
              color: Color(0xFFEF4444),
              size: 22,
            ),
            tooltip: 'Discard recording',
            onPressed: _cancelVoiceRecording,
          ),

          // Stop & Review Button
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            icon: const Icon(Icons.stop, size: 18),
            label: const Text(
              'Stop & Review',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
            onPressed: _stopVoiceRecording,
          ),
        ],
      ),
    );
  }

  Widget _buildComposerBar() {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
    final sub = isLight ? const Color(0xFF475569) : Colors.white70;
    final menuBg = isLight ? Colors.white : const Color(0xFF1E293B);
    final sendAccent =
        _parseHexColor(_chatAccentColor) ?? Theme.of(context).primaryColor;

    return GlassContainer(
      borderRadius: 0,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          // Camera Photo Capture Button
          IconButton(
            icon: const Icon(
              Icons.photo_camera_outlined,
              color: Color(0xFF06B6D4),
            ),
            tooltip: 'Capture Photo with Camera',
            onPressed: _capturePhotoWithCamera,
          ),

          // Device Image Picker Button (No auto-upload)
          IconButton(
            icon: const Icon(Icons.image_outlined, color: Color(0xFF38BDF8)),
            tooltip: 'Choose Image from Gallery',
            onPressed: _pickImageFromDevice,
          ),

          // Real Microphone Voice Recording Button
          IconButton(
            icon: const Icon(Icons.mic, color: Color(0xFF10B981)),
            tooltip: 'Record Voice Note (Browser MediaRecorder)',
            onPressed: _startVoiceRecording,
          ),

          // Attach Options Menu (Real files, documents, audio, video, batch)
          PopupMenuButton<String>(
            icon: Icon(Icons.attach_file, color: sub),
            tooltip: 'Attach Media from Device',
            color: menuBg,
            onSelected: (val) {
              if (val == 'CAPTURE_CAMERA') _capturePhotoWithCamera();
              if (val == 'PICK_DOC') _pickDocumentFromDevice();
              if (val == 'PICK_MULTI') _pickMultipleFilesFromDevice();
              if (val == 'PICK_IMAGE') _pickImageFromDevice();
              if (val == 'PICK_VIDEO') _pickVideoFromDevice();
              if (val == 'PICK_AUDIO') _pickAudioFileFromDevice();
            },
            itemBuilder: (ctx) => [
              PopupMenuItem(
                value: 'CAPTURE_CAMERA',
                child: Row(
                  children: [
                    const Icon(
                      Icons.photo_camera,
                      color: Color(0xFF06B6D4),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Capture with Camera',
                      style: TextStyle(color: fg),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'PICK_DOC',
                child: Row(
                  children: [
                    const Icon(Icons.description, color: Color(0xFF8B5CF6), size: 18),
                    const SizedBox(width: 8),
                    Text(
                      'Attach Document / File',
                      style: TextStyle(color: fg),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'PICK_MULTI',
                child: Row(
                  children: [
                    const Icon(
                      Icons.folder_copy_outlined,
                      color: Color(0xFFF59E0B),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Attach Multiple Files',
                      style: TextStyle(color: fg),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'PICK_IMAGE',
                child: Row(
                  children: [
                    const Icon(
                      Icons.photo_library,
                      color: Color(0xFF38BDF8),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Choose Image from Gallery',
                      style: TextStyle(color: fg),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'PICK_VIDEO',
                child: Row(
                  children: [
                    const Icon(
                      Icons.video_file_outlined,
                      color: Color(0xFFEC4899),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Attach Video',
                      style: TextStyle(color: fg),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'PICK_AUDIO',
                child: Row(
                  children: [
                    const Icon(Icons.audio_file, color: Color(0xFF10B981), size: 18),
                    const SizedBox(width: 8),
                    Text(
                      'Attach Audio File',
                      style: TextStyle(color: fg),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Text Field
          Expanded(
            child: TextField(
              controller: _textController,
              style: TextStyle(color: fg, fontSize: 14),
              decoration: InputDecoration(
                hintText: _pendingVoiceAudio != null
                    ? 'Add an optional note with this voice message...'
                    : (_pendingImageBytes != null
                          ? 'Add a caption for this image...'
                          : (_pendingDocumentBytes != null
                                ? 'Add a caption for this document...'
                                : 'Type a message...')),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
              ),
              onSubmitted: (_) => _handleSend(),
            ),
          ),
          const SizedBox(width: 8),

          // Send Button
          CircleAvatar(
            radius: 20,
            backgroundColor: sendAccent,
            child: (_isUploading || _isSendingVoice)
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : IconButton(
                    icon: const Icon(Icons.send, color: Colors.white, size: 18),
                    onPressed: _handleSend,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedMessageInfoBanner(MessageModel msg) {
    final isMe = msg.senderId == ApiService.currentUser.id;
    final effectiveAvatarUrl =
        msg.senderAvatarUrl ?? (isMe ? ApiService.currentUser.avatarUrl : null);
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final bg = isLight ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
    final sub = isLight ? const Color(0xFF475569) : Colors.white70;
    final muted = isLight ? const Color(0xFF64748B) : Colors.white54;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        border: Border(
          top: BorderSide(
            color: const Color(0xFF06B6D4).withValues(alpha: 0.5),
            width: 1.5,
          ),
          bottom: BorderSide(
            color: (isLight ? Colors.black : Colors.white).withValues(alpha: 0.08),
          ),
        ),
      ),
      child: Row(
        children: [
          // Sender Profile Photo
          GestureDetector(
            onTap: () => _showSenderProfileModal(msg),
            child: CircleAvatar(
              radius: 18,
              backgroundColor: theme.primaryColor.withValues(alpha: 0.25),
              backgroundImage:
                  (effectiveAvatarUrl != null && effectiveAvatarUrl.isNotEmpty)
                  ? NetworkImage(effectiveAvatarUrl)
                  : null,
              child: (effectiveAvatarUrl == null || effectiveAvatarUrl.isEmpty)
                  ? Text(
                      msg.senderName.isNotEmpty
                          ? msg.senderName[0].toUpperCase()
                          : '?',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: theme.primaryColor,
                        fontSize: 14,
                      ),
                    )
                  : null,
            ),
          ),
          const SizedBox(width: 12),
          // Sender Name and Message Snippet
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      isMe ? 'You (${msg.senderName})' : msg.senderName,
                      style: TextStyle(
                        color: fg,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF06B6D4).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        DateFormat.jm().format(msg.createdAt),
                        style: const TextStyle(
                          color: Color(0xFF0284C7),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  msg.content,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: sub, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // View Profile Button
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF06B6D4),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            ),
            icon: const Icon(Icons.account_circle_outlined, size: 16),
            label: const Text('Sender Info', style: TextStyle(fontSize: 11)),
            onPressed: () => _showSenderProfileModal(msg),
          ),
          // Deselect Action
          IconButton(
            icon: Icon(Icons.close, size: 18, color: muted),
            tooltip: 'Deselect Message',
            onPressed: () => setState(() => _selectedMessage = null),
          ),
        ],
      ),
    );
  }

  void _showSenderProfileModal(MessageModel msg) {
    final isMe = msg.senderId == ApiService.currentUser.id;
    final effectiveAvatarUrl =
        msg.senderAvatarUrl ?? (isMe ? ApiService.currentUser.avatarUrl : null);
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final bg = isLight ? Colors.white : const Color(0xFF0F172A);
    final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
    final sub = isLight ? const Color(0xFF475569) : Colors.white70;
    final muted = isLight ? const Color(0xFF64748B) : Colors.white38;
    final boxBg = isLight
        ? const Color(0xFFF8FAFC)
        : Colors.white.withValues(alpha: 0.05);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        contentPadding: const EdgeInsets.all(24),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 46,
              backgroundColor: theme.primaryColor.withValues(alpha: 0.25),
              backgroundImage:
                  (effectiveAvatarUrl != null && effectiveAvatarUrl.isNotEmpty)
                  ? NetworkImage(effectiveAvatarUrl)
                  : null,
              child: (effectiveAvatarUrl == null || effectiveAvatarUrl.isEmpty)
                  ? Text(
                      msg.senderName.isNotEmpty
                          ? msg.senderName[0].toUpperCase()
                          : '?',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: theme.primaryColor,
                        fontSize: 36,
                      ),
                    )
                  : null,
            ),
            const SizedBox(height: 16),
            Text(
              isMe ? '${msg.senderName} (You)' : msg.senderName,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: fg,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFF10B981).withValues(alpha: 0.4),
                ),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.verified, color: Color(0xFF10B981), size: 14),
                  SizedBox(width: 4),
                  Text(
                    'Active User Profile',
                    style: TextStyle(
                      color: Color(0xFF10B981),
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: boxBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sender Account ID',
                    style: TextStyle(color: muted, fontSize: 11),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    msg.senderId,
                    style: TextStyle(
                      color: sub,
                      fontSize: 12,
                      fontFamily: 'monospace',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Selected Message',
                    style: TextStyle(color: muted, fontSize: 11),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    msg.content,
                    style: TextStyle(color: fg, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Timestamp: ${DateFormat.yMMMd().add_jm().format(msg.createdAt)} • ${msg.deliveryStatus}',
                    style: TextStyle(color: muted, fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF06B6D4),
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupInfoDialog extends StatefulWidget {
  final ConversationModel conversation;
  final VoidCallback onGroupUpdated;
  final VoidCallback? onLeftGroup;

  const _GroupInfoDialog({
    required this.conversation,
    required this.onGroupUpdated,
    this.onLeftGroup,
  });

  @override
  State<_GroupInfoDialog> createState() => _GroupInfoDialogState();
}

class _GroupInfoDialogState extends State<_GroupInfoDialog> {
  List<GroupMemberModel> _members = [];
  bool _isLoading = true;
  bool _showAddMember = false;
  final TextEditingController _searchController = TextEditingController();
  List<UserModel> _searchResults = [];
  bool _isSearching = false;
  String? _statusMessage;
  bool _isStatusError = false;
  String? _currentAvatarUrl;

  @override
  void initState() {
    super.initState();
    _currentAvatarUrl = widget.conversation.avatarUrl;
    _loadMembers();
  }

  void _customizeGroupIcon() async {
    final chosen = await GroupIconPickerModal.show(
      context,
      currentIcon:
          _currentAvatarUrl ??
          widget.conversation.avatarUrl ??
          GroupIconHelper.defaultIconPreference,
      title: 'Change Group Icon',
    );
    if (chosen != null && chosen.isNotEmpty && mounted) {
      final oldIcon = _currentAvatarUrl;
      setState(() => _currentAvatarUrl = chosen);
      try {
        await ApiService.updateGroupInfo(
          widget.conversation.id,
          avatarUrl: chosen,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Row(
                children: [
                  Icon(Icons.check_circle, color: Colors.white, size: 18),
                  SizedBox(width: 8),
                  Text('Group icon updated successfully!'),
                ],
              ),
              backgroundColor: Color(0xFF10B981),
              duration: Duration(seconds: 2),
            ),
          );
          widget.onGroupUpdated();
        }
      } catch (e) {
        if (mounted) {
          setState(() => _currentAvatarUrl = oldIcon);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to update group icon: $e'),
              backgroundColor: const Color(0xFFEF4444),
            ),
          );
        }
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadMembers() async {
    setState(() => _isLoading = true);
    final list = await ApiService.getGroupMembers(widget.conversation.id);
    if (mounted) {
      setState(() {
        _members = list;
        _isLoading = false;
      });
    }
  }

  void _onSearchChanged(String query) async {
    final q = query.trim().replaceAll('@', '');
    if (q.isEmpty) {
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
      return;
    }

    setState(() => _isSearching = true);
    final results = await ApiService.searchUsers(q);
    if (mounted) {
      // Filter out users who are already in the group
      final existingIds = _members.map((m) => m.userId).toSet();
      setState(() {
        _searchResults = results
            .where((u) => !existingIds.contains(u.id))
            .toList();
        _isSearching = false;
      });
    }
  }

  Future<void> _addMember(UserModel user) async {
    setState(() {
      _statusMessage = null;
    });
    try {
      final success = await ApiService.addGroupMember(
        widget.conversation.id,
        user.id,
      );
      if (success) {
        setState(() {
          _statusMessage = 'Added @${user.username} to the group';
          _isStatusError = false;
          _searchResults.removeWhere((u) => u.id == user.id);
        });
        await _loadMembers();
        widget.onGroupUpdated();
      } else {
        setState(() {
          _statusMessage = 'Failed to add user';
          _isStatusError = true;
        });
      }
    } catch (e) {
      setState(() {
        _statusMessage = 'Error: $e';
        _isStatusError = true;
      });
    }
  }

  void _confirmRemoveMember(GroupMemberModel member) {
    showDialog(
      context: context,
      builder: (ctx) {
        final isLight = Theme.of(ctx).brightness == Brightness.light;
        final bg = isLight ? Colors.white : const Color(0xFF131D2E);
        final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
        final sub = isLight ? const Color(0xFF475569) : Colors.white70;
        return AlertDialog(
          backgroundColor: bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(Icons.person_remove, color: Color(0xFFEF4444), size: 20),
              const SizedBox(width: 8),
              Text(
                'Remove Member?',
                style: TextStyle(
                  color: fg,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          content: Text(
            'Are you sure you want to remove ${member.displayName} (@${member.username}) from this group?',
            style: TextStyle(color: sub, fontSize: 13),
          ),
          actions: [
            TextButton(
              child: Text('Cancel', style: TextStyle(color: sub)),
              onPressed: () => Navigator.pop(ctx),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
              ),
              child: const Text('Remove'),
              onPressed: () async {
                Navigator.pop(ctx);
                final ok = await ApiService.removeGroupMember(
                  widget.conversation.id,
                  member.userId,
                );
                if (ok) {
                  _loadMembers();
                  widget.onGroupUpdated();
                }
              },
            ),
          ],
        );
      },
    );
  }

  void _confirmLeaveGroup() {
    showDialog(
      context: context,
      builder: (ctx) {
        final isLight = Theme.of(ctx).brightness == Brightness.light;
        final bg = isLight ? Colors.white : const Color(0xFF131D2E);
        final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
        final sub = isLight ? const Color(0xFF475569) : Colors.white70;
        return AlertDialog(
          backgroundColor: bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(Icons.exit_to_app, color: Color(0xFFEF4444), size: 20),
              const SizedBox(width: 8),
              Text(
                'Leave Group?',
                style: TextStyle(
                  color: fg,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          content: Text(
            'Are you sure you want to leave this group? You will no longer receive messages.',
            style: TextStyle(color: sub, fontSize: 13),
          ),
          actions: [
            TextButton(
              child: Text('Cancel', style: TextStyle(color: sub)),
              onPressed: () => Navigator.pop(ctx),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
              ),
              child: const Text('Leave Group'),
              onPressed: () async {
                Navigator.pop(ctx);
                final ok = await ApiService.leaveGroup(widget.conversation.id);
                if (ok && mounted) {
                  Navigator.pop(context); // Close info modal
                  widget.onGroupUpdated();
                  widget.onLeftGroup?.call();
                }
              },
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = ApiService.currentUser;
    final isMeAdmin =
        widget.conversation.isAdmin(me.id) ||
        (widget.conversation.groupAdminIds.isEmpty &&
            widget.conversation.participant1Id == me.id);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final bg = isLight ? Colors.white : const Color(0xFF0F172A);
    final fg = isLight ? const Color(0xFF0F172A) : Colors.white;
    final muted = isLight ? const Color(0xFF64748B) : Colors.white54;
    final cardBg = isLight
        ? const Color(0xFFF8FAFC)
        : const Color(0xFF1E293B);
    final rowBg = isLight
        ? const Color(0xFFF1F5F9)
        : Colors.white.withOpacity(0.03);
    final divColor = isLight ? Colors.black12 : Colors.white12;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Container(
        width: 480,
        constraints: const BoxConstraints(maxHeight: 650),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: const Color(0xFF8B5CF6).withOpacity(0.3),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isLight ? 0.14 : 0.5),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 16, 12),
              child: Row(
                children: [
                  InkWell(
                    onTap: isMeAdmin ? _customizeGroupIcon : null,
                    borderRadius: BorderRadius.circular(28),
                    child: Stack(
                      children: [
                        AvatarBadge(
                          avatarUrl: _currentAvatarUrl,
                          name: widget.conversation.title,
                          radius: 28,
                          isGroup: true,
                        ),
                        if (isMeAdmin)
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: const Color(0xFF06B6D4),
                                shape: BoxShape.circle,
                                border: Border.all(color: bg, width: 1.5),
                              ),
                              child: const Icon(
                                Icons.camera_alt,
                                color: Colors.white,
                                size: 12,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.conversation.title,
                          style: TextStyle(
                            color: fg,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          widget.conversation.description?.isNotEmpty == true
                              ? widget.conversation.description!
                              : 'Group Chat • ${_members.length} member${_members.length == 1 ? '' : 's'}',
                          style: TextStyle(color: muted, fontSize: 12),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (isMeAdmin)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: InkWell(
                              onTap: _customizeGroupIcon,
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.palette_outlined,
                                    size: 13,
                                    color: Color(0xFF06B6D4),
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Change Group Icon',
                                    style: TextStyle(
                                      color: Color(0xFF06B6D4),
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),

                  IconButton(
                    icon: Icon(Icons.close, color: muted, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            Divider(color: divColor, height: 1),

            // Status notification bar
            if (_statusMessage != null)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                color: _isStatusError
                    ? const Color(0xFFEF4444).withOpacity(0.15)
                    : const Color(0xFF10B981).withOpacity(0.15),
                child: Row(
                  children: [
                    Icon(
                      _isStatusError
                          ? Icons.error_outline
                          : Icons.check_circle_outline,
                      color: _isStatusError
                          ? const Color(0xFFEF4444)
                          : const Color(0xFF10B981),
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _statusMessage!,
                        style: TextStyle(
                          color: _isStatusError
                              ? const Color(0xFFEF4444)
                              : const Color(0xFF10B981),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Members Header & Action
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
              child: Row(
                children: [
                  Text(
                    'Members (${_members.length})',
                    style: TextStyle(
                      color: fg,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Spacer(),
                  if (isMeAdmin)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF8B5CF6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                      ),
                      icon: Icon(
                        _showAddMember ? Icons.close : Icons.person_add,
                        size: 16,
                      ),
                      label: Text(
                        _showAddMember ? 'Cancel' : 'Add Member',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onPressed: () {
                        setState(() {
                          _showAddMember = !_showAddMember;
                          if (!_showAddMember) {
                            _searchController.clear();
                            _searchResults = [];
                            _statusMessage = null;
                          }
                        });
                      },
                    ),
                ],
              ),
            ),

            // Add Member Panel
            if (_showAddMember)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFF8B5CF6).withOpacity(0.4),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _searchController,
                      style: TextStyle(color: fg, fontSize: 13),
                      decoration: InputDecoration(
                        hintText: 'Search username or name to add...',
                        hintStyle: TextStyle(color: muted, fontSize: 12),
                        prefixIcon: const Icon(
                          Icons.search,
                          color: Color(0xFF8B5CF6),
                          size: 18,
                        ),
                        suffixIcon: _isSearching
                            ? const Padding(
                                padding: EdgeInsets.all(10),
                                child: SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : null,
                        filled: true,
                        fillColor: bg,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onChanged: _onSearchChanged,
                    ),
                    if (_searchResults.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 140),
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: _searchResults.length,
                          itemBuilder: (ctx, idx) {
                            final user = _searchResults[idx];
                            return ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              leading: AvatarBadge(
                                avatarUrl: user.avatarUrl,
                                name: user.displayName,
                                radius: 14,
                              ),
                              title: Text(
                                user.displayName,
                                style: TextStyle(
                                  color: fg,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                '@${user.username}',
                                style: TextStyle(
                                  color: muted,
                                  fontSize: 11,
                                ),
                              ),
                              trailing: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF8B5CF6),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Text(
                                  'Add',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                onPressed: () => _addMember(user),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),

            // Members List
            Flexible(
              child: _isLoading
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  : _members.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No members found',
                          style: TextStyle(color: muted),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      itemCount: _members.length,
                      itemBuilder: (ctx, idx) {
                        final m = _members[idx];
                        final isThisAdmin =
                            m.isAdmin || widget.conversation.isAdmin(m.userId);
                        final isMe = m.userId == me.id;

                        return Container(
                          margin: const EdgeInsets.symmetric(vertical: 3),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: rowBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              AvatarBadge(
                                avatarUrl: m.avatarUrl,
                                name: m.displayName,
                                radius: 18,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            isMe
                                                ? '${m.displayName} (You)'
                                                : m.displayName,
                                            style: TextStyle(
                                              color: fg,
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (isThisAdmin) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 1.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(
                                                0xFF8B5CF6,
                                              ).withOpacity(0.25),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                              border: Border.all(
                                                color: const Color(
                                                  0xFF8B5CF6,
                                                ).withOpacity(0.6),
                                                width: 0.8,
                                              ),
                                            ),
                                            child: const Text(
                                              'ADMIN',
                                              style: TextStyle(
                                                color: Color(0xFF8B5CF6),
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '@${m.username}',
                                      style: TextStyle(
                                        color: muted,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              // Admin role toggle + Remove Member Actions
                              if (isMeAdmin && !isMe) ...[
                                IconButton(
                                  icon: Icon(
                                    isThisAdmin
                                        ? Icons.admin_panel_settings
                                        : Icons.admin_panel_settings_outlined,
                                    color: isThisAdmin
                                        ? const Color(0xFFF59E0B)
                                        : const Color(0xFF38BDF8),
                                    size: 18,
                                  ),
                                  tooltip: isThisAdmin
                                      ? 'Demote Admin'
                                      : 'Make Admin',
                                  onPressed: () async {
                                    final ok =
                                        await ApiService.updateGroupMemberRole(
                                      widget.conversation.id,
                                      m.userId,
                                      isAdmin: !isThisAdmin,
                                    );
                                    if (ok) {
                                      _loadMembers();
                                      widget.onGroupUpdated();
                                    }
                                  },
                                ),
                                if (!isThisAdmin)
                                  IconButton(
                                    icon: const Icon(
                                      Icons.person_remove_outlined,
                                      color: Color(0xFFEF4444),
                                      size: 18,
                                    ),
                                    tooltip: 'Remove from Group',
                                    onPressed: () => _confirmRemoveMember(m),
                                  ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
            ),

            Divider(color: divColor, height: 1),

            // Footer Actions
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFEF4444),
                    ),
                    icon: const Icon(Icons.exit_to_app, size: 18),
                    label: const Text(
                      'Leave Group',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: _confirmLeaveGroup,
                  ),
                  const Spacer(),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF8B5CF6),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
