import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/services/library_controller.dart';
import 'package:local_music/services/player_controller.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/storage_service.dart';

import 'support/seed.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.just_audio.methods'),
    (call) async => call.method == 'init' ? null : <String, dynamic>{},
  );

  late Directory temp;
  late StorageService storage;
  late SettingsController settings;
  late LibraryController library;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('lune_queue_test_');
    storage = StorageService(overrideRoot: temp);
    await storage.init();
    settings = SettingsController(storage);
    await settings.init();
    library = LibraryController(storage);
    await library.init();
  });

  tearDown(() async {
    await library.closeDatabase();
    await settings.closeDatabase();
    library.dispose();
    settings.dispose();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('batch addFavorites inserts all tracks in one pass and persists', () async {
    expect(await library.importFiles([kSampleAudioPath]), 1);
    final base = library.localTracks.first;
    final extra = List<Track>.generate(
      4,
      (i) => base.copyWith(id: 'batch_$i', title: 'Batch $i', origin: TrackOrigin.online),
    );
    for (final t in extra) {
      await library.rememberOnlineTrack(t);
    }

    final added = await library.addFavorites(extra);
    expect(added, 4);
    expect(library.favoriteTracks.length, 4);
    expect(library.isFavorite('batch_0'), isTrue);

    // Duplicate pass adds nothing.
    expect(await library.addFavorites(extra), 0);

    final reloaded = LibraryController(storage);
    await reloaded.init();
    expect(reloaded.favoriteTracks.length, 4);
    await reloaded.closeDatabase();
    reloaded.dispose();
  });

  test('playTrackKeepQueue preserves existing queue instead of replacing it', () async {
    Track t(String id, String title) => Track(
          id: id,
          title: title,
          artist: 'Artist',
          album: 'Album',
          filePath: kSampleAudioPath,
          origin: TrackOrigin.local,
        );
    final a = t('q_a', 'A');
    final b = t('q_b', 'B');
    final c = t('q_c', 'C');
    final d = t('q_d', 'D');

    final player = PlayerController(storage, settings: settings);
    player.handleAudioInterruptions = false;
    addTearDown(player.dispose);

    // Establish a three-song queue (equivalent to "使用此歌单").
    await player.playQueue([a, b, c], startIndex: 0);
    expect(player.queue.map((t) => t.id), ['q_a', 'q_b', 'q_c']);

    // Tapping an unrelated song inserts it right after the current one.
    await player.playTrackKeepQueue(d);
    expect(player.queue.map((t) => t.id), ['q_a', 'q_d', 'q_b', 'q_c']);
    expect(player.currentIndex, 1);

    // Tapping a song already in the queue just moves to it.
    await player.playTrackKeepQueue(b);
    expect(player.queue.map((t) => t.id), ['q_a', 'q_d', 'q_b', 'q_c']);
    expect(player.currentIndex, 2);
  });
}
