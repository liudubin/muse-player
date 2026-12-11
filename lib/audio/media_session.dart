import 'package:audio_service/audio_service.dart';

import '../domain/track.dart';
import 'audio_backend.dart';
import 'play_queue.dart';
import 'player_controller.dart';

/// 把播放快照翻译成系统媒体控制（锁屏、控制中心、车载）能懂的内容。全是纯函数，便于测试。

MediaItem mediaItemFor(Track track) {
  return MediaItem(
    id: track.id.key,
    title: track.displayTitle,
    artist: track.displayArtist,
    album: track.album,
    duration: track.duration,
    artUri: track.coverPath == null ? null : Uri.file(track.coverPath!),
  );
}

List<MediaItem> mediaQueueFor(PlayerSnapshot snapshot) {
  return [
    for (final key in snapshot.queue.items)
      if (snapshot.tracks[key] case final track?) mediaItemFor(track),
  ];
}

PlaybackState playbackStateFor(
  PlayerSnapshot snapshot, {
  required DateTime updateTime,
}) {
  final playing = snapshot.playing;
  return PlaybackState(
    processingState: switch (snapshot.status) {
      PlayerStatus.idle => AudioProcessingState.idle,
      PlayerStatus.loading => AudioProcessingState.loading,
      PlayerStatus.buffering => AudioProcessingState.buffering,
      PlayerStatus.ready => AudioProcessingState.ready,
      PlayerStatus.completed => AudioProcessingState.completed,
    },
    playing: playing,
    controls: [
      MediaControl.skipToPrevious,
      if (playing) MediaControl.pause else MediaControl.play,
      MediaControl.skipToNext,
    ],
    systemActions: const {
      MediaAction.seek,
      MediaAction.setSpeed,
      MediaAction.setRepeatMode,
      MediaAction.setShuffleMode,
    },
    updatePosition: snapshot.position,
    speed: 1.0,
    repeatMode: switch (snapshot.repeat) {
      RepeatMode.off => AudioServiceRepeatMode.none,
      RepeatMode.one => AudioServiceRepeatMode.one,
      RepeatMode.all => AudioServiceRepeatMode.all,
    },
    shuffleMode: snapshot.shuffle
        ? AudioServiceShuffleMode.all
        : AudioServiceShuffleMode.none,
    queueIndex: snapshot.queue.index,
    updateTime: updateTime,
  );
}

RepeatMode repeatModeFrom(AudioServiceRepeatMode mode) {
  return switch (mode) {
    AudioServiceRepeatMode.one => RepeatMode.one,
    AudioServiceRepeatMode.all ||
    AudioServiceRepeatMode.group => RepeatMode.all,
    AudioServiceRepeatMode.none => RepeatMode.off,
  };
}
