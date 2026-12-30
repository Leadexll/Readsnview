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

    test('legacy-font Tamil pages extract as broken Latin -> OCR', () {
      // Zero Tamil codepoints: glyphs mapped onto Latin letters/punct.
      // Vowel-less words and ';' inside words are the giveaway, and the
      // plain needsOcr heuristic misses this entirely (tamil < 3).
      const broken =
          'kWj;Jfs; mJz;Lk; tpijfs; jpl;rk; nghJk; mjJld; '
          'tpLg;gPLk; cWjk; nfl;fk; jpl;lk; mJk; nghJk; '
          'kWj;Jfs; mJz;Lk; tpijfs; jpl;rk; nghJk; mjJld; '
          'tpLg;gPLk; cWjk; nfl;fk; jpl;lk; mJk; nghJk;';
      expect(TamilTextHeuristics.needsOcr(broken), isFalse);
      expect(TamilTextHeuristics.looksLikeBrokenLatinEncoding(broken), isTrue);
    });

    test('mixed Tamil + Latin-1 mojibake extraction -> OCR', () {
      // Real-world legacy-font Tamil PDF: base letters extract as Tamil,
      // vowel signs/conjuncts as Latin-1 chars (Ā, Ý, Ä, Ÿ…).
      const mixed =
          'பங்சதை வர்தகம், Āயமுன்றோறும், xவாகÝய, மனித வள '
          'மேம்பாடு உள்ளிட்ட துறைகளில் பல புகழ்பெற்ற நூல்களை '
          'எழுதியவர் சோம. வள்ளியப்பன். துறை சார்ந்த Äனுபவம் '
          'மற்றும் Ÿபயிற்சி பெற்றவர். Āயமுன்றோறும் Äனுபவம் Ÿபயிற்சி.';
      expect(TamilTextHeuristics.countTamilLetters(mixed),
          greaterThanOrEqualTo(10));
      expect(TamilTextHeuristics.hasBrokenMixedEncoding(mixed), isTrue);
      expect(TamilTextHeuristics.needsOcr(mixed), isTrue);
      // Clean Tamil/English text has no Latin-1 supplement letters.
      const clean = 'வணக்கம் உலகம் இது ஒரு சோதனை உரை நான் தமிழ் பேசுகிறேன்.';
      expect(TamilTextHeuristics.hasBrokenMixedEncoding(clean), isFalse);
      expect(TamilTextHeuristics.needsOcr(clean), isFalse);
    });

    test('stray Latin-1 inside Tamil words -> OCR (even just two)', () {
      // ß/Ö/Ò-class mojibake embedded *within* Tamil words.
      const mixedWords =
          'வணக்கம் உலகம் இது ஒரு சோதனை தமிழ்Ä வணக்கம்Ö நன்றி உரை.';
      expect(TamilTextHeuristics.hasBrokenMixedEncoding(mixedWords), isTrue);
      expect(TamilTextHeuristics.needsOcr(mixedWords), isTrue);

      // A word starting with a (lone) vowel sign is extraction damage.
      const wordInitialSign = 'வணக்கம் உலகம் \u0BC6ந்த உரை சோதனை தமிழ் பேசுகிறேன்.';
      expect(TamilTextHeuristics.needsOcr(wordInitialSign), isTrue);
    });

    test('ASCII letters mixed inside Tamil words -> OCR', () {
      // Screenshot-realistic mojibake: ASCII A/x/O and × inside Tamil
      // words (Latin-1-only counting missed this book entirely).
      const mojibake =
          'Aற சாத செயபான அபவம் ×ணAவம் காOசி இவர் தொலைகாட்சி '
          'மற்றும் பத்திரிகைத் துறை ஊடகங்களில் தொடAந்து இயங்கிவருகிறார்.';
      expect(TamilTextHeuristics.hasBrokenMixedEncoding(mojibake), isTrue);
      expect(TamilTextHeuristics.needsOcr(mojibake), isTrue);

      // A pure-English word standing alone in Tamil text is fine.
      const withEnglishWord =
          'வணக்கம் உலகம் இது ஒரு test சோதனை உரை நான் தமிழ் பேசுகிறேன்.';
      expect(TamilTextHeuristics.hasBrokenMixedEncoding(withEnglishWord),
          isFalse);
      expect(TamilTextHeuristics.needsOcr(withEnglishWord), isFalse);
    });

    test('normal English is not mistaken for broken Latin', () {
      const english =
          'The quick brown fox jumps over the lazy dog near the river '
          'bank while the morning sun rises over the quiet village and '
          'the people begin their daily work with hope and energy.';
      expect(
          TamilTextHeuristics.looksLikeBrokenLatinEncoding(english), isFalse);
      // Proper Tamil Unicode is never "broken Latin".
      const goodTamil = 'வணக்கம் உலகம் இது ஒரு சோதனை உரை '
          'நான் தமிழ் பேசுகிறேன்.';
      expect(TamilTextHeuristics.looksLikeBrokenLatinEncoding(goodTamil),
          isFalse);
      // Too little text to judge.
      expect(TamilTextHeuristics.looksLikeBrokenLatinEncoding('kWj;Jfs; mJz;'),
          isFalse);
    });
  });
}
