import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';

/// Bridges Android media notifications / lock screen / Bluetooth controls to
/// the TTS service.
class ReadsnViewAudioHandler extends BaseAudioHandler with SeekHandler {
  VoidCallback? onPlay;
  VoidCallback? onPause;
  VoidCallback? onStop;
  VoidCallback? onNext;
  VoidCallback? onPrevious;

  ReadsnViewAudioHandler() {
    playbackState.add(PlaybackState(
      controls: [MediaControl.play],
      processingState: AudioProcessingState.idle,
      playing: false,
    ));
  }

  void setPlaybackState({
    required bool playing,
    required String title,
    String? subtitle,
  }) {
    mediaItem.add(MediaItem(
      id: 'readsnview_current',
      title: title,
      artist: subtitle ?? 'ReadsnView',
      album: 'ReadsnView',
    ));
    playbackState.add(PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.stop,
        MediaControl.skipToNext,
      ],
      systemActions: const {
        MediaAction.play,
        MediaAction.pause,
        MediaAction.stop,
        MediaAction.skipToNext,
        MediaAction.skipToPrevious,
      },
      androidCompactActionIndices: const [0, 1, 3],
      processingState: AudioProcessingState.ready,
      playing: playing,
      updatePosition: Duration.zero,
      speed: 1.0,
    ));
  }

  @override
  Future<void> play() async => onPlay?.call();

  @override
  Future<void> pause() async => onPause?.call();

  @override
  Future<void> stop() async {
    onStop?.call();
    await super.stop();
  }

  @override
  Future<void> skipToNext() async => onNext?.call();

  @override
  Future<void> skipToPrevious() async => onPrevious?.call();
}

Future<ReadsnViewAudioHandler> initAudioService() async {
  final handler = await AudioService.init(
    builder: () => ReadsnViewAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.readsnview.app.playback',
      androidNotificationChannelName: 'ReadsnView playback',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
      androidNotificationIcon: 'drawable/ic_stat_readsnview',
    ),
  );
  return handler as ReadsnViewAudioHandler;
}
