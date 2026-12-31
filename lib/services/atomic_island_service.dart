import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Small bridge for the Android "原子岛" (floating playback capsule) feature:
/// support detection, overlay permission helpers. Rendering and updates are
/// driven by the media session channel (`NowPlayingBridge` payload).
class AtomicIslandService {
  AtomicIslandService._();

  static const MethodChannel _channel = MethodChannel('com.lune.music/lifecycle');

  static bool get isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// True when the running system supports the overlay capsule.
  static Future<bool> isSupported() async {
    if (!isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('supportsAtomicIsland');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> hasOverlayPermission() async {
    if (!isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('hasOverlayPermission');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openOverlayPermissionSettings() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openOverlayPermission');
    } catch (_) {}
  }
}
