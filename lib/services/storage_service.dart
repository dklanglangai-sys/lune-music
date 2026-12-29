import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Small file-backed store under the app support directory. Keeping the raw
/// scripts and metadata on disk avoids SharedPreferences size limits.
class StorageService {
  StorageService({this.overrideRoot});

  /// Optional root used by tests so they never touch the real app directory.
  final Directory? overrideRoot;

  late final Directory rootDir;
  late final Directory musicDir;
  late final Directory coversDir;
  late final Directory sourcesDir;
  late final Directory lyricsDir;
  late final Directory cacheDir;
  bool _initialized = false;

  bool get isInitialized => _initialized;

  Future<void> init() async {
    if (_initialized) return;
    rootDir = overrideRoot ?? await getApplicationSupportDirectory();
    musicDir = Directory(p.join(rootDir.path, 'music'));
    coversDir = Directory(p.join(rootDir.path, 'covers'));
    sourcesDir = Directory(p.join(rootDir.path, 'sources'));
    lyricsDir = Directory(p.join(rootDir.path, 'lyrics'));
    cacheDir = Directory(p.join(rootDir.path, 'cache'));
    for (final d in [rootDir, musicDir, coversDir, sourcesDir, lyricsDir, cacheDir]) {
      if (!await d.exists()) {
        await d.create(recursive: true);
      }
    }
    _initialized = true;
  }

  File _file(String name) => File(p.join(rootDir.path, name));

  Future<Map<String, dynamic>?> readMap(String name) async {
    final f = _file(name);
    if (!await f.exists()) return null;
    try {
      final raw = await f.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // Corrupted state should never brick the app; fall back to defaults.
    }
    return null;
  }

  Future<void> writeMap(String name, Map<String, dynamic> data) async {
    final f = _file(name);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(data), flush: true);
    if (await f.exists()) await f.delete();
    await tmp.rename(f.path);
  }

  Future<String?> readText(String name) async {
    final f = _file(name);
    if (!await f.exists()) return null;
    try {
      return await f.readAsString();
    } catch (_) {
      return null;
    }
  }

  Future<void> writeText(String name, String content) async {
    await _file(name).writeAsString(content, flush: true);
  }

  Future<void> deleteFile(String name) async {
    final f = _file(name);
    if (await f.exists()) await f.delete();
  }

  Future<File> sourceFile(String fileName) async {
    final f = File(p.join(sourcesDir.path, fileName));
    if (!await f.exists()) {
      await f.parent.create(recursive: true);
    }
    return f;
  }

  Future<String?> readSource(String fileName) async {
    final f = File(p.join(sourcesDir.path, fileName));
    if (!await f.exists()) return null;
    try {
      return await f.readAsString();
    } catch (_) {
      return null;
    }
  }

  Future<void> writeSource(String fileName, String content) async {
    final f = await sourceFile(fileName);
    await f.writeAsString(content, flush: true);
  }

  Future<void> deleteSource(String fileName) async {
    final f = File(p.join(sourcesDir.path, fileName));
    if (await f.exists()) await f.delete();
  }

  // -------------------------------------------------------------- Lyrics cache

  /// A stable, filesystem-safe name for a track so cached lyrics survive app
  /// upgrades and can be looked up without fetching from the source again.
  String lyricCacheKey(String trackId) {
    final digest = trackId.codeUnits.fold<int>(0, (h, c) => (h * 31 + c) & 0x7fffffff);
    return 'l_${digest.toRadixString(36)}.json';
  }

  Future<Map<String, dynamic>?> readLyric(String trackId) async {
    final f = File(p.join(lyricsDir.path, lyricCacheKey(trackId)));
    if (!await f.exists()) return null;
    try {
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  Future<void> writeLyric(String trackId, {String? lyric, String? translation}) async {
    final f = File(p.join(lyricsDir.path, lyricCacheKey(trackId)));
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({'lyric': lyric, 'translation': translation}), flush: true);
    if (await f.exists()) await f.delete();
    await tmp.rename(f.path);
  }
}
