import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:megaudio/services/audio_output_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('megaudio/audio');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('key is stable across reconnects and independent of platform id', () {
    const first = AudioOutputDevice(
      id: 7,
      name: 'WH-1000XM5',
      type: 'Bluetooth',
      isDac: false,
      maxSampleRate: 48000,
    );
    const reconnected = AudioOutputDevice(
      id: 91,
      name: 'WH-1000XM5',
      type: 'Bluetooth',
      isDac: false,
      maxSampleRate: 48000,
    );

    expect(first.key, 'Bluetooth|WH-1000XM5');
    expect(reconnected.key, first.key);
  });

  test('returns no routes on non-Android platforms', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    expect(AudioOutputService.isSupported, isFalse);
    expect(await AudioOutputService.outputs(), isEmpty);
  });

  test('parses Android routes and skips non-map rows', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'outputs');
      return <dynamic>[
        <String, dynamic>{
          'id': 12,
          'name': 'USB DAC',
          'type': 'USB DAC',
          'isDac': true,
          'maxSampleRate': 96000,
        },
        'not a device',
        <String, dynamic>{'name': 'Onboard'},
      ];
    });

    final routes = await AudioOutputService.outputs();

    expect(routes, hasLength(2));
    expect(routes.first.id, 12);
    expect(routes.first.name, 'USB DAC');
    expect(routes.first.isDac, isTrue);
    expect(routes.first.maxSampleRate, 96000);
    expect(routes.last.id, -1);
    expect(routes.last.type, '');
    expect(routes.last.isDac, isFalse);
    expect(routes.last.maxSampleRate, 0);
  });

  test('returns no routes when the platform channel fails', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'unavailable');
    });

    expect(await AudioOutputService.outputs(), isEmpty);
  });
}
