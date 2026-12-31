import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/models/track.dart';
import 'package:local_music/services/artwork_loader.dart';
import 'package:local_music/services/error_log_service.dart';
import 'package:local_music/services/settings_controller.dart';
import 'package:local_music/services/storage_service.dart';
import 'package:local_music/widgets/cover_art.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Artwork loader', () {
    test('accepts common image headers and rejects html/json bodies', () {
      expect(ArtworkLoader.isLikelyImage(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0])), isTrue);
      expect(ArtworkLoader.isLikelyImage(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D])), isTrue);
      expect(ArtworkLoader.isLikelyImage(Uint8List.fromList('GIF89a'.codeUnits)), isTrue);
      expect(
        ArtworkLoader.isLikelyImage(Uint8List.fromList('RIFF1234WEBPVP8 '.codeUnits)),
        isTrue,
      );
      expect(ArtworkLoader.isLikelyImage(Uint8List.fromList('BM123456'.codeUnits)), isTrue);
      expect(ArtworkLoader.isLikelyImage(Uint8List.fromList('<html>403</html>'.codeUnits)), isFalse);
      expect(ArtworkLoader.isLikelyImage(Uint8List.fromList('{"error":"forbidden"}'.codeUnits)), isFalse);
      expect(ArtworkLoader.isLikelyImage(Uint8List.fromList([0xFF, 0xD8])), isFalse);
      expect(ArtworkLoader.isLikelyImage(Uint8List(0)), isFalse);
    });

    test('rejects non-http urls without throwing', () async {
      expect(await ArtworkLoader.instance.load('file:///tmp/a.png'), isNull);
      expect(await ArtworkLoader.instance.load('not a url'), isNull);
    });

    testWidgets('cover art shows the gradient placeholder for a failing url', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: CoverArt(
                artworkUrl: 'https://example.invalid/cover.jpg',
                title: '晴天',
                size: 64,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(CoverArt), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('System log categories', () {
    test('labels cover usage, source, crash and sync', () {
      expect(ErrorLogCategory.usage.label, '系统使用');
      expect(ErrorLogCategory.source.label, '数据源加载');
      expect(ErrorLogCategory.crash.label, '系统崩溃');
      expect(ErrorLogCategory.sync.label, '同步');
      expect(ErrorLogCategory.values.length, 4);
    });

    test('static shortcuts record usage and source entries only when enabled', () async {
      final temp = await Directory.systemTemp.createTemp('lune_v56_log_');
      final storage = StorageService(overrideRoot: temp);
      await storage.init();
      final settings = SettingsController(storage);
      await settings.init();
      final logs = ErrorLogService(storage: storage, settings: settings);
      await logs.init();

      ErrorLogService.usage('应用启动');
      ErrorLogService.source('解析成功：晴天');
      expect(logs.entries, isEmpty);

      await settings.setErrorLogEnabled(true);
      ErrorLogService.usage('应用启动 · v5.6.0', detail: 'Pixel 7');
      ErrorLogService.source('解析成功：晴天 - 周杰伦', detail: '数据源：测试源');
      expect(logs.entries.length, 2);
      expect(logs.entries.first.category, 'source');
      expect(logs.entries.last.category, 'usage');
      expect(logs.entries.first.level, 'info');

      final report = ErrorLogService.buildExportText(entries: logs.entries, version: '5.6.0');
      expect(report, contains('[系统使用]'));
      expect(report, contains('[数据源加载]'));
      expect(report, contains('数据源：测试源'));
      expect(report, isNot(contains('多选')));

      final track = Track(
        id: 't1',
        title: '晴天',
        artist: '周杰伦',
        album: '叶惠美',
        durationMs: 269000,
        origin: TrackOrigin.online,
        artworkUrl: 'https://example.invalid/cover.jpg',
      );
      expect(track.artworkUrl, startsWith('https://'));

      await logs.flush();
      expect(await File('${temp.path}${Platform.pathSeparator}error_logs.jsonl').exists(), isTrue);

      logs.dispose();
      await settings.closeDatabase();
      settings.dispose();
      if (await temp.exists()) await temp.delete(recursive: true);
    });
  });
}
