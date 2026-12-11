import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/audio/audio_backend.dart';
import 'package:muse_player/audio/play_queue.dart';
import 'package:muse_player/audio/player_controller.dart';
import 'package:muse_player/domain/track.dart';

/// 记录调用的假引擎：顺序、循环、随机都由控制器决定，这里只忠实执行。
class FakeBackend implements AudioBackend {
  List<Playable> queue = const [];
  int? index;
  bool isPlaying = false;
  Duration lastSeek = Duration.zero;
  RepeatMode repeat = RepeatMode.off;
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
  Future<void> setRepeat(RepeatMode mode) async {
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
    await indexSink.close();
    await statusSink.close();
    await positionSink.close();
    await playingSink.close();
    await errorSink.close();
  }
}

Track local(String name) {
  return Track(
    id: TrackId(kind: SourceKind.local, value: '1/$name.mp3'),
    title: name.toUpperCase(),
    location: Uri.file('/$name.mp3'),
  );
}

void main() {
  late FakeBackend backend;
  late PlayerController controller;
  final a = local('a');
  final b = local('b');
  final c = local('c');
  final d = local('d');
  final e = local('e');

  setUp(() {
    backend = FakeBackend();
    controller = PlayerController(backend: backend, random: Random(1));
  });

  tearDown(() async {
    await controller.dispose();
    await backend.close();
  });

  test('设置曲目后按顺序下发并从起点播放，快照回调收到变化', () async {
    final snapshots = <String>[];
    final watched = PlayerController(
      backend: backend,
      onSnapshot: (queue, position, playing) =>
          snapshots.add('${queue.index}:$playing'),
    );
    await watched.setTracks([a, b, c], startIndex: 1);

    expect(backend.keys, [a.id.key, b.id.key, c.id.key]);
    expect(backend.index, 1);
    expect(backend.isPlaying, isTrue);
    expect(watched.snapshot.current?.title, 'B');
    expect(watched.snapshot.queue.items, hasLength(3));
    expect(snapshots.last, '1:true');
    await watched.dispose();
  });

  test('引擎自动连播时同步队列位置；播完停在末尾，再点播放从第一首开始', () async {
    await controller.setTracks([a, b, c]);

    backend.autoAdvance(1);
    expect(controller.snapshot.current?.title, 'B');
    expect(controller.snapshot.position, Duration.zero);

    backend.autoAdvance(2);
    backend.finish();
    expect(controller.snapshot.isStoppedAtEnd, isTrue);
    expect(controller.snapshot.playing, isFalse);
    expect(controller.snapshot.queue.index, 2);

    await controller.toggle();
    expect(backend.index, 0);
    expect(controller.snapshot.isStoppedAtEnd, isFalse);
    expect(controller.snapshot.current?.title, 'A');
  });

  test('下一首：手动在队尾回到第一首；上一首：进度超过三秒回到开头，否则跳上一首', () async {
    await controller.setTracks([a, b, c], startIndex: 2);
    await controller.next();
    expect(backend.index, 0);
    await controller.next();
    expect(backend.index, 1);

    backend.positionSink.add(const Duration(seconds: 4));
    await controller.previous();
    expect(backend.index, 1);
    expect(backend.lastSeek, Duration.zero);

    backend.positionSink.add(const Duration(seconds: 1));
    await controller.previous();
    expect(backend.index, 0);

    await controller.previous();
    expect(backend.index, 0);
    expect(backend.lastSeek, Duration.zero);
  });

  test('随机：下发给引擎的是洗牌顺序且当前曲目排在第一位；关闭后恢复原顺序', () async {
    await controller.setTracks([a, b, c, d], startIndex: 2);
    await controller.setShuffle(true);

    expect(backend.keys.first, c.id.key);
    expect(backend.keys, hasLength(4));
    expect(backend.keys.toSet(), hasLength(4));
    expect(backend.index, 0);
    expect(controller.snapshot.current?.title, 'C');
    expect(controller.snapshot.shuffle, isTrue);

    await controller.setShuffle(false);
    expect(backend.keys, [a.id.key, b.id.key, c.id.key, d.id.key]);
    expect(backend.index, 2);
    expect(controller.snapshot.shuffle, isFalse);
  });

  test('增删移与循环：保持当前曲目和进度，循环设置传给引擎，移除当前曲目后从新曲目开头播', () async {
    await controller.setTracks([a, b, c], startIndex: 1);
    await controller.seek(const Duration(seconds: 9));

    await controller.addToQueue(d);
    expect(backend.keys, [a.id.key, b.id.key, c.id.key, d.id.key]);
    expect(backend.index, 1);
    expect(backend.lastSeek, const Duration(seconds: 9));

    await controller.playNext(e);
    expect(backend.keys, [a.id.key, b.id.key, e.id.key, c.id.key, d.id.key]);
    expect(controller.snapshot.queue.next(userInitiated: false), 2);

    await controller.removeAt(0);
    expect(backend.keys, [b.id.key, e.id.key, c.id.key, d.id.key]);
    expect(backend.index, 0);
    expect(controller.snapshot.current?.title, 'B');

    await controller.setRepeat(RepeatMode.all);
    expect(backend.repeat, RepeatMode.all);
    expect(controller.snapshot.repeat, RepeatMode.all);

    await controller.move(3, 0);
    expect(backend.keys, [d.id.key, b.id.key, e.id.key, c.id.key]);
    expect(backend.index, 1);

    await controller.removeAt(1);
    expect(controller.snapshot.current?.title, 'E');
    expect(backend.lastSeek, Duration.zero);
    expect(backend.isPlaying, isTrue);
  });

  test('清空队列后停止，错误经控制器转发', () async {
    await controller.setTracks([a, b]);
    final seen = <Object>[];
    final subscription = controller.errors.listen(seen.add);
    backend.errorSink.add(StateError('boom'));
    // 广播流异步投递，先让事件循环跑一轮。
    await Future<void>.delayed(Duration.zero);
    expect(seen, hasLength(1));

    await controller.clear();
    expect(backend.queue, isEmpty);
    expect(controller.snapshot.playing, isFalse);
    expect(controller.snapshot.queue, isEmpty);
    await subscription.cancel();
  });

  test('队列快照编解码往返，坏内容返回空', () {
    final plain = const PlayQueue()
        .replaceWith([a.id.key, b.id.key, c.id.key], startIndex: 1)
        .setRepeat(RepeatMode.all);
    final restored = decodeQueueSnapshot(
      encodeQueueSnapshot(plain, {
        a.id.key: a,
        b.id.key: b,
        c.id.key: c,
      }, const Duration(seconds: 7)),
    );
    expect(restored, isNotNull);
    expect(restored!.queue, equals(plain));
    expect(restored.tracks.map((track) => track.id.key), [
      a.id.key,
      b.id.key,
      c.id.key,
    ]);
    expect(restored.position, const Duration(seconds: 7));

    final shuffled = plain.setShuffle(true, random: Random(9));
    final restoredShuffled = decodeQueueSnapshot(
      encodeQueueSnapshot(shuffled, {
        a.id.key: a,
        b.id.key: b,
        c.id.key: c,
      }, Duration.zero),
    );
    expect(restoredShuffled!.queue, equals(shuffled));

    expect(decodeQueueSnapshot('not json'), isNull);
    expect(decodeQueueSnapshot('{"v":1,"tracks":[]}'), isNull);
    expect(
      decodeQueueSnapshot('{"v":1,"tracks":[{"kind":"bogus","value":"x"}]}'),
      isNull,
    );
  });
}
