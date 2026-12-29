import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps the Flutter engine and audio playback alive when the user presses the
/// system Back button on the home page: instead of finishing the Activity, the
/// Android task is moved to the background. The process is only terminated when
/// the user explicitly swipes the app away from recent tasks.
class AppBackgroundService {
  AppBackgroundService._();

  static const MethodChannel _channel = MethodChannel('com.lune.music/lifecycle');

  static bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Returns true when the app was successfully sent to the background.
  static Future<bool> moveToBackground() async {
    if (!_isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('moveTaskToBack');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}
