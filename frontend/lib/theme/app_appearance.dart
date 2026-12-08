import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ChatWallpaper { aurora, ocean, graphite, dawn }

enum MessageBubbleStyle { rounded, soft, square }

@immutable
class ChatAppearance {
  final ChatWallpaper wallpaper;
  final MessageBubbleStyle bubbleStyle;
  final bool reducedMotion;

  const ChatAppearance({
    this.wallpaper = ChatWallpaper.aurora,
    this.bubbleStyle = MessageBubbleStyle.rounded,
    this.reducedMotion = false,
  });

  ChatAppearance copyWith({
    ChatWallpaper? wallpaper,
    MessageBubbleStyle? bubbleStyle,
    bool? reducedMotion,
  }) {
    return ChatAppearance(
      wallpaper: wallpaper ?? this.wallpaper,
      bubbleStyle: bubbleStyle ?? this.bubbleStyle,
      reducedMotion: reducedMotion ?? this.reducedMotion,
    );
  }
}

class AppAppearancePreferences {
  static const _wallpaperKey = 'chat_wallpaper';
  static const _bubbleStyleKey = 'message_bubble_style';
  static const _reducedMotionKey = 'reduced_motion';

  static final ValueNotifier<ChatAppearance> current = ValueNotifier(
    const ChatAppearance(),
  );

  static Future<void> initialize() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove('chat_density');
    current.value = ChatAppearance(
      wallpaper: _parseEnum(
        ChatWallpaper.values,
        preferences.getString(_wallpaperKey),
        ChatWallpaper.aurora,
      ),
      bubbleStyle: _parseEnum(
        MessageBubbleStyle.values,
        preferences.getString(_bubbleStyleKey),
        MessageBubbleStyle.rounded,
      ),
      reducedMotion: preferences.getBool(_reducedMotionKey) ?? false,
    );
  }

  static T _parseEnum<T extends Enum>(
    List<T> values,
    String? saved,
    T fallback,
  ) {
    return values.firstWhere(
      (value) => value.name == saved,
      orElse: () => fallback,
    );
  }

  static Future<void> setWallpaper(ChatWallpaper wallpaper) async {
    await _save(
      current.value.copyWith(wallpaper: wallpaper),
      (preferences) => preferences.setString(_wallpaperKey, wallpaper.name),
    );
  }

  static Future<void> setBubbleStyle(MessageBubbleStyle style) async {
    await _save(
      current.value.copyWith(bubbleStyle: style),
      (preferences) => preferences.setString(_bubbleStyleKey, style.name),
    );
  }

  static Future<void> setReducedMotion(bool reducedMotion) async {
    await _save(
      current.value.copyWith(reducedMotion: reducedMotion),
      (preferences) => preferences.setBool(_reducedMotionKey, reducedMotion),
    );
  }

  static Future<void> _save(
    ChatAppearance updated,
    Future<bool> Function(SharedPreferences) write,
  ) async {
    current.value = updated;
    final preferences = await SharedPreferences.getInstance();
    if (!await write(preferences)) {
      throw StateError('Appearance preference could not be saved.');
    }
  }
}
