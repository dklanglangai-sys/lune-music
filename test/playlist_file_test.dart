import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/online.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/utils/playlist_file_codec.dart';

void main() {
  const tracks = [
    Track(
      id: 'o1',
      title: '花海',
      artist: '周杰伦',
      album: '魔杰座',
      durationMs: 239000,
      origin: TrackOrigin.online,
      platform: '小枸音乐',
      url: 'https://example.com/huahai.mp3',
      extra: {'__sourceId': 'xiaogou', 'songmid': 'abc'},
    ),
    Track(
      id: 'l1',
      title: 'Midnight Drive',
      artist: 'Lune Studio',
      album: 'After Hours',
      durationMs: 63000,
      origin: TrackOrigin.local,
      filePath: '/storage/emulated/0/Music/midnight.mp3',
      platform: '本地音乐',
    ),
  ];

  void expectLossless(SharedPlaylist decoded) {
    expect(decoded.title, '周杰伦精选');
    expect(decoded.description, '青春回忆');
    expect(decoded.ownerName, 'Luna');
    expect(decoded.expiresAtMs, 4102444800000);
    expect(decoded.tracks.length, 2);
    final first = decoded.tracks.first;
    expect(first.id, 'o1');
    expect(first.title, '花海');
    expect(first.artist, '周杰伦');
    expect(first.album, '魔杰座');
    expect(first.durationMs, 239000);
    expect(first.platform, '小枸音乐');
    expect(first.extra?['__sourceId'], 'xiaogou');
    expect(first.extra?['songmid'], 'abc');
    final second = decoded.tracks.last;
    expect(second.id, 'l1');
    expect(second.title, 'Midnight Drive');
    // Shared local tracks arrive as online placeholders flagged as local.
    expect(second.origin, TrackOrigin.online);
    expect(second.extra?[kSharedLocalKey], isTrue);
    expect(second.platform, '本地音乐');
    expect(second.durationMs, 63000);
    // Local file paths are never written into shareable files.
    expect(second.filePath, isNull);
  }

  group('Playlist file codec', () {
    test('.lune JSON round trip is lossless', () {
      final content = encodePlaylistFile(
        PlaylistFileFormat.lune,
        title: '周杰伦精选',
        description: '青春回忆',
        ownerName: 'Luna',
        expiresAtMs: 4102444800000,
        tracks: tracks,
      );
      final decoded = decodePlaylistFile(content, fileName: '周杰伦精选.lune');
      expectLossless(decoded);
    });

    test('.m3u8 round trip is lossless and stays readable by other players', () {
      final content = encodePlaylistFile(
        PlaylistFileFormat.m3u,
        title: '周杰伦精选',
        description: '青春回忆',
        ownerName: 'Luna',
        expiresAtMs: 4102444800000,
        tracks: tracks,
      );
      expect(content, startsWith('#EXTM3U\n'));
      expect(content, contains('#PLAYLIST:周杰伦精选'));
      expect(content, contains('#EXTINF:239,周杰伦 - 花海'));
      expect(content, contains('https://example.com/huahai.mp3'));
      expectLossless(decodePlaylistFile(content, fileName: '周杰伦精选.m3u8'));
    });

    test('.txt round trip is lossless', () {
      final content = encodePlaylistFile(
        PlaylistFileFormat.txt,
        title: '周杰伦精选',
        description: '青春回忆',
        ownerName: 'Luna',
        expiresAtMs: 4102444800000,
        tracks: tracks,
      );
      expect(content, contains('# Lune 歌单：周杰伦精选'));
      expect(content, contains('1. 周杰伦 - 花海'));
      expectLossless(decodePlaylistFile(content, fileName: '周杰伦精选.txt'));
    });

    test('plain M3U files from other players import as placeholder tracks', () {
      const m3u = '#EXTM3U\n#EXTINF:200,周杰伦 - 晴天\nhttps://example.com/qingtian.mp3\n#EXTINF:180,简单爱\n';
      final decoded = decodePlaylistFile(m3u, fileName: '老歌单.m3u');
      expect(decoded.title, '老歌单');
      expect(decoded.tracks.length, 2);
      expect(decoded.tracks.first.title, '晴天');
      expect(decoded.tracks.first.artist, '周杰伦');
      expect(decoded.tracks.first.platform, '歌单导入');
      expect(decoded.tracks.last.title, '简单爱');
      expect(decoded.tracks.last.artist, '未知歌手');
    });

    test('plain text lists import as placeholder tracks', () {
      const txt = '周杰伦 - 花海\n林俊杰 - 江南\n# a comment line\n';
      final decoded = decodePlaylistFile(txt, fileName: 'KTV 必点.txt');
      expect(decoded.title, 'KTV 必点');
      expect(decoded.tracks.length, 2);
      expect(decoded.tracks.first.title, '花海');
      expect(decoded.tracks.first.artist, '周杰伦');
      expect(decoded.tracks.last.title, '江南');
    });

    test('corrupted and empty files are rejected with a friendly error', () {
      expect(() => decodePlaylistFile('   '), throwsFormatException);
      expect(() => decodePlaylistFile('{not-json'), throwsFormatException);
      expect(() => decodePlaylistFile('{"title":"x"}'), throwsFormatException);
    });

    test('legacy short expiry key is still understood', () {
      final legacy = '{"format":"lune-playlist","version":1,"title":"旧文件","exp":4102444800000,"tracks":[]}';
      final decoded = decodePlaylistFile(legacy);
      expect(decoded.title, '旧文件');
      expect(decoded.expiresAtMs, 4102444800000);
      expect(decoded.tracks, isEmpty);
    });

    test('file names are sanitised per format', () {
      expect(safePlaylistFileName('A/B:C*?', PlaylistFileFormat.lune), 'A_B_C_.lune');
      expect(safePlaylistFileName('   ', PlaylistFileFormat.m3u), 'Lune 歌单.m3u8');
      expect(safePlaylistFileName('夜跑', PlaylistFileFormat.txt), '夜跑.txt');
      expect(playlistFileMime(PlaylistFileFormat.lune), 'application/json');
      expect(expiresAtFromDays(null), isNull);
      expect(expiresAtFromDays(0), isNull);
      expect(expiresAtFromDays(7), greaterThan(DateTime.now().millisecondsSinceEpoch));
    });
  });
}
