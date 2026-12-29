import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/services/download_controller.dart';
import 'package:local_music/services/library_controller.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/source_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:path/path.dart' as p;

import 'support/seed.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late StorageService storage;
  late SettingsController settings;
  late LibraryController library;
  late DownloadController download;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('lune_lyric_test_');
    storage = StorageService(overrideRoot: temp);
    await storage.init();
    settings = SettingsController(storage);
    await settings.init();
    library = LibraryController(storage);
    await library.init();
    final sources = SourceController(storage);
    download = DownloadController(settings: settings, sources: sources, library: library);
    await download.init();
  });

  tearDown(() async {
    await library.closeDatabase();
    await settings.closeDatabase();
    library.dispose();
    settings.dispose();
    download.dispose();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('downloaded export writes a matching .lrc and stores lyric in library', () async {
    expect(await library.importFiles([kSampleAudioPath]), 1);
    const lrc = '[00:01.00]Hello Lune\n[00:03.00]Lyric line';
    final src = library.localTracks.first.copyWith(lyric: lrc);
    final outDir = p.join(temp.path, 'exports');

    final task = await download.startDownload(src, directory: outDir);

    expect(task.status, DownloadStatus.completed, reason: task.error);
    expect(task.filePath, isNotNull);
    expect(task.hasLyric, isTrue);
    expect(task.lyricPath, isNotNull);
    expect(p.withoutExtension(task.filePath!), p.withoutExtension(task.lyricPath!));
    expect(File(task.lyricPath!).readAsStringSync(), contains('Hello Lune'));
    final ingested = library.localTracks.firstWhere((t) => t.filePath == task.filePath);
    expect(ingested.lyric, contains('Hello Lune'));
  });

  test('search history is persisted in SQLite, deduplicated and removable', () async {
    await library.addSearchHistory('周杰伦');
    await library.addSearchHistory('晴天');
    await library.addSearchHistory('  周杰伦  ');
    expect(library.searchHistory, ['周杰伦', '晴天']);

    final reloaded = LibraryController(storage);
    await reloaded.init();
    expect(reloaded.searchHistory, ['周杰伦', '晴天']);

    await reloaded.removeSearchHistory('晴天');
    expect(reloaded.searchHistory, ['周杰伦']);
    await reloaded.clearSearchHistory();
    expect(reloaded.searchHistory, isEmpty);
    await reloaded.closeDatabase();
    reloaded.dispose();
  });
}
