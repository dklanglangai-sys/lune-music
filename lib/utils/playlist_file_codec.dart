import 'dart:convert';

import '../models/online.dart';
import '../models/track.dart';
import 'formatters.dart';

/// Playlist file formats offered when a playlist is exported without a server.
enum PlaylistFileFormat { lune, m3u, txt }

extension PlaylistFileFormatX on PlaylistFileFormat {
  String get label => switch (this) {
        PlaylistFileFormat.lune => 'Lune 歌单文件',
        PlaylistFileFormat.m3u => 'M3U 播放列表',
        PlaylistFileFormat.txt => '纯文本清单',
      };

  String get extension => switch (this) {
        PlaylistFileFormat.lune => 'lune',
        PlaylistFileFormat.m3u => 'm3u8',
        PlaylistFileFormat.txt => 'txt',
      };

  String get description => switch (this) {
        PlaylistFileFormat.lune => '完整保留歌曲与来源信息，适合备份和再次导入',
        PlaylistFileFormat.m3u => '通用播放列表，兼容其他播放器，也可在 Lune 中完整导入',
        PlaylistFileFormat.txt => '一行一首「歌手 - 歌名」，方便查看、复制与再次导入',
      };
}

String playlistFileMime(PlaylistFileFormat format) => switch (format) {
      PlaylistFileFormat.lune => 'application/json',
      PlaylistFileFormat.m3u => 'audio/x-mpegurl',
      PlaylistFileFormat.txt => 'text/plain',
    };

String safePlaylistFileName(String title, PlaylistFileFormat format) {
  var name = title.trim().replaceAll(RegExp(r'[\\/:*?"<>|\r\n]+'), '_');
  if (name.isEmpty) name = 'Lune 歌单';
  if (name.length > 60) name = name.substring(0, 60);
  return '$name.${format.extension}';
}

int? _expiryFor(int? expiresInDays) {
  if (expiresInDays == null || expiresInDays <= 0) return null;
  return DateTime.now().millisecondsSinceEpoch + expiresInDays * 86400000;
}

/// Serialises a playlist snapshot into one of the export formats.
String encodePlaylistFile(
  PlaylistFileFormat format, {
  required String title,
  String description = '',
  String ownerName = 'Lune',
  String coverUrl = '',
  int? expiresAtMs,
  required List<Track> tracks,
}) {
  final wire = tracks.map(trackToWire).toList();
  switch (format) {
    case PlaylistFileFormat.lune:
      return const JsonEncoder.withIndent('  ').convert({
        'format': 'lune-playlist',
        'version': 1,
        'title': title,
        'description': description,
        'ownerName': ownerName,
        'coverUrl': coverUrl,
        'createdAtMs': DateTime.now().millisecondsSinceEpoch,
        if (expiresAtMs != null) 'expiresAtMs': expiresAtMs,
        'trackCount': wire.length,
        'tracks': wire,
      });
    case PlaylistFileFormat.m3u:
      final b = StringBuffer('#EXTM3U\n');
      b.writeln('#PLAYLIST:${title.replaceAll(RegExp(r'[\r\n]+'), ' ')}');
      if (description.trim().isNotEmpty) {
        b.writeln('#LUNE-DESC:${description.replaceAll(RegExp(r'[\r\n]+'), ' ')}');
      }
      b.writeln('#LUNE-OWNER:${ownerName.replaceAll(RegExp(r'[\r\n]+'), ' ')}');
      if (expiresAtMs != null) b.writeln('#LUNE-EXPIRES:$expiresAtMs');
      for (var i = 0; i < tracks.length; i++) {
        final t = tracks[i];
        final seconds = ((t.durationMs ?? 0) / 1000).round();
        final label = t.artist.trim().isEmpty ? t.title : '${t.artist.trim()} - ${t.title}';
        b.writeln('#EXTINF:${seconds < 0 ? -1 : seconds},${label.replaceAll(RegExp(r'[\r\n]+'), ' ')}');
        // Standard M3U players ignore unknown comment lines, while Lune reads
        // them back to restore ids, platform and playback metadata losslessly.
        b.writeln('#EXT-X-LUNE-TRACK:${jsonEncode(wire[i])}');
        final uri = (t.url != null && t.url!.trim().isNotEmpty) ? t.url!.trim() : 'lune://track/${Uri.encodeComponent(t.id)}';
        b.writeln(uri.replaceAll(RegExp(r'[\r\n]+'), ''));
      }
      return b.toString();
    case PlaylistFileFormat.txt:
      final b = StringBuffer();
      b.writeln('# Lune 歌单：$title');
      if (description.trim().isNotEmpty) b.writeln('# 简介：${description.trim()}');
      if (ownerName.trim().isNotEmpty) b.writeln('# 分享者：${ownerName.trim()}');
      if (expiresAtMs != null) b.writeln('# 有效期至：$expiresAtMs');
      b.writeln('# 共 ${tracks.length} 首');
      for (var i = 0; i < tracks.length; i++) {
        final t = tracks[i];
        final artist = t.artist.trim().isEmpty ? '未知歌手' : t.artist.trim();
        final line = '$artist - ${t.title}'.replaceAll(RegExp(r'[\r\n]+'), ' ');
        // The hidden Lune tag keeps full metadata for lossless re-import;
        // other tools can simply ignore comment lines.
        b.writeln('${i + 1}. $line');
        b.writeln('#LUNE:${jsonEncode(wire[i])}');
      }
      return b.toString();
  }
}

