import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/source.dart';
import '../models/track.dart';
import '../utils/formatters.dart';
import '../utils/permissions.dart';
import 'library_controller.dart';
import 'settings_controller.dart';
import 'source_controller.dart';

enum DownloadStatus { queued, resolving, downloading, paused, completed, failed, canceled }

extension DownloadStatusX on DownloadStatus {
  String get label {
    switch (this) {
      case DownloadStatus.queued:
        return '等待中';
      case DownloadStatus.resolving:
        return '解析音源';
      case DownloadStatus.downloading:
        return '下载中';
      case DownloadStatus.paused:
        return '已暂停';
      case DownloadStatus.completed:
        return '已完成';
      case DownloadStatus.failed:
        return '失败';
      case DownloadStatus.canceled:
        return '已取消';
    }
  }
}

class DownloadTask {
  final String id;
  final Track track;
  String quality;
  String directory;
  final int createdAtMs;
  DownloadStatus status;
  double progress;
  int receivedBytes;
  int totalBytes;

  /// Instantaneous download speed in bytes/second (0 when not transferring).
  double speedBps;
  String? filePath;
  String? lyricPath;
  String? error;
  int attempts;
  bool addedToLibrary;

  DownloadTask({
    required this.id,
    required this.track,
    required this.quality,
    required this.directory,
    required this.createdAtMs,
    this.status = DownloadStatus.queued,
    this.progress = 0,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.speedBps = 0,
    this.filePath,
    this.lyricPath,
    this.error,
    this.attempts = 1,
    this.addedToLibrary = false,
  });

  /// Actively running right now (waiting for a slot counts as active).
  bool get isActive => status == DownloadStatus.queued || status == DownloadStatus.resolving || status == DownloadStatus.downloading;
  bool get isPaused => status == DownloadStatus.paused;

  /// Not finished yet: active or paused, can still be paused / resumed / canceled.
  bool get isUnfinished => isActive || isPaused;
  bool get hasLyric => lyricPath != null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'track': track.toJson(),
        'quality': quality,
        'directory': directory,
        'createdAtMs': createdAtMs,
        'status': status.name,
        'progress': progress,
        'receivedBytes': receivedBytes,
        'totalBytes': totalBytes,
        'filePath': filePath,
        'lyricPath': lyricPath,
        'error': error,
        'attempts': attempts,
        'addedToLibrary': addedToLibrary,
      };

  factory DownloadTask.fromJson(Map<String, dynamic> json) => DownloadTask(
        id: json['id']?.toString() ?? '',
        track: Track.fromJson(Map<String, dynamic>.from(json['track'] as Map? ?? const {})),
        quality: json['quality']?.toString() ?? 'high',
        directory: json['directory']?.toString() ?? '',
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
        status: DownloadStatus.values.firstWhere((e) => e.name == json['status'], orElse: () => DownloadStatus.failed),
        progress: (json['progress'] as num?)?.toDouble() ?? 0,
        receivedBytes: (json['receivedBytes'] as num?)?.toInt() ?? 0,
        totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
        filePath: json['filePath'] as String?,
        lyricPath: json['lyricPath'] as String?,
        error: json['error'] as String?,
        attempts: (json['attempts'] as num?)?.toInt() ?? 1,
        addedToLibrary: json['addedToLibrary'] == true,
      );
}

/// Downloads online tracks (or exports local files) to a user-selected folder.
/// Up to [maxConcurrent] tasks run at once, the rest wait in a queue; every
/// task exposes live progress / speed / status and supports pause, resume,
/// retry and cancel. Each attempt is single-shot: failures never retry
/// automatically.
class DownloadController extends ChangeNotifier {
  DownloadController({required this.settings, required this.sources, required this.library});
  final SettingsController settings;
  final SourceController sources;
  final LibraryController library;

  /// How many downloads may run at the same time; extra tasks show as 等待中.
  static const int maxConcurrent = 2;

