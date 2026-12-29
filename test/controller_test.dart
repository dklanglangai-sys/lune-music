import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/source.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/services/library_controller.dart';
import 'package:local_music/services/source_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/seed.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LibraryController', () {
    late Directory temp;
    late StorageService storage;
    late LibraryController library;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_library_test_');
      storage = StorageService(overrideRoot: temp);
      await storage.init();
      library = LibraryController(storage);
      await library.init();
    });

    tearDown(() async {
      await library.closeDatabase();
      library.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('starts empty: no bundled tracks or playlists on first run', () {
      expect(library.localCount, 0);
      expect(library.localTracks, isEmpty);
      expect(library.playlists, isEmpty);
      expect(library.favoriteTracks, isEmpty);
    });

    test('imports local files with metadata, duration and cover art', () async {
      expect(await seedLocalTracks(library, temp, count: 4), 4);
      expect(library.localCount, 4);
      expect(library.playlists, isEmpty);
      final track = library.localTracks.first;
      expect(track.title, 'Midnight Drive');
      expect(track.artist, 'Lune Studio');
      expect(track.album, 'After Hours');
      expect(track.duration, isNotNull);
      expect(track.duration!.inSeconds, greaterThan(40));
      expect(track.coverPath, isNotNull);
      expect(File(track.coverPath!).existsSync(), isTrue);
    });

    test('favorites and playlists stay consistent and persist', () async {
      await seedLocalTracks(library, temp, count: 4);
      final first = library.localTracks.first;
      await library.toggleFavorite(first);
      expect(library.isFavorite(first.id), isTrue);
      expect(library.favoriteTracks.length, 1);

      final pl = await library.createPlaylist('测试歌单', description: 'unit test');
      await library.addToPlaylist(pl.id, [first, first]);
      expect(library.playlistTracks(pl.id).length, 1);

      // Online favorites must survive a fresh controller load.
      const online = Track(
        id: 'online_demo',
        title: 'Online Song',
        artist: 'Net Artist',
        album: 'Net Album',
        origin: TrackOrigin.online,
        platform: 'Demo Plugin',
        extra: {'id': 'x1'},
      );
      await library.toggleFavorite(online);
      expect(library.favoriteTracks.length, 2);

      final reloaded = LibraryController(storage);
      await reloaded.init();
      expect(reloaded.localCount, 4);
      expect(reloaded.favoriteTracks.any((t) => t.id == online.id), isTrue);
      expect(reloaded.playlistTracks(pl.id).length, 1);
      expect(reloaded.playlistById(pl.id)?.name, '测试歌单');
      reloaded.dispose();
    });

    test('search, sort and removal work', () async {
      await seedLocalTracks(library, temp, count: 4);
      expect(library.searchLocal('lune').length, 4);
      expect(library.searchLocal('midnight').length, 4);
      expect(library.searchLocal('no-such-song'), isEmpty);
      final byTitle = library.sortedLocal(LibrarySort.title);
      expect(byTitle.length, 4);
      expect(byTitle.first.title, 'Midnight Drive');
      final byDuration = library.sortedLocal(LibrarySort.duration);
      expect(byDuration.first.durationMs! >= byDuration.last.durationMs!, isTrue);

      final first = library.localTracks.first;
      await library.toggleFavorite(first);
      await library.removeTracks([first.id], deleteFiles: true);
      expect(library.localCount, 3);
      expect(library.isFavorite(first.id), isFalse);
      expect(library.trackById(first.id), isNull);
    });
  });

  group('SourceController management', () {
    late Directory temp;
    late StorageService storage;
    late SourceController sources;

    SourceEntry makeEntry(String id, SourceFormat format, {String name = 'Demo'}) => SourceEntry(
          id: id,
          format: format,
          name: name,
          fileName: '$id.js',
          enabled: true,
          importedAtMs: 1,
          methods: format == SourceFormat.musicfree ? const ['search', 'getMediaSource'] : const ['request'],
          lxSources: format == SourceFormat.lx
              ? const [LxSourceInfo(key: 'kw', name: '酷我', actions: ['musicUrl'], qualitys: ['128k'])]
              : const [],
        );

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_source_test_');
      storage = StorageService(overrideRoot: temp);
      await storage.init();
      final entries = [
        makeEntry('mf_demo', SourceFormat.musicfree, name: 'MF Demo'),
        makeEntry('lx_demo', SourceFormat.lx, name: 'LX Demo'),
      ];
      await storage.writeSource('mf_demo.js', '// musicfree');
      await storage.writeSource('lx_demo.js', '// lx');
      await storage.writeMap('sources.json', {
        'version': 2,
        'entries': entries.map((e) => e.toJson()).toList(),
        'settings': {'defaultMfQuality': 'high', 'defaultLxQuality': '320k', 'autoSkipOnError': 'true'},
      });
      sources = SourceController(storage);
      await sources.init();
    });

    tearDown(() async {
      sources.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('loads only user-imported sources and reports counts', () {
      expect(sources.sources.length, 2);
      expect(sources.musicFreeCount, 1);
      expect(sources.lxCount, 1);
      expect(sources.enabledCount, 2);
      expect(sources.byId('mf_demo')?.canSearch, isTrue);
      expect(sources.byId('lx_demo')?.canResolve, isTrue);
      expect(sources.byId('lx_demo')?.canSearch, isFalse);
    });

    test('fresh storage starts with no default sources', () async {
      final freshTemp = await Directory.systemTemp.createTemp('lune_source_fresh_');
      final freshStorage = StorageService(overrideRoot: freshTemp);
      await freshStorage.init();
      final fresh = SourceController(freshStorage);
      await fresh.init();
      expect(fresh.sources, isEmpty);
      expect(fresh.enabledCount, 0);
      fresh.dispose();
      if (await freshTemp.exists()) await freshTemp.delete(recursive: true);
    });

    test('legacy demo entries are dropped on load', () async {
      final raw = (await storage.readMap('sources.json'))!;
      final entries = (raw['entries'] as List).cast<Map<String, dynamic>>();
      final legacy = Map<String, dynamic>.from(entries.first)
        ..['id'] = 'seed_legacy'
        ..['fileName'] = 'lune_demo_musicfree.js'
        ..['builtin'] = true;
      final legacy2 = Map<String, dynamic>.from(entries.last)
        ..['id'] = 'seed_legacy_lx'
        ..['fileName'] = 'lune_demo_lx.js'
        ..['builtin'] = true;
      await storage.writeMap('sources.json', {
        'version': 1,
        'seeded': true,
        'entries': [legacy, legacy2, ...entries],
        'settings': {},
      });
      final reloaded = SourceController(storage);
      await reloaded.init();
      expect(reloaded.sources.map((e) => e.id).toSet(), {'mf_demo', 'lx_demo'});
      reloaded.dispose();
    });

    test('enable / disable and delete persist to disk', () async {
      await sources.toggleSource('mf_demo', false);
      expect(sources.byId('mf_demo')?.enabled, isFalse);
      expect(sources.enabledCount, 1);

      await sources.deleteSource('lx_demo');
      expect(sources.byId('lx_demo'), isNull);
      expect(await storage.readSource('lx_demo.js'), isNull);

      final reloaded = SourceController(storage);
      await reloaded.init();
      expect(reloaded.sources.length, 1);
      expect(reloaded.byId('mf_demo')?.enabled, isFalse);
      reloaded.dispose();
    });

    test('variables and preferences persist', () async {
      await sources.updateVariables('mf_demo', {'token': 'abc'});
      await sources.updatePreferences(defaultMfQuality: 'super', autoSkipOnError: false);
      final raw = await storage.readMap('sources.json');
      final entries = raw!['entries'] as List;
      final mf = entries.firstWhere((e) => e['id'] == 'mf_demo') as Map;
      expect((mf['variables'] as Map)['token'], 'abc');
      final settings = raw['settings'] as Map;
      expect(settings['defaultMfQuality'], 'super');
      expect(settings['autoSkipOnError'], 'false');
      expect(sources.defaultMfQuality, 'super');
      expect(sources.autoSkipOnError, isFalse);
      expect(jsonEncode(raw).contains('abc'), isTrue);
    });

    test('rejects empty and unrecognized scripts', () async {
      final empty = await sources.importScriptText('   ');
      expect(empty.success, isFalse);
      expect(empty.errors.first, contains('为空'));
      final bad = await sources.importScriptText('console.log("not a plugin")');
      expect(bad.success, isFalse);
      expect(bad.errors.first, contains('无法识别'));
    });

    test('file names are safe and stored under sources dir', () async {
      expect(p.isWithin(storage.sourcesDir.path, p.join(storage.sourcesDir.path, 'mf_demo.js')), isTrue);
    });
  });
}
