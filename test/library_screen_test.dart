import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/app_settings.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/screens/library_screen.dart';
import 'package:local_music/screens/widget_settings_screen.dart';
import 'package:local_music/services/library_controller.dart';
import 'package:local_music/services/listen_together_controller.dart';
import 'package:local_music/services/online_controller.dart';
import 'package:local_music/services/player_controller.dart';
import 'package:local_music/services/settings_controller.dart';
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

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('lune_library_ui_');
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
  });

  tearDown(() async {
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
      ],
      child: MaterialApp(home: child),
    );
  }

  testWidgets('library page renders immersive header, search, tabs and song rows', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      await library.importFiles([kSampleAudioPath]);
    });
    await tester.pumpWidget(wrap(const LibraryScreen()));
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    expect(find.text('本地音乐'), findsOneWidget);
    expect(find.text('播放全部'), findsOneWidget);
    expect(find.text('歌曲'), findsOneWidget);
    expect(find.text('专辑'), findsOneWidget);
    expect(find.text('歌手'), findsOneWidget);
    expect(find.text('导入'), findsOneWidget);

    // Switch tabs and make sure the responsive grids render without overflow.
    await tester.tap(find.text('专辑'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('歌手'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('library empty state and wide layout render cleanly', (tester) async {
    tester.view.physicalSize = const Size(1180 * 2, 820 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(wrap(const LibraryScreen()));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text('曲库里还没有音乐'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('every mini player style exposes queue, previous, play and next controls', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const track = Track(
      id: 'mini_t',
      title: '测试歌曲',
      artist: '测试歌手',
      album: '测试专辑',
      durationMs: 180000,
      filePath: kSampleAudioPath,
      origin: TrackOrigin.local,
    );
    await tester.runAsync(() async {
      await player.playQueue([track]);
    });

    for (final style in MiniPlayerStyle.values) {
      await tester.runAsync(() async {
        await settings.setMiniPlayerStyle(style);
      });
      await tester.pumpWidget(wrap(Scaffold(
        body: const SizedBox.shrink(),
        bottomNavigationBar: MiniPlayer(onOpen: () {}, forceDark: true),
      )));
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.takeException(), isNull, reason: 'style ${style.name}');
      expect(find.byIcon(Icons.queue_music_rounded), findsOneWidget, reason: 'style ${style.name}');
      expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget, reason: 'style ${style.name}');
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget, reason: 'style ${style.name}');
      final playOrPause = find.byIcon(Icons.pause_rounded).evaluate().isNotEmpty ||
          find.byIcon(Icons.play_arrow_rounded).evaluate().isNotEmpty;
      expect(playOrPause, isTrue, reason: 'style ${style.name}');
      expect(find.text('测试歌曲'), findsOneWidget, reason: 'style ${style.name}');
    }
  });

  testWidgets('widget settings opens as its own page with preview and options', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(wrap(const WidgetSettingsScreen()));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    expect(find.text('桌面主控件'), findsWidgets);
    expect(find.text('布局样式'), findsOneWidget);
    expect(find.text('控件尺寸'), findsOneWidget);
    expect(find.text('固定到桌面'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
