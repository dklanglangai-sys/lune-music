import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:path/path.dart' as p;

import '../app_info.dart';
import 'settings_controller.dart';
import 'storage_service.dart';

/// Categories recorded by the opt-in system log.
///
/// [usage] covers everyday app usage (launch, foreground/background switches,
/// playback start/failures, retries); [source] covers custom data-source
/// loading and parsing; [crash] captures uncaught errors; [sync] records
/// listen-together sync failures.
enum ErrorLogCategory { usage, source, crash, sync }

extension ErrorLogCategoryX on ErrorLogCategory {
  String get label {
    switch (this) {
      case ErrorLogCategory.usage:
        return '系统使用';
      case ErrorLogCategory.source:
        return '数据源加载';
      case ErrorLogCategory.crash:
        return '系统崩溃';
      case ErrorLogCategory.sync:
        return '同步';
    }
  }
}

class ErrorLogEntry {
  final int timeMs;
  final String category;
  final String level;
  final String message;
  final String detail;

  const ErrorLogEntry({
    required this.timeMs,
    required this.category,
    required this.level,
    required this.message,
    this.detail = '',
  });

  DateTime get time => DateTime.fromMillisecondsSinceEpoch(timeMs);

  ErrorLogCategory? get categoryEnum {
    for (final c in ErrorLogCategory.values) {
      if (c.name == category) return c;
    }
    return null;
  }

  /// Human-readable category label, tolerating entries written by older
  /// versions (for example the removed multi-select category).
  String get categoryLabel => categoryEnum?.label ?? category;

  Map<String, dynamic> toJson() => {
        't': timeMs,
        'c': category,
        'l': level,
        'm': message,
        'd': detail,
      };

  static ErrorLogEntry? fromJson(Map<String, dynamic> json) {
    final msg = json['m']?.toString() ?? '';
    if (msg.isEmpty) return null;
    return ErrorLogEntry(
      timeMs: (json['t'] as num?)?.toInt() ?? 0,
      category: json['c']?.toString() ?? ErrorLogCategory.crash.name,
      level: json['l']?.toString() ?? 'error',
      message: msg,
      detail: json['d']?.toString() ?? '',
    );
  }

  String get formattedTime {
    final d = time;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  }

  String formatLine() {
    final d = detail.trim();
    return '[$categoryLabel] [$formattedTime] [${level.toUpperCase()}] $message${d.isEmpty ? '' : '\n$d'}';
  }
}

/// Opt-in diagnostics log (default OFF, enabled from Settings → 系统日志).
///
/// Records system usage, custom data-source loading, uncaught crashes and
/// sync tasks. Entries are kept in memory and mirrored to `error_logs.jsonl`
/// in the app storage directory (capped at [maxEntries]) so they survive
/// restarts. Logs stay on the device until the user explicitly exports or
/// shares them.
class ErrorLogService extends ChangeNotifier {
  ErrorLogService({required this.storage, required this.settings});

  /// Global accessor so low-level code (error handlers, controllers, UI
  /// helpers) can record events without threading the service through every
  /// constructor. Null in unit tests that don't initialize the service.
  static ErrorLogService? instance;

  final StorageService storage;
  final SettingsController settings;

  static const int maxEntries = 500;

  final List<ErrorLogEntry> _entries = [];
  bool _loaded = false;
  bool _disposed = false;
  bool _handlersInstalled = false;
  Timer? _persistTimer;

  bool get enabled => settings.errorLogEnabled;
  bool get isLoaded => _loaded;
  List<ErrorLogEntry> get entries => List.unmodifiable(_entries);

  File get _file => File(p.join(storage.rootDir.path, 'error_logs.jsonl'));

  Future<void> init() async {
    instance = this;
    await _load();
    settings.addListener(_onSettingsChanged);
  }

  void _onSettingsChanged() {
    // When the log is switched off the UI still needs to refresh its switch.
    _safeNotify();
  }

  Future<void> _load() async {
    try {
      final f = _file;
      if (await f.exists()) {
        final lines = await f.readAsLines();
        _entries.clear();
        for (final line in lines.reversed) {
          if (line.trim().isEmpty) continue;
          try {
            final decoded = jsonDecode(line);
            if (decoded is Map) {
              final e = ErrorLogEntry.fromJson(Map<String, dynamic>.from(decoded));
              // Drop records from removed categories (e.g. the old
              // multi-select bucket) so legacy files stay clean.
              if (e != null && e.categoryEnum != null) _entries.add(e);
            }
          } catch (_) {}
          if (_entries.length >= maxEntries) break;
        }
      }
    } catch (_) {}
    _loaded = true;
    _safeNotify();
  }

