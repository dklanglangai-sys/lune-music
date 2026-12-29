import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_music/services/media_session_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.lune.music/media_session');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        calls.add(call);
        if (call.method == 'requestPinWidget') return 'requested';
        return null;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  Future<void> sendNativeCommand(Object? arguments) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall('command', arguments)),
      (_) {},
    );
  }

  test('pushes track metadata, playback state and accent colour to the platform', () async {
    final service = MediaSessionService.instance;
    await service.init();
    await service.update(
      title: '花海',
      artist: '周杰伦',
      artworkPath: '/tmp/cover.jpg',
      artworkUrl: 'https://example.com/cover.jpg',
      isPlaying: true,
      positionMs: 12000,
      durationMs: 239000,
      accentColor: 0xFF7B61FF,
    );
    await Future<void>.delayed(Duration.zero);

    final update = calls.lastWhere((c) => c.method == 'update');
    final args = Map<String, Object?>.from(update.arguments as Map);
    expect(args['title'], '花海');
    expect(args['artist'], '周杰伦');
    expect(args['artworkPath'], '/tmp/cover.jpg');
    expect(args['artworkUrl'], 'https://example.com/cover.jpg');
    expect(args['isPlaying'], isTrue);
    expect(args['positionMs'], 12000);
    expect(args['durationMs'], 239000);
    expect(args['accentColor'], 0xFF7B61FF);
  });

  test('forwards transport commands from notification, lock screen and widget', () async {
    final service = MediaSessionService.instance;
    await service.init();
    final log = <String>[];
    service.onPlay = () => log.add('play');
    service.onPause = () => log.add('pause');
    service.onTogglePlayPause = () => log.add('toggle');
    service.onNext = () => log.add('next');
    service.onPrevious = () => log.add('previous');
    service.onClose = () => log.add('close');
    service.onSeek = (position) => log.add('seek:${position.inMilliseconds}');

    for (final command in ['play', 'pause', 'toggle', 'next', 'previous', 'close', 'seek:42000', 'unknown']) {
      await sendNativeCommand(command);
    }
    await Future<void>.delayed(Duration.zero);
    expect(log, ['play', 'pause', 'toggle', 'next', 'previous', 'close', 'seek:42000']);
  });

  test('clear and widget pin requests reach the platform', () async {
    final service = MediaSessionService.instance;
    await service.init();
    expect(await service.requestPinWidget(), 'requested');
    expect(calls.any((c) => c.method == 'requestPinWidget'), isTrue);

    await service.clear();
    expect(calls.any((c) => c.method == 'clear'), isTrue);
  });
}
