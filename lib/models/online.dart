import 'track.dart';

/// Marker stored in [Track.extra] for local tracks that were shared by another
/// device: the metadata travels, the audio file does not.
const String kSharedLocalKey = 'sharedLocal';

/// Serialises a track for the companion service. Local file paths and heavy
/// lyric payloads are stripped so the payload stays small and private.
Map<String, dynamic> trackToWire(Track track) {
  final json = Map<String, dynamic>.from(track.toJson());
  json.remove('lyric');
  json.remove('translation');
  json.remove('coverPath');
  json.remove('filePath');
  json.remove('assetPath');
  if (track.isLocal) {
    json['origin'] = TrackOrigin.online.name;
    json['platform'] = '本地音乐';
    json['extra'] = <String, dynamic>{
      ...Map<String, dynamic>.from(track.extra ?? const {}),
      kSharedLocalKey: true,
    };
  }
  return json;
}

/// Parses a track coming from a shared playlist or a listen-together room.
Track? trackFromWire(dynamic raw) {
  if (raw is! Map) return null;
  final map = Map<String, dynamic>.from(raw);
  final id = map['id']?.toString() ?? '';
  final title = map['title']?.toString() ?? '';
  if (id.isEmpty || title.isEmpty) return null;
  map.remove('filePath');
  map.remove('assetPath');
  map.remove('coverPath');
  map['title'] = title.length > 300 ? title.substring(0, 300) : title;
  final artist = map['artist']?.toString() ?? '';
  map['artist'] = artist.length > 200 ? artist.substring(0, 200) : artist;
  final platform = map['platform']?.toString() ?? '';
  map['platform'] = platform.isEmpty ? '在线音源' : platform;
  return Track.fromJson(map);
}

List<Track> tracksFromWire(dynamic rawList) {
  if (rawList is! List) return const [];
  return rawList.map(trackFromWire).whereType<Track>().toList();
}

class ServerInfo {
  final String status;
  final String service;
  final String version;
  final String database;
  final int serverTimeMs;
  const ServerInfo({
    required this.status,
    required this.service,
    required this.version,
    required this.database,
    required this.serverTimeMs,
  });

  factory ServerInfo.fromJson(Map<String, dynamic> json) => ServerInfo(
        status: json['status']?.toString() ?? '',
        service: json['service']?.toString() ?? 'lune-music-server',
        version: json['version']?.toString() ?? '',
        database: json['database']?.toString() ?? '',
        serverTimeMs: (json['serverTimeMs'] as num?)?.toInt() ?? 0,
      );
}

class ShareCreated {
  final String code;
  final String title;
  final int trackCount;
  final int createdAtMs;
  final int? expiresAtMs;
  final String url;
  const ShareCreated({
    required this.code,
    required this.title,
    required this.trackCount,
    required this.createdAtMs,
    this.expiresAtMs,
    this.url = '',
  });

  factory ShareCreated.fromJson(Map<String, dynamic> json) => ShareCreated(
        code: json['code']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        trackCount: (json['trackCount'] as num?)?.toInt() ?? 0,
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
        expiresAtMs: (json['expiresAtMs'] as num?)?.toInt(),
        url: json['url']?.toString() ?? '',
      );
}

class SharedPlaylist {
  final String code;
  final String title;
  final String description;
  final String ownerName;
  final String coverUrl;
  final int trackCount;
  final int viewCount;
  final int createdAtMs;
  final int? expiresAtMs;
  final String url;
  final List<Track> tracks;

  const SharedPlaylist({
    required this.code,
    required this.title,
    required this.description,
    required this.ownerName,
    required this.coverUrl,
    required this.trackCount,
    required this.viewCount,
    required this.createdAtMs,
    this.expiresAtMs,
    this.url = '',
    required this.tracks,
  });

  factory SharedPlaylist.fromJson(Map<String, dynamic> json) => SharedPlaylist(
        code: json['code']?.toString() ?? '',
        title: json['title']?.toString() ?? '分享歌单',
        description: json['description']?.toString() ?? '',
        ownerName: json['ownerName']?.toString() ?? '',
        coverUrl: json['coverUrl']?.toString() ?? '',
        trackCount: (json['trackCount'] as num?)?.toInt() ?? 0,
        viewCount: (json['viewCount'] as num?)?.toInt() ?? 0,
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
        expiresAtMs: (json['expiresAtMs'] as num?)?.toInt(),
        url: json['url']?.toString() ?? '',
        tracks: tracksFromWire(json['tracks']),
      );
}

/// Result of parsing a pasted share link.
class ShareLinkTarget {
  /// Upper-case 6-12 character share code extracted from the link.
  final String code;

  /// Server origin embedded in the link (e.g. `http://192.168.1.8:8080`), or
  /// null when the link is relative / a bare code and the configured server
  /// should be used.
  final String? baseUrl;
  const ShareLinkTarget({required this.code, this.baseUrl});

  @override
  String toString() => 'ShareLinkTarget($code, $baseUrl)';
}

final RegExp _bareShareCode = RegExp(r'^[A-Za-z0-9]{6,12}$');

