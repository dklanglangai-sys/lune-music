import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/app_settings.dart';
import '../theme/app_theme.dart';
import 'database_service.dart';
import 'library_controller.dart';
import 'storage_service.dart';

/// Persists user preferences for appearance, playback, lyric animation,
/// equalizer, download folder and failure handling. Kept separate from
/// data-source settings.
/// 解析在线音源时的默认等待秒数，以及用户可自定义的范围。
const int kDefaultLoadTimeoutSeconds = 30;
const int kMinLoadTimeoutSeconds = 5;
const int kMaxLoadTimeoutSeconds = 180;

class SettingsController extends ChangeNotifier {
  SettingsController(this.storage, {DatabaseService? database}) : _database = database;
  final StorageService storage;
  DatabaseService? _database;

  DatabaseService? get database => _database;

  Future<DatabaseService> _requireDb() async {
    var s = _database;
    if (s == null) {
      s = DatabaseService(storage);
      await s.init();
      _database = s;
    } else if (!s.isOpen) {
      await s.init();
    }
    return s;
  }

  AppThemeMode _themeMode = AppThemeMode.dark;
  String _accentId = 'purple';
  bool _lyricAnimationEnabled = true;
  LyricAnimationStyle _lyricStyle = LyricAnimationStyle.focus;
  bool _eqEnabled = false;
  String _eqPreset = 'flat';
  List<double> _eqGains = List<double>.filled(kEqBandFrequencies.length, 0);
  String? _downloadDir;
  FailurePolicy _failurePolicy = FailurePolicy.autoSkip;
  InterruptionPolicy _interruptionPolicy = InterruptionPolicy.pauseAndResume;
  String _serverUrl = '';
  bool _immersivePlayback = false;
  ImmersiveAnimationStyle _immersiveAnimationStyle = ImmersiveAnimationStyle.off;
  bool _emotionVisualizerEnabled = false;
  bool _mediaNotificationEnabled = true;
  int _cacheSizeBytes = 1024 * 1024 * 1024; // 1 GB default
  bool _autoPlayOnLaunch = false;
  LocalSongSort _localSongSort = LocalSongSort.addedAt;
  AlbumSort _albumSort = AlbumSort.title;
  ArtistSort _artistSort = ArtistSort.name;
  WidgetStyle _widgetStyle = WidgetStyle.classic;
  WidgetSizePreset _widgetSize = WidgetSizePreset.medium;
  int _widgetWidthCells = 4;
  int _widgetHeightCells = 2;
  double _widgetControlScale = 1.0;
  bool _queueDuplicateCheck = true;
  QueueDuplicatePolicy _queueDuplicatePolicy = QueueDuplicatePolicy.keepNewest;
  MiniPlayerStyle _miniPlayerStyle = MiniPlayerStyle.glass;
  double _miniPlayerControlScale = 1.0;
  int _loadTimeoutSeconds = kDefaultLoadTimeoutSeconds;
  bool _autoRetryOnTimeout = true;
  bool _allowPlayWithOtherMusic = false;
  // Desktop lyric overlay + appearance preferences
  bool _desktopLyricEnabled = false;
  double _desktopLyricFontSize = 22;
  int _desktopLyricMaxLines = 2;
  int _desktopLyricColor = 0xFFFFFFFF;
  int _desktopLyricAccentColor = 0xFF9B83F5;
  LyricAlignH _desktopLyricAlignH = LyricAlignH.center;
  LyricAlignV _desktopLyricAlignV = LyricAlignV.center;
  // Custom themes + error log switch
  List<CustomTheme> _customThemes = [];
  String? _customThemeId;
  bool _errorLogEnabled = false;
  bool _atomicIslandEnabled = false;
  int _recentPlaysRetentionDays = 1;
  bool _loaded = false;

