import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse_player/data/providers/subsonic_source.dart';
import 'package:muse_player/domain/library_models.dart';
import 'package:muse_player/domain/track.dart';

/// 一首 Subsonic 歌曲的样本，字段名与线上一致。
Map<String, Object?> song(
  String id,
  String title, {
  int track = 1,
  int duration = 180,
  String album = '夜航',
}) => {
  'id': id,
  'parent': 'al-1',
  'isDir': false,
  'title': title,
  'album': album,
  'artist': '远灯',
  'track': track,
  'year': 2026,
  'genre': 'Indie',
  'coverArt': 'al-1',
  'size': 5_240_288,
  'contentType': 'audio/mpeg',
  'suffix': 'mp3',
  'duration': duration,
  'bitRate': 320,
  'path': '远灯/夜航/$title.mp3',
  'playCount': '7',
  'created': '2026-05-01T09:30:00.000Z',
  'played': '2026-06-02T21:10:00.000Z',
  'type': 'music',
};

Map<String, Object?> albumJson(String id, String name, int songCount) => {
  'id': id,
  'name': name,
  'artist': '远灯',
  'artistId': 'ar-1',
  'coverArt': id,
  'songCount': songCount,
  'duration': songCount * 200,
  'created': '2026-05-01T09:30:00.000Z',
  'year': 2026,
  'genre': 'Indie',
};

String envelope(Object? body, {String status = 'ok'}) => jsonEncode({
  'subsonic-response': {
    'status': status,
    'version': '1.16.1',
    'type': 'navidrome',
    ..._spread(body),
  },
});

Map<String, Object?> _spread(Object? body) =>
    body is Map<String, Object?> ? body : const {};

String failed(int code, String message) => jsonEncode({
  'subsonic-response': {
    'status': 'failed',
    'version': '1.16.1',
    'error': {'code': code, 'message': message},
  },
});

