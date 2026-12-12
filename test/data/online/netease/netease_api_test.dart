import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse_player/data/online/netease/crypto.dart';
import 'package:muse_player/data/online/netease/netease_api.dart';

void main() {
  late List<http.Request> sent;
  late Map<String, Object?> responseBody;

  setUp(() {
    sent = [];
    responseBody = {'code': 200};
    responseHeaders = const {};
  });

  Map<String, String> responseHeaders = const {};

  NetEaseApi api() => NetEaseApi(
    client: MockClient((request) async {
      sent.add(request);
      return http.Response.bytes(
        utf8.encode(jsonEncode(responseBody)),
        200,
        headers: responseHeaders,
      );
    }),
    crypto: NetEaseCrypto(),
    cookie: 'MUSIC_U=abc; __csrf=token123',
    deviceId: 'device-1',
  );

  group('NetEaseApi 请求构造', () {
    test('走 weapi 路径，带浏览器 UA、Referer 和 cookie', () async {
      responseBody = {
        'code': 200,
        'result': {'songs': <Object?>[]},
      };
      await api().search('夜车窗外');
      final request = sent.single;
      expect(request.url.host, 'music.163.com');
      expect(request.url.path, '/weapi/cloudsearch/pc');
      expect(request.method, 'POST');
      expect(request.headers['User-Agent'], NetEaseApi.userAgent);
      expect(request.headers['Referer'], NetEaseApi.domain);
      final cookie = request.headers['Cookie']!;
      expect(cookie, contains('MUSIC_U=abc'));
      expect(cookie, contains('__csrf=token123'));
      expect(cookie, contains('deviceId=device-1'));
      expect(cookie, contains('os=pc'));
      expect(request.bodyFields['params'], isNotEmpty);
      expect(request.bodyFields['encSecKey'], hasLength(256));
    });

    test('params 是合法 base64，encSecKey 是 256 位十六进制', () async {
      responseBody = {
        'code': 200,
        'result': {'songs': <Object?>[]},
      };
      await api().search('夜车窗外', limit: 10);
      final params = sent.single.bodyFields['params']!;
      expect(() => base64.decode(params), returnsNormally);
      expect(
        sent.single.bodyFields['encSecKey'],
        matches(RegExp(r'^[0-9a-f]{256}$')),
      );
    });
  });

  group('NetEaseApi.search', () {
    test('把接口字段翻成 NetEaseSong', () async {
      responseBody = {
        'code': 200,
        'result': {
          'songs': [
            {
              'id': 1,
              'name': '夜车窗外',
              'ar': [
                {'name': '远灯'},
              ],
              'al': {'name': '通勤', 'picUrl': 'https://p1.music.126.net/x.jpg'},
              'dt': 232000,
            },
          ],
        },
      };
      final songs = await api().search('夜车窗外');
      expect(songs, hasLength(1));
      expect(songs.single.id, 1);
      expect(songs.single.name, '夜车窗外');
      expect(songs.single.artist, '远灯');
      expect(songs.single.album, '通勤');
      expect(songs.single.albumCover, 'https://p1.music.126.net/x.jpg');
      expect(songs.single.duration, const Duration(milliseconds: 232000));
    });

    test('没有结果时返回空列表', () async {
      responseBody = {
        'code': 200,
        'result': {'songs': null},
      };
      expect(await api().search('不存在的'), isEmpty);
    });
  });

  group('NetEaseApi.songUrl', () {
    test('有地址就返回', () async {
      responseBody = {
        'code': 200,
        'data': [
          {'url': 'https://m701.music.126.net/a.mp3', 'fee': 1, 'code': 200},
        ],
      };
      final uri = await api().songUrl(1);
      expect(uri.toString(), 'https://m701.music.126.net/a.mp3');
    });

    test('没版权时返回空', () async {
      responseBody = {
        'code': 200,
        'data': [
          {'url': null, 'fee': 1, 'code': 404},
        ],
      };
      expect(await api().songUrl(1), isNull);
    });
  });

  group('NetEaseApi.lyric', () {
    test('带时间的歌词按 LRC 解析', () async {
      responseBody = {
        'code': 200,
        'lrc': {'lyric': '[00:01.00]第一句\n[00:05.00]第二句'},
      };
      final lyrics = await api().lyric(1);
      expect(lyrics.lines.map((l) => l.text), ['第一句', '第二句']);
    });

    test('纯音乐', () async {
      responseBody = {
        'code': 200,
        'pureMusic': true,
        'lrc': {'lyric': ''},
      };
      expect((await api().lyric(1)).isInstrumental, isTrue);
    });
  });

  group('NetEaseApi 扫码登录', () {
    test('qrKey 从 unikey 字段拿', () async {
      responseBody = {'code': 200, 'unikey': 'abc123'};
      expect(await api().qrKey(), 'abc123');
      expect(sent.single.url.path, '/weapi/login/qrcode/unikey');
    });

    test('拿不到 key 时说得清', () async {
      responseBody = {'code': 200, 'unikey': ''};
      await expectLater(api().qrKey(), throwsA(isA<NetEaseException>()));
    });

    test('二维码地址带 codekey', () {
      expect(
        NetEaseApi.qrUrl('abc').toString(),
        'https://music.163.com/login?codekey=abc',
      );
    });

    test('801 未扫返回 null，802 已扫待确认返回空串', () async {
      responseBody = {'code': 801};
      expect(await api().qrCheck('k'), isNull);
      responseBody = {'code': 802};
      expect(await api().qrCheck('k'), '');
    });

    test('800 过期抛说得清的原因', () async {
      responseBody = {'code': 800};
      await expectLater(
        api().qrCheck('k'),
        throwsA(
          isA<NetEaseException>().having(
            (e) => e.message,
            'message',
            contains('过期'),
          ),
        ),
      );
    });

    test('803 成功：从 Set-Cookie 里挑出 MUSIC_U 与 __csrf', () async {
      responseBody = {'code': 803};
      responseHeaders = {
        'set-cookie':
            'MUSIC_U=token123; Path=/; Domain=.music.163.com, '
            '__csrf=csrf456; Path=/, '
            'NMTID=xyz; Path=/',
      };
      final cookie = await api().qrCheck('k');
      expect(cookie, contains('MUSIC_U=token123'));
      expect(cookie, contains('__csrf=csrf456'));
      expect(cookie, isNot(contains('NMTID')));
    });

    test('803 但没有 MUSIC_U 时返回 null', () async {
      responseBody = {'code': 803};
      responseHeaders = {'set-cookie': '__csrf=csrf456; Path=/'};
      expect(await api().qrCheck('k'), isNull);
    });
  });

  group('NetEaseApi 错误', () {
    test('301 说明要登录', () async {
      responseBody = {'code': 301};
      expect(
        () => api().search('x'),
        throwsA(
          isA<NetEaseException>().having(
            (e) => e.message,
            'message',
            '需要登录网易云音乐',
          ),
        ),
      );
    });

    test('HTTP 错误', () async {
      final api = NetEaseApi(
        client: MockClient((_) async => http.Response('', 503)),
      );
      await expectLater(api.search('x'), throwsA(isA<NetEaseException>()));
    });

    test('网络错误', () async {
      final api = NetEaseApi(
        client: MockClient((_) async => throw http.ClientException('断网')),
      );
      await expectLater(
        api.search('x'),
        throwsA(
          isA<NetEaseException>().having(
            (e) => e.message,
            'message',
            '连不上网易云音乐，请检查网络',
          ),
        ),
      );
    });
  });
}