  final List<DownloadTask> _tasks = [];
  final Set<String> _cancelRequested = {};
  final Set<String> _pauseRequested = {};
  final List<String> _pending = [];
  final Map<String, Completer<void>> _waiters = {};
  int _running = 0;
  String? _defaultDir;
  bool _initialized = false;
  int _seq = 0;

  List<DownloadTask> get tasks => List.unmodifiable(_tasks);
  bool get initialized => _initialized;
  String get defaultDir => _defaultDir ?? '';
  String get effectiveDir => (settings.downloadDir != null && settings.downloadDir!.isNotEmpty) ? settings.downloadDir! : defaultDir;
  bool get isUsingCustomDir => settings.downloadDir != null && settings.downloadDir!.isNotEmpty;
  List<DownloadTask> get activeTasks => _tasks.where((t) => t.isUnfinished).toList();
  int get activeCount => _tasks.where((t) => t.isUnfinished).length;
  int get runningCount => _tasks.where((t) => t.isActive).length;

  Future<void> init() async {
    try {
      String base;
      if (Platform.isAndroid) {
        final ext = await getExternalStorageDirectory();
        base = ext?.path ?? (await getApplicationDocumentsDirectory()).path;
      } else {
        final downloads = await getDownloadsDirectory();
        base = downloads?.path ?? (await getApplicationDocumentsDirectory()).path;
      }
      _defaultDir = p.join(base, Platform.isAndroid ? 'LuneMusic' : 'Lune Music');
    } catch (_) {
      _defaultDir = p.join(library.storage.rootDir.path, 'downloads');
    }
    await _loadHistory();
    _initialized = true;
    notifyListeners();
  }

  Future<void> _loadHistory() async {
    final data = await library.storage.readMap('downloads.json');
    if (data == null || data['tasks'] is! List) return;
    for (final raw in data['tasks'] as List) {
      if (raw is! Map) continue;
      try {
        final task = DownloadTask.fromJson(Map<String, dynamic>.from(raw));
        if (task.track.id.isEmpty) continue;
        if (task.isUnfinished) {
          task.status = DownloadStatus.failed;
          task.error = '应用重启导致下载中断，可点击重试';
        }
        task.speedBps = 0;
        _tasks.add(task);
      } catch (_) {}
    }
    _tasks.sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
  }

  Future<void> _persist() async {
    final keep = _tasks.take(40).map((t) => t.toJson()).toList();
    await library.storage.writeMap('downloads.json', {'version': 1, 'tasks': keep});
  }

  // ------------------------------------------------------------- Directories

  Future<({bool ok, String message})> validateAndSetDirectory(String path, {bool persist = true}) async {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return (ok: false, message: '目录不能为空');
    if (Platform.isAndroid) {
      // Public folders like /storage/emulated/0/Music are blocked by scoped
      // storage on Android 11+ unless "All files access" is enabled.
      await ensureStoragePermission();
    }
    try {
      final dir = Directory(trimmed);
      if (!await dir.exists()) await dir.create(recursive: true);
      final probe = File(p.join(trimmed, '.lune_write_test_${DateTime.now().microsecondsSinceEpoch}'));
      await probe.writeAsString('ok', flush: true);
      await probe.delete();
      if (persist) await settings.setDownloadDir(trimmed);
      notifyListeners();
      return (ok: true, message: '保存目录已设置为 $trimmed');
    } catch (e) {
      final hint = Platform.isAndroid
          ? 'Android 11+ 写入公共目录需要在系统设置中为 LuneMusic 开启「所有文件访问权限」，或改用「系统目录选择器」/ 应用专属目录。'
          : '请检查目录权限或改用其他位置。';
      return (ok: false, message: '目录不可写：$hint（$e）');
    }
  }

