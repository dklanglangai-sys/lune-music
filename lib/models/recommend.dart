import 'track.dart';

/// A playlist or chart returned by a MusicFree plugin's recommendation APIs.
class RecommendPlaylist {
  final String id;
  final String rawId;
  final String sourceId;
  final String platform;
  final String title;
  final String artist;
  final String description;
  final String artwork;
  final int? playCount;
  final int? trackCount;
  final bool isTop;
  final Map<String, dynamic> raw;

  const RecommendPlaylist({
    required this.id,
    required this.rawId,
    required this.sourceId,
    required this.platform,
    required this.title,
    this.artist = '',
    this.description = '',
    this.artwork = '',
    this.playCount,
    this.trackCount,
    this.isTop = false,
    required this.raw,
  });

  String get paletteKey => '$title|$artist|$platform';
  String get subtitle {
    if (artist.isNotEmpty) return artist;
    if (playCount != null) return '${formatPlayCount(playCount!)} 次播放';
    return platform;
  }
}

String formatPlayCount(int count) {
  if (count >= 100000000) return '${(count / 100000000).toStringAsFixed(1)} 亿';
  if (count >= 10000) return '${(count / 10000).toStringAsFixed(1)} 万';
  return '$count';
}

class RecommendTag {
  final String id;
  final String title;
  final String sourceId;
  final String sourceName;
  final Map<String, dynamic> raw;
  const RecommendTag({required this.id, required this.title, required this.sourceId, required this.sourceName, required this.raw});
}

class RecommendTagGroup {
  final String sourceId;
  final String sourceName;
  final String title;
  final List<RecommendTag> tags;
  const RecommendTagGroup({required this.sourceId, required this.sourceName, required this.title, required this.tags});
}

class RecommendTopGroup {
  final String sourceId;
  final String sourceName;
  final String title;
  final List<RecommendPlaylist> items;
  const RecommendTopGroup({required this.sourceId, required this.sourceName, required this.title, required this.items});
}

class RecommendPlaylistPage {
  final String sourceId;
  final String sourceName;
  final List<RecommendPlaylist> items;
  final bool isEnd;
  final String? error;
  const RecommendPlaylistPage({required this.sourceId, required this.sourceName, this.items = const [], this.isEnd = true, this.error});
}

class RemotePlaylistResult {
  final List<Track> tracks;
  final bool isEnd;
  final String? title;
  final String? description;
  final String? artwork;
  final String? error;
  const RemotePlaylistResult({
    this.tracks = const [],
    this.isEnd = true,
    this.title,
    this.description,
    this.artwork,
    this.error,
  });
}

class RecommendError {
  final String scope;
  final String message;
  const RecommendError(this.scope, this.message);
}
