import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../utils/formatters.dart' show md5Hex;

/// Safe, bounded loader for remote artwork.
///
/// `Image.network` throws `NetworkImage._loadAsync` errors (for example
/// `HTTP request failed, statusCode: 403`) that surface as uncaught framework
/// errors whenever a widget is disposed before the request finishes. This
/// loader never throws: failures resolve to `null`, the caller simply shows
/// its gradient placeholder.
///
/// It also keeps artwork from interfering with playback:
/// * browser-like headers (many cover CDNs reject `Dart/...` user agents
///   with 403);
/// * a small in-memory LRU cache and de-duplication of identical requests;
/// * at most [maxConcurrent] downloads at a time;
/// * all in-flight requests are aborted and new ones are deferred while the
///   app is in the background, so artwork never competes with audio streaming
///   or the network when the screen is off. [resumeTick] fires on resume so
///   widgets can retry.
class ArtworkLoader with WidgetsBindingObserver {
  ArtworkLoader._();

  static final ArtworkLoader instance = ArtworkLoader._();

  static const int maxConcurrent = 6;
  static const int maxEntries = 160;
  static const int maxDiskEntries = 260;
  static const int maxBytes = 6 * 1024 * 1024;
  static const Duration timeout = Duration(seconds: 8);
  static const Duration _failureTtl = Duration(minutes: 10);

  static const String _userAgent =
      'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  final LinkedHashMap<String, Uint8List> _cache = LinkedHashMap<String, Uint8List>();
  final Map<String, Future<Uint8List?>> _inflight = {};
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();
  final Map<String, int> _failedAt = {};

  /// Optional on-disk cache directory; when set, downloaded artwork survives
  /// restarts so covers show instantly on the next launch and scroll smoothly.
  Directory? _cacheDir;
  http.Client? _sharedClient;
  int _diskWrites = 0;

  /// Attaches the persistent artwork cache directory (called once at startup).
  void attachCacheDir(Directory dir) {
    _cacheDir = dir;
    try {
      if (!dir.existsSync()) dir.createSync(recursive: true);
    } catch (_) {}
  }

  /// Increments every time the app returns to the foreground.
  final ValueNotifier<int> resumeTick = ValueNotifier<int>(0);

  int _active = 0;
  bool _resumed = true;
  bool _observing = false;

  /// Whether new artwork requests may start right now.
  bool get isActive => _resumed;

