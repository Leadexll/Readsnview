import 'package:flutter_test/flutter_test.dart';
import 'package:readsnview/services/neural_voice_manifest.dart';

void main() {
  group('neuralVoiceManifest', () {
    test('has 8 English US and UK voices plus Tamil with pinned files', () {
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
          'ta-in-rasa',
        ]),
      );
      expect(ids.length, 9);
      for (final spec in neuralVoiceManifest) {
        expect(spec.size, greaterThan(0));
        expect(spec.piperVoice, isNotEmpty);
        expect(spec.labelKey, isNotEmpty);
      }
      for (final spec
          in neuralVoiceManifest.where((s) => s.language == 'en')) {
        expect(spec.url, startsWith('https://github.com/k2-fsa/sherpa-onnx/'));
      }
    });

    test('tamil voice uses ta espeak and pinned release asset', () {
      final tamil =
          neuralVoiceManifest.firstWhere((s) => s.language == 'ta');
      expect(tamil.id, 'ta-in-rasa');
      expect(tamil.piperVoice, 'ta');
      expect(tamil.labelKey, 'neuralVoiceTamil');
      expect(
        tamil.url,
        'https://github.com/Leadexll/Readsnview/releases/download/'
        'tts-voices/vits-piper-ta_IN-rasa_female-medium.tar.bz2',
      );
      expect(tamil.size, 59927064);
      // The one fully-offline voice: shipped inside the APK, no download.
      expect(tamil.bundledAssetDir, 'assets/bundled/ta_in_rasa');
      for (final spec
          in neuralVoiceManifest.where((s) => s.language == 'en')) {
        expect(spec.bundledAssetDir, isNull);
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
