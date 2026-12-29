import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/app_settings.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/services/download_controller.dart';
import 'package:local_music/services/library_controller.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/source_controller.dart';
import 'package:local_music/services/stats_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SettingsController', () {
    late Directory temp;
    late StorageService storage;
    late SettingsController settings;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_settings_test_');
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

    test('defaults are sane', () {
      expect(settings.lyricStyle, LyricAnimationStyle.focus);
      expect(settings.eqEnabled, isFalse);
      expect(settings.eqPreset, 'flat');
      expect(settings.failurePolicy, FailurePolicy.autoSkip);
      expect(settings.eqCurve.length, kEqBandFrequencies.length);
      expect(settings.eqCurve.every((g) => g == 0), isTrue);
    });

    test('persists lyric style, equalizer, directory and failure policy', () async {
      await settings.setLyricStyle(LyricAnimationStyle.karaoke);
      await settings.setEqPreset('bass');
      await settings.setEqEnabled(true);
      await settings.setEqBandGain(3, 5.5);
      expect(settings.eqPreset, 'custom');
      expect(settings.eqCurve[3], 5.5);
      await settings.setDownloadDir('D:/Music/Lune');
      await settings.setFailurePolicy(FailurePolicy.pauseAndPrompt);

      final reloaded = SettingsController(storage);
      await reloaded.init();
      expect(reloaded.lyricStyle, LyricAnimationStyle.karaoke);
      expect(reloaded.eqEnabled, isTrue);
      expect(reloaded.eqPreset, 'custom');
      expect(reloaded.eqCurve[3], 5.5);
      expect(reloaded.downloadDir, 'D:/Music/Lune');
      expect(reloaded.failurePolicy, FailurePolicy.pauseAndPrompt);
      reloaded.dispose();
    });

    test('preset curve interpolation maps canonical bands to hardware frequencies', () {
      final pop = eqCurveForPreset('pop', const []);
      expect(eqGainAtFrequency(pop, 31), closeTo(-1, 0.001));
      expect(eqGainAtFrequency(pop, 16000), closeTo(2, 0.001));
      final mid = eqGainAtFrequency(pop, 187.5);
      expect(mid, closeTo(3, 0.001));
      expect(eqGainAtFrequency(pop, 10), -1);
      expect(eqGainAtFrequency(pop, 30000), 2);
    });
  });

  group('ListeningStatsController', () {
    late Directory temp;
    late StorageService storage;
    late ListeningStatsController stats;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_stats_test_');
      storage = StorageService(overrideRoot: temp);
      await storage.init();
      stats = ListeningStatsController(storage);
      await stats.init();
      stats.clock = () => DateTime(2026, 12, 28, 12);
    });

    tearDown(() async {
      stats.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    const trackA = Track(id: 'a', title: 'Song A', artist: 'Artist A', album: 'Album', origin: TrackOrigin.local);
    const trackB = Track(id: 'b', title: 'Song B', artist: 'Artist B', album: 'Album', origin: TrackOrigin.online);

    test('records plays and listening seconds into day / month / year summaries', () async {
      stats.recordPlay(trackA);
      stats.recordPlay(trackA);
      stats.recordPlay(trackB);
      for (var i = 0; i < 120; i++) {
        stats.addListeningSecond(trackA);
      }
      for (var i = 0; i < 30; i++) {
        stats.addListeningSecond(trackB);
      }
      final day = stats.summary(StatsPeriod.day);
      expect(day.totalSeconds, 150);
      expect(day.plays, 3);
      expect(day.activeDays, 1);
      expect(day.chart.length, 7);
      expect(day.topTracks.first.title, 'Song A');
      expect(day.topTracks.first.seconds, 120);
      expect(day.topArtists.first.name, 'Artist A');

      final month = stats.summary(StatsPeriod.month);
      expect(month.totalSeconds, 150);
      expect(month.plays, 3);
      expect(month.chart.length, 31);
      expect(month.rangeLabel, contains('12 月'));

      final year = stats.summary(StatsPeriod.year);
      expect(year.totalSeconds, 150);
      expect(year.chart.length, 12);
      expect(year.chart[11].seconds, 150);
      expect(year.chart[11].highlight, isTrue);
    });

    test('persists across reload', () async {
      stats.recordPlay(trackA);
      for (var i = 0; i < 10; i++) {
        stats.addListeningSecond(trackA);
      }
      await stats.persist();
      final reloaded = ListeningStatsController(storage);
      await reloaded.init();
      reloaded.clock = () => DateTime(2026, 12, 28, 13);
      expect(reloaded.summary(StatsPeriod.day).totalSeconds, 10);
      expect(reloaded.summary(StatsPeriod.day).plays, 1);
      reloaded.dispose();
    });
  });

  group('Custom scan folders & downloads', () {
    late Directory temp;
    late StorageService storage;
    late LibraryController library;
    late SettingsController settings;
    late SourceController sources;
    late DownloadController download;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_download_test_');
      storage = StorageService(overrideRoot: temp);
      await storage.init();
      settings = SettingsController(storage);
      await settings.init();
      library = LibraryController(storage);
      await library.init();
      await storage.writeMap('sources.json', {'version': 2, 'entries': [], 'settings': {}});
      sources = SourceController(storage);
      await sources.init();
      download = DownloadController(settings: settings, sources: sources, library: library);
      await download.init();
    });

    tearDown(() async {
      download.dispose();
      sources.dispose();
      await library.closeDatabase();
      await settings.closeDatabase();
      library.dispose();
      settings.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('custom scan folder is added, persisted, counted and removed without deleting files', () async {
      final folder = Directory(p.join(temp.path, 'my_music'));
      await folder.create(recursive: true);
      final sample = File('test/fixtures/sample.mp3');
      await sample.copy(p.join(folder.path, 'external_drive.mp3'));

      final added = await library.scanFolder(folder.path);
      expect(added, 1);
      expect(library.extraFolders, contains(folder.path));
      expect(library.countTracksInFolder(folder.path), 1);
      expect(library.localCount, 1);

      final reloaded = LibraryController(storage);
      await reloaded.init();
      expect(reloaded.extraFolders, contains(folder.path));
      expect(reloaded.countTracksInFolder(folder.path), 1);
      reloaded.dispose();

      await library.removeScanFolder(folder.path);
      expect(library.extraFolders, isNot(contains(folder.path)));
      expect(library.countTracksInFolder(folder.path), 0);
      expect(library.localCount, 0);
      expect(File(p.join(folder.path, 'external_drive.mp3')).existsSync(), isTrue);
    });

    test('download directory validation and reset work', () async {
      final outDir = p.join(temp.path, 'custom_downloads');
      final res = await download.validateAndSetDirectory(outDir);
      expect(res.ok, isTrue, reason: res.message);
      expect(settings.downloadDir, outDir);
      expect(download.isUsingCustomDir, isTrue);
      expect(download.effectiveDir, outDir);
      await download.resetDirectory();
      expect(settings.downloadDir, isNull);
      expect(download.isUsingCustomDir, isFalse);
      expect(download.effectiveDir, isNotEmpty);
    });

    test('local track export writes file to chosen directory and adds it to library', () async {
      final outDir = p.join(temp.path, 'exports');
      final added = await library.importFiles([p.join('test', 'fixtures', 'sample.mp3')]);
      expect(added, 1);
      final track = library.localTracks.first;
      final task = await download.startDownload(track, directory: outDir);
      expect(task.status, DownloadStatus.completed, reason: task.error);
      expect(task.filePath, isNotNull);
      expect(File(task.filePath!).existsSync(), isTrue);
      expect(p.isWithin(outDir, task.filePath!), isTrue);
      expect(task.progress, 1);
      expect(task.addedToLibrary, isTrue);
      expect(library.localCount, 2);
    });

    test('online download failure is single-shot and never retries automatically', () async {
      final outDir = p.join(temp.path, 'online_fail');
      const online = Track(
        id: 'online_none',
        title: 'No Source Song',
        artist: 'Nobody',
        album: 'None',
        origin: TrackOrigin.online,
        platform: 'Missing Plugin',
      );
      final task = await download.startDownload(online, quality: 'high', directory: outDir);
      expect(task.status, DownloadStatus.failed);
      expect(task.attempts, 1);
      expect(task.error, isNotNull);
      expect(task.error, isNotEmpty);
      expect(download.tasks.length, 1);
      expect(download.activeCount, 0);
    });
  });
}
