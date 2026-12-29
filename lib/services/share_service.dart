import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Bridges to Android's ACTION_SEND chooser so generated playlist files and
/// song info can be sent straight to WeChat, QQ and other installed apps.
class LuneShareService {
  static const MethodChannel _channel = MethodChannel('com.lune.music/share');

  /// Opens the system share sheet. Returns true when the share was launched.
  static Future<bool> share({
    String? text,
    String? subject,
    String? filePath,
    String? mimeType,
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>('share', {
        'text': text ?? '',
        'subject': subject ?? '',
        'filePath': filePath ?? '',
        'mimeType': mimeType ?? '',
      });
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Removes cached share files (called after a share sheet closes).
  static Future<void> cleanup() async {
    try {
      await _channel.invokeMethod<void>('cleanup');
    } catch (_) {}
    try {
      final dir = await tempShareDir();
      if (await dir.exists()) {
        await for (final entity in dir.list()) {
          if (entity is File) {
            await entity.delete();
          }
        }
      }
    } catch (_) {}
  }

  /// Directory corresponding to Android `cacheDir/share`, exposed by FileProvider.
  static Future<Directory> tempShareDir() async {
    final base = await getTemporaryDirectory();
    return Directory(p.join(base.path, 'share'));
  }

  /// Writes a shareable file into the cache share directory, clearing stale
  /// temporary files first so no junk accumulates.
  static Future<File> writeTempShareFile(String fileName, String content) async {
    final dir = await tempShareDir();
    if (!await dir.exists()) await dir.create(recursive: true);
    await for (final entity in dir.list()) {
      if (entity is File) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }
    final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final file = File(p.join(dir.path, safeName));
    await file.writeAsString(content, flush: true);
    return file;
  }
}
