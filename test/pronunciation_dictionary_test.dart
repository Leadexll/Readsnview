import 'package:flutter_test/flutter_test.dart';
import 'package:readsnview/services/settings_controller.dart';

void main() {
  group('SettingsController pronunciations', () {
    late SettingsController settings;

    setUp(() {
      settings = SettingsController();
    });

    test('add and lookup are case-insensitive', () async {
      await settings.addPronunciation('GIF', 'jif');
      expect(settings.hasPronunciation('gif'), isTrue);
      expect(settings.hasPronunciation('GIF'), isTrue);
      expect(settings.pronunciationFor('gif'), 'jif');
      expect(settings.pronunciationFor('Gif'), 'jif');
    });

    test('pronunciationFor returns the word itself when unset', () {
      expect(settings.pronunciationFor('hello'), 'hello');
      expect(settings.hasPronunciation('hello'), isFalse);
    });

    test('applyPronunciations replaces whole words', () async {
      await settings.addPronunciation('readsnview', 'reads-en-view');
      await settings.addPronunciation('gif', 'jif');
      expect(settings.applyPronunciations('ReadsnView reads GIF files.'),
          'reads-en-view reads jif files.');
    });

    test('applyPronunciations preserves trailing punctuation', () async {
      await settings.addPronunciation('world', 'word');
      expect(settings.applyPronunciations('world.'), 'word.');
      expect(settings.applyPronunciations('hello world!'), 'hello word!');
    });

    test('applyPronunciations is a no-op on empty dictionary', () {
      expect(settings.applyPronunciations('nothing to change'), 'nothing to change');
    });

    test('remove deletes an entry', () async {
      await settings.addPronunciation('gif', 'jif');
      await settings.removePronunciation('GIF');
      expect(settings.hasPronunciation('gif'), isFalse);
    });

    test('clear removes all', () async {
      await settings.addPronunciation('a', 'b');
      await settings.addPronunciation('c', 'd');
      await settings.clearPronunciations();
      expect(settings.pronunciations, isEmpty);
    });
  });
}
