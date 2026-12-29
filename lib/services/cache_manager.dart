import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'settings_controller.dart';
import 'storage_service.dart';

/// Caches streamed audio so replaying an online track does not re-download it,
/// and enforces a user-configurable size cap (default 1 GB) by evicting the
/// least-recently-used entries first.
///
/// The cache is a best-effort convenience: a cache miss simply falls back to
/// streaming, so all failures here are swallowed.
class CacheManager extends ChangeNotifier {
  CacheManager({required this.settings, required this.storage});

  final SettingsController settings;
  final StorageService storage;

  /// trackId -> relative file name inside [storage.cacheDir].
  final Map<String, String> _index = {};

  /// trackId -> last-access timestamp in milliseconds.
  final Map<String, int> _lastAccess = {};

  bool _initialized = false;

  bool get isInitialized => _initialized;

  int get cacheSizeBytes => _index.values.fold<int>(0, (sum, name) {
        final f = File(p.join(storage.cacheDir.path, name));
        try {
          return sum + (f.existsSync() ? f.lengthSync() : 0);
        } catch (_) {
          return sum;
        }
      });

  Future<void> init() async {
    if (_initialized) return;
    final data = await storage.readMap('cache_index.json');
    if (data != null) {
      final files = data['files'];
      final access = data['access'];
      if (files is Map) {
        files.forEach((k, v) => _index[k.toString()] = v.toString());
      }
      if (access is Map) {
        access.forEach((k, v) {
          final ms = (v as num?)?.toInt();
          if (ms != null) _lastAccess[k.toString()] = ms;
        });
      }
    }
    _initialized = true;
    // Prune entries whose files disappeared (e.g. external cleanup).
    await _pruneMissing();
  }

  Future<void> _pruneMissing() async {
    final gone = <String>[];
    _index.forEach((id, name) {
      if (!File(p.join(storage.cacheDir.path, name)).existsSync()) gone.add(id);
    });
    if (gone.isNotEmpty) {
      gone.forEach(_index.remove);
      gone.forEach(_lastAccess.remove);
      await _persist();
    }
  }

  Future<void> _persist() async {
    await storage.writeMap('cache_index.json', {
      'version': 1,
      'files': _index,
      'access': _lastAccess,
    });
  }

  /// Returns the cached file for [trackId] if present, otherwise null.
  File? cachedFileFor(String trackId) {
    final name = _index[trackId];
    if (name == null) return null;
    final f = File(p.join(storage.cacheDir.path, name));
    if (!f.existsSync()) return null;
    _lastAccess[trackId] = DateTime.now().millisecondsSinceEpoch;
    return f;
  }

  /// Saves [source] (a fully-downloaded temp file) into the cache under
  /// [trackId], enforcing the size cap. Returns the cached file, or null on
  /// failure.
  Future<File?> cache(String trackId, File source, {required String extension}) async {
    try {
      if (!await source.exists()) return null;
      final ext = (extension.startsWith('.') ? extension : '.$extension').toLowerCase();
      final name = '${_safeId(trackId)}$ext';
      final dest = File(p.join(storage.cacheDir.path, name));
      // Replace any previous entry for this track.
      final old = _index[trackId];
      if (old != null && old != name) {
        try {
          final f = File(p.join(storage.cacheDir.path, old));
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      await source.copy(dest.path);
      _index[trackId] = name;
      _lastAccess[trackId] = DateTime.now().millisecondsSinceEpoch;
      await _enforceLimit();
      await _persist();
      notifyListeners();
      return dest;
    } catch (_) {
      return null;
    }
  }

  /// Evicts the least-recently-used cache entries until total size is within
  /// the configured cap.
  Future<void> _enforceLimit() async {
    final cap = settings.cacheSizeBytes;
    if (cap <= 0) {
      // 0 means "no cache": clear everything.
      await clear();
      return;
    }
    var total = cacheSizeBytes;
    if (total <= cap) return;
    final entries = _lastAccess.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value)); // oldest first
    for (final e in entries) {
      if (total <= cap) break;
      final name = _index[e.key];
      if (name == null) continue;
      final f = File(p.join(storage.cacheDir.path, name));
      try {
        if (await f.exists()) {
          final len = f.lengthSync();
          await f.delete();
          total -= len;
        }
      } catch (_) {}
      _index.remove(e.key);
      _lastAccess.remove(e.key);
    }
  }

  /// Removes every cached file and clears the index.
  Future<void> clear() async {
    for (final name in _index.values) {
      try {
        final f = File(p.join(storage.cacheDir.path, name));
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    _index.clear();
    _lastAccess.clear();
    await _persist();
    notifyListeners();
  }

  String _safeId(String trackId) {
    final digest = trackId.codeUnits.fold<int>(0, (h, c) => (h * 31 + c) & 0x7fffffff);
    return 'c_${digest.toRadixString(36)}';
  }
}
