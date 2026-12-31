import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/recommend.dart';
import '../models/source.dart';
import '../models/track.dart';
import '../utils/formatters.dart';
import 'source_runtime.dart';
import 'storage_service.dart';
import 'error_log_service.dart';

class ImportSourceRef {
  final String kind; // 'file' | 'url' | 'script'
  final String value;
  final String? fileName;
  const ImportSourceRef({required this.kind, required this.value, this.fileName});
}

class ImportFailure {
  final String label;
  final String reason;
  final ImportSourceRef? retry;
  const ImportFailure(this.label, this.reason, {this.retry});
  String get message => '$label：$reason';
}

class ImportOutcome {
  final List<SourceEntry> imported;
  final List<String> errors;
  final List<ImportFailure> failures;
  const ImportOutcome({this.imported = const [], this.errors = const [], this.failures = const []});
  bool get success => imported.isNotEmpty;
  bool get partial => imported.isNotEmpty && errors.isNotEmpty;
  List<ImportFailure> get retryableFailures => failures.where((f) => f.retry != null).toList();
  String get message {
    if (imported.isEmpty) return errors.isEmpty ? '没有可导入的数据源' : errors.first;
    final names = imported.map((e) => e.name).join('、');
    if (errors.isNotEmpty) return '已导入 ${imported.length} 个数据源（$names），${errors.length} 个失败';
    return '已导入「$names」';
  }
}

class SourceTestResult {
  final bool ok;
  final String message;
  const SourceTestResult({required this.ok, required this.message});
}

/// Result of resolving a track against one or more data sources.
class SourceResolverResult {
  final ResolvedAudio audio;
  final SourceEntry? entry;
  const SourceResolverResult({required this.audio, this.entry});
}

class SourceController extends ChangeNotifier {
  final StorageService storage;
  SourceController(this.storage);

  final List<SourceEntry> _sources = [];
  final Map<String, JsSourceRuntime> _runtimes = {};
  final Map<String, Future<JsSourceRuntime>> _loadingRuntimes = {};
  final Map<String, List<SourceLogEntry>> _logs = {};
  final Map<String, Future<void>> _queues = {};
  final Set<String> _testing = {};
  final Set<String> _resolving = {};
  bool _loading = true;
  bool _importing = false;
  String _importingLabel = '';
  int _importTotal = 0;
  int _importDone = 0;
  int _importOk = 0;
  int _importFailed = 0;
  String _importCurrent = '';
  String _defaultMfQuality = 'high';
  String _defaultLxQuality = '320k';
  bool _autoSkipOnError = true;

  /// Wait budget for resolving a playable URL (from user settings).
  Duration resolveTimeout = const Duration(seconds: 30);

  bool get isLoading => _loading;
  bool get isImporting => _importing;
  String get importingLabel => _importingLabel;
  /// Import progress (0-based counters) used by the sources screen banner.
  int get importTotal => _importTotal;
  int get importDone => _importDone;
  int get importSuccessCount => _importOk;
  int get importFailedCount => _importFailed;
  String get importCurrent => _importCurrent;
  double get importProgress => _importTotal <= 0 ? 0 : (_importDone / _importTotal).clamp(0.0, 1.0);
  List<SourceEntry> get sources => List.unmodifiable(_sources);
  List<SourceEntry> get enabledSources => _sources.where((s) => s.enabled).toList();
  String get defaultMfQuality => _defaultMfQuality;
  String get defaultLxQuality => _defaultLxQuality;
  bool get autoSkipOnError => _autoSkipOnError;

  int get enabledCount => _sources.where((s) => s.enabled).length;
  int get musicFreeCount => _sources.where((s) => s.format == SourceFormat.musicfree).length;
  int get lxCount => _sources.where((s) => s.format == SourceFormat.lx).length;

  SourceEntry? byId(String id) {
    for (final s in _sources) {
      if (s.id == id) return s;
    }
    return null;
  }

  bool isTesting(String id) => _testing.contains(id);
  bool isResolving(String id) => _resolving.contains(id);
  List<SourceLogEntry> logsFor(String id) => List.unmodifiable(_logs[id] ?? const <SourceLogEntry>[]);

  void _addLog(String id, String level, String message) {
    final list = _logs.putIfAbsent(id, () => <SourceLogEntry>[]);
    list.add(SourceLogEntry(time: DateTime.now(), level: level, message: message));
    if (list.length > 200) list.removeRange(0, list.length - 200);
    if (level == 'error') {
      ErrorLogService.record(ErrorLogCategory.source, message, detail: '数据源：$id');
    }
  }

  void _recordImportLog(String action, ImportOutcome outcome) {
    final failed = outcome.failures.isNotEmpty ? outcome.failures.length : outcome.errors.length;
    if (failed == 0) {
      ErrorLogService.record(
        ErrorLogCategory.source,
        '$action：成功导入 ${outcome.imported.length} 个数据源',
        level: 'info',
      );
    } else {
      ErrorLogService.record(
        ErrorLogCategory.source,
        '$action：成功 ${outcome.imported.length} 个，失败 $failed 项',
        detail: [
          ...outcome.failures.map((f) => f.message),
          ...outcome.errors,
        ].take(20).join('\n'),
      );
    }
  }

  void clearLogs(String id) {
    _logs[id] = [];
    notifyListeners();
  }

  Future<void> init() async {
    _loading = true;
    notifyListeners();
    final data = await storage.readMap('sources.json');
    if (data != null) {
      _sources
        ..clear()
        ..addAll((data['entries'] as List?)
                ?.whereType<Map>()
                .map((e) => SourceEntry.fromJson(Map<String, dynamic>.from(e)))
                // Drop legacy built-in demo sources so a fresh list only ever
                // contains what the user imported themselves.
                .where((e) => !e.fileName.startsWith('lune_demo') && !e.id.startsWith('seed_'))
                .toList() ??
            []);
      final settings = data['settings'];
      if (settings is Map) {
        _defaultMfQuality = settings['defaultMfQuality']?.toString() ?? 'high';
        _defaultLxQuality = settings['defaultLxQuality']?.toString() ?? '320k';
        _autoSkipOnError = settings['autoSkipOnError']?.toString() != 'false';
      }
    }
    _loading = false;
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    await storage.writeMap('sources.json', {
      'version': 2,
      'entries': _sources.map((e) => e.toJson()).toList(),
      'settings': {
        'defaultMfQuality': _defaultMfQuality,
        'defaultLxQuality': _defaultLxQuality,
        'autoSkipOnError': _autoSkipOnError.toString(),
      },
    });
  }

  Future<void> updatePreferences({
    String? defaultMfQuality,
    String? defaultLxQuality,
    bool? autoSkipOnError,
  }) async {
    if (defaultMfQuality != null) _defaultMfQuality = defaultMfQuality;
    if (defaultLxQuality != null) _defaultLxQuality = defaultLxQuality;
    if (autoSkipOnError != null) _autoSkipOnError = autoSkipOnError;
    notifyListeners();
    await _persist();
  }

  // ------------------------------------------------------------------ Import

  /// Heuristic format detection used before validation.
  static SourceFormat? detectFormat(String source) {
    final text = source.replaceFirst('\uFEFF', '');
    final hasLx = RegExp(r'globalThis\.lx\b|\blx\.EVENT_NAMES\b|EVENT_NAMES\.request').hasMatch(text);
    final hasModule = RegExp(r'\bmodule\.exports\b|\bexports\.[A-Za-z_$]').hasMatch(text);
    final hasMf = RegExp(r'getMediaSource|supportedSearchType|primaryKey|getMusicInfo|getPlaylistInfo').hasMatch(text);
    if (hasLx && !hasModule) return SourceFormat.lx;
    if (hasModule && (hasMf || RegExp(r'platform\s*:').hasMatch(text))) return SourceFormat.musicfree;
    if (hasMf) return SourceFormat.musicfree;
    if (RegExp(r'\bsend\s*\(\s*EVENT_NAMES\.inited').hasMatch(text)) return SourceFormat.lx;
    return null;
  }

  static String? _metaTag(String source, String tag) {
    final m = RegExp('@$tag\\s+([^\\r\\n*]+)').firstMatch(source);
    return m?.group(1)?.trim();
  }

  bool _looksLikeUrl(String text) {
    final t = text.trim();
    return t.startsWith('http://') || t.startsWith('https://');
  }