  /// Opens the system directory picker. Returns the chosen path on success.
  Future<String?> pickDirectory() async {
    try {
      final picked = await FilePicker.platform.getDirectoryPath(dialogTitle: '选择音乐保存目录');
      if (picked == null || picked.isEmpty) return null;
      final res = await validateAndSetDirectory(picked);
      return res.ok ? picked : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> resetDirectory() async {
    await settings.setDownloadDir(null);
    notifyListeners();
  }

  Future<bool> _prepareDir(String dir, DownloadTask task) async {
    try {
      final d = Directory(dir);
      if (!await d.exists()) await d.create(recursive: true);
      final probe = File(p.join(dir, '.lune_probe_${task.id}'));
      await probe.writeAsString('ok', flush: true);
      await probe.delete();
      return true;
    } catch (e) {
      task.status = DownloadStatus.failed;
      task.error = '无法写入保存目录，请在「我的 → 下载设置」重新选择目录';
      notifyListeners();
      return false;
    }
  }

  // ---------------------------------------------------------------- Download

  String _safeName(String input) {
    var s = input.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s.length > 110) s = s.substring(0, 110).trim();
    if (s.isEmpty) s = 'Lune Music';
    return s;
  }

  String _extensionFor(String url, String? contentType, String? quality) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    for (final ext in ['.mp3', '.flac', '.m4a', '.mp4', '.ogg', '.opus', '.wav', '.aac']) {
      if (path.endsWith(ext)) return ext.substring(1);
    }
    final ct = (contentType ?? '').toLowerCase();
    if (ct.contains('flac')) return 'flac';
    if (ct.contains('mpeg') || ct.contains('mp3')) return 'mp3';
    if (ct.contains('mp4') || ct.contains('m4a') || ct.contains('aac')) return 'm4a';
    if (ct.contains('ogg')) return 'ogg';
    if (ct.contains('wav')) return 'wav';
    if (ct.contains('webm')) return 'webm';
    return (quality == 'flac' || quality == 'super') ? 'flac' : 'mp3';
  }

  String _uniqueDestination(String dir, String base, String ext) {
    var candidate = p.join(dir, '$base.$ext');
    var i = 1;
    while (File(candidate).existsSync()) {
      candidate = p.join(dir, '$base ($i).$ext');
      i++;
    }
    return candidate;
  }

  /// Whether [a] and [b] are the same song: identical track id, or online
  /// tracks with the same title + artist (different sources of one song).
  static bool sameSong(Track a, Track b) {
    if (a.id == b.id) return true;
    if (a.isLocal != b.isLocal) return false;
    return sameSongLoose(a, b);
  }

  /// Title + artist match regardless of origin (used to match an online track
  /// against its downloaded local copy).
  static bool sameSongLoose(Track a, Track b) {
    final ta = a.title.trim().toLowerCase();
    final tb = b.title.trim().toLowerCase();
    if (ta.isEmpty || ta != tb) return false;
    return a.displayArtist.trim().toLowerCase() == b.displayArtist.trim().toLowerCase();
  }

  /// Whether [track] already has a usable local copy: a completed download
  /// task whose file still exists, or a matching song in the local library.
  bool isDownloaded(Track track, [LibraryController? lib]) {
    if (track.isLocal) return false;
    for (final t in _tasks) {
      if (t.status == DownloadStatus.completed && sameSong(t.track, track)) {
        final path = t.filePath;
        if (path != null && File(path).existsSync()) return true;
      }
    }
    final libraryRef = lib ?? library;
    for (final local in libraryRef.localTracks) {
      final path = local.filePath;
      if (path == null || path.isEmpty) continue;
      if (sameSongLoose(local, track) && File(path).existsSync()) return true;
    }
    return false;
  }

  DownloadTask? _taskForSameSong(Track track) {
    DownloadTask? match;
    for (final t in _tasks) {
      if (!sameSong(t.track, track)) continue;
      // Prefer an unfinished / completed task, otherwise the newest record.
      if (t.isUnfinished) return t;
      if (match == null) {
        match = t;
      } else if (t.status == DownloadStatus.completed &&
          (t.filePath == null || File(t.filePath!).existsSync())) {
        match = t;
      }
    }
    return match;
  }

