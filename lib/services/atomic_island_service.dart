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

  /// True when the native side reports a built-in system island/live-capsule
  /// capability for media playback.
  static Future<bool> isSupported() async {
    if (!isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('supportsAtomicIsland');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }
}
