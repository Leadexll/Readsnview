/// A downloadable sherpa-onnx pre-converted Piper voice tar.bz2.
///
/// Each package contains model.onnx + tokens.txt ready to use.
/// No raw Piper models, no phoneme_id_map, no generatePiperTokens.
class NeuralVoiceSpec {
  const NeuralVoiceSpec({
    required this.id,
    required this.language,
    required this.labelKey,
    required this.piperVoice,
    required this.url,
    required this.size,
  });

  final String id;
  final String language;
  final String labelKey;
  final String piperVoice;
  final String url;
  final int size;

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
    size: 22310068,
  ),
  NeuralVoiceSpec(
    id: 'en-gb-northern-male',
    language: 'en',
    labelKey: 'neuralVoiceEnglishUk',
    piperVoice: 'en-gb-x-rp',
    url:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_GB-northern_english_male-medium.tar.bz2',
    size: 58412407,
  ),
  NeuralVoiceSpec(
    id: 'ta-in-rasa',
    language: 'ta',
    labelKey: 'neuralVoiceTamil',
    piperVoice: 'ta',
    url:
        'https://github.com/Leadexll/Readsnview/releases/download/tts-voices/vits-piper-ta_IN-rasa_female-medium.tar.bz2',
    size: 59927064,
  ),
];

NeuralVoiceSpec? neuralVoiceById(String id) {
  for (final spec in neuralVoiceManifest) {
    if (spec.id == id) return spec;
  }
  return null;
}
