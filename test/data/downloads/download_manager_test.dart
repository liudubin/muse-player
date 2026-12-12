import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse_player/audio/audio_backend.dart';
import 'package:muse_player/audio/playable_resolver.dart';
import 'package:muse_player/data/db/database.dart';
import 'package:muse_player/data/downloads/download_manager.dart';
import 'package:muse_player/domain/library_models.dart';
import 'package:muse_player/domain/music_source.dart';
import 'package:muse_player/domain/server.dart';
import 'package:muse_player/domain/track.dart';

/// 离线下载：下载到本地文件，播放时优先用本地文件，断网也能播。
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

  late MuseDatabase db;
  late Directory root;
  late _RecordingSource source;
  late DownloadManager manager;
  final requests = <http.Request>[];

  setUp(() async {
    db = MuseDatabase(NativeDatabase.memory());
    root = Directory.systemTemp.createTempSync('muse-downloads-');
    requests.clear();
    source = _RecordingSource();
    manager = DownloadManager(
      db: db,
      root: root,
      sourceFor: (sourceId) async => source,
      clientFactory: () => MockClient((request) async {
        requests.add(request);
        return http.Response.bytes(
          utf8.encode('fakemp3data-${request.url.queryParameters['id']}'),
          200,
          headers: {'content-type': 'audio/mpeg'},
        );
      }),
      now: () => DateTime(2026, 5, 1, 9),
    );
  });

  tearDown(() async {
    await db.close();
    root.deleteSync(recursive: true);
  });

  test('下载：文件落在按服务器分层的目录里，记录进了表；重复下载直接复用', () async {
    final file = await manager.download(remote('a/b 歌.mp3'));
    expect(file.existsSync(), isTrue);
    expect(file.readAsStringSync(), 'fakemp3data-a/b 歌.mp3');
    expect(file.path, contains('/srv-1/'));

    final row = (await db.downloadedTrack(remote('a/b 歌.mp3').id.key))!;
    expect(row.serverId, 'srv-1');
    expect(row.filePath, file.path);
    expect(row.sizeBytes, file.lengthSync());
    expect(row.downloadedAt, DateTime(2026, 5, 1, 9));

    // 第二次下载不发请求：文件还在就直接用。
    final count = requests.length;
    final again = await manager.download(remote('a/b 歌.mp3'));
    expect(again.path, file.path);
    expect(requests.length, count);
  });

  test('下载要带认证头；服务器出错与连不上各有说明', () async {
    await manager.download(remote('a'));
    final request = requests.single;
    expect(request.url.path, endsWith('/rest/stream.view'));
    expect(request.headers['Accept'], isNotNull);

    // 服务器返回错误码：说明里带状态码，不带凭据。
    var failing = _FailingSource();
    final broken = DownloadManager(
      db: db,
      root: root,
      sourceFor: (sourceId) async => failing,
      clientFactory: () =>
          MockClient((request) async => http.Response('later', 503)),
    );
    await expectLater(
      broken.download(remote('b')),
      throwsA(
        isA<MusicSourceException>().having(
          (error) => error.message,
          'message',
          '下载失败：服务器返回了 HTTP 503',
        ),
      ),
    );
    expect(await db.downloadedTrack(remote('b').id.key), isNull);

    // 连不上：说网络的问题。
    failing = _FailingSource();
    final offline = DownloadManager(
      db: db,
      root: root,
      sourceFor: (sourceId) async => failing,
      clientFactory: () =>
          MockClient((request) async => throw http.ClientException('refused')),
    );
    await expectLater(
      offline.download(remote('c')),
      throwsA(
        isA<MusicSourceException>().having(
          (error) => error.message,
          'message',
          '连不上服务器，请检查地址和网络',
        ),
      ),
    );
    expect(await db.downloadedTrack(remote('c').id.key), isNull);
  });

  test('移除：文件与记录都没了；文件已被人删掉也算成功', () async {
    final file = await manager.download(remote('a'));
    await manager.remove(remote('a'));
    expect(file.existsSync(), isFalse);
    expect(await db.downloadedTrack(remote('a').id.key), isNull);
    expect(await manager.localFile(remote('a')), isNull);

    // 文件被人手动删了：再移除一次不崩。
    final file2 = await manager.download(remote('b'));
    file2.deleteSync();
    await manager.remove(remote('b'));
    expect(await db.downloadedTrack(remote('b').id.key), isNull);
  });

  test('解析器优先用本地文件；没有下载过的照旧问服务器', () async {
    final local = await manager.download(remote('a'));
    final asked = <String>[];
    final resolver = SourcePlayableResolver(
      sourceFor: (sourceId) async {
        asked.add(sourceId);
        return source;
      },
      downloads: manager,
    );
    final playable = (await resolver.resolve(remote('a')))!;
    // 本地文件，没向服务器要播放地址。
    expect(playable.uri!.isScheme('file'), isTrue);
    expect(playable.uri!.path, local.path);
    // 有本地文件就不问来源。
    expect(asked, isEmpty);

    // 没下载过的：照旧给服务器地址。
    final streamed = (await resolver.resolve(remote('z')))!;
    expect(streamed.uri!.isScheme('https'), isTrue);
    expect(asked, ['srv-1']);
  });

  test('数据库从第 3 版升级：服务器在，下载表是空的', () async {
    await db.close();
    final directory = Directory.systemTemp.createTempSync('muse-dl-upgrade-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/muse.sqlite');

    final old = MuseDatabase(NativeDatabase(file));
    await old.upsertServer(
      ServerConfig(
        id: 'srv-x',
        kind: SourceKind.subsonic,
        name: 'x',
        address: Uri.parse('https://x.example.com'),
        username: 'u',
        deviceId: 'd',
        createdAt: DateTime(2026),
      ),
    );
    await old.customStatement(
      'DROP TABLE "${old.downloadedTracks.actualTableName}"',
    );
    await old.customStatement('PRAGMA user_version = 3');
    await old.close();

    final upgraded = MuseDatabase(NativeDatabase(file));
    addTearDown(upgraded.close);
    expect((await upgraded.select(upgraded.servers).get()).single.id, 'srv-x');
    expect(await upgraded.select(upgraded.downloadedTracks).get(), isEmpty);
  });
}

class _RecordingSource implements MusicSource {
  @override
  final String id = 'srv-1';

  @override
  SourceKind get kind => SourceKind.subsonic;

  @override
  Playable resolvePlayable(Track track) {
    return Playable(
      track: track,
      uri: Uri.parse(
        'https://music.example.com/rest/stream.view?id=${track.id.remoteId}',
      ),
      headers: const {'Accept': '*/*'},
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingSource implements MusicSource {
  @override
  final String id = 'srv-1';

  @override
  SourceKind get kind => SourceKind.subsonic;

  @override
  Playable resolvePlayable(Track track) {
    return Playable(
      track: track,
      uri: Uri.parse('https://music.example.com/rest/stream'),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
