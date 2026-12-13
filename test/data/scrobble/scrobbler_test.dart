import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/data/scrobble/lastfm_api.dart';
import 'package:muse_player/data/scrobble/scrobbler.dart';
import 'package:muse_player/domain/track.dart';

void main() {
  late _FakeApi api;
  late _MemoryStore store;
  late Scrobbler scrobbler;
  final playedAt = DateTime(2026, 12, 13, 21);

  const track = Track(
    id: TrackId(kind: SourceKind.local, value: 'a.mp3'),
    title: '夜车窗外',
    artist: '远灯',
    album: '通勤',
    duration: Duration(seconds: 232),
  );

  setUp(() {
    api = _FakeApi();
    store = _MemoryStore();
    scrobbler = Scrobbler(
      api: api,
      store: store,
      sessionKey: 'sk',
      now: () => playedAt,
    );
  });

  group('countsAsPlay', () {
    test('满四分钟算', () {
      expect(
        Scrobbler.countsAsPlay(
          const Duration(minutes: 4),
          const Duration(minutes: 10),
        ),
        isTrue,
      );
    });

    test('听够一半算', () {
      expect(
        Scrobbler.countsAsPlay(
          const Duration(seconds: 116),
          const Duration(seconds: 232),
        ),
        isTrue,
      );
      expect(
        Scrobbler.countsAsPlay(
          const Duration(seconds: 100),
          const Duration(seconds: 232),
        ),
        isFalse,
      );
    });

    test('不知道总长时两分钟就算', () {
      expect(Scrobbler.countsAsPlay(const Duration(minutes: 2), null), isTrue);
      expect(
        Scrobbler.countsAsPlay(const Duration(seconds: 30), null),
        isFalse,
      );
    });
  });

  group('Scrobbler', () {
    test('听够了入队并发出去', () async {
      await scrobbler.onTrackFinished(
        track,
        const Duration(minutes: 3),
        track.duration,
      );
      expect(api.sent, hasLength(1));
      expect(api.sent.single.artist, '远灯');
      expect(api.sent.single.track, '夜车窗外');
      expect(api.sent.single.duration, const Duration(seconds: 232));
      expect(await store.pending(), isEmpty);
    });

    test('没听够不入队', () async {
      await scrobbler.onTrackFinished(
        track,
        const Duration(seconds: 30),
        track.duration,
      );
      expect(api.sent, isEmpty);
      expect(await store.pending(), isEmpty);
    });

    test('没艺术家不入队', () async {
      const noArtist = Track(
        id: TrackId(kind: SourceKind.local, value: 'x.mp3'),
        title: '没署名',
      );
      await scrobbler.onTrackFinished(
        noArtist,
        const Duration(minutes: 5),
        null,
      );
      expect(api.sent, isEmpty);
    });

    test('没登录时攒着不发', () async {
      final noLogin = Scrobbler(
        api: api,
        store: store,
        sessionKey: null,
        now: () => playedAt,
      );
      await noLogin.onTrackFinished(
        track,
        const Duration(minutes: 5),
        track.duration,
      );
      expect(api.sent, isEmpty);
      expect(await store.pending(), hasLength(1));
    });

    test('网络不通时留着下次再试', () async {
      api.failWith = const LastFmException('连不上', code: 0);
      await scrobbler.onTrackFinished(
        track,
        const Duration(minutes: 5),
        track.duration,
      );
      expect(await store.pending(), hasLength(1));
    });

    test('会话过期时抛出去，不继续发', () async {
      api.failWith = const LastFmException('会话过期', code: 9);
      await expectLater(
        scrobbler.onTrackFinished(
          track,
          const Duration(minutes: 5),
          track.duration,
        ),
        throwsA(isA<LastFmException>()),
      );
    });

    test('flush 按顺序把攒着的都发了', () async {
      api.failWith = const LastFmException('连不上', code: 0);
      await scrobbler.onTrackFinished(
        track,
        const Duration(minutes: 5),
        track.duration,
      );
      await scrobbler.onTrackFinished(
        track,
        const Duration(minutes: 5),
        track.duration,
      );
      expect(await store.pending(), hasLength(2));
      api.failWith = null;
      await scrobbler.flush();
      expect(api.sent, hasLength(2));
      expect(await store.pending(), isEmpty);
    });
  });
}

class _Sent {
  const _Sent(this.artist, this.track, this.duration);

  final String artist;
  final String track;
  final Duration duration;
}

class _FakeApi implements LastFmApi {
  final sent = <_Sent>[];
  LastFmException? failWith;

  @override
  Future<void> scrobble({
    required String sessionKey,
    required String artist,
    required String track,
    String? album,
    required Duration duration,
    required DateTime playedAt,
  }) async {
    final fail = failWith;
    if (fail != null) throw fail;
    sent.add(_Sent(artist, track, duration));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _MemoryStore implements ScrobbleQueueStore {
  final entries = <ScrobbleEntry>[];
  var _nextId = 1;

  @override
  Future<List<ScrobbleEntry>> pending() async => List.of(entries);

  @override
  Future<void> add(ScrobbleEntry entry) async {
    entries.add(
      ScrobbleEntry(
        id: _nextId++,
        artist: entry.artist,
        track: entry.track,
        album: entry.album,
        duration: entry.duration,
        playedAt: entry.playedAt,
      ),
    );
  }

  @override
  Future<void> remove(int id) async {
    entries.removeWhere((e) => e.id == id);
  }
}
