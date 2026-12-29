enum TrackOrigin { local, online }

/// Unified track model for local files and online plugin results.
class Track {
  final String id;
  final String title;
  final String artist;
  final String album;
  final int? durationMs;
  final String? coverPath;
  final String? artworkUrl;
  final TrackOrigin origin;
  final String? filePath;
  final String? assetPath;
  final String? platform;
  final Map<String, dynamic>? extra;
  final String? url;
  final String? lyric;
  final String? translation;
  final int? trackNumber;
  final int addedAtMs;
  final int? fileSizeBytes;
  final int? year;
  final int playCount;

  const Track({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    this.durationMs,
    this.coverPath,
    this.artworkUrl,
    required this.origin,
    this.filePath,
    this.assetPath,
    this.platform,
    this.extra,
    this.url,
    this.lyric,
    this.translation,
    this.trackNumber,
    this.addedAtMs = 0,
    this.fileSizeBytes,
    this.year,
    this.playCount = 0,
  });

  bool get isLocal => origin == TrackOrigin.local;

  /// File name of a local track, used by the "按文件名" sort option.
  String get fileName {
    final path = filePath;
    if (path == null || path.isEmpty) return title;
    final parts = path.split(RegExp(r'[\\/]'));
    return parts.isEmpty ? title : parts.last;
  }
  Duration? get duration => durationMs == null ? null : Duration(milliseconds: durationMs!);
  DateTime get addedAt => DateTime.fromMillisecondsSinceEpoch(addedAtMs);
  String get displayArtist => artist.trim().isEmpty ? '未知歌手' : artist.trim();
  String get displayAlbum => album.trim().isEmpty ? '未知专辑' : album.trim();
  String get sourceLabel => isLocal ? '本地音乐' : (platform ?? '在线音源');

  /// Downloaded online tracks are stored as local files while keeping their
  /// original source metadata in [extra]; the UI treats them as local music.
  bool get isDownloaded => extra?['downloaded'] == true;

  /// Original online platform (e.g. 小枸音乐) for downloaded tracks. Kept for
  /// data provenance but hidden from the regular interface.
  String? get originalSource {
    final v = extra?['originalPlatform']?.toString() ?? '';
    return v.isEmpty ? null : v;
  }

  /// Identifier used for cover lookup (album grouping, gradients, etc.).
  String get paletteKey => '$title|$artist|${album.isEmpty ? id : album}';

  Track copyWith({
    String? id,
    String? title,
    String? artist,
    String? album,
    int? durationMs,
    String? coverPath,
    String? artworkUrl,
    TrackOrigin? origin,
    String? filePath,
    String? assetPath,
    String? platform,
    Map<String, dynamic>? extra,
    String? url,
    String? lyric,
    String? translation,
    int? trackNumber,
    int? addedAtMs,
    int? fileSizeBytes,
    int? year,
    int? playCount,
  }) {
    return Track(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      durationMs: durationMs ?? this.durationMs,
      coverPath: coverPath ?? this.coverPath,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      origin: origin ?? this.origin,
      filePath: filePath ?? this.filePath,
      assetPath: assetPath ?? this.assetPath,
      platform: platform ?? this.platform,
      extra: extra ?? this.extra,
      url: url ?? this.url,
      lyric: lyric ?? this.lyric,
      translation: translation ?? this.translation,
      trackNumber: trackNumber ?? this.trackNumber,
      addedAtMs: addedAtMs ?? this.addedAtMs,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      year: year ?? this.year,
      playCount: playCount ?? this.playCount,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'durationMs': durationMs,
        'coverPath': coverPath,
        'artworkUrl': artworkUrl,
        'origin': origin.name,
        'filePath': filePath,
        'assetPath': assetPath,
        'platform': platform,
        'extra': extra,
        'url': url,
        'lyric': lyric,
        'translation': translation,
        'trackNumber': trackNumber,
        'addedAtMs': addedAtMs,
        'fileSizeBytes': fileSizeBytes,
        'year': year,
        'playCount': playCount,
      };

  factory Track.fromJson(Map<String, dynamic> json) {
    return Track(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '未知歌曲',
      artist: json['artist']?.toString() ?? '未知歌手',
      album: json['album']?.toString() ?? '未知专辑',
      durationMs: (json['durationMs'] as num?)?.toInt(),
      coverPath: json['coverPath'] as String?,
      artworkUrl: json['artworkUrl'] as String?,
      origin: json['origin'] == 'online' ? TrackOrigin.online : TrackOrigin.local,
      filePath: json['filePath'] as String?,
      assetPath: json['assetPath'] as String?,
      platform: json['platform'] as String?,
      extra: json['extra'] is Map ? Map<String, dynamic>.from(json['extra'] as Map) : null,
      url: json['url'] as String?,
      lyric: json['lyric'] as String?,
      translation: json['translation'] as String?,
      trackNumber: (json['trackNumber'] as num?)?.toInt(),
      addedAtMs: (json['addedAtMs'] as num?)?.toInt() ?? 0,
      fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt(),
      year: (json['year'] as num?)?.toInt(),
      playCount: (json['playCount'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  bool operator ==(Object other) => other is Track && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// A lightweight album/artist projection for browsing the local library.
class AlbumGroup {
  final String title;
  final String artist;
  final List<Track> tracks;
  const AlbumGroup({required this.title, required this.artist, required this.tracks});
  Track get representative => tracks.first;
  Duration get totalDuration =>
      tracks.fold(Duration.zero, (sum, t) => sum + (t.duration ?? Duration.zero));
  /// Release year of the album, taken from the first track that carries one.
  int? get year {
    for (final t in tracks) {
      if (t.year != null) return t.year;
    }
    return null;
  }
}

class ArtistGroup {
  final String name;
  final List<Track> tracks;
  const ArtistGroup({required this.name, required this.tracks});
  Track get representative => tracks.first;
}
