import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/blacklist.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import '../utils/formatters.dart';
import 'database_service.dart';
import 'storage_service.dart';

enum LibrarySort { recent, title, artist, album, duration }

/// Sort options shown on the local music "歌曲" tab.
enum LocalSongSort {
  title,
  fileName,
  size,
  year,
  playCount,
  addedAt,
  durationDesc,
  durationAsc,
  artist,
  album,
}

extension LocalSongSortX on LocalSongSort {
  String get label {
    switch (this) {
      case LocalSongSort.title:
        return '按标题';
      case LocalSongSort.fileName:
        return '按文件名';
      case LocalSongSort.size:
        return '按大小';
      case LocalSongSort.year:
        return '按年份';
      case LocalSongSort.playCount:
        return '按播放次数';
      case LocalSongSort.addedAt:
        return '按添加时间';
      case LocalSongSort.durationDesc:
        return '时长（长到短）';
      case LocalSongSort.durationAsc:
        return '时长（短到长）';
      case LocalSongSort.artist:
        return '按艺术家';
      case LocalSongSort.album:
        return '按专辑';
    }
  }
}

/// Sort options shown on the local music "专辑" tab.
enum AlbumSort { title, songCount, year }

extension AlbumSortX on AlbumSort {
  String get label {
    switch (this) {
      case AlbumSort.title:
        return '按标题';
      case AlbumSort.songCount:
        return '按歌曲数量';
      case AlbumSort.year:
        return '按年份';
    }
  }
}

/// Sort options shown on the local music "歌手" tab.
enum ArtistSort { name, songCount }

extension ArtistSortX on ArtistSort {
  String get label {
    switch (this) {
      case ArtistSort.name:
        return '按姓名';
      case ArtistSort.songCount:
        return '按歌曲数量';
    }
  }
}

const List<String> kAudioExtensions = [
  '.mp3',
  '.flac',
  '.m4a',
  '.mp4',
  '.wav',
  '.ogg',
  '.opus',
  '.aac',
  '.ape',
  '.aiff',
  '.aif',
  '.wma',
];

class LibraryController extends ChangeNotifier {
  final StorageService storage;
  DatabaseService? _dbService;

  /// SQLite is the single source of truth for the library. An injected
  /// [DatabaseService] is optional so callers can share one instance; when
  /// omitted, one is created lazily against [storage].
  LibraryController(this.storage, {DatabaseService? database}) : _dbService = database;

  Future<DatabaseService> _requireDb() async {
    var s = _dbService;
    if (s == null) {
      s = DatabaseService(storage);
      await s.init();
      _dbService = s;
    } else if (!s.isOpen) {
      await s.init();
    }
    return s;
  }

  /// Closes the underlying database (called on app shutdown / in tests).
  ///
  /// Kept synchronous to honour `ChangeNotifier.dispose()`'s `void` contract;
  /// the database close itself is fire-and-forget.
  @override
  void dispose() {
    unawaited(closeDatabase());
    super.dispose();
  }

  /// Closes the underlying database and awaits the close. Callers (notably
  /// tests) that need the file handle released before deleting a temp dir
  /// should `await` this instead of relying on [dispose]'s fire-and-forget.
  Future<void> closeDatabase() async {
    final s = _dbService;
    _dbService = null;
    await s?.close();
  }

  final List<Track> _localTracks = [];
  final Map<String, Track> _onlineTracks = {};
  final List<String> _favoriteIds = [];
  List<Playlist> _playlists = [];
  final List<String> _extraFolders = [];
  final List<BlacklistEntry> _blacklist = [];
  final List<String> _searchHistory = [];
  int _tracksRevision = 0;
  bool _loading = true;
  bool _scanning = false;
  String _scanMessage = '';

  /// Incremented whenever the set of tracks or their sortable metadata changes,
  /// so list screens can memoise expensive sort/group work between rebuilds.
  int get tracksRevision => _tracksRevision;

  void _bumpTracksRevision() => _tracksRevision++;

  bool get isLoading => _loading;
  bool get isScanning => _scanning;
  String get scanMessage => _scanMessage;

  List<Track> get localTracks => List.unmodifiable(_localTracks);
  List<Playlist> get playlists => List.unmodifiable(_playlists);
  List<String> get extraFolders => List.unmodifiable(_extraFolders);
  List<BlacklistEntry> get blacklist => List.unmodifiable(_blacklist);
  List<String> get searchHistory => List.unmodifiable(_searchHistory);
  int get blacklistCount => _blacklist.length;
  int get localCount => _localTracks.length;
  int get albumCount => albums.length;
  int get artistCount => artists.length;
  Duration get totalDuration =>
      _localTracks.fold(Duration.zero, (sum, t) => sum + (t.duration ?? Duration.zero));

  List<Track> get favoriteTracks {
    final out = <Track>[];
    for (final id in _favoriteIds) {
      final t = trackById(id);
      if (t != null) out.add(t);
    }
    return out;
  }

  Track? trackById(String id) {
    for (final t in _localTracks) {
      if (t.id == id) return t;
    }
    return _onlineTracks[id];
  }

  bool isFavorite(String id) => _favoriteIds.contains(id);

