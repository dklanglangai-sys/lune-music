import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'app_info.dart';
import 'models/source.dart';
import 'widgets/common.dart';
import 'services/artwork_loader.dart';
import 'services/atomic_island_service.dart';
import 'services/cache_manager.dart';
import 'services/database_service.dart';
import 'services/desktop_lyric_service.dart';
import 'services/download_controller.dart';
import 'services/error_log_service.dart';
import 'services/library_controller.dart';
import 'services/listen_together_controller.dart';
import 'services/media_session_service.dart';
import 'services/online_controller.dart';
import 'services/player_controller.dart';
import 'services/recommend_controller.dart';
import 'services/settings_controller.dart';
import 'services/source_controller.dart';
import 'services/stats_controller.dart';
import 'services/storage_service.dart';

Future<void> _warmUp(String name, Future<void> Function() task) async {
  try {
    await task();
  } catch (e, st) {
    debugPrint('startup $name failed: $e');
    ErrorLogService.usage('启动初始化失败：$name', detail: '$e\n$st', level: 'error');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: Colors.white,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  final storage = StorageService();
  await storage.init();

  // Persistent cover cache: covers load from disk next time the app starts.
  ArtworkLoader.instance.attachCacheDir(Directory('${storage.cacheDir.path}${Platform.pathSeparator}artwork'));

  final database = DatabaseService(storage);
  await database.init();

  // Atomic island is on by default when the system supports overlay capsules.
  final islandSupported = await AtomicIslandService.isSupported();
  final settings = SettingsController(storage, database: database, defaultAtomicIsland: islandSupported);
  await settings.init();
  settings.applyTheme(WidgetsBinding.instance.platformDispatcher.platformBrightness);

  // Opt-in system log (default off): initialised before the heavy services so
  // startup problems and uncaught errors are captured from the very start.
  final errorLogs = ErrorLogService(storage: storage, settings: settings);
  errorLogs.installCrashHandlers();
  final logsReady = errorLogs.init();
  ErrorLogService.usage('应用启动 · v${AppInfo.version}');
  // Device info is non-critical: fetch it in the background instead of
  // holding up the first frame on a platform channel round trip.
  unawaited(SystemInfo.load().then((info) {
    if (info.isEmpty) return;
    final model = '${info['manufacturer'] ?? ''} ${info['model'] ?? ''}'.trim();
    final release = info['androidRelease'] ?? '';
    final sdk = info['sdkInt'] ?? '';
    final label = [
      if (model.isNotEmpty) model,
      if (release.isNotEmpty) 'Android $release',
      if (sdk.isNotEmpty) 'SDK $sdk',
    ].join(' · ');
    ErrorLogService.usage('运行环境', detail: label);
  }).catchError((_) {}));

  final stats = ListeningStatsController(storage);
  final library = LibraryController(storage, database: database);
  final sources = SourceController(storage);
  // Keep the resolver timeout in sync with the user's「等待加载秒数」setting.
  void syncResolveTimeout() {
    sources.resolveTimeout = Duration(seconds: settings.loadTimeoutSeconds);
  }

  syncResolveTimeout();
  settings.addListener(syncResolveTimeout);

  final cache = CacheManager(settings: settings, storage: storage);

  final player = PlayerController(storage, settings: settings, stats: stats);
  player.cache = cache;
  player.resolver = (track) async => (await sources.resolveTrack(track)).audio;
  // 播放歌单 / 队列里的在线歌曲时，优先使用本地已下载或曲库里的同一首歌，
  // 找不到本地文件才去请求外部音源。
  player.localFallback = (track) {
    if (track.isLocal) return null;
    for (final local in library.localTracks) {
      final path = local.filePath;
      if (path == null || path.isEmpty) continue;
      if (!DownloadController.sameSongLoose(local, track)) continue;
      if (!File(path).existsSync()) continue;
      return ResolvedAudio(
        url: Uri.file(path).toString(),
        lyric: local.lyric,
        translation: local.translation,
        artworkUrl: local.artworkUrl,
        quality: 'local',
        resolvedBy: '本地下载优先',
      );
    }
    return null;
  };
  player.lyricFetcher = (track, audio) => sources.fetchLyric(track, audio: audio);
  player.artworkFetcher = sources.fetchArtwork;
  player.isBlacklisted = library.isBlacklisted;
  player.onTrackPlayStarted = (trackId) {
    unawaited(library.recordPlayIncrement(trackId).then<void>((_) {}, onError: (_) {}));
  };
  player.confirmDuplicateQueueAdd = (track) async {
    final ctx = LuneApp.rootKey.currentContext;
    if (ctx == null) return true;
    return showConfirmDialog(
      ctx,
      title: '队列里已有同名歌曲',
      message: '「${track.title} - ${track.artist}」已在播放队列中，仍要继续加入吗？',
      confirmLabel: '继续加入',
    );
  };

  final download = DownloadController(settings: settings, sources: sources, library: library);
  final recommend = RecommendController(sources);
  final online = OnlineController(settings, library);
  final together = ListenTogetherController(online: online, player: player);

  // Desktop lyric overlay (Android): pushes current lyric lines + style.
  final desktopLyric = DesktopLyricBridge(player: player, settings: settings);

  // Warm up independent services in parallel so startup waits for the slowest
  // one instead of the sum of all of them.
  await Future.wait<void>([
    _warmUp('系统日志', () => logsReady),
    _warmUp('听歌统计', stats.init),
    _warmUp('本地曲库', library.init),
    _warmUp('数据源', sources.init),
    _warmUp('缓存', cache.init),
    _warmUp('播放器', player.init),
    _warmUp('下载记录', download.init),
    _warmUp('媒体会话', MediaSessionService.instance.init),
    _warmUp('桌面歌词', desktopLyric.init),
  ]);

  final nowPlayingBridge = NowPlayingBridge(player: player, settings: settings, library: library)..start();

  AppLifecycleListener(
    onResume: () {
      ErrorLogService.usage('应用回到前台');
      unawaited(desktopLyric.onResume());
      unawaited(player.onAppResumed());
    },
    onPause: () => ErrorLogService.usage('应用进入后台'),
    onDetach: () {
      desktopLyric.dispose();
      nowPlayingBridge.dispose();
    },
  );

  // Optional "play on launch": resume the restored queue only when the user
  // explicitly enabled it in settings (default off).
  if (settings.autoPlayOnLaunch) {
    await player.resume();
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsController>.value(value: settings),
        ChangeNotifierProvider<ListeningStatsController>.value(value: stats),
        ChangeNotifierProvider<LibraryController>.value(value: library),
        ChangeNotifierProvider<SourceController>.value(value: sources),
        ChangeNotifierProvider<PlayerController>.value(value: player),
        ChangeNotifierProvider<CacheManager>.value(value: cache),
        ChangeNotifierProvider<DownloadController>.value(value: download),
        ChangeNotifierProvider<RecommendController>.value(value: recommend),
        ChangeNotifierProvider<OnlineController>.value(value: online),
        ChangeNotifierProvider<ListenTogetherController>.value(value: together),
        ChangeNotifierProvider<ErrorLogService>.value(value: errorLogs),
      ],
      child: const LuneApp(),
    ),
  );
}
