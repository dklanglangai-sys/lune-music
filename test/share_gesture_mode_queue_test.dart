import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/app_settings.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/screens/app_shell.dart';
import 'package:local_music/services/player_controller.dart';
import 'package:local_music/services/queue_duplicate_policy.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:local_music/widgets/track_share.dart';
import 'package:local_music/utils/share_codec.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.just_audio.methods'),
    (call) async => call.method == 'init' ? null : <String, dynamic>{},
  );

  group('Shell swipe gesture rules', () {
    test('home: left goes to search, right opens queue', () {
      expect(
        resolveShellGesture(tab: 0, dragDx: -90, velocityDx: 0, startX: 300),
        ShellGestureAction.goSearch,
      );
      expect(
        resolveShellGesture(tab: 0, dragDx: 90, velocityDx: 0, startX: 300),
        ShellGestureAction.openQueue,
      );
    });

    test('search: left goes to profile, right goes home', () {
      expect(
        resolveShellGesture(tab: 1, dragDx: -90, velocityDx: 0, startX: 300),
        ShellGestureAction.goProfile,
      );
      expect(
        resolveShellGesture(tab: 1, dragDx: 90, velocityDx: 0, startX: 300),
        ShellGestureAction.goHome,
      );
    });

    test('profile: left does nothing, right goes to search', () {
      expect(
        resolveShellGesture(tab: 2, dragDx: -90, velocityDx: 0, startX: 300),
        ShellGestureAction.none,
      );
      expect(
        resolveShellGesture(tab: 2, dragDx: 90, velocityDx: 0, startX: 300),
        ShellGestureAction.goSearch,
      );
    });

    test('leftmost edge left-swipe always opens queue drawer', () {
      for (final tab in [0, 1, 2]) {
        expect(
          resolveShellGesture(tab: tab, dragDx: -90, velocityDx: 0, startX: 12),
          ShellGestureAction.openQueue,
        );
      }
    });

    test('short / slow drags are ignored', () {
      expect(
        resolveShellGesture(tab: 0, dragDx: -20, velocityDx: 0, startX: 300),
        ShellGestureAction.none,
      );
      expect(
        resolveShellGesture(tab: 0, dragDx: 20, velocityDx: 0, startX: 300),
        ShellGestureAction.none,
      );
    });
  });

  group('One-tap play mode cycle', () {
    test('顺序 → 列表循环 → 单曲循环 → 随机 → 顺序', () {
      var mode = (RepeatMode.off, false);
      expect(playModeLabel(mode.$1, mode.$2), '顺序播放');
      mode = nextPlayMode(mode.$1, mode.$2);
      expect(mode, (RepeatMode.all, false));
      expect(playModeLabel(mode.$1, mode.$2), '列表循环');
      mode = nextPlayMode(mode.$1, mode.$2);
      expect(mode, (RepeatMode.one, false));
      expect(playModeLabel(mode.$1, mode.$2), '单曲循环');
      mode = nextPlayMode(mode.$1, mode.$2);
      expect(mode, (RepeatMode.off, true));
      expect(playModeLabel(mode.$1, mode.$2), '随机播放');
      mode = nextPlayMode(mode.$1, mode.$2);
      expect(mode, (RepeatMode.off, false));
    });

    test('shuffle mode resets to sequential on the next tap', () {
      expect(nextPlayMode(RepeatMode.all, true), (RepeatMode.off, false));
      expect(playModeLabel(RepeatMode.all, true), '随机播放');
    });
  });

  group('Duplicate queue detection by title + artist', () {
    Track song(String id, String title, String artist, {bool local = false}) => Track(
          id: id,
          title: title,
          artist: artist,
          album: 'Album',
          origin: local ? TrackOrigin.local : TrackOrigin.online,
          filePath: local ? 'test/fixtures/sample.mp3' : null,
        );

    test('key normalises case and whitespace', () {
      expect(queueDuplicateKey(song('1', ' 晴天 ', '周杰伦')), queueDuplicateKey(song('2', '晴天', '周杰伦')));
      expect(queueDuplicateKey(song('1', '晴天', '周杰伦')), isNot(queueDuplicateKey(song('2', '晴天', '林俊杰'))));
    });

    test('keepNewest (default) replaces the existing entry', () {
      final q = [song('1', '晴天', '周杰伦'), song('2', '花海', '周杰伦')];
      final d = resolveQueueAdd(
        queue: q,
        incoming: song('3', '晴天', '周杰伦'),
        checkEnabled: true,
        policy: QueueDuplicatePolicy.keepNewest,
      );
      expect(d.action, QueueAddAction.replace);
      expect(d.existingIndex, 0);
      final (idx, updated) = replaceQueueEntry(q, 0, d.existingIndex, song('3', '晴天', '周杰伦'));
      expect(idx, 0);
      expect(updated.map((t) => t.id), ['3', '2']);
    });

    test('keepOldest keeps the first-in-queue entry', () {
      final d = resolveQueueAdd(
        queue: [song('1', '晴天', '周杰伦')],
        incoming: song('3', '晴天', '周杰伦'),
        checkEnabled: true,
        policy: QueueDuplicatePolicy.keepOldest,
      );
      expect(d.action, QueueAddAction.keepExisting);
    });

    test('preferLocal keeps local over online and replaces online with local', () {
      final local = song('L', '晴天', '周杰伦', local: true);
      final online = song('O', '晴天', '周杰伦', local: false);
      expect(
        resolveQueueAdd(queue: [local], incoming: online, checkEnabled: true, policy: QueueDuplicatePolicy.preferLocal).action,
        QueueAddAction.keepExisting,
      );
      expect(
        resolveQueueAdd(queue: [online], incoming: local, checkEnabled: true, policy: QueueDuplicatePolicy.preferLocal).action,
        QueueAddAction.replace,
      );
    });

    test('ask prompts before adding; disabling check allows plain add', () {
      final q = [song('1', '晴天', '周杰伦')];
      expect(
        resolveQueueAdd(queue: q, incoming: song('2', '晴天', '周杰伦'), checkEnabled: true, policy: QueueDuplicatePolicy.ask).action,
        QueueAddAction.ask,
      );
      expect(
        resolveQueueAdd(queue: q, incoming: song('2', '晴天', '周杰伦'), checkEnabled: false, policy: QueueDuplicatePolicy.keepNewest).action,
        QueueAddAction.add,
      );
    });
  });

  group('Queue duplicate settings & player integration', () {
    late Directory temp;
    late StorageService storage;
    late SettingsController settings;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_dup_queue_');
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

    test('duplicate check defaults to on with keepNewest and persists changes', () async {
      expect(settings.queueDuplicateCheck, isTrue);
      expect(settings.queueDuplicatePolicy, QueueDuplicatePolicy.keepNewest);
      await settings.setQueueDuplicateCheck(false);
      await settings.setQueueDuplicatePolicy(QueueDuplicatePolicy.ask);
      final reloaded = SettingsController(storage);
      await reloaded.init();
      expect(reloaded.queueDuplicateCheck, isFalse);
      expect(reloaded.queueDuplicatePolicy, QueueDuplicatePolicy.ask);
      await reloaded.closeDatabase();
      reloaded.dispose();
    });

    test('addToQueue applies policy and asks for confirmation when configured', () async {
      Track song(String id, String title) => Track(
            id: id,
            title: title,
            artist: '同一歌手',
            album: 'Album',
            filePath: 'test/fixtures/sample.mp3',
            origin: TrackOrigin.local,
          );
      final player = PlayerController(storage, settings: settings);
      player.handleAudioInterruptions = false;
      addTearDown(player.dispose);

      final first = song('1', '晴天');
      final duplicate = song('2', '晴天');
      await player.playQueue([first]);
      expect(await player.addToQueueDetailed(duplicate), QueueAddResult.replaced);
      expect(player.queue.map((t) => t.id), ['2']);

      await settings.setQueueDuplicatePolicy(QueueDuplicatePolicy.keepOldest);
      expect(await player.addToQueueDetailed(song('3', '晴天')), QueueAddResult.keptExisting);
      expect(player.queue.map((t) => t.id), ['2']);

      await settings.setQueueDuplicatePolicy(QueueDuplicatePolicy.ask);
      var asked = false;
      player.confirmDuplicateQueueAdd = (t) async {
        asked = true;
        return false;
      };
      expect(await player.addToQueueDetailed(song('4', '晴天')), QueueAddResult.cancelled);
      expect(asked, isTrue);
      expect(player.queue.map((t) => t.id), ['2']);
    });
  });

  group('Single-song share payload', () {
    test('builds readable text with title, artist, album and url', () {
      final track = Track(
        id: 's1',
        title: '晴天',
        artist: '周杰伦',
        album: '叶惠美',
        origin: TrackOrigin.online,
        url: 'https://example.com/qingtian.mp3',
      );
      final text = trackShareText(track);
      expect(text, contains('晴天 - 周杰伦'));
      expect(text, contains('专辑《叶惠美》'));
      expect(text, contains('https://example.com/qingtian.mp3'));
      expect(text, contains('LuneMusic'));
      expect(text, contains('lune://track/'));
      expect(audioMimeType('/tmp/a.mp3'), 'audio/mpeg');
      expect(audioMimeType('/tmp/a.flac'), 'audio/flac');
    });

    test('lune://track link round-trips title, artist, url and source info', () {
      final track = Track(
        id: 's1',
        title: '晴天',
        artist: '周杰伦',
        album: '叶惠美',
        durationMs: 269000,
        artworkUrl: 'https://example.com/cover.jpg',
        origin: TrackOrigin.online,
        platform: '小枸音乐',
        url: 'https://example.com/qingtian.mp3',
        extra: {'__sourceId': 'src_xiaogou', 'songmid': 'abc'},
      );
      final link = encodeTrackShareLink(track);
      expect(link, startsWith('lune://track/'));
      expect(containsTrackShareLink('好友分享了：$link 快来听'), isTrue);

      final decoded = decodeTrackShareLink('分享一首歌\n$link')!;
      expect(decoded.title, '晴天');
      expect(decoded.artist, '周杰伦');
      expect(decoded.album, '叶惠美');
      expect(decoded.durationMs, 269000);
      expect(decoded.artworkUrl, 'https://example.com/cover.jpg');
      expect(decoded.origin, TrackOrigin.online);
      expect(decoded.url, 'https://example.com/qingtian.mp3');
      expect(decoded.extra?['songmid'], 'abc');

      expect(() => decodeTrackShareLink('lune://track/bm90LWd6aXA'), throwsFormatException);
    });

    test('looksLikeShareLink recognises share links but not normal search keywords', () {
      final track = Track(id: 's2', title: '花海', artist: '周杰伦', album: '魔杰座', origin: TrackOrigin.online, url: 'https://example.com/huahai.mp3');
      final trackLink = encodeTrackShareLink(track);
      final playlistLink = encodeShareLink(title: '夜曲', tracks: [track]);

      expect(looksLikeShareLink(trackLink), isTrue);
      expect(looksLikeShareLink('好友分享了：$trackLink 快来听'), isTrue);
      expect(looksLikeShareLink(playlistLink), isTrue);
      expect(looksLikeShareLink('我在 LuneMusic 分享了歌单《夜曲》：http://192.168.1.8:8080/s/AbC12345'), isTrue);
      expect(looksLikeShareLink('  https://music.example.com/share/XyZ98765?from=wechat  '), isTrue);

      expect(looksLikeShareLink(''), isFalse);
      expect(looksLikeShareLink('花海'), isFalse);
      expect(looksLikeShareLink('netEase'), isFalse);
      expect(looksLikeShareLink('https://example.com/album/123'), isFalse);
      expect(looksLikeShareLink('http://192.168.1.8:8080/s/'), isFalse);
    });
  });
}
