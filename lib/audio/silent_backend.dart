import 'dart:async';

import 'audio_backend.dart';
import 'play_queue.dart';

/// 不出声的引擎：给截图与预览用。它只会让进度条按秒往前走。
class SilentBackend implements AudioBackend {
  final _index = StreamController<int?>.broadcast(sync: true);
  final _position = StreamController<Duration>.broadcast(sync: true);
  final _playing = StreamController<bool>.broadcast(sync: true);
  final _status = StreamController<PlayerStatus>.broadcast(sync: true);
  final _errors = StreamController<Object>.broadcast();
  Timer? _ticker;
  var _at = Duration.zero;

  @override
  Future<void> setQueue(List<Playable> items) async {
    _at = Duration.zero;
    _index.add(items.isEmpty ? null : 0);
  }

  @override
  Future<void> playIndex(int index, {Duration? startPosition}) async {
    _at = startPosition ?? Duration.zero;
    _index.add(index);
    _position.add(_at);
  }

  @override
  Future<void> play() async {
    _ticker?.cancel();
    _status.add(PlayerStatus.ready);
    _playing.add(true);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      _at += const Duration(seconds: 1);
      _position.add(_at);
    });
  }

  @override
  Future<void> pause() async {
    _ticker?.cancel();
    _playing.add(false);
  }

  @override
  Future<void> seek(Duration position) async {
    _at = position;
    _position.add(_at);
  }

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> setRepeat(LoopMode mode) async {}

  @override
  Stream<int?> get currentIndex => _index.stream;

  @override
  Stream<Duration> get position => _position.stream;

  @override
  Stream<Duration?> get duration => const Stream.empty();

  @override
  Stream<bool> get playing => _playing.stream;

  @override
  Stream<PlayerStatus> get status => _status.stream;

  @override
  Stream<Object> get errors => _errors.stream;

  /// 取消订阅与关闭广播流都不等待，理由同其它引擎。
  @override
  Future<void> dispose() async {
    _ticker?.cancel();
    unawaited(_index.close());
    unawaited(_position.close());
    unawaited(_playing.close());
    unawaited(_status.close());
    unawaited(_errors.close());
  }
}
