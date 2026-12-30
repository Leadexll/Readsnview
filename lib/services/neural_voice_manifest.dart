/// A sherpa-onnx pre-converted Piper voice tar.bz2.
///
/// Each package contains model.onnx + tokens.txt ready to use.
/// No raw Piper models, no phoneme_id_map, no generatePiperTokens.
///
/// The app is fully offline: English Joe and Tamil Rasa are bundled
/// inside the APK (see [NeuralVoiceSpec.bundledAssetDir]) so the app
/// works out of the box; the other English voices download once on
/// first use. No API keys anywhere.
class NeuralVoiceSpec {
  const NeuralVoiceSpec({
    required this.id,
    required this.language,
    required this.labelKey,
    required this.piperVoice,
    required this.url,
    required this.size,
    this.bundledAssetDir,
  });

  final String id;
  final String language;
  final String labelKey;
  final String piperVoice;
  final String url;
  final int size;

  /// If non-null, `model.onnx` + `tokens.txt` ship inside the APK under
  /// this asset prefix (e.g. `assets/bundled/ta_in_rasa`) and are copied
  /// to the voice store on first run — no network needed for this voice.
  /// Null means download-on-first-use from [url].
  final String? bundledAssetDir;

  String get dirName => id;
  String get modelFileName => 'model.onnx';
  String get tokensFileName => 'tokens.txt';
}

const List<NeuralVoiceSpec> neuralVoiceManifest = <NeuralVoiceSpec>[
  NeuralVoiceSpec(
    id: 'en-us-ryan',
    language: 'en',
    labelKey: 'neuralVoiceEnglishUs',
    piperVoice: 'en-us',
    url:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_US-ryan-medium-int8.tar.bz2',
    size: 21083446,
  ),
  NeuralVoiceSpec(
    id: 'en-gb-northern-male',
    language: 'en',
    labelKey: 'neuralVoiceEnglishUk',
    piperVoice: 'en-gb-x-rp',
    url:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_GB-northern_english_male-medium.tar.bz2',
    size: 67210490,
  ),
  NeuralVoiceSpec(
    id: 'en-us-amy',
    language: 'en',
    labelKey: 'neuralVoiceEnglishUsAmy',
    piperVoice: 'en-us',
    url:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_US-amy-medium-int8.tar.bz2',
    size: 21028122,
  ),
  NeuralVoiceSpec(
    id: 'en-us-lessac',
    language: 'en',
    labelKey: 'neuralVoiceEnglishUsLessac',
    piperVoice: 'en-us',
    url:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_US-lessac-medium-int8.tar.bz2',
    size: 20969179,
  ),
  NeuralVoiceSpec(
    id: 'en-us-joe',
    language: 'en',
    labelKey: 'neuralVoiceEnglishUsJoe',
    piperVoice: 'en-us',
    url:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_US-joe-medium-int8.tar.bz2',
    size: 21230019,
    bundledAssetDir: 'assets/bundled/en_us_joe',
  ),
  NeuralVoiceSpec(
    id: 'en-gb-alba',
    language: 'en',
    labelKey: 'neuralVoiceEnglishUkAlba',
    piperVoice: 'en-gb',
    url:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_GB-alba-medium-int8.tar.bz2',
    size: 21104326,
  ),
  NeuralVoiceSpec(
    id: 'en-gb-cori',
    language: 'en',
    labelKey: 'neuralVoiceEnglishUkCori',
    piperVoice: 'en-gb-x-rp',
    url:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_GB-cori-medium-int8.tar.bz2',
    size: 20768736,
  ),
  NeuralVoiceSpec(
    id: 'en-gb-alan',
    language: 'en',
    labelKey: 'neuralVoiceEnglishUkAlan',
    piperVoice: 'en-gb-x-rp',
    url:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_GB-alan-medium-int8.tar.bz2',
    size: 21103831,
  ),
  NeuralVoiceSpec(
    id: 'ta-in-rasa',
    language: 'ta',
    labelKey: 'neuralVoiceTamil',
    piperVoice: 'ta',
    url:
        'https://github.com/Leadexll/Readsnview/releases/download/tts-voices/vits-piper-ta_IN-rasa_female-medium.tar.bz2',
    size: 59927064,
    bundledAssetDir: 'assets/bundled/ta_in_rasa',
  ),
];

NeuralVoiceSpec? neuralVoiceById(String voiceId) {
  for (final spec in neuralVoiceManifest) {
    if (spec.id == voiceId) return spec;
  }
  return null;
}
