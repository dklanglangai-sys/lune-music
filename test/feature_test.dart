import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:local_music/models/app_settings.dart';
import 'package:local_music/models/online.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/services/api_client.dart';
import 'package:local_music/services/library_controller.dart';
import 'package:local_music/services/online_controller.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:local_music/theme/app_theme.dart';
import 'package:path/path.dart' as p;

import 'support/seed.dart';

http.Response _jsonResponse(Object body, [int status = 200]) {
  return http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json; charset=utf-8'});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Appearance & playback preferences', () {
    late Directory temp;
    late StorageService storage;
    late SettingsController settings;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_prefs_test_');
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

    test('theme mode, accent, lyric switch, interruption policy and server persist', () async {
      // Lune 2.0 defaults to the dark theme for a fresh install.
      expect(settings.themeMode, AppThemeMode.dark);
      expect(settings.accentId, 'purple');
      expect(settings.lyricAnimationEnabled, isTrue);
      expect(settings.interruptionPolicy, InterruptionPolicy.pauseAndResume);
      expect(settings.serverUrl, isEmpty);

      await settings.setThemeMode(AppThemeMode.dark);
      await settings.setAccentId('blue');
      await settings.setLyricAnimationEnabled(false);
      await settings.setInterruptionPolicy(InterruptionPolicy.duck);
      await settings.setServerUrl('  http://192.168.1.20:8080/  ');

      final reloaded = SettingsController(storage);
      await reloaded.init();
      expect(reloaded.themeMode, AppThemeMode.dark);
      expect(reloaded.accentId, 'blue');
      expect(reloaded.lyricAnimationEnabled, isFalse);
      expect(reloaded.interruptionPolicy, InterruptionPolicy.duck);
      expect(reloaded.serverUrl, 'http://192.168.1.20:8080');
      expect(reloaded.hasServer, isTrue);

      // Invalid accent ids are ignored.
      await reloaded.setAccentId('not-a-colour');
      expect(reloaded.accentId, 'blue');
      reloaded.dispose();
    });

    test('system mode follows platform brightness while explicit modes do not', () async {
      // The Lune 2.0 default is dark; switch to system mode for this test.
      await settings.setThemeMode(AppThemeMode.system);
      settings.applyTheme(Brightness.dark);
      expect(settings.isDark(Brightness.dark), isTrue);
      expect(settings.isDark(Brightness.light), isFalse);
      expect(AppColors.isDark, isTrue);
      expect(AppColors.bg, const Color(0xFF090A10));

      settings.applyTheme(Brightness.light);
      expect(AppColors.isDark, isFalse);
      expect(AppColors.bg, const Color(0xFFF6F6FA));
    });

    test('switching accent recolours the palette tokens', () async {
      await settings.setThemeMode(AppThemeMode.light);
      settings.applyTheme(Brightness.light);
      expect(settings.accentId, 'purple');
      expect(AppColors.accent, const Color(0xFF9278E8));
      expect(AppColors.brandGradient.colors.first, const Color(0xFF9278E8));
      expect(AppColors.brandGradient.colors.last, const Color(0xFFC4B4FF));

      await settings.setAccentId('coral');
      settings.applyTheme(Brightness.light);
      expect(AppColors.accent, const Color(0xFFE86560));

      await settings.setAccentId('purple');
      await settings.setThemeMode(AppThemeMode.dark);
      settings.applyTheme(Brightness.dark);
      expect(AppColors.isDark, isTrue);
      expect(AppColors.accent, isNot(const Color(0xFF7B61FF)));
    });

    test('interruption decision table respects every policy', () {
      // pauseAndResume: pause on begin, resume on end.
      expect(
        interruptionActionFor(policy: InterruptionPolicy.pauseAndResume, begin: true, wasPlaying: true, pausedBySystem: false),
        InterruptionAction.pause,
      );
      expect(
        interruptionActionFor(policy: InterruptionPolicy.pauseAndResume, begin: false, wasPlaying: false, pausedBySystem: true),
        InterruptionAction.resume,
      );
      // pauseOnly: pause on begin, never auto-resume.
      expect(
        interruptionActionFor(policy: InterruptionPolicy.pauseOnly, begin: true, wasPlaying: true, pausedBySystem: false),
        InterruptionAction.pause,
      );
      expect(
        interruptionActionFor(policy: InterruptionPolicy.pauseOnly, begin: false, wasPlaying: false, pausedBySystem: true),
        InterruptionAction.none,
      );
      // duck: lower the volume, restore on end, never pause.
      expect(
        interruptionActionFor(policy: InterruptionPolicy.duck, begin: true, wasPlaying: true, pausedBySystem: false),
        InterruptionAction.duck,
      );
      expect(
        interruptionActionFor(policy: InterruptionPolicy.duck, begin: false, wasPlaying: true, pausedBySystem: false),
        InterruptionAction.none,
      );
      // Nothing playing and not paused by the system: ignore the event.
      expect(
        interruptionActionFor(policy: InterruptionPolicy.pauseAndResume, begin: true, wasPlaying: false, pausedBySystem: false),
        InterruptionAction.none,
      );
    });
  });

  group('Blacklist', () {
    late Directory temp;
    late StorageService storage;
    late LibraryController library;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_blacklist_test_');
      storage = StorageService(overrideRoot: temp);
      await storage.init();
      library = LibraryController(storage);
      await library.init();
      await seedLocalTracks(library, temp, count: 4);
    });

    tearDown(() async {
      await library.closeDatabase();
      library.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('blacklisting removes tracks from library, favorites and playlists but keeps the file', () async {
      expect(library.localCount, 4);
      final track = library.localTracks.first;
      final file = File(track.filePath!);
      expect(file.existsSync(), isTrue);
      await library.toggleFavorite(track);
      final pl = await library.createPlaylist('测试歌单');
      await library.addToPlaylist(pl.id, [track]);
      expect(library.favoriteTracks.any((t) => t.id == track.id), isTrue);
      expect(library.playlistTracks(pl.id).any((t) => t.id == track.id), isTrue);

      await library.addToBlacklist(track);

      expect(library.blacklistCount, 1);
      expect(library.isBlacklisted(track), isTrue);
      expect(library.localCount, 3);
      expect(library.isFavorite(track.id), isFalse);
      expect(library.playlistTracks(pl.id).any((t) => t.id == track.id), isFalse);
      // The local audio file is preserved on disk.
      expect(file.existsSync(), isTrue);

      // Persisted across restarts and still hidden.
      final reloaded = LibraryController(storage);
      await reloaded.init();
      expect(reloaded.blacklistCount, 1);
      expect(reloaded.blacklist.first.title, track.title);
      expect(reloaded.localTracks.any((t) => t.id == track.id), isFalse);
      reloaded.dispose();
    });

    test('scans, imports and rescans skip blacklisted files until removed from the blacklist', () async {
      final track = library.localTracks.first;
      await library.addToBlacklist(track);

      // Re-scanning the app music folder must not bring it back.
      await library.rescanAll();
      expect(library.localTracks.any((t) => t.id == track.id), isFalse);

      // Importing the same path is skipped as well.
      final imported = await library.importFiles([track.filePath!]);
      expect(imported, 0);

      // A custom folder containing a blacklisted file reports zero new tracks.
      final folder = await Directory(p.join(temp.path, 'custom_music')).create(recursive: true);
      final copy = await File(track.filePath!).copy(p.join(folder.path, 'copied.mp3'));
      await library.addToBlacklist(Track(
        id: 'local_custom_pending',
        title: '待拉黑',
        artist: 'x',
        album: 'y',
        origin: TrackOrigin.local,
        filePath: copy.path,
        platform: '本地音乐',
      ));
      final added = await library.scanFolder(folder.path);
      expect(added, 0);

      // Removing from the blacklist allows the file to be scanned again.
      await library.removeFromBlacklist(track.id);
      await library.rescanAll();
      expect(library.localTracks.any((t) => t.id == track.id), isTrue);
      final customEntry = library.blacklist.firstWhere((e) => e.filePath == copy.path);
      await library.removeFromBlacklist(customEntry.id);
      final rescanned = await library.scanFolder(folder.path);
      expect(rescanned, 1);
    });

    test('favorites and playlist additions ignore blacklisted tracks', () async {
      final track = library.localTracks[1];
      await library.addToBlacklist(track);
      await library.toggleFavorite(track);
      expect(library.isFavorite(track.id), isFalse);
      final pl = await library.createPlaylist('过滤测试');
      await library.addToPlaylist(pl.id, [track, library.localTracks.first]);
      expect(library.playlistTracks(pl.id).length, 1);
    });

    test('permanent removal deletes local files including custom folders', () async {
      final folder = await Directory(p.join(temp.path, 'outside')).create(recursive: true);
      final external = await File(p.join(folder.path, 'song.mp3')).writeAsBytes(List<int>.filled(32, 7));
      final added = await library.addExternalFile(external.path);
      expect(added, isNotNull);
      final trackId = added!.id;
      expect(library.localTracks.any((t) => t.id == trackId), isTrue);

      await library.removeTracks([trackId], deleteFiles: true, deleteExternalFiles: true);
      expect(library.localTracks.any((t) => t.id == trackId), isFalse);
      expect(external.existsSync(), isFalse);
    });
  });

  group('Online wire format & API client', () {
    test('trackToWire strips private fields and flags shared local tracks', () {
      const local = Track(
        id: 'local_1',
        title: '本地歌曲',
        artist: '歌手',
        album: '专辑',
        origin: TrackOrigin.local,
        filePath: '/storage/emulated/0/Music/a.mp3',
        lyric: '[00:00]hello',
        platform: '本地音乐',
      );
      final wire = trackToWire(local);
      expect(wire.containsKey('filePath'), isFalse);
      expect(wire.containsKey('lyric'), isFalse);
      expect(wire['origin'], 'online');
      expect((wire['extra'] as Map)[kSharedLocalKey], isTrue);

      final back = trackFromWire(wire)!;
      expect(back.extra?[kSharedLocalKey], isTrue);
      expect(back.filePath, isNull);

      const online = Track(
        id: 'kg_1',
        title: '在线歌曲',
        artist: '歌手',
        album: '专辑',
        origin: TrackOrigin.online,
        platform: '小枸音乐',
        extra: {'hash': 'abc'},
        lyric: 'long lyric',
      );
      final wireOnline = trackToWire(online);
      expect(wireOnline['platform'], '小枸音乐');
      expect((wireOnline['extra'] as Map)[kSharedLocalKey], isNull);
      expect(trackFromWire(wireOnline)!.extra?['hash'], 'abc');
      expect(trackFromWire({'id': '', 'title': 'x'}), isNull);
    });

    test('LuneApi sends payloads and maps responses and error envelopes', () async {
      final requests = <String>[];
      final client = MockClient((request) async {
        requests.add('${request.method} ${request.url.path}${request.url.query.isEmpty ? '' : '?${request.url.query}'}');
        if (request.url.path == '/api/health') {
          return _jsonResponse({'status': 'ok', 'service': 'lune-music-server', 'version': '1.2.0', 'database': 'up', 'serverTimeMs': 1});
        }
        if (request.url.path == '/api/shares' && request.method == 'POST') {
          final body = jsonDecode(request.body) as Map;
          expect(body['title'], '夜晚漫游');
          expect(body['expiresInDays'], 7);
          expect((body['tracks'] as List).first['id'], 't1');
          return _jsonResponse({'code': 'ABCD2345', 'title': '夜晚漫游', 'trackCount': 1, 'createdAtMs': 100, 'expiresAtMs': 200}, 201);
        }
        if (request.url.path == '/api/shares/EXPIRED1') {
          return _jsonResponse({'error': {'code': 'share_expired', 'message': '这个分享已过期'}}, 410);
        }
        if (request.url.path == '/api/shares/GOODCODE') {
          return _jsonResponse({
            'code': 'GOODCODE',
            'title': '朋友分享',
            'tracks': [
              {'id': 't1', 'title': '青花瓷', 'artist': '周杰伦', 'origin': 'online', 'platform': '小枸音乐'}
            ],
          });
        }
        return _jsonResponse({'error': {'code': 'not_found', 'message': 'missing'}}, 404);
      });
      final api = LuneApi('http://example.test:8080/', client: client);

      final health = await api.health();
      expect(health.status, 'ok');
      expect(health.version, '1.2.0');

      final created = await api.createShare(
        title: '夜晚漫游',
        expiresInDays: 7,
        tracks: [trackToWire(const Track(id: 't1', title: '青花瓷', artist: '周杰伦', album: '', origin: TrackOrigin.online))],
      );
      expect(created.code, 'ABCD2345');
      expect(created.expiresAtMs, 200);

      final shared = await api.getShare('goodcode');
      expect(shared.title, '朋友分享');
      expect(shared.tracks.single.title, '青花瓷');

      await expectLater(
        api.getShare('EXPIRED1'),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'share_expired').having((e) => e.statusCode, 'status', 410)),
      );

      await expectLater(
        api.let_(),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'not_found')),
      );
      expect(requests.first, 'GET /api/health');
      expect(requests[1], 'POST /api/shares');
      expect(requests[2], 'GET /api/shares/GOODCODE');
    });

    test('LuneApi maps transport failures to a friendly network error', () async {
      final api = LuneApi('http://example.test:8080', client: MockClient((_) async => throw const SocketException('down')));
      await expectLater(
        api.health(),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'network_error').having((e) => e.isNetwork, 'network', isTrue)),
      );
    });
  });

  group('OnlineController', () {
    late Directory temp;
    late StorageService storage;
    late SettingsController settings;
    late LibraryController library;
    bool serverUp = true;

    MockClient _client() {
      return MockClient((request) async {
        if (!serverUp) throw const SocketException('down');
        if (request.url.path == '/api/health') {
          return _jsonResponse({'status': 'ok', 'service': 'lune-music-server', 'version': '1.2.0', 'database': 'up', 'serverTimeMs': 1});
        }
        if (request.url.path == '/api/auth/register' && request.method == 'POST') {
          final body = jsonDecode(request.body) as Map;
          return _jsonResponse({
            'token': 'tok_test',
            'user': {'id': 1, 'username': body['username'], 'nickname': body['nickname'] ?? body['username']},
          }, 201);
        }
        if (request.url.path == '/api/auth/login' && request.method == 'POST') {
          final body = jsonDecode(request.body) as Map;
          return _jsonResponse({
            'token': 'tok_test',
            'user': {'id': 1, 'username': body['username'], 'nickname': '小月'},
          });
        }
        if (request.url.path == '/api/auth/me') {
          return _jsonResponse({'id': 1, 'username': 'xiaoyue', 'nickname': '小月'});
        }
        if (request.url.path == '/api/shares' && request.method == 'POST') {
          final body = jsonDecode(request.body) as Map;
          return _jsonResponse({
            'code': 'SHARE123',
            'title': body['title'],
            'trackCount': (body['tracks'] as List).length,
            'createdAtMs': 1,
            'url': 'http://example.test:8080/s/SHARE123',
          }, 201);
        }
        if (request.url.path == '/api/shares/SHARE123') {
          return _jsonResponse({
            'code': 'SHARE123',
            'title': '好友的歌单',
            'ownerName': '小月',
            'tracks': [
              {'id': 'o1', 'title': '在线歌', 'artist': 'A', 'origin': 'online', 'platform': '小枸音乐'},
              {'id': 'l1', 'title': '本地歌', 'artist': 'B', 'origin': 'online', 'platform': '本地音乐', 'extra': {kSharedLocalKey: true}},
            ],
          });
        }
        return _jsonResponse({'error': {'code': 'not_found', 'message': 'missing'}}, 404);
      });
    }

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_online_test_');
      storage = StorageService(overrideRoot: temp);
      await storage.init();
      settings = SettingsController(storage);
      await settings.init();
      library = LibraryController(storage);
      await library.init();
      await seedLocalTracks(library, temp, count: 1);
      serverUp = true;
    });

    tearDown(() async {
      await library.closeDatabase();
      await settings.closeDatabase();
      settings.dispose();
      library.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('starts disconnected without a server and connects after configuring one', () async {
      final online = OnlineController(settings, library, apiFactory: (url) => LuneApi(url, client: _client()));
      expect(online.state, ServerConnection.unconfigured);
      expect(online.isConnected, isFalse);
      expect(online.statusLabel, '未配置服务器');

      await settings.setServerUrl('http://example.test:8080');
      // Setting the URL triggers an automatic check; wait for it to settle.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(online.state, ServerConnection.connected);
      expect(online.baseUrl, 'http://example.test:8080');
      expect(online.info?.version, '1.2.0');

      await settings.setServerUrl('');
      expect(online.state, ServerConnection.unconfigured);
      online.dispose();
    });

    test('reports failure when the server is unreachable', () async {
      final online = OnlineController(settings, library, apiFactory: (url) => LuneApi(url, client: _client()));
      serverUp = false;
      await settings.setServerUrl('http://example.test:8080');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(online.state, ServerConnection.failed);
      expect(online.message, isNotNull);
      online.dispose();
    });

    test('prefers server links, falls back to offline links without a server and imports via pasted link', () async {
      final online = OnlineController(settings, library, apiFactory: (url) => LuneApi(url, client: _client()));
      final tracks = library.localTracks.take(1).toList();

      // No server configured: creating a server share reports null so callers
      // can fall back to a re-importable playlist file.
      expect(await online.tryCreateServerShare(title: '离线歌单', tracks: tracks), isNull);

      // Sharing still works by encoding the playlist in the offline link.
      final offline = await online.sharePlaylist(title: '离线歌单', description: '没有服务器也能分享', tracks: tracks);
      expect(offline.url, startsWith('lune://share/'));
      expect(offline.trackCount, 1);
      final offlineFetched = await online.fetchShareFromLink('快来看这个歌单：${offline.url}');
      expect(offlineFetched.title, '离线歌单');
      expect(offlineFetched.description, '没有服务器也能分享');
      expect(offlineFetched.tracks.single.title, tracks.first.title);
      expect(offlineFetched.tracks.single.extra?[kSharedLocalKey], isTrue);
      final offlinePlaylist = await online.importShared(offlineFetched);
      expect(offlinePlaylist.name, contains('离线歌单'));

      // With a connected server the snapshot is uploaded and a short link returned.
      await settings.setServerUrl('http://example.test:8080');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final direct = await online.tryCreateServerShare(title: '测试', tracks: tracks);
      expect(direct?.code, 'SHARE123');
      final created = await online.sharePlaylist(title: '测试', tracks: tracks);
      expect(created.code, 'SHARE123');
      expect(created.url, 'http://example.test:8080/s/SHARE123');

      final shared = await online.fetchShare('share123');
      expect(shared.title, '好友的歌单');
      expect(shared.tracks.length, 2);

      // A pasted server share link is parsed and points at the embedded server.
      final fromLink = await online.fetchShareFromLink('快来听 http://example.test:8080/s/share123 吧');
      expect(fromLink.code, 'SHARE123');
      expect(fromLink.tracks.length, 2);

      final playlist = await online.importShared(shared);
      final imported = library.playlistTracks(playlist.id);
      expect(playlist.description, contains('小月'));
      expect(imported.length, 2);
      expect(imported[0].title, '在线歌');
      expect(imported[1].extra?[kSharedLocalKey], isTrue);

      final saved = LibraryController(storage);
      await saved.init();
      expect(saved.playlistById(playlist.id)?.trackIds.length, 2);
      saved.dispose();

      await expectLater(
        online.sharePlaylist(title: '空', tracks: const []),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'empty_playlist')),
      );
      online.dispose();
    });
  });

  _shareLinkTests();
}

