import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/app_settings.dart';
import 'package:local_music/services/database_service.dart';
import 'package:local_music/services/library_controller.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:local_music/utils/lyric_parser.dart';
import 'package:local_music/widgets/animated_lyrics.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Sort preferences, widget preferences and autoplay on launch', () {
    late Directory temp;
    late StorageService storage;
    late SettingsController settings;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_sort_settings_');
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

    test('autoplay on launch defaults to off and persists when enabled', () async {
      expect(settings.autoPlayOnLaunch, isFalse);
      await settings.setAutoPlayOnLaunch(true);
      expect(settings.autoPlayOnLaunch, isTrue);

      final reloaded = SettingsController(storage);
      await reloaded.init();
      expect(reloaded.autoPlayOnLaunch, isTrue);
      await reloaded.closeDatabase();
      reloaded.dispose();
    });

    test('songs / albums / artists sort choices persist across reload', () async {
      expect(settings.localSongSort, LocalSongSort.addedAt);
      expect(settings.albumSort, AlbumSort.title);
      expect(settings.artistSort, ArtistSort.name);

      await settings.setLocalSongSort(LocalSongSort.durationAsc);
      await settings.setAlbumSort(AlbumSort.songCount);
      await settings.setArtistSort(ArtistSort.songCount);

      final reloaded = SettingsController(storage);
      await reloaded.init();
      expect(reloaded.localSongSort, LocalSongSort.durationAsc);
      expect(reloaded.albumSort, AlbumSort.songCount);
      expect(reloaded.artistSort, ArtistSort.songCount);
      await reloaded.closeDatabase();
      reloaded.dispose();
    });

    test('widget style, size preset, custom cells and control scale persist', () async {
      expect(settings.widgetStyle, WidgetStyle.classic);
      expect(settings.widgetSize, WidgetSizePreset.medium);
      expect(settings.widgetCells, (4, 2));
      expect(settings.widgetControlScale, 1.0);

      await settings.setWidgetStyle(WidgetStyle.cover);
      await settings.setWidgetSize(WidgetSizePreset.large);
      expect(settings.widgetCells, (4, 3));

      await settings.setWidgetCustomCells(5, 4);
      await settings.setWidgetControlScale(1.25);
      expect(settings.widgetSize, WidgetSizePreset.custom);
      expect(settings.widgetCells, (5, 4));
      // Out-of-range control scales are clamped to a usable range.
      await settings.setWidgetControlScale(9.0);
      expect(settings.widgetControlScale, 1.35);

      final reloaded = SettingsController(storage);
      await reloaded.init();
      expect(reloaded.widgetStyle, WidgetStyle.cover);
      expect(reloaded.widgetSize, WidgetSizePreset.custom);
      expect(reloaded.widgetCells, (5, 4));
      expect(reloaded.widgetControlScale, 1.35);
      await reloaded.closeDatabase();
      reloaded.dispose();
    });

    test('mini player style defaults to classic, persists and offers four styles', () async {
      expect(settings.miniPlayerStyle, MiniPlayerStyle.classic);
      expect(MiniPlayerStyle.values.length, 4);
      expect(MiniPlayerStyle.values.map((e) => e.label).toSet().length, 4);
      expect(MiniPlayerStyle.values.map((e) => e.description), everyElement(isNotEmpty));

      await settings.setMiniPlayerStyle(MiniPlayerStyle.neon);
      final reloaded = SettingsController(storage);
      await reloaded.init();
      expect(reloaded.miniPlayerStyle, MiniPlayerStyle.neon);
      await reloaded.closeDatabase();
      reloaded.dispose();
    });

    test('all requested sort criteria have distinct labels', () {
      expect(LocalSongSort.values.length, 10);
      expect(LocalSongSort.values.map((e) => e.label).toSet().length, 10);
      expect(LocalSongSort.durationDesc.label, '时长（长到短）');
      expect(LocalSongSort.durationAsc.label, '时长（短到长）');
      expect(AlbumSort.values.map((e) => e.label).toList(), ['按标题', '按歌曲数量', '按年份']);
      expect(ArtistSort.values.map((e) => e.label).toList(), ['按姓名', '按歌曲数量']);
      expect(WidgetStyle.values.map((e) => e.providerName).toSet().length, 3);
      expect(WidgetSizePreset.values.length, 5);
    });
  });

  group('Local song / album / artist sorting from SQLite v3', () {
    late Directory temp;
    late StorageService storage;
    late DatabaseService database;
    late LibraryController library;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_sort_data_');
      storage = StorageService(overrideRoot: temp);
      await storage.init();
      database = DatabaseService(storage);
      await database.init();

      // Deliberately give every track a different order for every criterion so
      // a wrong comparator cannot accidentally pass.
      final rows = <Map<String, Object?>>[
        {
          'id': 's1',
          'title': 'Bravo',
          'artist': 'Zed',
          'album': 'Beta',
          'origin': 'local',
          'file_path': p.join(temp.path, 'c_zebra.mp3'),
          'platform': '本地音乐',
          'duration_ms': 100000,
          'file_size': 300,
          'year': 2010,
          'play_count': 5,
          'added_at_ms': 1000,
          'track_number': 2,
        },
        {
          'id': 's2',
          'title': 'Alpha',
          'artist': 'Ada',
          'album': 'Gamma',
          'origin': 'local',
          'file_path': p.join(temp.path, 'a_alpha.mp3'),
          'platform': '本地音乐',
          'duration_ms': 300000,
          'file_size': 100,
          'year': 2024,
          'play_count': 1,
          'added_at_ms': 3000,
          'track_number': 1,
        },
        {
          'id': 's3',
          'title': 'Charlie',
          'artist': 'Mia',
          'album': 'Gamma',
          'origin': 'local',
          'file_path': p.join(temp.path, 'b_middle.mp3'),
          'platform': '本地音乐',
          'duration_ms': 200000,
          'file_size': 200,
          'year': 2018,
          'play_count': 9,
          'added_at_ms': 2000,
          'track_number': 3,
        },
        {
          'id': 's4',
          'title': 'Delta',
          'artist': 'Mia',
          'album': 'Gamma',
          'origin': 'local',
          'file_path': p.join(temp.path, 'd_delta.mp3'),
          'platform': '本地音乐',
          'duration_ms': 150000,
          'file_size': 400,
          'year': 2022,
          'play_count': 3,
          'added_at_ms': 4000,
          'track_number': 4,
        },
      ];
      for (final row in rows) {
        File(row['file_path'] as String).writeAsBytesSync(<int>[]);
        await database.db.insert('tracks', row);
      }

      library = LibraryController(storage, database: database);
      await library.init();
    });

    tearDown(() async {
      await library.closeDatabase();
      library.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('SQLite v3 loads file size, year and play count', () {
      final t = library.trackById('s1')!;
      expect(t.fileSizeBytes, 300);
      expect(t.year, 2010);
      expect(t.playCount, 5);
      expect(t.fileName, 'c_zebra.mp3');
    });

    test('every local song sort criterion produces the expected order', () {
      expect(library.sortedSongs(LocalSongSort.title).map((t) => t.id).toList(), ['s2', 's1', 's3', 's4']);
      expect(library.sortedSongs(LocalSongSort.fileName).map((t) => t.id).toList(), ['s2', 's3', 's1', 's4']);
      expect(library.sortedSongs(LocalSongSort.size).map((t) => t.id).toList(), ['s4', 's1', 's3', 's2']);
      expect(library.sortedSongs(LocalSongSort.year).map((t) => t.id).toList(), ['s2', 's4', 's3', 's1']);
      expect(library.sortedSongs(LocalSongSort.playCount).map((t) => t.id).toList(), ['s3', 's1', 's4', 's2']);
      expect(library.sortedSongs(LocalSongSort.addedAt).map((t) => t.id).toList(), ['s4', 's2', 's3', 's1']);
      expect(library.sortedSongs(LocalSongSort.durationDesc).map((t) => t.id).toList(), ['s2', 's3', 's4', 's1']);
      expect(library.sortedSongs(LocalSongSort.durationAsc).map((t) => t.id).toList(), ['s1', 's4', 's3', 's2']);
      expect(library.sortedSongs(LocalSongSort.artist).map((t) => t.id).toList(), ['s2', 's3', 's4', 's1']);
      expect(library.sortedSongs(LocalSongSort.album).map((t) => t.id).toList(), ['s1', 's2', 's3', 's4']);
    });

    test('album and artist sorts use title / count / year and name / count', () {
      expect(library.sortedAlbums(AlbumSort.title).map((a) => a.title).toList(), ['Beta', 'Gamma', 'Gamma']);
      final byCount = library.sortedAlbums(AlbumSort.songCount);
      expect(byCount.first.title, 'Gamma');
      expect(byCount.first.tracks.length, 2);
      expect(library.sortedAlbums(AlbumSort.year).map((a) => a.year).toList(), [2024, 2018, 2010]);

      expect(library.sortedArtists(ArtistSort.name).map((a) => a.name).toList(), ['Ada', 'Mia', 'Zed']);
      expect(library.sortedArtists(ArtistSort.songCount).first.name, 'Mia');
    });

    test('play count increment updates memory, revision and SQLite', () async {
      final before = library.tracksRevision;
      await library.recordPlayIncrement('s2');
      expect(library.trackById('s2')!.playCount, 2);
      expect(library.tracksRevision, greaterThan(before));

      final rows = await database.db.query('tracks', where: 'id = ?', whereArgs: ['s2']);
      expect(rows.single['play_count'], 2);
    });
  });

  group('Lyric animation timing & tap-seek capability', () {
    final lines = [
      LyricLine(time: Duration.zero, text: '第一句'),
      LyricLine(time: const Duration(seconds: 4), text: '第二句'),
      LyricLine(time: const Duration(seconds: 9), text: '末句'),
    ];

    test('intermediate lines end at the next line timestamp', () {
      expect(lyricLineEnd(lines, 0), const Duration(seconds: 4));
      expect(lyricLineEnd(lines, 1), const Duration(seconds: 9));
    });

    test('last line runs until the song ends, so effects never finish early while singing', () {
      const total = Duration(minutes: 3, seconds: 20);
      expect(lyricLineEnd(lines, 2, songDuration: total), total);
      expect(lyricLineProgress(lines, 2, const Duration(milliseconds: 104500), songDuration: total), closeTo(0.5, 0.001));
      expect(lyricLineProgress(lines, 2, total, songDuration: total), 1.0);
      expect(lyricLineProgress(lines, 2, const Duration(seconds: 10), songDuration: total), lessThan(0.05));
    });

    test('animation progress is proportional to the real line span', () {
      const total = Duration(seconds: 30);
      expect(lyricLineProgress(lines, 1, const Duration(seconds: 4), songDuration: total), 0.0);
      expect(lyricLineProgress(lines, 1, const Duration(seconds: 6, milliseconds: 500), songDuration: total), 0.5);
      expect(lyricLineProgress(lines, 1, const Duration(seconds: 9), songDuration: total), 1.0);
    });

    test('tap-to-seek is enabled only for styles that support deterministic timing', () {
      expect(LyricAnimationStyle.typewriter.supportsTapSeek, isTrue);
      expect(LyricAnimationStyle.focus.supportsTapSeek, isTrue);
      expect(LyricAnimationStyle.karaoke.supportsTapSeek, isTrue);
      expect(LyricAnimationStyle.marker.supportsTapSeek, isTrue);
      expect(LyricAnimationStyle.wave.supportsTapSeek, isFalse);
      expect(LyricAnimationStyle.neon.supportsTapSeek, isFalse);
      expect(LyricAnimationStyle.bounce.supportsTapSeek, isTrue);
    });
  });
}
