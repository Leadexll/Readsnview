import 'package:flutter_test/flutter_test.dart';
import 'package:readsnview/services/text_cleanup.dart';

void main() {
  group('TextCleanup', () {
    test('NFC is canonical and stable for Tamil text', () {
      // Tamil "வணக்கம்" must survive NFC unchanged (Tamil vowel signs are
      // combining marks; NFC keeps them canonical without reordering).
      const tamil = 'வணக்கம் உலகம் இது ஒரு சோதனை.';
      expect(TextCleanup.nfc(tamil), tamil);
      expect(TextCleanup.nfc(TextCleanup.nfc(tamil)), TextCleanup.nfc(tamil));
    });

    test('collapses repeated spaces and newlines', () {
      expect(TextCleanup.clean('a   b\n\n  c'), 'a b c');
      expect(TextCleanup.clean('  leading'), 'leading');
      expect(TextCleanup.clean('trailing  '), 'trailing');
    });

    test('removes junk navigation phrases', () {
      expect(TextCleanup.clean('Skip to content Hello world'),
          'Hello world');
      expect(TextCleanup.clean('Menu Home About').toLowerCase(),
          contains('about'));
      expect(TextCleanup.clean('Sign in\nPrivacy Policy continue'),
          'continue');
    });

    test('removes wikipedia citation brackets', () {
      expect(TextCleanup.clean('text[citation needed]'), 'text');
      expect(TextCleanup.clean('a b[cn] c'), 'a b c');
      expect(TextCleanup.clean('x[1] y'), 'x[1] y'); // numeric refs untouched
    });

    test('preserves words around removed phrase', () {
      expect(TextCleanup.clean('Hello Skip to content World'),
          'Hello World');
    });
  });

  group('TamilTextHeuristics', () {
    test('detects lone vowel signs', () {
      // "ெ" (U+0BC6) standing alone before a letter is a lone sign.
      expect(TamilTextHeuristics.hasLoneVowelSign('\u0BC6\u0B95'), isTrue);
      // A properly attached sign (க + ெ => கெ in decomposed form is
      // U+0B95 U+0BC6) — the vowel follows a Tamil base letter, not lone.
      expect(TamilTextHeuristics.hasLoneVowelSign('\u0B95\u0BC6'), isFalse);
    });

    test('needsOcr for pages with lone signs or few Tamil letters', () {
      final brokenWithLoneSign = '\u0BC6' * 20;
      expect(TamilTextHeuristics.needsOcr(brokenWithLoneSign), isTrue);

      // A page with only a handful of Tamil letters amid Latin is a red flag
      // (extraction likely mangled) -> OCR recommended.
      const mixed = 'This is a page of English with '
          '\u0BB5\u0BA3\u0B95\u0BCD\u0B95\u0BAE\u0BCD sprinkled in.';
      expect(TamilTextHeuristics.needsOcr(mixed), isTrue);

      // Pure English has no Tamil at all -> no OCR.
      expect(TamilTextHeuristics.needsOcr('Just English words here.'), isFalse);
    });

    test('clear Tamil text does not need OCR', () {
      const goodTamil = 'வணக்கம் உலகம் இது ஒரு சோதனை உரை '
          'நான் தமிழ் பேசுகிறேன்.';
      expect(TamilTextHeuristics.needsOcr(goodTamil), isFalse);
    });
  });
}
