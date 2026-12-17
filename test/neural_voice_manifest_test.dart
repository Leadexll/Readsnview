import 'package:flutter_test/flutter_test.dart';
import 'package:readsnview/services/neural_voice_manifest.dart';

void main() {
  group('neuralVoiceManifest', () {
    test('has English US/UK and Tamil entries with pinned files', () {
      final ids = neuralVoiceManifest.map((s) => s.id).toSet();
      expect(ids, containsAll(<String>[
        'en-us-ryan',
        'en-gb-northern-male',
        'ta-in-rasa',
      ]));
      for (final spec in neuralVoiceManifest) {
        expect(spec.onnx.url, isNotEmpty);
        expect(spec.onnx.sha256.length, 64);
        expect(spec.onnx.size, greaterThan(0));
        expect(spec.json.sha256.length, 64);
      }
    });

    test('english voices map to espeak voices and en language', () {
      final m = neuralVoiceManifest.where((s) => s.language == 'en').toList();
      expect(m.map((s) => s.piperVoice),
          containsAll(<String>['en-us', 'en-gb-x-rp']));
    });
  });

  group('generatePiperTokens', () {
    test('writes contiguous token -> id lines from phoneme_id_map', () {
      const json = '''
      {"phoneme_id_map": {
        "_": [0], "^": [1], "\$": [2], " ": [3], "a": [4], "ð": [5]
      }}
      ''';
      final tokens = generatePiperTokens(json);
      expect(tokens, '_ 0\n^ 1\n\$ 2\n  3\na 4\nð 5\n');
    });
  });
}