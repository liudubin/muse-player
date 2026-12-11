import 'dart:async';

import 'package:just_audio/just_audio.dart' as ja;

import 'audio_backend.dart';
import 'play_queue.dart';

/// 引擎 A：just_audio。后台播放、锁屏控制、AirPlay、HLS 与网络流都靠它。
class JustAudioBackend implements AudioBackend {
  JustAudioBackend() {
    _player = ja.AudioPlayer();
    _errors = StreamController<Object>.broadcast();
    _subscriptions.add(
      _player.errorStream.listen(_errors.add, onError: _errors.add),
    );
    _subscriptions.add(
      _player.playbackEventStream.listen((event) {
        if (event.errorCode != null) {
          _errors.add(StateError('${event.errorCode}: ${event.errorMessage}'));
        }
      }),
    );
  }

  late final ja.AudioPlayer _player;
  late final StreamController<Object> _errors;
  final List<StreamSubscription<Object?>> _subscriptions = [];

  @override
  Future<void> setQueue(List<Playable> items) async {
    final sources = <ja.AudioSource>[
      for (final item in items)
        if (item.uri case final uri?)
          ja.AudioSource.uri(
            uri,
            headers: item.headers,
            tag: item.track.id.key,
          ),
    ];
    if (sources.length != items.length) {
      throw StateError('有曲目没有播放地址');
    }
    await _player.setAudioSources(sources, preload: false);
  }

  @override
  Future<void> playIndex(int index, {Duration? startPosition}) {
    return _player.seek(startPosition ?? Duration.zero, index: index);
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> setRepeat(LoopMode mode) {
    return _player.setLoopMode(switch (mode) {
      LoopMode.off => ja.LoopMode.off,
      LoopMode.all => ja.LoopMode.all,
      LoopMode.one => ja.LoopMode.one,
    });
  }

  @override
  Stream<Duration> get position => _player.positionStream;

  @override
  Stream<Duration?> get duration => _player.durationStream;

  @override
  Stream<bool> get playing =>
      _player.playerStateStream.map((state) => state.playing).distinct();

  @override
  Stream<int?> get currentIndex => _player.currentIndexStream;

  @override
  Stream<PlayerStatus> get status {
    return _player.processingStateStream.map((state) {
      switch (state) {
        case ja.ProcessingState.idle:
          return PlayerStatus.idle;
        case ja.ProcessingState.loading:
          return PlayerStatus.loading;
        case ja.ProcessingState.buffering:
          return PlayerStatus.buffering;
        case ja.ProcessingState.ready:
          return PlayerStatus.ready;
        case ja.ProcessingState.completed:
          return PlayerStatus.completed;
      }
    }).distinct();
  }

  @override
  Stream<Object> get errors => _errors.stream;

  @override
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    unawaited(_errors.close());
    await _player.dispose();
  }
}
