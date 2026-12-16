import 'package:flutter_test/flutter_test.dart';
import 'package:readsnview/services/language_detector.dart';
import 'package:readsnview/services/language_names.dart';

void main() {
  group('LanguageDetector', () {
    test('detects English Latin text', () {
      final result = LanguageDetector.detect(
        'The quick brown fox jumps over the lazy dog. This is a test of the '
        'language detector and it should work for English text.',
      );
      expect(result, isNotNull);
      expect(result!.code, 'en');
      expect(result.script, 'Latin');
    });

    test('detects Tamil text', () {
      final result = LanguageDetector.detect(
        'தமிழ் மொழி உலகின் மிகப் பழமையான மொழிகளில் ஒன்றாகும். '
        'இது தென்னிந்தியாவில் பேசப்படுகிறது.',
      );
      expect(result, isNotNull);
      expect(result!.code, 'ta');
      expect(result.script, 'Tamil');
      expect(result.confidence, 1.0);
    });

    test('distinguishes Hindi and Marathi in Devanagari', () {
      final hindi = LanguageDetector.detect(
        'यह एक हिंदी वाक्य है और यह पुस्तक है। यह ठीक है।',
      );
      expect(hindi?.code, 'hi');

      final marathi = LanguageDetector.detect(
        'हे एक मराठी वाक्य आहे आणि मी ते वाचतो.',
      );
      expect(marathi?.code, 'mr');
    });

    test('distinguishes Nepali in Devanagari', () {
      final nepali = LanguageDetector.detect(
        'यो एक नेपाली वाक्य हो र यो पुस्तक हो।',
      );
      expect(nepali?.code, 'ne');
    });

    test('detects French Latin text', () {
      final result = LanguageDetector.detect(
        'Le renard brun rapide saute par-dessus le chien paresseux. '
        'Ceci est un test pour la détection de la langue française avec des '
        'mots courants.',
      );
      expect(result?.code, 'fr');
    });

    test('returns null for text without letters', () {
      expect(LanguageDetector.detect('12345 ... 67890'), isNull);
      expect(LanguageDetector.detect('   '), isNull);
    });
  });

  group('language helpers', () {
    test('normalizes locale tags', () {
      expect(normalizeLocale('en-us'), 'en_US');
      expect(formatLocaleTag('ta_in'), 'ta-IN');
      expect(languageSubtag('tam_IN'), 'ta');
    });
  });
}
