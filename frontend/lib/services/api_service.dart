import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';
import 'app_branding/app_branding.dart';
import 'call_signaling_service.dart';
import 'file_service.dart';
import 'group_icon_helper.dart';
import 'network_service.dart';
import 'offline_sync_service.dart';
import 'realtime_service.dart';

class ApiService {
  // Override at build/run time with --dart-define=API_BASE_URL=<backend-url>.
  static String baseUrl = const String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://whisper-7a0e.onrender.com/api',
  );

  static const _uuid = Uuid();

  // Preference Storage Keys
  static const String _keyUser = 'saved_auth_user_json';
  static const String _keyToken = 'saved_auth_jwt_token';
  static const String _keySavedUsername = 'saved_auth_username';
  static const String _keyLegacySavedPassword = 'saved_auth_password';
  static const String _keyRememberMe = 'saved_auth_remember_me';
  static const String _keySoftwareName = 'custom_software_name';
  static const String _keyCustomLogo = 'custom_software_logo_data';
  static const String _keyAppIcon = 'custom_app_icon_preference';

  // Default branding applied when not logged in or after logout
  static const String defaultSoftwareName = 'Whisper';
  static const String defaultAppIcon = 'whisper';

  static final ValueNotifier<String> softwareNameNotifier =
      ValueNotifier<String>(defaultSoftwareName);
  static String get softwareName => softwareNameNotifier.value;

  static final ValueNotifier<String?> customLogoDataNotifier =
      ValueNotifier<String?>(null);
  static String? get customLogoData => customLogoDataNotifier.value;

  static final ValueNotifier<UserModel?> currentUserNotifier =
      ValueNotifier<UserModel?>(null);

  static final ValueNotifier<bool> isAuthInitializingNotifier =
      ValueNotifier<bool>(true);
  static bool get isAuthInitializing => isAuthInitializingNotifier.value;

  static String? _authToken;
  static String? get authToken => _authToken;

  static Map<String, String> get authHeaders {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Cache-Control': 'no-cache, no-store, must-revalidate',
      'Pragma': 'no-cache',
    };
    if (_authToken != null && _authToken!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $_authToken';
    }
    return headers;
  }

  static final ValueNotifier<String> currentAppIconNotifier =
      ValueNotifier<String>(defaultAppIcon);
  static String get currentAppIcon => currentAppIconNotifier.value;

  static ValueNotifier<String> get currentGroupIconNotifier =>
      GroupIconHelper.persistentGroupIconNotifier;
  static String get currentGroupIcon => GroupIconHelper.currentGroupIcon;
  static Future<void> setPersistentGroupIcon(String iconValue) async =>
      GroupIconHelper.savePersistentGroupIcon(iconValue);

  static UserModel get currentUser =>
      currentUserNotifier.value ??
      UserModel(id: 'u_default', username: 'guest', displayName: 'Guest User');
  static set currentUser(UserModel user) {
    currentUserNotifier.value = user;
    softwareNameNotifier.value = defaultSoftwareName;
    customLogoDataNotifier.value = null;
    currentAppIconNotifier.value = defaultAppIcon;

    if (!AppTheme.hasStoredPreference && user.themePreference.isNotEmpty) {
      AppTheme.currentThemeNotifier.value = AppTheme.fromString(
        user.themePreference,
      );
    }

    syncBrandingToPlatform();
  }

  static Future<void> resetBrandingToDefault() async {
    softwareNameNotifier.value = defaultSoftwareName;
    customLogoDataNotifier.value = null;
    currentAppIconNotifier.value = defaultAppIcon;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyLegacySavedPassword);
      await prefs.remove(_keySoftwareName);
      await prefs.remove(_keyCustomLogo);
      await prefs.remove(_keyAppIcon);
    } catch (_) {}
    syncBrandingToPlatform();
  }

  static final List<ConversationModel> _localConversations = [];
  static final Map<String, List<MessageModel>> _localMessages = {};
  static final Map<String, UserModel> userCache = {};

  // ==========================================
  // BRANDING & SESSION INITIALIZATION
  // ==========================================

  static void syncBrandingToPlatform() {
    try {
      final iconUrl =
          customLogoData ??
          AppIconHelper.getPresetSvgFaviconDataUri(currentAppIcon);
      AppBrandingPlatform.updateWebBranding(
        title: softwareName,
        iconDataUrl: iconUrl,
      );
      AppBrandingPlatform.updateAndroidLauncherBranding(
        iconKey: currentAppIcon,
        title: softwareName,
      );
    } catch (e) {
      debugPrint('Error syncing branding to platform: $e');
    }
  }

  static Future<void> fetchCloudBranding() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/system/branding'))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(res.body);
        final prefs = await SharedPreferences.getInstance();

        if (data['themePreference'] != null &&
            (data['themePreference'] as String).isNotEmpty) {
          final themeStr = data['themePreference'] as String;
          final mode = AppTheme.fromString(themeStr);
          AppTheme.currentThemeNotifier.value = mode;
          await prefs.setString('theme_preference', mode.name);
        }

        syncBrandingToPlatform();
      }
    } catch (e) {
      debugPrint('Cloud branding fetch notice: $e');
    }
  }

  static Future<bool> initSession() async {
    try {
      AppTheme.onThemeChanged = (mode) {
        if (currentUserNotifier.value != null) {
          updateProfile(themePreference: mode.name);
        }
      };

      NetworkService.initialize(baseUrl: baseUrl);
      OfflineSyncService.initialize(
        onSyncOperation: _processOutboxOperation,
      );

      await GroupIconHelper.initPersistentGroupIcon();

      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyLegacySavedPassword);
      await prefs.remove(_keySoftwareName);
      await prefs.remove(_keyCustomLogo);
      await prefs.remove(_keyAppIcon);
      softwareNameNotifier.value = defaultSoftwareName;
      customLogoDataNotifier.value = null;
      currentAppIconNotifier.value = defaultAppIcon;

      syncBrandingToPlatform();

      final savedToken = prefs.getString(_keyToken);
      if (savedToken != null && savedToken.isNotEmpty) {
        _authToken = savedToken;
      }

      final userJson = prefs.getString(_keyUser);
      if (userJson != null && userJson.isNotEmpty) {
        final Map<String, dynamic> data = jsonDecode(userJson);
        final user = UserModel.fromJson(data);
        currentUser = user;
        userCache[user.id] = user;

        // Pre-warm offline caches immediately for zero-lag startup
        final cachedConvs = await OfflineSyncService.loadConversationsCache(
          user.id,
        );
        if (cachedConvs.isNotEmpty) {
          _localConversations
            ..clear()
            ..addAll(cachedConvs);
        }

        if (_authToken != null && _authToken!.isNotEmpty) {
          RealtimeService().connect(user.id);
          fetchAccount().catchError((_) => user);
        }
        return true;
      }
    } catch (e) {
      debugPrint('Error restoring saved session: $e');
    } finally {
      isAuthInitializingNotifier.value = false;
    }
    return false;
  }

  static Future<bool> _processOutboxOperation(OutboxOperation op) async {
    if (_authToken == null || _authToken!.isEmpty) return false;
    if (op.kind == 'SEND_MESSAGE') {
      try {
        final res = await http
            .post(
              Uri.parse(
                '$baseUrl/chat/conversations/${op.conversationId}/messages',
              ),
              headers: authHeaders,
              body: jsonEncode(op.payload),
            )
            .timeout(const Duration(seconds: 8));
        if (res.statusCode == 200 || res.statusCode == 201) {
          final serverMsg = MessageModel.fromJson(jsonDecode(res.body));
          final list = _localMessages[op.conversationId] ?? [];
          list.removeWhere(
            (m) =>
                m.id == serverMsg.id ||
                (m.clientRequestId != null &&
                    m.clientRequestId == serverMsg.clientRequestId),
          );
          list.add(serverMsg);
          list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
          _localMessages[op.conversationId] = list;
          await OfflineSyncService.saveMessagesCache(
            op.userId,
            op.conversationId,
            list,
          );
          return true;
        }
        if (res.statusCode >= 400 && res.statusCode < 500 && res.statusCode != 401) {
          return true; // Do not infinitely retry permanent client errors
        }
      } catch (_) {}
    }
    return false;
  }

  static Future<bool> refreshToken() async {
    if (_authToken == null || _authToken!.isEmpty) return false;
    try {
      final res = await http
          .post(Uri.parse('$baseUrl/auth/refresh'), headers: authHeaders)
          .timeout(const Duration(seconds: 20));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final newToken = data['token']?.toString();
        if (newToken != null && newToken.isNotEmpty) {
          _authToken = newToken;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_keyToken, newToken);
          return true;
        }
      }
    } catch (e) {
      debugPrint('Error refreshing token: $e');
    }
    return false;
  }

  static Future<UserModel?> fetchAccount() async {
    if (_authToken == null || _authToken!.isEmpty) return null;
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/auth/account'), headers: authHeaders)
          .timeout(const Duration(seconds: 20));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final user = UserModel.fromJson(data['user'] ?? data);
        currentUser = user;
        userCache[user.id] = user;

        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_keyUser, jsonEncode(user.toJson()));
        return user;
      } else if (res.statusCode == 401) {
        final refreshed = await refreshToken();
        if (refreshed) {
          final retryRes = await http
              .get(Uri.parse('$baseUrl/auth/account'), headers: authHeaders)
              .timeout(const Duration(seconds: 20));

          if (retryRes.statusCode == 200) {
            final data = jsonDecode(retryRes.body);
            final user = UserModel.fromJson(data['user'] ?? data);
            currentUser = user;
            userCache[user.id] = user;

            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(_keyUser, jsonEncode(user.toJson()));
            return user;
          }
        }
        await logout();
        return null;
      }
    } catch (e) {
      debugPrint('Notice on fetching account via JWT (offline/network): $e');
    }
    return currentUserNotifier.value;
  }

  static Future<void> setThemeMode(AppThemeMode mode) async {
    await AppTheme.setTheme(mode);
    final current = currentUserNotifier.value;
    if (current != null) {
      final updated = current.copyWith(themePreference: mode.name);
      currentUserNotifier.value = updated;
      try {
        final prefs = await SharedPreferences.getInstance();
        if (prefs.containsKey(_keyUser)) {
          await prefs.setString(_keyUser, jsonEncode(updated.toJson()));
        }
      } catch (_) {}
    }
  }

  static Future<Map<String, String>> getSavedCredentials() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final username = prefs.getString(_keySavedUsername) ?? '';
      final rememberMe = (prefs.getBool(_keyRememberMe) ?? true).toString();
      return {'username': username, 'password': '', 'rememberMe': rememberMe};
    } catch (_) {
      return {'username': '', 'password': '', 'rememberMe': 'false'};
    }
  }

  static Future<void> _persistAuthenticatedSession({
    required UserModel user,
    required String token,
    required String username,
    required bool rememberMe,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyLegacySavedPassword);
    await prefs.setBool(_keyRememberMe, rememberMe);
    if (rememberMe) {
      await prefs.setString(_keyUser, jsonEncode(user.toJson()));
      await prefs.setString(_keyToken, token);
      await prefs.setString(_keySavedUsername, username);
    } else {
      await prefs.remove(_keyUser);
      await prefs.remove(_keyToken);
      await prefs.remove(_keySavedUsername);
    }
  }

  static Future<UserModel> login({
    required String username,
    required String password,
    bool rememberMe = true,
  }) async {
    if (username.trim().isEmpty) {
      throw ArgumentError('Username is required');
    }
    if (password.isEmpty) {
      throw ArgumentError('Password is required');
    }

    return NetworkService.execute<UserModel>(
      request: () => http
          .post(
            Uri.parse('$baseUrl/auth/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'username': username.trim(),
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 45)),
      onSuccess: (res) async {
        final data = jsonDecode(res.body);
        final token = data['token']?.toString();
        if (token == null || token.isEmpty) {
          throw const FormatException(
            'The server did not return an authentication token.',
          );
        }

        final user = UserModel.fromJson(data['user'] ?? data);
        _localConversations.clear();
        _localMessages.clear();
        userCache.clear();

        currentUser = user;
        userCache[user.id] = user;
        _authToken = token;

        await _persistAuthenticatedSession(
          user: user,
          token: token,
          username: username.trim(),
          rememberMe: rememberMe,
        );

        RealtimeService().connect(user.id);
        syncBrandingToPlatform();
        return user;
      },
      defaultErrorMessage: 'Login failed',
    );
  }

  static Future<UserModel> signup({
    required String username,
    required String displayName,
    required String email,
    required String password,
    bool rememberMe = true,
  }) async {
    return NetworkService.execute<UserModel>(
      request: () => http
          .post(
            Uri.parse('$baseUrl/auth/signup'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'username': username.trim(),
              'displayName': displayName.trim().isNotEmpty
                  ? displayName.trim()
                  : username.trim(),
              'email': email.trim().isNotEmpty
                  ? email.trim()
                  : '${username.trim()}@chat.io',
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 45)),
      onSuccess: (res) async {
        final data = jsonDecode(res.body);
        final token = data['token']?.toString();
        if (token == null || token.isEmpty) {
          throw const FormatException(
            'The server did not return an authentication token.',
          );
        }

        final user = UserModel.fromJson(data['user'] ?? data);
        _localConversations.clear();
        _localMessages.clear();
        userCache.clear();

        currentUser = user;
        userCache[user.id] = user;
        _authToken = token;

        await _persistAuthenticatedSession(
          user: user,
          token: token,
          username: username.trim(),
          rememberMe: rememberMe,
        );

        RealtimeService().connect(user.id);
        syncBrandingToPlatform();
        return user;
      },
      defaultErrorMessage: 'Sign up failed',
    );
  }

  static Future<void> logout() async {
    final tokenSnapshot = _authToken;
    if (tokenSnapshot != null && tokenSnapshot.isNotEmpty) {
      try {
        await http
            .post(
              Uri.parse('$baseUrl/auth/logout'),
              headers: {'Authorization': 'Bearer $tokenSnapshot'},
            )
            .timeout(const Duration(seconds: 3));
      } catch (_) {}
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyUser);
      await prefs.remove(_keyToken);
      await prefs.remove(_keyLegacySavedPassword);
    } catch (e) {
      debugPrint('Error clearing saved session: $e');
    }

    RealtimeService().disconnect();
    CallSignalingService().dispose();
    await OfflineSyncService.clearForLogout();

    _authToken = null;
    currentUserNotifier.value = null;
    _localConversations.clear();
    _localMessages.clear();
    userCache.clear();
    await resetBrandingToDefault();
  }

  /// Uploads media bytes (images, voice, audio, documents) via authenticated FileService.
  static Future<String?> uploadMedia(
    Uint8List bytes,
    String filename, {
    String? conversationId,
    void Function(double progress)? onProgress,
  }) async {
    final uploaded = await FileService.uploadFile(
      bytes,
      filename,
      conversationId: conversationId,
      onProgress: onProgress,
    );
    return uploaded.url;
  }

  // ==========================================
  // USERS & CONVERSATIONS
  // ==========================================

  static Future<List<UserModel>> getUsers() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/auth/users'), headers: authHeaders)
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final List list = jsonDecode(res.body);
        final users = list.map((item) => UserModel.fromJson(item)).toList();
        for (final u in users) {
          userCache[u.id] = u;
        }
        return users;
      }
    } catch (_) {}
    return [];
  }

  static Future<List<UserModel>> searchUsers(String query) async {
    final cleanQuery = query.trim().replaceAll('@', '');
    if (cleanQuery.isEmpty) return [];
    try {
      final uri = Uri.parse(
        '$baseUrl/auth/search?query=${Uri.encodeComponent(cleanQuery)}',
      );
      final res = await http
          .get(uri, headers: authHeaders)
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final List list = jsonDecode(res.body);
        final users = list.map((item) => UserModel.fromJson(item)).toList();
        for (final u in users) {
          userCache[u.id] = u;
        }
        return users;
      }
    } catch (_) {}
    return [];
  }

  static Future<List<ConversationModel>> getConversations({
    bool throwOnError = false,
  }) async {
    final me = currentUser;
    if (_localConversations.isEmpty) {
      final cached = await OfflineSyncService.loadConversationsCache(me.id);
      if (cached.isNotEmpty) {
        _localConversations.addAll(cached);
      }
    }

    try {
      return await NetworkService.execute<List<ConversationModel>>(
        request: () {
          final timestamp = DateTime.now().millisecondsSinceEpoch;
          final uri = Uri.parse('$baseUrl/chat/conversations?_t=$timestamp');
          return http
              .get(uri, headers: authHeaders)
              .timeout(const Duration(seconds: 8));
        },
        onSuccess: (res) async {
          final List list = jsonDecode(res.body);
          final convs = list
              .map((item) => ConversationModel.fromJson(item))
              .toList();
          _localConversations
            ..clear()
            ..addAll(convs);
          await OfflineSyncService.saveConversationsCache(me.id, convs);
          return convs;
        },
      );
    } catch (e) {
      if (throwOnError && _localConversations.isEmpty) {
        rethrow;
      }
      if (_localConversations.isEmpty) rethrow;
      return List<ConversationModel>.from(_localConversations);
    }
  }

  static Future<ConversationModel> createConversation({
    required UserModel targetUser,
  }) async {
    final me = currentUser;
    final payload = {
      'title': targetUser.displayName,
      'isGroup': false,
      'avatarUrl': targetUser.avatarUrl,
      'createdBy': me.id,
      'participant1Id': me.id,
      'participant1Name': me.displayName,
      'participant1Avatar': me.avatarUrl,
      'participant2Id': targetUser.id,
      'participant2Name': targetUser.displayName,
      'participant2Avatar': targetUser.avatarUrl,
    };

    return NetworkService.execute<ConversationModel>(
      request: () => http
          .post(
            Uri.parse('$baseUrl/chat/conversations'),
            headers: authHeaders,
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 8)),
      onSuccess: (res) async {
        final conv = ConversationModel.fromJson(jsonDecode(res.body));
        _localConversations.removeWhere((c) => c.id == conv.id);
        _localConversations.insert(0, conv);
        await OfflineSyncService.saveConversationsCache(
          me.id,
          _localConversations,
        );
        return conv;
      },
      defaultErrorMessage: 'Failed to create conversation',
    );
  }

  static Future<bool> deleteConversation(String conversationId) async {
    final res = await http
        .delete(
          Uri.parse('$baseUrl/chat/conversations/$conversationId'),
          headers: authHeaders,
        )
        .timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) {
      String message = 'Failed to delete conversation';
      try {
        final payload = jsonDecode(res.body);
        message = payload['error']?.toString() ?? message;
      } on FormatException {
        if (res.body.trim().isNotEmpty) message = res.body.trim();
      }
      throw Exception(message);
    }

    _localConversations.removeWhere((c) => c.id == conversationId);
    _localMessages.remove(conversationId);
    await OfflineSyncService.saveConversationsCache(
      currentUser.id,
      _localConversations,
    );
    return true;
  }

  static Future<void> pinConversation(String conversationId, bool pinned) async {
    await NetworkService.execute<void>(
      request: () => http
          .put(
            Uri.parse('$baseUrl/chat/conversations/$conversationId/pin'),
            headers: authHeaders,
            body: jsonEncode({'pinned': pinned}),
          )
          .timeout(const Duration(seconds: 5)),
      onSuccess: (_) async {
        final idx = _localConversations.indexWhere((c) => c.id == conversationId);
        if (idx != -1) {
          _localConversations[idx] = _localConversations[idx].copyWith(
            isPinned: pinned,
          );
          _localConversations.sort((a, b) {
            if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
            return b.lastMessageAt.compareTo(a.lastMessageAt);
          });
          await OfflineSyncService.saveConversationsCache(
            currentUser.id,
            _localConversations,
          );
        }
      },
      defaultErrorMessage: 'Failed to update pin status',
    );
  }

  static Future<void> muteConversation(
    String conversationId,
    bool muted, {
    int? durationMinutes,
  }) async {
    await NetworkService.execute<void>(
      request: () => http
          .put(
            Uri.parse('$baseUrl/chat/conversations/$conversationId/mute'),
            headers: authHeaders,
            body: jsonEncode({
              'muted': muted,
              if (durationMinutes != null) 'durationMinutes': durationMinutes,
            }),
          )
          .timeout(const Duration(seconds: 5)),
      onSuccess: (_) async {
        final idx = _localConversations.indexWhere((c) => c.id == conversationId);
        if (idx != -1) {
          _localConversations[idx] = _localConversations[idx].copyWith(
            isMuted: muted,
          );
          await OfflineSyncService.saveConversationsCache(
            currentUser.id,
            _localConversations,
          );
        }
      },
      defaultErrorMessage: 'Failed to update mute status',
    );
  }

  static Future<void> archiveConversation(
    String conversationId,
    bool archived,
  ) async {
    await NetworkService.execute<void>(
      request: () => http
          .put(
            Uri.parse('$baseUrl/chat/conversations/$conversationId/archive'),
            headers: authHeaders,
            body: jsonEncode({'archived': archived}),
          )
          .timeout(const Duration(seconds: 5)),
      onSuccess: (_) async {
        final idx = _localConversations.indexWhere((c) => c.id == conversationId);
        if (idx != -1) {
          _localConversations[idx] = _localConversations[idx].copyWith(
            isArchived: archived,
          );
          await OfflineSyncService.saveConversationsCache(
            currentUser.id,
            _localConversations,
          );
        }
      },
      defaultErrorMessage: 'Failed to update archive status',
    );
  }

  static Future<List<MessageModel>> getPinnedMessages(
    String conversationId,
  ) async {
    return NetworkService.execute<List<MessageModel>>(
      request: () => http
          .get(
            Uri.parse(
              '$baseUrl/chat/conversations/$conversationId/pinned-messages',
            ),
            headers: authHeaders,
          )
          .timeout(const Duration(seconds: 6)),
      onSuccess: (res) {
        final List data = jsonDecode(res.body);
        return data
            .map((e) => MessageModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      },
      defaultErrorMessage: 'Failed to load pinned messages',
    );
  }

  static Future<void> pinMessageInConversation(
    String conversationId,
    String? messageId, {
    bool pinned = true,
  }) async {
    await NetworkService.execute<void>(
      request: () => http
          .put(
            Uri.parse(
              '$baseUrl/chat/conversations/$conversationId/pin-message',
            ),
            headers: authHeaders,
            body: jsonEncode({
              'messageId': messageId ?? '',
              'pinned': pinned,
            }),
          )
          .timeout(const Duration(seconds: 5)),
      onSuccess: (_) {},
      defaultErrorMessage: 'Failed to pin message',
    );
  }

  static Future<Map<String, dynamic>> getConversationAppearance(
    String conversationId,
  ) async {
    return NetworkService.execute<Map<String, dynamic>>(
      request: () => http
          .get(
            Uri.parse('$baseUrl/chat/conversations/$conversationId/appearance'),
            headers: authHeaders,
          )
          .timeout(const Duration(seconds: 5)),
      onSuccess: (res) => Map<String, dynamic>.from(jsonDecode(res.body)),
      defaultErrorMessage: 'Failed to load chat appearance',
    );
  }

  static Future<Map<String, dynamic>> updateConversationAppearance(
    String conversationId, {
    required String wallpaperType,
    String? wallpaperValue,
    String? chatAccentColor,
  }) async {
    return NetworkService.execute<Map<String, dynamic>>(
      request: () => http
          .put(
            Uri.parse('$baseUrl/chat/conversations/$conversationId/appearance'),
            headers: authHeaders,
            body: jsonEncode({
              'wallpaperType': wallpaperType,
              if (wallpaperValue != null) 'wallpaperValue': wallpaperValue,
              if (chatAccentColor != null) 'chatAccentColor': chatAccentColor,
            }),
          )
          .timeout(const Duration(seconds: 5)),
      onSuccess: (res) async {
        final data = Map<String, dynamic>.from(jsonDecode(res.body));
        final idx = _localConversations.indexWhere((c) => c.id == conversationId);
        if (idx != -1) {
          _localConversations[idx] = _localConversations[idx].copyWith(
            wallpaperType: data['wallpaperType']?.toString() ?? 'DEFAULT',
            wallpaperValue: data['wallpaperValue']?.toString(),
            chatAccentColor: data['chatAccentColor']?.toString(),
            clearWallpaperValue: data['wallpaperValue'] == null,
            clearChatAccentColor: data['chatAccentColor'] == null,
          );
          await OfflineSyncService.saveConversationsCache(
            currentUser.id,
            _localConversations,
          );
        }
        return data;
      },
      defaultErrorMessage: 'Failed to save chat appearance',
    );
  }

  static Future<Map<String, dynamic>> resetConversationAppearance(
    String conversationId,
  ) async {
    return NetworkService.execute<Map<String, dynamic>>(
      request: () => http
          .delete(
            Uri.parse('$baseUrl/chat/conversations/$conversationId/appearance'),
            headers: authHeaders,
          )
          .timeout(const Duration(seconds: 5)),
      onSuccess: (res) async {
        final data = Map<String, dynamic>.from(jsonDecode(res.body));
        final idx = _localConversations.indexWhere((c) => c.id == conversationId);
        if (idx != -1) {
          _localConversations[idx] = _localConversations[idx].copyWith(
            wallpaperType: 'DEFAULT',
            clearWallpaperValue: true,
            clearChatAccentColor: true,
          );
          await OfflineSyncService.saveConversationsCache(
            currentUser.id,
            _localConversations,
          );
        }
        return data;
      },
      defaultErrorMessage: 'Failed to reset chat appearance',
    );
  }

  static Future<void> markConversationRead(String conversationId) async {
    try {
      await http
          .post(
            Uri.parse('$baseUrl/chat/conversations/$conversationId/read'),
            headers: authHeaders,
            body: jsonEncode({}),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  static Future<void> markConversationDelivered(String conversationId) async {
    try {
      await http
          .post(
            Uri.parse('$baseUrl/chat/conversations/$conversationId/delivered'),
            headers: authHeaders,
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  // ==========================================
  // MESSAGES (WITH CACHE + OUTBOX + PAGINATION)
  // ==========================================

  static List<MessageModel> _mergeAndDeduplicate(
    List<MessageModel> serverMsgs,
    List<MessageModel> localMsgs,
  ) {
    final result = <MessageModel>[];
    final seenIds = <String>{};
    final seenClientIds = <String>{};

    for (final m in serverMsgs) {
      if (seenIds.add(m.id)) {
        if (m.clientRequestId != null && m.clientRequestId!.isNotEmpty) {
          seenClientIds.add(m.clientRequestId!);
        }
        result.add(m);
      }
    }

    for (final m in localMsgs) {
      if (m.clientRequestId != null &&
          seenClientIds.contains(m.clientRequestId)) {
        continue;
      }
      if (m.id.startsWith('msg_') || m.syncStatus == 'PENDING') {
        final alreadyCommitted = result.any(
          (s) =>
              s.senderId == m.senderId &&
              s.content == m.content &&
              s.createdAt.difference(m.createdAt).abs().inSeconds <= 5,
        );
        if (!alreadyCommitted && seenIds.add(m.id)) {
          result.add(m);
        }
      }
    }

    result.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return result;
  }

  static List<MessageModel> getCachedMessagesSync(String conversationId) {
    return List<MessageModel>.from(_localMessages[conversationId] ?? []);
  }

  static Future<List<MessageModel>> getMessages(String conversationId) async {
    final me = currentUser;
    if (!_localMessages.containsKey(conversationId)) {
      final cached = await OfflineSyncService.loadMessagesCache(
        me.id,
        conversationId,
      );
      if (cached.isNotEmpty) {
        _localMessages[conversationId] = cached;
      }
    }

    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final uri = Uri.parse(
        '$baseUrl/chat/conversations/$conversationId/messages?_t=$timestamp',
      );
      final res = await http
          .get(uri, headers: authHeaders)
          .timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final List list = jsonDecode(res.body);
        final msgs = list
            .map((item) => MessageModel.fromJson(item))
            .where((m) => !m.isDeletedForMe(me.id))
            .toList();
        final localExisting = _localMessages[conversationId] ?? [];
        _localMessages[conversationId] = _mergeAndDeduplicate(
          msgs,
          localExisting,
        );
        await OfflineSyncService.saveMessagesCache(
          me.id,
          conversationId,
          _localMessages[conversationId]!,
        );
        return List<MessageModel>.from(_localMessages[conversationId]!);
      }
    } catch (_) {}
    final local = _localMessages[conversationId] ?? [];
    return List<MessageModel>.from(
      local.where((m) => !m.isDeletedForMe(me.id)),
    );
  }

  static Future<Map<String, dynamic>> getMessagesPaged(
    String conversationId, {
    int page = 0,
    int size = 40,
  }) async {
    final me = currentUser;
    final uri = Uri.parse(
      '$baseUrl/chat/conversations/$conversationId/messages/paged?page=$page&size=$size',
    );
    return NetworkService.execute<Map<String, dynamic>>(
      request: () => http
          .get(uri, headers: authHeaders)
          .timeout(const Duration(seconds: 8)),
      onSuccess: (res) async {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final List rawList = data['content'] as List? ?? [];
        final msgs = rawList
            .map((item) => MessageModel.fromJson(item))
            .where((m) => !m.isDeletedForMe(me.id))
            .toList();
        if (page == 0) {
          final localExisting = _localMessages[conversationId] ?? [];
          _localMessages[conversationId] = _mergeAndDeduplicate(
            msgs,
            localExisting,
          );
          await OfflineSyncService.saveMessagesCache(
            me.id,
            conversationId,
            _localMessages[conversationId]!,
          );
        }
        return {
          'messages': msgs,
          'hasNext': data['hasNext'] == true,
          'page': (data['page'] as num?)?.toInt() ?? page,
          'totalElements': (data['totalElements'] as num?)?.toInt() ?? msgs.length,
        };
      },
      defaultErrorMessage: 'Failed to load messages',
    );
  }

  static Future<MessageModel> sendMessage(
    String conversationId,
    String content, {
    MessageType type = MessageType.text,
    String? mediaUrl,
    String? mediaPublicId,
    int? mediaBytes,
    String? fileId,
    String? replyToMessageId,
  }) async {
    final me = currentUser;
    final clientRequestId = 'req_${_uuid.v4()}';
    final tempId = 'msg_${DateTime.now().millisecondsSinceEpoch}';
    final finalMsg = MessageModel(
      id: tempId,
      conversationId: conversationId,
      senderId: me.id,
      senderName: me.displayName,
      senderAvatarUrl: me.avatarUrl,
      content: content,
      type: type,
      mediaUrl: mediaUrl,
      mediaPublicId: mediaPublicId,
      mediaBytes: mediaBytes,
      fileId: fileId,
      replyToId: replyToMessageId,
      safetyFlagged:
          content.contains('fake') ||
          content.contains('phish') ||
          content.contains('paypa1'),
      deliveryStatus: 'SENT',
      createdAt: DateTime.now(),
      clientRequestId: clientRequestId,
      syncStatus: 'PENDING',
    );

    _localMessages.putIfAbsent(conversationId, () => []);
    _localMessages[conversationId]!.add(finalMsg);
    await OfflineSyncService.saveMessagesCache(
      me.id,
      conversationId,
      _localMessages[conversationId]!,
    );

    final payload = <String, dynamic>{
      'senderId': me.id,
      'senderName': me.displayName,
      'senderAvatarUrl': me.avatarUrl,
      'content': content,
      'type': type.name.toUpperCase(),
      'mediaUrl': mediaUrl,
      if (mediaPublicId != null) 'mediaPublicId': mediaPublicId,
      if (mediaBytes != null) 'mediaBytes': mediaBytes,
      if (fileId != null) 'fileId': fileId,
      'replyToId': replyToMessageId,
      'clientRequestId': clientRequestId,
    };

    try {
      final serverMsg = await NetworkService.execute<MessageModel>(
        request: () => http
            .post(
              Uri.parse('$baseUrl/chat/conversations/$conversationId/messages'),
              headers: authHeaders,
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 8)),
        onSuccess: (res) async {
          final committed = MessageModel.fromJson(jsonDecode(res.body));
          _localMessages[conversationId]!.removeWhere(
            (m) =>
                m.id == tempId ||
                m.id == committed.id ||
                m.clientRequestId == clientRequestId,
          );
          _localMessages[conversationId]!.add(committed);
          _localMessages[conversationId]!.sort(
            (a, b) => a.createdAt.compareTo(b.createdAt),
          );
          await OfflineSyncService.saveMessagesCache(
            me.id,
            conversationId,
            _localMessages[conversationId]!,
          );
          return committed;
        },
      );

      _updateConversationPreview(conversationId, content);
      return serverMsg;
    } catch (e) {
      if (e is NoInternetException || e is ServerUnavailableException) {
        await OfflineSyncService.enqueueOperation(
          OutboxOperation(
            id: clientRequestId,
            kind: 'SEND_MESSAGE',
            userId: me.id,
            conversationId: conversationId,
            payload: payload,
            createdAt: DateTime.now(),
          ),
        );
        _updateConversationPreview(conversationId, content);
        return finalMsg;
      }
      _localMessages[conversationId]!.removeWhere((m) => m.id == tempId);
      rethrow;
    }
  }

  static void _updateConversationPreview(String conversationId, String content) {
    final convIndex = _localConversations.indexWhere(
      (c) => c.id == conversationId,
    );
    if (convIndex != -1) {
      final c = _localConversations[convIndex];
      _localConversations[convIndex] = ConversationModel(
        id: c.id,
        title: c.title,
        description: c.description,
        isGroup: c.isGroup,
        avatarUrl: c.avatarUrl,
        createdBy: c.createdBy,
        participant1Id: c.participant1Id,
        participant1Name: c.participant1Name,
        participant1Avatar: c.participant1Avatar,
        participant2Id: c.participant2Id,
        participant2Name: c.participant2Name,
        participant2Avatar: c.participant2Avatar,
        groupAdminIds: c.groupAdminIds,
        participantIds: c.participantIds,
        lastMessagePreview: content,
        lastMessageAt: DateTime.now(),
        isPinned: c.isPinned,
        isMuted: c.isMuted,
        isArchived: c.isArchived,
        pinnedMessageId: c.pinnedMessageId,
      );
    }
  }

  // ==========================================
  // MESSAGE EDIT, DELETE, REACTIONS, FORWARD
  // ==========================================

  static Future<MessageModel?> editMessage(
    String messageId,
    String newContent,
  ) async {
    final res = await http
        .put(
          Uri.parse('$baseUrl/chat/messages/$messageId'),
          headers: authHeaders,
          body: jsonEncode({'content': newContent}),
        )
        .timeout(const Duration(seconds: 6));

    if (res.statusCode == 200) {
      final updatedMsg = MessageModel.fromJson(jsonDecode(res.body));
      _updateMessageInLocalCache(updatedMsg);
      return updatedMsg;
    } else {
      final err = jsonDecode(res.body);
      throw Exception(err['error'] ?? 'Failed to edit message');
    }
  }

  static Future<bool> deleteMessageForMe(
    String messageId,
    String conversationId,
  ) async {
    if (_localMessages.containsKey(conversationId)) {
      _localMessages[conversationId]!.removeWhere((m) => m.id == messageId);
      await OfflineSyncService.saveMessagesCache(
        currentUser.id,
        conversationId,
        _localMessages[conversationId]!,
      );
    }
    try {
      final res = await http
          .delete(
            Uri.parse('$baseUrl/chat/messages/$messageId/me'),
            headers: authHeaders,
          )
          .timeout(const Duration(seconds: 5));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> deleteMessageForEveryone(
    String messageId,
    String conversationId,
  ) async {
    final res = await http
        .delete(
          Uri.parse('$baseUrl/chat/messages/$messageId/everyone'),
          headers: authHeaders,
        )
        .timeout(const Duration(seconds: 6));

    if (res.statusCode == 200) {
      final deletedServerMsg = MessageModel.fromJson(jsonDecode(res.body));
      if (_localMessages.containsKey(conversationId)) {
        final list = _localMessages[conversationId]!;
        final idx = list.indexWhere((m) => m.id == messageId);
        if (idx != -1) {
          list[idx] = deletedServerMsg;
        }
        await OfflineSyncService.saveMessagesCache(
          currentUser.id,
          conversationId,
          list,
        );
      }
      return true;
    } else {
      final err = jsonDecode(res.body);
      throw Exception(err['error'] ?? 'Could not delete for everyone');
    }
  }

  static Future<MessageModel?> reactToMessage(
    String messageId,
    String emoji, {
    String mode = 'TOGGLE',
  }) async {
    final res = await http
        .post(
          Uri.parse('$baseUrl/chat/messages/$messageId/reactions'),
          headers: authHeaders,
          body: jsonEncode({'emoji': emoji, 'mode': mode}),
        )
        .timeout(const Duration(seconds: 5));
    if (res.statusCode == 200) {
      final updated = MessageModel.fromJson(jsonDecode(res.body));
      _updateMessageInLocalCache(updated);
      return updated;
    }
    return null;
  }

  static Future<int> forwardMessages({
    required List<String> messageIds,
    required List<String> targetConversationIds,
  }) async {
    return NetworkService.execute<int>(
      request: () => http
          .post(
            Uri.parse('$baseUrl/chat/messages/forward'),
            headers: authHeaders,
            body: jsonEncode({
              'messageIds': messageIds,
              'targetConversationIds': targetConversationIds,
              'clientRequestId': 'fwd_${_uuid.v4()}',
            }),
          )
          .timeout(const Duration(seconds: 8)),
      onSuccess: (res) {
        final data = jsonDecode(res.body);
        return (data['forwardedCount'] as num?)?.toInt() ?? 0;
      },
      defaultErrorMessage: 'Failed to forward message',
    );
  }

  static void _updateMessageInLocalCache(MessageModel updated) {
    if (_localMessages.containsKey(updated.conversationId)) {
      final list = _localMessages[updated.conversationId]!;
      final idx = list.indexWhere((m) => m.id == updated.id);
      if (idx != -1) {
        list[idx] = updated;
        OfflineSyncService.saveMessagesCache(
          currentUser.id,
          updated.conversationId,
          list,
        );
      }
    }
  }

  // ==========================================
  // GROUP MANAGEMENT
  // ==========================================

  static Future<ConversationModel> createGroup({
    required String title,
    String? description,
    String? avatarUrl,
    required List<String> memberIds,
  }) async {
    final me = currentUser;
    final allMembers = {me.id, ...memberIds}.toList();
    final cleanTitle = title.trim().isNotEmpty ? title.trim() : 'New Group';
    final cleanDesc = (description != null && description.trim().isNotEmpty)
        ? description.trim()
        : null;
    final cleanAvatar = (avatarUrl != null && avatarUrl.trim().isNotEmpty)
        ? avatarUrl.trim()
        : null;

    final payload = {
      'title': cleanTitle,
      'description': cleanDesc,
      'avatarUrl': cleanAvatar,
      'memberIds': allMembers,
    };

    return NetworkService.execute<ConversationModel>(
      request: () => http
          .post(
            Uri.parse('$baseUrl/chat/groups'),
            headers: authHeaders,
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 8)),
      onSuccess: (res) async {
        final conv = ConversationModel.fromJson(jsonDecode(res.body));
        _localConversations.removeWhere((c) => c.id == conv.id);
        _localConversations.insert(0, conv);
        await OfflineSyncService.saveConversationsCache(
          me.id,
          _localConversations,
        );
        return conv;
      },
      defaultErrorMessage: 'Failed to create group',
    );
  }

  static Future<List<GroupMemberModel>> getGroupMembers(
    String conversationId,
  ) async {
    try {
      final res = await http
          .get(
            Uri.parse('$baseUrl/chat/groups/$conversationId/members'),
            headers: authHeaders,
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final List list = jsonDecode(res.body);
        return list.map((e) => GroupMemberModel.fromJson(e)).toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<bool> addGroupMember(
    String conversationId,
    String targetUserId,
  ) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/chat/groups/$conversationId/members'),
            headers: authHeaders,
            body: jsonEncode({'userId': targetUserId}),
          )
          .timeout(const Duration(seconds: 6));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> removeGroupMember(
    String conversationId,
    String targetUserId,
  ) async {
    try {
      final res = await http
          .delete(
            Uri.parse(
              '$baseUrl/chat/groups/$conversationId/members/$targetUserId',
            ),
            headers: authHeaders,
          )
          .timeout(const Duration(seconds: 6));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> updateGroupMemberRole(
    String conversationId,
    String targetUserId, {
    required bool isAdmin,
  }) async {
    try {
      final res = await http
          .put(
            Uri.parse(
              '$baseUrl/chat/groups/$conversationId/members/$targetUserId/role',
            ),
            headers: authHeaders,
            body: jsonEncode({'isAdmin': isAdmin}),
          )
          .timeout(const Duration(seconds: 6));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> leaveGroup(String conversationId) async {
    final me = currentUser;
    try {
      final res = await http
          .delete(
            Uri.parse('$baseUrl/chat/groups/$conversationId/members/${me.id}'),
            headers: authHeaders,
          )
          .timeout(const Duration(seconds: 6));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<ConversationModel> updateGroupInfo(
    String conversationId, {
    String? title,
    String? description,
    String? avatarUrl,
  }) async {
    final res = await http
        .put(
          Uri.parse('$baseUrl/chat/groups/$conversationId'),
          headers: authHeaders,
          body: jsonEncode({
            'title': ?title,
            'description': ?description,
            'avatarUrl': ?avatarUrl,
          }),
        )
        .timeout(const Duration(seconds: 6));
    if (res.statusCode == 200) {
      final updated = ConversationModel.fromJson(jsonDecode(res.body));
      final idx = _localConversations.indexWhere(
        (c) => c.id == conversationId,
      );
      if (idx != -1) {
        _localConversations[idx] = updated;
      }
      return updated;
    }
    throw Exception('Failed to update group (${res.statusCode})');
  }

  // ==========================================
  // AUDIO & VIDEO CALLING
  // ==========================================

  static Future<CallSessionModel> initiateCall({
    required String conversationId,
    required String receiverId,
    required String receiverName,
    required String callType,
  }) async {
    final me = currentUser;
    final payload = {
      'conversationId': conversationId,
      'callerId': me.id,
      'callerName': me.displayName,
      'callerAvatarUrl': me.avatarUrl,
      'receiverId': receiverId,
      'receiverName': receiverName,
      'callType': callType,
    };
    final res = await http
        .post(
          Uri.parse('$baseUrl/calls'),
          headers: authHeaders,
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 8));

    if (res.statusCode == 200 || res.statusCode == 409) {
      return CallSessionModel.fromJson(jsonDecode(res.body));
    } else {
      final err = jsonDecode(res.body);
      throw Exception(err['error'] ?? 'Could not initiate call');
    }
  }

  static Future<CallSessionModel?> acceptCall(String callId) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/calls/$callId/accept'),
            headers: authHeaders,
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        return CallSessionModel.fromJson(jsonDecode(res.body));
      }
    } catch (_) {}
    return null;
  }

  static Future<CallSessionModel?> rejectCall(String callId) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/calls/$callId/reject'),
            headers: authHeaders,
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        return CallSessionModel.fromJson(jsonDecode(res.body));
      }
    } catch (_) {}
    return null;
  }

  static Future<CallSessionModel?> cancelCall(String callId) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/calls/$callId/cancel'),
            headers: authHeaders,
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        return CallSessionModel.fromJson(jsonDecode(res.body));
      }
    } catch (_) {}
    return null;
  }

  static Future<CallSessionModel?> timeoutCall(String callId) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/calls/$callId/timeout'),
            headers: authHeaders,
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        return CallSessionModel.fromJson(jsonDecode(res.body));
      }
    } catch (_) {}
    return null;
  }

  static Future<void> heartbeatCall(String callId) async {
    try {
      await http
          .post(
            Uri.parse('$baseUrl/calls/$callId/heartbeat'),
            headers: authHeaders,
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  static Future<CallSessionModel?> endCall(
    String callId, {
    int durationSeconds = 0,
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/calls/$callId/end'),
            headers: authHeaders,
            body: jsonEncode({'durationSeconds': durationSeconds}),
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        return CallSessionModel.fromJson(jsonDecode(res.body));
      }
    } catch (_) {}
    return null;
  }

  static Future<CallSessionModel?> getCallSession(String callId) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/calls/$callId'), headers: authHeaders)
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        return CallSessionModel.fromJson(jsonDecode(res.body));
      }
    } catch (_) {}
    return null;
  }

  static Future<CallSessionModel?> getActiveCallForUser() async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/calls/active'), headers: authHeaders)
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data != null && data['id'] != null) {
          return CallSessionModel.fromJson(data);
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<List<CallSessionModel>> getCallHistory({String? userId}) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl/calls/history'), headers: authHeaders)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final List list = jsonDecode(res.body);
        return list.map((e) => CallSessionModel.fromJson(e)).toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<List<Map<String, dynamic>>> getIceServers() async {
    try {
      final res = await http
          .get(
            Uri.parse('$baseUrl/calls/turn-credentials'),
            headers: authHeaders,
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final List list = jsonDecode(res.body);
        return list.map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}
    return [
      {'urls': 'stun:stun.l.google.com:19302'},
    ];
  }

  // ==========================================
  // SAFETY & MEDIA
  // ==========================================

  static Future<Map<String, dynamic>> scanUrl(String url) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/safety/scan-link'),
            headers: authHeaders,
            body: jsonEncode({'url': url}),
          )
          .timeout(const Duration(seconds: 3));
      if (res.statusCode == 200) {
        return jsonDecode(res.body);
      }
    } catch (_) {}

    int score = 0;
    List<String> warnings = [];
    if (url.contains('paypa1') ||
        url.contains('fake') ||
        url.contains('phish')) {
      score = 85;
      warnings.add('Detected deceptive brand impersonation pattern');
      warnings.add('Domain uses high-risk untrusted TLD');
    } else if (RegExp(r'\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}').hasMatch(url)) {
      score = 60;
      warnings.add('Numeric IP address used instead of reputable domain');
    } else {
      score = 5;
    }

    return {
      'url': url,
      'riskScore': score,
      'isSuspicious': score >= 40,
      'warnings': warnings,
    };
  }

  static final List<SafetyEventModel> _localSafetyEvents = [];

  static Future<List<SafetyEventModel>> getSafetyEvents() async {
    final me = currentUser;
    try {
      final res = await http
          .get(
            Uri.parse('$baseUrl/safety/events/${me.id}'),
            headers: authHeaders,
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final List list = jsonDecode(res.body);
        _localSafetyEvents.clear();
        _localSafetyEvents.addAll(
          list.map((e) => SafetyEventModel.fromJson(e)),
        );
        return _localSafetyEvents;
      }
    } catch (_) {}
    return _localSafetyEvents;
  }

  static Future<void> terminateSession(String device) async {
    final me = currentUser;
    final newEvt = SafetyEventModel(
      id: 'evt_${DateTime.now().millisecondsSinceEpoch}',
      eventType: 'SESSION_TERMINATED',
      severity: 'LOW',
      description: 'Remote kill switch activated. Session revoked for $device',
      ipAddress: '127.0.0.1',
      createdAt: DateTime.now(),
    );
    _localSafetyEvents.insert(0, newEvt);
    try {
      await http
          .post(
            Uri.parse('$baseUrl/safety/terminate-session'),
            headers: authHeaders,
            body: jsonEncode({'userId': me.id, 'deviceName': device}),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  static Future<void> triggerEmergencyCheckin(
    String status,
    String note,
  ) async {
    final me = currentUser;
    final newEvt = SafetyEventModel(
      id: 'evt_${DateTime.now().millisecondsSinceEpoch}',
      eventType: 'EMERGENCY_CHECKIN',
      severity: 'LOW',
      description: 'Emergency Check-in: [$status] $note',
      ipAddress: '127.0.0.1',
      createdAt: DateTime.now(),
    );
    _localSafetyEvents.insert(0, newEvt);
    try {
      await http
          .post(
            Uri.parse('$baseUrl/safety/emergency-checkin'),
            headers: authHeaders,
            body: jsonEncode({'userId': me.id, 'status': status, 'note': note}),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  // ==========================================
  // PROFILE MANAGEMENT (EDIT EVERYTHING)
  // ==========================================

  static Future<UserModel> updateProfile({
    String? displayName,
    String? username,
    String? email,
    String? phone,
    String? bio,
    String? avatarUrl,
    String? statusMessage,
    String? themePreference,
    bool? isPrivate,
  }) async {
    final me = currentUser;
    return NetworkService.execute<UserModel>(
      request: () => http
          .put(
            Uri.parse('$baseUrl/auth/profile/${me.id}'),
            headers: authHeaders,
            body: jsonEncode({
              'displayName': ?displayName,
              'username': ?username,
              'email': ?email,
              'phone': ?phone,
              'bio': ?bio,
              'avatarUrl': ?avatarUrl,
              'statusMessage': ?statusMessage,
              'themePreference': ?themePreference,
              'isPrivate': ?isPrivate,
              'private': ?isPrivate,
            }),
          )
          .timeout(const Duration(seconds: 6)),
      onSuccess: (res) async {
        final serverUser = UserModel.fromJson(jsonDecode(res.body));
        currentUser = serverUser;
        userCache[serverUser.id] = serverUser;
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getBool(_keyRememberMe) ?? false) {
          await prefs.setString(_keyUser, jsonEncode(serverUser.toJson()));
        }
        return serverUser;
      },
      defaultErrorMessage: 'Failed to update profile',
    );
  }

  static Future<UserModel> setPrivacyMode(bool isPrivate) async {
    return await updateProfile(isPrivate: isPrivate);
  }

  // ==========================================
  // EMERGENCY CONTACT ACCOUNTS
  // ==========================================

  static final List<EmergencyContactModel> _localEmergencyContacts = [
    EmergencyContactModel(
      id: 'em_default_1',
      name: 'Security Ops Guild',
      accountOrEmail: 'secops@whisper.io',
      relationship: 'Security Team Account',
      phone: '+1 (555) 019-2834',
      notifyOnAlert: true,
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
    ),
  ];

  static Future<List<EmergencyContactModel>> getEmergencyContacts() async {
    return List<EmergencyContactModel>.from(_localEmergencyContacts);
  }

  static Future<EmergencyContactModel> addEmergencyContact({
    required String name,
    required String accountOrEmail,
    required String relationship,
    String? phone,
    bool notifyOnAlert = true,
  }) async {
    final contact = EmergencyContactModel(
      id: 'em_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      accountOrEmail: accountOrEmail,
      relationship: relationship,
      phone: phone,
      notifyOnAlert: notifyOnAlert,
      createdAt: DateTime.now(),
    );
    _localEmergencyContacts.add(contact);
    return contact;
  }

  static Future<void> removeEmergencyContact(String id) async {
    _localEmergencyContacts.removeWhere((c) => c.id == id);
  }
}
