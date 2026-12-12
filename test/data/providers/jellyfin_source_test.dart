import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse_player/data/providers/jellyfin_source.dart';
import 'package:muse_player/domain/library_models.dart';
import 'package:muse_player/domain/track.dart';

/// 服务器返回的 JSON 都带字符集声明；不带的话字符串会按 latin1 编码，遇到中文就报错。
http.Response ok(Object? body, {int status = 200}) => http.Response(
  body is String ? body : jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, Object?> song(
  String id,
  String name, {
  String albumId = 'al-1',
  int track = 1,
  int disc = 1,
}) => {
  'Name': name,
  'Id': id,
  'Type': 'Audio',
  'Album': '夜航',
  'AlbumId': albumId,
  'AlbumArtist': '远灯',
  'Artists': ['远灯'],
  'ParentIndexNumber': disc,
  'IndexNumber': track,
  'ProductionYear': 2026,
  // 180 秒，一刻 100 纳秒。
  'RunTimeTicks': 180 * 10000000,
  'Genres': ['Indie', '华语'],
  'MediaSources': [
    {'Bitrate': 320000, 'Size': 5240288},
  ],
  'UserData': {
    'PlaybackPositionTicks': 0,
    'PlayCount': 3,
    'LastPlayedDate': '2026-06-02T21:10:00.000Z',
  },
  'DateCreated': '2026-05-01T09:30:00.000Z',
};

Map<String, Object?> albumItem(String id, String name) => {
  'Name': name,
  'Id': id,
  'Type': 'MusicAlbum',
  'AlbumArtist': '远灯',
  'AlbumArtists': ['远灯'],
  'ArtistItems': [
    {'Id': 'ar-1', 'Name': '远灯'},
  ],
  'ChildCount': 2,
  'ProductionYear': 2026,
  'DateCreated': '2026-05-01T09:30:00.000Z',
};

class FakeJellyfin {
  FakeJellyfin({this.onRequest});
  final http.Response Function(http.Request request)? onRequest;
  final requests = <http.Request>[];

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);
    final custom = onRequest?.call(request);
    if (custom != null) {
      return custom;
    }
    final path = request.url.path;
    final method = request.method;
    if (method == 'GET' && path == '/System/Info/Public') {
      return ok({
        'ServerName': '家里的音乐',
        'Version': '10.10.3',
        'ProductName': 'Jellyfin Server',
      });
    }
    if (method == 'POST' && path == '/Users/AuthenticateByName') {
      return ok({
        'User': {'Id': 'u-1', 'Name': 'listen'},
        'AccessToken': 'tok-123',
        'ServerId': 's-1',
      });
    }
    if (method == 'GET' && path == '/UserViews') {
      return ok({
        'Items': [
          {'Id': 'lib-movies', 'Name': '电影', 'CollectionType': 'movies'},
          {'Id': 'lib-music', 'Name': '音乐', 'CollectionType': 'music'},
        ],
      });
    }
    if (method == 'GET' && path == '/Users/u-1') {
      return ok({'Id': 'u-1', 'Name': 'listen'});
    }
    if (method == 'GET' && path == '/Items/al-1') {
      return ok(albumItem('al-1', '夜航'));
    }
    if (method == 'GET' && path == '/Artists') {
      return ok({
        'Items': [
          {'Id': 'ar-1', 'Name': '远灯', 'Type': 'MusicArtist'},
        ],
      });
    }
    if (method == 'GET' && path == '/Playlists/pl-1/Items') {
      return ok({
        'Items': [
          {...song('s-1', '夜车窗外'), 'PlaylistItemId': 'pe-a'},
          {...song('s-2', '末班车站', track: 2), 'PlaylistItemId': 'pe-b'},
        ],
      });
    }
    if (method == 'GET' && path == '/Items/pl-1') {
      return ok({'Id': 'pl-1', 'Name': '夜跑', 'ChildCount': 2});
    }
    if (method == 'GET' && path == '/Sessions') {
      return ok([
        {
          'UserName': 'listen',
          'NowPlayingItem': song('s-7', '海上来信'),
          'PlayState': {'PositionTicks': 94 * 10000000},
        },
      ]);
    }
    if (method == 'GET' && path == '/Items') {
      final types = request.url.queryParameters['includeItemTypes'];
      if (request.url.queryParameters['parentId'] == 'al-1') {
        return ok({
          'Items': [song('s-1', '夜车窗外'), song('s-2', '末班车站', track: 2)],
        });
      }
      if (types == 'MusicAlbum') {
        final parent = request.url.queryParameters['parentId'];
        if (parent == 'lib-music') {
          return ok({
            'Items': [albumItem('al-1', '夜航'), albumItem('al-2', '慢船')],
          });
        }
        return ok({
          'Items': [song('s-1', '夜车窗外'), song('s-2', '末班车站', track: 2)],
        });
      }
      if (types == 'Playlist') {
        return ok({
          'Items': [
            {'Id': 'pl-1', 'Name': '夜跑', 'ChildCount': 2},
          ],
        });
      }
      return ok({'Items': <Object?>[]});
    }
    return ok({});
  }
}

