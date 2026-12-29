import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:local_music/models/online.dart';
import 'package:local_music/models/source.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/services/api_client.dart';
import 'package:local_music/services/library_controller.dart';
import 'package:local_music/services/listen_together_controller.dart';
import 'package:local_music/services/online_controller.dart';
import 'package:local_music/services/player_controller.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/storage_service.dart';

/// End-to-end checks of the optional companion service (Java + Spring Boot +
/// MySQL) from the Android device. Run the backend on the host and forward the
/// port first:  adb reverse tcp:8080 tcp:8080
///
///   flutter test integration_test/online_test.dart -d 127.0.0.1:62001
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const serverUrl = 'http://127.0.0.1:8080';

  Future<bool> waitFor(bool Function() condition, {Duration timeout = const Duration(seconds: 10), Duration step = const Duration(milliseconds: 100)}) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < timeout) {
      if (condition()) return true;
      await Future<void>.delayed(step);
    }
    return condition();
  }

  Track fakeOnline(String id, String title, String audioUrl) {
    return Track(
      id: id,
      title: title,
      artist: 'Lune 测试乐队',
      album: '一起听测试',
      durationMs: 30000,
      origin: TrackOrigin.online,
      platform: '测试音源',
      url: audioUrl,
      extra: {'songId': id},
    );
  }

  Track fakeLocal(String id, String title) {
    return Track(
      id: id,
      title: title,
      artist: 'Lune 测试乐队',
      album: '一起听测试',
      origin: TrackOrigin.local,
      filePath: '/storage/emulated/0/Music/$id.mp3',
      platform: '本地音乐',
    );
  }

  /// Writes a silent 45 second 8 kHz mono WAV so playback tests have a real,
  /// playable local file without relying on bundled demo audio.
  File writeTone(Directory dir) {
    const sampleRate = 8000;
    const seconds = 45;
    final samples = sampleRate * seconds;
    final bytes = BytesBuilder();
    final header = ByteData(44);
    void ascii(int offset, String text) {
      for (var i = 0; i < text.length; i++) {
        header.setUint8(offset + i, text.codeUnitAt(i));
      }
    }

    ascii(0, 'RIFF');
    header.setUint32(4, 36 + samples, Endian.little);
    ascii(8, 'WAVE');
    ascii(12, 'fmt ');
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, 1, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate, Endian.little);
    header.setUint16(32, 1, Endian.little);
    header.setUint16(34, 8, Endian.little);
    ascii(36, 'data');
    header.setUint32(40, samples, Endian.little);
    bytes.add(header.buffer.asUint8List());
    bytes.add(Uint8List(samples)..fillRange(0, samples, 128));
    final file = File('${dir.path}${Platform.pathSeparator}lune_tone.wav');
    file.writeAsBytesSync(bytes.toBytes());
    return file;
  }

  Future<({StorageService storage, SettingsController settings, LibraryController library})> boot(String name, {bool withServer = true}) async {
    final temp = await Directory.systemTemp.createTemp(name);
    final storage = StorageService(overrideRoot: temp);
    await storage.init();
    final settings = SettingsController(storage);
    await settings.init();
    final library = LibraryController(storage);
    await library.init();
    if (withServer) await settings.setServerUrl(serverUrl);
    return (storage: storage, settings: settings, library: library);
  }

  testWidgets('companion server: playlist sharing across two devices', (tester) async {
    final a = await boot('lune_it_share_a_');
    final b = await boot('lune_it_share_b_');
    final offlineHost = await boot('lune_it_offline_', withServer: false);
    final onlineA = OnlineController(a.settings, a.library);
    final onlineB = OnlineController(b.settings, b.library);
    final onlineOffline = OnlineController(offlineHost.settings, offlineHost.library);
    try {
      expect(await waitFor(() => onlineA.isConnected && onlineB.isConnected), isTrue, reason: 'server should be reachable at $serverUrl: ${onlineA.message}');
      // ignore: avoid_print
      print('HEALTH A=${onlineA.statusLabel} v=${onlineA.info?.version} db=${onlineA.info?.database}');

      // Sharing is anonymous: no login or account is needed.

      // Device B has blocked one online track already.
      final blocked = fakeOnline('it_blocked', '被屏蔽的歌', 'https://example.invalid/should-not-play.mp3');
      await b.library.addToBlacklist(blocked);

      final sharedTracks = <Track>[
        fakeOnline('it_keep_1', '公路电影', 'https://example.invalid/a.mp3'),
        fakeOnline('it_keep_2', '沿途风景', 'https://example.invalid/b.mp3'),
        blocked,
        fakeLocal('it_local_1', '本地一'),
        fakeLocal('it_local_2', '本地二'),
      ];

      // Offline self-contained link works without any server configured.
      final offline = await onlineOffline.sharePlaylist(title: '离线分享测试', description: '不依赖服务器', tracks: sharedTracks.take(2).toList());
      expect(offline.url, startsWith('lune://share/'));
      final offlineFetched = await onlineOffline.fetchShareFromLink('好友分享了歌单：${offline.url} 快来听');
      expect(offlineFetched.title, '离线分享测试');
      expect(offlineFetched.tracks.length, 2);
      // ignore: avoid_print
      print('OFFLINE_LINK len=${offline.url.length} tracks=${offlineFetched.tracks.length}');

      final created = await onlineA.sharePlaylist(
        title: '周末公路旅行',
        description: '给路上的风一点节奏',
        expiresInDays: 7,
        tracks: sharedTracks,
        ownerName: '小月',
      );
      // ignore: avoid_print
      print('SHARE code=${created.code} tracks=${created.trackCount} expires=${created.expiresAtMs != null} url=${created.url}');
      expect(created.code.length, 8);
      expect(created.trackCount, sharedTracks.length);
      expect(created.url, contains('/s/${created.code}'));

      // Device B parses the pasted link (no login required to read).
      final fetched = await onlineB.fetchShareFromLink('好友分享了歌单：${created.url} 快来听');
      expect(fetched.url, contains('/s/${created.code}'));
      // ignore: avoid_print
      print('FETCH title=${fetched.title} owner=${fetched.ownerName} tracks=${fetched.tracks.length} views=${fetched.viewCount}');
      expect(fetched.title, '周末公路旅行');
      expect(fetched.description, '给路上的风一点节奏');
      expect(fetched.tracks.length, sharedTracks.length);
      final sharedLocal = fetched.tracks.where((t) => t.extra?[kSharedLocalKey] == true).toList();
      expect(sharedLocal.length, 2);
      expect(sharedLocal.every((t) => t.filePath == null), isTrue);

      final playlist = await onlineB.importShared(fetched);
      final imported = b.library.playlistTracks(playlist.id);
      // ignore: avoid_print
      print('IMPORT playlist=${playlist.name} imported=${imported.length} (blocked skipped: ${sharedTracks.length - imported.length})');
      expect(imported.length, sharedTracks.length - 1);
      expect(imported.any((t) => t.id == 'it_blocked'), isFalse);

      // Unknown codes surface a friendly error.
      try {
        await onlineB.fetchShare('ZZZZZZZZ');
        fail('expected ApiException for unknown share code');
      } on ApiException catch (e) {
        expect(e.code, 'share_not_found');
        expect(e.statusCode, 404);
      }
    } finally {
      onlineA.dispose();
      onlineB.dispose();
      onlineOffline.dispose();
      a.library.dispose();
      b.library.dispose();
      offlineHost.library.dispose();
      a.settings.dispose();
      b.settings.dispose();
      offlineHost.settings.dispose();
    }
  });

  testWidgets('companion server: listen together keeps host and guest in sync', (tester) async {
    final a = await boot('lune_it_together_a_');
    final b = await boot('lune_it_together_b_');
    final onlineA = OnlineController(a.settings, a.library);
    final onlineB = OnlineController(b.settings, b.library);
    final playerA = PlayerController(a.storage, settings: a.settings);
    final playerB = PlayerController(b.storage, settings: b.settings);
    playerA.handleAudioInterruptions = false;
    playerB.handleAudioInterruptions = false;
    await playerA.init();
    await playerB.init();
    final toneUrl = Uri.file(writeTone(Directory.systemTemp).path).toString();
    playerA.resolver = (track) async => ResolvedAudio(url: track.url);
    playerB.resolver = (track) async => ResolvedAudio(url: track.url);
    final togetherA = ListenTogetherController(online: onlineA, player: playerA);
    final togetherB = ListenTogetherController(online: onlineB, player: playerB);
    try {
      expect(await waitFor(() => onlineA.isConnected && onlineB.isConnected), isTrue, reason: 'server not reachable: ${onlineA.message}');

      final queue = [
        fakeOnline('tg1', '第一首 · 夜色', toneUrl),
        fakeOnline('tg2', '第二首 · 柔光', toneUrl),
        fakeOnline('tg3', '第三首 · 雨后', toneUrl),
      ];
      await playerA.playQueue(queue, startIndex: 0);
      expect(await waitFor(() => playerA.isPlaying && playerA.current?.id == 'tg1'), isTrue, reason: 'host playback did not start: ${playerA.error}');
      await playerA.seek(const Duration(seconds: 2));

      final hosted = await togetherA.hostRoom(nickname: '房主小月', roomName: '周五夜聊', allowGuestControl: true);
      expect(hosted, isTrue, reason: togetherA.error);
      final code = togetherA.code!;
      // ignore: avoid_print
      print('ROOM created code=$code version=${togetherA.stateVersion}');
      expect(code.length, 6);
      expect(togetherA.isHost, isTrue);

      final joined = await togetherB.joinRoom(code: code, nickname: '成员阿星');
      expect(joined, isTrue, reason: togetherB.error);
      expect(togetherB.isGuest, isTrue);
      expect(await waitFor(() => playerB.current?.id == 'tg1' && playerB.isPlaying), isTrue, reason: 'guest should follow host track: ${playerB.error} ${togetherB.error}');
      expect(playerB.queue.length, 3);
      // ignore: avoid_print
      print('JOIN guest track=${playerB.current?.title} playing=${playerB.isPlaying} pos=${playerB.position.inMilliseconds} members=${togetherA.members.length}');
      expect(await waitFor(() => togetherA.members.length == 2, timeout: const Duration(seconds: 5)), isTrue);

      // ---- Host pauses -> guest pauses.
      await playerA.togglePlayPause();
      expect(await waitFor(() => !playerA.isPlaying, timeout: const Duration(seconds: 3)), isTrue);
      expect(await waitFor(() => !playerB.isPlaying, timeout: const Duration(seconds: 8)), isTrue, reason: 'guest should pause');
      // ignore: avoid_print
      print('PAUSE synced');

      // ---- Host resumes -> guest resumes.
      await playerA.togglePlayPause();
      expect(await waitFor(() => playerA.isPlaying && playerB.isPlaying, timeout: const Duration(seconds: 8)), isTrue, reason: 'guest should resume');

      // ---- Host skips -> guest switches track.
      await playerA.next();
      expect(await waitFor(() => playerA.current?.id == 'tg2' && playerB.current?.id == 'tg2', timeout: const Duration(seconds: 10)), isTrue, reason: 'guest should follow next track (host=${playerA.current?.id} guest=${playerB.current?.id} err=${togetherB.error})');
      // ignore: avoid_print
      print('NEXT synced track=${playerB.current?.title}');

      // ---- Guest adds a song from search -> both queues grow in sync.
      final addedByGuest = await togetherB.addTrackToQueue(fakeOnline('tg4', '成员加的星光', toneUrl));
      expect(addedByGuest, isTrue, reason: togetherB.error);
      expect(await waitFor(() => playerB.queue.length == 4 && playerA.queue.length == 4, timeout: const Duration(seconds: 8)), isTrue,
          reason: 'queues should sync after guest adds a song (host=${playerA.queue.length} guest=${playerB.queue.length} err=${togetherA.error})');
      expect(playerA.queue.last.title, '成员加的星光');
      expect(playerB.current?.id, 'tg2');
      // ignore: avoid_print
      print('QUEUE_ADD synced host=${playerA.queue.length} guest=${playerB.queue.length}');

      // ---- Host seeks -> guest catches up.
      await waitFor(() => playerA.isPlaying && playerB.isPlaying, timeout: const Duration(seconds: 6));
      await playerA.seek(const Duration(seconds: 14));
      final seekSynced = await waitFor(() {
        final diff = (playerA.position.inMilliseconds - playerB.position.inMilliseconds).abs();
        return diff < 2600;
      }, timeout: const Duration(seconds: 8));
      // ignore: avoid_print
      print('SEEK host=${playerA.position.inMilliseconds} guest=${playerB.position.inMilliseconds} synced=$seekSynced err=${togetherB.error}');
      expect(seekSynced, isTrue);
      // Guest should stay close to the host timeline (lyrics in step).
      final drift = (playerA.position.inMilliseconds - playerB.position.inMilliseconds).abs();
      expect(drift, lessThan(1800), reason: 'host and guest playback positions should stay aligned');

      // ---- Guest control is allowed: guest skips -> host follows.
      await playerB.next();
      expect(await waitFor(() => playerB.current?.id == 'tg3' && playerA.current?.id == 'tg3', timeout: const Duration(seconds: 10)), isTrue, reason: 'host should follow guest control (host=${playerA.current?.id} guest=${playerB.current?.id})');
      // ignore: avoid_print
      print('GUEST_CONTROL synced track=${playerA.current?.title}');

      // ---- Host revokes guest control.
      await togetherA.setGuestControl(false);
      expect(await waitFor(() => !togetherB.allowGuestControl, timeout: const Duration(seconds: 6)), isTrue, reason: 'guest should learn that control was revoked');
      expect(togetherB.canControlPlayback, isFalse);
      expect(togetherA.canControlPlayback, isTrue);

      // Guest local skip is pulled back by the room on the next poll.
      await playerB.next();
      if (playerB.current?.id == 'tg1') {
        expect(await waitFor(() => playerB.current?.id == 'tg3', timeout: const Duration(seconds: 8)), isTrue, reason: 'guest should be pulled back to the room state');
      }
      // ignore: avoid_print
      print('REVOKE enforced guestTrack=${playerB.current?.id}');

      // ---- Guest leaves -> host sees one member left.
      await togetherB.leave();
      expect(togetherB.isActive, isFalse);
      expect(await waitFor(() => togetherA.members.length == 1, timeout: const Duration(seconds: 5)), isTrue);

      // ---- Host ends the room -> closed for everyone.
      final endedCode = togetherA.code!;
      await togetherA.leave();
      expect(togetherA.isActive, isFalse);
      final rejoin = await togetherB.joinRoom(code: endedCode, nickname: '迟到的人');
      expect(rejoin, isFalse);
      expect(togetherB.error, isNotNull);
      // ignore: avoid_print
      print('CLOSED rejoinError=${togetherB.error}');
    } finally {
      await togetherA.leave();
      await togetherB.leave();
      togetherA.dispose();
      togetherB.dispose();
      playerA.dispose();
      playerB.dispose();
      onlineA.dispose();
      onlineB.dispose();
      a.library.dispose();
      b.library.dispose();
      a.settings.dispose();
      b.settings.dispose();
    }
  });
}
