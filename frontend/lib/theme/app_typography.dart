import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppTypography {
  static const double defaultScale = 1;
  static const double minScale = 0.75;
  static const double maxScale = 1.6;
  static const double scaleStep = 0.05;

  static const List<MapEntry<String, double>> presets = [
    MapEntry('Extra Small', 0.8),
    MapEntry('Small', 0.9),
    MapEntry('Default', 1),
    MapEntry('Large', 1.1),
    MapEntry('Extra Large', 1.2),
  ];

  static const String _globalKey = 'global_font_scale';
  static const String _chatKey = 'chat_font_scale';

  static final ValueNotifier<double> globalScale = ValueNotifier<double>(
    defaultScale,
  );
  static final ValueNotifier<double> chatScale = ValueNotifier<double>(
    defaultScale,
  );

  static Future<void> initialize() async {
    final preferences = await SharedPreferences.getInstance();
    globalScale.value = _validScale(
      preferences.getDouble(_globalKey) ?? defaultScale,
    );
    chatScale.value = _validScale(
      preferences.getDouble(_chatKey) ?? defaultScale,
    );
  }

  static Future<void> setGlobalScale(double scale) async {
    final value = _validScale(scale);
    globalScale.value = value;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setDouble(_globalKey, value);
  }

  static Future<void> setChatScale(double scale) async {
    final value = _validScale(scale);
    chatScale.value = value;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setDouble(_chatKey, value);
  }

  static double _validScale(double scale) =>
      scale.clamp(minScale, maxScale).toDouble();

  static TextScaler withScale(TextScaler parent, double scale) =>
      _ScaledTextScaler(parent, scale);
}

class AppGlobalFontScale extends StatelessWidget {
  final Widget child;

  const AppGlobalFontScale({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: AppTypography.globalScale,
      builder: (context, scale, _) {
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: scale),
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          builder: (context, animatedScale, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(
                textScaler: AppTypography.withScale(
                  media.textScaler,
                  animatedScale,
                ),
              ),
              child: child!,
            );
          },
          child: child,
        );
      },
    );
  }
}

class ChatFontScale extends StatelessWidget {
  final Widget child;

  const ChatFontScale({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: AppTypography.globalScale,
      builder: (context, globalScale, _) {
        return ValueListenableBuilder<double>(
          valueListenable: AppTypography.chatScale,
          builder: (context, chatScale, _) {
            return TweenAnimationBuilder<double>(
              tween: Tween<double>(end: chatScale / globalScale),
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              builder: (context, animatedScale, child) {
                final media = MediaQuery.of(context);
                return MediaQuery(
                  data: media.copyWith(
                    textScaler: AppTypography.withScale(
                      media.textScaler,
                      animatedScale,
                    ),
                  ),
                  child: child!,
                );
              },
              child: child,
            );
          },
        );
      },
    );
  }
}

class _ScaledTextScaler extends TextScaler {
  final TextScaler parent;
  final double factor;

  const _ScaledTextScaler(this.parent, this.factor);

  @override
  double scale(double fontSize) => parent.scale(fontSize) * factor;

  @override
  double get textScaleFactor => parent.textScaleFactor * factor;
}
