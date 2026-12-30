import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../utils/lyric_parser.dart';
import 'player_controller.dart';
import 'settings_controller.dart';

/// Pushes the current lyric lines + display settings to the native Android
/// desktop lyric overlay (`LuneDesktopLyricService`), which draws them above
/// other apps using a system overlay window.
class DesktopLyricBridge {
  DesktopLyricBridge({required this.player, required this.settings});

  static const MethodChannel _channel = MethodChannel('com.lune.music/desktop_lyric');

  /// Global accessor used by the desktop lyric settings page to query /
  /// request the overlay permission.
  static DesktopLyricBridge? instance;

  final PlayerController player;
  final SettingsController settings;

  bool _permission = false;
  bool _started = false;
  bool _supported = true;
  String _lastSignature = '';
  String? _raw;
  String? _trans;
  List<LyricLine> _lines = const [];

  bool get hasOverlayPermission => _permission;
  bool get supported => _supported;

  Future<void> init() async {
    instance = this;
    if (defaultTargetPlatform != TargetPlatform.android) {
      _supported = false;
    } else {
      await hasPermission();
    }
    player.addListener(_sync);
    settings.addListener(_sync);
    _started = true;
    _sync(force: true);
  }

  Future<bool> hasPermission() async {
    if (!_supported) return false;
    try {
      final res = await _channel.invokeMethod<bool>('hasPermission');
      _permission = res == true;
    } on MissingPluginException {
      _supported = false;
      _permission = false;
    } catch (_) {}
    return _permission;
  }

  Future<void> requestPermission() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('openPermissionSettings');
    } catch (_) {}
  }

  /// Called when the app returns to foreground (user may have just granted the
  /// overlay permission in system settings).
  Future<void> onResume() async {
    final had = _permission;
    await hasPermission();
    if (_permission != had) _lastSignature = '';
    _sync(force: true);
  }

  void _sync({bool force = false}) {
    if (!_started || !_supported) return;
    if (!settings.desktopLyricEnabled) {
      _hideOnce();
      return;
    }
    if (!_permission) return;
    final track = player.current;
    if (track == null) {
      _hideOnce();
      return;
    }
    if (player.lyric != _raw || player.translation != _trans) {
      _raw = player.lyric;
      _trans = player.translation;
      _lines = parseLyric(_raw, translation: _trans);
    }
    final maxLines = settings.desktopLyricMaxLines.clamp(1, 5);
    final List<String> lines;
    if (_lines.isEmpty) {
      final artist = track.displayArtist.trim();
      lines = [artist.isEmpty || artist == '未知歌手' ? track.title : '${track.title} - $artist'];
    } else {
      final active = activeLyricIndex(_lines, player.position).clamp(0, _lines.length - 1);
      final end = (active + maxLines).clamp(active + 1, _lines.length);
      final slice = _lines.sublist(active, end).map((l) => l.text.trim()).where((t) => t.isNotEmpty).toList();
      lines = slice.isEmpty ? [track.title] : slice;
    }
    final args = <String, dynamic>{
      'lines': lines,
      'activeIndex': 0,
      'fontSize': settings.desktopLyricFontSize,
      'textColor': settings.desktopLyricColor,
      'accentColor': settings.desktopLyricAccentColor,
      'alignH': settings.desktopLyricAlignH.name,
      'alignV': settings.desktopLyricAlignV.name,
    };
    final sig = jsonEncode(args);
    if (!force && sig == _lastSignature) return;
    _lastSignature = sig;
    unawaited(_update(args));
  }

  void _hideOnce() {
    if (_lastSignature == 'hidden') return;
    _lastSignature = 'hidden';
    unawaited(_hide());
  }

  Future<void> _update(Map<String, dynamic> args) async {
    try {
      await _channel.invokeMethod<void>('update', args);
    } on MissingPluginException {
      _supported = false;
    } catch (_) {}
  }

  Future<void> _hide() async {
    try {
      await _channel.invokeMethod<void>('hide');
    } on MissingPluginException {
      _supported = false;
    } catch (_) {}
  }

  void dispose() {
    player.removeListener(_sync);
    settings.removeListener(_sync);
    if (instance == this) instance = null;
  }
}
