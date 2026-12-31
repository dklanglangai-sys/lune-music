import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/app_settings.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/services/library_controller.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/stats_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:local_music/utils/share_codec.dart';
import 'package:local_music/models/online.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('New settings', () {
    late Directory temp;
    late StorageService storage;
    late SettingsController settings;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_new_settings_');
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

    test('immersive playback and emotion visualizer default to off and persist', () async {
      expect(settings.immersivePlayback, isFalse);
      expect(settings.emotionVisualizerEnabled, isFalse);

      await settings.setImmersivePlayback(true);
      await settings.setEmotionVisualizerEnabled(true);

      final reloaded = SettingsController(storage);
      await reloaded.init();
      expect(reloaded.immersivePlayback, isTrue);
      expect(reloaded.emotionVisualizerEnabled, isTrue);
      reloaded.dispose();
    });

    test('media notification preference defaults to on and persists when turned off', () async {
      expect(settings.mediaNotificationEnabled, isTrue);
      await settings.setMediaNotificationEnabled(false);
      final reloaded = SettingsController(storage);
      await reloaded.init();
      expect(reloaded.mediaNotificationEnabled, isFalse);
      await reloaded.setMediaNotificationEnabled(true);
      expect(reloaded.mediaNotificationEnabled, isTrue);
      reloaded.dispose();
    });

    test('lyric animation includes word-by-word style', () {
      expect(LyricAnimationStyle.values.length, 9);
      expect(LyricAnimationStyle.typewriter.label, '打字机');
      expect(LyricAnimationStyle.marker.label, '荧光笔');
      expect(LyricAnimationStyle.bounce.label, '字粒弹跳');
      expect(LyricAnimationStyle.focus.supportsTapSeek, isTrue);
      expect(LyricAnimationStyle.wave.supportsTapSeek, isFalse);
      expect(LyricAnimationStyle.neon.supportsTapSeek, isFalse);
      expect(LyricAnimationStyle.values.map((e) => e.description), everyElement(isNotEmpty));
    });
  });

  group('Listening stats leaderboard and recent plays', () {
    late Directory temp;
    late StorageService storage;
    late ListeningStatsController stats;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_new_stats_');
      storage = StorageService(overrideRoot: temp);
      await storage.init();
      stats = ListeningStatsController(storage);
      await stats.init();
      stats.clock = () => DateTime(2026, 12, 28, 20);
    });

    tearDown(() async {
      stats.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    Track track(String id, String title) => Track(id: id, title: title, artist: '歌手$id', album: '专辑', origin: TrackOrigin.local, platform: '本地音乐');

    test('ranking lists every track ordered by play count for day / month / year', () async {
      final a = track('a', 'A');
      final b = track('b', 'B');
      final c = track('c', 'C');
      final d = track('d', 'D');
      stats.recordPlay(a);
      for (var i = 0; i < 3; i++) {
        stats.recordPlay(b);
      }
      for (var i = 0; i < 2; i++) {
        stats.recordPlay(c);
      }
      stats.recordPlay(d);
      stats.recordPlay(d);
      stats.recordPlay(d);
      stats.recordPlay(d);

      for (final period in StatsPeriod.values) {
        final s = stats.summary(period);
        expect(s.topTracks.length, 4);
        expect(s.topTracks.first.title, 'D');
        expect(s.topTracks.first.plays, 4);
        expect(s.topTracks.map((t) => t.plays).toList(), [4, 3, 2, 1]);
        expect(s.topTracks.every((t) => t.trackId.isNotEmpty), isTrue);
      }
    });

    test('recent plays record newest first, dedupe and survive reload', () async {
      final a = track('a', '花海');
      final b = track('b', '晴天');
      stats.recordPlay(a);
      stats.recordPlay(b);
      stats.recordPlay(a);
      expect(stats.recentPlays.length, 2);
      expect(stats.recentPlays.first.track.title, '花海');
      expect(stats.recentPlays.last.track.title, '晴天');

      await stats.persist();
      final reloaded = ListeningStatsController(storage);
      reloaded.clock = () => DateTime(2026, 12, 28, 20);
      await reloaded.init();
      expect(reloaded.recentPlays.length, 2);
      expect(reloaded.recentPlays.first.track.id, 'a');
      expect(reloaded.recentPlays.first.track.title, '花海');
      expect(reloaded.recentPlays.first.playedAtMs, greaterThan(0));
      reloaded.dispose();
    });

    test('recent plays are recorded per day: same song once a day, kept across days', () {
      final a = track('a', '花海');
      final b = track('b', '晴天');
      // Cross-day history requires a retention window larger than the default 1 day.
      stats.setRecentRetentionDays(7);
      stats.clock = () => DateTime(2026, 12, 27, 9);
      stats.recordPlay(a);
      stats.recordPlay(a);
      expect(stats.recentPlays.length, 1);
      expect(stats.recentPlays.first.playedAtMs, DateTime(2026, 12, 27, 9).millisecondsSinceEpoch);

      // Next day: same song played again becomes a new per-day entry.
      stats.clock = () => DateTime(2026, 12, 28, 21);
      stats.recordPlay(b);
      stats.recordPlay(a);
      stats.recordPlay(a);
      expect(stats.recentPlays.length, 3);
      expect(stats.recentPlays.map((e) => e.track.id).toList(), ['a', 'b', 'a']);
      expect(stats.recentPlays.first.playedAtMs, DateTime(2026, 12, 28, 21).millisecondsSinceEpoch);
      expect(stats.recentPlays.last.playedAtMs, DateTime(2026, 12, 27, 9).millisecondsSinceEpoch);

      final now = DateTime(2026, 12, 28, 22);
      expect(recentDayLabel(DateTime(2026, 12, 28, 8), now), '今天');
      expect(recentDayLabel(DateTime(2026, 12, 27, 23), now), '昨天');
      expect(recentDayLabel(DateTime(2026, 12, 20), now), '12 月 20 日');
      expect(recentDayLabel(DateTime(2025, 12, 20), now), '2025 年 12 月 20 日');
    });
  });

  group('Offline share link codec', () {
    test('encodes playlist snapshot into a link and decodes it back losslessly', () {
      const tracks = [
        Track(id: 'o1', title: '花海', artist: '周杰伦', album: '魔杰座', origin: TrackOrigin.online, platform: '小枸音乐', extra: {'__sourceId': 'xiaogou', 'songmid': 'abc'}),
        Track(id: 'o2', title: '晴天', artist: '周杰伦', album: '叶惠美', origin: TrackOrigin.online, platform: '小秋音乐', extra: {'__sourceId': 'xiaoqiu'}),
      ];
      final link = encodeShareLink(title: '周杰伦精选', description: '青春回忆', ownerName: 'Luna', expiresAtMs: 4102444800000, tracks: tracks);
      expect(link, startsWith('lune://share/'));
      // Old-style code parser must not mistake the payload for a share code.
      expect(parseShareLink(link), isNull);

      final decoded = decodeShareLink('好友分享了歌单：$link 快来听')!;
      expect(decoded.title, '周杰伦精选');
      expect(decoded.description, '青春回忆');
      expect(decoded.ownerName, 'Luna');
      expect(decoded.expiresAtMs, 4102444800000);
      expect(decoded.tracks.length, 2);
      expect(decoded.tracks.first.title, '花海');
      expect(decoded.tracks.first.extra?['songmid'], 'abc');
      expect(decoded.tracks.first.extra?['__sourceId'], 'xiaogou');
      expect(decoded.tracks.last.artist, '周杰伦');
      expect(decodeShareLink('http://example.com/s/ABCD2345'), isNull);
    });

    test('rejects corrupted payloads', () {
      expect(() => decodeShareLink('lune://share/bm90LWd6aXA'), throwsFormatException);
    });
  });

  group('Downloaded tracks become local music', () {
    late Directory temp;
    late StorageService storage;
    late LibraryController library;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lune_dl_local_');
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

    test('downloaded online track is local, keeps original metadata hidden, and shows as local', () async {
      final dir = Directory(p.join(temp.path, 'downloads'))..createSync(recursive: true);
      final file = File(p.join(dir.path, '花海 - 周杰伦.mp3'));
      await File('test/fixtures/sample.mp3').copy(file.path);

      const source = Track(
        id: 'online_xiaogou_1',
        title: '花海',
        artist: '周杰伦',
        album: '魔杰座',
        origin: TrackOrigin.online,
        platform: '小枸音乐',
        artworkUrl: 'https://example.com/huahai.jpg',
        extra: {'__sourceId': 'src_xiaogou', 'songmid': 'abc123'},
      );

      final added = await library.addDownloadedFile(file.path, source);
      expect(added, isNotNull);
      expect(added!.isLocal, isTrue);
      expect(added.origin, TrackOrigin.local);
      expect(added.platform, '本地音乐');
      expect(added.sourceLabel, '本地音乐');
      expect(added.title, '花海');
      expect(added.artist, '周杰伦');
      expect(added.album, '魔杰座');
      expect(added.artworkUrl, 'https://example.com/huahai.jpg');
      expect(added.filePath, p.normalize(file.path));
      expect(added.isDownloaded, isTrue);
      // Original tags / source stay in extra data but are hidden in the UI.
      expect(added.extra?['originalPlatform'], '小枸音乐');
      expect(added.extra?['originalSource'], '小枸音乐');
      expect(added.extra?['originalId'], 'online_xiaogou_1');
      expect(added.extra?['songmid'], 'abc123');

      // It is part of local library, search and survives reload.
      expect(library.localCount, 1);
      expect(library.trackById(added.id)?.isLocal, isTrue);
      expect(library.searchLocal('花海').single.platform, '本地音乐');
      expect(library.albums.any((a) => a.title == '魔杰座'), isTrue);

      final reloaded = LibraryController(storage);
      await reloaded.init();
      final persisted = reloaded.trackById(added.id);
      expect(persisted, isNotNull);
      expect(persisted!.isLocal, isTrue);
      expect(persisted.platform, '本地音乐');
      expect(persisted.originalSource, '小枸音乐');
      reloaded.dispose();
    });
  });
}
