import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One connected audio output as reported by Android.
class AudioOutputDevice {
  final int id;
  final String name;
  final String type; // 'USB DAC' / 'Có dây (3.5/4.4)' / 'Bluetooth' / 'Loa trong' ...
  final bool isDac;
  final int maxSampleRate;

  const AudioOutputDevice({
    required this.id,
    required this.name,
    required this.type,
    required this.isDac,
    required this.maxSampleRate,
  });

  /// Stable across reconnects of the same kind of device: platform ids are not
  /// guaranteed to stay the same, so the preference is persisted by this key.
  String get key => '$type|$name';
}

/// Reads the platform's audio output routes so the DSP screen can show the
/// connected USB-C / 3.5mm / Bluetooth devices and pin playback to one of
/// them. Routing is best-effort: Android may override the preference when
/// devices are plugged or removed.
class AudioOutputService {
  static const MethodChannel _channel = MethodChannel('megaudio/audio');

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<List<AudioOutputDevice>> outputs() async {
    if (!isSupported) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('outputs');
      if (raw == null) return const [];
      final result = <AudioOutputDevice>[];
      for (final item in raw) {
        if (item is! Map) continue;
        result.add(AudioOutputDevice(
          id: ((item['id'] ?? -1) as num).toInt(),
          name: (item['name'] ?? '') as String,
          type: (item['type'] ?? '') as String,
          isDac: (item['isDac'] ?? false) as bool,
          maxSampleRate: ((item['maxSampleRate'] ?? 0) as num).toInt(),
        ));
      }
      return result;
    } catch (_) {
      return const [];
    }
  }
}