void main() {
  const password = 'hunter2';
  late FakeJellyfin fake;
  late JellyfinSource source;
  final credentials = JellyfinCredentials(
    address: Uri.parse('https://jelly.example.com/'),
    username: 'listen',
    password: password,
    deviceId: 'device-abc',
  );
  const session = JellyfinSession(userId: 'u-1', token: 'tok-123');

  JellyfinSource make() {
    fake = FakeJellyfin();
    return JellyfinSource(
      id: 'server-j',
      credentials: credentials,
      session: session,
      client: MockClient(fake.handle),
    );
  }

  /// 同一种请求发过多次时取最后一次。
  http.Request requestTo(String method, String path) =>
      fake.requests.lastWhere((r) => r.method == method && r.url.path == path);

  group('登录', () {
    test('用用户名和密码换会话：请求头带设备标识、不带令牌，结果里没有密码', () async {
      fake = FakeJellyfin();
      final client = MockClient(fake.handle);
      final result = await JellyfinSource.login(credentials, client: client);
      expect(result.userId, 'u-1');
      expect(result.token, 'tok-123');
      expect(result.serverId, 's-1');
      final request = fake.requests.single;
      expect(request.url.path, '/Users/AuthenticateByName');
      expect(request.headers['Authorization'], isNotNull);
      expect(
        request.headers['Authorization'],
        contains('DeviceId="device-abc"'),
      );
      expect(request.headers['Authorization'], isNot(contains('Token=')));
      expect(jsonDecode(request.body), {'Username': 'listen', 'Pw': password});
      expect(result.toString(), isNot(contains('tok-123')));
      expect(credentials.toString(), isNot(contains(password)));
      client.close();
    });

    test('密码不对、登录结果不完整、连不上，各有说明且不带凭据', () async {
      fake = FakeJellyfin(
        onRequest: (request) => ok({'error': 'x'}, status: 401),
      );
      var client = MockClient(fake.handle);
      await expectLater(
        JellyfinSource.login(credentials, client: client),
        throwsA(
          isA<MusicSourceException>()
              .having((error) => error.message, 'message', '用户名或密码不对')
              .having(
                (error) => error.toString(),
                'text',
                isNot(contains(password)),
              ),
        ),
      );
      client.close();

      fake = FakeJellyfin(
        onRequest: (request) => ok({
          'User': {'Id': 'u-1'},
        }),
      );
      client = MockClient(fake.handle);
      await expectLater(
        JellyfinSource.login(credentials, client: client),
        throwsA(
          isA<MusicSourceException>().having(
            (error) => error.message,
            'message',
            '服务器没有返回登录结果',
          ),
        ),
      );
      client.close();

      fake = FakeJellyfin(
        onRequest: (request) => throw http.ClientException('refused'),
      );
      client = MockClient(fake.handle);
      await expectLater(
        JellyfinSource.login(credentials, client: client),
        throwsA(
          isA<MusicSourceException>().having(
            (error) => error.message,
            'message',
            '连不上服务器，请检查地址和网络',
          ),
        ),
      );
      client.close();
    });

    test('公共信息不需要登录；不是 Jellyfin 就直说', () async {
      fake = FakeJellyfin();
      var client = MockClient(fake.handle);
      final info = await JellyfinSource.publicInfo(
        Uri.parse('https://jelly.example.com'),
        client: client,
      );
      expect(info.serverName, '家里的音乐');
      expect(info.serverVersion, '10.10.3');
      expect(info.software, 'Jellyfin Server');
      expect(fake.requests.single.headers['Authorization'], isNull);
      client.close();

      fake = FakeJellyfin(
        onRequest: (request) => ok({'ProductName': 'Emby Server'}),
      );
      client = MockClient(fake.handle);
      await expectLater(
        JellyfinSource.publicInfo(
          Uri.parse('https://x.example.com'),
          client: client,
        ),
        throwsA(
          isA<MusicSourceException>().having(
            (error) => error.message,
            'message',
            contains('不是 Jellyfin'),
          ),
        ),
      );
      client.close();
    });
  });

  group('连接与请求', () {
    test('每个请求都带令牌、客户端与设备标识，令牌不进地址', () async {
      source = make();
      final account = await source.ping();
      expect(account.username, 'listen');
      expect(account.userId, 'u-1');
      final request = requestTo('GET', '/Users/u-1');
      final auth = request.headers['Authorization']!;
      expect(auth, contains('Token="tok-123"'));
      expect(auth, contains('DeviceId="device-abc"'));
      expect(auth, contains('Client="Muse"'));
      expect(request.url.toString(), isNot(contains('tok-123')));
      source.close();
    });

    test('令牌过期、没有权限、找不到、服务器出错，各有看得懂的说明', () async {
      final cases = [
        (401, <String, Object?>{}, '登录已过期，请重新登录'),
        (403, <String, Object?>{}, '这个账号没有权限做这件事'),
        (404, <String, Object?>{}, '服务器上找不到这样东西'),
        (500, {'detail': '数据库忙'}, '数据库忙'),
        (502, <String, Object?>{}, '服务器返回了 HTTP 502'),
      ];
      for (final (status, body, message) in cases) {
        fake = FakeJellyfin(onRequest: (request) => ok(body, status: status));
        source = JellyfinSource(
          id: 'server-j',
          credentials: credentials,
          session: session,
          client: MockClient(fake.handle),
        );
        await expectLater(
          source.ping(),
          throwsA(
            isA<MusicSourceException>().having(
              (error) => error.message,
              'message',
              message,
            ),
          ),
        );
        source.close();
      }
    });
  });

  group('浏览', () {
    test('查询限定在音乐库里；最近添加的专辑按创建时间倒序分页', () async {
      source = make();
      final recent = await source.recentAlbums(limit: 2);
      expect(recent.map((album) => album.name), ['夜航', '慢船']);
      final query = requestTo('GET', '/Items').url.queryParameters;
      expect(query['parentId'], 'lib-music');
      expect(query['includeItemTypes'], 'MusicAlbum');
      expect(query['sortBy'], 'DateCreated');
      expect(query['sortOrder'], 'Descending');
      expect(query['limit'], '2');
      expect(query['userId'], 'u-1');
      expect(
        requestTo('GET', '/UserViews').url.queryParameters['userId'],
        'u-1',
      );
      // 音乐库只查一次，之后用缓存。
      await source.albums(page: 1, pageSize: 2);
      expect(
        fake.requests.where((r) => r.url.path == '/UserViews'),
        hasLength(1),
      );
      expect(requestTo('GET', '/Items').url.queryParameters['startIndex'], '2');
      source.close();
    });

    test('专辑详情带曲目，字段从刻、比特每秒和列表换算', () async {
      source = make();
      final album = await source.album('al-1');
      expect(album.name, '夜航');
      expect(album.artist, '远灯');
      expect(album.artistId, 'ar-1');
      expect(album.coverId, 'al-1');
      expect(album.tracks, hasLength(2));
      final first = album.tracks!.first;
      expect(
        first.id,
        const TrackId.remote(
          kind: SourceKind.jellyfin,
          sourceId: 'server-j',
          remoteId: 's-1',
        ),
      );
      expect(first.id.key, 'jellyfin:server-j/s-1');
      expect(first.id.sourceId, 'server-j');
      expect(first.id.remoteId, 's-1');
      expect(first.title, '夜车窗外');
      expect(first.artist, '远灯');
      expect(first.albumArtist, '远灯');
      expect(first.genre, 'Indie、华语');
      expect(first.trackNumber, 1);
      expect(first.discNumber, 1);
      expect(first.duration, const Duration(seconds: 180));
      expect(first.bitrate, 320);
      expect(first.sizeBytes, 5240288);
      expect(first.coverPath, 'al-1');
      expect(first.playCount, 3);
      expect(first.lastPlayedAt, DateTime.utc(2026, 6, 2, 21, 10));
      final songs = fake.requests.last.url.queryParameters;
      expect(songs['parentId'], 'al-1');
      expect(songs['sortBy'], 'ParentIndexNumber,IndexNumber');
      source.close();
    });

    test('艺人与艺人的专辑；搜索按类型分流，空词不发请求', () async {
      source = make();
      final artists = await source.artists();
      expect(artists.single.name, '远灯');
      expect(
        requestTo('GET', '/Artists').url.queryParameters['recursive'],
        'true',
      );

      fake = FakeJellyfin(
        onRequest: (request) {
          if (request.url.path == '/Items' &&
              request.url.queryParameters['albumArtistIds'] == 'ar-1') {
            return ok({
              'Items': [albumItem('al-1', '夜航')],
            });
          }
          return ok({'Items': <Object?>[]});
        },
      );
      source = JellyfinSource(
        id: 'server-j',
        credentials: credentials,
        session: session,
        client: MockClient(fake.handle),
      );
      expect((await source.artistAlbums('ar-1')).single.id, 'al-1');
      source.close();

      fake = FakeJellyfin(
        onRequest: (request) {
          if (request.url.path == '/Items' &&
              request.url.queryParameters['searchTerm'] == '远灯') {
            return ok({
              'Items': [
                albumItem('al-1', '夜航'),
                {'Id': 'ar-1', 'Name': '远灯', 'Type': 'MusicArtist'},
                song('s-1', '夜车窗外'),
              ],
            });
          }
          return ok({'Items': <Object?>[]});
        },
      );
      source = JellyfinSource(
        id: 'server-j',
        credentials: credentials,
        session: session,
        client: MockClient(fake.handle),
      );
      final results = await source.search(' 远灯 ');
      expect(results.albums.single.name, '夜航');
      expect(results.artists.single.name, '远灯');
      expect(results.tracks.single.title, '夜车窗外');
      final before = fake.requests.length;
      expect((await source.search('   ')).isEmpty, isTrue);
      expect(fake.requests.length, before);
      source.close();
    });
  });

  group('歌单', () {
    test('列表、详情；新建直接返回标识；添加带曲目；移除先把位置换成条目标识', () async {
      source = make();
      final playlists = await source.playlists();
      expect(playlists.single.id, 'pl-1');
      expect(
        requestTo('GET', '/Items').url.queryParameters['includeItemTypes'],
        'Playlist',
      );

      final detail = await source.playlist('pl-1');
      expect(detail.name, '夜跑');
      expect(detail.tracks!.map((track) => track.title), ['夜车窗外', '末班车站']);
      // 曲目记得自己属于哪台服务器，而不是所属的歌单。
      expect(detail.tracks!.first.id.sourceId, 'server-j');

      fake = FakeJellyfin(onRequest: (request) => ok({'Id': 'pl-new'}));
      source = JellyfinSource(
        id: 'server-j',
        credentials: credentials,
        session: session,
        client: MockClient(fake.handle),
      );
      final created = await source.createPlaylist('晨间', [
        _track('s-1'),
        _track('s-2'),
      ]);
      expect(created, 'pl-new');
      final create = requestTo('POST', '/Playlists');
      expect(create.url.queryParameters['name'], '晨间');
      expect(create.url.queryParameters['ids'], 's-1,s-2');
      expect(create.url.queryParameters['userId'], 'u-1');
      expect(create.headers['Authorization'], contains('Token="tok-123"'));

      await source.addToPlaylist('pl-1', [_track('s-3')]);
      expect(
        requestTo('POST', '/Playlists/pl-1/Items').url.queryParameters['ids'],
        's-3',
      );
      final count = fake.requests.length;
      await source.addToPlaylist('pl-1', const []);
      await source.removeFromPlaylist('pl-1', const []);
      expect(fake.requests.length, count);
      source.close();

      source = make();
      await source.removeFromPlaylist('pl-1', [1, 0, 9]);
      final remove = requestTo('DELETE', '/Playlists/pl-1/Items');
      expect(remove.url.queryParameters['entryIds'], 'pe-b,pe-a');
      source.close();
    });

    test('新建后服务器不返回标识就报错', () async {
      fake = FakeJellyfin(onRequest: (request) => ok({}));
      source = JellyfinSource(
        id: 'server-j',
        credentials: credentials,
        session: session,
        client: MockClient(fake.handle),
      );
      await expectLater(
        source.createPlaylist('空', const []),
        throwsA(
          isA<MusicSourceException>().having(
            (error) => error.message,
            'message',
            contains('没有返回它的标识'),
          ),
        ),
      );
      expect(
        requestTo('POST', '/Playlists').url.queryParameters.containsKey('ids'),
        isFalse,
      );
      source.close();
    });
  });

  group('播放与续播', () {
    test('播放地址是原文件直出，令牌在请求头里；封面地址不需要令牌', () {
      source = make();
      final playable = source.resolvePlayable(_track('s-42'));
      final uri = playable.uri!;
      expect(uri.path, '/Videos/s-42/stream');
      expect(uri.queryParameters['static'], 'true');
      expect(uri.queryParameters['userId'], 'u-1');
      expect(uri.queryParameters['deviceId'], 'device-abc');
      expect(uri.toString(), isNot(contains('tok-123')));
      expect(playable.headers!['Authorization'], contains('Token="tok-123"'));

      final cover = source.coverUri('al-1', size: 300)!;
      expect(cover.path, '/Items/al-1/Images/Primary');
      expect(cover.queryParameters['fillWidth'], '300');
      expect(cover.queryParameters['quality'], '90');
      expect(cover.toString(), isNot(contains('tok-123')));
      expect(source.coverUri(null), isNull);
      source.close();
    });

    test('续播：记下当前曲目和进度；读回其它设备正在播的曲目', () async {
      source = make();
      final queue = [_track('s-1'), _track('s-2')];
      await source.savePlayQueue(queue, 1, const Duration(seconds: 94));
      final save = requestTo('POST', '/UserItems/s-2/UserData');
      expect(save.url.queryParameters['userId'], 'u-1');
      expect(jsonDecode(save.body), {'PlaybackPositionTicks': 94 * 10000000});
      final count = fake.requests.length;
      await source.savePlayQueue(const [], 0, Duration.zero);
      expect(fake.requests.length, count);

      final remote = (await source.getPlayQueue())!;
      expect(remote.entries.single.title, '海上来信');
      expect(remote.current, 's-7');
      expect(remote.position, const Duration(seconds: 94));
      expect(remote.username, 'listen');
      source.close();
    });
  });
}

Track _track(String id) => Track(
  id: TrackId.remote(
    kind: SourceKind.jellyfin,
    sourceId: 'server-j',
    remoteId: id,
  ),
  title: '歌 $id',
);
