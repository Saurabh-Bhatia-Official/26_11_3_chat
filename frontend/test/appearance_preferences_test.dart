import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend/theme/app_appearance.dart';
import 'package:frontend/models/models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('appearance preferences persist independently', () async {
    SharedPreferences.setMockInitialValues({});
    await AppAppearancePreferences.initialize();

    await AppAppearancePreferences.setWallpaper(ChatWallpaper.ocean);
    await AppAppearancePreferences.setDensity(ChatDensity.compact);
    await AppAppearancePreferences.setBubbleStyle(MessageBubbleStyle.soft);
    await AppAppearancePreferences.setReducedMotion(true);

    await AppAppearancePreferences.initialize();
    expect(
      AppAppearancePreferences.current.value.wallpaper,
      ChatWallpaper.ocean,
    );
    expect(AppAppearancePreferences.current.value.density, ChatDensity.compact);
    expect(
      AppAppearancePreferences.current.value.bubbleStyle,
      MessageBubbleStyle.soft,
    );
    expect(AppAppearancePreferences.current.value.reducedMotion, isTrue);
  });

  test('message model reads reply id from the API payload', () {
    final message = MessageModel.fromJson({
      'id': 'message-1',
      'conversationId': 'conversation-1',
      'senderId': 'user-1',
      'senderName': 'Alice',
      'content': 'Reply',
      'replyToId': 'message-0',
      'createdAt': '2025-01-01T00:00:00Z',
    });

    expect(message.replyToId, 'message-0');
  });
}
