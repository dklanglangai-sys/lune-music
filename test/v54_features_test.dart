import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/source.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/services/download_controller.dart';
import 'package:local_music/services/library_controller.dart';
import 'package:local_music/services/player_controller.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/source_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/seed.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.just_audio.methods'),
    (call) async => call.method == 'init' ? null : <String, dynamic>{},
  );

  group('Downloaded state & local-first playback', () {
    late Directory temp;
    late StorageService storage;
    late SettingsController settings;
    late LibraryController library;
    late DownloadController download;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_v54_');
      storage = StorageService(overrideRoot: temp);
      await storage.init();
      settings = SettingsController(storage);
      await settings.init();
      library = LibraryController(storage);
      await library.init();
      download = DownloadController(settings: settings, sources: SourceController(storage), library: library);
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

    test('isDownloaded turns true once a matching local file exists', () async {
      expect(await library.importFiles([kSampleAudioPath]), 1);
      final local = library.localTracks.first;
      final online = Track(
        id: 'online_same_song',
        title: local.title,
        artist: local.artist,
        album: local.album,
        origin: TrackOrigin.online,
      );
      const other = Track(
        id: 'online_other',
        title: '不存在的歌',
        artist: '未知歌手',
        album: '',
        origin: TrackOrigin.online,
      );
      expect(download.isDownloaded(online), isTrue);
      expect(download.isDownloaded(other), isFalse);
      expect(download.isDownloaded(local), isFalse, reason: '本地歌曲走导出，不显示已下载');

      // Completed export task whose file still exists also counts as downloaded.
      final outDir = p.join(temp.path, 'exports');
      final task = await download.startDownload(local, directory: outDir);
      expect(task.status, DownloadStatus.completed, reason: task.error);
      expect(File(task.filePath!).existsSync(), isTrue);
      expect(download.isDownloaded(online), isTrue);
    });

    test('player prefers local fallback over external resolver for online tracks', () async {
      final player = PlayerController(storage, settings: settings);
      player.handleAudioInterruptions = false;
      await player.init();
      final fakeLocal = File(p.join(temp.path, 'downloaded.mp3'))..writeAsBytesSync([1, 2, 3]);
      var externalCalls = 0;
      var fallbackCalls = 0;
      player.resolver = (track) async {
        externalCalls++;
        throw 'should not call external source';
      };
      player.localFallback = (track) {
        fallbackCalls++;
        if (track.isLocal) return null;
        if (DownloadController.sameSongLoose(track, Track(id: 'local_copy', title: '晴天', artist: '周杰伦', album: '', origin: TrackOrigin.local))) {
          return ResolvedAudio(url: Uri.file(fakeLocal.path).toString(), lyric: '[00:01.00]本地歌词', resolvedBy: '本地下载优先');
        }
        return null;
      };
      const online = Track(
        id: 'online_qingtian',
        title: '晴天',
        artist: '周杰伦',
        album: '叶惠美',
        origin: TrackOrigin.online,
        url: 'https://example.com/qingtian.mp3',
      );
      await player.playQueue([online]);
      expect(fallbackCalls, greaterThan(0), reason: '在线歌曲应先尝试本地已下载文件');
      expect(externalCalls, 0, reason: '有本地文件时不应请求外部音乐源');
      // 测试环境未 mock 每实例的 just_audio 通道，因此只校验没有走外部解析分支。
      expect(player.error ?? '', isNot(contains('should not call external source')));
      player.dispose();
    });
  });
}