  /// Returns the existing task that blocks creating a duplicate download for
  /// [track], or null when a fresh task is allowed.
  ///
  /// A duplicate exists while a task for the same song is queued / resolving /
  /// downloading / paused, or when it already completed and the file is still
  /// on disk.
  DownloadTask? findDuplicateTask(Track track) {
    final t = _taskForSameSong(track);
    if (t == null) return null;
    if (t.isUnfinished) return t;
    if (t.status == DownloadStatus.completed) {
      final path = t.filePath;
      if (path == null || File(path).existsSync()) return t;
    }
    return null;
  }

  /// Human-friendly reason why a duplicate download was rejected.
  String duplicateMessage(DownloadTask task) {
    final title = task.track.title;
    switch (task.status) {
      case DownloadStatus.queued:
        return '「$title」已在下载队列中，无需重复添加';
      case DownloadStatus.resolving:
      case DownloadStatus.downloading:
        return '「$title」正在下载中，请在下载管理中查看进度';
      case DownloadStatus.paused:
        return '「$title」已暂停下载，可在下载管理中继续';
      case DownloadStatus.completed:
        return '「$title」已下载过，无需重复下载';
      case DownloadStatus.failed:
      case DownloadStatus.canceled:
        return '「$title」已有下载记录，可在下载管理中重试';
    }
  }

  /// Starts one download/export task and waits until it finishes (queued tasks
  /// wait for a free slot first). Returns the task with its final status.
  ///
  /// Duplicate downloads are prevented: when a task for the same song is
  /// already active / paused it is returned as-is (no new task is created);
  /// when the song was already downloaded and the file still exists the
  /// completed task is returned; failed / canceled / missing-file records are
  /// reused and restarted instead of creating another row.
  Future<DownloadTask> startDownload(Track track, {String? quality, String? directory}) async {
    final dir = (directory != null && directory.trim().isNotEmpty) ? directory.trim() : effectiveDir;
    final existing = _taskForSameSong(track);
    if (existing != null) {
      if (existing.isUnfinished) return existing;
      if (existing.status == DownloadStatus.completed) {
        final path = existing.filePath;
        if (path == null || File(path).existsSync()) return existing;
      }
      existing.quality = quality ?? existing.quality;
      existing.directory = dir;
      _resetForRun(existing);
      existing.attempts++;
      notifyListeners();
      await _schedule(existing);
      return existing;
    }
    final task = DownloadTask(
      id: 'dl_${DateTime.now().microsecondsSinceEpoch}_${_seq++}',
      track: track,
      quality: quality ?? 'high',
      directory: dir,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      status: DownloadStatus.queued,
    );
    _tasks.insert(0, task);
    notifyListeners();
    await _schedule(task);
    return task;
  }

  Future<void> retryTask(String taskId) async {
    final task = _firstWhereOrNull(taskId);
    if (task == null || task.isUnfinished) return;
    _resetForRun(task);
    task.attempts++;
    notifyListeners();
    await _schedule(task);
  }

  Future<void> resumeTask(String taskId) async {
    final task = _firstWhereOrNull(taskId);
    if (task == null || !task.isPaused) return;
    _pauseRequested.remove(task.id);
    _resetForRun(task);
    notifyListeners();
    await _schedule(task);
  }

  void pauseTask(String taskId) {
    final task = _firstWhereOrNull(taskId);
    if (task == null) return;
    if (task.status == DownloadStatus.queued) {
      _pending.remove(task.id);
      task.status = DownloadStatus.paused;
      task.speedBps = 0;
      _completeWaiter(task.id);
      notifyListeners();
      unawaited(_persist());
      return;
    }
    if (task.status == DownloadStatus.resolving || task.status == DownloadStatus.downloading) {
      _pauseRequested.add(task.id);
      notifyListeners();
    }
  }

  void _resetForRun(DownloadTask task) {
    task.status = DownloadStatus.queued;
    task.progress = 0;
    task.receivedBytes = 0;
    task.totalBytes = 0;
    task.speedBps = 0;
    task.error = null;
    task.filePath = null;
    task.lyricPath = null;
    task.addedToLibrary = false;
    _cancelRequested.remove(task.id);
    _pauseRequested.remove(task.id);
    _pending.remove(task.id);
  }

