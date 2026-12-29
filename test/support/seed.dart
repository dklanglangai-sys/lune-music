import 'dart:io';

import 'package:local_music/services/library_controller.dart';
import 'package:path/path.dart' as p;

/// Small valid MP3 fixture (ID3 tags: Midnight Drive / Lune Studio / After Hours,
/// with embedded cover art).
const String kSampleAudioPath = 'test/fixtures/sample.mp3';

/// Copies the sample fixture [count] times into a staging folder and imports
/// them into [library]. The library ships empty, so tests that need local
/// tracks call this explicitly. Returns the number of tracks that were added.
Future<int> seedLocalTracks(LibraryController library, Directory temp, {int count = 4}) async {
  final staging = Directory(p.join(temp.path, '_seed_staging'));
  await staging.create(recursive: true);
  final paths = <String>[];
  for (var i = 0; i < count; i++) {
    final dest = File(p.join(staging.path, 'midnight_drive_$i.mp3'));
    await File(kSampleAudioPath).copy(dest.path);
    paths.add(dest.path);
  }
  return library.importFiles(paths);
}