  bool _looksLikeJson(String text) {
    final t = text.trimLeft();
    return t.startsWith('{') || t.startsWith('[');
  }

  Future<ImportOutcome> importFromUrl(String url, {bool trackProgress = true}) async {
    final trimmed = url.trim();
    if (!_looksLikeUrl(trimmed)) {
      return const ImportOutcome(errors: ['请输入以 http:// 或 https:// 开头的链接']);
    }
    if (trackProgress) _beginImport(1, '正在下载数据源…');
    try {
      final client = http.Client();
      try {
        final resp = await client.get(Uri.parse(trimmed)).timeout(const Duration(seconds: 25));
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          final fail = ImportFailure(trimmed, '下载失败（HTTP ${resp.statusCode}）', retry: ImportSourceRef(kind: 'url', value: trimmed));
          if (trackProgress) _updateImport(1, ok: 0, failed: 1);
          return ImportOutcome(errors: [fail.reason], failures: [fail]);
        }
        final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
        final ct = resp.headers['content-type'] ?? '';
        final fileName = Uri.parse(trimmed).pathSegments.isNotEmpty ? Uri.parse(trimmed).pathSegments.last : null;
        if (ct.contains('json') || _looksLikeJson(text)) {
          final outcome = await _importSubscription(text, baseUrl: trimmed, trackProgress: trackProgress);
          if (trackProgress) _updateImport(1, ok: outcome.imported.length, failed: outcome.failures.length);
          _recordImportLog('导入订阅源', outcome);
          return outcome;
        }
        final outcome = await importScriptText(text, fileName: fileName, persist: false, trackProgress: false);
        if (trackProgress) _updateImport(1, ok: outcome.imported.length, failed: outcome.failures.isEmpty && outcome.errors.isNotEmpty ? outcome.errors.length : outcome.failures.length);
        _recordImportLog('导入数据源链接', outcome);
        return outcome;
      } finally {
        client.close();
      }
    } catch (e) {
      final fail = ImportFailure(trimmed, '下载失败：${_firstLine(e.toString())}', retry: ImportSourceRef(kind: 'url', value: trimmed));
      if (trackProgress) _updateImport(1, ok: 0, failed: 1);
      return ImportOutcome(errors: [fail.reason], failures: [fail]);
    } finally {
      if (trackProgress) _endImport();
    }
  }

  Future<ImportOutcome> importFiles(List<String> paths, {bool trackProgress = true}) async {
    final targets = paths.where((p) => p.trim().isNotEmpty).toList();
    if (targets.isEmpty) return const ImportOutcome(errors: ['没有可导入的文件']);
    final imported = <SourceEntry>[];
    final failures = <ImportFailure>[];
    if (trackProgress) _beginImport(targets.length);
    try {
      for (var i = 0; i < targets.length; i++) {
        final path = targets[i];
        final name = path.split(Platform.pathSeparator).last;
        if (trackProgress) _updateImport(i, current: name, label: '正在导入 $name（${i + 1}/${targets.length}）');
        ImportSourceRef ref() => ImportSourceRef(kind: 'file', value: path, fileName: name);
        try {
          final file = File(path);
          if (!await file.exists()) {
            failures.add(ImportFailure(name, '文件不存在', retry: ref()));
          } else {
            final bytes = await file.readAsBytes();
            if (bytes.length > 2 * 1024 * 1024) {
              failures.add(ImportFailure(name, '脚本超过 2MB 限制', retry: ref()));
            } else {
              final text = utf8.decode(bytes, allowMalformed: true);
              final outcome = _looksLikeJson(text) && !text.contains('module.exports')
                  ? await _importSubscription(text, fileNameHint: name, trackProgress: false)
                  : await importScriptText(text, fileName: name, persist: false, trackProgress: false);
              imported.addAll(outcome.imported);
              if (outcome.failures.isNotEmpty) {
                failures.addAll(outcome.failures.map((f) => ImportFailure('$name · ${f.label}', f.reason, retry: f.retry ?? ref())));
              } else {
                failures.addAll(outcome.errors.map((e) => ImportFailure(name, e, retry: ref())));
              }
            }
          }
        } catch (e) {
          failures.add(ImportFailure(name, _firstLine(e.toString()), retry: ref()));
        }
        if (trackProgress) _updateImport(i + 1, ok: imported.length, failed: failures.length);
      }
      await _persist();
    } finally {
      if (trackProgress) _endImport();
    }
    final outcome = ImportOutcome(imported: imported, errors: failures.map((f) => f.message).toList(), failures: failures);
    _recordImportLog('导入数据源文件', outcome);
    return outcome;
  }

  /// Retries the failed items of a previous import (files / URLs / scripts).
  Future<ImportOutcome> retryImportFailures(List<ImportFailure> failures) async {
    final retryable = failures.where((f) => f.retry != null).toList();
    if (retryable.isEmpty) return const ImportOutcome(errors: ['没有可重试的失败项']);
    final imported = <SourceEntry>[];
    final remaining = <ImportFailure>[];
    _beginImport(retryable.length);
    try {
      for (var i = 0; i < retryable.length; i++) {
        final f = retryable[i];
        final ref = f.retry!;
        _updateImport(i, current: f.label, label: '正在重试 ${f.label}（${i + 1}/${retryable.length}）');
        try {
          ImportOutcome outcome;
          if (ref.kind == 'url') {
            outcome = await importFromUrl(ref.value, trackProgress: false);
          } else if (ref.kind == 'file') {
            outcome = await importFiles([ref.value], trackProgress: false);
          } else {
            outcome = await importScriptText(ref.value, fileName: ref.fileName, persist: false, trackProgress: false);
          }
          imported.addAll(outcome.imported);
          if (outcome.failures.isNotEmpty) {
            remaining.addAll(outcome.failures);
          } else {
            remaining.addAll(outcome.errors.map((e) => ImportFailure(f.label, e, retry: ref)));
          }
        } catch (e) {
          remaining.add(ImportFailure(f.label, _firstLine(e.toString()), retry: ref));
        }
        _updateImport(i + 1, ok: imported.length, failed: remaining.length);
      }
      await _persist();
    } finally {
      _endImport();
    }
    return ImportOutcome(imported: imported, errors: remaining.map((f) => f.message).toList(), failures: remaining);
  }

  Future<ImportOutcome> importScriptText(
    String content, {
    String? fileName,
    bool enabled = true,
    bool persist = true,
    bool trackProgress = true,
  }) async {
    final text = content.replaceFirst('\uFEFF', '').trim();
    if (text.isEmpty) return const ImportOutcome(errors: ['脚本内容为空']);
    if (_looksLikeUrl(text) && text.length < 2048 && !text.contains('\n')) {
      return importFromUrl(text);
    }
    if (text.length > 2 * 1024 * 1024) {
      return const ImportOutcome(errors: ['脚本超过 2MB 限制']);
    }
    final format = detectFormat(text);
    if (format == null) {
      return const ImportOutcome(errors: ['无法识别的数据源格式：既不是 MusicFree 插件，也不是 LXMUSIC 自定义源']);
    }
    if (trackProgress) _beginImport(1, '正在校验脚本…');
    try {
      final parsed = await _validateAndBuild(text, format, fileName ?? 'source.js', enabled: enabled);
      if (parsed is String) {
        return ImportOutcome(errors: [parsed]);
      }
      final entry = parsed as SourceEntry;
      // Replace an existing entry with the same name + format (update flow).
      final existingIdx = _sources.indexWhere((s) => s.name == entry.name && s.format == entry.format);
      SourceEntry stored = entry;
      if (existingIdx >= 0) {
        final old = _sources[existingIdx];
        _disposeRuntime(old.id);
        stored = entry.copyWith(
          id: old.id,
          fileName: old.fileName,
          importedAtMs: old.importedAtMs,
          clearError: true,
        );
        // Remove old file if the name changed.
        if (old.fileName != stored.fileName) {
          await storage.deleteSource(old.fileName);
        }
        _sources[existingIdx] = stored;
        _sources.removeAt(existingIdx);
        _sources.insert(0, stored);
      } else {
        _sources.insert(0, stored);
      }
      await storage.writeSource(stored.fileName, text);
      _addLog(stored.id, 'info', existingIdx >= 0 ? '脚本已更新 · ${stored.name} v${stored.version}' : '脚本已导入 · ${stored.name} v${stored.version}');
      notifyListeners();
      if (persist) await _persist();
      if (trackProgress) _updateImport(1, ok: 1, failed: 0);
      return ImportOutcome(imported: [stored]);
    } finally {
      if (trackProgress) _endImport();
    }
  }

  /// Returns a SourceEntry on success, or a String error message on failure.
  Future<Object> _validateAndBuild(
    String text,
    SourceFormat format,
    String fileName, {
    required bool enabled,
  }) async {
    final idPart = md5Hex('$format:$text').substring(0, 10);
    final safeFileName = '${format.name}_$idPart.js';
    if (format == SourceFormat.musicfree) {
      JsSourceRuntime? rt;
      try {
        rt = await JsSourceRuntime.forMusicFree('校验', text, filename: fileName);
        final meta = rt.musicFreeMeta;
        final name = meta.platform.trim().isEmpty ? fileName.replaceAll(RegExp(r'\.js$'), '') : meta.platform.trim();
        if (name == '本地') {
          return '插件名称不能使用保留名「本地」';
        }
        if (meta.methods.isEmpty) {
          return '脚本没有导出任何可调用的插件方法（如 search / getMediaSource）';
        }
        return SourceEntry(
          id: 'mf_$idPart',
          format: SourceFormat.musicfree,
          name: name,
          author: meta.author,
          version: meta.version.isEmpty ? '0.0.0' : meta.version,
          description: meta.description,
          homepage: meta.homepage,
          srcUrl: meta.srcUrl,
          fileName: safeFileName,
          enabled: enabled,
          importedAtMs: DateTime.now().millisecondsSinceEpoch,
          sizeBytes: utf8.encode(text).length,
          searchTypes: meta.searchTypes,
          methods: meta.methods,
          userVariables: meta.userVariables,
          variables: const {},
          accentIndex: _sources.length % 6,
        );
      } catch (e) {
        return 'MusicFree 插件加载失败：${_firstLine(e.toString())}';
      } finally {
        rt?.dispose();
      }
    } else {
      JsSourceRuntime? rt;
      try {
        final docName = _metaTag(text, 'name') ?? '';
        final docDesc = _metaTag(text, 'description') ?? '';
        final docVer = _metaTag(text, 'version') ?? '';
        final docAuthor = _metaTag(text, 'author') ?? '';
        final docHome = _metaTag(text, 'homepage') ?? '';
        final name = docName.isNotEmpty ? docName : fileName.replaceAll(RegExp(r'\.js$'), '');
        rt = await JsSourceRuntime.forLx(
          '校验',
          text,
          name: name,
          description: docDesc,
          version: docVer,
          author: docAuthor,
          homepage: docHome,
        );
        final init = rt.lxInitResult;
        final finalName = docName.isNotEmpty
            ? docName
            : (init.sources.isNotEmpty ? '${init.sources.first.name} 音源' : name);
        return SourceEntry(
          id: 'lx_$idPart',
          format: SourceFormat.lx,
          name: finalName,
          author: docAuthor,
          version: docVer.isEmpty ? '1.0.0' : docVer,
          description: docDesc,
          homepage: docHome,
          fileName: safeFileName,
          enabled: enabled,
          importedAtMs: DateTime.now().millisecondsSinceEpoch,
          sizeBytes: utf8.encode(text).length,
          lxSources: init.sources,
          methods: const ['request'],
          accentIndex: _sources.length % 6,
        );
      } catch (e) {
        return 'LXMUSIC 脚本加载失败：${_firstLine(e.toString())}';
      } finally {
        rt?.dispose();
      }
    }
  }

  Future<ImportOutcome> _importSubscription(
    String text, {
    String? baseUrl,
    String? fileNameHint,
    bool trackProgress = true,
  }) async {
    dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } catch (e) {
      return ImportOutcome(errors: ['JSON 订阅解析失败：${_firstLine(e.toString())}']);
    }
    final urls = <String>[];
    void collect(dynamic node) {
      if (node is String) {
        if (_looksLikeUrl(node)) urls.add(node.trim());
      } else if (node is List) {
        for (final item in node) {
          collect(item);
        }
      } else if (node is Map) {
        for (final key in ['url', 'srcUrl', 'scriptUrl', 'link', 'source']) {
          final v = node[key];
          if (v is String && _looksLikeUrl(v)) urls.add(v.trim());
        }
        for (final key in ['plugins', 'sources', 'data', 'list', 'items']) {
          if (node.containsKey(key)) collect(node[key]);
        }
      }
    }

    collect(decoded);
    final unique = <String>[];
    for (final u in urls) {
      if (!unique.contains(u)) unique.add(u);
    }
    if (unique.isEmpty) {
      return const ImportOutcome(errors: ['订阅 JSON 中没有找到插件脚本地址']);
    }
    final imported = <SourceEntry>[];
    final failures = <ImportFailure>[];
    final client = http.Client();
    if (trackProgress) _beginImport(unique.length);
    try {
      // Import every plugin URL in the subscription — never truncate.
      for (var i = 0; i < unique.length; i++) {
        final u = unique[i];
        if (trackProgress) _updateImport(i, current: u, label: '正在导入 ${i + 1}/${unique.length}');
        try {
          final resp = await client.get(Uri.parse(u)).timeout(const Duration(seconds: 20));
          if (resp.statusCode < 200 || resp.statusCode >= 300) {
            failures.add(ImportFailure(u, 'HTTP ${resp.statusCode}', retry: ImportSourceRef(kind: 'url', value: u)));
          } else {
            final body = utf8.decode(resp.bodyBytes, allowMalformed: true);
            final name = Uri.parse(u).pathSegments.isNotEmpty ? Uri.parse(u).pathSegments.last : null;
            final outcome = await importScriptText(body, fileName: name, persist: false, trackProgress: false);
            imported.addAll(outcome.imported);
            if (outcome.failures.isNotEmpty) {
              failures.addAll(outcome.failures.map((f) => ImportFailure('${f.label.isEmpty ? u : f.label}', f.reason, retry: f.retry ?? ImportSourceRef(kind: 'url', value: u))));
            } else {
              failures.addAll(outcome.errors.map((e) => ImportFailure(u, e, retry: ImportSourceRef(kind: 'url', value: u))));
            }
          }
        } catch (e) {
          failures.add(ImportFailure(u, _firstLine(e.toString()), retry: ImportSourceRef(kind: 'url', value: u)));
        }
        if (trackProgress) _updateImport(i + 1, ok: imported.length, failed: failures.length);
      }
    } finally {
      client.close();
      await _persist();
      if (trackProgress) _endImport();
    }
    return ImportOutcome(imported: imported, errors: failures.map((f) => f.message).toList(), failures: failures);
  }

  void _beginImport(int total, [String label = '']) {
    _importing = true;
    _importTotal = total;
    _importDone = 0;
    _importOk = 0;
    _importFailed = 0;
    _importCurrent = '';
    _importingLabel = label;
    notifyListeners();
  }

  void _updateImport(int done, {String? current, int? ok, int? failed, String? label}) {
    _importDone = done;
    if (current != null) _importCurrent = current;
    if (ok != null) _importOk = ok;
    if (failed != null) _importFailed = failed;
    if (label != null) _importingLabel = label;
    notifyListeners();
  }

  void _endImport() {
    _importing = false;
    _importingLabel = '';
    _importTotal = 0;
    _importDone = 0;
    _importOk = 0;
    _importFailed = 0;
    _importCurrent = '';
    notifyListeners();
  }

  // -------------------------------------------------------------- Management

  Future<void> toggleSource(String id, bool enabled) async {
    final idx = _sources.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    final old = _sources[idx];
    _sources[idx] = old.copyWith(enabled: enabled);
    _addLog(id, 'info', enabled ? '数据源已启用' : '数据源已停用');
    if (!enabled) _disposeRuntime(id);
    notifyListeners();
    await _persist();
  }

  Future<void> deleteSource(String id) async {
    final idx = _sources.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    final entry = _sources[idx];
    _disposeRuntime(id);
    _sources.removeAt(idx);
    _logs.remove(id);
    try {
      await storage.deleteSource(entry.fileName);
    } catch (_) {}
    notifyListeners();
    await _persist();
  }

  Future<void> updateVariables(String id, Map<String, String> values) async {
    final idx = _sources.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    _sources[idx] = _sources[idx].copyWith(variables: Map<String, String>.from(values));
    _runtimes[id]?.setVariables(values);
    _addLog(id, 'info', '插件变量已更新');
    notifyListeners();
    await _persist();
  }

  Future<String?> readScript(SourceEntry entry) => storage.readSource(entry.fileName);

  void _disposeRuntime(String id) {
    _runtimes.remove(id)?.dispose();
    _loadingRuntimes.remove(id);
  }

  Future<JsSourceRuntime> _getRuntime(SourceEntry entry) async {
    final existing = _runtimes[entry.id];
    if (existing != null && existing.isAlive) return existing;
    final pending = _loadingRuntimes[entry.id];
    if (pending != null) return pending;
    final future = _createRuntime(entry);
    _loadingRuntimes[entry.id] = future;
    try {
      final rt = await future;
      _runtimes[entry.id] = rt;
      return rt;
    } finally {
      _loadingRuntimes.remove(entry.id);
    }
  }

  Future<JsSourceRuntime> _createRuntime(SourceEntry entry) async {
    final script = await storage.readSource(entry.fileName);
    if (script == null || script.trim().isEmpty) {
      throw SourceRuntimeException('找不到脚本文件 ${entry.fileName}，请重新导入');
    }
    void onLog(String level, String message) {
      _addLog(entry.id, level, message);
      notifyListeners();
    }

    if (entry.format == SourceFormat.musicfree) {
      return JsSourceRuntime.forMusicFree(
        entry.name,
        script,
        variables: entry.variables,
        filename: entry.fileName,
        onLog: onLog,
      );
    }
    return JsSourceRuntime.forLx(
      entry.name,
      script,
      name: entry.name,
      description: entry.description,
      version: entry.version,
      author: entry.author,
      homepage: entry.homepage,
      onLog: onLog,
    );
  }

  /// Serializes all calls into a single JS runtime so overlapping async
  /// operations cannot interleave their QuickJS jobs.
  Future<T> _serialized<T>(String sourceId, Future<T> Function() action) async {
    final prev = _queues[sourceId] ?? Future<void>.value();
    final gate = Completer<void>();
    _queues[sourceId] = gate.future;
    try {
      await prev.catchError((_) {});
    } catch (_) {}
    try {
      return await action();
    } finally {
      gate.complete();
      if (identical(_queues[sourceId], gate.future)) {
        _queues.remove(sourceId);
      }
    }
  }

  Future<void> _markRuntimeError(SourceEntry entry, String message) async {
    final idx = _sources.indexWhere((s) => s.id == entry.id);
    if (idx < 0) return;
    _sources[idx] = _sources[idx].copyWith(
      lastError: _firstLine(message),
      lastCheckedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _addLog(entry.id, 'error', message);
    notifyListeners();
    await _persist();
  }

  Future<void> _markRuntimeOk(SourceEntry entry) async {
    final idx = _sources.indexWhere((s) => s.id == entry.id);
    if (idx < 0) return;
    if (_sources[idx].hasError || _sources[idx].lastCheckedAtMs == null) {
      _sources[idx] = _sources[idx].copyWith(
        clearError: true,
        lastCheckedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      notifyListeners();
      await _persist();
    }
  }

  // -------------------------------------------------------------------- Test

  Future<SourceTestResult> testSource(String id) async {
    final entry = byId(id);
    if (entry == null) return const SourceTestResult(ok: false, message: '数据源不存在');
    if (_testing.contains(id)) return const SourceTestResult(ok: false, message: '正在测试中，请稍候');
    _testing.add(id);
    _addLog(id, 'info', '──────── 开始测试 ────────');
    notifyListeners();
    try {
      final result = await _serialized<SourceTestResult>(id, () async {
        try {
          final rt = await _getRuntime(entry);
          if (entry.format == SourceFormat.musicfree) {
            if (entry.methods.contains('search')) {
              _addLog(id, 'info', '调用 search("周杰伦", 1, "music") …');
              final res = await rt.invokeMusicFree('search', ['周杰伦', 1, 'music'], timeout: const Duration(seconds: 20));
              final count = res is Map && res['data'] is List ? (res['data'] as List).length : 0;
              _addLog(id, 'info', 'search 返回 ${count} 条结果');
              await _markRuntimeOk(entry);
              return SourceTestResult(ok: true, message: '运行正常 · search 返回 $count 条结果');
            }
            if (entry.methods.contains('getTopLists')) {
              _addLog(id, 'info', '调用 getTopLists() …');
              await rt.invokeMusicFree('getTopLists', const [], timeout: const Duration(seconds: 20));
              await _markRuntimeOk(entry);
              return const SourceTestResult(ok: true, message: '运行正常 · 已返回榜单数据');
            }
            await _markRuntimeOk(entry);
            return const SourceTestResult(ok: true, message: '脚本加载成功，但未提供可自动测试的方法');
          } else {
            final sources = entry.lxSources;
            if (sources.isEmpty) {
              await _markRuntimeError(entry, '脚本未声明任何音源');
              return const SourceTestResult(ok: false, message: '脚本未声明任何音源');
            }
            final src = sources.firstWhere((s) => s.actions.contains('musicUrl'), orElse: () => sources.first);
            final quality = src.qualitys.isNotEmpty ? src.qualitys.first : '128k';
            _addLog(id, 'info', '调用 request · source=${src.key} · action=musicUrl');
            final res = await rt.invokeLx('request', {
              'source': src.key,
              'action': 'musicUrl',
              'info': {
                'type': src.key == 'local' ? null : quality,
                'musicInfo': {
                  'songmid': 'midnight_drive',
                  'id': 'midnight_drive',
                  'name': 'Midnight Drive',
                  'title': 'Midnight Drive',
                  'singer': 'Lune Studio',
                  'artist': 'Lune Studio',
                },
              },
            }, timeout: const Duration(seconds: 20));
            final url = _extractUrl(res);
            if (url == null || url.isEmpty) {
              await _markRuntimeError(entry, 'musicUrl 未返回有效链接');
              return const SourceTestResult(ok: false, message: 'musicUrl 未返回有效链接');
            }
            _addLog(id, 'info', 'musicUrl 返回：$url');
            await _markRuntimeOk(entry);
            return SourceTestResult(ok: true, message: '运行正常 · musicUrl 已返回链接');
          }
        } catch (e) {
          final msg = _firstLine(e.toString());
          _addLog(id, 'error', msg);
          await _markRuntimeError(entry, msg);
          return SourceTestResult(ok: false, message: msg);
        }
      });
      return result;
    } finally {
      _testing.remove(id);
      notifyListeners();
    }
  }

  // ------------------------------------------------------------------ Search

  Future<List<SourceSearchResponse>> searchOnline(String query, {int page = 1}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final targets = _sources.where((s) => s.enabled && s.format == SourceFormat.musicfree && s.canSearch).toList();
    final results = await Future.wait(targets.map((entry) => _searchOne(entry, q, page)));
    return results;
  }

  Future<SourceSearchResponse> searchSource(SourceEntry entry, String query, {int page = 1}) async {
    if (!entry.enabled) {
      return const SourceSearchResponse(tracks: [], error: '数据源已停用');
    }
    if (!entry.canSearch) {
      return const SourceSearchResponse(tracks: [], error: '该数据源不支持搜索');
    }
    return _searchOne(entry, query.trim(), page);
  }

  Future<SourceSearchResponse> _searchOne(SourceEntry entry, String query, int page) async {
    try {
      final result = await _serialized<SourceSearchResponse>(entry.id, () async {
        final rt = await _getRuntime(entry);
        _addLog(entry.id, 'info', 'search("$query", $page, "music")');
        final res = await rt.invokeMusicFree('search', [query, page, 'music'], timeout: const Duration(seconds: 25));
        if (res is! Map) {
          throw SourceRuntimeException('search 返回格式不正确');
        }
        final rawList = res['data'] is List ? res['data'] as List : const [];
        final tracks = <Track>[];
        for (final raw in rawList) {
          if (raw is! Map) continue;
          final item = Map<String, dynamic>.from(raw);
          final track = _trackFromPluginItem(entry, item);
          if (track != null) tracks.add(track);
        }
        final isEnd = res['isEnd'] != false;
        _addLog(entry.id, 'info', 'search 返回 ${tracks.length} 条${isEnd ? '（已到末页）' : ''}');
        await _markRuntimeOk(entry);
        return SourceSearchResponse(tracks: tracks, isEnd: isEnd);
      });
      return result;
    } catch (e) {
      final msg = _firstLine(e.toString());
      _addLog(entry.id, 'error', '搜索失败：$msg');
      return SourceSearchResponse(tracks: const [], isEnd: true, error: msg);
    }
  }

  Track? _trackFromPluginItem(SourceEntry entry, Map<String, dynamic> item) {
    final rawId = item['id'] ?? item['songmid'] ?? item['mid'] ?? item['hash'] ?? item['url'];
    final idText = rawId?.toString() ?? '';
    if (idText.isEmpty && (item['title'] ?? item['name']) == null) return null;
    final title = (item['title'] ?? item['name'] ?? '未知歌曲').toString();
    String artist = '';
    final rawArtist = item['artist'] ?? item['singer'] ?? item['artists'] ?? item['author'];
    if (rawArtist is List) {
      artist = rawArtist.map((e) => e is Map ? (e['name'] ?? e['title'] ?? '').toString() : e.toString()).where((e) => e.isNotEmpty).join(' / ');
    } else if (rawArtist != null) {
      artist = rawArtist.toString();
    }
    final albumRaw = item['album'] ?? item['albumName'] ?? item['album_name'];
    String album = '';
    if (albumRaw is Map) {
      album = (albumRaw['name'] ?? albumRaw['title'] ?? '').toString();
    } else if (albumRaw != null) {
      album = albumRaw.toString();
    }
    int? durationMs;
    final rawDur = item['duration'] ?? item['interval'] ?? item['dt'];
    if (rawDur is num) {
      // MusicFree duration is in seconds; some plugins return ms.
      durationMs = rawDur > 100000 ? rawDur.round() : (rawDur * 1000).round();
    }
    final artwork = (item['artwork'] ?? item['pic'] ?? item['cover'] ?? item['albumArt'] ?? item['img'])?.toString();
    final extra = Map<String, dynamic>.from(item);
    extra['platform'] = entry.name;
    extra['__sourceId'] = entry.id;
    final onlineId = 'online_${entry.id}_${md5Hex('$idText|$title|$artist').substring(0, 12)}';
    return Track(
      id: onlineId,
      title: title,
      artist: artist.isEmpty ? '未知歌手' : artist,
      album: album.isEmpty ? '未知专辑' : album,
      durationMs: durationMs,
      artworkUrl: artwork,
      origin: TrackOrigin.online,
      platform: entry.name,
      extra: extra,
      url: item['url']?.toString(),
      lyric: (item['rawLrc'] ?? item['lrc'])?.toString(),
      addedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  // ----------------------------------------------------------------- Resolve

  /// Resolves a playable URL/asset for an online track.
  ///
  /// MusicFree plugins and LXMUSIC sources are peers: the source that produced
  /// the track is tried first, then every other enabled source — regardless of
  /// format — in installation order. There is no preferred or "fallback" type.
  Future<SourceResolverResult> resolveTrack(Track track, {String? mfQuality, String? lxQuality}) async {
    final extra = track.extra ?? const <String, dynamic>{};
    final sourceId = extra['__sourceId']?.toString();
    final mfQ = mfQuality ?? _defaultMfQuality;
    final lxQ = lxQuality ?? _defaultLxQuality;
    SourceEntry? primary = sourceId != null ? byId(sourceId) : null;
    if (primary != null && !primary.enabled) primary = null;
    primary ??= _findSourceByName(track.platform);
    if (primary != null && !primary.enabled) primary = null;
    final errors = <String>[];

    Future<ResolvedAudio?> tryEntry(SourceEntry entry) async {
      try {
        if (entry.format == SourceFormat.musicfree) {
          final resolved = await _resolveWithMusicFree(entry, track, mfQ);
          if (resolved.isPlayable) return resolved;
          errors.add('${entry.name}：未返回有效音源');
        } else {
          final resolved = await _resolveWithLxEntry(entry, track, lxQuality: lxQ);
          if (resolved.isPlayable) return resolved;
          errors.add('${entry.name}：未返回有效链接');
        }
      } catch (e) {
        final msg = _firstLine(e.toString());
        errors.add('${entry.name}：$msg');
        _addLog(entry.id, 'error', '取链失败：$msg');
      }
      return null;
    }

    if (primary != null) {
      final resolved = await tryEntry(primary);
      if (resolved != null) {
        _recordResolveSuccess(track, primary.name, resolved);
        return SourceResolverResult(audio: resolved, entry: primary);
      }
    }
    // Fallback to fields embedded in the plugin search result.
    final embedded = _embeddedSource(track, mfQ);
    if (embedded != null) {
      ErrorLogService.source(
        '解析成功：${track.title} - ${track.displayArtist}',
        detail: '来源：搜索结果内置链接${primary == null ? '' : '\n数据源：${primary.name}'}',
      );
      return SourceResolverResult(audio: embedded, entry: primary);
    }
    // Try every other enabled source on equal footing (MusicFree + LXMUSIC).
    for (final entry in _sources.where((s) => s.enabled && s.canResolve)) {
      if (entry.id == primary?.id) continue;
      final resolved = await tryEntry(entry);
      if (resolved != null) {
        _addLog(entry.id, 'info', '已通过「${entry.name}」解析「${track.title}」');
        _recordResolveSuccess(track, entry.name, resolved);
        return SourceResolverResult(audio: resolved, entry: entry);
      }
    }
    final failure = errors.isEmpty ? '没有可用的数据源来解析这首歌' : errors.join('；');
    ErrorLogService.record(ErrorLogCategory.source, '解析失败：${track.title} - ${track.displayArtist}', detail: failure);
    throw SourceRuntimeException(failure);
  }

  void _recordResolveSuccess(Track track, String sourceName, ResolvedAudio resolved) {
    final host = Uri.tryParse(resolved.url ?? '')?.host ?? '';
    ErrorLogService.source(
      '解析成功：${track.title} - ${track.displayArtist}',
      detail: [
        '数据源：$sourceName',
        if ((resolved.resolvedBy ?? '').isNotEmpty) '方式：${resolved.resolvedBy}',
        if ((resolved.quality ?? '').isNotEmpty) '音质：${resolved.quality}',
        if (host.isNotEmpty && !track.isLocal) '域名：$host',
      ].join('\n'),
    );
  }

  SourceEntry? _findSourceByName(String? platform) {
    if (platform == null) return null;
    for (final s in _sources) {
      if (s.name == platform) return s;
    }
    return null;
  }

  ResolvedAudio? _embeddedSource(Track track, String quality) {
    final item = track.extra;
    if (item == null) return null;
    String? url;
    Map<String, String> headers = {};
    final keys = <String>[quality, 'high', 'standard', 'super', 'low', '128k', '320k', 'flac'];
    final source = item['source'];
    if (source is Map) {
      for (final key in keys) {
        final q = source[key];
        if (q is Map && (q['url']?.toString().isNotEmpty ?? false)) {
          url = q['url'].toString();
          if (q['headers'] is Map) {
            (q['headers'] as Map).forEach((k, v) => headers[k.toString()] = v.toString());
          }
          break;
        }
        if (q is String && q.isNotEmpty) {
          url = q;
          break;
        }
      }
    }
    if (url == null || url.isEmpty) {
      final qualities = item['qualities'];
      if (qualities is Map) {
        for (final key in keys) {
          final q = qualities[key];
          if (q is Map && (q['url']?.toString().isNotEmpty ?? false)) {
            url = q['url'].toString();
            break;
          }
        }
      }
    }
    url ??= item['url']?.toString();
    if (url == null || url.isEmpty) return null;
    return ResolvedAudio(url: url, headers: headers, quality: quality, resolvedBy: '内嵌音源');
  }

  Future<ResolvedAudio> _resolveWithMusicFree(SourceEntry entry, Track track, String quality) async {
    final item = Map<String, dynamic>.from(track.extra ?? {'id': track.id, 'title': track.title, 'artist': track.artist});
    item['platform'] = entry.name;
    return _serialized<ResolvedAudio>(entry.id, () async {
      final rt = await _getRuntime(entry);
      dynamic res;
      if (entry.methods.contains('getMediaSource')) {
        _addLog(entry.id, 'info', 'getMediaSource("${track.title}", "$quality")');
        res = await rt.invokeMusicFree('getMediaSource', [item, quality], timeout: resolveTimeout);
      }
      String? url;
      Map<String, String> headers = {};
      String? actualQuality;
      if (res is Map) {
        url = res['url']?.toString();
        actualQuality = res['quality']?.toString();
        if (res['headers'] is Map) {
          (res['headers'] as Map).forEach((k, v) => headers[k.toString()] = v.toString());
        }
        final ua = res['userAgent']?.toString();
        if (ua != null && ua.isNotEmpty && !headers.keys.any((k) => k.toLowerCase() == 'user-agent')) {
          headers['User-Agent'] = ua;
        }
      } else if (res is String && res.isNotEmpty) {
        url = res;
      }
      if (url == null || url.isEmpty) {
        final fallback = _embeddedSource(track, quality);
        if (fallback != null) {
          _addLog(entry.id, 'info', 'getMediaSource 未返回链接，回退到搜索结果内嵌音源');
          return fallback;
        }
        throw SourceRuntimeException('getMediaSource 未返回 url');
      }
      _addLog(entry.id, 'info', '音源解析成功${actualQuality != null ? ' · 音质 $actualQuality' : ''}');
      await _markRuntimeOk(entry);
      return ResolvedAudio(
        url: url,
        headers: headers,
        quality: actualQuality ?? quality,
        resolvedBy: '${entry.name} · MusicFree',
      );
    });
  }

  Future<ResolvedAudio> _resolveWithLxEntry(SourceEntry entry, Track track, {String? lxQuality}) async {
    return _serialized<ResolvedAudio>(entry.id, () async {
      final rt = await _getRuntime(entry);
      final lxSources = entry.lxSources.where((s) => s.actions.contains('musicUrl')).toList();
      if (lxSources.isEmpty) throw SourceRuntimeException('脚本未声明 musicUrl 能力');
      final candidates = _pickLxSources(lxSources, track);
      final extra = track.extra ?? const <String, dynamic>{};
      final musicInfo = <String, dynamic>{
        ...extra,
        'songmid': extra['songmid'] ?? extra['id'],
        'id': extra['id'] ?? extra['songmid'] ?? extra['hash'],
        'name': track.title,
        'title': track.title,
        'singer': track.artist,
        'singerName': track.artist,
        'artist': track.artist,
        'albumName': track.album,
      };
      final errors = <String>[];
      for (final src in candidates) {
        final wanted = lxQuality ?? _defaultLxQuality;
        final quality = src.qualitys.contains(wanted) ? wanted : (src.qualitys.isNotEmpty ? src.qualitys.first : '128k');
        try {
          _addLog(entry.id, 'info', 'request · ${src.key} · musicUrl · $quality');
          final res = await rt.invokeLx('request', {
            'source': src.key,
            'action': 'musicUrl',
            'info': {'type': src.key == 'local' ? null : quality, 'musicInfo': musicInfo},
          }, timeout: resolveTimeout);
          final url = _extractUrl(res);
          if (url != null && url.isNotEmpty) {
            await _markRuntimeOk(entry);
            return ResolvedAudio(
              url: url,
              quality: quality,
              resolvedBy: '${entry.name} · LXMUSIC (${src.key})',
            );
          }
          errors.add('${src.key}: 未返回链接');
        } catch (e) {
          errors.add('${src.key}: ${_firstLine(e.toString())}');
        }
      }
      throw SourceRuntimeException(errors.isEmpty ? 'musicUrl 未返回有效链接' : errors.join('；'));
    });
  }

  /// Guesses the most likely LXMUSIC provider from the plugin name and fields.
  String? _preferredLxKey(Track track) {
    final extra = track.extra;
    final explicit = extra?['source']?.toString();
    if (explicit != null && explicit.isNotEmpty && explicit != 'local') return explicit;
    final platform = (track.platform ?? '').toLowerCase();
    if (platform.contains('小秋') || platform.contains('qq') || platform.contains('腾讯')) return 'tx';
    if (platform.contains('小蜗') || platform.contains('酷我') || platform.contains('kuwo')) return 'kw';
    if (platform.contains('小芸') || platform.contains('网易') || platform.contains('netease')) return 'wy';
    if (platform.contains('小枸') || platform.contains('酷狗') || platform.contains('kugou')) return 'kg';
    if (platform.contains('小蜜') || platform.contains('咪咕') || platform.contains('migu')) return 'mg';
    if (extra != null) {
      if (extra['songmid'] != null) return 'tx';
      if (extra['hash'] != null) return 'kg';
      if (extra['copyrightId'] != null) return 'mg';
    }
    return null;
  }

  List<LxSourceInfo> _pickLxSources(List<LxSourceInfo> sources, Track track) {
    final preferred = _preferredLxKey(track);
    final out = <LxSourceInfo>[];
    if (preferred != null) {
      for (final s in sources) {
        if (s.key == preferred) out.add(s);
      }
    }
    for (final s in sources) {
      if (!out.contains(s) && s.key != 'local') out.add(s);
    }
    for (final s in sources) {
      if (!out.contains(s)) out.add(s);
    }
    return out.isEmpty ? sources : out;
  }

  LxSourceInfo _pickLxSource(List<LxSourceInfo> sources, Track track) => _pickLxSources(sources, track).first;

  String? _extractUrl(dynamic res) {
    if (res is String) return res;
    if (res is Map) {
      final u = res['url'] ?? res['data'] ?? res['location'];
      if (u is String) return u;
    }
    return null;
  }

  // ------------------------------------------------------------ Recommendations

  RecommendPlaylist? _recommendFromRaw(SourceEntry entry, Map raw, {bool isTop = false}) {
    final item = Map<String, dynamic>.from(raw);
    final title = (item['title'] ?? item['name'] ?? item['dissname'] ?? item['sheetName'] ?? '').toString().trim();
    final rawId = (item['id'] ?? item['dissid'] ?? item['sheetId'] ?? item['topId'] ?? item['rid'] ?? item['content_id'] ?? '').toString();
    if (title.isEmpty && rawId.isEmpty) return null;
    String artist = '';
    final rawArtist = item['artist'] ?? item['creator'] ?? item['nickname'] ?? item['author'];
    if (rawArtist is Map) {
      artist = (rawArtist['nickname'] ?? rawArtist['name'] ?? rawArtist['title'] ?? '').toString();
    } else if (rawArtist is List) {
      artist = rawArtist.map((e) => e is Map ? (e['name'] ?? '').toString() : e.toString()).where((e) => e.isNotEmpty).join(' / ');
    } else if (rawArtist != null) {
      artist = rawArtist.toString();
    }
    final art = (item['artwork'] ?? item['coverImg'] ?? item['cover'] ?? item['pic'] ?? item['img'] ?? item['picUrl'] ?? item['coverUrl'] ?? item['imgurl'] ?? '').toString();
    int? playCount;
    final rawPlay = item['playCount'] ?? item['listennum'] ?? item['play_count'] ?? item['listenNum'] ?? item['playNum'];
    if (rawPlay is num) playCount = rawPlay.round();
    int? trackCount;
    final rawCount = item['trackCount'] ?? item['song_count'] ?? item['worksNums'] ?? item['musicNum'] ?? item['total'];
    if (rawCount is num) trackCount = rawCount.round();
    final rawMap = Map<String, dynamic>.from(item);
    rawMap['platform'] = entry.name;
    rawMap['__sourceId'] = entry.id;
    final localId = '${isTop ? 'top' : 'pl'}_${entry.id}_${md5Hex('$isTop:$rawId:$title').substring(0, 10)}';
    return RecommendPlaylist(
      id: localId,
      rawId: rawId.isEmpty ? title : rawId,
      sourceId: entry.id,
      platform: entry.name,
      title: title.isEmpty ? '未命名歌单' : title,
      artist: artist,
      description: (item['description'] ?? item['intro'] ?? item['desc'] ?? '').toString(),
      artwork: art,
      playCount: playCount,
      trackCount: trackCount,
      isTop: isTop,
      raw: rawMap,
    );
  }

  bool _hasAnyMethod(SourceEntry e, List<String> names) => names.any(e.methods.contains);

  /// Fetches recommendation tag groups from every enabled MusicFree plugin.
  Future<({List<RecommendTagGroup> groups, List<RecommendError> errors})> fetchRecommendTags() async {
    final targets = _sources
        .where((s) => s.enabled && s.format == SourceFormat.musicfree && _hasAnyMethod(s, ['getRecommendPlaylistTags', 'getRecommendSheetTags']))
        .toList();
    final groups = <RecommendTagGroup>[];
    final errors = <RecommendError>[];
    final results = await Future.wait(targets.map((entry) => _serialized(entry.id, () async {
          try {
            final rt = await _getRuntime(entry);
            final method = entry.methods.contains('getRecommendPlaylistTags') ? 'getRecommendPlaylistTags' : 'getRecommendSheetTags';
            final res = await rt.invokeMusicFree(method, const [], timeout: const Duration(seconds: 20));
            if (res is! Map) return <RecommendTagGroup>[];
            final out = <RecommendTagGroup>[];
            RecommendTag tagFrom(dynamic raw) {
              final m = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{'title': raw.toString()};
              final id = (m['id'] ?? m['tagId'] ?? m['title'] ?? '').toString();
              m['platform'] = entry.name;
              m['__sourceId'] = entry.id;
              return RecommendTag(id: id, title: (m['title'] ?? m['name'] ?? id).toString(), sourceId: entry.id, sourceName: entry.name, raw: m);
            }

            final pinned = res['pinned'];
            if (pinned is List && pinned.isNotEmpty) {
              out.add(RecommendTagGroup(sourceId: entry.id, sourceName: entry.name, title: '精选', tags: pinned.map(tagFrom).toList()));
            }
            final data = res['data'];
            if (data is List) {
              for (final g in data) {
                if (g is! Map) continue;
                final list = g['data'];
                if (list is! List || list.isEmpty) continue;
                out.add(RecommendTagGroup(
                  sourceId: entry.id,
                  sourceName: entry.name,
                  title: (g['title'] ?? g['name'] ?? '分类').toString(),
                  tags: list.map(tagFrom).toList(),
                ));
              }
            }
            return out;
          } catch (e) {
            final msg = _firstLine(e.toString());
            _addLog(entry.id, 'warn', '推荐标签获取失败：$msg');
            errors.add(RecommendError(entry.name, msg));
            return <RecommendTagGroup>[];
          }
        })));
    for (final r in results) {
      groups.addAll(r);
    }
    return (groups: groups, errors: errors);
  }

  /// Fetches chart groups ("热门榜单") from every enabled MusicFree plugin.
  Future<({List<RecommendTopGroup> groups, List<RecommendError> errors})> fetchTopLists() async {
    final targets = _sources
        .where((s) => s.enabled && s.format == SourceFormat.musicfree && s.methods.contains('getTopLists'))
        .toList();
    final groups = <RecommendTopGroup>[];
    final errors = <RecommendError>[];
    final results = await Future.wait(targets.map((entry) => _serialized(entry.id, () async {
          try {
            final rt = await _getRuntime(entry);
            final res = await rt.invokeMusicFree('getTopLists', const [], timeout: const Duration(seconds: 22));
            if (res is! List) return <RecommendTopGroup>[];
            final out = <RecommendTopGroup>[];
            for (final g in res) {
              if (g is! Map) continue;
              final rawList = g['data'];
              if (rawList is! List) continue;
              final items = rawList.whereType<Map>().map((e) => _recommendFromRaw(entry, e, isTop: true)).whereType<RecommendPlaylist>().toList();
              if (items.isEmpty) continue;
              out.add(RecommendTopGroup(
                sourceId: entry.id,
                sourceName: entry.name,
                title: (g['title'] ?? g['name'] ?? '热门榜单').toString(),
                items: items,
              ));
            }
            return out;
          } catch (e) {
            final msg = _firstLine(e.toString());
            _addLog(entry.id, 'warn', '榜单获取失败：$msg');
            errors.add(RecommendError(entry.name, msg));
            return <RecommendTopGroup>[];
          }
        })));
    for (final r in results) {
      groups.addAll(r);
    }
    return (groups: groups, errors: errors);
  }

  /// Fetches default recommended playlists (empty tag) from all enabled plugins.
  Future<({List<RecommendPlaylist> items, List<RecommendError> errors})> fetchDefaultRecommendPlaylists({int page = 1}) async {
    final targets = _sources
        .where((s) =>
            s.enabled &&
            s.format == SourceFormat.musicfree &&
            _hasAnyMethod(s, ['getRecommendPlaylistsByTag', 'getRecommendSheetsByTag']))
        .toList();
    final items = <RecommendPlaylist>[];
    final errors = <RecommendError>[];
    final results = await Future.wait(targets.map((entry) => _serialized(entry.id, () async {
          try {
            final rt = await _getRuntime(entry);
            final method = entry.methods.contains('getRecommendPlaylistsByTag') ? 'getRecommendPlaylistsByTag' : 'getRecommendSheetsByTag';
            final res = await rt.invokeMusicFree(method, [
              {'id': '', 'title': ''},
              page
            ], timeout: const Duration(seconds: 22));
            if (res is! Map) return <RecommendPlaylist>[];
            final rawList = res['data'] ?? res['playlists'] ?? res['list'];
            if (rawList is! List) return <RecommendPlaylist>[];
            return rawList.whereType<Map>().map((e) => _recommendFromRaw(entry, e)).whereType<RecommendPlaylist>().toList();
          } catch (e) {
            final msg = _firstLine(e.toString());
            _addLog(entry.id, 'warn', '推荐歌单获取失败：$msg');
            errors.add(RecommendError(entry.name, msg));
            return <RecommendPlaylist>[];
          }
        })));
    for (final r in results) {
      items.addAll(r);
    }
    return (items: items, errors: errors);
  }

  /// Fetches playlists for a specific recommendation tag.
  Future<RecommendPlaylistPage> fetchRecommendPlaylistsByTag(RecommendTag tag, {int page = 1}) async {
    final entry = byId(tag.sourceId);
    if (entry == null || !entry.enabled) {
      return RecommendPlaylistPage(sourceId: tag.sourceId, sourceName: tag.sourceName, error: '数据源已停用或不存在');
    }
    return _serialized<RecommendPlaylistPage>(entry.id, () async {
      try {
        final rt = await _getRuntime(entry);
        final method = entry.methods.contains('getRecommendPlaylistsByTag') || !entry.methods.contains('getRecommendSheetsByTag')
            ? 'getRecommendPlaylistsByTag'
            : 'getRecommendSheetsByTag';
        dynamic res;
        try {
          res = await rt.invokeMusicFree(method, [tag.raw, page], timeout: const Duration(seconds: 22));
        } catch (_) {
          final fallback = method == 'getRecommendPlaylistsByTag' ? 'getRecommendSheetsByTag' : 'getRecommendPlaylistsByTag';
          res = await rt.invokeMusicFree(fallback, [tag.raw, page], timeout: const Duration(seconds: 22));
        }
        if (res is! Map) return RecommendPlaylistPage(sourceId: entry.id, sourceName: entry.name, error: '返回格式不正确');
        final rawList = res['data'] ?? res['playlists'] ?? res['list'];
        final items = rawList is List
            ? rawList.whereType<Map>().map((e) => _recommendFromRaw(entry, e)).whereType<RecommendPlaylist>().toList()
            : <RecommendPlaylist>[];
        return RecommendPlaylistPage(sourceId: entry.id, sourceName: entry.name, items: items, isEnd: res['isEnd'] != false);
      } catch (e) {
        final msg = _firstLine(e.toString());
        _addLog(entry.id, 'warn', '标签歌单获取失败：$msg');
        return RecommendPlaylistPage(sourceId: entry.id, sourceName: entry.name, error: msg);
      }
    });
  }

  /// Loads tracks for a remote playlist or chart via getPlaylistInfo /
  /// getMusicSheetInfo / getTopListDetail. Never retries automatically.
  Future<RemotePlaylistResult> fetchRemotePlaylist(RecommendPlaylist item, {int page = 1}) async {
    final entry = byId(item.sourceId);
    if (entry == null || !entry.enabled) {
      return const RemotePlaylistResult(error: '数据源已停用或不存在');
    }
    return _serialized<RemotePlaylistResult>(entry.id, () async {
      try {
        final rt = await _getRuntime(entry);
        final raw = Map<String, dynamic>.from(item.raw);
        raw['platform'] = entry.name;
        dynamic res;
        final List<String> methods;
        if (item.isTop) {
          methods = ['getTopListDetail'];
        } else {
          methods = [
            if (entry.methods.contains('getPlaylistInfo')) 'getPlaylistInfo',
            if (entry.methods.contains('getMusicSheetInfo')) 'getMusicSheetInfo',
            if (!entry.methods.contains('getPlaylistInfo') && !entry.methods.contains('getMusicSheetInfo')) 'getMusicSheetInfo',
            if (!entry.methods.contains('getPlaylistInfo') && !entry.methods.contains('getMusicSheetInfo')) 'getPlaylistInfo',
          ];
        }
        Object? lastErr;
        for (final m in methods) {
          try {
            _addLog(entry.id, 'info', '$m("${item.title}", page=$page)');
            res = await rt.invokeMusicFree(m, [raw, page], timeout: const Duration(seconds: 28));
            lastErr = null;
            break;
          } catch (e) {
            lastErr = e;
          }
        }
        if (lastErr != null) throw lastErr;
        List rawTracks = const [];
        Map? meta;
        var isEnd = true;
        if (res is List) {
          rawTracks = res;
        } else if (res is Map) {
          isEnd = res['isEnd'] != false;
          final candidate = res['musicList'] ?? res['songs'] ?? res['list'];
          if (candidate is List) rawTracks = candidate;
          final metaRaw = res['playlistItem'] ?? res['sheetItem'] ?? res['topListItem'];
          if (metaRaw is Map) {
            meta = metaRaw;
            if (rawTracks.isEmpty && metaRaw['musicList'] is List) rawTracks = metaRaw['musicList'] as List;
          }
        }
        final tracks = <Track>[];
        for (final rawTrack in rawTracks) {
          if (rawTrack is! Map) continue;
          final t = _trackFromPluginItem(entry, Map<String, dynamic>.from(rawTrack));
          if (t != null) tracks.add(t);
        }
        String? strOf(dynamic v) => (v == null || v.toString().isEmpty) ? null : v.toString();
        return RemotePlaylistResult(
          tracks: tracks,
          isEnd: isEnd,
          title: strOf(meta?['title'] ?? meta?['name']) ?? item.title,
          description: strOf(meta?['description'] ?? meta?['intro'] ?? meta?['desc']),
          artwork: strOf(meta?['artwork'] ?? meta?['coverImg'] ?? meta?['cover'] ?? meta?['pic']) ?? (item.artwork.isEmpty ? null : item.artwork),
        );
      } catch (e) {
        final msg = _firstLine(e.toString());
        _addLog(entry.id, 'error', '获取歌单歌曲失败：$msg');
        return RemotePlaylistResult(error: msg);
      }
    });
  }

  /// Fetches lyrics for an online track. Returns null fields when unavailable.
  Future<({String? lyric, String? translation})> fetchLyric(Track track, {ResolvedAudio? audio}) async {
    if (audio?.lyric != null && audio!.lyric!.isNotEmpty) {
      return (lyric: audio.lyric, translation: audio.translation);
    }
    final extra = track.extra ?? const <String, dynamic>{};
    final sourceId = extra['__sourceId']?.toString();
    SourceEntry? entry = sourceId != null ? byId(sourceId) : null;
    entry ??= _findSourceByName(track.platform);
    if (entry == null || !entry.enabled) return (lyric: track.lyric, translation: track.translation);
    final srcEntry = entry;
    final fallback = (lyric: track.lyric, translation: track.translation);
    try {
      if (srcEntry.format == SourceFormat.musicfree && srcEntry.canLyric) {
        return await _serialized(srcEntry.id, () async {
          final rt = await _getRuntime(srcEntry);
          final item = Map<String, dynamic>.from(extra);
          item['platform'] = srcEntry.name;
          final res = await rt.invokeMusicFree('getLyric', [item], timeout: const Duration(seconds: 15));
          if (res is Map) {
            final raw = (res['rawLrc'] ?? res['lrc'])?.toString();
            var trans = res['translation']?.toString();
            if ((raw == null || raw.isEmpty) && res['lines'] is List) {
              final buf = StringBuffer();
              for (final line in res['lines'] as List) {
                if (line is! Map) continue;
                final start = (line['start'] as num?)?.toInt() ?? 0;
                final m = start ~/ 60000;
                final s = (start % 60000) / 1000;
                final text = line['original'];
                final content = text is List ? text.map((e) => e is Map ? (e['text'] ?? '').toString() : e.toString()).join() : (text ?? '').toString();
                buf.writeln('[${m.toString().padLeft(2, '0')}:${s.toStringAsFixed(2).padLeft(5, '0')}]$content');
                if (line['translation'] != null && trans == null) {
                  final tr = line['translation'];
                  final trText = tr is List ? tr.map((e) => e is Map ? (e['text'] ?? '').toString() : e.toString()).join() : tr.toString();
                  trans = (trans == null || trans.isEmpty) ? '' : trans;
                  // Top-level translation is preferred for parsing; lines-level
                  // translation is appended as a fallback translation stream.
                  trans = '$trans[${m.toString().padLeft(2, '0')}:${s.toStringAsFixed(2).padLeft(5, '0')}]$trText\n';
                }
              }
              return (lyric: buf.toString(), translation: trans);
            }
            return (lyric: raw, translation: trans);
          }
          return fallback;
        });
      }
      if (srcEntry.format == SourceFormat.lx && srcEntry.canLyric) {
        return await _serialized(srcEntry.id, () async {
          final rt = await _getRuntime(srcEntry);
          final src = _pickLxSource(srcEntry.lxSources.where((s) => s.actions.contains('lyric')).toList(), track);
          final musicInfo = <String, dynamic>{
            ...extra,
            'songmid': extra['songmid'] ?? extra['id'],
            'id': extra['id'],
            'name': track.title,
            'title': track.title,
            'singer': track.artist,
            'artist': track.artist,
          };
          final res = await rt.invokeLx('request', {
            'source': src.key,
            'action': 'lyric',
            'info': {'musicInfo': musicInfo},
          }, timeout: const Duration(seconds: 15));
          if (res is Map) {
            final raw = (res['lyric'] ?? res['lrc'])?.toString();
            final trans = (res['tlyric'] ?? res['translation'])?.toString();
            return (lyric: raw, translation: trans);
          }
          return fallback;
        });
      }
    } catch (e) {
      _addLog(srcEntry.id, 'warn', '歌词获取失败：${_firstLine(e.toString())}');
    }
    return fallback;
  }

  /// Resolves artwork for a track via LX `pic` action when search results had
  /// no cover. Returns null when nothing is available.
  Future<String?> fetchArtwork(Track track) async {
    if (track.artworkUrl != null && track.artworkUrl!.isNotEmpty) return track.artworkUrl;
    for (final entry in _sources.where((s) => s.enabled && s.format == SourceFormat.lx && s.lxSources.any((e) => e.actions.contains('pic')))) {
      try {
        final result = await _serialized<String?>(entry.id, () async {
          final rt = await _getRuntime(entry);
          final src = _pickLxSource(entry.lxSources.where((s) => s.actions.contains('pic')).toList(), track);
          final extra = track.extra ?? const <String, dynamic>{};
          final res = await rt.invokeLx('request', {
            'source': src.key,
            'action': 'pic',
            'info': {
              'musicInfo': {
                ...extra,
                'songmid': extra['songmid'] ?? extra['id'],
                'id': extra['id'],
                'name': track.title,
                'title': track.title,
                'singer': track.artist,
                'artist': track.artist,
              }
            },
          }, timeout: const Duration(seconds: 12));
          final url = _extractUrl(res);
          return (url != null && url.startsWith('http')) ? url : null;
        });
        if (result != null) return result;
      } catch (_) {}
    }
    return null;
  }

  String _firstLine(String s) {
    final line = s.split(RegExp(r'\r?\n')).first.trim();
    return line.isEmpty ? s.trim() : line;
  }

  @override
  void dispose() {
    for (final rt in _runtimes.values) {
      rt.dispose();
    }
    _runtimes.clear();
    super.dispose();
  }
}