/// Parses a share link into a code and optional server origin.
///
/// Accepted forms:
///  - `http://host:port/s/CODE` (the canonical link generated by the server)
///  - `https://host/anything/s/CODE?x=1`
///  - `lune://share/CODE` / `lune://s/CODE`
///  - a bare share code (legacy compatibility)
ShareLinkTarget? parseShareLink(String input) {
  var raw = input.trim();
  if (raw.isEmpty) return null;
  // Users often paste a whole invite message; pull the first URL out of it.
  final urlMatch = RegExp(r'https?://[^\s，。！？、）】]+|lune://[^\s，。！？、）】]+', caseSensitive: false).firstMatch(raw);
  if (urlMatch != null) raw = urlMatch.group(0)!;
  raw = raw.replaceAll(RegExp(r'[，。！？、）)】\]<>]+$'), '');

  if (raw.startsWith('lune://')) {
    final uri = Uri.tryParse(raw);
    if (uri == null) return null;
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    final candidate = segments.isNotEmpty ? segments.last : uri.host;
    final code = _normalizeCode(candidate);
    return code == null ? null : ShareLinkTarget(code: code);
  }

  if (raw.startsWith('http://') || raw.startsWith('https://')) {
    final uri = Uri.tryParse(raw);
    if (uri == null) return null;
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    String? candidate;
    for (var i = 0; i < segs.length; i++) {
      final s = segs[i].toLowerCase();
      if ((s == 's' || s == 'share' || s == 'shares') && i + 1 < segs.length) {
        candidate = segs[i + 1];
        break;
      }
    }
    candidate ??= segs.isNotEmpty ? segs.last : null;
    final code = _normalizeCode(candidate);
    if (code == null) return null;
    final origin = uri.hasPort ? '${uri.scheme}://${uri.host}:${uri.port}' : '${uri.scheme}://${uri.host}';
    return ShareLinkTarget(code: code, baseUrl: origin);
  }

  final code = _normalizeCode(raw);
  return code == null ? null : ShareLinkTarget(code: code);
}

String? _normalizeCode(String? candidate) {
  if (candidate == null) return null;
  var c = candidate.trim();
  if (c.toLowerCase().endsWith('.html')) c = c.substring(0, c.length - 5);
  if (!_bareShareCode.hasMatch(c)) return null;
  return c.toUpperCase();
}

/// A registered account on the companion service.
class AccountUser {
  final int id;
  final String username;
  final String nickname;
  const AccountUser({required this.id, required this.username, required this.nickname});

  String get displayName => nickname.trim().isEmpty ? username : nickname;

  factory AccountUser.fromJson(Map<String, dynamic> json) => AccountUser(
        id: (json['id'] as num?)?.toInt() ?? 0,
        username: json['username']?.toString() ?? '',
        nickname: json['nickname']?.toString() ?? '',
      );
}

class AuthSession {
  final String token;
  final AccountUser user;
  const AuthSession({required this.token, required this.user});

  factory AuthSession.fromJson(Map<String, dynamic> json) => AuthSession(
        token: json['token']?.toString() ?? '',
        user: AccountUser.fromJson(Map<String, dynamic>.from(json['user'] as Map? ?? const {})),
      );
}

class RoomMember {
  final String nickname;
  final bool isHost;
  final int joinedAtMs;
  const RoomMember({required this.nickname, required this.isHost, required this.joinedAtMs});

  factory RoomMember.fromJson(Map<String, dynamic> json) => RoomMember(
        nickname: json['nickname']?.toString() ?? '听众',
        isHost: json['isHost'] == true,
        joinedAtMs: (json['joinedAtMs'] as num?)?.toInt() ?? 0,
      );
}

class RoomState {
  final String code;
  final String name;
  final String hostName;
  final bool allowGuestControl;
  final bool closed;
  final int currentIndex;
  final int positionMs;
  final bool isPlaying;
  final List<Track> queue;
  final int stateVersion;
  final int stateUpdatedAtMs;
  final int serverNowMs;
  final List<RoomMember> members;

  const RoomState({
    required this.code,
    required this.name,
    required this.hostName,
    required this.allowGuestControl,
    required this.closed,
    required this.currentIndex,
    required this.positionMs,
    required this.isPlaying,
    required this.queue,
    required this.stateVersion,
    required this.stateUpdatedAtMs,
    required this.serverNowMs,
    required this.members,
  });

  factory RoomState.fromJson(Map<String, dynamic> json) => RoomState(
        code: json['code']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        hostName: json['hostName']?.toString() ?? '',
        allowGuestControl: json['allowGuestControl'] != false,
        closed: json['closed'] == true,
        currentIndex: (json['currentIndex'] as num?)?.toInt() ?? 0,
        positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
        isPlaying: json['isPlaying'] == true,
        queue: tracksFromWire(json['queue']),
        stateVersion: (json['stateVersion'] as num?)?.toInt() ?? 1,
        stateUpdatedAtMs: (json['stateUpdatedAtMs'] as num?)?.toInt() ?? 0,
        serverNowMs: (json['serverNowMs'] as num?)?.toInt() ?? 0,
        members: (json['members'] as List?)?.whereType<Map>().map((e) => RoomMember.fromJson(Map<String, dynamic>.from(e))).toList() ?? const [],
      );

  Track? get currentTrack => (currentIndex >= 0 && currentIndex < queue.length) ? queue[currentIndex] : null;
}

class RoomSession {
  final String code;
  final String memberToken;
  final String hostToken;
  final RoomState room;
  const RoomSession({required this.code, required this.memberToken, required this.hostToken, required this.room});

  factory RoomSession.fromJson(Map<String, dynamic> json) => RoomSession(
        code: json['code']?.toString() ?? '',
        memberToken: json['memberToken']?.toString() ?? '',
        hostToken: json['hostToken']?.toString() ?? '',
        room: RoomState.fromJson(Map<String, dynamic>.from(json['room'] as Map)),
      );
}

class RoomJoin {
  final String code;
  final String memberToken;
  final RoomState room;
  const RoomJoin({required this.code, required this.memberToken, required this.room});

  factory RoomJoin.fromJson(Map<String, dynamic> json) => RoomJoin(
        code: json['code']?.toString() ?? '',
        memberToken: json['memberToken']?.toString() ?? '',
        room: RoomState.fromJson(Map<String, dynamic>.from(json['room'] as Map)),
      );
}
