import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/app_settings.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/screens/mini_player_settings_screen.dart';
import 'package:local_music/screens/now_playing_screen.dart';
import 'package:local_music/services/download_controller.dart';
import 'package:local_music/services/library_controller.dart';
import 'package:local_music/services/listen_together_controller.dart';
import 'package:local_music/services/online_controller.dart';
import 'package:local_music/services/player_controller.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/source_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:local_music/widgets/mini_player.dart';
import 'package:provider/provider.dart';

import 'support/seed.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.just_audio.methods'),
    (call) async => call.method == 'init' ? null : <String, dynamic>{},
  );

  late Directory temp;
  late StorageService storage;
  late SettingsController settings;
  late LibraryController library;
  late PlayerController player;
  late OnlineController online;
  late ListenTogetherController together;
  late DownloadController download;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('lune_v55_');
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
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  }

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

  const sampleTrack = Track(
    id: 'v55_track',
    title: '如果可以',
    artist: '韦礼安',
    album: '如果可以',
    durationMs: 264000,
    filePath: kSampleAudioPath,
    origin: TrackOrigin.local,
  );

  group('Mini player settings (second-level page + live preview)', () {
    test('control scale defaults to 100% and persists across restarts', () async {
      expect(settings.miniPlayerControlScale, 1.0);
      await settings.setMiniPlayerControlScale(1.35);
      expect(settings.miniPlayerControlScale, 1.35);

      final reloaded = SettingsController(storage);
      await reloaded.init();
      expect(reloaded.miniPlayerControlScale, 1.35);
      // Out-of-range values are clamped.
      await reloaded.setMiniPlayerControlScale(9);
      expect(reloaded.miniPlayerControlScale, 1.4);
      await reloaded.closeDatabase();
      reloaded.dispose();
    });

    testWidgets('page shows live preview, style options and control-size slider', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(wrap(const MiniPlayerSettingsScreen()));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      expect(find.text('迷你播放器'), findsOneWidget);
      expect(find.text('实时预览'), findsOneWidget);
      expect(find.text('播放器样式'), findsOneWidget);
      expect(find.text('控件大小'), findsOneWidget);
      // Demo track is previewed even when nothing is playing.
      expect(find.text('如果可以'), findsWidgets);
      expect(find.text('韦礼安'), findsWidgets);
      for (final style in MiniPlayerStyle.values) {
        expect(find.text(style.label), findsOneWidget, reason: style.name);
      }

      // Switching style updates the live preview and persists.
      await tester.ensureVisible(find.text('霓虹沉浸'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('霓虹沉浸'));
      await settle(tester);
      expect(settings.miniPlayerStyle, MiniPlayerStyle.neon);
      expect(tester.takeException(), isNull);

      // Moving the slider updates the preview control size in real time.
      await tester.ensureVisible(find.byType(Slider));
      await tester.pumpAndSettle();
      final before = tester.widget<Icon>(find.byIcon(Icons.pause_rounded).first).size!;
      await tester.runAsync(() async {
        await settings.setMiniPlayerControlScale(1.4);
      });
      await tester.pump(const Duration(milliseconds: 150));
      final after = tester.widget<Icon>(find.byIcon(Icons.pause_rounded).first).size!;
      expect(after, greaterThan(before));
      expect(find.text('140%'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('mini player controls follow the saved scale', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        await settings.setMiniPlayerControlScale(1.0);
      });
      await tester.pumpWidget(wrap(Scaffold(
        body: const SizedBox.shrink(),
        bottomNavigationBar: MiniPlayer(onOpen: () {}, previewTrack: sampleTrack),
      )));
      await tester.pump(const Duration(milliseconds: 80));
      final normal = tester.getSize(find.byIcon(Icons.skip_next_rounded)).width;

      await tester.runAsync(() async {
        await settings.setMiniPlayerControlScale(1.3);
      });
      await tester.pump(const Duration(milliseconds: 80));
      final scaled = tester.getSize(find.byIcon(Icons.skip_next_rounded)).width;
      expect(scaled, greaterThan(normal));
      expect(tester.takeException(), isNull);
    });
  });

  group('Now playing compact layout alignment', () {
    testWidgets('cover sits below the top bar with balanced spacing and no overflow', (tester) async {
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

      final screen = tester.getRect(find.byType(NowPlayingScreen));
      final topbar = tester.getRect(find.byKey(const ValueKey('np-topbar')));
      final cover = tester.getRect(find.byKey(const ValueKey('np-cover')));
      final actions = tester.getRect(find.byKey(const ValueKey('np-actions')));
      final scrubber = tester.getRect(find.byKey(const ValueKey('np-scrubber')));
      final controls = tester.getRect(find.byKey(const ValueKey('np-controls')));

      // Vertical order is preserved: top bar → cover → actions → scrubber → controls.
      expect(cover.top, greaterThan(topbar.bottom));
      expect(actions.top, greaterThan(cover.bottom));
      expect(scrubber.top, greaterThan(actions.bottom));
      expect(controls.top, greaterThan(scrubber.bottom));

      // Cover is not pinned directly under the top bar (the old layout bug).
      final topGap = cover.top - topbar.bottom;
      expect(topGap, greaterThanOrEqualTo(20));
      expect(topGap, lessThanOrEqualTo(80));

      // Controls stay above the bottom edge with breathing room, not glued to it.
      final bottomGap = screen.bottom - controls.bottom;
      expect(bottomGap, greaterThanOrEqualTo(40));
      expect(bottomGap, lessThanOrEqualTo(140));

      // The gap between actions and scrubber no longer swallows the page.
      expect(scrubber.top - actions.bottom, lessThanOrEqualTo(90));
      expect(controls.top - scrubber.bottom, greaterThanOrEqualTo(8));

      // Cover centre stays in the upper-middle area like the reference.
      final coverCenterRatio = (cover.center.dy - screen.top) / screen.height;
      expect(coverCenterRatio, greaterThan(0.25));
      expect(coverCenterRatio, lessThan(0.36));
    });

    testWidgets('layout stays inside the screen when the error card is shown', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        await player.playQueue([sampleTrack]);
      });
      // Keep the failure state (do not dismiss) so the error card is rendered.
      await tester.pumpWidget(wrap(const NowPlayingScreen()));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      final screen = tester.getRect(find.byType(NowPlayingScreen));
      final cover = tester.getRect(find.byKey(const ValueKey('np-cover')));
      final actions = tester.getRect(find.byKey(const ValueKey('np-actions')));
      final controls = tester.getRect(find.byKey(const ValueKey('np-controls')));
      expect(actions.top, greaterThan(cover.bottom));
      expect(controls.top, greaterThan(actions.bottom));
      expect(controls.bottom, lessThanOrEqualTo(screen.bottom));
    });
  });
}
