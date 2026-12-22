class NeuralConfig {
  final String modelPath;
  final String tokensPath;
  final int sampleRate;
  final int sid;

  NeuralConfig({
    required this.modelPath,
    required this.tokensPath,
    this.sampleRate = 22050,
    this.sid = 6,
  });
}