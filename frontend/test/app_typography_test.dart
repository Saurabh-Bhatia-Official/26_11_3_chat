import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/theme/app_typography.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppTypography.initialize();
  });

  test('global and chat scales persist independently', () async {
    await AppTypography.setGlobalScale(0.9);
    await AppTypography.setChatScale(1.4);

    expect(AppTypography.globalScale.value, 0.9);
    expect(AppTypography.chatScale.value, 1.4);

    AppTypography.globalScale.value = AppTypography.defaultScale;
    AppTypography.chatScale.value = AppTypography.defaultScale;
    await AppTypography.initialize();

    expect(AppTypography.globalScale.value, 0.9);
    expect(AppTypography.chatScale.value, 1.4);
  });

  test('font scale clamps values to the supported range', () async {
    await AppTypography.setGlobalScale(5);
    await AppTypography.setChatScale(0);

    expect(AppTypography.globalScale.value, AppTypography.maxScale);
    expect(AppTypography.chatScale.value, AppTypography.minScale);
  });

  test('scaler preserves platform scaling while applying app scale', () {
    final scaler = AppTypography.withScale(TextScaler.linear(1.25), 1.2);

    expect(scaler.scale(10), 15);
  });

  testWidgets('chat scale stays independent from global scale', (tester) async {
    AppTypography.globalScale.value = 0.8;
    AppTypography.chatScale.value = 1.4;
    double? globalSize;
    double? messageSize;

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            AppGlobalFontScale(child: child ?? const SizedBox.shrink()),
        home: Column(
          children: [
            Builder(
              builder: (context) {
                globalSize = MediaQuery.textScalerOf(context).scale(10);
                return const Text('Global text');
              },
            ),
            ChatFontScale(
              child: Builder(
                builder: (context) {
                  messageSize = MediaQuery.textScalerOf(context).scale(10);
                  return const Text('Chat text');
                },
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(globalSize, closeTo(8, 0.001));
    expect(messageSize, closeTo(14, 0.001));
  });
}
