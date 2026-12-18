import 'package:flutter_test/flutter_test.dart';
import 'package:readsnview/services/neural_voice_manifest.dart';

void main() {
  group('neuralVoiceManifest', () {
    test('has English US voices with pinned files', () {
      final ids = neuralVoiceManifest.map((s) => s.id).toSet();
      expect(ids, containsAll(<String>['en-us-ryan', 'en-us-lessac']));
      expect(ids.length, 2);
      for (final spec in neuralVoiceManifest) {
        expect(spec.url, isNotEmpty);
        expect(spec.size, greaterThan(0));
        expect(spec.piperVoice, isNotEmpty);
      }
    });

    test('english voices use en-us espeak', () {
      final m = neuralVoiceManifest.where((s) => s.language == 'en').toList();
      expect(m.every((s) => s.piperVoice == 'en-us'), isTrue);
    });
  });
}
