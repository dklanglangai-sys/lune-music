import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/app_settings.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/services/download_controller.dart';
import 'package:local_music/services/player_controller.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/source_controller.dart';
import 'package:local_music/services/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.just_audio.methods'),
    (call) async => call.method == 'init' ? null : <String, dynamic>{},
  );

  group('Load timeout & simultaneous playback settings', () {
    late Directory temp;
    late SettingsController settings;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_load_settings_');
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

    test('defaults: 30s timeout, auto retry on, simultaneous playback off', () {
      expect(settings.loadTimeoutSeconds, kDefaultLoadTimeoutSeconds);
      expect(settings.loadTimeoutSeconds, 30);
      expect(settings.autoRetryOnTimeout, isTrue);
      expect(settings.allowPlayWithOtherMusic, isFalse);
    });

    test('custom timeout / retry / simultaneous playback persist and clamp', () async {
      await settings.setLoadTimeoutSeconds(75);
      await settings.setAutoRetryOnTimeout(false);
      await settings.setAllowPlayWithOtherMusic(true);

      final storage2 = StorageService(overrideRoot: temp);
      await storage2.init();
      final reloaded = SettingsController(storage2);
      await reloaded.init();
      expect(reloaded.loadTimeoutSeconds, 75);
      expect(reloaded.autoRetryOnTimeout, isFalse);
      expect(reloaded.allowPlayWithOtherMusic, isTrue);
      await reloaded.closeDatabase();
      reloaded.dispose();

      await settings.setLoadTimeoutSeconds(1);
      expect(settings.loadTimeoutSeconds, kMinLoadTimeoutSeconds);
      await settings.setLoadTimeoutSeconds(9999);
      expect(settings.loadTimeoutSeconds, kMaxLoadTimeoutSeconds);
    });

    test('allowOtherMusic skips every interruption action', () {
      expect(
        interruptionActionFor(
          policy: InterruptionPolicy.pauseAndResume,
          begin: true,
          wasPlaying: true,
          pausedBySystem: false,
          allowOtherMusic: true,
        ),
        InterruptionAction.none,
      );
      expect(
        interruptionActionFor(
          policy: InterruptionPolicy.duck,
          begin: true,
          wasPlaying: true,
          pausedBySystem: false,
          allowOtherMusic: true,
        ),
        InterruptionAction.none,
      );
      expect(
        interruptionActionFor(
          policy: InterruptionPolicy.pauseAndResume,
          begin: true,
          wasPlaying: true,
          pausedBySystem: false,
          allowOtherMusic: false,
        ),
        InterruptionAction.pause,
      );
    });
  });

  group('Source import completeness & progress', () {
    late Directory temp;
    late SourceController sources;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_import_');
      final storage = StorageService(overrideRoot: temp);
      await storage.init();
      sources = SourceController(storage);
      await sources.init();
    });

    tearDown(() async {
      sources.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('imports every file in a batch (>20) without truncating and reports failures', () async {
      final missing = List.generate(25, (i) => '${temp.path}${Platform.pathSeparator}missing_$i.js');
      final outcome = await sources.importFiles(missing);
      expect(outcome.imported, isEmpty);
      expect(outcome.failures.length, 25);
      expect(outcome.errors.length, 25);
      expect(outcome.failures.every((f) => f.retry?.kind == 'file'), isTrue);
      expect(sources.isImporting, isFalse);
      expect(sources.importTotal, 0);
      expect(sources.importDone, 0);
    });

    test('invalid script clears progress state and exposes error', () async {
      final outcome = await sources.importScriptText('console.log("not a plugin")');
      expect(outcome.success, isFalse);
      expect(outcome.errors, isNotEmpty);
      expect(sources.isImporting, isFalse);
      expect(sources.importProgress, 0);
    });
  });

  group('Download status & labels', () {
    test('status labels cover queued / downloading / paused / failed / completed', () {
      expect(DownloadStatus.queued.label, '等待中');
      expect(DownloadStatus.downloading.label, '下载中');
      expect(DownloadStatus.paused.label, '已暂停');
      expect(DownloadStatus.failed.label, '失败');
      expect(DownloadStatus.completed.label, '已完成');
    });

    test('task exposes progress, speed label and unfinished state', () {
      final task = DownloadTask(
        id: 't1',
        track: const Track(id: 'a', title: 'A', artist: 'B', album: 'C', origin: TrackOrigin.online),
        quality: 'high',
        directory: '/tmp',
        createdAtMs: 0,
      );
      expect(task.isUnfinished, isTrue);
      task.status = DownloadStatus.paused;
      expect(task.isPaused, isTrue);
      expect(task.isUnfinished, isTrue);
      task.status = DownloadStatus.completed;
      expect(task.isUnfinished, isFalse);
    });
  });

  group('Player timeout & auto retry', () {
    late Directory temp;
    late StorageService storage;
    late SettingsController settings;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_player_timeout_');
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

    test('timeout error triggers one automatic retry, then reports a clear timeout message', () async {
      final player = PlayerController(storage, settings: settings);
      player.handleAudioInterruptions = false;
      await player.init();
      var calls = 0;
      player.resolver = (track) async {
        calls++;
        throw TimeoutException('slow source');
      };
      const track = Track(
        id: 'online_1',
        title: '晴天',
        artist: '周杰伦',
        album: '叶惠美',
        origin: TrackOrigin.online,
        url: 'https://example.com/qingtian.mp3',
      );

      await player.playQueue([track]);
      expect(calls, 2, reason: '超时后应自动重试一次');
      expect(player.isLoading, isFalse);
      expect(player.loadRetrying, isFalse);
      expect(player.error, contains('加载超时'));
      expect(player.error, contains('${settings.loadTimeoutSeconds} 秒'));
      expect(player.error, contains('自动重试'));

      // Explicit retry after the failure runs once more and surfaces the real error.
      var retryCalls = 0;
      player.resolver = (t) async {
        retryCalls++;
        throw '数据源返回错误';
      };
      await player.retryCurrent();
      expect(retryCalls, 1);
      expect(player.error, contains('数据源返回错误'));
      expect(player.isLoading, isFalse);
      player.dispose();
    });

    test('auto retry can be disabled: no retry, single timeout message', () async {
      await settings.setAutoRetryOnTimeout(false);
      final player = PlayerController(storage, settings: settings);
      player.handleAudioInterruptions = false;
      await player.init();
      var calls = 0;
      player.resolver = (track) async {
        calls++;
        throw TimeoutException('slow source');
      };
      const track = Track(
        id: 'online_2',
        title: '稻香',
        artist: '周杰伦',
        album: '魔杰座',
        origin: TrackOrigin.online,
        url: 'https://example.com/daoxiang.mp3',
      );
      await player.playQueue([track]);
      expect(calls, 1);
      expect(player.error, contains('加载超时'));
      expect(player.error, isNot(contains('已自动重试')));
      player.dispose();
    });
  });
}
