import 'package:flutter_test/flutter_test.dart';
import 'package:megaudio/providers/player_provider.dart';

void main() {
  test('crossfade is off by default until the user enables it', () {
    final preference = decodeCrossfadePreference(null, null);

    expect(preference.enabled, isFalse);
    expect(preference.seconds, 3);
  });

  test('explicit switch value wins and duration is clamped to 1..10', () {
    expect(decodeCrossfadePreference(true, 0).enabled, isTrue);
    expect(decodeCrossfadePreference(true, 0).seconds, 1);
    expect(decodeCrossfadePreference(false, 7).enabled, isFalse);
    expect(decodeCrossfadePreference(false, 7).seconds, 7);
    expect(decodeCrossfadePreference(false, 99).seconds, 10);
  });

  test('legacy duration-only setting still enables crossfade', () {
    expect(decodeCrossfadePreference(null, 5).enabled, isTrue);
    expect(decodeCrossfadePreference(null, 0).enabled, isFalse);
    expect(decodeCrossfadePreference(null, 0).seconds, 1);
  });
}