  Future<void> init() async {
    _loading = true;
    notifyListeners();
    await _initFromDatabase();

    // Pick up audio files placed in the app's own music folder.
    final added = await _scanDirectory(storage.musicDir, recursive: false, silent: true);
    var dirty = added > 0;

    // Drop dangling favorites and playlist references.
    final favBefore = _favoriteIds.length;
    _favoriteIds.removeWhere((id) => trackById(id) == null);
    if (_favoriteIds.length != favBefore) dirty = true;
    for (var i = 0; i < _playlists.length; i++) {
      final pl = _playlists[i];
      final cleaned = pl.trackIds.where((id) => trackById(id) != null).toList();
      if (cleaned.length != pl.trackIds.length) {
        dirty = true;
        _playlists[i] = pl.copyWith(trackIds: cleaned);
      }
    }

    _loading = false;
    notifyListeners();
    // Only write the full library back to SQLite when something actually
    // changed; previously every cold start rewrote the entire track table.
    if (dirty) await _persist();
  }

  /// Loads from SQLite, migrating the legacy `library.json` on first run.
  Future<void> _initFromDatabase() async {
    final service = await _requireDb();
    final db = service.db;
    // One-time migration: if the DB is empty but a legacy JSON exists, import it.
    final countRows = await db.rawQuery('SELECT COUNT(*) AS c FROM tracks');
    final trackCount = (countRows.isNotEmpty ? (countRows.first['c'] as num?)?.toInt() : null) ?? 0;
    if (trackCount == 0) {
      final legacy = await storage.readMap('library.json');
      if (legacy != null) {
        await _importLegacy(db, legacy);
      }
    }

    // Load favorites.
    final favRows = await db.query('favorites', orderBy: 'position ASC');
    _favoriteIds
      ..clear()
      ..addAll(favRows.map((r) => r['track_id'].toString()));

    // Load folders.
    final folderRows = await db.query('folders');
    _extraFolders
      ..clear()
      ..addAll(folderRows.map((r) => r['path'].toString()));

    // Load blacklist.
    final blRows = await db.query('blacklist', orderBy: 'added_at_ms DESC');
    _blacklist
      ..clear()
      ..addAll(blRows.map((r) => BlacklistEntry(
            id: r['id'].toString(),
            title: r['title'].toString(),
            artist: r['artist'].toString(),
            filePath: r['file_path'] as String?,
            platform: r['platform'] as String?,
            addedAtMs: (r['added_at_ms'] as num?)?.toInt() ?? 0,
          )));

    // Load playlists.
    final plRows = await db.query('playlists', orderBy: 'created_at_ms DESC');
    _playlists = [];
    for (final r in plRows) {
      final id = r['id'].toString();
      final trackRows = await db.query('playlist_tracks',
          where: 'playlist_id = ?', whereArgs: [id], orderBy: 'position ASC');
      final trackIds = trackRows.map((t) => t['track_id'].toString()).toList();
      _playlists.add(Playlist(
        id: id,
        name: r['name'].toString(),
        description: r['description'].toString(),
        trackIds: trackIds,
        createdAtMs: (r['created_at_ms'] as num?)?.toInt() ?? 0,
        updatedAtMs: (r['updated_at_ms'] as num?)?.toInt() ?? 0,
      ));
    }

    // Load tracks (local files that still exist + cached online tracks).
    final trackRows = await db.query('tracks');
    _localTracks.clear();
    _onlineTracks.clear();
    for (final r in trackRows) {
      final track = _trackFromRow(r);
      if (track.origin == TrackOrigin.local) {
        if (track.filePath != null && File(track.filePath!).existsSync()) {
          _localTracks.add(track);
        }
      } else {
        _onlineTracks[track.id] = track;
      }
    }

    _bumpTracksRevision();

    // Load recent search terms.
    final historyRows = await db.query('search_history', orderBy: 'used_at_ms DESC', limit: 20);
    _searchHistory
      ..clear()
      ..addAll(historyRows.map((r) => r['query'].toString()));
  }

  Track _trackFromRow(Map<String, Object?> r) {
    return Track(
      id: r['id'].toString(),
      title: r['title']?.toString() ?? '未知歌曲',
      artist: r['artist']?.toString() ?? '未知歌手',
      album: r['album']?.toString() ?? '未知专辑',
      durationMs: (r['duration_ms'] as num?)?.toInt(),
      coverPath: r['cover_path'] as String?,
      artworkUrl: r['artwork_url'] as String?,
      lyric: r['lyric'] as String?,
      translation: r['translation'] as String?,
      origin: r['origin'] == 'online' ? TrackOrigin.online : TrackOrigin.local,
      filePath: r['file_path'] as String?,
      platform: r['platform'] as String?,
      trackNumber: (r['track_number'] as num?)?.toInt(),
      addedAtMs: (r['added_at_ms'] as num?)?.toInt() ?? 0,
      fileSizeBytes: (r['file_size'] as num?)?.toInt(),
      year: (r['year'] as num?)?.toInt(),
      playCount: (r['play_count'] as num?)?.toInt() ?? 0,
      extra: _decodeExtra(r['extra']),
    );
  }