/// Parses a playlist file previously exported by Lune (or a generic M3U /
/// text list) into a [SharedPlaylist] preview.
SharedPlaylist decodePlaylistFile(String content, {String? fileName}) {
  final text = content.replaceFirst('\uFEFF', '').trim();
  if (text.isEmpty) {
    throw const FormatException('歌单文件内容为空');
  }
  final fallbackTitle = _titleFromFileName(fileName);
  SharedPlaylist? parsed;
  if (text.startsWith('{')) {
    parsed = _decodeLuneJson(text, fallbackTitle);
  } else if (text.startsWith('#EXTM3U') || text.contains('#EXTINF')) {
    parsed = _decodeM3u(text, fallbackTitle);
  } else {
    parsed = _decodeTxt(text, fallbackTitle);
  }
  if (parsed == null) {
    throw const FormatException('无法识别的歌单文件，请选择 Lune 导出的 .lune / .m3u8 / .txt 文件');
  }
  return parsed;
}

String _titleFromFileName(String? fileName) {
  if (fileName == null) return '导入的歌单';
  var base = fileName.replaceAll('\\', '/').split('/').last;
  final dot = base.lastIndexOf('.');
  if (dot > 0) base = base.substring(0, dot);
  base = base.trim();
  return base.isEmpty ? '导入的歌单' : base;
}

