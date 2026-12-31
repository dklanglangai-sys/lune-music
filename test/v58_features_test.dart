import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/app_settings.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/screens/now_playing_screen.dart';
import 'package:local_music/screens/recent_plays_screen.dart';
import 'package:local_music/services/atomic_island_service.dart';
import 'package:local_music/services/cover_palette.dart';
import 'package:local_music/services/download_controller.dart';
import 'package:local_music/services/library_controller.dart';
import 'package:local_music/services/listen_together_controller.dart';
import 'package:local_music/services/online_controller.dart';
import 'package:local_music/services/player_controller.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/source_controller.dart';
import 'package:local_music/services/stats_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:local_music/theme/app_theme.dart';
import 'package:local_music/widgets/animated_lyrics.dart';
import 'package:provider/provider.dart';

import 'support/seed.dart';

Uint8List _rgbaPixels(int r, int g, int b, {int count = 400}) {
  final out = Uint8List(count * 4);
  for (var i = 0; i < count; i++) {
    out[i * 4] = r;
    out[i * 4 + 1] = g;
    out[i * 4 + 2] = b;
    out[i * 4 + 3] = 255;
  }
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.just_audio.methods'),
    (call) async => call.method == 'init' ? null : <String, dynamic>{},
  );

  group('5.8.0 cover palette extraction', () {
    test('monochrome artwork falls back to the cinematic blue-purple palette', () {
      final white = CoverPaletteExtractor.paletteFromPixels(_rgbaPixels(250, 250, 250));
      final black = CoverPaletteExtractor.paletteFromPixels(_rgbaPixels(8, 8, 10));
      final grey = CoverPaletteExtractor.paletteFromPixels(_rgbaPixels(128, 130, 132));
      expect(white, same(CoverPalette.fallback));
      expect(black, same(CoverPalette.fallback));
      expect(grey, same(CoverPalette.fallback));

      final fb = CoverPalette.fallback;
      expect(fb.primary.b, greaterThan(fb.primary.r)); // blue-violet leaning
      expect(fb.night.computeLuminance(), lessThan(0.02));
      expect(fb.night.computeLuminance(), lessThan(fb.deep.computeLuminance()));
    });

    test('vivid cover colours drive a deep, readable cinematic palette', () {
      final red = CoverPaletteExtractor.paletteFromPixels(_rgbaPixels(214, 44, 52));
      final redHue = HSLColor.fromColor(red.primary).hue;
      expect(redHue < 24 || redHue > 336, isTrue, reason: 'red hue=$redHue');
      expect(HSLColor.fromColor(red.primary).saturation, greaterThanOrEqualTo(0.48));
      expect(HSLColor.fromColor(red.primary).lightness, inInclusiveRange(0.55, 0.72));
      expect(red.night.computeLuminance(), lessThan(0.02));
      expect(red.deep.computeLuminance(), lessThan(0.08));
      expect(red.deep.computeLuminance(), greaterThan(red.night.computeLuminance()));
      expect(red.primary.computeLuminance(), greaterThan(red.deep.computeLuminance()));

      final blue = CoverPaletteExtractor.paletteFromPixels(_rgbaPixels(32, 92, 220));
      final blueHue = HSLColor.fromColor(blue.primary).hue;
      expect(blueHue, inInclusiveRange(200, 260));
      expect(blue.night.computeLuminance(), lessThan(0.02));
    });
  });

  group('5.8.0 atomic island uses the system capability only', () {
    test('capability detection is safe when no native handler exists', () async {
      // No platform channel handler in tests → treated as unsupported, no throw.
      expect(await AtomicIslandService.isSupported(), isFalse);
    });
  });

  group('5.8.0 immersive player + recent plays', () {
    late Directory temp;
    late StorageService storage;
    late SettingsController settings;
    late LibraryController library;
    late PlayerController player;
    late OnlineController online;
    late ListenTogetherController together;
    late DownloadController download;
    late ListeningStatsController stats;

    const sampleTrack = Track(
      id: 'v58_track',
      title: '如果可以',
      artist: '韦礼安',
      album: '如果可以',
      durationMs: 264000,
      filePath: kSampleAudioPath,
      origin: TrackOrigin.local,
    );

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_v58_');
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
      stats = ListeningStatsController(storage);
      stats.clock = () => DateTime(2026, 12, 31, 12);
      await stats.init();
    });

    tearDown(() async {
      stats.dispose();
      download.dispose();
      together.dispose();
      online.dispose();
      player.dispose();
      await library.closeDatabase();
      await settings.closeDatabase();
      library.dispose();
      settings.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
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
          ChangeNotifierProvider<ListeningStatsController>.value(value: stats),
        ],
        child: MaterialApp(home: child),
      );
    }

    Future<void> prepare(WidgetTester tester, {required Size size}) async {
      tester.view.physicalSize = Size(size.width * 3, size.height * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await settings.setImmersivePlayback(true);
        await player.playQueue([sampleTrack]);
        player.dismissError();
      });
    }

    testWidgets('landscape: cinematic layout, four controls only, lyric panel toggles', (tester) async {
      await prepare(tester, size: const Size(844, 390));
      await tester.pumpWidget(wrap(const NowPlayingScreen()));
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);

      expect(find.byKey(const ValueKey('immersive-topbar')), findsOneWidget);
      expect(find.byKey(const ValueKey('immersive-cover')), findsOneWidget);
      expect(find.byKey(const ValueKey('immersive-title')), findsOneWidget);
      expect(find.byKey(const ValueKey('immersive-scrubber')), findsOneWidget);
      expect(find.byKey(const ValueKey('immersive-controls')), findsOneWidget);
      expect(find.text('如果可以'), findsWidgets);

      final screen = tester.getRect(find.byType(NowPlayingScreen));
      final coverArt = tester.getRect(find.byKey(const ValueKey('immersive-cover-art')));
      final title = tester.getRect(find.byKey(const ValueKey('immersive-title')));
      final scrubber = tester.getRect(find.byKey(const ValueKey('immersive-scrubber')));
      final controls = tester.getRect(find.byKey(const ValueKey('immersive-controls')));

      // Square cover on the left, track info on the right of it.
      expect((coverArt.width - coverArt.height).abs(), lessThan(1.0));
      expect(coverArt.center.dx, lessThan(screen.width / 2));
      expect(title.left, greaterThanOrEqualTo(coverArt.right));
      expect(scrubber.top, greaterThanOrEqualTo(coverArt.bottom - 1));
      expect(controls.top, greaterThanOrEqualTo(scrubber.bottom - 1));
      expect(controls.bottom, lessThanOrEqualTo(screen.bottom));

      // Exactly four controls: 上一首 · 播放/暂停 · 下一首 · 收藏.
      final controlsRow = find.byKey(const ValueKey('immersive-controls'));
      expect(find.descendant(of: controlsRow, matching: find.byIcon(Icons.skip_previous_rounded)), findsOneWidget);
      expect(find.descendant(of: controlsRow, matching: find.byIcon(Icons.skip_next_rounded)), findsOneWidget);
      expect(find.descendant(of: controlsRow, matching: find.byIcon(Icons.favorite_border_rounded)), findsOneWidget);
      expect(
        find.byIcon(Icons.pause_rounded).evaluate().isNotEmpty || find.byIcon(Icons.play_arrow_rounded).evaluate().isNotEmpty,
        isTrue,
      );
      // Removed controls: download, queue, more, share, shuffle, repeat.
      expect(find.descendant(of: controlsRow, matching: find.byIcon(Icons.download_rounded)), findsNothing);
      expect(find.descendant(of: controlsRow, matching: find.byIcon(Icons.check_circle_rounded)), findsNothing);
      expect(find.descendant(of: controlsRow, matching: find.byIcon(Icons.queue_music_rounded)), findsNothing);
      expect(find.descendant(of: controlsRow, matching: find.byIcon(Icons.more_horiz_rounded)), findsNothing);

      // Forbidden entries / duplicates on the playback page.
      expect(find.text('导出'), findsNothing);
      expect(find.byIcon(Icons.ios_share_rounded), findsNothing);
      expect(find.byIcon(Icons.share_rounded), findsNothing);
      expect(find.byIcon(Icons.shuffle_rounded), findsNothing);
      expect(find.byIcon(Icons.repeat_rounded), findsNothing);
      expect(find.byIcon(Icons.repeat_one_rounded), findsNothing);

      // Lyrics hidden by default; the "词" button opens exactly one panel.
      // Motion defaults to off, so the switch is immediate (no animation).
      expect(find.byType(AnimatedLyricsView), findsNothing);
      await tester.tap(find.byKey(const ValueKey('immersive-lyric-toggle')));
      await tester.pump();
      expect(find.byKey(const ValueKey('immersive-lyric-panel')), findsOneWidget);
      expect(find.byKey(const ValueKey('immersive-info')), findsNothing);
      expect(find.byType(AnimatedLyricsView), findsOneWidget);
      // Landscape keeps the cover visible while lyrics slide into the right side.
      expect(find.byKey(const ValueKey('immersive-cover')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('immersive-lyric-toggle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(AnimatedLyricsView), findsNothing);
      expect(find.byKey(const ValueKey('immersive-info')), findsOneWidget);
    });

    testWidgets('portrait: adapted vertical layout with a single lyric overlay', (tester) async {
      await prepare(tester, size: const Size(390, 844));
      await tester.pumpWidget(wrap(const NowPlayingScreen()));
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);

      final screen = tester.getRect(find.byType(NowPlayingScreen));
      final cover = tester.getRect(find.byKey(const ValueKey('immersive-cover-art')));
      final title = tester.getRect(find.byKey(const ValueKey('immersive-title')));
      final scrubber = tester.getRect(find.byKey(const ValueKey('immersive-scrubber')));
      final controls = tester.getRect(find.byKey(const ValueKey('immersive-controls')));

      {
        expect((cover.width - cover.height).abs(), lessThan(1.0));
        expect((cover.center.dx - screen.center.dx).abs(), lessThan(8));
        expect(title.top, greaterThan(cover.bottom));
        expect(scrubber.top, greaterThan(title.bottom));
        expect(controls.top, greaterThan(scrubber.bottom));
        expect(controls.bottom, lessThanOrEqualTo(screen.bottom));
        expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
        expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
        expect(find.byIcon(Icons.more_horiz_rounded), findsNothing);
        expect(find.byIcon(Icons.queue_music_rounded), findsNothing);
        expect(find.text('导出'), findsNothing);
      }

      // Opening lyrics replaces the content area: never two lyric views.
      expect(find.byType(AnimatedLyricsView), findsNothing);
      await tester.tap(find.byKey(const ValueKey('immersive-lyric-toggle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(AnimatedLyricsView), findsOneWidget);
      expect(find.byKey(const ValueKey('immersive-cover')), findsNothing);
      expect(find.byKey(const ValueKey('immersive-scrubber')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('immersive-lyric-toggle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(AnimatedLyricsView), findsNothing);
      expect(find.byKey(const ValueKey('immersive-cover')), findsOneWidget);
    });

    testWidgets('recent plays: tapping a blacklisted song opens the player and starts playback', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        stats.recordPlay(sampleTrack);
      });
      // Reproduces the old bug: playback was silently dropped for blocked songs.
      player.isBlacklisted = (_) => true;

      await tester.pumpWidget(wrap(const RecentPlaysScreen()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('如果可以'), findsWidgets);

      await tester.tap(find.text('如果可以').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(player.current?.id, sampleTrack.id);
      expect(find.byType(NowPlayingScreen), findsOneWidget);
      expect(find.text('还没有正在播放的歌曲'), findsNothing);

      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('now playing shows a friendly fallback instead of a black screen when nothing is playing', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(wrap(const NowPlayingScreen()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.text('还没有正在播放的歌曲'), findsOneWidget);
      expect(find.text('返回'), findsOneWidget);
    });

    testWidgets('compact player top bar no longer shows a queue button', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await player.playQueue([sampleTrack]);
        player.dismissError();
      });
      await tester.pumpWidget(wrap(const NowPlayingScreen()));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      final topbar = find.byKey(const ValueKey('np-topbar'));
      expect(topbar, findsOneWidget);
      expect(find.descendant(of: topbar, matching: find.byIcon(Icons.queue_music_rounded)), findsNothing);
      expect(find.descendant(of: topbar, matching: find.byIcon(Icons.fullscreen_rounded)), findsOneWidget);
    });

    testWidgets('lyrics page opens without freezing (no recursive color getter crash)', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await player.playQueue([sampleTrack]);
        player.dismissError();
      });
      await tester.pumpWidget(wrap(const NowPlayingScreen()));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('歌词'));
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
      }
      expect(find.byType(AnimatedLyricsView), findsOneWidget);
    });

    test('immersive motion is opt-in and defaults to off', () async {
      expect(settings.immersiveAnimationStyle, ImmersiveAnimationStyle.off);
      await settings.setImmersiveAnimationStyle(ImmersiveAnimationStyle.slide);
      expect(settings.immersiveAnimationStyle, ImmersiveAnimationStyle.slide);
      final reloaded = SettingsController(storage);
      await reloaded.init();
      expect(reloaded.immersiveAnimationStyle, ImmersiveAnimationStyle.slide);
      await reloaded.setImmersiveAnimationStyle(ImmersiveAnimationStyle.off);
      await reloaded.closeDatabase();
      reloaded.dispose();
    });

    testWidgets('recent plays renders in dark theme without the gradient crash', (tester) async {
      AppColors.apply(dark: true, accentId: 'purple');
      addTearDown(() => AppColors.apply(dark: false, accentId: 'purple'));
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        stats.recordPlay(sampleTrack);
      });
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsController>.value(value: settings),
          ChangeNotifierProvider<ListeningStatsController>.value(value: stats),
          ChangeNotifierProvider<LibraryController>.value(value: library),
          ChangeNotifierProvider<PlayerController>.value(value: player),
          ChangeNotifierProvider<DownloadController>.value(value: download),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const RecentPlaysScreen(),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      expect(find.text('最近播放'), findsWidgets);
      expect(find.text('最近播放 · 1 首'), findsOneWidget);
      expect(find.text('如果可以'), findsOneWidget);
      expect(find.text('“音乐，记录每一个动人的瞬间”'), findsOneWidget);
    });
  });
}
