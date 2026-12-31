import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/app_settings.dart';
import '../theme/app_theme.dart';
import 'desktop_lyric_service.dart';
import 'library_controller.dart';
import 'player_controller.dart';
import 'settings_controller.dart';

/// Bridges playback state to the Android media session (notification shade,
/// lock screen, Bluetooth / headset buttons) and the home-screen widget.
///
/// All methods are safe to call on other platforms and in tests: the platform
/// channel simply reports itself as unavailable.
class MediaSessionService {
  MediaSessionService._();

  static final MediaSessionService instance = MediaSessionService._();

  static const MethodChannel _channel = MethodChannel('com.lune.music/media_session');

  bool _initialized = false;
  bool _permissionRequested = false;
  bool _permissionGranted = true;
  Map<String, Object?>? _pendingPayload;

  /// Invoked when the user presses play on a headset or lock-screen control.
  void Function()? onPlay;
  void Function()? onPause;
  void Function()? onTogglePlayPause;
  void Function()? onNext;
  void Function()? onPrevious;
  void Function()? onFavorite;
  void Function(Duration position)? onSeek;
  void Function()? onClose;
  /// Toggles desktop lyrics (the notification's "词" button).
  void Function()? onLyric;

  bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get hasNotificationPermission => _permissionGranted;

  /// Registers the native command handler and lets the native side flush any
  /// command that was queued while the app was cold-starting from a widget.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'command') return null;
      _handleCommand(call.arguments?.toString() ?? '');
      return null;
    });
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('ready');
    } catch (_) {}
  }

  void _handleCommand(String raw) {
    if (raw.isEmpty) return;
    if (raw.startsWith('seek:')) {
      final ms = int.tryParse(raw.substring('seek:'.length));
      if (ms != null) onSeek?.call(Duration(milliseconds: ms));
      return;
    }
    switch (raw) {
      case 'play':
        onPlay?.call();
        break;
      case 'pause':
        onPause?.call();
        break;
      case 'toggle':
        onTogglePlayPause?.call();
        break;
      case 'next':
        onNext?.call();
        break;
      case 'previous':
        onPrevious?.call();
        break;
      case 'favorite':
        onFavorite?.call();
        break;
      case 'close':
        onClose?.call();
        break;
      case 'lyric':
        onLyric?.call();
        break;
    }
  }

  /// Pushes the current track to the notification / lock screen / widget.
  Future<void> update({
    required String title,
    required String artist,
    String? album,
    String? artworkPath,
    String? artworkUrl,
    required bool isPlaying,
    required int positionMs,
    required int durationMs,
    bool isFavorite = false,
    bool keepAlive = false,
    bool desktopLyricEnabled = false,
    bool atomicIsland = false,
    List<Map<String, String>> queue = const [],
    int queueIndex = 0,
    int accentColor = 0xFF8B5CF6,
    WidgetStyle widgetStyle = WidgetStyle.classic,
    (int, int) widgetCells = (4, 2),
    double widgetControlScale = 1.0,
  }) async {
    if (!_isAndroid) return;
    if (!_initialized) await init();
    _pendingPayload = {
      'title': title,
      'artist': artist,
      'album': album ?? '',
      'artworkPath': artworkPath ?? '',
      'artworkUrl': artworkUrl ?? '',
      'isPlaying': isPlaying,
      'positionMs': positionMs,
      'durationMs': durationMs,
      'isFavorite': isFavorite,
      'keepAlive': keepAlive,
      'desktopLyricEnabled': desktopLyricEnabled,
      'atomicIsland': atomicIsland,
      if (atomicIsland) 'queue': queue,
      if (atomicIsland) 'queueIndex': queueIndex,
      'accentColor': accentColor,
      'widgetStyle': widgetStyle.name,
      'widgetWidthCells': widgetCells.$1,
      'widgetHeightCells': widgetCells.$2,
      'widgetControlScale': widgetControlScale,
    };
    if (!_permissionGranted) {
      if (!_permissionRequested) unawaited(_ensurePermission());
      return;
    }
    if (!_permissionRequested) unawaited(_ensurePermission());
    await _push();
  }

  Future<void> _push() async {
    final payload = _pendingPayload;
    if (payload == null || !_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('update', payload);
    } catch (_) {}
  }

  Future<void> _ensurePermission() async {
    if (_permissionRequested) return;
    _permissionRequested = true;
    try {
      var status = await Permission.notification.status;
      if (!status.isGranted) status = await Permission.notification.request();
      _permissionGranted = status.isGranted;
    } catch (_) {
      _permissionGranted = true;
    }
    if (_permissionGranted) await _push();
  }

  /// Explicitly asks for the Android 13+ notification permission. Returns
  /// whether notifications are allowed. [onDenied] fires when the user blocks
  /// the permission so the UI can explain how to re-enable it.
  Future<bool> requestPermission() async {
    if (!_isAndroid) return true;
    try {
      var status = await Permission.notification.status;
      if (!status.isGranted) status = await Permission.notification.request();
      _permissionGranted = status.isGranted;
      _permissionRequested = true;
      if (_permissionGranted) await _push();
      return _permissionGranted;
    } catch (_) {
      return true;
    }
  }

  /// Tells the native side to keep the process in the foreground with a
  /// partial wake lock while music is playing or being loaded. This keeps
  /// source lookups and audio streaming alive when the screen is off.
  Future<void> setKeepAlive(bool active) async {
    if (!_isAndroid) return;
    if (!_initialized) await init();
    try {
      await _channel.invokeMethod<void>('keepAlive', {'active': active});
    } catch (_) {}
  }

  /// Removes the notification and deactivates the media session.
  Future<void> clear() async {
    _pendingPayload = null;
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('clear');
    } catch (_) {}
  }

  /// Asks the launcher to pin the Lune widget at the requested style/size.
  /// Returns `requested`, `launcher_unsupported` or `unavailable`.
  Future<String> requestPinWidget({
    WidgetStyle style = WidgetStyle.classic,
    (int, int) cells = (4, 2),
  }) async {
    if (!_isAndroid) return 'unavailable';
    try {
      final result = await _channel.invokeMethod<String>('requestPinWidget', {
        'style': style.name,
        'widthCells': cells.$1,
        'heightCells': cells.$2,
      });
      return result ?? 'unavailable';
    } catch (_) {
      return 'unavailable';
    }
  }
}

