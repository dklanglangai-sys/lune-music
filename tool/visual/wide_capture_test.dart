// Visual capture for the wide (desktop/tablet) layout. Not part of the normal
// unit test suite. Run explicitly:
//   flutter test tool/visual/wide_capture_test.dart --update-goldens
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/app.dart';
import 'package:local_music/models/source.dart';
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
    temp = await Directory.systemTemp.createTemp('lune_wide_');
    final storage = StorageService(overrideRoot: temp);
    await storage.init();

    settings = SettingsController(storage);
    await settings.init();
    stats = ListeningStatsController(storage);
    await stats.init();
    library = LibraryController(storage);
    await library.init();
    await library.importFiles([p.join('test', 'fixtures', 'sample.mp3')]);

    final entries = [
      SourceEntry(
        id: 'mf_lune_demo',
        format: SourceFormat.musicfree,
        name: 'Lune 示例音源',
        author: 'Lune',
        version: '1.0.0',
        description: '离线演示 MusicFree 插件协议：搜索、取链与歌词。',
        fileName: 'lune_demo_musicfree.js',
        enabled: true,
        importedAtMs: DateTime.now().millisecondsSinceEpoch,
        sizeBytes: 5222,
        searchTypes: const ['music', 'playlist', 'album'],
        methods: const ['search', 'getMediaSource', 'getMusicInfo', 'getLyric'],
        lastCheckedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
      SourceEntry(
        id: 'lx_lune_demo',
        format: SourceFormat.lx,
        name: '星海音乐源',
        author: '万去了了 / 科学大魔王',
        version: 'v3.2.23',
        description: 'GDAPI | 聚合 | 全平台支持 24bit FLAC；LXMUSIC 事件协议自定义源。',
        fileName: 'xinghai_lx.js',
        enabled: true,
        importedAtMs: DateTime.now().millisecondsSinceEpoch,
        sizeBytes: 25535,
        methods: const ['request'],
        lxSources: const [
          LxSourceInfo(key: 'wy', name: '网易云音乐', actions: ['musicUrl', 'lyric', 'pic'], qualitys: ['128k', '320k', 'flac', 'hires', 'atmos', 'master']),
          LxSourceInfo(key: 'tx', name: 'QQ音乐', actions: ['musicUrl', 'lyric', 'pic'], qualitys: ['128k', '320k', 'flac']),
          LxSourceInfo(key: 'kg', name: '酷狗音乐', actions: ['musicUrl', 'lyric', 'pic'], qualitys: ['128k', '320k', 'flac']),
          LxSourceInfo(key: 'kw', name: '酷我音乐', actions: ['musicUrl', 'lyric', 'pic'], qualitys: ['128k', '320k', 'flac']),
          LxSourceInfo(key: 'mg', name: '咪咕音乐', actions: ['musicUrl', 'lyric', 'pic'], qualitys: ['128k', '320k', 'flac']),
          LxSourceInfo(key: 'qs', name: '汽水音乐', actions: ['musicUrl', 'lyric', 'pic'], qualitys: ['128k', '320k', 'flac']),
        ],
      ),
      SourceEntry(
        id: 'mf_xiaoqiu',
        format: SourceFormat.musicfree,
        name: '小秋音乐',
        author: 'Huibq',
        version: '0.3.0',
        description: 'MusicFree 插件 · 支持搜索、专辑、歌手、榜单、歌单与歌词。',
        fileName: 'xiaoqiu.js',
        enabled: true,
        importedAtMs: DateTime.now().millisecondsSinceEpoch,
        sizeBytes: 16289,
        searchTypes: const ['music', 'album', 'sheet', 'artist', 'lyric'],
        methods: const ['search', 'getMediaSource', 'getLyric'],
        lastCheckedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
      SourceEntry(
        id: 'mf_xiaowo',
        format: SourceFormat.musicfree,
        name: '小蜗音乐',
        author: 'Huibq',
        version: '0.3.0',
        description: 'MusicFree 插件 · 支持搜索、专辑、歌手、榜单、歌单与歌词。',
        fileName: 'xiaowo.js',
        enabled: true,
        importedAtMs: DateTime.now().millisecondsSinceEpoch,
        sizeBytes: 16341,
        searchTypes: const ['music', 'album', 'sheet', 'artist'],
        methods: const ['search', 'getMediaSource', 'getMusicInfo', 'getLyric'],
      ),
      SourceEntry(
        id: 'mf_xiaoyun',
        format: SourceFormat.musicfree,
        name: '小芸音乐',
        author: 'Huibq',
        version: '0.3.0',
        description: 'MusicFree 插件 · 支持搜索、专辑、歌手、榜单、歌单与歌词。',
        fileName: 'xiaoyun.js',
        enabled: true,
        importedAtMs: DateTime.now().millisecondsSinceEpoch,
        sizeBytes: 19193,
        searchTypes: const ['music', 'album', 'sheet', 'artist', 'lyric'],
        methods: const ['search', 'getMediaSource', 'getMusicInfo', 'getLyric'],
      ),
    ];
    for (final e in entries) {
      await storage.writeSource(e.fileName, '// ${e.name}');
    }
    await storage.writeMap('sources.json', {
      'version': 1,
      'seeded': true,
      'entries': entries.map((e) => e.toJson()).toList(),
      'settings': {'preferLxFallback': 'true', 'defaultMfQuality': 'high', 'defaultLxQuality': '320k', 'autoSkipOnError': 'true'},
    });
    sources = SourceController(storage);
    await sources.init();

    final local = library.sortedLocal(LibrarySort.recent);
    await storage.writeMap('player.json', {
      'queue': local.map((e) => e.toJson()).toList(),
      'index': 1,
      'positionMs': 15000,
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
    settings.dispose();
    stats.dispose();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  testWidgets('capture wide layouts', (tester) async {
    tester.view.physicalSize = const Size(2880, 1800);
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
    await tester.pump(const Duration(milliseconds: 400));

    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 450));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
    }

    await shot('wide_home');

    await tester.tap(find.text('音乐').first);
    await tester.pump(const Duration(milliseconds: 300));
    await shot('wide_library');

    await tester.tap(find.text('搜索').first);
    await tester.pump(const Duration(milliseconds: 300));
    await shot('wide_search');

    await tester.tap(find.text('歌单').first);
    await tester.pump(const Duration(milliseconds: 300));
    await shot('wide_playlists');

    await tester.tap(find.text('我的').first);
    await tester.pump(const Duration(milliseconds: 300));
    await shot('wide_profile');

    await tester.tap(find.text('设置').first);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 350));
    await shot('wide_settings');
    await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 300));

    // Open Now Playing from the wide mini player.
    await tester.tap(find.text(player.current!.title).last, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 400));
    await shot('wide_now_playing');
  });
}
