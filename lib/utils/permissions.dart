import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

/// Requests the permissions needed to write to public folders such as
/// /storage/emulated/0/Music on Android.
///
/// Android 10 uses `requestLegacyExternalStorage` (see AndroidManifest.xml);
/// Android 11+ (API 30+) requires the special "All files access"
/// (MANAGE_EXTERNAL_STORAGE) permission, which the legacy
/// [Permission.storage] request cannot grant.
Future<bool> ensureStoragePermission() async {
  if (!Platform.isAndroid) return true;
  try {
    if (await Permission.manageExternalStorage.isGranted) return true;
    final manage = await Permission.manageExternalStorage.request();
    if (manage.isGranted) return true;
  } catch (_) {}
  try {
    if (await Permission.storage.isGranted) return true;
    final s = await Permission.storage.request();
    return s.isGranted;
  } catch (_) {
    return false;
  }
}

/// Opens the system settings screen where "All files access" can be enabled.
Future<bool> openManageExternalStorageSettings() async {
  if (!Platform.isAndroid) return false;
  try {
    return await openAppSettings();
  } catch (_) {
    return false;
  }
}

/// Requests audio/storage read permission on Android. Returns true when the
/// app may scan public music folders.
Future<bool> ensureAudioPermission() async {
  if (!Platform.isAndroid) return true;
  try {
    if (await Permission.audio.isGranted) return true;
    final audio = await Permission.audio.request();
    if (audio.isGranted) return true;
  } catch (_) {}
  try {
    if (await Permission.storage.isGranted) return true;
    final storage = await Permission.storage.request();
    if (storage.isGranted) return true;
    if (storage.isPermanentlyDenied || storage.isRestricted) {
      // Fall through to the boolean result; the caller explains what to do.
    }
  } catch (_) {}
  try {
    if (await Permission.mediaLibrary.isGranted) return true;
  } catch (_) {}
  return false;
}