SharedPlaylist? _decodeLuneJson(String text, String fallbackTitle) {
  dynamic map;
  try {
    map = jsonDecode(text);
  } catch (_) {
    throw const FormatException('歌单文件不是有效的 JSON，可能已损坏');
  }
  if (map is! Map) return null;
  final data = Map<String, dynamic>.from(map);
  final format = data['format']?.toString();
  if (format != null && format != 'lune-playlist') return null;
  final rawTracks = data['tracks'] ?? data['s'];
  if (rawTracks is! List) return null;
  final tracks = tracksFromWire(rawTracks);
  final title = (data['title'] ?? data['t'] ?? '').toString().trim();
  return SharedPlaylist(
    code: 'FILE',
    title: title.isEmpty ? fallbackTitle : title,
    description: (data['description'] ?? data['d'] ?? '').toString(),
    ownerName: (data['ownerName'] ?? data['o'] ?? '').toString(),
    coverUrl: (data['coverUrl'] ?? data['c'] ?? '').toString(),
    trackCount: tracks.length,
    viewCount: 1,
    createdAtMs: (data['createdAtMs'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
    expiresAtMs: ((data['expiresAtMs'] ?? data['exp']) as num?)?.toInt(),
    url: '',
    tracks: tracks,
  );
}

SharedPlaylist? _decodeM3u(String text, String fallbackTitle) {
  final lines = const LineSplitter().convert(text);
  final tracks = <Track>[];
  String title = '';
  String description = '';
  String owner = '';
  int? expiresAtMs;
  String? pendingInfo;
  bool luneTagConsumed = false;
  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#EXTM3U')) continue;
    if (line.startsWith('#PLAYLIST:')) {
      title = line.substring('#PLAYLIST:'.length).trim();
      continue;
    }
    if (line.startsWith('#LUNE-DESC:')) {
      description = line.substring('#LUNE-DESC:'.length).trim();
      continue;
    }
    if (line.startsWith('#LUNE-OWNER:')) {
      owner = line.substring('#LUNE-OWNER:'.length).trim();
      continue;
    }
    if (line.startsWith('#LUNE-EXPIRES:')) {
      expiresAtMs = int.tryParse(line.substring('#LUNE-EXPIRES:'.length).trim());
      continue;
    }
    if (line.startsWith('#EXT-X-LUNE-TRACK:') || line.startsWith('#LUNE-TRACK:')) {
      final payload = line.substring(line.indexOf(':') + 1);
      try {
        final track = trackFromWire(jsonDecode(payload));
        if (track != null) tracks.add(track);
      } catch (_) {}
      luneTagConsumed = true;
      pendingInfo = null;
      continue;
    }
    if (line.startsWith('#EXTINF:')) {
      pendingInfo = line.substring('#EXTINF:'.length);
      luneTagConsumed = false;
      continue;
    }
    if (line.startsWith('#')) continue;
    // URI line belonging to the entry above.
    if (luneTagConsumed) {
      luneTagConsumed = false;
      continue;
    }
    if (pendingInfo != null) {
      tracks.add(_placeholderFromExtInf(pendingInfo, line));
      pendingInfo = null;
    }
  }
  // Tolerate an EXTINF entry that is missing its trailing URI line.
  if (pendingInfo != null) {
    tracks.add(_placeholderFromExtInf(pendingInfo, ''));
  }
  if (title.trim().isEmpty) title = fallbackTitle;
  return SharedPlaylist(
    code: 'FILE',
    title: title,
    description: description,
    ownerName: owner,
    coverUrl: '',
    trackCount: tracks.length,
    viewCount: 1,
    createdAtMs: DateTime.now().millisecondsSinceEpoch,
    expiresAtMs: expiresAtMs,
    url: '',
    tracks: tracks,
  );
}

Track _placeholderFromExtInf(String info, String uri) {
  var durationMs = -1;
  var label = info;
  final comma = info.indexOf(',');
  if (comma >= 0) {
    final secs = int.tryParse(info.substring(0, comma).trim());
    if (secs != null && secs > 0) durationMs = secs * 1000;
    label = info.substring(comma + 1).trim();
  }
  String artist = '未知歌手';
  String title = label;
  final sep = label.indexOf(' - ');
  if (sep > 0) {
    artist = label.substring(0, sep).trim();
    title = label.substring(sep + 3).trim();
  }
  if (title.isEmpty) title = label.isEmpty ? '未知歌曲' : label;
  final id = 'file_${md5Hex('$artist|$title').substring(0, 12)}';
  return Track(
    id: id,
    title: title,
    artist: artist.isEmpty ? '未知歌手' : artist,
    album: '未知专辑',
    durationMs: durationMs > 0 ? durationMs : null,
    origin: TrackOrigin.online,
    platform: '歌单导入',
    url: uri.startsWith('http') ? uri : null,
    extra: {'id': id, 'platform': '歌单导入', 'fileName': uri},
    addedAtMs: DateTime.now().millisecondsSinceEpoch,
  );
}

SharedPlaylist? _decodeTxt(String text, String fallbackTitle) {
  final tracks = <Track>[];
  String title = '';
  String description = '';
  String owner = '';
  int? expiresAtMs;
  var lastWasPlaceholder = false;
  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#')) {
      if (line.startsWith('#LUNE:')) {
        try {
          final track = trackFromWire(jsonDecode(line.substring('#LUNE:'.length)));
          if (track != null) {
            if (lastWasPlaceholder && tracks.isNotEmpty) {
              tracks.removeLast();
            }
            tracks.add(track);
          }
        } catch (_) {}
        lastWasPlaceholder = false;
        continue;
      }
      final header = line.replaceFirst(RegExp(r'^[#\s]+'), '');
      if (header.startsWith('Lune 歌单：') || header.startsWith('Lune 歌单:')) {
        title = header.split(RegExp(r'[:：]')).skip(1).join(':').trim();
      } else if (header.startsWith('简介：') || header.startsWith('简介:')) {
        description = header.split(RegExp(r'[:：]')).skip(1).join(':').trim();
      } else if (header.startsWith('分享者：') || header.startsWith('分享者:')) {
        owner = header.split(RegExp(r'[:：]')).skip(1).join(':').trim();
      } else if (header.startsWith('有效期至：') || header.startsWith('有效期至:')) {
        expiresAtMs = int.tryParse(header.split(RegExp(r'[:：]')).skip(1).join(':').trim());
      }
      continue;
    }
    final entry = line.replaceFirst(RegExp(r'^\d+[.、)]\s*'), '').trim();
    if (entry.isEmpty) continue;
    String artist = '未知歌手';
    String songTitle = entry;
    final sep = entry.indexOf(' - ');
    if (sep > 0) {
      artist = entry.substring(0, sep).trim();
      songTitle = entry.substring(sep + 3).trim();
    }
    if (songTitle.isEmpty) continue;
    final id = 'file_${md5Hex('$artist|$songTitle').substring(0, 12)}';
    tracks.add(Track(
      id: id,
      title: songTitle,
      artist: artist.isEmpty ? '未知歌手' : artist,
      album: '未知专辑',
      origin: TrackOrigin.online,
      platform: '歌单导入',
      extra: {'id': id, 'platform': '歌单导入'},
      addedAtMs: DateTime.now().millisecondsSinceEpoch,
    ));
    lastWasPlaceholder = true;
  }
  return SharedPlaylist(
    code: 'FILE',
    title: title.trim().isEmpty ? fallbackTitle : title.trim(),
    description: description,
    ownerName: owner,
    coverUrl: '',
    trackCount: tracks.length,
    viewCount: 1,
    createdAtMs: DateTime.now().millisecondsSinceEpoch,
    expiresAtMs: expiresAtMs,
    url: '',
    tracks: tracks,
  );
}

/// Convenience wrapper used by tests and UI code that carries expiry days.
int? expiresAtFromDays(int? days) => _expiryFor(days);
