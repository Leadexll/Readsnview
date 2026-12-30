import 'package:flutter_test/flutter_test.dart';
import 'package:readsnview/services/neural_voice_manifest.dart';

void main() {
  group('neuralVoiceManifest', () {
    test('has exactly the bundled Joe (EN) and Rasa (TA) voices', () {
      final ids = neuralVoiceManifest.map((s) => s.id).toSet();
      expect(ids, containsAll(<String>['en-us-joe', 'ta-in-rasa']));
      expect(ids.length, 2);
      for (final spec in neuralVoiceManifest) {
        expect(spec.size, greaterThan(0));
        expect(spec.piperVoice, isNotEmpty);
        expect(spec.labelKey, isNotEmpty);
        // Fully offline: every voice ships inside the APK.
        expect(spec.bundledAssetDir, isNotNull);
      }
    });

    test('english voice is Joe via en-us espeak, bundled in APK', () {
      final english =
          neuralVoiceManifest.firstWhere((s) => s.language == 'en');
      expect(english.id, 'en-us-joe');
      expect(english.piperVoice, 'en-us');
      expect(english.labelKey, 'neuralVoiceEnglishUsJoe');
      expect(
        english.url,
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/'
        'tts-models/vits-piper-en_US-joe-medium-int8.tar.bz2',
      );
      expect(english.size, 21230019);
      expect(english.bundledAssetDir, 'assets/bundled/en_us_joe');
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
      expect(tamil.bundledAssetDir, 'assets/bundled/ta_in_rasa');
    });
  });
}
