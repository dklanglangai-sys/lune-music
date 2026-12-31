import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/app_settings.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/screens/recent_plays_screen.dart';
import 'package:local_music/services/player_controller.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/stats_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:local_music/utils/formatters.dart';
import 'package:provider/provider.dart';

Track _track(String id, String title, int durationMs) => Track(
      id: id,
      title: title,
      artist: '周杰伦',
      album: '叶惠美',
      durationMs: durationMs,
      origin: TrackOrigin.online,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.just_audio.methods'),
    (call) async => call.method == 'init' ? null : <String, dynamic>{},
  );

  group('5.7.0 equalizer presets', () {
    test('provide more built-in styles with valid 10-band curves', () {
      expect(kEqualizerPresets.length, greaterThanOrEqualTo(16));
      final ids = kEqualizerPresets.map((p) => p.id).toSet();
      expect(ids.length, kEqualizerPresets.length);
      for (final p in kEqualizerPresets) {
        expect(p.gains.length, kEqBandFrequencies.length, reason: p.id);
        for (final g in p.gains) {
          expect(g, inInclusiveRange(-12.0, 12.0), reason: p.id);
        }
      }
      expect(eqPresetName('hiphop'), '嘻哈');
      expect(eqPresetName('treble'), '高音增强');
      expect(eqPresetName('night'), '夜间');
      expect(eqCurveForPreset('treble', const []).last, greaterThan(0));
      expect(eqCurveForPreset('loudness', const []).first, greaterThan(0));
    });
  });

  group('5.7.0 atomic island setting', () {
    test('defaults to system support and persists the user choice', () async {
      final temp = await Directory.systemTemp.createTemp('lune_island_');
      final storage = StorageService(overrideRoot: temp);
      await storage.init();
      final settings = SettingsController(storage, defaultAtomicIsland: true);
      await settings.init();
      expect(settings.atomicIslandEnabled, isTrue);

      await settings.setAtomicIslandEnabled(false);
      expect(settings.atomicIslandEnabled, isFalse);

      final reloaded = SettingsController(storage, defaultAtomicIsland: true);
      await reloaded.init();
      expect(reloaded.atomicIslandEnabled, isFalse);
      await reloaded.setAtomicIslandEnabled(true);
      expect(reloaded.atomicIslandEnabled, isTrue);

      await reloaded.closeDatabase();
      reloaded.dispose();
      await settings.closeDatabase();
      settings.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('defaults to off when the system does not report support', () async {
      final temp = await Directory.systemTemp.createTemp('lune_island_off_');
      final storage = StorageService(overrideRoot: temp);
      await storage.init();
      final settings = SettingsController(storage);
      await settings.init();
      expect(settings.desktopLyricEnabled, isFalse);
      expect(settings.atomicIslandEnabled, isFalse);
      await settings.closeDatabase();
      settings.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });
  });

  group('5.7.0 recent plays', () {
    test('clearRecent empties history and persists', () async {
      final temp = await Directory.systemTemp.createTemp('lune_recent_clear_');
      final storage = StorageService(overrideRoot: temp);
      await storage.init();
      final stats = ListeningStatsController(storage);
      stats.clock = () => DateTime(2026, 12, 31, 10);
      await stats.init();
      stats.recordPlay(_track('a', '晴天', 269000));
      stats.recordPlay(_track('b', '花海', 252000));
      expect(stats.recentPlays.length, 2);

      await stats.clearRecent();
      expect(stats.recentPlays, isEmpty);

      final reloaded = ListeningStatsController(storage);
      await reloaded.init();
      expect(reloaded.recentPlays, isEmpty);
      stats.dispose();
      reloaded.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('formatRecentPlayedAt renders relative labels', () {
      final now = DateTime(2026, 12, 31, 12);
      expect(formatRecentPlayedAt(now.subtract(const Duration(seconds: 20)).millisecondsSinceEpoch, now: now), '刚刚播放');
      expect(formatRecentPlayedAt(now.subtract(const Duration(minutes: 3)).millisecondsSinceEpoch, now: now), '3分钟前');
      expect(formatRecentPlayedAt(now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch, now: now), '2小时前');
      expect(formatRecentPlayedAt(DateTime(2026, 12, 30, 20).millisecondsSinceEpoch, now: now), '昨天');
      expect(formatRecentPlayedAt(DateTime(2026, 12, 20, 9).millisecondsSinceEpoch, now: now), '12月20日');
    });

    group('detail page widget', () {
      late Directory temp;
      late StorageService storage;
      late SettingsController settings;
      late ListeningStatsController stats;
      late PlayerController player;

      setUp(() async {
        temp = await Directory.systemTemp.createTemp('lune_recent_ui_');
        storage = StorageService(overrideRoot: temp);
        await storage.init();
        settings = SettingsController(storage);
        await settings.init();
        stats = ListeningStatsController(storage);
        stats.clock = () => DateTime(2026, 12, 31, 12);
        await stats.init();
        stats.recordPlay(_track('a', '晴天', 269000));
        stats.recordPlay(_track('b', '花海', 252000));
        player = PlayerController(storage, settings: settings);
        player.handleAudioInterruptions = false;
      });

      tearDown(() async {
        stats.dispose();
        player.dispose();
        await settings.closeDatabase();
        settings.dispose();
        if (await temp.exists()) await temp.delete(recursive: true);
      });

      testWidgets('detail page shows summary, numbered rows and quote bar', (tester) async {
        tester.view.physicalSize = const Size(390 * 3, 844 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SettingsController>.value(value: settings),
              ChangeNotifierProvider<ListeningStatsController>.value(value: stats),
              ChangeNotifierProvider<PlayerController>.value(value: player),
            ],
            child: const MaterialApp(home: RecentPlaysScreen()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        expect(find.text('最近播放'), findsWidgets);
        expect(find.text('记录你最近听过的歌曲'), findsOneWidget);
        expect(find.text('最近播放 · 2 首'), findsOneWidget);
        expect(find.text('累计播放 8 分钟'), findsOneWidget);
        expect(find.text('01'), findsOneWidget);
        expect(find.text('02'), findsOneWidget);
        expect(find.text('花海'), findsOneWidget);
        expect(find.text('“音乐，记录每一个动人的瞬间”'), findsOneWidget);
        expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
      });
    });
  });
}
