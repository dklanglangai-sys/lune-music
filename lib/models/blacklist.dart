/// A track the user never wants to see again: it is removed from the library
/// and queue, and skipped by future scans, imports and playlist additions.
class BlacklistEntry {
  final String id;
  final String title;
  final String artist;
  final String? filePath;
  final String? platform;
  final int addedAtMs;

  const BlacklistEntry({
    required this.id,
    required this.title,
    required this.artist,
    this.filePath,
    this.platform,
    this.addedAtMs = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'filePath': filePath,
        'platform': platform,
        'addedAtMs': addedAtMs,
      };

  factory BlacklistEntry.fromJson(Map<String, dynamic> json) {
    return BlacklistEntry(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '未知歌曲',
      artist: json['artist']?.toString() ?? '未知歌手',
      filePath: json['filePath'] as String?,
      platform: json['platform'] as String?,
      addedAtMs: (json['addedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}
