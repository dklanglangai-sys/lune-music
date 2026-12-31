import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/app_settings.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/services/download_controller.dart';
import 'package:local_music/services/error_log_service.dart';
import 'package:local_music/services/library_controller.dart';
import 'package:local_music/services/player_controller.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/source_controller.dart';
import 'package:local_music/services/stats_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:local_music/theme/app_theme.dart';
import 'package:path/path.dart' as p;

import 'support/seed.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.just_audio.methods'),
    (call) async => call.method == 'init' ? null : <String, dynamic>{},
  );

  group('Download de-duplication', () {
    late Directory temp;
    late StorageService storage;
    late SettingsController settings;
    late LibraryController library;
    late DownloadController download;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_dedupe_');
      storage = StorageService(overrideRoot: temp);
      await storage.init();
      settings = SettingsController(storage);
      await settings.init();
      library = LibraryController(storage);
      await library.init();
      final sources = SourceController(storage);
      download = DownloadController(settings: settings, sources: sources, library: library);
      await download.init();
    });

    tearDown(() async {
      await library.closeDatabase();
      await settings.closeDatabase();
      library.dispose();
      settings.dispose();
      download.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('same song is matched by id or by title + artist for online tracks', () {
      const a = Track(id: 'a1', title: '晴天', artist: '周杰伦', album: '叶惠美', origin: TrackOrigin.online);
      const b = Track(id: 'b2', title: '晴天 ', artist: '周杰伦', album: '叶惠美', origin: TrackOrigin.online);
      const c = Track(id: 'c3', title: '晴天', artist: '别人', album: '叶惠美', origin: TrackOrigin.online);
      expect(DownloadController.sameSong(a, a), isTrue);
      expect(DownloadController.sameSong(a, b), isTrue);
      expect(DownloadController.sameSong(a, c), isFalse);
    });

    test('completed download blocks duplicates and keeps a single task row', () async {
      expect(await library.importFiles([kSampleAudioPath]), 1);
      final src = library.localTracks.first;
      final outDir = p.join(temp.path, 'exports');

      final first = await download.startDownload(src, directory: outDir);
      expect(first.status, DownloadStatus.completed, reason: first.error);
      expect(download.tasks.length, 1);

      // Duplicate check sees the completed task while its file exists.
      final dup = download.findDuplicateTask(src);
      expect(dup, isNotNull);
      expect(dup!.id, first.id);
      expect(download.duplicateMessage(dup), contains('已下载过'));

      // Starting again returns the same completed task — no new row or file.
      final second = await download.startDownload(src, directory: outDir);
      expect(second.id, first.id);
      expect(download.tasks.length, 1);
      expect(File(first.filePath!).existsSync(), isTrue);

      // If the exported file was removed, the same record is reused to re-export.
      await File(first.filePath!).delete();
      expect(download.findDuplicateTask(src), isNull);
      final third = await download.startDownload(src, directory: outDir);
      expect(third.id, first.id);
      expect(third.status, DownloadStatus.completed, reason: third.error);
      expect(download.tasks.length, 1);
    });
  });

  group('Leaderboard data (tracks / artists / albums)', () {
    test('aggregates album ranking and all-time totals', () async {
      final temp = await Directory.systemTemp.createTemp('lune_stats_v53_');
      final storage = StorageService(overrideRoot: temp);
      await storage.init();
      final stats = ListeningStatsController(storage);
      await stats.init();
      const trackA = Track(id: 't1', title: '晴天', artist: '周杰伦', album: '叶惠美', origin: TrackOrigin.local);
      const trackB = Track(id: 't2', title: '七里香', artist: '周杰伦', album: '七里香', origin: TrackOrigin.local);
      const trackC = Track(id: 't3', title: '如果可以', artist: '韦礼安', album: '如果可以', origin: TrackOrigin.local);

      stats.recordPlay(trackA);
      stats.recordPlay(trackA);
      stats.recordPlay(trackA);
      stats.recordPlay(trackB);
      stats.recordPlay(trackB);
      stats.recordPlay(trackC);
      stats.addListeningSecond(trackA);
      stats.addListeningSecond(trackC);

      final data = stats.leaderboardAllTime();
      expect(data.totalPlays, 6);
      expect(data.totalSeconds, 2);
      expect(data.tracks.first.title, '晴天');
      expect(data.tracks.first.plays, 3);
      expect(data.tracks.first.album, '叶惠美');
      expect(data.artists.first.name, '周杰伦');
      expect(data.albums.first.name, '叶惠美');
      expect(data.albums.length, 3);

      final summary = stats.summary(StatsPeriod.day);
      expect(summary.topAlbums, isNotEmpty);
      expect(summary.topAlbums.first.name, '叶惠美');

      // Album survives a reload.
      await stats.persist();
      final reloaded = ListeningStatsController(storage);
      await reloaded.init();
      expect(reloaded.leaderboardAllTime().albums.first.name, '叶惠美');
      stats.dispose();
      reloaded.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });
  });

  group('Custom themes (studio, export & import)', () {
    late Directory temp;
    late SettingsController settings;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_theme_');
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

    test('saving a custom theme applies its palette and persists it', () async {
      final theme = CustomTheme(
        id: 'custom_1',
        name: '海盐蓝',
        dark: true,
        bg: 0xFF0A1A2A,
        surface: 0xFF122636,
        ink: 0xFFEAF4FF,
        accent: 0xFF4FC3F7,
        accentWarm: 0xFF81D4FA,
      );
      await settings.saveAndApplyCustomTheme(theme);
      expect(settings.activeCustomTheme?.name, '海盐蓝');
      settings.applyTheme(Brightness.dark);
      expect(AppColors.isDark, isTrue);
      expect(AppColors.bg.value, 0xFF0A1A2A);
      expect(AppColors.accent.value, 0xFF4FC3F7);

      // Switching back to a built-in mode leaves the custom theme.
      await settings.setThemeMode(AppThemeMode.light);
      expect(settings.activeCustomTheme, isNull);
      settings.applyTheme(Brightness.light);
      expect(AppColors.isDark, isFalse);

      // Re-apply + export payload round-trip.
      await settings.applyCustomTheme('custom_1');
      final payload = jsonEncode({
        'type': 'lune_custom_themes',
        'version': 1,
        'activeId': 'custom_1',
        'themes': settings.customThemes.map((t) => t.toJson()).toList(),
      });
      final decoded = jsonDecode(payload) as Map<String, dynamic>;
      final restored = (decoded['themes'] as List)
          .map((e) => CustomTheme.fromJson(Map<String, dynamic>.from(e as Map)))
          .whereType<CustomTheme>()
          .toList();
      expect(restored.single.bg, 0xFF0A1A2A);
      expect(restored.single.accent, 0xFF4FC3F7);
      final imported = await settings.importCustomThemes(restored, activeId: 'custom_1');
      expect(imported, 1);

      await settings.deleteCustomTheme('custom_1');
      expect(settings.customThemes, isEmpty);
      expect(settings.activeCustomTheme, isNull);
    });
  });

  group('System error log', () {
    test('disabled by default, records only after enabled and clears', () async {
      final temp = await Directory.systemTemp.createTemp('lune_errlog_');
      final storage = StorageService(overrideRoot: temp);
      await storage.init();
      final settings = SettingsController(storage);
      await settings.init();
      final logs = ErrorLogService(storage: storage, settings: settings);
      await logs.init();

      expect(settings.errorLogEnabled, isFalse);
      logs.log(ErrorLogCategory.crash, 'should not be recorded');
      expect(logs.entries, isEmpty);

      await settings.setErrorLogEnabled(true);
      logs.log(ErrorLogCategory.usage, '开始播放：晴天 - 周杰伦');
      logs.log(ErrorLogCategory.source, '解析失败：晴天', detail: '某数据源：超时');
      logs.log(ErrorLogCategory.sync, '一起听同步失败');
      logs.log(ErrorLogCategory.crash, 'Exception: boom');
      expect(logs.entries.length, 4);
      expect(logs.entries.map((e) => e.category), containsAll(['usage', 'source', 'sync', 'crash']));
      expect(ErrorLogCategory.values.map((c) => c.name), isNot(contains('multiSelect')));
      expect(logs.entries.first.message, 'Exception: boom');

      final report = ErrorLogService.buildExportText(
        entries: logs.entries,
        version: '5.6.0',
        device: 'Pixel 7 · Android 14',
        exportedAt: DateTime(2026, 12, 31, 9, 30),
      );
      expect(report, contains('LuneMusic 系统日志'));
      expect(report, contains('版本：v5.6.0'));
      expect(report, contains('系统：Pixel 7 · Android 14'));
      expect(report, contains('记录条数：4'));
      expect(report, contains('[系统使用]'));
      expect(report, contains('[数据源加载]'));
      expect(report, contains('开始播放：晴天 - 周杰伦'));
      // Oldest entry first so the report reads chronologically.
      expect(report.indexOf('开始播放：晴天'), lessThan(report.indexOf('Exception: boom')));

      await logs.clear();
      expect(logs.entries, isEmpty);
      logs.dispose();
      await settings.closeDatabase();
      settings.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });
  });

  group('System error log export', () {
    test('legacy multi-select records are dropped when loading', () async {
      final temp = await Directory.systemTemp.createTemp('lune_errlog_legacy_');
      final storage = StorageService(overrideRoot: temp);
      await storage.init();
      await File(p.join(temp.path, 'error_logs.jsonl')).writeAsString([
        jsonEncode({'t': 1700000000000, 'c': 'multiSelect', 'l': 'info', 'm': '批量收藏：选中 3 首', 'd': ''}),
        jsonEncode({'t': 1700000001000, 'c': 'usage', 'l': 'info', 'm': '应用启动 · v5.6.0', 'd': ''}),
        jsonEncode({'t': 1700000002000, 'c': 'source', 'l': 'error', 'm': '解析失败：晴天', 'd': '某数据源：超时'}),
      ].join('\n'));
      final settings = SettingsController(storage);
      await settings.init();
      final logs = ErrorLogService(storage: storage, settings: settings);
      await logs.init();

      expect(logs.entries.length, 2);
      expect(logs.entries.any((e) => e.category == 'multiSelect'), isFalse);
      expect(logs.entries.first.message, '解析失败：晴天');

      // Exporting and re-parsing keeps the remaining entries intact.
      final report = ErrorLogService.buildExportText(entries: logs.entries, version: '5.6.0');
      expect(report, isNot(contains('批量收藏')));
      expect(report, contains('解析失败：晴天'));
      expect(report, contains('应用启动'));

      logs.dispose();
      await settings.closeDatabase();
      settings.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('export file name is timestamped and filesystem friendly', () {
      final name = ErrorLogService.exportFileName(DateTime(2026, 12, 31, 9, 5, 3));
      expect(name, 'lune-logs-20261231-090503.txt');
    });
  });

  group('Desktop lyric settings', () {
    test('defaults and persisted values with clamping', () async {
      final temp = await Directory.systemTemp.createTemp('lune_dlyric_');
      final storage = StorageService(overrideRoot: temp);
      await storage.init();
      final settings = SettingsController(storage);
      await settings.init();

      expect(settings.desktopLyricEnabled, isFalse);
      expect(settings.desktopLyricMaxLines, 2);
      expect(settings.desktopLyricAlignH, LyricAlignH.center);
      expect(settings.desktopLyricAlignV, LyricAlignV.center);

      await settings.setDesktopLyricEnabled(true);
      await settings.setDesktopLyricFontSize(100);
      await settings.setDesktopLyricMaxLines(99);
      await settings.setDesktopLyricColor(0xFFFFE08A);
      await settings.setDesktopLyricAccentColor(0xFF9278E8);
      await settings.setDesktopLyricAlignH(LyricAlignH.left);
      await settings.setDesktopLyricAlignV(LyricAlignV.bottom);

      final storage2 = StorageService(overrideRoot: temp);
      await storage2.init();
      final reloaded = SettingsController(storage2);
      await reloaded.init();
      expect(reloaded.desktopLyricEnabled, isTrue);
      expect(reloaded.desktopLyricFontSize, kMaxDesktopLyricFontSize);
      expect(reloaded.desktopLyricMaxLines, kMaxDesktopLyricMaxLines);
      expect(reloaded.desktopLyricColor, 0xFFFFE08A);
      expect(reloaded.desktopLyricAccentColor, 0xFF9278E8);
      expect(reloaded.desktopLyricAlignH, LyricAlignH.left);
      expect(reloaded.desktopLyricAlignV, LyricAlignV.bottom);
      await reloaded.closeDatabase();
      reloaded.dispose();
      await settings.closeDatabase();
      settings.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });
  });

  group('Player error card dismissal', () {
    late Directory temp;
    late StorageService storage;
    late SettingsController settings;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_errfix_');
      storage = StorageService(overrideRoot: temp);
      await storage.init();
      settings = SettingsController(storage);
      await settings.init();
    });

    tearDown(() async {
      await settings.closeDatabase();
      settings.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('dismissError and successful retry both clear the error and notify listeners', () async {
      final player = PlayerController(storage, settings: settings);
      player.handleAudioInterruptions = false;
      await player.init();
      await settings.setAutoRetryOnTimeout(false);
      var calls = 0;
      player.resolver = (track) async {
        calls++;
        throw TimeoutException('slow source');
      };
      const track = Track(
        id: 'online_err_fix',
        title: '晴天',
        artist: '周杰伦',
        album: '叶惠美',
        origin: TrackOrigin.online,
        url: 'https://example.com/qingtian.mp3',
      );
      await player.playQueue([track]);
      expect(player.error, isNotNull);

      // 「知道了」 clears the error immediately.
      player.dismissError();
      expect(player.error, isNull);

      // Fail again, then retry successfully: error is cleared the moment the
      // retry starts and stays null after success.
      player.resolver = (t) async => throw '数据源异常';
      await player.retryCurrent();
      expect(player.error, contains('数据源异常'));

      var notifiedWhileLoading = false;
      void listener() {
        if (player.error == null && player.isLoading) notifiedWhileLoading = true;
      }
      player.addListener(listener);
      player.resolver = (t) async => throw 'still broken';
      await player.retryCurrent();
      expect(notifiedWhileLoading, isTrue, reason: '点击重试后应先通知 UI 收起错误卡片');
      expect(player.error, contains('still broken'));
      expect(calls, greaterThanOrEqualTo(1));

      player.removeListener(listener);
      player.dispose();
    });
  });
}
