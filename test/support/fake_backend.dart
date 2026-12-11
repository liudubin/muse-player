import 'dart:async';

import 'package:muse_player/audio/audio_backend.dart';
import 'package:muse_player/audio/play_queue.dart';

/// 记录调用的假引擎：顺序、循环、随机都由控制器决定，这里只忠实执行。
class FakeBackend implements AudioBackend {
  List<Playable> queue = const [];
  int? index;
  bool isPlaying = false;
  Duration lastSeek = Duration.zero;
  LoopMode repeat = LoopMode.off;
  final calls = <String>[];
  final indexSink = StreamController<int?>.broadcast(sync: true);
  final statusSink = StreamController<PlayerStatus>.broadcast(sync: true);
  final positionSink = StreamController<Duration>.broadcast(sync: true);
  final playingSink = StreamController<bool>.broadcast(sync: true);
  final errorSink = StreamController<Object>.broadcast(sync: true);

  List<String> get keys => [for (final item in queue) item.track.id.key];

  /// 模拟引擎自动连播到某一项。
  void autoAdvance(int engineIndex) {
    index = engineIndex;
    indexSink.add(engineIndex);
  }

  /// 模拟整张列表播完。
  void finish() {
    isPlaying = false;
    statusSink.add(PlayerStatus.completed);
    playingSink.add(false);
  }

  @override
  Future<void> setQueue(List<Playable> items) async {
    queue = items;
    index = items.isEmpty ? null : 0;
    calls.add('setQueue:${items.length}');
  }

  @override
  Future<void> playIndex(int position, {Duration? startPosition}) async {
    index = position;
    lastSeek = startPosition ?? Duration.zero;
    calls.add('playIndex:$position');
  }

  @override
  Future<void> play() async {
    isPlaying = true;
    playingSink.add(true);
  }

  @override
  Future<void> pause() async {
    isPlaying = false;
    playingSink.add(false);
  }

  @override
  Future<void> seek(Duration position) async {
    lastSeek = position;
  }

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> setRepeat(LoopMode mode) async {
    repeat = mode;
  }

  @override
  Stream<int?> get currentIndex => indexSink.stream;

  @override
  Stream<Duration?> get duration => const Stream.empty();

  @override
  Stream<Object> get errors => errorSink.stream;

  @override
  Stream<Duration> get position => positionSink.stream;

  @override
  Stream<bool> get playing => playingSink.stream;

  @override
  Stream<PlayerStatus> get status => statusSink.stream;

  @override
  Future<void> dispose() async {}

  Future<void> close() async {
    // 都不等完成通知：挂着的监听器会让 close() 永不返回。
    unawaited(indexSink.close());
    unawaited(statusSink.close());
    unawaited(positionSink.close());
    unawaited(playingSink.close());
    unawaited(errorSink.close());
  }
}