  void _ensureObserver() {
    if (_observing) return;
    try {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    } catch (_) {
      // No binding (pure unit tests): keep loading unconditionally.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _resumed) return;
    _resumed = resumed;
    if (!resumed) {
      // Abort in-flight artwork downloads and release queued waiters.
      try {
        _sharedClient?.close();
      } catch (_) {}
      _sharedClient = null;
      _inflight.clear();
      while (_waiters.isNotEmpty) {
        final waiter = _waiters.removeFirst();
        if (!waiter.isCompleted) waiter.complete();
      }
      _active = 0;
    } else {
      resumeTick.value++;
    }
  }

  /// Returns cached bytes without triggering a download.
  Uint8List? peek(String url) {
    final hit = _cache.remove(url);
    if (hit == null) return null;
    _cache[url] = hit; // refresh LRU position
    return hit;
  }

  /// Loads artwork bytes for [url]. Never throws; resolves to `null` when the
  /// download fails, is rejected, or the app is in the background.
  Future<Uint8List?> load(String url) {
    final hit = peek(url);
    if (hit != null) return SynchronousFuture<Uint8List?>(hit);
    if (!_resumed) return Future<Uint8List?>.value(null);
    final failedAt = _failedAt[url];
    if (failedAt != null) {
      final age = DateTime.now().millisecondsSinceEpoch - failedAt;
      if (age >= 0 && age < _failureTtl.inMilliseconds) {
        return Future<Uint8List?>.value(null);
      }
      _failedAt.remove(url);
    }
    final pending = _inflight[url];
    if (pending != null) return pending;
    _ensureObserver();
    final future = _enqueue(() => _loadFromDiskOrNetwork(url));
    _inflight[url] = future;
    future.whenComplete(() {
      if (identical(_inflight[url], future)) _inflight.remove(url);
    });
    return future;
  }

  Future<Uint8List?> _loadFromDiskOrNetwork(String url) async {
    final disk = await _readDisk(url);
    if (disk != null && isLikelyImage(disk)) {
      _put(url, disk);
      return disk;
    }
    final bytes = await _download(url);
    if (bytes == null) {
      _failedAt[url] = DateTime.now().millisecondsSinceEpoch;
    } else {
      unawaited(_writeDisk(url, bytes));
    }
    return bytes;
  }

  File? _diskFile(String url) {
    final dir = _cacheDir;
    if (dir == null) return null;
    final name = '${md5Hex(url)}.img';
    return File('${dir.path}${Platform.pathSeparator}$name');
  }

  Future<Uint8List?> _readDisk(String url) async {
    final file = _diskFile(url);
    if (file == null) return null;
    try {
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || bytes.length > maxBytes) return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDisk(String url, Uint8List bytes) async {
    final file = _diskFile(url);
    if (file == null) return;
    try {
      final dir = file.parent;
      if (!await dir.exists()) await dir.create(recursive: true);
      await file.writeAsBytes(bytes, flush: false);
      _diskWrites++;
      // Periodically trim the oldest cached covers so the folder stays bounded.
      if (_diskWrites % 24 == 0) unawaited(_pruneDisk(dir));
    } catch (_) {}
  }

  Future<void> _pruneDisk(Directory dir) async {
    try {
      final files = <File>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File && entity.path.endsWith('.img')) files.add(entity);
      }
      if (files.length <= maxDiskEntries) return;
      files.sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
      final removeCount = files.length - maxDiskEntries;
      for (var i = 0; i < removeCount; i++) {
        try {
          await files[i].delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<Uint8List?> _enqueue(Future<Uint8List?> Function() task) async {
    if (_active >= maxConcurrent) {
      final waiter = Completer<void>();
      _waiters.add(waiter);
      await waiter.future;
    }
    if (!_resumed) return null;
    _active++;
    try {
      return await task();
    } catch (_) {
      return null;
    } finally {
      _active--;
      if (_waiters.isNotEmpty) {
        final next = _waiters.removeFirst();
        if (!next.isCompleted) next.complete();
      }
    }
  }

  Future<Uint8List?> _download(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) return null;
    final client = _sharedClient ??= http.Client();
    try {
      final resp = await client.get(uri, headers: const {
        'User-Agent': _userAgent,
        'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
      }).timeout(timeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      final bytes = resp.bodyBytes;
      if (bytes.isEmpty || bytes.length > maxBytes) return null;
      if (!isLikelyImage(bytes)) return null;
      _put(url, bytes);
      return bytes;
    } catch (_) {
      return null;
    }
  }

  void _put(String url, Uint8List bytes) {
    _cache.remove(url);
    _cache[url] = bytes;
    while (_cache.length > maxEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  /// Quick sniff so HTML error pages / JSON bodies never reach the decoder.
  static bool isLikelyImage(Uint8List bytes) {
    if (bytes.length < 4) return false;
    // JPEG: FF D8 FF
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return true;
    // PNG: 89 50 4E 47
    if (bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) return true;
    // GIF: 47 49 46 38
    if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x38) return true;
    // WEBP: RIFF....WEBP
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return true;
    }
    // BMP: 42 4D
    if (bytes[0] == 0x42 && bytes[1] == 0x4D) return true;
    // HEIF/AVIF (....ftyp)
    if (bytes.length >= 12 && bytes[4] == 0x66 && bytes[5] == 0x74 && bytes[6] == 0x79 && bytes[7] == 0x70) return true;
    return false;
  }

  @visibleForTesting
  void resetForTest() {
    _cache.clear();
    _inflight.clear();
    _waiters.clear();
    _failedAt.clear();
    try {
      _sharedClient?.close();
    } catch (_) {}
    _sharedClient = null;
    _active = 0;
    _resumed = true;
  }
}
