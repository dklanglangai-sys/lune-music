import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/app_settings.dart';
import 'package:local_music/screens/appearance_screen.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:local_music/widgets/animated_lyrics.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('lyricCenterScrollOffset', () {
    const viewport = 500.0;
    const line = 78.0;
    const lines = 20;
    final maxExtent = line * lines - line; // 2 * pad + n * line - viewport

    double screenCenterOf(int index, double offset) {
      final pad = ((viewport - line) / 2).clamp(18.0, double.infinity);
      return pad + index * line + line / 2 - offset;
    }

    test('active line is centered in the viewport (not pinned to the bottom)', () {
      final offset = lyricCenterScrollOffset(
        index: 5,
        viewport: viewport,
        maxScrollExtent: maxExtent,
        lineExtent: line,
      );
      // pad(211) + 5*78 + 39 - 250 = 390
      expect(offset, 390.0);
      expect(screenCenterOf(5, offset), viewport / 2);
    });

    test('first and last lines clamp to the scroll bounds and stay centered', () {
      expect(
        lyricCenterScrollOffset(index: 0, viewport: viewport, maxScrollExtent: maxExtent, lineExtent: line),
        0.0,
      );
      expect(screenCenterOf(0, 0), viewport / 2);

      final last = lyricCenterScrollOffset(
        index: lines - 1,
        viewport: viewport,
        maxScrollExtent: maxExtent,
        lineExtent: line,
      );
      expect(last, maxExtent);
      expect(screenCenterOf(lines - 1, last), viewport / 2);
    });

    test('small viewports still keep the active line near the middle', () {
      const small = 60.0;
      final offset = lyricCenterScrollOffset(
        index: 3,
        viewport: small,
        maxScrollExtent: 400,
        lineExtent: line,
      );
      // pad clamped to 18, viewport smaller than a line: 18 + 3*78 + 39 - 30 = 261
      expect(offset, 261.0);
    });
  });

  group('AppearanceScreen (secondary settings page)', () {
    late Directory temp;
    late SettingsController settings;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_appearance_');
      final storage = StorageService(overrideRoot: temp);
      await storage.init();
      settings = SettingsController(storage);
      await settings.init();
    });

    tearDown(() async {
      await settings.closeDatabase();
      settings.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    // 设置会异步写入 SQLite 并弹出 SnackBar，测试里需要等异步 I/O 与提示消失
    Future<void> settle(WidgetTester tester) async {
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    }

    testWidgets('theme mode and accent are changed inside the secondary page', (tester) async {
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsController>.value(
          value: settings,
          child: const MaterialApp(home: AppearanceScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('外观'), findsOneWidget);
      expect(find.text('主题模式'), findsOneWidget);
      expect(find.text('主题色'), findsOneWidget);
      expect(find.text('跟随系统'), findsOneWidget);
      expect(find.text('深色'), findsOneWidget);

      await tester.tap(find.text('浅色'));
      await settle(tester);
      expect(settings.themeMode, AppThemeMode.light);

      // 主题色区块在页面下方，先滚动到可见位置再点击
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -320));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('森林'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('森林'));
      await settle(tester);
      expect(settings.accentId, 'green');
    });
  });
}
