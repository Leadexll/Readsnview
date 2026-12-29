import 'package:flutter_test/flutter_test.dart';
import 'package:readsnview/services/neural_voice_manifest.dart';

void main() {
  group('neuralVoiceManifest', () {
    test('has 8 English US and UK voices with pinned files', () {
      final ids = neuralVoiceManifest.map((s) => s.id).toSet();
      expect(
        ids,
        containsAll(<String>[
          'en-us-ryan',
          'en-gb-northern-male',
          'en-us-amy',
          'en-us-lessac',
          'en-us-joe',
          'en-gb-alba',
          'en-gb-cori',
          'en-gb-alan',
        ]),
      );
      expect(ids.length, 8);
      for (final spec in neuralVoiceManifest) {
        expect(spec.language, 'en');
        expect(spec.url, startsWith('https://github.com/k2-fsa/sherpa-onnx/'));
        expect(spec.size, greaterThan(0));
        expect(spec.piperVoice, isNotEmpty);
        expect(spec.labelKey, isNotEmpty);
      }
    });

    test('english voices have correct piper voice', () {
      final m = neuralVoiceManifest.where((s) => s.language == 'en').toList();
      expect(m.length, 8);
      expect(
        m.map((s) => s.piperVoice).toSet(),
        containsAll(<String>['en-us', 'en-gb', 'en-gb-x-rp']),
      );
    });
  });
}
