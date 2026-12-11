import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/audio/audio_backend.dart';
import 'package:muse_player/audio/media_session.dart';
import 'package:muse_player/audio/play_queue.dart';
import 'package:muse_player/audio/player_controller.dart';

import '../support/tracks.dart';

void main() {
  final a = local('a');
  final b = local('b');
  final c = local('c');

  PlayerSnapshot snapshot({
    required bool playing,
    PlayerStatus status = PlayerStatus.ready,
  }) {
    return PlayerSnapshot(
      queue: const PlayQueue()
          .replaceWith([a.id.key, b.id.key, c.id.key], startIndex: 1)
          .setRepeat(RepeatMode.one)
          .setShuffle(true, random: Random(1)),
      tracks: {a.id.key: a, b.id.key: b, c.id.key: c},
      status: status,
      playing: playing,
      position: const Duration(seconds: 12),
      repeat: RepeatMode.one,
    );
  }

  test('曲目映射成系统媒体项：空歌手退回未知艺术家，封面是本地文件', () {
    final item = mediaItemFor(
      a.copyWith(
        artist: '',
        album: '专辑',
        duration: const Duration(seconds: 61),
        coverPath: '/covers/x.png',
      ),
    );
    expect(item.id, a.id.key);
    expect(item.title, 'A');
    expect(item.artist, '未知艺术家');
    expect(item.album, '专辑');
    expect(item.duration, const Duration(seconds: 61));
    expect(item.artUri, Uri.file('/covers/x.png'));
    expect(mediaItemFor(b).artUri, isNull);

    final queue = mediaQueueFor(snapshot(playing: true));
    expect(queue.map((item) => item.id), [a.id.key, b.id.key, c.id.key]);
  });

  test('播放状态：播放中显示暂停键，暂停时显示播放键；循环、随机、队列位置都传给系统', () {
    final now = DateTime.now();
    final playingState = playbackStateFor(
      snapshot(playing: true),
      updateTime: now,
    );
    expect(playingState.processingState, AudioProcessingState.ready);
    expect(playingState.playing, isTrue);
    expect(playingState.controls.map((control) => control.action), [
      MediaAction.skipToPrevious,
      MediaAction.pause,
      MediaAction.skipToNext,
    ]);
    expect(playingState.repeatMode, AudioServiceRepeatMode.one);
    expect(playingState.shuffleMode, AudioServiceShuffleMode.all);
    expect(playingState.queueIndex, 1);
    expect(playingState.updatePosition, const Duration(seconds: 12));

    final pausedState = playbackStateFor(
      snapshot(playing: false),
      updateTime: now,
    );
    expect(pausedState.controls[1].action, MediaAction.play);
    expect(pausedState.position, const Duration(seconds: 12));

    final completedState = playbackStateFor(
      snapshot(playing: false, status: PlayerStatus.completed),
      updateTime: now,
    );
    expect(completedState.processingState, AudioProcessingState.completed);
  });

  test('系统的循环模式映射回队列的循环', () {
    expect(repeatModeFrom(AudioServiceRepeatMode.none), RepeatMode.off);
    expect(repeatModeFrom(AudioServiceRepeatMode.one), RepeatMode.one);
    expect(repeatModeFrom(AudioServiceRepeatMode.all), RepeatMode.all);
    expect(repeatModeFrom(AudioServiceRepeatMode.group), RepeatMode.all);
  });
}
