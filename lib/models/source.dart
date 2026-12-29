import 'track.dart';

enum SourceFormat { musicfree, lx }

extension SourceFormatX on SourceFormat {
  String get label => this == SourceFormat.musicfree ? 'MusicFree' : 'LXMUSIC';
  String get shortLabel => this == SourceFormat.musicfree ? 'MF' : 'LX';
  String get description => this == SourceFormat.musicfree
      ? 'module.exports 插件协议 · 搜索 / 播放 / 歌词'
      : 'globalThis.lx 事件协议 · 播放 / 歌词 / 封面';
}

class LxSourceInfo {
  final String key;
  final String name;
  final String type;
  final List<String> actions;
  final List<String> qualitys;

  const LxSourceInfo({
    required this.key,
    required this.name,
    this.type = 'music',
    this.actions = const [],
    this.qualitys = const [],
  });

  factory LxSourceInfo.fromJson(Map<String, dynamic> json) => LxSourceInfo(
        key: json['key']?.toString() ?? '',
        name: json['name']?.toString() ?? json['key']?.toString() ?? '未知源',
        type: json['type']?.toString() ?? 'music',
        actions: (json['actions'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        qualitys: (json['qualitys'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      );

  Map<String, dynamic> toJson() => {
        'key': key,
        'name': name,
        'type': type,
        'actions': actions,
        'qualitys': qualitys,
      };
}

class SourceUserVariable {
  final String key;
  final String name;
  final String hint;
  const SourceUserVariable({required this.key, this.name = '', this.hint = ''});
  factory SourceUserVariable.fromJson(Map<String, dynamic> json) => SourceUserVariable(
        key: json['key']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        hint: json['hint']?.toString() ?? '',
      );
  Map<String, dynamic> toJson() => {'key': key, 'name': name, 'hint': hint};
}

/// Persisted description of an installed data source. The raw JavaScript lives
/// in a separate file under the app support directory.
class SourceEntry {
  final String id;
  final SourceFormat format;
  final String name;
  final String author;
  final String version;
  final String description;
  final String homepage;
  final String srcUrl;
  final String fileName;
  final bool enabled;
  final int importedAtMs;
  final int sizeBytes;
  final List<String> searchTypes;
  final List<String> methods;
  final List<LxSourceInfo> lxSources;
  final List<SourceUserVariable> userVariables;
  final Map<String, String> variables;
  final String? lastError;
  final int? lastCheckedAtMs;
  final int accentIndex;

  const SourceEntry({
    required this.id,
    required this.format,
    required this.name,
    this.author = '',
    this.version = '1.0.0',
    this.description = '',
    this.homepage = '',
    this.srcUrl = '',
    this.fileName = '',
    this.enabled = true,
    this.importedAtMs = 0,
    this.sizeBytes = 0,
    this.searchTypes = const [],
    this.methods = const [],
    this.lxSources = const [],
    this.userVariables = const [],
    this.variables = const {},
    this.lastError,
    this.lastCheckedAtMs,
    this.accentIndex = 0,
  });

  bool get canSearch => format == SourceFormat.musicfree && methods.contains('search');
  bool get canResolve => format == SourceFormat.lx
      ? lxSources.any((s) => s.actions.contains('musicUrl'))
      : (methods.contains('getMediaSource') || methods.contains('getMusicInfo'));
  bool get canLyric => format == SourceFormat.lx
      ? lxSources.any((s) => s.actions.contains('lyric'))
      : methods.contains('getLyric');
  bool get hasError => lastError != null && lastError!.isNotEmpty;

  SourceEntry copyWith({
    String? id,
    String? fileName,
    int? importedAtMs,
    String? name,
    String? author,
    String? version,
    String? description,
    String? homepage,
    String? srcUrl,
    bool? enabled,
    int? sizeBytes,
    List<String>? searchTypes,
    List<String>? methods,
    List<LxSourceInfo>? lxSources,
    List<SourceUserVariable>? userVariables,
    Map<String, String>? variables,
    String? lastError,
    bool clearError = false,
    int? lastCheckedAtMs,
    int? accentIndex,
  }) {
    return SourceEntry(
      id: id ?? this.id,
      format: format,
      name: name ?? this.name,
      author: author ?? this.author,
      version: version ?? this.version,
      description: description ?? this.description,
      homepage: homepage ?? this.homepage,
      srcUrl: srcUrl ?? this.srcUrl,
      fileName: fileName ?? this.fileName,
      enabled: enabled ?? this.enabled,
      importedAtMs: importedAtMs ?? this.importedAtMs,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      searchTypes: searchTypes ?? this.searchTypes,
      methods: methods ?? this.methods,
      lxSources: lxSources ?? this.lxSources,
      userVariables: userVariables ?? this.userVariables,
      variables: variables ?? this.variables,
      lastError: clearError ? null : (lastError ?? this.lastError),
      lastCheckedAtMs: lastCheckedAtMs ?? this.lastCheckedAtMs,
      accentIndex: accentIndex ?? this.accentIndex,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'format': format.name,
        'name': name,
        'author': author,
        'version': version,
        'description': description,
        'homepage': homepage,
        'srcUrl': srcUrl,
        'fileName': fileName,
        'enabled': enabled,
        'importedAtMs': importedAtMs,
        'sizeBytes': sizeBytes,
        'searchTypes': searchTypes,
        'methods': methods,
        'lxSources': lxSources.map((e) => e.toJson()).toList(),
        'userVariables': userVariables.map((e) => e.toJson()).toList(),
        'variables': variables,
        'lastError': lastError,
        'lastCheckedAtMs': lastCheckedAtMs,
        'accentIndex': accentIndex,
      };

  factory SourceEntry.fromJson(Map<String, dynamic> json) => SourceEntry(
        id: json['id']?.toString() ?? '',
        format: json['format'] == 'lx' ? SourceFormat.lx : SourceFormat.musicfree,
        name: json['name']?.toString() ?? '未命名数据源',
        author: json['author']?.toString() ?? '',
        version: json['version']?.toString() ?? '1.0.0',
        description: json['description']?.toString() ?? '',
        homepage: json['homepage']?.toString() ?? '',
        srcUrl: json['srcUrl']?.toString() ?? '',
        fileName: json['fileName']?.toString() ?? '',
        enabled: json['enabled'] != false,
        importedAtMs: (json['importedAtMs'] as num?)?.toInt() ?? 0,
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
        searchTypes: (json['searchTypes'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        methods: (json['methods'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        lxSources: (json['lxSources'] as List?)
                ?.whereType<Map>()
                .map((e) => LxSourceInfo.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
        userVariables: (json['userVariables'] as List?)
                ?.whereType<Map>()
                .map((e) => SourceUserVariable.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
        variables: (json['variables'] as Map?)?.map((k, v) => MapEntry(k.toString(), v.toString())) ?? const {},
        lastError: json['lastError'] as String?,
        lastCheckedAtMs: (json['lastCheckedAtMs'] as num?)?.toInt(),
        accentIndex: (json['accentIndex'] as num?)?.toInt() ?? 0,
      );
}

class SourceLogEntry {
  final DateTime time;
  final String level;
  final String message;
  const SourceLogEntry({required this.time, required this.level, required this.message});
  String get timeLabel {
    final h = time.hour.toString().padLeft(2, '0');
    final m = time.minute.toString().padLeft(2, '0');
    final s = time.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }
}

/// Result of resolving a playable URL for an online track.
class ResolvedAudio {
  final String? url;
  final String? assetPath;
  final Map<String, String> headers;
  final String? lyric;
  final String? translation;
  final String? artworkUrl;
  final String? quality;
  final String? resolvedBy;
  const ResolvedAudio({
    this.url,
    this.assetPath,
    this.headers = const {},
    this.lyric,
    this.translation,
    this.artworkUrl,
    this.quality,
    this.resolvedBy,
  });
  bool get isPlayable => (url != null && url!.isNotEmpty) || (assetPath != null && assetPath!.isNotEmpty);
}

class SourceSearchResponse {
  final List<Track> tracks;
  final bool isEnd;
  final String? error;
  const SourceSearchResponse({required this.tracks, this.isEnd = true, this.error});
}
