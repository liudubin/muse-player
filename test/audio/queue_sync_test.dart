import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/audio/audio_backend.dart';
import 'package:muse_player/audio/playable_resolver.dart';
import 'package:muse_player/audio/player_controller.dart';
import 'package:muse_player/audio/queue_sync.dart';
import 'package:muse_player/domain/library_models.dart';
import 'package:muse_player/domain/music_source.dart';
import 'package:muse_player/domain/track.dart';

import '../support/fake_backend.dart';
import '../support/tracks.dart';

/// 把队列存到服务器，并接着别的设备听。
void main() {
  Track remote(String id) => Track(
    id: TrackId.remote(
      kind: SourceKind.subsonic,
      sourceId: 'srv-1',
      remoteId: id,
    ),
    title: '歌 $id',
    duration: const Duration(seconds: 200),
  );
  Track otherServer(String id) => Track(
    id: TrackId.remote(
      kind: SourceKind.jellyfin,
      sourceId: 'srv-2',
      remoteId: id,
    ),
    title: '另一台 $id',
  );

  late FakeBackend backend;
  late PlayerController player;
  late _RecordingSource source;
  late DateTime now;
  late List<QueueOffer> asked;
  var answer = false;

  PlayerController makePlayer() => PlayerController(
    backend: backend,
    resolver: SourcePlayableResolver(sourceFor: (sourceId) async => source),
  );

  QueueSync makeSync({Duration throttle = const Duration(seconds: 15)}) {
    return QueueSync(
      player: player,
      sourceFor: (sourceId) async => source,
      ask: (offer) async {
        asked.add(offer);
        return answer;
      },
      throttle: throttle,
      now: () => now,
    );
  }

  setUp(() {
    backend = FakeBackend();
    player = makePlayer();
    source = _RecordingSource();
    now = DateTime(2026, 5, 1, 20);
    asked = [];
    answer = false;
  });

  tearDown(() async {
    await player.dispose();
    await backend.close();
  });

  test('队列里是服务器上的曲目：立刻存一次，之后的改动攒到 15 秒再存', () {
    fakeAsync((async) {
      final sync = makeSync()..attach();
      async.flushMicrotasks();
      player.setTracks([remote('a'), remote('b'), remote('c')], startIndex: 1);
      async.flushMicrotasks();
      expect(source.saved, hasLength(1));
      expect(source.saved.single.$1.map((track) => track.id.remoteId), [
        'a',
        'b',
        'c',
      ]);
      expect(source.saved.single.$2, 1);
      expect(source.saved.single.$3, Duration.zero);

      // 5 秒后换了歌：不立刻存。
      now = now.add(const Duration(seconds: 5));
      player.playAt(2);
      async.flushMicrotasks();
      expect(source.saved, hasLength(1));

      // 到 15 秒时存最后一次的状态。
      now = now.add(const Duration(seconds: 10));
      async.elapse(const Duration(seconds: 10));
      async.flushMicrotasks();
      expect(source.saved, hasLength(2));
      expect(source.saved.last.$2, 2);

      // 15 秒内没有新改动：不再存。
      now = now.add(const Duration(seconds: 30));
      async.elapse(const Duration(seconds: 30));
      async.flushMicrotasks();
      expect(source.saved, hasLength(2));
      sync.detach();
    });
  });

  test('混合队列只存该服务器的那一段；当前曲目不是服务器上的就不存', () {
    fakeAsync((async) {
      final sync = makeSync()..attach();
      async.flushMicrotasks();
      final localTrack = local('x.mp3');
      player.setTracks([
        localTrack,
        remote('a'),
        otherServer('z'),
        remote('b'),
      ], startIndex: 1);
      async.flushMicrotasks();
      expect(source.saved, hasLength(1));
      expect(source.saved.single.$1.map((track) => track.id.remoteId), [
        'a',
        'b',
      ]);
      expect(source.saved.single.$2, 0);

      // 播到本地曲目：没有要存的。
      source.saved.clear();
      player.playAt(0);
      async.flushMicrotasks();
      expect(source.saved, isEmpty);

      // 另一台服务器的曲目：会去问那台服务器，而不是这台。
      player.playAt(2);
      async.flushMicrotasks();
      expect(source.saved, isEmpty);
      sync.detach();
    });
  });

  test('进后台时立刻存待存的内容；存不上不崩，下一次照常再存', () async {
    final sync = makeSync();
    sync.attach();
    await player.setTracks([remote('a'), remote('b')], startIndex: 0);
    await Future<void>.delayed(Duration.zero);
    expect(source.saved, hasLength(1));

    source.failNext = true;
    source.saved.clear();
    player.playAt(1);
    await Future<void>.delayed(Duration.zero);
    expect(source.saved, isEmpty);
    expect(source.attempts, 2);

    await sync.flush();
    expect(source.saved, hasLength(1));
    expect(source.saved.single.$2, 1);
    sync.detach();
  });

  test('回到前台：别的设备五分钟内换过歌、而且和这里不一样，才问；答应了就接着听', () async {
    final sync = makeSync();
    sync.attach();
    await player.setTracks([remote('a'), remote('b')], startIndex: 0);

    // 太久以前换的：不问。
    source.remoteQueue = RemotePlayQueue(
      entries: [remote('x'), remote('y')],
      current: 'y',
      position: const Duration(seconds: 30),
      changed: now.subtract(const Duration(minutes: 6)),
    );
    await sync.restore(['srv-1']);
    expect(asked, isEmpty);

    // 五分钟内换的、和这里不同：问。
    source.remoteQueue = RemotePlayQueue(
      entries: [remote('x'), remote('y')],
      current: 'y',
      position: const Duration(seconds: 30),
      changed: now.subtract(const Duration(minutes: 2)),
      username: '书房的平板',
    );
    answer = false;
    await sync.restore(['srv-1']);
    expect(asked, hasLength(1));
    expect(asked.single.title, '歌 y');
    expect(asked.single.username, '书房的平板');
    expect(player.snapshot.current?.id.remoteId, 'a');

    answer = true;
    await sync.restore(['srv-1']);
    expect(player.snapshot.queue.items, hasLength(2));
    expect(player.snapshot.current?.id.remoteId, 'y');
    expect(player.position, const Duration(seconds: 30));

    // 和这里正在听的是同一首：不问。
    asked.clear();
    await sync.restore(['srv-1']);
    expect(asked, isEmpty);

    // 服务器上没有队列：不问。
    source.remoteQueue = null;
    await sync.restore(['srv-1']);
    expect(asked, isEmpty);
    sync.detach();
  });

  test('同一时刻只会挂一个计时器；拆掉之后不再存', () {
    fakeAsync((async) {
      final sync = makeSync()..attach();
      async.flushMicrotasks();
      player.setTracks([remote('a')], startIndex: 0);
      async.flushMicrotasks();
      player.playAt(0);
      player.playAt(0);
      player.playAt(0);
      async.flushMicrotasks();
      expect(async.pendingTimers.length, lessThanOrEqualTo(1));
      sync.detach();
      expect(async.pendingTimers, isEmpty);
      source.saved.clear();
      now = now.add(const Duration(seconds: 60));
      async.elapse(const Duration(seconds: 60));
      async.flushMicrotasks();
      expect(source.saved, isEmpty);
    });
  });
}

class _RecordingSource implements MusicSource {
  @override
  final String id = 'srv-1';

  final saved = <(List<Track>, int, Duration)>[];
  var attempts = 0;
  var failNext = false;
  RemotePlayQueue? remoteQueue;

  @override
  SourceKind get kind => SourceKind.subsonic;

  @override
  Playable resolvePlayable(Track track) {
    return Playable(
      track: track,
      uri: Uri.parse(
        'https://music.example.com/stream?id=${track.id.remoteId}',
      ),
    );
  }

  @override
  Future<void> savePlayQueue(
    List<Track> queue,
    int current,
    Duration position,
  ) async {
    attempts += 1;
    if (failNext) {
      failNext = false;
      throw const MusicSourceException('连不上服务器，请检查地址和网络');
    }
    saved.add((queue, current, position));
  }

  @override
  Future<RemotePlayQueue?> getPlayQueue() async => remoteQueue;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
