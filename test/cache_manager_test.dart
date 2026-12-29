import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:local_music/services/cache_manager.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/storage_service.dart';

void main() {
  late Directory temp;
  late StorageService storage;
  late SettingsController settings;
  late CacheManager cache;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('lune_cache_test');
    storage = StorageService(overrideRoot: temp);
    await storage.init();
    settings = SettingsController(storage);
    await settings.init();
    cache = CacheManager(settings: settings, storage: storage);
    await cache.init();
  });

  tearDown(() async {
    settings.dispose();
    await settings.closeDatabase();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('cache defaults to 1 GB and persists size changes', () async {
    expect(settings.cacheSizeBytes, 1024 * 1024 * 1024);

    await settings.setCacheSizeBytes(512 * 1024 * 1024);
    final reloaded = SettingsController(storage);
    await reloaded.init();
    expect(reloaded.cacheSizeBytes, 512 * 1024 * 1024);
    await reloaded.closeDatabase();
    reloaded.dispose();
  });

  test('cache stores a file and returns it by track id', () async {
    final src = File(p.join(temp.path, 'src.mp3'));
    await src.writeAsBytes(List<int>.filled(1024, 7));

    final cached = await cache.cache('track-1', src, extension: '.mp3');
    expect(cached, isNotNull);
    expect(cached!.existsSync(), isTrue);

    final found = cache.cachedFileFor('track-1');
    expect(found, isNotNull);
    expect(found!.lengthSync(), 1024);
    expect(cache.cacheSizeBytes, 1024);
  });

  test('cache evicts least-recently-used entries when over the cap', () async {
    await settings.setCacheSizeBytes(2000); // tiny 2 KB cap
    final a = File(p.join(temp.path, 'a.mp3'));
    final b = File(p.join(temp.path, 'b.mp3'));
    final c = File(p.join(temp.path, 'c.mp3'));
    await a.writeAsBytes(List<int>.filled(1000, 1));
    await b.writeAsBytes(List<int>.filled(1000, 2));
    await c.writeAsBytes(List<int>.filled(1000, 3));

    await cache.cache('t1', a, extension: '.mp3');
    await cache.cache('t2', b, extension: '.mp3');
    await cache.cache('t3', c, extension: '.mp3');

    // Total 3000 > 2000 cap, so the oldest entry was evicted.
    expect(cache.cacheSizeBytes, lessThanOrEqualTo(2000));
    expect(cache.cachedFileFor('t1'), isNull); // oldest, evicted
    expect(cache.cachedFileFor('t3'), isNotNull); // newest, kept
  });

  test('cache clear removes all files', () async {
    final src = File(p.join(temp.path, 's.mp3'));
    await src.writeAsBytes(List<int>.filled(500, 9));
    await cache.cache('t9', src, extension: '.mp3');
    expect(cache.cacheSizeBytes, 500);

    await cache.clear();
    expect(cache.cacheSizeBytes, 0);
    expect(cache.cachedFileFor('t9'), isNull);
  });
}
