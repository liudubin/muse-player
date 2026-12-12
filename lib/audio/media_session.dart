import 'package:audio_service/audio_service.dart';

import '../domain/music_source.dart';
import '../domain/track.dart';
import 'audio_backend.dart';
import 'play_queue.dart';
import 'player_controller.dart';

/// 把播放快照翻译成系统媒体控制（锁屏、控制中心、车载）能懂的内容。全是纯函数，便于测试。

/// 按曲目找到封面地址：本地曲目是文件；远端曲目的封面引用要由它所属服务器的来源换成地址。
typedef CoverLocator = Uri? Function(Track track);

/// 只认本地文件地址。
Uri? fileCover(Track track) {
  final coverPath = track.coverPath;
  return coverPath == null ? null : Uri.file(coverPath);
}

MediaItem mediaItemFor(Track track, {CoverLocator cover = fileCover}) {
  return MediaItem(
    id: track.id.key,
    title: track.displayTitle,
    artist: track.displayArtist,
    album: track.album,
    duration: track.duration,
    artUri: cover(track),
  );
}

List<MediaItem> mediaQueueFor(
  PlayerSnapshot snapshot, {
  CoverLocator cover = fileCover,
}) {
  return [
    for (final key in snapshot.queue.items)
      if (snapshot.tracks[key] case final track?)
        mediaItemFor(track, cover: cover),
  ];
}

/// 远端曲目的封面地址：来源已经加载时才有。放在这里是为了锁屏、控制中心与界面用同一套规则。
Uri? remoteCover(Map<String, MusicSource> sources, Track track) {
  final coverPath = track.coverPath;
  if (coverPath == null) {
    return null;
  }
  if (track.id.kind == SourceKind.subsonic ||
      track.id.kind == SourceKind.jellyfin) {
    final sourceId = track.id.sourceId;
    final source = sourceId == null ? null : sources[sourceId];
    return source?.coverUri(coverPath, size: 1024);
  }
  return fileCover(track);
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
      LoopMode.off => AudioServiceRepeatMode.none,
      LoopMode.one => AudioServiceRepeatMode.one,
      LoopMode.all => AudioServiceRepeatMode.all,
    },
    shuffleMode: snapshot.shuffle
        ? AudioServiceShuffleMode.all
        : AudioServiceShuffleMode.none,
    queueIndex: snapshot.queue.index,
    updateTime: updateTime,
  );
}

LoopMode repeatModeFrom(AudioServiceRepeatMode mode) {
  return switch (mode) {
    AudioServiceRepeatMode.one => LoopMode.one,
    AudioServiceRepeatMode.all || AudioServiceRepeatMode.group => LoopMode.all,
    AudioServiceRepeatMode.none => LoopMode.off,
  };
}