  Map<String, dynamic>? _decodeExtra(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _importLegacy(Database db, Map<String, dynamic> data) async {
    await db.transaction((txn) async {
      final localTracks = (data['localTracks'] as List?)?.whereType<Map>() ?? const [];
      final onlineTracks = (data['onlineTracks'] as List?)?.whereType<Map>() ?? const [];
      for (final raw in [...localTracks, ...onlineTracks]) {
        final t = Track.fromJson(Map<String, dynamic>.from(raw));
        await txn.insert('tracks', _trackToRow(t),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      final playlists = (data['playlists'] as List?)?.whereType<Map>() ?? const [];
      for (final raw in playlists) {
        final pl = Playlist.fromJson(Map<String, dynamic>.from(raw));
        await txn.insert('playlists', {
          'id': pl.id,
          'name': pl.name,
          'description': pl.description,
          'created_at_ms': pl.createdAtMs,
          'updated_at_ms': pl.updatedAtMs,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        for (var i = 0; i < pl.trackIds.length; i++) {
          await txn.insert('playlist_tracks', {
            'playlist_id': pl.id,
            'track_id': pl.trackIds[i],
            'position': i,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      final favoriteIds = (data['favoriteIds'] as List?)?.map((e) => e.toString()) ?? const [];
      for (var i = 0; i < favoriteIds.length; i++) {
        await txn.insert('favorites', {'track_id': favoriteIds.elementAt(i), 'position': i},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      final folders = (data['folders'] as List?)?.map((e) => e.toString()) ?? const [];
      for (final f in folders) {
        await txn.insert('folders', {'path': f}, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      final blacklist = (data['blacklist'] as List?)?.whereType<Map>() ?? const [];
      for (final raw in blacklist) {
        final e = BlacklistEntry.fromJson(Map<String, dynamic>.from(raw));
        await txn.insert('blacklist', {
          'id': e.id,
          'title': e.title,
          'artist': e.artist,
          'file_path': e.filePath,
          'platform': e.platform,
          'added_at_ms': e.addedAtMs,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Map<String, Object?> _trackToRow(Track t) => {
        'id': t.id,
        'title': t.title,
        'artist': t.artist,
        'album': t.album,
        'duration_ms': t.durationMs,
        'cover_path': t.coverPath,
        'artwork_url': t.artworkUrl,
        'lyric': t.lyric,
        'translation': t.translation,
        'origin': t.origin.name,
        'file_path': t.filePath,
        'platform': t.platform,
        'track_number': t.trackNumber,
        'added_at_ms': t.addedAtMs,
        'file_size': t.fileSizeBytes,
        'year': t.year,
        'play_count': t.playCount,
        'extra': t.extra == null ? null : jsonEncode(t.extra),
      };

  Future<void> _persist() async {
    await _persistToDatabase();
  }

  Future<void> _persistToDatabase() async {
    final service = await _requireDb();
    final db = service.db;
    await db.transaction((txn) async {
      // Tracks: replace-all by id is simplest and correct for this dataset size.
      await txn.delete('tracks');
      final batch = txn.batch();
      for (final t in _localTracks) {
        batch.insert('tracks', _trackToRow(t), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final t in _onlineTracks.values) {
        batch.insert('tracks', _trackToRow(t), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await txn.delete('favorites');
      for (var i = 0; i < _favoriteIds.length; i++) {
        batch.insert('favorites', {'track_id': _favoriteIds[i], 'position': i});
      }
      await txn.delete('folders');
      for (final f in _extraFolders) {
        batch.insert('folders', {'path': f});
      }
      await txn.delete('blacklist');
      for (final e in _blacklist) {
        batch.insert('blacklist', {
          'id': e.id,
          'title': e.title,
          'artist': e.artist,
          'file_path': e.filePath,
          'platform': e.platform,
          'added_at_ms': e.addedAtMs,
        });
      }
      await txn.delete('playlists');
      await txn.delete('playlist_tracks');
      for (final pl in _playlists) {
        batch.insert('playlists', {
          'id': pl.id,
          'name': pl.name,
          'description': pl.description,
          'created_at_ms': pl.createdAtMs,
          'updated_at_ms': pl.updatedAtMs,
        });
        for (var i = 0; i < pl.trackIds.length; i++) {
          batch.insert('playlist_tracks', {
            'playlist_id': pl.id,
            'track_id': pl.trackIds[i],
            'position': i,
          });
        }
      }
      await batch.commit(noResult: true);
    });
  }

  /// Copies picked files into the app-managed library, then reads metadata.
  Future<int> importFiles(List<String> paths) async {
    var added = 0;
    _scanning = true;
    _scanMessage = '正在导入音乐…';
    notifyListeners();
    for (final rawPath in paths) {
      try {
        final src = File(rawPath);
        if (!await src.exists()) continue;
        final ext = p.extension(rawPath).toLowerCase();
        if (!kAudioExtensions.contains(ext)) continue;
        if (_isBlacklistedPath(src.path)) continue;
        final name = _safeFileName(p.basename(rawPath));
        final dest = File(p.join(storage.musicDir.path, name));
        if (!await dest.exists()) {
          await src.copy(dest.path);
        }
        final track = await _ingestFile(dest);
        if (track != null && !_localTracks.any((t) => t.filePath == track.filePath)) {
          _localTracks.insert(0, track);
          _bumpTracksRevision();
          added++;
        }
      } catch (e) {
        debugPrint('import failed for $rawPath: $e');
      }
    }
    _scanning = false;
    _scanMessage = '';
    notifyListeners();
    if (added > 0) await _persist();
    return added;
  }

  /// Adds an existing file in place (used for downloads). Returns null when the
  /// file was already in the library.
  Future<Track?> addExternalFile(String path) async {
    final abs = p.normalize(path);
    if (_isBlacklistedPath(abs)) return null;
    for (final t in _localTracks) {
      if (t.filePath == abs) return null;
    }
    final file = File(abs);
    if (!await file.exists()) return null;
    final track = await _ingestFile(file);
    if (track == null) return null;
    _localTracks.insert(0, track);
    _bumpTracksRevision();
    notifyListeners();
    await _persist();
    return track;
  }

  /// Registers a downloaded file as local music. Regardless of where the song
  /// came from (小枸音乐, 小秋, ...), it is stored with `origin: local` and
  /// `platform: 本地音乐` so every screen treats it as part of the local
  /// library. The original online metadata (source, id, tags) is preserved in
  /// [Track.extra] for provenance but hidden in the interface.
  Future<Track?> addDownloadedFile(String path, Track source) async {
    final abs = p.normalize(path);
    if (_isBlacklistedPath(abs)) return null;
    for (final t in _localTracks) {
      if (t.filePath == abs) return t;
    }
    final file = File(abs);
    if (!await file.exists()) return null;
    final ingested = await _ingestFile(file);
    if (ingested == null) return null;
    final useSourceTitle = source.title.trim().isNotEmpty && source.title != '未知歌曲';
    final useSourceArtist = source.artist.trim().isNotEmpty && source.artist != '未知歌手';
    final useSourceAlbum = source.album.trim().isNotEmpty && source.album != '未知专辑';
    final extra = <String, dynamic>{
      ...?source.extra,
      'downloaded': true,
      'originalSource': source.sourceLabel,
      'originalPlatform': source.platform ?? '',
      'originalId': source.id,
      'originalOrigin': source.origin.name,
      'downloadedAtMs': DateTime.now().millisecondsSinceEpoch,
    };
    final track = ingested.copyWith(
      title: useSourceTitle ? source.title : ingested.title,
      artist: useSourceArtist ? source.artist : ingested.artist,
      album: useSourceAlbum ? source.album : ingested.album,
      durationMs: source.durationMs ?? ingested.durationMs,
      artworkUrl: source.artworkUrl ?? ingested.artworkUrl,
      lyric: (source.lyric != null && source.lyric!.trim().isNotEmpty) ? source.lyric : ingested.lyric,
      translation: (source.translation != null && source.translation!.trim().isNotEmpty) ? source.translation : ingested.translation,
      origin: TrackOrigin.local,
      platform: '本地音乐',
      extra: extra,
      addedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _localTracks.insert(0, track);
    _bumpTracksRevision();
    notifyListeners();
    await _persist();
    return track;
  }

  /// Number of local tracks that live inside [folder].
  int countTracksInFolder(String folder) {
    final norm = p.normalize(folder);
    return _localTracks.where((t) => t.filePath != null && p.isWithin(norm, t.filePath!)).length;
  }

  /// Removes a custom scan folder from settings and drops its tracks from the
  /// library (files on disk are never deleted here).
  Future<void> removeScanFolder(String folder) async {
    final norm = p.normalize(folder);
    _extraFolders.removeWhere((f) => p.normalize(f) == norm);
    final removedIds = _localTracks
        .where((t) => t.filePath != null && p.isWithin(norm, t.filePath!) && !p.isWithin(storage.musicDir.path, t.filePath!))
        .map((t) => t.id)
        .toSet();
    if (removedIds.isNotEmpty) {
      _localTracks.removeWhere((t) => removedIds.contains(t.id));
      _bumpTracksRevision();
      _favoriteIds.removeWhere(removedIds.contains);
      for (var i = 0; i < _playlists.length; i++) {
        final pl = _playlists[i];
        final next = pl.trackIds.where((id) => !removedIds.contains(id)).toList();
        if (next.length != pl.trackIds.length) _playlists[i] = pl.copyWith(trackIds: next);
      }
    }
    notifyListeners();
    await _persist();
  }

  /// Scans a user-selected folder in place (desktop / readable directories).
  Future<int> scanFolder(String dirPath) async {
    final dir = Directory(dirPath);
    if (!await dir.exists()) return 0;
    if (!_extraFolders.contains(dirPath)) _extraFolders.add(dirPath);
    final added = await _scanDirectory(dir, recursive: true, silent: false);
    await _persist();
    return added;
  }

  /// Scans common public music directories on Android. Returns files added.
  Future<int> scanDeviceMusic() async {
    if (!Platform.isAndroid) return 0;
    const candidates = [
      '/storage/emulated/0/Music',
      '/storage/emulated/0/Download',
      '/storage/emulated/0/Audio',
      '/storage/emulated/0/Documents',
      '/storage/emulated/0/netease/cloudmusic/Music',
      '/storage/emulated/0/kgmusic/download',
      '/storage/emulated/0/qqmusic/song',
    ];
    var added = 0;
    _scanning = true;
    _scanMessage = '正在扫描设备音乐…';
    notifyListeners();
    for (final path in candidates) {
      final dir = Directory(path);
      if (await dir.exists()) {
        if (!_extraFolders.contains(path)) _extraFolders.add(path);
        added += await _scanDirectory(dir, recursive: true, silent: true, updateUi: false);
      }
    }
    _scanning = false;
    _scanMessage = '';
    notifyListeners();
    await _persist();
    return added;
  }

  Future<void> rescanAll() async {
    _scanning = true;
    _scanMessage = '正在刷新曲库…';
    notifyListeners();
    // Remove local entries whose files disappeared.
    _localTracks.removeWhere((t) {
      if (t.assetPath != null) return false;
      return t.filePath == null || !File(t.filePath!).existsSync();
    });
    _bumpTracksRevision();
    await _scanDirectory(storage.musicDir, recursive: false, silent: true, updateUi: false);
    for (final folder in List<String>.from(_extraFolders)) {
      final dir = Directory(folder);
      if (await dir.exists()) {
        await _scanDirectory(dir, recursive: true, silent: true, updateUi: false);
      }
    }
    _favoriteIds.removeWhere((id) => trackById(id) == null);
    _scanning = false;
    _scanMessage = '';
    notifyListeners();
    await _persist();
  }

  Future<int> _scanDirectory(
    Directory dir, {
    required bool recursive,
    bool silent = false,
    bool updateUi = true,
  }) async {
    var added = 0;
    if (!await dir.exists()) return 0;
    if (!silent) {
      _scanning = true;
      _scanMessage = '正在扫描 ${p.basename(dir.path)}…';
      if (updateUi) notifyListeners();
    }
    try {
      final entities = dir.list(recursive: recursive, followLinks: false);
      await for (final entity in entities) {
        if (entity is! File) continue;
        final ext = p.extension(entity.path).toLowerCase();
        if (!kAudioExtensions.contains(ext)) continue;
        if (_localTracks.any((t) => t.filePath == entity.path)) continue;
        if (_isBlacklistedPath(entity.path)) continue;
        final track = await _ingestFile(entity);
        if (track != null) {
          _localTracks.add(track);
          _bumpTracksRevision();
          added++;
          if (!silent && updateUi) {
            _scanMessage = '已发现 ${_localTracks.length} 首歌曲…';
            notifyListeners();
          }
        }
      }
    } catch (e) {
      debugPrint('scan error: $e');
    }
    if (!silent) {
      _scanning = false;
      _scanMessage = '';
      if (updateUi) notifyListeners();
    }
    return added;
  }

  String _safeFileName(String name) {
    return name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  }

  Future<Track?> _ingestFile(File file) async {
    try {
      final stat = await file.stat();
      AudioMetadata? meta;
      try {
        meta = readMetadata(file, getImage: true);
      } catch (_) {
        meta = null;
      }
      String? coverPath;
      if (meta != null && meta.pictures.isNotEmpty) {
        Picture? pic;
        for (final candidate in meta.pictures) {
          if (candidate.pictureType == PictureType.coverFront) {
            pic = candidate;
            break;
          }
        }
        pic ??= meta.pictures.first;
        if (pic.bytes.isNotEmpty) {
          final ext = pic.mimetype.contains('png') ? 'png' : 'jpg';
          final coverName = '${md5Hex(file.path)}.$ext';
          final coverFile = File(p.join(storage.coversDir.path, coverName));
          if (!await coverFile.exists()) {
            await coverFile.writeAsBytes(pic.bytes, flush: true);
          }
          coverPath = coverFile.path;
        }
      }
      final baseName = p.basenameWithoutExtension(file.path);
      var title = meta?.title?.trim() ?? '';
      if (title.isEmpty) title = baseName;
      var artist = meta?.artist?.trim() ?? '';
      if (artist.isEmpty) artist = '未知歌手';
      var album = meta?.album?.trim() ?? '';
      if (album.isEmpty) album = '未知专辑';
      final id = 'local_${md5Hex(file.path).substring(0, 16)}';
      return Track(
        id: id,
        title: title,
        artist: artist,
        album: album,
        durationMs: meta?.duration?.inMilliseconds,
        coverPath: coverPath,
        origin: TrackOrigin.local,
        filePath: file.path,
        platform: '本地音乐',
        trackNumber: meta?.trackNumber,
        addedAtMs: stat.modified.millisecondsSinceEpoch,
        fileSizeBytes: stat.size,
        year: meta?.year?.year,
      );
    } catch (e) {
      debugPrint('ingest failed: $e');
      return null;
    }
  }

  Future<void> removeTracks(Iterable<String> ids, {bool deleteFiles = false, bool deleteExternalFiles = false}) async {
    final idSet = ids.toSet();
    final removed = <Track>[];
    _localTracks.removeWhere((t) {
      if (idSet.contains(t.id)) {
        removed.add(t);
        return true;
      }
      return false;
    });
    for (final id in idSet) {
      _onlineTracks.remove(id);
    }
    _bumpTracksRevision();
    _favoriteIds.removeWhere(idSet.contains);
    for (var i = 0; i < _playlists.length; i++) {
      final pl = _playlists[i];
      final next = pl.trackIds.where((id) => !idSet.contains(id)).toList();
      if (next.length != pl.trackIds.length) {
        _playlists[i] = pl.copyWith(trackIds: next, updatedAtMs: DateTime.now().millisecondsSinceEpoch);
      }
    }
    if (deleteFiles) {
      for (final t in removed) {
        final path = t.filePath;
        if (path == null) continue;
        try {
          final f = File(path);
          final inAppDir = p.isWithin(storage.musicDir.path, path) || p.isWithin(storage.rootDir.path, path);
          if ((inAppDir || deleteExternalFiles) && await f.exists()) {
            await f.delete();
          }
        } catch (e) {
          debugPrint('delete file failed: $e');
        }
      }
    }
    notifyListeners();
    await _persist();
  }

  Future<void> toggleFavorite(Track track) async {
    if (!_favoriteIds.contains(track.id) && isBlacklisted(track)) return;
    if (_favoriteIds.contains(track.id)) {
      _favoriteIds.remove(track.id);
      if (!track.isLocal) _onlineTracks.remove(track.id);
    } else {
      _favoriteIds.insert(0, track.id);
      if (!track.isLocal) _onlineTracks[track.id] = track;
    }
    notifyListeners();
    await _persist();
  }

  /// Adds multiple tracks to favorites in one pass (single DB transaction).
  /// Returns how many tracks were newly added.
  Future<int> addFavorites(List<Track> tracks) async {
    var added = 0;
    for (final t in tracks) {
      if (_favoriteIds.contains(t.id) || isBlacklisted(t)) continue;
      _favoriteIds.insert(0, t.id);
      if (!t.isLocal) _onlineTracks[t.id] = t;
      added++;
    }
    if (added > 0) {
      notifyListeners();
      await _persist();
    }
    return added;
  }

  /// Caches an online track so favorites/playlists survive restarts and lyric
  /// updates can be written back.
  Future<void> rememberOnlineTrack(Track track) async {
    if (track.isLocal) return;
    final changed = _onlineTracks[track.id]?.lyric != track.lyric;
    _onlineTracks[track.id] = track;
    if (_favoriteIds.contains(track.id) || changed) {
      await _persist();
    }
  }

  // ---------------------------------------------------------------- Playlists

  Playlist? playlistById(String id) {
    for (final pl in _playlists) {
      if (pl.id == id) return pl;
    }
    return null;
  }

  List<Track> playlistTracks(String id) {
    final pl = playlistById(id);
    if (pl == null) return const [];
    return pl.trackIds.map(trackById).whereType<Track>().toList();
  }

  Future<Playlist> createPlaylist(String name, {String description = ''}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final pl = Playlist(
      id: 'pl_${md5Hex('$name:$now:${Random().nextInt(1 << 30)}').substring(0, 12)}',
      name: name.trim().isEmpty ? '新建歌单' : name.trim(),
      description: description.trim(),
      createdAtMs: now,
      updatedAtMs: now,
    );
    _playlists.insert(0, pl);
    notifyListeners();
    await _persist();
    return pl;
  }

  /// Imports a shared/remote track list as a new local playlist. Online tracks
  /// are registered so their lyrics and metadata persist; blacklisted tracks
  /// are skipped.
  Future<Playlist> importPlaylistTracks({
    required String name,
    String description = '',
    required List<Track> tracks,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final ids = <String>[];
    for (final t in tracks) {
      if (isBlacklisted(t)) continue;
      if (!t.isLocal) _onlineTracks[t.id] = _onlineTracks[t.id] ?? t;
      if (!ids.contains(t.id)) ids.add(t.id);
    }
    final pl = Playlist(
      id: 'pl_${md5Hex('$name:$now:${Random().nextInt(1 << 30)}:shared').substring(0, 12)}',
      name: name.trim().isEmpty ? '分享歌单' : name.trim(),
      description: description.trim(),
      trackIds: ids,
      createdAtMs: now,
      updatedAtMs: now,
    );
    _playlists.insert(0, pl);
    notifyListeners();
    await _persist();
    return pl;
  }

  Future<void> renamePlaylist(String id, String name, {String? description}) async {
    final idx = _playlists.indexWhere((p) => p.id == id);
    if (idx < 0) return;
    final old = _playlists[idx];
    _playlists[idx] = old.copyWith(
      name: name.trim().isEmpty ? old.name : name.trim(),
      description: description?.trim(),
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    notifyListeners();
    await _persist();
  }

  Future<void> deletePlaylist(String id) async {
    _playlists.removeWhere((p) => p.id == id);
    notifyListeners();
    await _persist();
  }

  Future<void> addToPlaylist(String playlistId, Iterable<Track> tracks) async {
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return;
    final pl = _playlists[idx];
    final ids = List<String>.from(pl.trackIds);
    for (final t in tracks) {
      if (isBlacklisted(t)) continue;
      if (!t.isLocal) _onlineTracks[t.id] = _onlineTracks[t.id] ?? t;
      if (!ids.contains(t.id)) ids.add(t.id);
    }
    _playlists[idx] = pl.copyWith(trackIds: ids, updatedAtMs: DateTime.now().millisecondsSinceEpoch);
    notifyListeners();
    await _persist();
  }

  Future<void> removeFromPlaylist(String playlistId, String trackId) async {
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return;
    final pl = _playlists[idx];
    _playlists[idx] = pl.copyWith(
      trackIds: pl.trackIds.where((id) => id != trackId).toList(),
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    notifyListeners();
    await _persist();
  }

  // --------------------------------------------------------------- Blacklist

  bool _isBlacklistedPath(String path) {
    final norm = p.normalize(path);
    for (final entry in _blacklist) {
      if (entry.filePath != null && p.normalize(entry.filePath!) == norm) return true;
    }
    final id = 'local_${md5Hex(norm).substring(0, 16)}';
    return _blacklist.any((e) => e.id == id);
  }

  /// Whether [track] is blocked. Matches by id, by local file path and, for
  /// local files, by the id derived from the path.
  bool isBlacklisted(Track track) {
    if (_blacklist.any((e) => e.id == track.id)) return true;
    final path = track.filePath;
    if (path != null) {
      final norm = p.normalize(path);
      if (_blacklist.any((e) => e.filePath != null && p.normalize(e.filePath!) == norm)) return true;
      final derived = 'local_${md5Hex(norm).substring(0, 16)}';
      if (_blacklist.any((e) => e.id == derived)) return true;
    }
    return false;
  }

  bool isBlacklistedId(String id) => _blacklist.any((e) => e.id == id);

  /// Removes [track] from the library, favourites and playlists, then blocks
  /// it so scans, imports and queue additions skip it from now on. The audio
  /// file itself is kept on disk.
  Future<void> addToBlacklist(Track track) async {
    if (!isBlacklisted(track)) {
      _blacklist.insert(
        0,
        BlacklistEntry(
          id: track.id,
          title: track.title,
          artist: track.artist,
          filePath: track.filePath,
          platform: track.platform,
          addedAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }
    final removedIds = <String>{track.id};
    if (track.filePath != null) {
      final norm = p.normalize(track.filePath!);
      removedIds.add('local_${md5Hex(norm).substring(0, 16)}');
    }
    _localTracks.removeWhere((t) {
      if (removedIds.contains(t.id)) return true;
      return track.filePath != null && t.filePath != null && p.normalize(t.filePath!) == p.normalize(track.filePath!);
    });
    _bumpTracksRevision();
    for (final id in removedIds) {
      _onlineTracks.remove(id);
    }
    _favoriteIds.removeWhere(removedIds.contains);
    for (var i = 0; i < _playlists.length; i++) {
      final pl = _playlists[i];
      final next = pl.trackIds.where((id) => !removedIds.contains(id)).toList();
      if (next.length != pl.trackIds.length) {
        _playlists[i] = pl.copyWith(trackIds: next, updatedAtMs: DateTime.now().millisecondsSinceEpoch);
      }
    }
    notifyListeners();
    await _persist();
  }

  Future<void> removeFromBlacklist(String id) async {
    _blacklist.removeWhere((e) => e.id == id);
    notifyListeners();
    await _persist();
  }

  Future<void> clearBlacklist() async {
    if (_blacklist.isEmpty) return;
    _blacklist.clear();
    notifyListeners();
    await _persist();
  }

  // ------------------------------------------------------------------ Queries

  List<Track> sortedLocal(LibrarySort sort) {
    final list = List<Track>.from(_localTracks);
    switch (sort) {
      case LibrarySort.recent:
        list.sort((a, b) => b.addedAtMs.compareTo(a.addedAtMs));
      case LibrarySort.title:
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case LibrarySort.artist:
        list.sort((a, b) {
          final c = a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
          return c != 0 ? c : a.title.compareTo(b.title);
        });
      case LibrarySort.album:
        list.sort((a, b) {
          final c = a.album.toLowerCase().compareTo(b.album.toLowerCase());
          return c != 0 ? c : (a.trackNumber ?? 0).compareTo(b.trackNumber ?? 0);
        });
      case LibrarySort.duration:
        list.sort((a, b) => (b.durationMs ?? 0).compareTo(a.durationMs ?? 0));
    }
    return list;
  }

  /// Local songs sorted by the user's selected criterion (ties always fall back
  /// to title so the order is stable).
  List<Track> sortedSongs(LocalSongSort sort) {
    final list = List<Track>.from(_localTracks);
    int byTitle(Track a, Track b) => a.title.toLowerCase().compareTo(b.title.toLowerCase());
    switch (sort) {
      case LocalSongSort.title:
        list.sort(byTitle);
      case LocalSongSort.fileName:
        list.sort((a, b) {
          final c = a.fileName.toLowerCase().compareTo(b.fileName.toLowerCase());
          return c != 0 ? c : byTitle(a, b);
        });
      case LocalSongSort.size:
        list.sort((a, b) {
          final c = (b.fileSizeBytes ?? 0).compareTo(a.fileSizeBytes ?? 0);
          return c != 0 ? c : byTitle(a, b);
        });
      case LocalSongSort.year:
        list.sort((a, b) {
          final c = (b.year ?? 0).compareTo(a.year ?? 0);
          return c != 0 ? c : byTitle(a, b);
        });
      case LocalSongSort.playCount:
        list.sort((a, b) {
          final c = b.playCount.compareTo(a.playCount);
          return c != 0 ? c : byTitle(a, b);
        });
      case LocalSongSort.addedAt:
        list.sort((a, b) {
          final c = b.addedAtMs.compareTo(a.addedAtMs);
          return c != 0 ? c : byTitle(a, b);
        });
      case LocalSongSort.durationDesc:
        list.sort((a, b) {
          final c = (b.durationMs ?? 0).compareTo(a.durationMs ?? 0);
          return c != 0 ? c : byTitle(a, b);
        });
      case LocalSongSort.durationAsc:
        list.sort((a, b) {
          final c = (a.durationMs ?? 0).compareTo(b.durationMs ?? 0);
          return c != 0 ? c : byTitle(a, b);
        });
      case LocalSongSort.artist:
        list.sort((a, b) {
          final c = a.displayArtist.toLowerCase().compareTo(b.displayArtist.toLowerCase());
          return c != 0 ? c : byTitle(a, b);
        });
      case LocalSongSort.album:
        list.sort((a, b) {
          final c = a.displayAlbum.toLowerCase().compareTo(b.displayAlbum.toLowerCase());
          return c != 0 ? c : (a.trackNumber ?? 0).compareTo(b.trackNumber ?? 0);
        });
    }
    return list;
  }

  List<AlbumGroup> sortedAlbums(AlbumSort sort) {
    final groups = albums;
    switch (sort) {
      case AlbumSort.title:
        break; // albums getter is already title-sorted
      case AlbumSort.songCount:
        groups.sort((a, b) {
          final c = b.tracks.length.compareTo(a.tracks.length);
          return c != 0 ? c : a.title.toLowerCase().compareTo(b.title.toLowerCase());
        });
      case AlbumSort.year:
        groups.sort((a, b) {
          final c = (b.year ?? 0).compareTo(a.year ?? 0);
          return c != 0 ? c : a.title.toLowerCase().compareTo(b.title.toLowerCase());
        });
    }
    return groups;
  }

  List<ArtistGroup> sortedArtists(ArtistSort sort) {
    final groups = artists;
    switch (sort) {
      case ArtistSort.name:
        break; // artists getter is already name-sorted
      case ArtistSort.songCount:
        groups.sort((a, b) {
          final c = b.tracks.length.compareTo(a.tracks.length);
          return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
    }
    return groups;
  }

  /// Increments the persisted play counter for [trackId] without rebuilding the
  /// UI (playback starts happen in the background and should not trigger full
  /// library page rebuilds).
  Future<void> recordPlayIncrement(String trackId) async {
    var changed = false;
    for (var i = 0; i < _localTracks.length; i++) {
      final t = _localTracks[i];
      if (t.id != trackId) continue;
      _localTracks[i] = t.copyWith(playCount: t.playCount + 1);
      _bumpTracksRevision();
      changed = true;
      break;
    }
    if (!changed) return;
    try {
      final service = await _requireDb();
      await service.db.rawUpdate('UPDATE tracks SET play_count = play_count + 1 WHERE id = ?', [trackId]);
    } catch (e) {
      debugPrint('record play increment failed: $e');
    }
  }

  List<Track> searchLocal(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return _localTracks.where((t) {
      return t.title.toLowerCase().contains(q) ||
          t.artist.toLowerCase().contains(q) ||
          t.album.toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) => a.title.compareTo(b.title));
  }

  List<AlbumGroup> get albums {
    final map = <String, List<Track>>{};
    for (final t in _localTracks) {
      final key = '${t.album}||${t.artist}';
      map.putIfAbsent(key, () => []).add(t);
    }
    final groups = map.values.map((list) {
      list.sort((a, b) => (a.trackNumber ?? 0).compareTo(b.trackNumber ?? 0));
      return AlbumGroup(title: list.first.displayAlbum, artist: list.first.displayArtist, tracks: list);
    }).toList();
    groups.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return groups;
  }

  List<ArtistGroup> get artists {
    final map = <String, List<Track>>{};
    for (final t in _localTracks) {
      map.putIfAbsent(t.displayArtist, () => []).add(t);
    }
    final groups = map.entries.map((e) => ArtistGroup(name: e.key, tracks: e.value)).toList();
    groups.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return groups;
  }

  // ---------------------------------------------------------- Search history

  static const int maxSearchHistory = 20;

  /// Records a search term in SQLite, most recent first, de-duplicated.
  Future<void> addSearchHistory(String raw) async {
    final q = raw.trim();
    if (q.isEmpty) return;
    _searchHistory.removeWhere((e) => e.toLowerCase() == q.toLowerCase());
    _searchHistory.insert(0, q);
    if (_searchHistory.length > maxSearchHistory) {
      _searchHistory.removeRange(maxSearchHistory, _searchHistory.length);
    }
    notifyListeners();
    final service = await _requireDb();
    final now = DateTime.now().millisecondsSinceEpoch;
    await service.db.transaction((txn) async {
      await txn.delete('search_history');
      final batch = txn.batch();
      for (var i = 0; i < _searchHistory.length; i++) {
        batch.insert('search_history', {
          'query': _searchHistory[i],
          'used_at_ms': now - i,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> removeSearchHistory(String query) async {
    if (!_searchHistory.remove(query)) return;
    notifyListeners();
    final service = await _requireDb();
    await service.db.delete('search_history', where: 'query = ?', whereArgs: [query]);
  }

  Future<void> clearSearchHistory() async {
    if (_searchHistory.isEmpty) return;
    _searchHistory.clear();
    notifyListeners();
    final service = await _requireDb();
    await service.db.delete('search_history');
  }
}