  /// Records an entry. No-op unless the user enabled the log in settings.
  void log(ErrorLogCategory category, String message, {String? detail, String level = 'error'}) {
    if (_disposed || !settings.errorLogEnabled) return;
    final text = message.trim();
    if (text.isEmpty) return;
    final d = (detail ?? '').trim();
    _entries.insert(
      0,
      ErrorLogEntry(
        timeMs: DateTime.now().millisecondsSinceEpoch,
        category: category.name,
        level: level,
        message: text.length > 500 ? '${text.substring(0, 500)}…' : text,
        detail: d.length > 4000 ? '${d.substring(0, 4000)}…' : d,
      ),
    );
    if (_entries.length > maxEntries) _entries.removeRange(maxEntries, _entries.length);
    _safeNotify();
    _schedulePersist();
  }

  /// Static shortcut used across the app; safely ignored when not initialized.
  static void record(ErrorLogCategory category, String message, {String? detail, String level = 'error'}) {
    instance?.log(category, message, detail: detail, level: level);
  }

  /// Shortcut for system-usage entries (info level by default).
  static void usage(String message, {String? detail, String level = 'info'}) {
    instance?.log(ErrorLogCategory.usage, message, detail: detail, level: level);
  }

  /// Shortcut for data-source loading entries.
  static void source(String message, {String? detail, String level = 'info'}) {
    instance?.log(ErrorLogCategory.source, message, detail: detail, level: level);
  }

  /// Notifies listeners without ever throwing into an error handler or a
  /// widget build pass: when the tree is mid-build the refresh is deferred to
  /// the end of the frame instead.
  void _safeNotify() {
    if (_disposed) return;
    try {
      notifyListeners();
    } catch (_) {
      try {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (!_disposed) {
            try {
              notifyListeners();
            } catch (_) {}
          }
        });
      } catch (_) {}
    }
  }

  void _schedulePersist() {
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 900), () => unawaited(_persist()));
  }

  Future<void> _persist() async {
    try {
      final lines = _entries.reversed.map((e) => jsonEncode(e.toJson())).join('\n');
      await _file.writeAsString(lines, flush: true);
    } catch (_) {}
  }

  /// Forces an immediate flush to disk (used before exporting / sharing so
  /// the file on disk always matches the list shown on screen).
  Future<void> flush() async {
    _persistTimer?.cancel();
    await _persist();
  }

  Future<void> clear() async {
    _entries.clear();
    _safeNotify();
    try {
      if (await _file.exists()) await _file.delete();
    } catch (_) {}
  }

  /// Builds the shareable / exportable plain-text report for [entries]
  /// (newest first, as stored). The report is written oldest-first so it
  /// reads chronologically.
  static String buildExportText({
    required Iterable<ErrorLogEntry> entries,
    String version = AppInfo.version,
    String device = '',
    DateTime? exportedAt,
  }) {
    final list = entries.toList();
    final now = exportedAt ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp = '${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
    final buffer = StringBuffer()
      ..writeln('LuneMusic 系统日志')
      ..writeln('版本：v$version')
      ..writeln('导出时间：$stamp')
      ..writeln('系统：${device.trim().isEmpty ? Platform.operatingSystem : device.trim()}')
      ..writeln('记录条数：${list.length}')
      ..writeln('----------------------------------------');
    if (list.isEmpty) {
      buffer.writeln('（暂无日志记录）');
    } else {
      for (final e in list.reversed) {
        buffer
          ..writeln(e.formatLine())
          ..writeln();
      }
    }
    return buffer.toString().trimRight();
  }

  /// File name for an exported log, e.g. `lune-logs-20261231-093000.txt`.
  static String exportFileName([DateTime? now]) {
    final d = now ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'lune-logs-${d.year}${two(d.month)}${two(d.day)}-${two(d.hour)}${two(d.minute)}${two(d.second)}.txt';
  }

  /// Installs global handlers that capture uncaught framework / platform
  /// errors. Safe to call multiple times.
  void installCrashHandlers() {
    if (_handlersInstalled) return;
    _handlersInstalled = true;
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      _capture(
        ErrorLogCategory.crash,
        details.exceptionAsString(),
        details.stack?.toString() ?? details.toString(),
      );
      try {
        if (previous != null) {
          previous(details);
        } else {
          FlutterError.presentError(details);
        }
      } catch (_) {}
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      // Returning true marks the error as handled so an uncaught asynchronous
      // exception (e.g. a failed network image) can never propagate further
      // and take the app down mid-playback.
      _capture(ErrorLogCategory.crash, error.toString(), stack.toString());
      return true;
    };
  }

  void _capture(ErrorLogCategory category, String message, String detail) {
    try {
      log(category, message, detail: detail);
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _persistTimer?.cancel();
    settings.removeListener(_onSettingsChanged);
    if (instance == this) instance = null;
    super.dispose();
  }
}
