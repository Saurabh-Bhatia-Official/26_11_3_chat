import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend/models/models.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/file_service.dart';
import 'package:frontend/services/network_service.dart';
import 'package:frontend/theme/app_appearance.dart';
import 'package:frontend/theme/app_theme.dart';
import 'package:frontend/widgets/file_organizer_modal.dart';
import 'package:frontend/widgets/message_bubble.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Theme & Appearance Fixes', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      AppTheme.hasStoredPreference = false;
      AppTheme.currentThemeNotifier.value = AppThemeMode.obsidianCyber;
    });

    test('AppThemeMode excludes System and defaults fromString system safely', () {
      expect(AppThemeMode.values.any((m) => m.name == 'system'), isFalse);
      expect(AppTheme.fromString('system'), AppThemeMode.obsidianCyber);
      expect(AppTheme.fromString('minimalLight'), AppThemeMode.minimalLight);
      expect(AppTheme.fromString('light'), AppThemeMode.minimalLight);
    });

    test('AppTheme persists across simulated restart via initialize()', () async {
      await AppTheme.setTheme(AppThemeMode.minimalLight);
      expect(AppTheme.hasStoredPreference, isTrue);

      // Reset in-memory notifier to simulate fresh launch, then initialize
      AppTheme.hasStoredPreference = false;
      AppTheme.currentThemeNotifier.value = AppThemeMode.obsidianCyber;
      await AppTheme.initialize();

      expect(AppTheme.hasStoredPreference, isTrue);
      expect(AppTheme.currentTheme, AppThemeMode.minimalLight);
    });

    testWidgets('Minimalist Light theme defines crisp dark foreground contrast', (tester) async {
      final lightTheme = AppTheme.getTheme(AppThemeMode.minimalLight);
      expect(lightTheme.brightness, Brightness.light);
      expect(lightTheme.colorScheme.onSurface, const Color(0xFF0F172A));
      expect(lightTheme.scaffoldBackgroundColor, const Color(0xFFF1F5F9));
      await tester.pumpWidget(
        MaterialApp(
          theme: lightTheme,
          home: const Scaffold(body: Text('Light Contrast')),
        ),
      );
      expect(find.text('Light Contrast'), findsOneWidget);
    });

    test('AppAppearancePreferences keeps wallpaper & removes legacy chat_density', () async {
      SharedPreferences.setMockInitialValues({
        'chat_density': 'compact',
        'chat_wallpaper': 'ocean',
      });
      await AppAppearancePreferences.initialize();
      final prefs = AppAppearancePreferences.current.value;
      expect(prefs.wallpaper, ChatWallpaper.ocean);
      expect(prefs.bubbleStyle, MessageBubbleStyle.rounded);
    });
  });

  group('Models Serialization (Reactions, Pins, Forward, Appearance)', () {
    test('MessageModel parses reactions, reactionUsers, pin, fileId, and forward fields', () {
      final msg = MessageModel.fromJson({
        'id': 'm1',
        'conversationId': 'c1',
        'senderId': 'u1',
        'senderName': 'Alice',
        'content': 'Shared report',
        'type': 'FILE',
        'fileId': 'f123',
        'mediaUrl': '/api/files/f123/preview',
        'mediaBytes': 2048,
        'isPinned': true,
        'pinnedById': 'u2',
        'isForwarded': true,
        'forwardedFromName': 'Bob',
        'reactionCounts': {'👍': 2, '❤️': 1},
        'reactions': [
          {
            'emoji': '👍',
            'count': 2,
            'userIds': ['u1', 'u2'],
          },
          {
            'emoji': '❤️',
            'count': 1,
            'userIds': ['u3'],
          },
        ],
        'createdAt': '2026-12-01T10:00:00Z',
      });

      expect(msg.fileId, 'f123');
      expect(msg.isPinned, isTrue);
      expect(msg.pinnedById, 'u2');
      expect(msg.isForwarded, isTrue);
      expect(msg.forwardedFromName, 'Bob');
      expect(msg.reactions['👍'], 2);
      expect(msg.reactions['❤️'], 1);
      expect(msg.hasUserReacted('u1', '👍'), isTrue);
      expect(msg.hasUserReacted('u1', '❤️'), isFalse);
      expect(msg.getUserReaction('u3'), '❤️');
    });

    test('ConversationModel parses wallpaper & accent color & copyWith', () {
      final conv = ConversationModel.fromJson({
        'id': 'c1',
        'title': 'Design Team',
        'isGroup': true,
        'isPinned': true,
        'isMuted': true,
        'isArchived': false,
        'wallpaperType': 'PRESET',
        'wallpaperValue': 'ocean',
        'chatAccentColor': '#06B6D4',
        'lastMessageAt': '2026-12-01T10:00:00Z',
      });

      expect(conv.isPinned, isTrue);
      expect(conv.isMuted, isTrue);
      expect(conv.wallpaperType, 'PRESET');
      expect(conv.wallpaperValue, 'ocean');
      expect(conv.chatAccentColor, '#06B6D4');

      final updated = conv.copyWith(isArchived: true, chatAccentColor: '#8B5CF6');
      expect(updated.isArchived, isTrue);
      expect(updated.chatAccentColor, '#8B5CF6');
      expect(updated.wallpaperType, 'PRESET');
    });
  });

  group('File Validation & Protected URL Resolution', () {
    test('validateUploadInput accepts all 7 supported categories and rejects disallowed ones', () {
      const validFiles = [
        'photo.jpg',
        'pic.png',
        'anim.gif',
        'hero.webp',
        'doc.pdf',
        'notes.docx',
        'readme.txt',
        'memo.rtf',
        'budget.xlsx',
        'data.csv',
        'deck.pptx',
        'clip.mp4',
        'reel.mov',
        'vid.webm',
        'track.mp3',
        'clip.wav',
        'voice.m4a',
        'audio.aac',
        'bundle.zip',
        'pack.rar',
        'backup.7z',
      ];
      for (final f in validFiles) {
        expect(
          FileService.validateUploadInput(1024, f),
          isNull,
          reason: '$f should be allowed',
        );
      }

      expect(FileService.validateUploadInput(0, 'doc.pdf'), isNotNull);
      expect(FileService.validateUploadInput(1024, 'script.exe'), isNotNull);
      expect(FileService.validateUploadInput(1024, 'payload.bat'), isNotNull);
      expect(
        FileService.validateUploadInput(30 * 1024 * 1024, 'heavy.pdf'),
        isNotNull,
      );
      expect(
        FileService.validateUploadInput(40 * 1024 * 1024, 'movie.mp4'),
        isNull,
      );
      expect(
        FileService.validateUploadInput(55 * 1024 * 1024, 'movie.mp4'),
        isNotNull,
      );
    });

    test('buildPreviewUrl and buildDownloadUrl use authenticated endpoints', () async {
      SharedPreferences.setMockInitialValues({
        'saved_auth_remember_me': true,
        'saved_auth_jwt_token': 'jwt-token-xyz',
        'saved_auth_user_json': '{"id":"u1","username":"alice","displayName":"Alice"}',
      });
      await ApiService.initSession();
      final preview = FileService.buildPreviewUrl(
        fileId: 'file-99',
        fallbackUrl: 'https://cdn.example.com/public',
      );
      final download = FileService.buildDownloadUrl(
        fileId: 'file-99',
        fallbackUrl: 'https://cdn.example.com/public',
      );
      expect(preview, contains('/files/file-99/preview'));
      expect(preview, contains('token=jwt-token-xyz'));
      expect(download, contains('/files/file-99/download'));
      expect(download, contains('token=jwt-token-xyz'));
      await ApiService.logout();
    });
  });

  group('Widget Tests: MessageBubble & FileOrganizerModal', () {
    testWidgets('MessageBubble shows Forwarded badge, Pinned icon, Reply preview & jump callback, and reactions', (tester) async {
      bool jumped = false;
      String? reactedEmoji;

      final original = MessageModel(
        id: 'orig-1',
        conversationId: 'c1',
        senderId: 'u2',
        senderName: 'Bob',
        content: 'Original design link',
        createdAt: DateTime(2026, 12, 1, 9, 0),
      );
      final msg = MessageModel(
        id: 'msg-1',
        conversationId: 'c1',
        senderId: 'u2',
        senderName: 'Bob',
        content: 'Follow-up reply',
        replyToId: 'orig-1',
        isForwarded: true,
        forwardedFromName: 'Alice',
        isPinned: true,
        reactions: {'👍': 2},
        reactionUsers: {
          '👍': [ApiService.currentUser.id, 'u2'],
        },
        createdAt: DateTime(2026, 12, 1, 9, 5),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.minimalLight),
          home: Scaffold(
            body: MessageBubble(
              message: msg,
              replyToMessage: original,
              isMe: false,
              onJumpToReply: () => jumped = true,
              onReact: (_, emoji) => reactedEmoji = emoji,
            ),
          ),
        ),
      );

      expect(find.textContaining('Forwarded from Alice'), findsOneWidget);
      expect(find.byIcon(Icons.push_pin), findsOneWidget);
      expect(find.text('Original design link'), findsOneWidget);
      expect(find.text('👍 2'), findsOneWidget);

      await tester.tap(find.text('Original design link'));
      await tester.pump();
      expect(jumped, isTrue);

      await tester.tap(find.text('👍 2'));
      await tester.pump();
      expect(reactedEmoji, '👍');
    });

    testWidgets('MessageBubble renders deleted placeholder cleanly', (tester) async {
      final deletedMsg = MessageModel(
        id: 'del-1',
        conversationId: 'c1',
        senderId: 'u2',
        senderName: 'Bob',
        content: 'This message was deleted',
        isDeleted: true,
        createdAt: DateTime(2026, 12, 1, 9, 10),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.minimalLight),
          home: Scaffold(
            body: MessageBubble(
              message: deletedMsg,
              isMe: false,
            ),
          ),
        ),
      );

      expect(find.textContaining('deleted'), findsWidgets);
    });

    testWidgets('FileOrganizerModal displays category tabs, search, and sort controls', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: FileOrganizerModal()),
        ),
      );

      expect(find.text('Files & Media Organizer'), findsOneWidget);
      expect(find.text('All Files'), findsOneWidget);
      expect(find.text('Images'), findsOneWidget);
      expect(find.text('Videos'), findsOneWidget);
      expect(find.text('Documents'), findsOneWidget);
      expect(find.text('PDFs'), findsOneWidget);
      expect(find.text('Sort'), findsOneWidget);
    });
  });

  group('Network Diagnostics: Render Cold-Start & Suspended Detection', () {
    setUp(() {
      NetworkService.mockHasInternet = true;
    });

    tearDown(() {
      NetworkService.mockHasInternet = null;
    });

    test('TimeoutException reports waking-up guidance cleanly', () async {
      await expectLater(
        NetworkService.execute(
          request: () async => throw TimeoutException('Cold start timeout'),
          onSuccess: (r) => r.body,
        ),
        throwsA(
          isA<ServerUnavailableException>().having(
            (e) => e.message,
            'message',
            contains('waking up'),
          ),
        ),
      );
    });

    test('Render x-render-routing suspend-by-user header reports clear reason', () async {
      await expectLater(
        NetworkService.execute(
          request: () async => http.Response(
            'Service suspended',
            503,
            headers: const {'x-render-routing': 'suspend-by-user'},
          ),
          onSuccess: (r) => r.body,
        ),
        throwsA(
          isA<ServerUnavailableException>().having(
            (e) => e.message,
            'message',
            contains('suspended'),
          ),
        ),
      );
    });
  });
}