  Future<void> _schedule(DownloadTask task) {
    final waiter = Completer<void>();
    _waiters[task.id] = waiter;
    if (_running >= maxConcurrent) {
      task.status = DownloadStatus.queued;
      _pending.add(task.id);
      notifyListeners();
      unawaited(_persist());
      return waiter.future;
    }
    unawaited(_runOne(task).whenComplete(() {
      _completeWaiter(task.id);
    }));
    return waiter.future;
  }

  Future<void> _runOne(DownloadTask task) async {
    _running++;
    try {
      await _runTask(task);
    } finally {
      _running--;
      _drainQueue();
    }
  }

  void _drainQueue() {
    while (_running < maxConcurrent && _pending.isNotEmpty) {
      final id = _pending.removeAt(0);
      final task = _firstWhereOrNull(id);
      if (task == null || task.status != DownloadStatus.queued) {
        _completeWaiter(id);
        continue;
      }
      unawaited(_runOne(task).whenComplete(() {
        _completeWaiter(id);
      }));
    }
  }

  void _completeWaiter(String id) {
    final w = _waiters.remove(id);
    if (w != null && !w.isCompleted) w.complete();
  }

  DownloadTask? _firstWhereOrNull(String id) {
    for (final t in _tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  Future<void> _runTask(DownloadTask task) async {
    await _persist();
    if (_cancelRequested.contains(task.id)) {
      _markCanceled(task);
      return;
    }
    if (_pauseRequested.contains(task.id)) {
      _markPaused(task);
      return;
    }
    task.status = DownloadStatus.resolving;
    task.error = null;
    task.speedBps = 0;
    notifyListeners();
    if (!await _prepareDir(task.directory, task)) {
      await _persist();
      return;
    }
    try {
      String? url;
      Map<String, String> headers = {};
      String? assetPath;
      final track = task.track;
      if (track.isLocal) {
        final path = track.filePath;
        if (path == null || !File(path).existsSync()) throw '本地文件不存在';
        final ext = p.extension(path).replaceFirst('.', '').toLowerCase();
        final dest = _uniqueDestination(task.directory, _safeName('${track.displayArtist} - ${track.title}'), ext.isEmpty ? 'mp3' : ext);
        task.status = DownloadStatus.downloading;
        task.totalBytes = await File(path).length();
        notifyListeners();
        final sw = Stopwatch()..start();
        await File(path).copy(dest);
        task.filePath = dest;
        task.receivedBytes = await File(dest).length();
        task.totalBytes = task.receivedBytes;
        task.progress = 1;
        task.speedBps = sw.elapsedMilliseconds > 0 ? task.receivedBytes * 1000 / sw.elapsedMilliseconds : 0;
        task.status = DownloadStatus.completed;
        task.addedToLibrary = await _finishWithLyrics(task, dest);
        await _persist();
        notifyListeners();
        return;
      }
      // Online: resolve automatically through the currently available sources.
      final resolved = await sources.resolveTrack(track, mfQuality: task.quality);
      if (_cancelRequested.contains(task.id)) {
        _markCanceled(task);
        return;
      }
      if (_pauseRequested.contains(task.id)) {
        _markPaused(task);
        return;
      }
      if (resolved.audio.assetPath != null) {
        assetPath = resolved.audio.assetPath;
      } else {
        url = resolved.audio.url;
        headers = Map<String, String>.from(resolved.audio.headers);
      }
      if (assetPath != null) {
        final data = await rootBundle.load(assetPath);
        final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        final ext = p.extension(assetPath).replaceFirst('.', '');
        final dest = _uniqueDestination(task.directory, _safeName('${track.displayArtist} - ${track.title}'), ext.isEmpty ? 'mp3' : ext);
        task.status = DownloadStatus.downloading;
        task.totalBytes = bytes.length;
        notifyListeners();
        await File(dest).writeAsBytes(bytes, flush: true);
        task.filePath = dest;
        task.receivedBytes = bytes.length;
        task.totalBytes = bytes.length;
        task.progress = 1;
        task.status = DownloadStatus.completed;
        task.addedToLibrary = await _finishWithLyrics(task, dest, resolved: resolved.audio);
        await _persist();
        notifyListeners();
        return;
      }
      if (url == null || url.isEmpty) throw '没有可用的音频地址';
      final uri = Uri.tryParse(url);
      if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) throw '音频地址无效';
      task.status = DownloadStatus.downloading;
      notifyListeners();
      final client = http.Client();
      try {
        final req = http.Request('GET', uri);
        req.followRedirects = true;
        req.maxRedirects = 6;
        headers.forEach((k, v) {
          if (k.toLowerCase() == 'accept-encoding') return;
          req.headers[k] = v;
        });
        if (!req.headers.keys.any((k) => k.toLowerCase() == 'user-agent')) {
          req.headers['User-Agent'] = 'Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 LuneMusic/1.0';
        }
        final resp = await client.send(req).timeout(const Duration(seconds: 35));
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw '下载失败（HTTP ${resp.statusCode}），音源链接可能已失效';
        }
        final total = resp.contentLength ?? 0;
        task.totalBytes = total;
        final ext = _extensionFor(url, resp.headers['content-type'], task.quality);
        final dest = _uniqueDestination(task.directory, _safeName('${track.displayArtist} - ${track.title}'), ext);
        final part = File('$dest.part');
        final sink = part.openWrite();
        var received = 0;
        final sw = Stopwatch()..start();
        var lastSampleMs = 0;
        var lastSampleBytes = 0;
        try {
          await for (final chunk in resp.stream.timeout(const Duration(seconds: 30))) {
            if (_cancelRequested.contains(task.id)) {
              await sink.close();
              if (await part.exists()) await part.delete();
              _markCanceled(task);
              return;
            }
            if (_pauseRequested.contains(task.id)) {
              await sink.close();
              if (await part.exists()) await part.delete();
              _markPaused(task);
              return;
            }
            sink.add(chunk);
            received += chunk.length;
            task.receivedBytes = received;
            if (total > 0) {
              task.progress = (received / total).clamp(0.0, 1.0);
            }
            final ms = sw.elapsedMilliseconds;
            if (ms - lastSampleMs >= 400) {
              final deltaBytes = received - lastSampleBytes;
              final deltaMs = ms - lastSampleMs;
              if (deltaMs > 0) task.speedBps = deltaBytes * 1000 / deltaMs;
              lastSampleMs = ms;
              lastSampleBytes = received;
            }
            notifyListeners();
          }
          await sink.flush();
          await sink.close();
        } catch (e) {
          try {
            await sink.close();
          } catch (_) {}
          if (await part.exists()) await part.delete();
          rethrow;
        }
        if (received == 0) {
          if (await part.exists()) await part.delete();
          throw '下载内容为空';
        }
        final finalFile = await part.rename(dest);
        task.filePath = finalFile.path;
        task.receivedBytes = received;
        if (task.totalBytes <= 0) task.totalBytes = received;
        task.progress = 1;
        task.speedBps = 0;
        task.status = DownloadStatus.completed;
        task.addedToLibrary = await _finishWithLyrics(task, finalFile.path, resolved: resolved.audio);
        await _persist();
        notifyListeners();
      } finally {
        client.close();
      }
    } catch (e) {
      if (_cancelRequested.contains(task.id)) {
        _markCanceled(task);
        return;
      }
      if (_pauseRequested.contains(task.id)) {
        _markPaused(task);
        return;
      }
      task.status = DownloadStatus.failed;
      task.speedBps = 0;
      var msg = e.toString();
      if (msg.startsWith('Exception: ')) msg = msg.substring('Exception: '.length);
      task.error = msg.split('\n').first;
      await _persist();
      notifyListeners();
    } finally {
      if (task.status != DownloadStatus.downloading) task.speedBps = 0;
    }
  }

