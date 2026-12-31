import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/app_settings.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/screens/desktop_lyric_screen.dart';
import 'package:local_music/screens/now_playing_screen.dart';
import 'package:local_music/services/download_controller.dart';
import 'package:local_music/services/library_controller.dart';
import 'package:local_music/services/listen_together_controller.dart';
import 'package:local_music/services/online_controller.dart';
import 'package:local_music/services/player_controller.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/source_controller.dart';
import 'package:local_music/services/stats_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:local_music/widgets/animated_lyrics.dart';
import 'package:local_music/widgets/play_mode_menu.dart';
import 'package:local_music/widgets/queue_drawer.dart';
import 'package:provider/provider.dart';

import 'support/seed.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.just_audio.methods'),
    (call) async => call.method == 'init' ? null : <String, dynamic>{},
  );

  Track track(String id, String title) => Track(
        id: id,
        title: title,
        artist: '歌手$id',
        album: '专辑',
        durationMs: 200000,
        origin: TrackOrigin.online,
      );

  group('5.9.0 recent plays retention', () {
    late Directory temp;
    late StorageService storage;
    late ListeningStatsController stats;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_v59_stats_');
      storage = StorageService(overrideRoot: temp);
      await storage.init();
      stats = ListeningStatsController(storage);
      await stats.init();
    });

    tearDown(() async {
      stats.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('defaults to today only and hides / prunes older records', () async {
      expect(stats.recentRetentionDays, 1);
      stats.clock = () => DateTime(2026, 12, 30, 20);
      stats.recordPlay(track('old', '昨天的歌'));

      stats.clock = () => DateTime(2026, 12, 31, 9);
      stats.recordPlay(track('new', '今天的歌'));
      expect(stats.recentPlays.map((e) => e.track.id).toList(), ['new']);

      // Extending the window later cannot resurrect pruned records.
      stats.setRecentRetentionDays(7);
      expect(stats.recentPlays.map((e) => e.track.id).toList(), ['new']);
    });

    test('a larger retention window keeps several days and persists', () async {
      stats.setRecentRetentionDays(3);
      stats.clock = () => DateTime(2026, 12, 29, 10);
      stats.recordPlay(track('d1', '第一天'));
      stats.clock = () => DateTime(2026, 12, 30, 10);
      stats.recordPlay(track('d2', '第二天'));
      stats.clock = () => DateTime(2026, 12, 31, 10);
      stats.recordPlay(track('d3', '第三天'));
      expect(stats.recentPlays.length, 3);

      await stats.persist();
      final reloaded = ListeningStatsController(storage);
      reloaded.setRecentRetentionDays(3);
      await reloaded.init();
      reloaded.clock = () => DateTime(2026, 12, 31, 12);
      expect(reloaded.recentPlays.length, 3);
      expect(reloaded.recentPlays.first.track.id, 'd3');
      expect(reloaded.recentPlays.last.track.id, 'd1');
      reloaded.dispose();
    });

    test('setting persists and clamps to 1..30 days', () async {
      final settings = SettingsController(storage);
      await settings.init();
      expect(settings.recentPlaysRetentionDays, 1);
      await settings.setRecentPlaysRetentionDays(7);
      expect(settings.recentPlaysRetentionDays, 7);
      final reloaded = SettingsController(storage);
      await reloaded.init();
      expect(reloaded.recentPlaysRetentionDays, 7);
      await reloaded.setRecentPlaysRetentionDays(999);
      expect(reloaded.recentPlaysRetentionDays, 30);
      await reloaded.setRecentPlaysRetentionDays(0);
      expect(reloaded.recentPlaysRetentionDays, 1);
      await reloaded.closeDatabase();
      reloaded.dispose();
      await settings.closeDatabase();
      settings.dispose();
    });
  });

  group('5.9.0 audio interruption policy', () {
    test('duck focus is only requested for duck policy or simultaneous playback', () {
      expect(allowsAudioDuckFocus(allowOtherMusic: false, policy: InterruptionPolicy.pauseAndResume), isFalse);
      expect(allowsAudioDuckFocus(allowOtherMusic: false, policy: InterruptionPolicy.pauseOnly), isFalse);
      expect(allowsAudioDuckFocus(allowOtherMusic: false, policy: InterruptionPolicy.duck), isTrue);
      expect(allowsAudioDuckFocus(allowOtherMusic: true, policy: InterruptionPolicy.pauseAndResume), isTrue);
    });
  });

  group('5.9.0 UI fixes', () {
    late Directory temp;
    late StorageService storage;
    late SettingsController settings;
    late LibraryController library;
    late PlayerController player;
    late OnlineController online;
    late ListenTogetherController together;
    late DownloadController download;

    const lyricTrack = Track(
      id: 'v59_track',
      title: '晴天',
      artist: '周杰伦',
      album: '叶惠美',
      durationMs: 269000,
      filePath: kSampleAudioPath,
      origin: TrackOrigin.local,
      lyric: '[00:00.00]故事的小黄花\n[00:10.00]从出生那年就飘着\n[00:20.00]童年的荡秋千\n[00:30.00]随记忆一直晃到现在',
    );

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_v59_');
      storage = StorageService(overrideRoot: temp);
      await storage.init();
      settings = SettingsController(storage);
      await settings.init();
      library = LibraryController(storage);
      await library.init();
      player = PlayerController(storage, settings: settings);
      player.handleAudioInterruptions = false;
      online = OnlineController(settings, library);
      together = ListenTogetherController(online: online, player: player);
      download = DownloadController(settings: settings, sources: SourceController(storage), library: library);
      await download.init();
    });

    tearDown(() async {
      download.dispose();
      together.dispose();
      online.dispose();
      player.dispose();
      await library.closeDatabase();
      await settings.closeDatabase();
      library.dispose();
      settings.dispose();
      try {
        if (await temp.exists()) await temp.delete(recursive: true);
      } catch (_) {}
    });

    Widget wrap(Widget child) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsController>.value(value: settings),
          ChangeNotifierProvider<LibraryController>.value(value: library),
          ChangeNotifierProvider<PlayerController>.value(value: player),
          ChangeNotifierProvider<OnlineController>.value(value: online),
          ChangeNotifierProvider<ListenTogetherController>.value(value: together),
          ChangeNotifierProvider<DownloadController>.value(value: download),
        ],
        child: MaterialApp(home: child),
      );
    }

    testWidgets('desktop lyric screen offers left / center / right alignment and persists it', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(wrap(const DesktopLyricScreen()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.text('对齐方式'), findsOneWidget);
      expect(find.text('左对齐'), findsOneWidget);
      expect(find.text('居中对齐'), findsOneWidget);
      expect(find.text('右对齐'), findsOneWidget);

      await tester.ensureVisible(find.text('左对齐'));
      await tester.tap(find.text('左对齐'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      expect(settings.desktopLyricAlignH, LyricAlignH.left);

      await tester.tap(find.text('右对齐'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      expect(settings.desktopLyricAlignH, LyricAlignH.right);
    });

    testWidgets('queue mode button updates both the player mode and the mode bar', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        await player.playQueue([lyricTrack]);
      });

      await tester.pumpWidget(wrap(Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => openQueueDrawer(context),
              child: const Text('open'),
            ),
          ),
        ),
      )));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(PlayModeMenu), findsOneWidget);

      // Default is 列表循环 (repeat all). Tapping the top mode button cycles to 单曲循环.
      expect(player.repeat, RepeatMode.all);
      expect(player.shuffle, isFalse);
      await tester.tap(find.byType(PlayModeMenu));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      });
      await tester.pump(const Duration(milliseconds: 300));
      expect(player.repeat, RepeatMode.one);
      expect(player.shuffle, isFalse);

      BoxDecoration decorationOf(String label) {
        final box = tester.widget<AnimatedContainer>(find.byKey(ValueKey('queue-mode-$label')));
        return box.decoration! as BoxDecoration;
      }

      // Mode bar reflects the new mode immediately (selected pill is accent-tinted).
      final singleColor = decorationOf('单曲循环').color;
      final loopColor = decorationOf('列表循环').color;
      expect(singleColor, isNot(equals(loopColor)));

      // Tap 随机播放 in the mode bar -> shuffle on, repeat off, icon switches.
      await tester.tap(find.byKey(const ValueKey('queue-mode-随机播放')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      });
      await tester.pump(const Duration(milliseconds: 300));
      expect(player.shuffle, isTrue);
      expect(player.repeat, RepeatMode.off);
      expect(find.byIcon(Icons.shuffle_rounded), findsWidgets);
      expect(decorationOf('随机播放').color, isNot(equals(decorationOf('顺序播放').color)));

      // Tap 顺序播放 -> back to sequential.
      await tester.tap(find.byKey(const ValueKey('queue-mode-顺序播放')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      });
      await tester.pump(const Duration(milliseconds: 300));
      expect(player.shuffle, isFalse);
      expect(player.repeat, RepeatMode.off);
      // Let the mode-change snack bar timer finish before the test ends.
      await tester.pump(const Duration(seconds: 6));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    });

    testWidgets('compact player supports full-screen swipe to lyrics and back, without backdrop blur', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        await player.playQueue([lyricTrack]);
        player.dismissError();
      });

      await tester.pumpWidget(wrap(const NowPlayingScreen()));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('np-cover')), findsOneWidget);
      expect(find.byType(AnimatedLyricsView), findsNothing);

      // Swipe left on the player page (not just the cover) to open lyrics.
      await tester.fling(find.byKey(const ValueKey('np-cover')), const Offset(-300, 0), 1400);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(AnimatedLyricsView), findsOneWidget);
      // The lyrics page no longer uses a live full-screen BackdropFilter.
      expect(find.byType(BackdropFilter), findsNothing);

      // Swipe right from anywhere on the lyrics page to return to the cover page.
      await tester.fling(find.byType(AnimatedLyricsView), const Offset(300, 0), 1400);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(AnimatedLyricsView), findsNothing);
      expect(find.byKey(const ValueKey('np-cover')), findsOneWidget);
    });
  });
}
