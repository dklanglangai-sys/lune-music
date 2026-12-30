import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'settings_controller.dart';
import 'storage_service.dart';

/// Categories recorded by the opt-in system error log.
enum ErrorLogCategory { multiSelect, source, crash, sync }

extension ErrorLogCategoryX on ErrorLogCategory {
  String get label {
    switch (this) {
      case ErrorLogCategory.multiSelect:
        return '多选操作';
      case ErrorLogCategory.source:
        return '自定义源加载';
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
}

/// Opt-in diagnostics log (default OFF, enabled from Settings → 系统错误日志).
///
/// Records four categories of events: batch multi-select operations, custom
/// data-source loading, uncaught system crashes and sync tasks. Entries are
/// kept in memory and mirrored to `error_logs.jsonl` in the app storage
/// directory (capped at [maxEntries]) so they survive restarts.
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
    notifyListeners();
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
              if (e != null) _entries.add(e);
            }
          } catch (_) {}
          if (_entries.length >= maxEntries) break;
        }
      }
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  /// Records an entry. No-op unless the user enabled the error log in settings.
  void log(ErrorLogCategory category, String message, {String? detail, String level = 'error'}) {
    if (!settings.errorLogEnabled) return;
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
    notifyListeners();
    _schedulePersist();
  }

  /// Static shortcut used across the app; safely ignored when not initialized.
  static void record(ErrorLogCategory category, String message, {String? detail, String level = 'error'}) {
    instance?.log(category, message, detail: detail, level: level);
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

  Future<void> clear() async {
    _entries.clear();
    notifyListeners();
    try {
      if (await _file.exists()) await _file.delete();
    } catch (_) {}
  }

  /// Installs global handlers that capture uncaught framework / platform errors.
  void installCrashHandlers() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      log(
        ErrorLogCategory.crash,
        details.exceptionAsString(),
        detail: details.stack?.toString() ?? details.toString(),
      );
      if (previous != null) {
        previous(details);
      } else {
        FlutterError.presentError(details);
      }
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      log(ErrorLogCategory.crash, error.toString(), detail: stack.toString());
      return false;
    };
  }

  @override
  void dispose() {
    _persistTimer?.cancel();
    settings.removeListener(_onSettingsChanged);
    if (instance == this) instance = null;
    super.dispose();
  }
}