  AppThemeMode get themeMode => _themeMode;
  String get accentId => _accentId;
  bool get lyricAnimationEnabled => _lyricAnimationEnabled;
  LyricAnimationStyle get lyricStyle => _lyricStyle;
  bool get eqEnabled => _eqEnabled;
  String get eqPreset => _eqPreset;
  List<double> get eqGains => List.unmodifiable(_eqGains);
  List<double> get eqCurve => eqCurveForPreset(_eqPreset, _eqGains);
  String get eqPresetLabel => eqPresetName(_eqPreset);
  String? get downloadDir => _downloadDir;
  FailurePolicy get failurePolicy => _failurePolicy;
  InterruptionPolicy get interruptionPolicy => _interruptionPolicy;
  String get serverUrl => _serverUrl;
  bool get hasServer => _serverUrl.trim().isNotEmpty;
  bool get immersivePlayback => _immersivePlayback;
  ImmersiveAnimationStyle get immersiveAnimationStyle => _immersiveAnimationStyle;
  bool get emotionVisualizerEnabled => _emotionVisualizerEnabled;
  bool get mediaNotificationEnabled => _mediaNotificationEnabled;
  bool get atomicIslandEnabled => _atomicIslandEnabled;

  /// How many calendar days of recent-play history are kept / shown (1 = today).
  int get recentPlaysRetentionDays => _recentPlaysRetentionDays;
  int get cacheSizeBytes => _cacheSizeBytes;
  bool get autoPlayOnLaunch => _autoPlayOnLaunch;
  LocalSongSort get localSongSort => _localSongSort;
  AlbumSort get albumSort => _albumSort;
  ArtistSort get artistSort => _artistSort;
  WidgetStyle get widgetStyle => _widgetStyle;
  WidgetSizePreset get widgetSize => _widgetSize;
  int get widgetWidthCells => _widgetWidthCells;
  int get widgetHeightCells => _widgetHeightCells;
  double get widgetControlScale => _widgetControlScale;
  bool get queueDuplicateCheck => _queueDuplicateCheck;
  QueueDuplicatePolicy get queueDuplicatePolicy => _queueDuplicatePolicy;
  MiniPlayerStyle get miniPlayerStyle => _miniPlayerStyle;
  double get miniPlayerControlScale => _miniPlayerControlScale;
  int get loadTimeoutSeconds => _loadTimeoutSeconds;
  bool get autoRetryOnTimeout => _autoRetryOnTimeout;
  bool get allowPlayWithOtherMusic => _allowPlayWithOtherMusic;
  bool get desktopLyricEnabled => _desktopLyricEnabled;
  double get desktopLyricFontSize => _desktopLyricFontSize;
  int get desktopLyricMaxLines => _desktopLyricMaxLines;
  int get desktopLyricColor => _desktopLyricColor;
  int get desktopLyricAccentColor => _desktopLyricAccentColor;
  LyricAlignH get desktopLyricAlignH => _desktopLyricAlignH;
  LyricAlignV get desktopLyricAlignV => _desktopLyricAlignV;
  List<CustomTheme> get customThemes => List.unmodifiable(_customThemes);
  String? get customThemeId => _customThemeId;
  CustomTheme? get activeCustomTheme {
    final id = _customThemeId;
    if (id == null) return null;
    for (final t in _customThemes) {
      if (t.id == id) return t;
    }
    return null;
  }

  bool get errorLogEnabled => _errorLogEnabled;
  bool get isLoaded => _loaded;

  /// Resolved widget dimensions in launcher cells.
  (int, int) get widgetCells => _widgetSize.cells ?? (_widgetWidthCells, _widgetHeightCells);

  /// Whether the dark palette should be used for the given platform brightness.
  bool isDark(Brightness platformBrightness) {
    switch (_themeMode) {
      case AppThemeMode.system:
        return platformBrightness == Brightness.dark;
      case AppThemeMode.light:
        return false;
      case AppThemeMode.dark:
        return true;
    }
  }

  /// Pushes the current appearance into the global palette.
  void applyTheme(Brightness platformBrightness) {
    final custom = activeCustomTheme;
    if (custom != null) {
      AppColors.applyCustom(custom);
      return;
    }
    AppColors.apply(dark: isDark(platformBrightness), accentId: _accentId);
  }