void main() {
  const password = 'hunter2';
  late List<http.Request> requests;
  late SubsonicSource source;

  SubsonicSource make(
    http.Response Function(http.Request request) handler, {
    Uri address = Uri.parse('https://music.example.com'),
    Random? random,
    int seed = 7,
  }) {
    requests = [];
    return SubsonicSource(
      id: 'server-1',
      credentials: SubsonicCredentials(
        address: address,
        username: 'listen',
        password: password,
      ),
      client: MockClient((request) async {
        requests.add(request);
        return handler(request);
      }),
      random: random ?? _Seeded(seed),
    );
  }

  http.Request requestTo(String view) =>
      requests.singleWhere((request) => request.url.path.endsWith('/$view'));

  group('请求与认证', () {
    test('令牌是密码加盐的摘要，密码本身不出现在地址里', () async {
      source = make((request) async => http.Response(envelope(const {}), 200));
      await source.ping();
      final uri = requestTo('ping.view').url;
      final salt = uri.queryParameters['s']!;
      expect(salt, hasLength(8));
      expect(uri.queryParameters['u'], 'listen');
      expect(
        uri.queryParameters['t'],
        md5.convert(utf8.encode('$password$salt')).toString(),
      );
      expect(uri.queryParameters['v'], SubsonicSource.apiVersion);
      expect(uri.queryParameters['c'], 'Muse');
      expect(uri.queryParameters['f'], 'json');
      expect(uri.toString(), isNot(contains(password)));
      expect(source.credentials.toString(), isNot(contains(password)));
      source.close();
    });

    test('每次请求换一个盐；地址带子路径和末尾斜杠时路径拼得对', () async {
      source = make(
        (request) async => http.Response(envelope(const {}), 200),
        address: Uri.parse('https://example.com/music/'),
        random: _Seeded(11),
      );
      await source.ping();
      await source.ping();
      final first = requests[0].url;
      final second = requests[1].url;
      expect(first.path, '/music/rest/ping.view');
      expect(first.path, isNot(contains('//')));
      expect(first.queryParameters['s'], isNot(second.queryParameters['s']));
      expect(first.queryParameters['t'], isNot(second.queryParameters['t']));
      source.close();
    });

    test('空列表的参数不会在地址里留下空键', () async {
      source = make((request) async => http.Response(envelope(const {}), 200));
      // 不带曲目新建歌单：地址里不该出现一个没有值的 songId。
      await expectLater(
        source.createPlaylist('空的', const []),
        throwsA(isA<MusicSourceException>()),
      );
      expect(
        requestTo(
          'createPlaylist.view',
        ).url.queryParameters.containsKey('songId'),
        isFalse,
      );
      expect(source.coverUri(''), isNull);
      expect(source.coverUri(null), isNull);
      source.close();
    });
  });

  group('连接与错误', () {
    test('连通后拿到账号信息', () async {
      source = make(
        (request) async => http.Response(
          envelope({'serverVersion': '0.53.3', 'type': 'navidrome'}),
          200,
        ),
      );
      final account = await source.ping();
      expect(account.username, 'listen');
      expect(account.software, 'navidrome');
      expect(account.serverVersion, '0.53.3');
      expect(account.toString(), isNot(contains(password)));
      source.close();
    });

    test('密码不对、登录方式不支持、没有权限、找不到，各有看得懂的说明', () async {
      final cases = {
        40: '用户名或密码不对',
        41: '服务器不支持这种登录方式',
        50: '这个账号没有权限做这件事',
        60: '服务器上找不到这样东西',
        70: '服务器上找不到这样东西',
      };
      for (final entry in cases.entries) {
        var handler = (http.Request request) async =>
            http.Response(failed(entry.key, 'raw detail'), 200);
        source = make(handler);
        await expectLater(
          source.ping(),
          throwsA(
            isA<MusicSourceException>()
                .having((error) => error.message, 'message', entry.value)
                .having((error) => error.code, 'code', entry.key),
          ),
        );
        source.close();
      }
      var handler = (http.Request request) async =>
          http.Response(failed(0, 'boom'), 200);
      source = make(handler);
      await expectLater(
        source.ping(),
        throwsA(
          isA<MusicSourceException>().having(
            (error) => error.message,
            'message',
            'boom',
          ),
        ),
      );
      source.close();
    });

    test('HTTP 出错、内容不是 JSON、连不上，都说明原因且不带凭据', () async {
      source = make((request) async => http.Response('nope', 503));
      await expectLater(
        source.ping(),
        throwsA(
          isA<MusicSourceException>().having(
            (error) => error.message,
            'message',
            '服务器返回了 HTTP 503',
          ),
        ),
      );
      source.close();

      source = make(
        (request) async => http.Response('<html>welcome</html>', 200),
      );
      await expectLater(
        source.ping(),
        throwsA(
          isA<MusicSourceException>().having(
            (error) => error.message,
            'message',
            contains('看不懂'),
          ),
        ),
      );
      source.close();

      source = make((request) async => throw http.ClientException('refused'));
      await expectLater(
        source.ping(),
        throwsA(
          isA<MusicSourceException>().having(
            (error) => error.message,
            'message',
            '连不上服务器，请检查地址和网络',
          ),
        ),
      );
      source.close();
    });
  });

  group('浏览', () {
    test('最近添加与分页：参数对，只有一条时写成对象也认', () async {
      source = make(
        (request) async => http.Response(
          envelope({
            'albumList2': {'album': albumJson('al-1', '夜航', 2)},
          }),
          200,
        ),
      );
      final recent = await source.recentAlbums(limit: 12);
      expect(recent.single.id, 'al-1');
      expect(recent.single.name, '夜航');
      expect(recent.single.artist, '远灯');
      expect(recent.single.artistId, 'ar-1');
      expect(recent.single.trackCount, 2);
      expect(recent.single.duration, const Duration(seconds: 400));
      expect(recent.single.coverId, 'al-1');
      expect(recent.single.addedAt, DateTime.utc(2026, 5, 1, 9, 30));
      final recentQuery = requestTo('getAlbumList2.view').url.queryParameters;
      expect(recentQuery['type'], 'newest');
      expect(recentQuery['size'], '12');
      expect(recentQuery['offset'], '0');

      source.close();
      source = make(
        (request) async => http.Response(
          envelope({
            'albumList2': {
              'album': [albumJson('al-1', '一', 1), albumJson('al-2', '二', 1)],
            },
          }),
          200,
        ),
      );
      expect(await source.albums(page: 2, pageSize: 50), hasLength(2));
      expect(
        requestTo('getAlbumList2.view').url.queryParameters['offset'],
        '100',
      );
      source.close();
    });

    test('专辑详情带曲目，字段映射完整', () async {
      source = make(
        (request) async => http.Response(
          envelope({
            'album': {
              ...albumJson('al-1', '夜航', 2),
              'song': [song('s-2', '末班车站', track: 2), song('s-1', '夜车窗外')],
            },
          }),
          200,
        ),
      );
      final album = await source.album('al-1');
      expect(album.tracks, hasLength(2));
      final first = album.tracks!.first;
      expect(first.id, const TrackId(kind: SourceKind.subsonic, value: 's-2'));
      expect(first.id.key, 'subsonic:s-2');
      expect(first.title, '末班车站');
      expect(first.artist, '远灯');
      expect(first.album, '夜航');
      expect(first.trackNumber, 2);
      expect(first.discNumber, isNull);
      expect(first.duration, const Duration(seconds: 180));
      expect(first.bitrate, 320);
      expect(first.sizeBytes, 5_240_288);
      expect(first.coverPath, 'al-1');
      expect(first.playCount, 7);
      expect(first.addedAt, DateTime.utc(2026, 5, 1, 9, 30));
      expect(first.lastPlayedAt, DateTime.utc(2026, 6, 2, 21, 10));
      expect(first.genre, 'Indie');
      expect(first.year, 2026);
      source.close();
    });

    test('艺人与艺人的专辑', () async {
      source = make(
        (request) async => http.Response(
          envelope({
            'artists': {
              'index': [
                {
                  'name': 'Y',
                  'artist': [
                    {
                      'id': 'ar-1',
                      'name': '远灯',
                      'coverArt': 'ar-1',
                      'albumCount': 2,
                    },
                  ],
                },
                {
                  'name': 'S',
                  'artist': {'id': 'ar-2', 'name': '苏晚', 'albumCount': 1},
                },
              ],
            },
          }),
          200,
        ),
      );
      final artists = await source.artists();
      expect(artists.map((artist) => artist.name), ['远灯', '苏晚']);
      expect(artists.first.albumCount, 2);
      expect(artists.last.coverId, isNull);
      source.close();

      source = make(
        (request) async => http.Response(
          envelope({
            'artist': {
              'id': 'ar-1',
              'name': '远灯',
              'album': [albumJson('al-1', '一', 1), albumJson('al-2', '二', 1)],
            },
          }),
          200,
        ),
      );
      expect((await source.artistAlbums('ar-1')).map((album) => album.id), [
        'al-1',
        'al-2',
      ]);
      expect(requestTo('getArtist.view').url.queryParameters['id'], 'ar-1');
      source.close();
    });

    test('搜索：空词不发请求；结果分三类', () async {
      source = make((request) async => http.Response(envelope(const {}), 200));
      expect((await source.search('   ')).isEmpty, isTrue);
      expect(requests, isEmpty);
      source.close();

      source = make(
        (request) async => http.Response(
          envelope({
            'searchResult3': {
              'album': albumJson('al-9', '慢船', 6),
              'artist': {'id': 'ar-3', 'name': '苏晚'},
              'song': [song('s-9', '海上来信', album: '慢船')],
            },
          }),
          200,
        ),
      );
      final results = await source.search(' 苏晚 ');
      expect(results.albums.single.name, '慢船');
      expect(results.artists.single.name, '苏晚');
      expect(results.tracks.single.title, '海上来信');
      expect(requestTo('search3.view').url.queryParameters['query'], '苏晚');
      source.close();
    });
  });

  group('歌单', () {
    final list = {
      'playlists': {
        'playlist': [
          {
            'id': 'pl-1',
            'name': '夜跑',
            'comment': '节拍稳定',
            'owner': 'listen',
            'public': true,
            'songCount': 2,
            'duration': 360,
            'created': '2026-03-01T08:00:00.000Z',
            'changed': '2026-04-01T08:00:00.000Z',
            'coverArt': 'pl-1',
          },
          {'id': 'pl-2', 'name': '开车', 'songCount': 0},
        ],
      },
    };

    test('歌单列表与详情', () async {
      source = make((request) async => http.Response(envelope(list), 200));
      final playlists = await source.playlists();
      expect(playlists.map((playlist) => playlist.name), ['夜跑', '开车']);
      expect(playlists.first.isPublic, isTrue);
      expect(playlists.first.owner, 'listen');
      expect(playlists.first.comment, '节拍稳定');
      expect(playlists.first.changed, DateTime.utc(2026, 4, 1, 8));
      expect(playlists.last.isPublic, isNull);
      source.close();

      source = make(
        (request) async => http.Response(
          envelope({
            'playlist': {
              'id': 'pl-1',
              'name': '夜跑',
              'entry': song('s-1', '夜车窗外'),
            },
          }),
          200,
        ),
      );
      final playlist = await source.playlist('pl-1');
      expect(playlist.tracks!.single.id.value, 's-1');
      source.close();
    });

    test('新建歌单：带上曲目标识，再从列表里认出新建的那份', () async {
      var created = false;
      source = make((request) async {
        final view = request.url.path.split('/').last;
        if (view == 'getPlaylists.view') {
          final body = created
              ? {
                  'playlist': [
                    ..._list(list),
                    {'id': 'pl-3', 'name': '晨间'},
                  ],
                }
              : list['playlists'];
          return http.Response(envelope({'playlists': body}), 200);
        }
        if (view == 'createPlaylist.view') {
          created = true;
          return http.Response(envelope(const {}), 200);
        }
        return http.Response(failed(0, 'unexpected $view'), 200);
      });
      final id = await source.createPlaylist('晨间', [
        _track('s-1'),
        _track('s-2'),
      ]);
      expect(id, 'pl-3');
      final create = requestTo('createPlaylist.view').url.queryParametersAll;
      expect(create['name'], ['晨间']);
      expect(create['songId'], ['s-1', 's-2']);
      source.close();
    });

    test('认不出新建的歌单时报错；增删歌单曲目时参数对，空列表不发请求', () async {
      source = make((request) async => http.Response(envelope(list), 200));
      await expectLater(
        source.createPlaylist('晨间', const []),
        throwsA(
          isA<MusicSourceException>().having(
            (error) => error.message,
            'message',
            contains('没能确认'),
          ),
        ),
      );
      source.close();

      source = make((request) async => http.Response(envelope(const {}), 200));
      await source.addToPlaylist('pl-1', [_track('s-1'), _track('s-2')]);
      await source.removeFromPlaylist('pl-1', [0, 3]);
      await source.addToPlaylist('pl-1', const []);
      await source.removeFromPlaylist('pl-1', const []);
      expect(requests, hasLength(2));
      final add = requests[0].url.queryParametersAll;
      expect(add['playlistId'], ['pl-1']);
      expect(add['songIdToAdd'], ['s-1', 's-2']);
      final remove = requests[1].url.queryParametersAll;
      expect(remove['songIndexToRemove'], ['0', '3']);
      source.close();
    });
  });

  group('播放与同步', () {
    test('播放地址与封面地址带认证，不带密码', () {
      source = make((request) async => http.Response(envelope(const {}), 200));
      final playable = source.resolvePlayable(_track('s-42'));
      expect(playable.track.id.value, 's-42');
      expect(playable.uri.path, endsWith('/rest/stream.view'));
      expect(playable.uri.queryParameters['id'], 's-42');
      expect(playable.uri.queryParameters['t'], hasLength(32));
      expect(playable.uri.toString(), isNot(contains(password)));
      expect(playable.headers, isNull);

      final cover = source.coverUri('al-1', size: 300)!;
      expect(cover.path, endsWith('/rest/getCoverArt.view'));
      expect(cover.queryParameters['id'], 'al-1');
      expect(cover.queryParameters['size'], '300');
      source.close();
    });

    test('保存播放队列：带全部曲目、当前曲与进度；空队列不发请求', () async {
      source = make((request) async => http.Response(envelope(const {}), 200));
      final queue = [_track('s-1'), _track('s-2'), _track('s-3')];
      await source.savePlayQueue(queue, 1, const Duration(seconds: 94));
      await source.savePlayQueue(const [], 0, Duration.zero);
      expect(requests, hasLength(1));
      final query = requestTo('savePlayQueue.view').url.queryParametersAll;
      expect(query['id'], ['s-1', 's-2', 's-3']);
      expect(query['current'], ['s-2']);
      expect(query['positionMs'], ['94000']);
      // 当前曲越界时夹到范围内，不会崩。
      await source.savePlayQueue(queue, 99, Duration.zero);
      expect(requests.last.url.queryParameters['current'], 's-3');
      source.close();
    });

    test('读回播放队列；服务器上没有时返回空', () async {
      source = make(
        (request) async => http.Response(
          envelope({
            'playQueue': {
              'current': 's-2',
              'position': 94000,
              'username': 'listen',
              'changed': '2026-06-02T21:10:00.000Z',
              'entry': song('s-1', '夜车窗外'),
            },
          }),
          200,
        ),
      );
      final remote = (await source.getPlayQueue())!;
      expect(remote.entries.single.title, '夜车窗外');
      expect(remote.current, 's-2');
      expect(remote.position, const Duration(seconds: 94));
      expect(remote.changed, DateTime.utc(2026, 6, 2, 21, 10));
      source.close();

      source = make((request) async => http.Response(envelope(const {}), 200));
      expect(await source.getPlayQueue(), isNull);
      source.close();

      source = make(
        (request) async => http.Response(
          envelope({
            'playQueue': {'current': 's-2', 'position': 0},
          }),
          200,
        ),
      );
      expect(await source.getPlayQueue(), isNull);
      source.close();
    });
  });
}

Track _track(String id) => Track(
  id: TrackId(kind: SourceKind.subsonic, value: id),
  title: '歌 $id',
);

List<Object?> _list(Map<String, Object?> body) =>
    (body['playlist'] as List<Object?>);

/// 可复现的「随机」：测试里要比较令牌，盐必须是确定的。
class _Seeded implements Random {
  _Seeded(this.seed);

  final int seed;
  late final Random _random = Random(seed);

  @override
  bool nextBool() => _random.nextBool();

  @override
  double nextDouble() => _random.nextDouble();

  @override
  int nextInt(int max) => _random.nextInt(max);
}
