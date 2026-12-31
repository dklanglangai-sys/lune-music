import 'package:flutter/services.dart';

/// Static application metadata shared by the About page, settings and logs.
class AppInfo {
  static const String name = 'LuneMusic';
  static const String displayName = 'Lune';
  static const String version = '5.9.0';
  static const String slogan = 'Feel the music. Live the moment.';
  static const String repoUrl = 'https://github.com/dklanglangai-sys/lune-music';
  static const String repoLabel = 'github.com/dklanglangai-sys/lune-music';
  static const String issuesUrl = 'https://github.com/dklanglangai-sys/lune-music/issues';
}

/// Reads Android system properties from the native side (best-effort).
class SystemInfo {
  static const MethodChannel _channel = MethodChannel('com.lune.music/lifecycle');

  /// Keys: `androidRelease`, `sdkInt`, `model`, `manufacturer`.
  static Future<Map<String, String>> load() async {
    try {
      final res = await _channel.invokeMethod<Map<Object?, Object?>>('systemInfo');
      if (res == null) return const {};
      return {
        for (final e in res.entries) e.key.toString(): e.value?.toString() ?? '',
      };
    } catch (_) {
      return const {};
    }
  }
}
