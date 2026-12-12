import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse_player/audio/playable_resolver.dart';
import 'package:muse_player/data/online/netease/crypto.dart';
import 'package:muse_player/data/online/netease/netease_api.dart';
import 'package:muse_player/data/online/netease/netease_source.dart';
import 'package:muse_player/domain/library_models.dart';
import 'package:muse_player/domain/music_source.dart';
import 'package:muse_player/domain/track.dart';

void main() {
  late Map<String, Object?> response;
  late List<http.Request> sent;

  setUp(() {
    response = {'code': 200};
    sent = [];
  });

  NetEaseSource source() => NetEaseSource(
    NetEaseApi(
      client: MockClient((request) async {
        sent.add(request);
        return http.Response.bytes(utf8.encode(jsonEncode(response)), 200);
      }),
      crypto: NetEaseCrypto(),
    ),
  );

  group('NetEaseSource', () {
    test('搜索结果翻成 Track，标识是 netease:<id>', () async {
      response = {
        'code': 200,
        'result': {
          'songs': [
            {
              'id': 42,
              'name': '夜车窗外',
              'ar': [
                {'name': '远灯'},
              ],
              'al': {'name': '通勤', 'picUrl': 'https://p1/x.jpg'},
              'dt': 232000,
            },
          ],
        },
      };
      final results = await source().search('夜车窗外');
      expect(results.tracks, hasLength(1));
      final track = results.tracks.single;
      expect(track.id.kind, SourceKind.online);
      expect(track.id.value, 'netease:42');
      expect(track.title, '夜车窗外');
      expect(track.artist, '远灯');
      expect(track.album, '通勤');
      expect(track.duration, const Duration(milliseconds: 232000));
      expect(track.coverPath, 'https://p1/x.jpg');
    });

    test('songIdOf 从标识里拆出歌曲 id', () {
      const track = Track(
        id: TrackId(kind: SourceKind.online, value: 'netease:7'),
        title: 'x',
      );
      expect(NetEaseSource.songIdOf(track), 7);
      const other = Track(
        id: TrackId(kind: SourceKind.online, value: 'qq:7'),
        title: 'x',
      );
      expect(NetEaseSource.songIdOf(other), isNull);
    });

    test('封面地址带 param 缩放', () {
      final uri = source().coverUri(
        'https://p1.music.126.net/x.jpg',
        size: 300,
      );
      expect(uri.toString(), 'https://p1.music.126.net/x.jpg?param=300y300');
    });

    test('playUrl 播放前拿地址；没版权时抛说得清的原因', () async {
      response = {
        'code': 200,
        'data': [
          {'url': 'https://m701/a.mp3', 'code': 200},
        ],
      };
      const track = Track(
        id: TrackId(kind: SourceKind.online, value: 'netease:42'),
        title: 'x',
      );
      final playable = await source().playUrl(track);
      expect(playable?.uri.toString(), 'https://m701/a.mp3');

      response = {
        'code': 200,
        'data': [
          {'url': null, 'code': 404},
        ],
      };
      await expectLater(
        source().playUrl(track),
        throwsA(
          isA<MusicSourceException>().having(
            (e) => e.message,
            'message',
            contains('没有可播放的地址'),
          ),
        ),
      );
    });

    test('不支持的操作抛 MusicSourceException', () async {
      await expectLater(
        source().playlists(),
        throwsA(
          isA<MusicSourceException>().having(
            (e) => e.message,
            'message',
            contains('不支持'),
          ),
        ),
      );
    });
  });

  group('SourcePlayableResolver 走在线', () {
    test('在线曲目交给平台的来源解析地址', () async {
      response = {
        'code': 200,
        'data': [
          {'url': 'https://m701/a.mp3', 'code': 200},
        ],
      };
      final resolver = SourcePlayableResolver(
        sourceFor: (_) async => throw StateError('不该走到这里'),
        onlineFor: (platform) async => platform == 'netease' ? source() : null,
      );
      const track = Track(
        id: TrackId(kind: SourceKind.online, value: 'netease:42'),
        title: 'x',
      );
      final playable = await resolver.resolve(track);
      expect(playable?.uri.toString(), 'https://m701/a.mp3');
    });

    test('没接入的平台说得清', () async {
      final resolver = SourcePlayableResolver(
        sourceFor: (_) async => throw StateError('不该走到这里'),
      );
      const track = Track(
        id: TrackId(kind: SourceKind.online, value: 'qq:42'),
        title: 'x',
      );
      await expectLater(
        resolver.resolve(track),
        throwsA(
          isA<MusicSourceException>().having(
            (e) => e.message,
            'message',
            contains('qq'),
          ),
        ),
      );
    });
  });
}
