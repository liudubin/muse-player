import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse_player/data/radio/radio_browser_api.dart';
import 'package:muse_player/domain/radio_station.dart';
import 'package:muse_player/domain/track.dart';

/// 一条 RadioBrowser 记录的样本，字段名与线上接口一致。
Map<String, Object?> stationJson({
  String uuid = 'e1b7-Station',
  String name = 'Night Waves Radio',
  String url = 'https://example.com/stream',
  String resolved = 'https://edge.example.com/aac/128',
  String tags = 'jazz, chill,night',
  Object? bitcode = 128,
}) {
  return {
    'stationuuid': uuid,
    'name': name,
    'url': url,
    'url_resolved': resolved,
    'homepage': 'https://example.com/',
    'favicon': '',
    'tags': tags,
    'country': 'The Netherlands',
    'countrycode': 'NL',
    'codec': 'AAC',
    'bitcode': bitcode,
    'clickcount': 42,
    'votes': 310,
  };
}

void main() {
  group('一台电台', () {
    test('从目录记录解析：优先用可播地址，标签拆开并去掉空白，空字段为空', () {
      final station = RadioStation.fromRadioBrowser(stationJson())!;
      expect(station.uuid, 'e1b7-Station');
      expect(station.name, 'Night Waves Radio');
      expect(station.streamUrl.toString(), 'https://edge.example.com/aac/128');
      expect(station.tags, ['jazz', 'chill', 'night']);
      expect(station.country, 'The Netherlands');
      expect(station.bitrate, 128);
      expect(station.favicon, isNull);
      expect(station.subtitle, 'jazz · chill · night');
    });

    test('可播地址缺失时退回原地址；码率为 0 或写成字符串都处理得了', () {
      final fallback = RadioStation.fromRadioBrowser(
        stationJson(resolved: ''),
      )!;
      expect(fallback.streamUrl.toString(), 'https://example.com/stream');

      expect(
        RadioStation.fromRadioBrowser(stationJson(bitcode: 0))!.bitrate,
        isNull,
      );
      expect(
        RadioStation.fromRadioBrowser(stationJson(bitcode: '96'))!.bitrate,
        96,
      );
      expect(
        RadioStation.fromRadioBrowser(stationJson(bitcode: 'n/a'))!.bitrate,
        isNull,
      );
    });

    test('缺名字、地址或标识的记录返回空', () {
      final noName = stationJson()..['name'] = ' ';
      final noUrl = stationJson();
      noUrl['url_resolved'] = '';
      noUrl['url'] = '';
      final noId = stationJson()..['stationuuid'] = null;
      expect(RadioStation.fromRadioBrowser(noName), isNull);
      expect(RadioStation.fromRadioBrowser(noUrl), isNull);
      expect(RadioStation.fromRadioBrowser(noId), isNull);
    });

    test('没有标签时副标题写国家，再没有就写「电台」', () {
      final withCountry = RadioStation.fromRadioBrowser(
        stationJson(tags: ','),
      )!;
      expect(withCountry.subtitle, 'The Netherlands');
      final bare = RadioStation.fromRadioBrowser(
        stationJson(tags: '')..['country'] = '',
      )!;
      expect(bare.subtitle, '电台');
    });

    test('转成曲目：来源是电台，标识是目录里的 uuid，没有时长，地址是流', () {
      final track = RadioStation.fromRadioBrowser(stationJson())!.toTrack();
      expect(
        track.id,
        const TrackId(kind: SourceKind.radio, value: 'e1b7-Station'),
      );
      expect(track.id.key, 'radio:e1b7-Station');
      expect(track.title, 'Night Waves Radio');
      expect(track.artist, 'jazz · chill · night');
      expect(track.duration, isNull);
      expect(track.location.toString(), 'https://edge.example.com/aac/128');
    });

    test('手动添加的电台用流地址的摘要当标识，忽略大小写与片段', () {
      final a = RadioStation.idForUrl(
        Uri.parse('HTTPS://Example.com/stream#t=1'),
      );
      final b = RadioStation.idForUrl(Uri.parse('https://example.com/stream'));
      expect(a, b);
      expect(a, hasLength(40));
      expect(
        RadioStation.idForUrl(Uri.parse('https://example.com/other')),
        isNot(a),
      );
    });
  });

  group('目录接口', () {
    test('解析数组：跳过不完整的条目，顶层不是数组或不是 JSON 时报错', () {
      final body = jsonEncode([
        stationJson(),
        stationJson(uuid: 'x', name: ''),
        'junk',
      ]);
      expect(parseRadioStations(body), hasLength(1));
      expect(
        () => parseRadioStations('{"stations":[]}'),
        throwsA(isA<RadioBrowserException>()),
      );
      expect(
        () => parseRadioStations('<html>'),
        throwsA(isA<RadioBrowserException>()),
      );
    });

    test('搜索带上目录要求的参数，并带上可识别的 User-Agent', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode([stationJson()]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final api = RadioBrowserApi(client: client);
      addTearDown(api.close);

      final found = await api.search(name: ' night ', tag: 'jazz', limit: 25);

      expect(found, hasLength(1));
      expect(captured.url.host, 'all.api.radio-browser.info');
      expect(captured.url.path, '/json/stations/search');
      expect(captured.url.queryParameters, {
        'hidebroken': 'true',
        'order': 'clickcount',
        'reverse': 'true',
        'limit': '25',
        'name': 'night',
        'tag': 'jazz',
      });
      expect(captured.headers['User-Agent'], RadioBrowserApi.defaultUserAgent);
    });

    test('按标识取电台；没有有效标识时不发请求', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls += 1;
        return http.Response(
          jsonEncode([
            stationJson(uuid: request.url.queryParameters['uuids']!),
          ]),
          200,
        );
      });
      final api = RadioBrowserApi(client: client);
      addTearDown(api.close);

      expect(await api.byUuid(const ['', '  ']), isEmpty);
      expect(calls, 0);

      final found = await api.byUuid(const ['abc']);
      expect(found.single.uuid, 'abc');
      expect(calls, 1);
    });

    test('轮询域名不通时换镜像，并记住成功的那个', () async {
      final hosts = <String>[];
      final client = MockClient((request) async {
        hosts.add(request.url.host);
        if (request.url.host == 'all.api.radio-browser.info') {
          throw http.ClientException('connection refused');
        }
        return http.Response(jsonEncode([stationJson()]), 200);
      });
      final api = RadioBrowserApi(client: client);
      addTearDown(api.close);

      expect(await api.search(name: 'night'), hasLength(1));
      await api.search(name: 'waves');
      expect(hosts, [
        'all.api.radio-browser.info',
        'de1.api.radio-browser.info',
        'de1.api.radio-browser.info',
      ]);
    });

    test('所有镜像都失败时给出说得清的错误，并带上最后一个状态码', () async {
      final client = MockClient((request) async => http.Response('busy', 503));
      final api = RadioBrowserApi(client: client);
      addTearDown(api.close);

      expect(
        () => api.search(name: 'night'),
        throwsA(
          isA<RadioBrowserException>()
              .having((error) => error.message, 'message', '电台目录暂时连不上')
              .having((error) => error.statusCode, 'statusCode', 503),
        ),
      );
    });
  });
}
