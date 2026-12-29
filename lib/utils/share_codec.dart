import 'dart:convert';
import 'dart:io' show gzip;

import '../models/online.dart';
import '../models/track.dart';

/// Offline share links carry the whole playlist snapshot inside the link itself
/// (JSON -> gzip -> base64url), so sharing needs neither a server nor an
/// account. Links look like `lune://share/<payload>`.
const String kOfflineSharePrefix = 'lune://share/';

final RegExp _offlineSharePattern = RegExp(r'lune://share/([A-Za-z0-9_\-=]+)');

/// Single-song share link prefix (`lune://track/<payload>`). Carries the song
/// metadata, source identifiers and, when available, a playable audio URL so a
/// recipient can locate and play the song right after pasting it into Lune.
const String kTrackSharePrefix = 'lune://track/';

final RegExp _trackSharePattern = RegExp(r'lune://track/([A-Za-z0-9_\-=]+)');

/// Encodes a playlist snapshot into a self-contained share link.
String encodeShareLink({
  required String title,
  String description = '',
  String ownerName = 'Lune',
  String coverUrl = '',
  int? expiresAtMs,
  required List<Track> tracks,
}) {
  final map = <String, dynamic>{
    'v': 1,
    't': title,
    'd': description,
    'o': ownerName,
    'c': coverUrl,
    if (expiresAtMs != null) 'exp': expiresAtMs,
    's': tracks.map(trackToWire).toList(),
  };
  final bytes = gzip.encode(utf8.encode(jsonEncode(map)));
  final b64 = base64UrlEncode(bytes).replaceAll('=', '');
  return '$kOfflineSharePrefix$b64';
}

/// Returns the embedded playlist when [input] contains an offline share link,
/// otherwise null. Throws [FormatException] if a link is found but corrupted.
SharedPlaylist? decodeShareLink(String input) {
  final match = _offlineSharePattern.firstMatch(input);
  if (match == null) return null;
  var payload = match.group(1)!;
  final pad = payload.length % 4;
  if (pad != 0) payload = payload.padRight(payload.length + (4 - pad), '=');
  try {
    final bytes = base64Url.decode(payload);
    final jsonText = utf8.decode(gzip.decode(bytes));
    final map = jsonDecode(jsonText);
    if (map is! Map) throw const FormatException('invalid payload');
    final data = Map<String, dynamic>.from(map);
    final rawTracks = data['s'];
    final tracks = tracksFromWire(rawTracks);
    final title = data['t']?.toString() ?? '分享歌单';
    return SharedPlaylist(
      code: 'OFFLINE',
      title: title.isEmpty ? '分享歌单' : title,
      description: data['d']?.toString() ?? '',
      ownerName: data['o']?.toString() ?? '',
      coverUrl: data['c']?.toString() ?? '',
      trackCount: tracks.length,
      viewCount: 1,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      expiresAtMs: (data['exp'] as num?)?.toInt(),
      url: match.group(0) ?? '',
      tracks: tracks,
    );
  } on FormatException {
    rethrow;
  } catch (e) {
    throw const FormatException('invalid share payload');
  }
}

/// Encodes a single track into a self-contained `lune://track/...` link.
String encodeTrackShareLink(Track track) {
  final map = <String, dynamic>{
    'v': 1,
    't': track.title,
    'a': track.artist,
    'b': track.album,
    'd': track.durationMs,
    'c': track.artworkUrl ?? '',
    'o': track.origin.name,
    'p': track.platform ?? '',
    'u': track.url ?? '',
    if (track.extra != null) 'x': track.extra,
  };
  final bytes = gzip.encode(utf8.encode(jsonEncode(map)));
  final b64 = base64UrlEncode(bytes).replaceAll('=', '');
  return '$kTrackSharePrefix$b64';
}

/// Returns the shared track when [input] contains a `lune://track/...` link,
/// otherwise null. Throws [FormatException] when the payload is corrupted.
Track? decodeTrackShareLink(String input) {
  final match = _trackSharePattern.firstMatch(input);
  if (match == null) return null;
  var payload = match.group(1)!;
  final pad = payload.length % 4;
  if (pad != 0) payload = payload.padRight(payload.length + (4 - pad), '=');
  try {
    final bytes = base64Url.decode(payload);
    final jsonText = utf8.decode(gzip.decode(bytes));
    final map = jsonDecode(jsonText);
    if (map is! Map) throw const FormatException('invalid track payload');
    final data = Map<String, dynamic>.from(map);
    final title = data['t']?.toString() ?? '';
    if (title.isEmpty) throw const FormatException('invalid track payload');
    final extraRaw = data['x'];
    final extra = extraRaw is Map ? Map<String, dynamic>.from(extraRaw) : null;
    final url = data['u']?.toString() ?? '';
    final origin = data['o'] == 'online' || url.isNotEmpty || extra != null ? TrackOrigin.online : TrackOrigin.local;
    return Track(
      id: 'shared_track_${DateTime.now().microsecondsSinceEpoch}',
      title: title,
      artist: data['a']?.toString() ?? '未知歌手',
      album: data['b']?.toString() ?? '未知专辑',
      durationMs: (data['d'] as num?)?.toInt(),
      artworkUrl: (data['c']?.toString().isEmpty ?? true) ? null : data['c'].toString(),
      origin: origin,
      platform: origin == TrackOrigin.online ? (data['p']?.toString().isNotEmpty == true ? data['p'].toString() : '单曲分享') : null,
      url: url.isEmpty ? null : url,
      extra: extra,
    );
  } on FormatException {
    rethrow;
  } catch (_) {
    throw const FormatException('invalid track share payload');
  }
}

/// Returns true when [input] contains a single-track share link.
bool containsTrackShareLink(String input) => _trackSharePattern.hasMatch(input);

/// Returns true when [input] is, or carries, a Lune share link: a single-track
/// link, an offline playlist link (`lune://share/...`), or a server share URL
/// whose path contains `/s/CODE` (or `/share/CODE`).
///
/// Used to route pasted share text to the import sheet instead of treating it
/// as a search keyword. Bare share codes are intentionally NOT matched here,
/// because normal words such as "netEase" would otherwise look like codes.
bool looksLikeShareLink(String input) {
  final text = input.trim();
  if (text.isEmpty) return false;
  if (containsTrackShareLink(text) || text.startsWith(kTrackSharePrefix)) return true;
  if (text.contains(kOfflineSharePrefix)) return true;
  final url = RegExp(r'https?://[^\s]+').firstMatch(text)?.group(0);
  if (url == null) return false;
  final uri = Uri.tryParse(url);
  final segs = uri?.pathSegments ?? const <String>[];
  if (!segs.any((s) => s == 's' || s == 'share' || s == 'shares')) return false;
  return parseShareLink(text) != null;
}