  Future<void> init() async {
    final db = await _requireDb();
    var raw = await db.readKv('settings');
    Map<String, dynamic>? data;
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) data = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    // One-time migration from the legacy settings.json.
    var migratedFromLegacy = false;
    if (data == null) {
      data = await storage.readMap('settings.json');
      migratedFromLegacy = data != null;
    }
    final loaded = data;
    if (loaded != null) {
      _themeMode = AppThemeMode.values.firstWhere(
        (e) => e.name == loaded['themeMode']?.toString(),
        orElse: () => AppThemeMode.dark,
      );
      final accent = loaded['accentId']?.toString() ?? 'purple';
      _accentId = kAppAccents.any((a) => a.id == accent) ? accent : 'purple';
      _lyricAnimationEnabled = loaded['lyricAnimationEnabled'] != false;
      final style = loaded['lyricStyle']?.toString();
      _lyricStyle = LyricAnimationStyle.values.firstWhere((e) => e.name == style, orElse: () => LyricAnimationStyle.focus);
      _eqEnabled = loaded['eqEnabled'] == true;
      _eqPreset = loaded['eqPreset']?.toString() ?? 'flat';
      final rawGains = loaded['eqGains'];
      if (rawGains is List && rawGains.length == kEqBandFrequencies.length) {
        _eqGains = rawGains.map((e) => (e as num).toDouble()).toList();
      } else {
        _eqGains = List<double>.filled(kEqBandFrequencies.length, 0);
      }
      if (_eqPreset != 'custom') {
        _eqGains = eqCurveForPreset(_eqPreset, _eqGains);
      }
      final dir = loaded['downloadDir']?.toString();
      _downloadDir = (dir == null || dir.isEmpty) ? null : dir;
      final policy = loaded['failurePolicy']?.toString();
      _failurePolicy = FailurePolicy.values.firstWhere((e) => e.name == policy, orElse: () => FailurePolicy.autoSkip);
      final interruption = loaded['interruptionPolicy']?.toString();
      _interruptionPolicy = InterruptionPolicy.values.firstWhere(
        (e) => e.name == interruption,
        orElse: () => InterruptionPolicy.pauseAndResume,
      );
      _serverUrl = (loaded['serverUrl']?.toString() ?? '').trim();
      _immersivePlayback = loaded['immersivePlayback'] == true;
      final immersiveAnim = loaded['immersiveAnimation']?.toString();
      _immersiveAnimationStyle = ImmersiveAnimationStyle.values.firstWhere(
        (e) => e.name == immersiveAnim,
        orElse: () => ImmersiveAnimationStyle.off,
      );
      _emotionVisualizerEnabled = loaded['emotionVisualizerEnabled'] == true;
      _mediaNotificationEnabled = loaded['mediaNotificationEnabled'] != false;
      _cacheSizeBytes = (loaded['cacheSizeBytes'] as num?)?.toInt() ?? (1024 * 1024 * 1024);
      _autoPlayOnLaunch = loaded['autoPlayOnLaunch'] == true;
      _localSongSort = LocalSongSort.values.firstWhere(
        (e) => e.name == loaded['localSongSort']?.toString(),
        orElse: () => LocalSongSort.addedAt,
      );
      _albumSort = AlbumSort.values.firstWhere(
        (e) => e.name == loaded['albumSort']?.toString(),
        orElse: () => AlbumSort.title,
      );
      _artistSort = ArtistSort.values.firstWhere(
        (e) => e.name == loaded['artistSort']?.toString(),
        orElse: () => ArtistSort.name,
      );
      _widgetStyle = WidgetStyle.values.firstWhere(
        (e) => e.name == loaded['widgetStyle']?.toString(),
        orElse: () => WidgetStyle.classic,
      );
      _widgetSize = WidgetSizePreset.values.firstWhere(
        (e) => e.name == loaded['widgetSize']?.toString(),
        orElse: () => WidgetSizePreset.medium,
      );
      _widgetWidthCells = ((loaded['widgetWidthCells'] as num?)?.toInt() ?? 4).clamp(2, 5);
      _widgetHeightCells = ((loaded['widgetHeightCells'] as num?)?.toInt() ?? 2).clamp(2, 4);
      _widgetControlScale = ((loaded['widgetControlScale'] as num?)?.toDouble() ?? 1.0).clamp(0.8, 1.35);
      _queueDuplicateCheck = loaded['queueDuplicateCheck'] != false;
      _queueDuplicatePolicy = QueueDuplicatePolicy.values.firstWhere(
        (e) => e.name == loaded['queueDuplicatePolicy']?.toString(),
        orElse: () => QueueDuplicatePolicy.keepNewest,
      );
      _miniPlayerStyle = MiniPlayerStyle.values.firstWhere(
        (e) => e.name == loaded['miniPlayerStyle']?.toString(),
        orElse: () => MiniPlayerStyle.glass,
      );
      _miniPlayerControlScale = ((loaded['miniPlayerControlScale'] as num?)?.toDouble() ?? 1.0).clamp(0.8, 1.4);
      _loadTimeoutSeconds = ((loaded['loadTimeoutSeconds'] as num?)?.toInt() ?? kDefaultLoadTimeoutSeconds)
          .clamp(kMinLoadTimeoutSeconds, kMaxLoadTimeoutSeconds);
      _autoRetryOnTimeout = loaded['autoRetryOnTimeout'] != false;
      _allowPlayWithOtherMusic = loaded['allowPlayWithOtherMusic'] == true;
      _desktopLyricEnabled = loaded['desktopLyricEnabled'] == true;
      _desktopLyricFontSize = ((loaded['desktopLyricFontSize'] as num?)?.toDouble() ?? 22)
          .clamp(kMinDesktopLyricFontSize, kMaxDesktopLyricFontSize);
      _desktopLyricMaxLines = ((loaded['desktopLyricMaxLines'] as num?)?.toInt() ?? 2)
          .clamp(kMinDesktopLyricMaxLines, kMaxDesktopLyricMaxLines);
      _desktopLyricColor = (loaded['desktopLyricColor'] as num?)?.toInt() ?? 0xFFFFFFFF;
      _desktopLyricAccentColor = (loaded['desktopLyricAccentColor'] as num?)?.toInt() ?? 0xFF9B83F5;
      _desktopLyricAlignH = LyricAlignH.values.firstWhere(
        (e) => e.name == loaded['desktopLyricAlignH']?.toString(),
        orElse: () => LyricAlignH.center,
      );
      _desktopLyricAlignV = LyricAlignV.values.firstWhere(
        (e) => e.name == loaded['desktopLyricAlignV']?.toString(),
        orElse: () => LyricAlignV.center,
      );
      _errorLogEnabled = loaded['errorLogEnabled'] == true;
      if (loaded['atomicIslandEnabled'] is bool) {
        _atomicIslandEnabled = loaded['atomicIslandEnabled'] == true;
      }
      _recentPlaysRetentionDays = ((loaded['recentPlaysRetentionDays'] as num?)?.toInt() ?? 1).clamp(1, 30);
      final themesRaw = loaded['customThemes'];
      if (themesRaw is List) {
        final list = <CustomTheme>[];
        for (final raw in themesRaw) {
          if (raw is Map) {
            final t = CustomTheme.fromJson(Map<String, dynamic>.from(raw));
            if (t != null) list.add(t);
          }
        }
        _customThemes = list;
      }
      final activeId = loaded['customThemeId']?.toString();
      _customThemeId = (activeId != null && activeId.isNotEmpty && _customThemes.any((t) => t.id == activeId)) ? activeId : null;
    }
    _loaded = true;
    notifyListeners();
    // Avoid rewriting the settings row on every launch; only persist when
    // migrating legacy settings.json so the migrated values are kept in SQLite.
    if (migratedFromLegacy) await _persist();
  }

  Future<void> _persist() async {
    final db = await _requireDb();
    await db.writeKv('settings', jsonEncode({
      'version': 5,
      'themeMode': _themeMode.name,
      'accentId': _accentId,
      'lyricAnimationEnabled': _lyricAnimationEnabled,
      'lyricStyle': _lyricStyle.name,
      'eqEnabled': _eqEnabled,
      'eqPreset': _eqPreset,
      'eqGains': _eqGains,
      'downloadDir': _downloadDir ?? '',
      'failurePolicy': _failurePolicy.name,
      'interruptionPolicy': _interruptionPolicy.name,
      'serverUrl': _serverUrl,
      'immersivePlayback': _immersivePlayback,
      'immersiveAnimation': _immersiveAnimationStyle.name,
      'emotionVisualizerEnabled': _emotionVisualizerEnabled,
      'mediaNotificationEnabled': _mediaNotificationEnabled,
      'cacheSizeBytes': _cacheSizeBytes,
      'autoPlayOnLaunch': _autoPlayOnLaunch,
      'localSongSort': _localSongSort.name,
      'albumSort': _albumSort.name,
      'artistSort': _artistSort.name,
      'widgetStyle': _widgetStyle.name,
      'widgetSize': _widgetSize.name,
      'widgetWidthCells': _widgetWidthCells,
      'widgetHeightCells': _widgetHeightCells,
      'widgetControlScale': _widgetControlScale,
      'queueDuplicateCheck': _queueDuplicateCheck,
      'queueDuplicatePolicy': _queueDuplicatePolicy.name,
      'miniPlayerStyle': _miniPlayerStyle.name,
      'miniPlayerControlScale': _miniPlayerControlScale,
      'loadTimeoutSeconds': _loadTimeoutSeconds,
      'autoRetryOnTimeout': _autoRetryOnTimeout,
      'allowPlayWithOtherMusic': _allowPlayWithOtherMusic,
      'desktopLyricEnabled': _desktopLyricEnabled,
      'desktopLyricFontSize': _desktopLyricFontSize,
      'desktopLyricMaxLines': _desktopLyricMaxLines,
      'desktopLyricColor': _desktopLyricColor,
      'desktopLyricAccentColor': _desktopLyricAccentColor,
      'desktopLyricAlignH': _desktopLyricAlignH.name,
      'desktopLyricAlignV': _desktopLyricAlignV.name,
      'errorLogEnabled': _errorLogEnabled,
      'atomicIslandEnabled': _atomicIslandEnabled,
      'recentPlaysRetentionDays': _recentPlaysRetentionDays,
      'customThemes': _customThemes.map((t) => t.toJson()).toList(),
      'customThemeId': _customThemeId ?? '',
    }));
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    if (_themeMode == mode && _customThemeId == null) return;
    _themeMode = mode;
    // Choosing a built-in mode leaves any custom theme.
    _customThemeId = null;
    notifyListeners();
    await _persist();
  }

  Future<void> setAccentId(String id) async {
    if (!kAppAccents.any((a) => a.id == id)) return;
    if (_accentId == id && _customThemeId == null) return;
    _accentId = id;
    _customThemeId = null;
    notifyListeners();
    await _persist();
  }

  // ---------------------------------------------------------- Custom themes
  Future<void> saveAndApplyCustomTheme(CustomTheme theme) async {
    final idx = _customThemes.indexWhere((t) => t.id == theme.id);
    if (idx >= 0) {
      _customThemes[idx] = theme;
    } else {
      _customThemes.add(theme);
    }
    _customThemeId = theme.id;
    notifyListeners();
    await _persist();
  }

  Future<void> applyCustomTheme(String? id) async {
    if (id != null && !_customThemes.any((t) => t.id == id)) return;
    if (_customThemeId == id) return;
    _customThemeId = id;
    notifyListeners();
    await _persist();
  }

  Future<void> deleteCustomTheme(String id) async {
    _customThemes.removeWhere((t) => t.id == id);
    if (_customThemeId == id) _customThemeId = null;
    notifyListeners();
    await _persist();
  }

  /// Imports custom themes from a backup JSON payload (list of theme maps or
  /// a `{themes: [...], activeId: ...}` envelope). Existing themes with the
  /// same id are replaced.
  Future<int> importCustomThemes(List<CustomTheme> themes, {String? activeId}) async {
    var imported = 0;
    for (final t in themes) {
      final idx = _customThemes.indexWhere((e) => e.id == t.id);
      if (idx >= 0) {
        _customThemes[idx] = t;
      } else {
        _customThemes.add(t);
      }
      imported++;
    }
    if (activeId != null && _customThemes.any((t) => t.id == activeId)) {
      _customThemeId = activeId;
    }
    if (imported > 0) {
      notifyListeners();
      await _persist();
    }
    return imported;
  }

  // ---------------------------------------------------------- Desktop lyric
  Future<void> setDesktopLyricEnabled(bool value) async {
    if (_desktopLyricEnabled == value) return;
    _desktopLyricEnabled = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setDesktopLyricFontSize(double value) async {
    final clamped = value.clamp(kMinDesktopLyricFontSize, kMaxDesktopLyricFontSize).toDouble();
    if ((_desktopLyricFontSize - clamped).abs() < 0.01) return;
    _desktopLyricFontSize = clamped;
    notifyListeners();
    await _persist();
  }

  Future<void> setDesktopLyricMaxLines(int value) async {
    final clamped = value.clamp(kMinDesktopLyricMaxLines, kMaxDesktopLyricMaxLines);
    if (_desktopLyricMaxLines == clamped) return;
    _desktopLyricMaxLines = clamped;
    notifyListeners();
    await _persist();
  }

  Future<void> setDesktopLyricColor(int argb) async {
    if (_desktopLyricColor == argb) return;
    _desktopLyricColor = argb;
    notifyListeners();
    await _persist();
  }

  Future<void> setDesktopLyricAccentColor(int argb) async {
    if (_desktopLyricAccentColor == argb) return;
    _desktopLyricAccentColor = argb;
    notifyListeners();
    await _persist();
  }

  Future<void> setDesktopLyricAlignH(LyricAlignH value) async {
    if (_desktopLyricAlignH == value) return;
    _desktopLyricAlignH = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setDesktopLyricAlignV(LyricAlignV value) async {
    if (_desktopLyricAlignV == value) return;
    _desktopLyricAlignV = value;
    notifyListeners();
    await _persist();
  }

  // ----------------------------------------------------------- Recent history
  /// Sets how many calendar days of recent plays are kept (1 = today only).
  Future<void> setRecentPlaysRetentionDays(int days) async {
    final next = days.clamp(1, 30);
    if (_recentPlaysRetentionDays == next) return;
    _recentPlaysRetentionDays = next;
    notifyListeners();
    await _persist();
  }

  // ------------------------------------------------------------ Atomic island
  Future<void> setAtomicIslandEnabled(bool value) async {
    if (_atomicIslandEnabled == value) return;
    _atomicIslandEnabled = value;
    notifyListeners();
    await _persist();
  }

  // ------------------------------------------------------------- Error logs
  Future<void> setErrorLogEnabled(bool value) async {
    if (_errorLogEnabled == value) return;
    _errorLogEnabled = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setLyricAnimationEnabled(bool enabled) async {
    if (_lyricAnimationEnabled == enabled) return;
    _lyricAnimationEnabled = enabled;
    notifyListeners();
    await _persist();
  }

  Future<void> setLyricStyle(LyricAnimationStyle style) async {
    if (_lyricStyle == style) return;
    _lyricStyle = style;
    notifyListeners();
    await _persist();
  }

  Future<void> setEqEnabled(bool enabled) async {
    _eqEnabled = enabled;
    notifyListeners();
    await _persist();
  }

  Future<void> setEqPreset(String id) async {
    _eqPreset = id;
    if (id != 'custom') {
      _eqGains = eqCurveForPreset(id, const []);
    }
    notifyListeners();
    await _persist();
  }

  /// Updates a canonical band; switches the preset to "custom".
  Future<void> setEqBandGain(int bandIndex, double gain) async {
    if (bandIndex < 0 || bandIndex >= kEqBandFrequencies.length) return;
    final next = List<double>.from(eqCurve);
    next[bandIndex] = gain.clamp(-12.0, 12.0);
    _eqGains = next;
    _eqPreset = 'custom';
    notifyListeners();
    await _persist();
  }

  Future<void> resetEq() async {
    _eqEnabled = false;
    _eqPreset = 'flat';
    _eqGains = List<double>.filled(kEqBandFrequencies.length, 0);
    notifyListeners();
    await _persist();
  }

  Future<void> setDownloadDir(String? dir) async {
    _downloadDir = (dir == null || dir.trim().isEmpty) ? null : dir.trim();
    notifyListeners();
    await _persist();
  }

  Future<void> setFailurePolicy(FailurePolicy policy) async {
    if (_failurePolicy == policy) return;
    _failurePolicy = policy;
    notifyListeners();
    await _persist();
  }

  Future<void> setInterruptionPolicy(InterruptionPolicy policy) async {
    if (_interruptionPolicy == policy) return;
    _interruptionPolicy = policy;
    notifyListeners();
    await _persist();
  }

  Future<void> setServerUrl(String url) async {
    var cleaned = url.trim();
    while (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    if (cleaned == _serverUrl) return;
    _serverUrl = cleaned;
    notifyListeners();
    await _persist();
  }

  Future<void> setImmersiveAnimationStyle(ImmersiveAnimationStyle style) async {
    if (_immersiveAnimationStyle == style) return;
    _immersiveAnimationStyle = style;
    notifyListeners();
    await _persist();
  }

  Future<void> setImmersivePlayback(bool enabled) async {
    if (_immersivePlayback == enabled) return;
    _immersivePlayback = enabled;
    notifyListeners();
    await _persist();
  }

  Future<void> setEmotionVisualizerEnabled(bool enabled) async {
    if (_emotionVisualizerEnabled == enabled) return;
    _emotionVisualizerEnabled = enabled;
    notifyListeners();
    await _persist();
  }

  Future<void> setMediaNotificationEnabled(bool enabled) async {
    if (_mediaNotificationEnabled == enabled) return;
    _mediaNotificationEnabled = enabled;
    notifyListeners();
    await _persist();
  }

  Future<void> setCacheSizeBytes(int bytes) async {
    final clamped = bytes.clamp(0, 16 * 1024 * 1024 * 1024);
    if (_cacheSizeBytes == clamped) return;
    _cacheSizeBytes = clamped;
    notifyListeners();
    await _persist();
  }

  Future<void> setAutoPlayOnLaunch(bool enabled) async {
    if (_autoPlayOnLaunch == enabled) return;
    _autoPlayOnLaunch = enabled;
    notifyListeners();
    await _persist();
  }

  Future<void> setLocalSongSort(LocalSongSort sort) async {
    if (_localSongSort == sort) return;
    _localSongSort = sort;
    notifyListeners();
    await _persist();
  }

  Future<void> setAlbumSort(AlbumSort sort) async {
    if (_albumSort == sort) return;
    _albumSort = sort;
    notifyListeners();
    await _persist();
  }

  Future<void> setArtistSort(ArtistSort sort) async {
    if (_artistSort == sort) return;
    _artistSort = sort;
    notifyListeners();
    await _persist();
  }

  Future<void> setWidgetStyle(WidgetStyle style) async {
    if (_widgetStyle == style) return;
    _widgetStyle = style;
    notifyListeners();
    await _persist();
  }

  Future<void> setWidgetSize(WidgetSizePreset size) async {
    if (_widgetSize == size) return;
    _widgetSize = size;
    final cells = size.cells;
    if (cells != null) {
      _widgetWidthCells = cells.$1;
      _widgetHeightCells = cells.$2;
    }
    notifyListeners();
    await _persist();
  }

  Future<void> setWidgetCustomCells(int width, int height) async {
    final w = width.clamp(2, 5);
    final h = height.clamp(2, 4);
    _widgetSize = WidgetSizePreset.custom;
    _widgetWidthCells = w;
    _widgetHeightCells = h;
    notifyListeners();
    await _persist();
  }

  Future<void> setWidgetControlScale(double scale) async {
    final clamped = scale.clamp(0.8, 1.35);
    if ((_widgetControlScale - clamped).abs() < 0.001) return;
    _widgetControlScale = clamped;
    notifyListeners();
    await _persist();
  }

  Future<void> setQueueDuplicateCheck(bool enabled) async {
    if (_queueDuplicateCheck == enabled) return;
    _queueDuplicateCheck = enabled;
    notifyListeners();
    await _persist();
  }

  Future<void> setQueueDuplicatePolicy(QueueDuplicatePolicy policy) async {
    if (_queueDuplicatePolicy == policy) return;
    _queueDuplicatePolicy = policy;
    notifyListeners();
    await _persist();
  }

  Future<void> setMiniPlayerStyle(MiniPlayerStyle style) async {
    if (_miniPlayerStyle == style) return;
    _miniPlayerStyle = style;
    notifyListeners();
    await _persist();
  }

  Future<void> setMiniPlayerControlScale(double scale) async {
    final clamped = double.parse(scale.clamp(0.8, 1.4).toStringAsFixed(2));
    if ((_miniPlayerControlScale - clamped).abs() < 0.001) return;
    _miniPlayerControlScale = clamped;
    notifyListeners();
    await _persist();
  }

  Future<void> setLoadTimeoutSeconds(int seconds) async {
    final clamped = seconds.clamp(kMinLoadTimeoutSeconds, kMaxLoadTimeoutSeconds);
    if (_loadTimeoutSeconds == clamped) return;
    _loadTimeoutSeconds = clamped;
    notifyListeners();
    await _persist();
  }

  Future<void> setAutoRetryOnTimeout(bool value) async {
    if (_autoRetryOnTimeout == value) return;
    _autoRetryOnTimeout = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setAllowPlayWithOtherMusic(bool value) async {
    if (_allowPlayWithOtherMusic == value) return;
    _allowPlayWithOtherMusic = value;
    notifyListeners();
    await _persist();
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
    final s = _database;
    _database = null;
    await s?.close();
  }

}
