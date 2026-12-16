import 'dart:typed_data';

import 'package:flutter/material.dart';

/// A block of content in a document. Either text (with sentence index for TTS)
/// or an image (with lazy-loaded bytes).
sealed class ContentBlock {
  const ContentBlock();
}

class TextBlock extends ContentBlock {
  const TextBlock({
    required this.text,
    required this.sentenceIndex,
    this.style,
  });

  final String text;
  final int sentenceIndex;
  final TextStyle? style;
}

class ImageBlock extends ContentBlock {
  const ImageBlock({
    required this.bytes,
    this.aspectRatio,
    this.altText,
    this.entryPath,
  });

  final Uint8List bytes;
  final double? aspectRatio;
  final String? altText;
  final String? entryPath; // for lazy loading from zip
}