  /// Resolves and writes the LRC file beside the downloaded audio so the
  /// downloaded song always carries its lyrics. Lyrics are best-effort: a
  /// source without lyrics never fails the audio download.
  Future<({String? lyric, String? translation, String? lyricPath})> _saveLyrics(
    DownloadTask task,
    String audioPath, {
    ResolvedAudio? resolved,
  }) async {
    try {
      var lyric = resolved?.lyric;
      var translation = resolved?.translation;
      if ((lyric == null || lyric.trim().isEmpty) && !task.track.isLocal) {
        final fetched = await sources.fetchLyric(task.track, audio: resolved);
        lyric = fetched.lyric;
        translation = fetched.translation;
      }
      lyric ??= task.track.lyric;
      translation ??= task.track.translation;
      final cleanLyric = (lyric ?? '').trim();
      if (cleanLyric.isEmpty) return (lyric: null, translation: null, lyricPath: null);
      final lrcPath = '${p.withoutExtension(audioPath)}.lrc';
      await File(lrcPath).writeAsString(cleanLyric, flush: true);
      final cleanTranslation = (translation ?? '').trim();
      return (
        lyric: cleanLyric,
        translation: cleanTranslation.isEmpty ? null : cleanTranslation,
        lyricPath: lrcPath,
      );
    } catch (_) {
      return (lyric: null, translation: null, lyricPath: null);
    }
  }

