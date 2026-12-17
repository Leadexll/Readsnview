import 'dart:convert';

/// A downloadable file for an offline neural voice.
class NeuralVoiceFileSpec {
  const NeuralVoiceFileSpec({
    required this.url,
    required this.sha256,
    required this.size,
  });

  final String url;
  final String sha256;
  final int size;
}

/// A single offline Piper voice that is downloaded on first use (not bundled).
class NeuralVoiceSpec {
  const NeuralVoiceSpec({
    required this.id,
    required this.language,
    required this.labelKey,
    required this.piperVoice,
    required this.onnx,
    required this.json,
  });

  /// Stable identifier, e.g. 'en-us-ryan'. Also the storage sub-directory.
  final String id;

  /// Language subtag this voice speaks ('en' or 'ta').
  final String language;

  /// l10n key for the display name.
  final String labelKey;

  /// espeak-ng voice used by piper_phonemize, from the model's .onnx.json.
  final String piperVoice;

  final NeuralVoiceFileSpec onnx;
  final NeuralVoiceFileSpec json;

  String get dirName => id;
  String get modelFileName => 'model.onnx';
  String get jsonFileName => 'model.onnx.json';
  String get tokensFileName => 'tokens.txt';
}

/// The bundled offline voice catalog. All files are served individually (no
/// tar), streamed to disk on first use, and verified by SHA-256.
const List<NeuralVoiceSpec> neuralVoiceManifest = <NeuralVoiceSpec>[
  NeuralVoiceSpec(
    id: 'en-us-ryan',
    language: 'en',
    labelKey: 'neuralVoiceEnglishUs',
    piperVoice: 'en-us',
    onnx: NeuralVoiceFileSpec(
      url:
          'https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/ryan/high/en_US-ryan-high.onnx',
      sha256:
          'b3990d7606e183ec8dbfba70a4607074f162de1a0c412e0180d1ff60bb154eca',
      size: 120786792,
    ),
    json: NeuralVoiceFileSpec(
      url:
          'https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/ryan/high/en_US-ryan-high.onnx.json',
      sha256:
          'c6d3b98f08315cb4bebf0d49d50fc4ff491b503c64b940cd3d5ca28543b48011',
      size: 4166,
    ),
  ),
  NeuralVoiceSpec(
    id: 'en-gb-northern-male',
    language: 'en',
    labelKey: 'neuralVoiceEnglishUk',
    piperVoice: 'en-gb-x-rp',
    onnx: NeuralVoiceFileSpec(
      url:
          'https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_GB/northern_english_male/medium/en_GB-northern_english_male-medium.onnx',
      sha256:
          '41199d55776c142c151e018cf77bea80ca5f01b7b834f81cd781df5b751bf2fb',
      size: 63221984,
    ),
    json: NeuralVoiceFileSpec(
      url:
          'https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_GB/northern_english_male/medium/en_GB-northern_english_male-medium.onnx.json',
      sha256:
          '0159d481609238e47e31114496d004b86d7b49d1f95a81adfb6e5ff758d99013',
      size: 6267,
    ),
  ),
  NeuralVoiceSpec(
    id: 'ta-in-rasa',
    language: 'ta',
    labelKey: 'neuralVoiceTamil',
    piperVoice: 'ta',
    onnx: NeuralVoiceFileSpec(
      url:
          'https://huggingface.co/tinisoft/piper-ta_IN-rasa_female-medium/resolve/main/ta_IN-rasa_female-medium.onnx',
      sha256:
          '1befd7c4034429cecf3143d5eab4810b29833420aedb951bef4092779d074d59',
      size: 63511037,
    ),
    json: NeuralVoiceFileSpec(
      url:
          'https://huggingface.co/tinisoft/piper-ta_IN-rasa_female-medium/resolve/main/ta_IN-rasa_female-medium.onnx.json',
      sha256:
          'e49a5f947bfe64bc232d9f900a163b3b771b812780fd8efe0d411a3d8f4b4ee2',
      size: 7091,
    ),
  ),
];

NeuralVoiceSpec? neuralVoiceById(String id) {
  for (final spec in neuralVoiceManifest) {
    if (spec.id == id) return spec;
  }
  return null;
}

/// sherpa-onnx tokens.txt from a Piper model's `phoneme_id_map` (ids are
/// contiguous 0..N-1).
String generatePiperTokens(String onnxJson) {
  final decoded = jsonDecode(onnxJson) as Map<String, dynamic>;
  final Map<String, dynamic> idMap =
      decoded['phoneme_id_map'] as Map<String, dynamic>;
  final rows = <(int, String)>[];
  idMap.forEach((token, ids) {
    if (ids is List && ids.isNotEmpty) {
      rows.add(((ids.first as num).toInt(), token));
    }
  });
  rows.sort((a, b) => a.$1.compareTo(b.$1));
  final sb = StringBuffer();
  for (final (id, token) in rows) {
    sb.writeln('$token $id');
  }
  return sb.toString();
}