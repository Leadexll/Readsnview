import 'package:flutter_test/flutter_test.dart';
import 'package:readsnview/services/neural_voice_manifest.dart';

void main() {
  group('neuralVoiceManifest', () {
    test('has English US and UK voices with pinned files', () {
      final ids = neuralVoiceManifest.map((s) => s.id).toSet();
      expect(ids, containsAll(<String>['en-us-ryan', 'en-gb-northern-male']));
      expect(ids.length, 2);
      for (final spec in neuralVoiceManifest) {
        expect(spec.url, isNotEmpty);
        expect(spec.size, greaterThan(0));
        expect(spec.piperVoice, isNotEmpty);
      }
    });

    test('english voices have correct piper voice', () {
      final m = neuralVoiceManifest.where((s) => s.language == 'en').toList();
      expect(m.map((s) => s.piperVoice),
          containsAll(<String>['en-us', 'en-gb-x-rp']));
    });
  });
}
