import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/audio/audio_backend.dart';
import 'package:muse_player/audio/playable_resolver.dart';
import 'package:muse_player/audio/player_controller.dart';
import 'package:muse_player/domain/library_models.dart';
import 'package:muse_player/domain/music_source.dart';
import 'package:muse_player/domain/track.dart';

import '../support/fake_backend.dart';
import '../support/tracks.dart';

/// 播放前把曲目变成可播放的地址：本地的用文件，远端的问它所属的服务器。
void main() {
  const remote = TrackId.remote(
    kind: SourceKind.subsonic,
    sourceId: 'srv-1',
    remoteId: 's-1',
  );
  final remoteTrack = Track(
    id: remote,
    title: '夜车窗外',
    artist: '远灯',
    duration: const Duration(seconds: 180),
  );
  // 标识里没写服务器的远端曲目：老的队列快照或别处构造出来的。
  const orphan = TrackId(kind: SourceKind.subsonic, value: 's-9');

  test('曲目标识：远端的带服务器前缀，拆得开；服务器上的 id 可以是路径', () {
    expect(remote.sourceId, 'srv-1');
    expect(remote.remoteId, 's-1');
    expect(remote.key, 'subsonic:srv-1/s-1');
    expect(TrackId.parse(remote.key), remote);
    const pathLike = TrackId.remote(
      kind: SourceKind.subsonic,
      sourceId: 'srv-1',
      remoteId: 'a/b/c.mp3',
    );
    expect(pathLike.remoteId, 'a/b/c.mp3');
    expect(orphan.sourceId, isNull);
    expect(orphan.remoteId, 's-9');
    // 本地曲目的值是相对路径，开头的文件夹不会被当成服务器。
    const insideFolder = TrackId(kind: SourceKind.local, value: '文件夹/歌.mp3');
    expect(insideFolder.sourceId, isNull);
    expect(insideFolder.remoteId, '文件夹/歌.mp3');
    expect(local('x').id.sourceId, isNull);
    expect(local('x').id.remoteId, local('x').id.value);
  });

  test('只认本地地址的解析器：有文件地址的给地址，没有的给空', () async {
    const resolver = LocalPlayableResolver();
    final localTrack = local('a.mp3');
    final playable = await resolver.resolve(localTrack);
    expect(playable!.uri, localTrack.location);
    expect(playable.track, localTrack);
    expect(await resolver.resolve(remoteTrack), isNull);
  });

  test('按来源分发：远端曲目交给它所属的服务器，本地与电台走回退', () async {
    final asked = <String>[];
    final source = _FakeSource(id: 'srv-1');
    final resolver = SourcePlayableResolver(
      sourceFor: (sourceId) async {
        asked.add(sourceId);
        return source;
      },
    );
    final playable = (await resolver.resolve(remoteTrack))!;
    expect(asked, ['srv-1']);
    expect(
      playable.uri.toString(),
      'https://music.example.com/rest/stream?id=s-1',
    );
    expect(source.resolved.single.id, remote);

    final localTrack = local('b.mp3');
    expect((await resolver.resolve(localTrack))!.uri, localTrack.location);
    expect(asked, ['srv-1']);
  });

  test('不知道属于哪台服务器的远端曲目说清楚；服务器取不到时把原因带出来', () async {
    final resolver = SourcePlayableResolver(
      sourceFor: (sourceId) async =>
          throw const MusicSourceException('这台服务器已经被移除了'),
    );
    await expectLater(
      resolver.resolve(const Track(id: orphan, title: '旧歌')),
      throwsA(
        isA<MusicSourceException>().having(
          (error) => error.message,
          'message',
          contains('不知道属于哪台服务器'),
        ),
      ),
    );
    await expectLater(
      resolver.resolve(remoteTrack),
      throwsA(
        isA<MusicSourceException>().having(
          (error) => error.message,
          'message',
          contains('已经被移除'),
        ),
      ),
    );
  });

  test('可以事后安装：装之前只认本地，装上之后会问服务器', () async {
    final registry = ResolverRegistry();
    expect(await registry.resolve(remoteTrack), isNull);
    registry.install(
      SourcePlayableResolver(
        sourceFor: (sourceId) async => _FakeSource(id: sourceId),
      ),
    );
    expect(await registry.resolve(remoteTrack), isNotNull);
  });

  group('播放器', () {
    late FakeBackend backend;
    late PlayerController controller;

    tearDown(() async {
      await controller.dispose();
      await backend.close();
    });

    test('队列里的远端曲目在下发给引擎前换到地址；换不到的被跳过并说明原因', () async {
      backend = FakeBackend();
      controller = PlayerController(backend: backend);
      controller.resolver = SourcePlayableResolver(
        sourceFor: (sourceId) async {
          if (sourceId == 'srv-gone') {
            throw const MusicSourceException('连不上服务器，请检查地址和网络');
          }
          return _FakeSource(id: sourceId);
        },
      );
      final errors = <Object>[];
      controller.errors.listen(errors.add);
      final a = local('a.mp3');
      final c = local('c.mp3');
      final gone = Track(
        id: const TrackId.remote(
          kind: SourceKind.subsonic,
          sourceId: 'srv-gone',
          remoteId: 's-2',
        ),
        title: '失联的歌',
      );

      await controller.setTracks([a, remoteTrack, gone, c], startIndex: 1);

      // 引擎拿到的是解析后的顺序：本地、远端、本地；失联的那首被跳过。
      expect(backend.keys, [a.id.key, remoteTrack.id.key, c.id.key]);
      expect(backend.queue[1].uri.toString(), contains('/rest/stream'));
      expect(backend.queue[1].uri.toString(), isNot(contains('srv-1')));
      // 队列里仍保留全部曲目，位置也对得上。
      expect(controller.snapshot.queue.items, hasLength(4));
      expect(controller.snapshot.current?.id, remoteTrack.id);
      expect(backend.index, 1);
      expect(errors, hasLength(1));
      expect(errors.single, contains('失联的歌'));
      expect(errors.single, contains('连不上服务器'));
    });
  });
}

class _FakeSource implements MusicSource {
  _FakeSource({required this.id});

  @override
  final String id;

  final resolved = <Track>[];

  @override
  SourceKind get kind => SourceKind.subsonic;

  @override
  Playable resolvePlayable(Track track) {
    resolved.add(track);
    return Playable(
      track: track,
      uri: Uri.parse(
        'https://music.example.com/rest/stream?id=${track.id.remoteId}',
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
