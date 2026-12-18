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
  });
}
