import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/source.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/services/source_controller.dart';
import 'package:local_music/theme/app_theme.dart';
import 'package:local_music/utils/formatters.dart';
import 'package:local_music/utils/lyric_parser.dart';
import 'package:local_music/widgets/cover_art.dart';

void main() {
  group('LRC parser', () {
    test('parses timestamps, sorts lines and matches translations', () {
      const raw = '[00:10.50]Second line\n[00:02.00]First line\n[00:20.00]Third line';
      const trans = '[00:02.00]第一行\n[00:10.50]第二行';
      final lines = parseLyric(raw, translation: trans);
      expect(lines.length, 3);
      expect(lines.first.text, 'First line');
      expect(lines.first.time, const Duration(seconds: 2));
      expect(lines.first.translation, '第一行');
      expect(lines[1].time, const Duration(seconds: 10, milliseconds: 500));
      expect(lines[1].translation, '第二行');
      expect(lines[2].translation, '');
    });

    test('handles LXMUSIC word-by-word tags and multiple time tags', () {
      const raw = '[00:01.000]<0,36>测<36,36>试<50,60>歌<80,75>词\n[00:05.00][00:09.00]重复';
      final lines = parseLyric(raw);
      expect(lines.length, 3);
      expect(lines[0].text, '测试歌词');
      expect(lines[1].text, '重复');
      expect(lines[2].time, const Duration(seconds: 9));
    });

    test('finds the active line for a playback position', () {
      final lines = parseLyric('[00:00.00]a\n[00:05.00]b\n[00:10.00]c');
      expect(activeLyricIndex(lines, const Duration(seconds: 1)), 0);
      expect(activeLyricIndex(lines, const Duration(seconds: 7)), 1);
      expect(activeLyricIndex(lines, const Duration(seconds: 12)), 2);
    });

    test('keeps plain text lyrics as zero-time lines', () {
      final lines = parseLyric('line one\nline two');
      expect(lines.length, 2);
      expect(lines.every((l) => l.time == Duration.zero), isTrue);
    });
  });

  group('Data source format detection', () {
    test('detects MusicFree CommonJS plugins', () {
      const script = '''
        module.exports = {
          platform: "Demo",
          async search(query, page, type) { return { data: [], isEnd: true }; },
          async getMediaSource(item, quality) { return { url: "https://example.com/a.mp3" }; }
        };
      ''';
      expect(SourceController.detectFormat(script), SourceFormat.musicfree);
    });

    test('detects LXMUSIC event scripts', () {
      const script = '''
        const { EVENT_NAMES, on, send } = globalThis.lx;
        on(EVENT_NAMES.request, ({ source, action, info }) => Promise.resolve("https://example.com/a.mp3"));
        send(EVENT_NAMES.inited, { sources: { kw: { name: "kw", type: "music", actions: ["musicUrl"], qualitys: ["128k"] } } });
      ''';
      expect(SourceController.detectFormat(script), SourceFormat.lx);
    });

    test('returns null for unrelated text', () {
      expect(SourceController.detectFormat('console.log("hello")'), isNull);
    });
  });

  group('Formatters and models', () {
    test('formats durations', () {
      expect(formatDuration(const Duration(seconds: 75)), '1:15');
      expect(formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
      expect(formatDuration(null), '--:--');
    });

    test('Track json round trip keeps online metadata', () {
      final track = Track(
        id: 'online_1',
        title: 'Song',
        artist: 'Artist',
        album: 'Album',
        durationMs: 123000,
        origin: TrackOrigin.online,
        platform: 'Demo',
        extra: const {'id': 'abc', 'foo': 1},
        artworkUrl: 'https://example.com/cover.jpg',
      );
      final restored = Track.fromJson(track.toJson());
      expect(restored.title, 'Song');
      expect(restored.origin, TrackOrigin.online);
      expect(restored.extra?['id'], 'abc');
      expect(restored.duration, const Duration(seconds: 123));
    });
  });

  testWidgets('CoverArt renders deterministic fallback artwork', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const Scaffold(
          body: Center(
            child: CoverArt(title: 'No Artwork', size: 120),
          ),
        ),
      ),
    );
    expect(find.byType(CoverArt), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