  /// Completes a download: saves the lyric file and registers the audio in the
  /// local library with the lyric attached.
  Future<bool> _finishWithLyrics(DownloadTask task, String audioPath, {ResolvedAudio? resolved}) async {
    final saved = await _saveLyrics(task, audioPath, resolved: resolved);
    task.lyricPath = saved.lyricPath;
    final annotated = saved.lyric == null
        ? task.track
        : task.track.copyWith(lyric: saved.lyric, translation: saved.translation);
    return _addToLibrary(audioPath, annotated);
  }

  Future<bool> _addToLibrary(String path, Track source) async {
    try {
      final t = await library.addDownloadedFile(path, source);
      return t != null;
    } catch (_) {
      return false;
    }
  }

  void _markCanceled(DownloadTask task) {
    _cancelRequested.remove(task.id);
    _pauseRequested.remove(task.id);
    _pending.remove(task.id);
    task.status = DownloadStatus.canceled;
    task.speedBps = 0;
    task.error = null;
    unawaited(_persist());
    notifyListeners();
  }

  void _markPaused(DownloadTask task) {
    _pauseRequested.remove(task.id);
    task.status = DownloadStatus.paused;
    task.speedBps = 0;
    unawaited(_persist());
    notifyListeners();
  }

  void cancelTask(String id) {
    final task = _firstWhereOrNull(id);
    if (task == null) return;
    if (task.status == DownloadStatus.queued) {
      _pending.remove(task.id);
      _completeWaiter(task.id);
      _markCanceled(task);
      return;
    }
    if (task.status == DownloadStatus.paused) {
      _markCanceled(task);
      return;
    }
    if (!task.isActive) return;
    _cancelRequested.add(task.id);
    notifyListeners();
  }

  Future<void> removeTask(String id) async {
    _cancelRequested.remove(id);
    _pauseRequested.remove(id);
    _pending.remove(id);
    _completeWaiter(id);
    _tasks.removeWhere((t) => t.id == id);
    notifyListeners();
    await _persist();
  }

  Future<void> clearFinished() async {
    _tasks.removeWhere((t) => !t.isUnfinished);
    notifyListeners();
    await _persist();
  }

  /// Human-friendly byte progress label (已下载 / 总大小).
  String progressLabel(DownloadTask task) {
    if (task.status == DownloadStatus.completed) return formatBytes(task.receivedBytes);
    if (task.totalBytes > 0) return '${formatBytes(task.receivedBytes)} / ${formatBytes(task.totalBytes)}';
    if (task.receivedBytes > 0) return formatBytes(task.receivedBytes);
    return '';
  }

  /// Human-friendly transfer speed label, e.g. `1.2 MB/s`.
  String speedLabel(DownloadTask task) {
    if (task.status != DownloadStatus.downloading || task.speedBps <= 0) return '';
    return '${formatBytes(task.speedBps.round())}/s';
  }
}
