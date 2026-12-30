// Visual capture for the phone layout. Not part of the normal unit test
// suite. Run explicitly:
//   flutter test tool/visual/phone_capture_test.dart --update-goldens
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/app.dart';
import 'package:local_music/models/app_settings.dart';
import 'package:local_music/services/download_controller.dart';
import 'package:local_music/services/library_controller.dart';
import 'package:local_music/services/listen_together_controller.dart';
import 'package:local_music/services/online_controller.dart';
import 'package:local_music/services/player_controller.dart';
import 'package:local_music/services/recommend_controller.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/source_controller.dart';
import 'package:local_music/services/stats_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:local_music/widgets/queue_drawer.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  var any = false;
  for (final path in paths) {
    final file = File(path);
    if (await file.exists()) {
      final bytes = await file.readAsBytes();
      loader.addFont(Future.value(ByteData.sublistView(Uint8List.fromList(bytes))));
      any = true;
    }
  }
  if (any) await loader.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late SettingsController settings;
  late ListeningStatsController stats;
  late LibraryController library;
  late SourceController sources;
  late PlayerController player;
  late DownloadController download;
  late RecommendController recommend;
  late OnlineController online;
  late ListenTogetherController together;

  setUpAll(() async {
    const fonts = 'D:/ConfigureEnvironment/Flutter/flutter_windows_3.27.4-stable/flutter/bin/cache/artifacts/material_fonts';
    await _loadFont('Roboto', ['$fonts/roboto-regular.ttf', '$fonts/roboto-medium.ttf', '$fonts/roboto-bold.ttf']);
    await _loadFont('MaterialIcons', ['$fonts/materialicons-regular.otf']);
    await _loadFont('Microsoft YaHei', ['C:/Windows/Fonts/msyh.ttc', 'C:/Windows/Fonts/msyhbd.ttc']);
  });

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('lune_phone_');
    final storage = StorageService(overrideRoot: temp);
    await storage.init();

    settings = SettingsController(storage);
    await settings.init();
    stats = ListeningStatsController(storage);
    await stats.init();
    library = LibraryController(storage);
    await library.init();

    final audioDir = Directory(p.join(temp.path, 'audio'));
    await audioDir.create(recursive: true);
    const names = ['晴天', '稻香', '花海', '夜曲', '青花瓷', '海阔天空', '七里香', '夜空中最亮的星'];
    final paths = <String>[];
    for (var i = 0; i < names.length; i++) {
      final dest = p.join(audioDir.path, '${names[i]}.mp3');
      await File(p.join('test', 'fixtures', 'sample.mp3')).copy(dest);
      paths.add(dest);
    }
    await library.importFiles(paths);
    final tracks = library.localTracks;
    if (tracks.isNotEmpty) {
      await library.addFavorites(tracks.take(4).toList());
      await library.importPlaylistTracks(name: '夜晚漫游', description: '月光下的安静时刻', tracks: tracks.take(5).toList());
      await library.importPlaylistTracks(name: '通勤路上', description: '路上听点轻快的', tracks: tracks.skip(2).take(4).toList());
      for (var i = 0; i < tracks.length; i++) {
        final t = tracks[i];
        final plays = 6 - (i ~/ 2);
        for (var k = 0; k < plays.clamp(1, 6); k++) {
          stats.recordPlay(t);
        }
        for (var s = 0; s < 40; s++) {
          stats.addListeningSecond(t);
        }
      }
    }

    sources = SourceController(storage);
    await sources.init();

    final local = library.sortedLocal(LibrarySort.recent);
    await storage.writeMap('player.json', {
      'queue': local.map((e) => e.toJson()).toList(),
      'index': 1,
      'positionMs': 72000,
      'repeat': 'all',
      'shuffle': false,
    });
    player = PlayerController(storage, settings: settings, stats: stats);
    await player.init();
    download = DownloadController(settings: settings, sources: sources, library: library);
    await download.init();
    recommend = RecommendController(sources);
    online = OnlineController(settings, library);
    together = ListenTogetherController(online: online, player: player);
  });

  tearDown(() async {
    together.dispose();
    online.dispose();
    recommend.dispose();
    download.dispose();
    library.dispose();
    sources.dispose();
    player.dispose();
    settings.closeDatabase();
    settings.dispose();
    stats.dispose();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  Future<void> boot(WidgetTester tester, {Size size = const Size(390, 844), bool dark = false}) async {
    await settings.setThemeMode(dark ? AppThemeMode.dark : AppThemeMode.light);
    tester.view.physicalSize = size * 2.0;
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsController>.value(value: settings),
          ChangeNotifierProvider<ListeningStatsController>.value(value: stats),
          ChangeNotifierProvider<LibraryController>.value(value: library),
          ChangeNotifierProvider<SourceController>.value(value: sources),
          ChangeNotifierProvider<PlayerController>.value(value: player),
          ChangeNotifierProvider<DownloadController>.value(value: download),
          ChangeNotifierProvider<RecommendController>.value(value: recommend),
          ChangeNotifierProvider<OnlineController>.value(value: online),
          ChangeNotifierProvider<ListenTogetherController>.value(value: together),
        ],
        child: const LuneApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> shot(WidgetTester tester, String name, {int settle = 450}) async {
    await tester.pump(Duration(milliseconds: settle));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
  }

  testWidgets('capture phone layouts', (tester) async {
    await boot(tester);
    await shot(tester, 'phone_home');

    await tester.tap(find.text('搜索').first);
    await tester.pump(const Duration(milliseconds: 350));
    await shot(tester, 'phone_search');

    // With a query showing local + history results.
    await tester.enterText(find.byType(TextField).first, '晴天');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await shot(tester, 'phone_search_results');

    await tester.tap(find.text('我的').first);
    await tester.pump(const Duration(milliseconds: 350));
    await shot(tester, 'phone_profile');
  });

  testWidgets('capture queue panel', (tester) async {
    await boot(tester);
    final ctx = tester.element(find.byType(Scaffold).first);
    // ignore: unawaited_futures
    openQueueDrawer(ctx);
    await tester.pump(const Duration(milliseconds: 500));
    await shot(tester, 'phone_queue');
  });

  testWidgets('capture dark layouts', (tester) async {
    await boot(tester, dark: true);
    await shot(tester, 'phone_home_dark');
    await tester.tap(find.text('我的').first);
    await tester.pump(const Duration(milliseconds: 350));
    await shot(tester, 'phone_profile_dark');
  });
}
