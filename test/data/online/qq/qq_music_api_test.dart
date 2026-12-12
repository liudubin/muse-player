import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse_player/data/online/qq/qq_music_api.dart';

void main() {
  late Map<String, Object?> response;
  late List<http.Request> sent;

  setUp(() {
    response = {};
    sent = [];
  });

  QqMusicApi api({String cookie = ''}) => QqMusicApi(
    client: MockClient((request) async {
      sent.add(request);
      return http.Response.bytes(utf8.encode(jsonEncode(response)), 200);
    }),
    cookie: cookie,
  );

  group('QqMusicApi.search', () {
    test('把接口字段翻成 QqSong，封面按专辑 mid 拼', () async {
      response = {
        'code': 0,
        'data': {
          'song': {
            'list': [
              {
                'songmid': '003rJSwm3TechU',
                'songname': '夜车窗外',
                'singer': [
                  {'name': '远灯'},
                ],
                'albummid': '0016l2F430zMux',
                'albumname': '通勤',
                'interval': 232,
              },
            ],
          },
        },
      };
      final songs = await api().search('夜车窗外');
      expect(songs, hasLength(1));
      final song = songs.single;
      expect(song.songmid, '003rJSwm3TechU');
      expect(song.name, '夜车窗外');
      expect(song.singer, '远灯');
      expect(song.album, '通勤');
      expect(song.duration, const Duration(seconds: 232));
      expect(
        song.albumCover,
        'https://y.qq.com/music/photo_new/T002R300x300M0000016l2F430zMux.jpg',
      );
      final request = sent.single;
      expect(request.url.host, 'c.y.qq.com');
      expect(request.url.queryParameters['w'], '夜车窗外');
      expect(request.headers['Referer'], QqMusicApi.referer);
    });

    test('没有结果时返回空', () async {
      response = {
        'code': 0,
        'data': {
          'song': {'list': <Object?>[]},
        },
      };
      expect(await api().search('x'), isEmpty);
    });
  });

  group('QqMusicApi.songUrl', () {
    test('拼出 sip 与 purl', () async {
      response = {
        'code': 0,
        'req_0': {
          'code': 0,
          'data': {
            'sip': ['https://ws.stream.qq.com', 'http://ws.stream.qq.com'],
            'midurlinfo': [
              {
                'songmid': '003rJSwm3TechU',
                'purl': 'C400003rJSwm3TechU.m4a?x=1',
              },
            ],
          },
        },
      };
      final uri = await api().songUrl('003rJSwm3TechU');
      expect(
        uri.toString(),
        'https://ws.stream.qq.com/C400003rJSwm3TechU.m4a?x=1',
      );
    });

    test('purl 为空时返回 null', () async {
      response = {
        'req_0': {
          'data': {
            'sip': ['https://ws.stream.qq.com'],
            'midurlinfo': [
              {'songmid': 'x', 'purl': ''},
            ],
          },
        },
      };
      expect(await api().songUrl('x'), isNull);
    });

    test('登录态从 cookie 的 uin 里读，进 data 参数', () async {
      response = {
        'req_0': {
          'data': {
            'sip': ['https://x'],
            'midurlinfo': [
              {'purl': 'y'},
            ],
          },
        },
      };
      await api(cookie: 'uin=12345; qqmusic_key=abc').songUrl('m');
      final data = jsonDecode(sent.single.url.queryParameters['data']!);
      expect(data['req_0']['param']['uin'], '12345');
      expect(data['comm']['uin'], '12345');
    });

    test('flac 音质用 F000 前缀', () async {
      response = {
        'req_0': {
          'data': {
            'sip': ['https://x'],
            'midurlinfo': [
              {'purl': 'y'},
            ],
          },
        },
      };
      await api().songUrl('m', quality: 'flac');
      final data = jsonDecode(sent.single.url.queryParameters['data']!);
      expect(data['req_0']['param']['filename'], ['F000m.flac']);
    });
  });

  group('QqMusicApi.lyric', () {
    test('LRC 原文按 LRC 解析', () async {
      response = {'lyric': '[00:01.00]第一句\n[00:05.00]第二句', 'islyric': 1};
      final lyrics = await api().lyric('m');
      expect(lyrics.lines.map((l) => l.text), ['第一句', '第二句']);
      expect(sent.single.url.queryParameters['songmid'], 'm');
    });

    test('没有歌词时当纯音乐', () async {
      response = {'lyric': '', 'islyric': 0};
      expect((await api().lyric('m')).isInstrumental, isTrue);
    });
  });

  group('QqMusicApi 错误', () {
    test('HTTP 错误说得清', () async {
      final api = QqMusicApi(
        client: MockClient((_) async => http.Response('', 503)),
      );
      await expectLater(
        api.search('x'),
        throwsA(
          isA<QqMusicException>().having(
            (e) => e.message,
            'message',
            contains('503'),
          ),
        ),
      );
    });
  });
}