void _shareLinkTests() {
  group('Share link parsing', () {
    test('parses canonical server links, app links, messages and bare codes', () {
      final a = parseShareLink('http://192.168.1.10:8080/s/ABCD2345');
      expect(a?.code, 'ABCD2345');
      expect(a?.baseUrl, 'http://192.168.1.10:8080');

      final b = parseShareLink('https://music.example.com/s/abcd2345?from=chat');
      expect(b?.code, 'ABCD2345');
      expect(b?.baseUrl, 'https://music.example.com');

      final c = parseShareLink('lune://share/ABCD2345');
      expect(c?.code, 'ABCD2345');
      expect(c?.baseUrl, isNull);

      final d = parseShareLink('我在 Lune 音乐分享了歌单：http://10.0.0.2:8080/s/ZXCV9876 ，快来听！');
      expect(d?.code, 'ZXCV9876');
      expect(d?.baseUrl, 'http://10.0.0.2:8080');

      expect(parseShareLink('ZXCV9876')?.code, 'ZXCV9876');
      expect(parseShareLink('http://example.com/not-a-share'), isNull);
      expect(parseShareLink('   '), isNull);
    });
  });
}

extension on LuneApi {
  /// Calls an unknown path through the public share endpoint to verify the
  /// generic error envelope mapping.
  Future<SharedPlaylist> let_() => getShare('nope');
}
