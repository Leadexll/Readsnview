import 'package:flutter_test/flutter_test.dart';
import 'package:readsnview/services/ocr_service.dart';

/// The Tamil model run over a page whose script is unknown (a scan) returns
/// noise; ReadsnView must not read that noise aloud.
void main() {
  group('OcrService.trustOcrOutput', () {
    test('trusts any output when the page text layer is confirmed Tamil', () {
      const pageText = 'வணக்கம் உலகம் இது ஒரு சோதனை உரை.';
      expect(
        OcrService.trustOcrOutput(
          pageText: pageText,
          ocrText: 'anything at all',
        ),
        isTrue,
      );
    });

    test('rejects non-Tamil output on a scanned (empty text layer) page', () {
      expect(
        OcrService.trustOcrOutput(
          pageText: '',
          ocrText: 'This is an English scan that the Tamil model mangled.',
        ),
        isFalse,
      );
    });

    test('accepts Tamil output on a scanned (empty text layer) page', () {
      expect(
        OcrService.trustOcrOutput(
          pageText: '',
          ocrText: 'வணக்கம், இது ஒரு சோதனை.',
        ),
        isTrue,
      );
    });

    test('rejects empty OCR output regardless of the page', () {
      expect(
        OcrService.trustOcrOutput(pageText: 'வணக்கம் உலகம்', ocrText: ''),
        isFalse,
      );
    });

    test('bundles only the Tamil model offline', () {
      expect(OcrService.bundledOfflineLanguages, <String>['tam']);
    });

    test('parses hOCR word boxes in reading order', () {
      const hocr = '''
<html><body>
<span class='ocr_line' title='bbox 10 10 400 40'>
<span class='ocrx_word' id='word_1_1' title='bbox 10 12 90 38; x_wconf 92'>வணக்கம்</span>
<span class='ocrx_word' id='word_1_2' title='bbox 100 12 180 38; x_wconf 88'>உலகம்</span>
<span class='ocrx_word' id='word_1_3' title='bbox 190 12 260 38; x_wconf 70'>test&amp;co</span>
<span class='ocrx_word' id='word_1_4'>nobbox</span>
</span>
</body></html>''';
      final boxes = OcrService.parseHocrWords(hocr);
      expect(boxes.length, 3); // bbox-less span skipped
      expect(boxes[0].text, 'வணக்கம்');
      expect(boxes[0].x0, 10);
      expect(boxes[0].y0, 12);
      expect(boxes[0].x1, 90);
      expect(boxes[0].y1, 38);
      expect(boxes[1].text, 'உலகம்');
      expect(boxes[2].text, 'test&co');
    });
  });
}
