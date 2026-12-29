class Playlist {
  final String id;
  final String name;
  final String description;
  final List<String> trackIds;
  final int createdAtMs;
  final int updatedAtMs;

  const Playlist({
    required this.id,
    required this.name,
    this.description = '',
    this.trackIds = const [],
    this.createdAtMs = 0,
    this.updatedAtMs = 0,
  });

  Playlist copyWith({
    String? name,
    String? description,
    List<String>? trackIds,
    int? updatedAtMs,
  }) {
    return Playlist(
      id: id,
      name: name ?? this.name,
      description: description ?? this.description,
      trackIds: trackIds ?? this.trackIds,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'trackIds': trackIds,
        'createdAtMs': createdAtMs,
        'updatedAtMs': updatedAtMs,
      };

  factory Playlist.fromJson(Map<String, dynamic> json) => Playlist(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '未命名歌单',
        description: json['description']?.toString() ?? '',
        trackIds: (json['trackIds'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
        updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
      );
}
