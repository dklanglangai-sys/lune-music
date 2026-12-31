import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridge for the Android "原子岛" setting.
///
/// System islands (OriginOS 原子岛 / ColorOS 流体云 / HyperOS 超级岛 / MagicOS
/// 灵动胶囊 / One UI Now Bar …) are rendered by the system from the standard
/// `MediaSession` + media notification — apps cannot and must not draw their
/// own imitation. This bridge only asks the native side whether the running
/// ROM exposes such a system capability; the playback data itself is published
/// through `NowPlayingBridge` (`atomicIsland` flag) when the user turns the
/// feature on. The feature is off by default.
class AtomicIslandService {
  AtomicIslandService._();

  static const MethodChannel _channel = MethodChannel('com.lune.music/lifecycle');

  static bool get isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool? _supported;

  /// True when the native side reports a built-in system island/live-capsule
  /// capability for media playback. The result is cached for the session.
  static Future<bool> isSupported() async {
    final cached = _supported;
    if (cached != null) return cached;
    if (!isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('supportsAtomicIsland');
      final value = res ?? false;
      // Only cache a real answer from the native channel; a missing handler
      // (e.g. unit tests) must not poison later checks.
      _supported = value;
      return value;
    } catch (_) {
      return false;
    }
  }

  @visibleForTesting
  static void resetForTest() {
    _supported = null;
  }
}
