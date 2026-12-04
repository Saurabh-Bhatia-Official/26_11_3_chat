import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/models/models.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/file_service.dart';
import 'package:frontend/services/offline_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ApiService.initSession();
  });

  group('FileMetadataModel & FileService URL builders', () {
    test('FileMetadataModel parses complete backend response and formats size', () {
      final model = FileMetadataModel.fromJson({
        'id': 'file-001',
        'conversationId': 'conv-001',
        'messageId': 'msg-001',
        'uploaderId': 'user-1',
        'uploaderName': 'Alice',
        'originalFilename': 'Q4_Report.pdf',
        'displayName': 'Q4 Financial Report.pdf',
        'contentType': 'application/pdf',
        'fileExtension': 'pdf',
        'fileCategory': 'DOCUMENT',
        'fileSize': 2097152,
        'url': 'https://res.cloudinary.com/demo/raw/upload/Q4_Report.pdf',
        'downloadUrl': '/api/files/file-001/download',
        'previewUrl': '/api/files/file-001/preview',
        'publicId': 'whisper/attachments/Q4_Report.pdf',
        'resourceType': 'raw',
        'createdAt': '2026-12-01T10:00:00Z',
        'updatedAt': '2026-12-01T10:00:00Z',
      });

      expect(model.id, equals('file-001'));
      expect(model.displayName, equals('Q4 Financial Report.pdf'));
      expect(model.fileExtension, equals('pdf'));
      expect(model.fileCategory, equals('DOCUMENT'));
      expect(model.formattedSize, equals('2.0 MB'));
      expect(model.resourceType, equals('raw'));
    });

    test('FileMetadataModel infers extension from filename when omitted', () {
      final model = FileMetadataModel.fromJson({
        'id': 'file-002',
        'uploaderId': 'user-2',
        'originalFilename': 'architecture_diagram.PNG',
        'bytes': 1536,
      });

      expect(model.fileExtension, equals('png'));
      expect(model.fileSize, equals(1536));
      expect(model.formattedSize, equals('1.5 KB'));
    });

    test('FileService builds authenticated preview and download URLs', () async {
      SharedPreferences.setMockInitialValues({
        'saved_auth_jwt_token': 'jwt.token+value',
        'saved_auth_user_json':
            '{"id":"u-10","username":"alice","displayName":"Alice"}',
      });
      await ApiService.initSession();

      final dl = FileService.buildDownloadUrl(
        fileId: 'file-77',
        fallbackUrl: 'https://cdn.example.com/doc.pdf',
      );
      final pv = FileService.buildPreviewUrl(
        fileId: 'file-77',
        fallbackUrl: 'https://cdn.example.com/doc.pdf',
      );

      expect(dl, contains('/files/file-77/download?token=jwt.token%2Bvalue'));
      expect(pv, contains('/files/file-77/preview?token=jwt.token%2Bvalue'));

      final fallbackOnly = FileService.buildDownloadUrl(
        fileId: null,
        fallbackUrl: 'https://cdn.example.com/legacy.png',
      );
      expect(fallbackOnly, equals('https://cdn.example.com/legacy.png'));
    });
  });

  group('Extended ConversationModel & MessageModel serialization', () {
    test('ConversationModel round-trips pin/mute/archive and pinnedMessageId', () {
      final conv = ConversationModel.fromJson({
        'id': 'conv-pin-1',
        'title': 'Engineering',
        'isGroup': true,
        'groupAdminIds': ['u1', 'u2'],
        'participantIds': ['u1', 'u2', 'u3'],
        'isPinned': true,
        'isMuted': true,
        'isArchived': false,
        'pinnedMessageId': 'msg-99',
        'unreadCount': 4,
      });

      expect(conv.isPinned, isTrue);
      expect(conv.isMuted, isTrue);
      expect(conv.isArchived, isFalse);
      expect(conv.pinnedMessageId, equals('msg-99'));
      expect(conv.isAdmin('u2'), isTrue);
      expect(conv.isAdmin('u3'), isFalse);

      final roundTrip = ConversationModel.fromJson(conv.toJson());
      expect(roundTrip.isPinned, isTrue);
      expect(roundTrip.isMuted, isTrue);
      expect(roundTrip.pinnedMessageId, equals('msg-99'));
      expect(roundTrip.unreadCount, equals(4));
    });

    test('MessageModel parses reactions, forwarding, receipts, and syncStatus', () {
      final msg = MessageModel.fromJson({
        'id': 'msg-react-1',
        'conversationId': 'conv-1',
        'senderId': 'u1',
        'senderName': 'Alice',
        'content': 'Deployment complete',
        'type': 'TEXT',
        'reactionCounts': {'👍': 2, '🚀': 1},
        'isForwarded': true,
        'forwardedFromName': 'DevOps',
        'readByUserIds': ['u1', 'u2'],
        'deliveredToUserIds': ['u1', 'u2', 'u3'],
        'clientRequestId': 'req-abc',
        'syncStatus': 'QUEUED',
      });

      expect(msg.reactions['👍'], equals(2));
      expect(msg.reactions['🚀'], equals(1));
      expect(msg.isForwarded, isTrue);
      expect(msg.forwardedFromName, equals('DevOps'));
      expect(msg.readByUserIds, containsAll(['u1', 'u2']));
      expect(msg.deliveredToUserIds, hasLength(3));
      expect(msg.clientRequestId, equals('req-abc'));
      expect(msg.syncStatus, equals('QUEUED'));
    });
  });

  group('OfflineSyncService caching & automatic outbox flush', () {
    test('caches conversations and messages per user in SharedPreferences', () async {
      final conv = ConversationModel(
        id: 'c-local-1',
        title: 'Product Team',
        isGroup: true,
        lastMessageAt: DateTime.utc(2026, 12, 1),
        isPinned: true,
      );
      await OfflineSyncService.saveConversationsCache('u-cache-1', [conv]);
      final loadedConvs =
          await OfflineSyncService.loadConversationsCache('u-cache-1');
      expect(loadedConvs, hasLength(1));
      expect(loadedConvs.first.title, equals('Product Team'));
      expect(loadedConvs.first.isPinned, isTrue);

      final msg = MessageModel(
        id: 'm-local-1',
        conversationId: 'c-local-1',
        senderId: 'u-cache-1',
        senderName: 'Alice',
        content: 'Cached message',
        createdAt: DateTime.utc(2026, 12, 1),
      );
      await OfflineSyncService.saveMessagesCache(
        'u-cache-1',
        'c-local-1',
        [msg],
      );
      final loadedMsgs = await OfflineSyncService.loadMessagesCache(
        'u-cache-1',
        'c-local-1',
      );
      expect(loadedMsgs, hasLength(1));
      expect(loadedMsgs.first.content, equals('Cached message'));
    });

    test('deduplicates queued operations, retries failures, and flushes successes', () async {
      int syncCompletedCalls = 0;
      bool shouldSucceed = false;

      OfflineSyncService.initialize(
        onSyncOperation: (op) async => shouldSucceed,
        onSyncCompleted: () => syncCompletedCalls++,
      );

      final op = OutboxOperation(
        id: 'op-100',
        kind: 'SEND_MESSAGE',
        userId: 'u-1',
        conversationId: 'conv-1',
        payload: {'content': 'Hello offline'},
        createdAt: DateTime.utc(2026, 12, 1),
      );

      await OfflineSyncService.enqueueOperation(op);
      await OfflineSyncService.enqueueOperation(op); // Duplicate ignored

      var queued = await OfflineSyncService.loadOutbox();
      expect(queued, hasLength(1));
      expect(OfflineSyncService.pendingCountNotifier.value, equals(1));

      // First flush fails -> retryCount increments, item remains queued
      await OfflineSyncService.flushOutbox();
      queued = await OfflineSyncService.loadOutbox();
      expect(queued, hasLength(1));
      expect(queued.first.retryCount, equals(1));
      expect(syncCompletedCalls, equals(0));

      // Network recovers -> flush succeeds and clears outbox
      shouldSucceed = true;
      await OfflineSyncService.flushOutbox();
      queued = await OfflineSyncService.loadOutbox();
      expect(queued, isEmpty);
      expect(OfflineSyncService.pendingCountNotifier.value, equals(0));
      expect(syncCompletedCalls, equals(1));
    });
  });

  group('ApiService Authorization header injection', () {
    test('includes Bearer JWT header when authenticated', () async {
      SharedPreferences.setMockInitialValues({
        'saved_auth_jwt_token': 'header-test-jwt',
        'saved_auth_user_json':
            '{"id":"u-1","username":"tester","displayName":"Tester"}',
      });
      await ApiService.initSession();

      expect(ApiService.authHeaders['Authorization'], equals('Bearer header-test-jwt'));
      expect(ApiService.authHeaders['Content-Type'], equals('application/json'));
    });
  });
}