/// Keeps [MediaSessionService] in sync with the player. Listens to
/// [PlayerController] (which notifies on every position tick) and only pushes
/// meaningful changes immediately; position-only refreshes are throttled.
class NowPlayingBridge {
  NowPlayingBridge({
    required this.player,
    required this.settings,
    this.library,
    MediaSessionService? service,
  }) : service = service ?? MediaSessionService.instance;

  final PlayerController player;
  final SettingsController settings;
  final LibraryController? library;
  final MediaSessionService service;

  String? _signature;
  String? _widgetSettingsSignature;
  bool _visible = false;
  bool _enabled = true;
  bool _keepAlive = false;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    _enabled = settings.mediaNotificationEnabled;
    service.onPlay = () {
      if (!player.isPlaying) unawaited(player.resume());
    };
    service.onPause = () {
      if (player.isPlaying) unawaited(player.pause());
    };
    service.onTogglePlayPause = () => unawaited(player.togglePlayPause());
    service.onNext = () => unawaited(player.next());
    service.onPrevious = () => unawaited(player.previous());
    service.onFavorite = () {
      final track = player.current;
      if (track != null && library != null) {
        library!.toggleFavorite(track);
      }
    };
    service.onSeek = (position) => unawaited(player.seek(position));
    service.onClose = () {
      if (player.isPlaying) unawaited(player.pause());
    };
    service.onLyric = () {
      // The "词" button on the playback card toggles desktop lyrics.
      final next = !settings.desktopLyricEnabled;
      unawaited(() async {
        await settings.setDesktopLyricEnabled(next);
        if (!next) return;
        final bridge = DesktopLyricBridge.instance;
        if (bridge == null) return;
        final granted = await bridge.hasPermission();
        if (!granted) await bridge.requestPermission();
      }());
    };
    player.addListener(_onPlayerChanged);
    settings.addListener(_onSettingsChanged);
    library?.addListener(_onPlayerChanged);
    _onPlayerChanged(force: true);
  }

  void dispose() {
    if (!_started) return;
    _started = false;
    player.removeListener(_onPlayerChanged);
    settings.removeListener(_onSettingsChanged);
    library?.removeListener(_onPlayerChanged);
    if (_keepAlive) {
      _keepAlive = false;
      unawaited(service.setKeepAlive(false));
    }
  }

  void _onSettingsChanged() {
    final widgetSig =
        '${settings.widgetStyle.name}|${settings.widgetCells.$1}x${settings.widgetCells.$2}|${settings.widgetControlScale}|${settings.desktopLyricEnabled}|${settings.atomicIslandEnabled}';
    final widgetChanged = widgetSig != _widgetSettingsSignature;
    _widgetSettingsSignature = widgetSig;
    final enabled = settings.mediaNotificationEnabled;
    if (enabled == _enabled) {
      if (widgetChanged) _onPlayerChanged(force: true);
      return;
    }
    _enabled = enabled;
    if (!enabled) {
      _visible = false;
      _signature = null;
      unawaited(service.clear());
      return;
    }
    _onPlayerChanged(force: true);
  }

  void _syncKeepAlive() {
    // Keep the foreground service / wake lock alive while audio is playing or
    // a track is being loaded, regardless of the notification setting.
    final want = player.isPlaying || player.isLoading;
    if (want == _keepAlive) return;
    _keepAlive = want;
    unawaited(service.setKeepAlive(want));
  }

  void _onPlayerChanged({bool force = false}) {
    _syncKeepAlive();
    if (!_enabled) {
      if (_visible) {
        _visible = false;
        _signature = null;
        unawaited(service.clear());
      }
      return;
    }
    final track = player.current;
    if (track == null) {
      if (_visible) {
        _visible = false;
        _signature = null;
        unawaited(service.clear());
      }
      return;
    }
    final artworkPath = track.coverPath;
    final resolvedUrl = player.resolved?.artworkUrl;
    final artworkUrl = (track.artworkUrl?.trim().isNotEmpty ?? false)
        ? track.artworkUrl!.trim()
        : ((resolvedUrl?.trim().isNotEmpty ?? false) ? resolvedUrl!.trim() : null);
    final atomicIsland = settings.atomicIslandEnabled;
    final signature = [
      track.id,
      track.title,
      track.displayArtist,
      track.displayAlbum,
      player.isPlaying,
      player.isLoading,
      library?.isFavorite(track.id) ?? false,
      settings.desktopLyricEnabled,
      atomicIsland,
      if (atomicIsland) '${player.queue.length}@${player.currentIndex}',
      artworkPath ?? '',
      artworkUrl ?? '',
    ].join('|');
    // Only push when something visible actually changed; position ticks used
    // to rebuild the native notification every 1.5s during playback.
    if (!force && signature == _signature) return;
    _signature = signature;
    _visible = true;
    unawaited(service.update(
      title: track.title,
      artist: track.displayArtist,
      album: track.displayAlbum,
      artworkPath: artworkPath,
      artworkUrl: artworkUrl,
      isPlaying: player.isPlaying,
      positionMs: player.position.inMilliseconds,
      durationMs: player.duration.inMilliseconds,
      isFavorite: library?.isFavorite(track.id) ?? false,
      keepAlive: player.isPlaying || player.isLoading,
      desktopLyricEnabled: settings.desktopLyricEnabled,
      atomicIsland: atomicIsland,
      queue: atomicIsland
          ? [
              for (final t in player.queue.take(40))
                {'id': t.id, 'title': t.title, 'artist': t.displayArtist},
            ]
          : const [],
      queueIndex: player.currentIndex,
      accentColor: _argb(AppColors.accent),
      widgetStyle: settings.widgetStyle,
      widgetCells: settings.widgetCells,
      widgetControlScale: settings.widgetControlScale,
    ));
  }

  static int _argb(Color color) {
    final a = (color.a * 255).round().clamp(0, 255).toInt();
    final r = (color.r * 255).round().clamp(0, 255).toInt();
    final g = (color.g * 255).round().clamp(0, 255).toInt();
    final b = (color.b * 255).round().clamp(0, 255).toInt();
    return (a << 24) | (r << 16) | (g << 8) | b;
  }
}
