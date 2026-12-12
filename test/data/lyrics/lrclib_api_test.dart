import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse_player/data/lyrics/lrclib_api.dart';
import 'package:muse_player/data/lyrics/lyrics_resolver.dart';
import 'package:muse_player/domain/track.dart';

void main() {
  group('LrcLibApi.find', () {
    test('带时间的歌词按 LRC 解析', () async {
      final api = LrcLibApi(
        client: MockClient((request) async {
          expect(request.url.path, '/api/get');
          expect(request.url.queryParameters['artist_name'], '远灯');
          expect(request.url.queryParameters['track_name'], '夜车窗外');
          expect(request.url.queryParameters['duration'], '232');
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'syncedLyrics': '[00:01.00]第一句\n[00:05.00]第二句',
                'plainLyrics': '第一句\n第二句',
              }),
            ),
            200,
          );
        }),
      );
      final lyrics = await api.find(
        artist: '远灯',
        title: '夜车窗外',
        duration: const Duration(seconds: 232),
      );
      expect(lyrics.lines.map((l) => l.text), ['第一句', '第二句']);
    });

    test('只有纯歌词时全部放在零秒', () async {
      final api = LrcLibApi(
        client: MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(jsonEncode({'plainLyrics': '第一句\n\n第二句\n'})),
            200,
          ),
        ),
      );
      final lyrics = await api.find(artist: 'a', title: 'b');
      expect(lyrics.lines.map((l) => l.text), ['第一句', '第二句']);
      expect(lyrics.lines.every((l) => l.at == Duration.zero), isTrue);
    });

    test('404 当没有歌词，不抛', () async {
      final api = LrcLibApi(
        client: MockClient((_) async => http.Response('', 404)),
      );
      expect((await api.find(artist: 'a', title: 'b')).hasLines, isFalse);
    });

    test('服务端标了纯音乐', () async {
      final api = LrcLibApi(
        client: MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(jsonEncode({'instrumental': true})),
            200,
          ),
        ),
      );
      expect((await api.find(artist: 'a', title: 'b')).isInstrumental, isTrue);
    });

    test('网络错误当没有歌词', () async {
      final api = LrcLibApi(
        client: MockClient((_) async => throw http.ClientException('断网')),
      );
      expect((await api.find(artist: 'a', title: 'b')).hasLines, isFalse);
    });

    test('不是 JSON 当没有歌词', () async {
      final api = LrcLibApi(
        client: MockClient((_) async => http.Response('<html>', 200)),
      );
      expect((await api.find(artist: 'a', title: 'b')).hasLines, isFalse);
    });
  });

  group('LyricsResolver 走在线', () {
    const remote = Track(
      id: TrackId.remote(
        kind: SourceKind.subsonic,
        sourceId: 's',
        remoteId: 'r',
      ),
      title: '夜车窗外',
      artist: '远灯',
      duration: Duration(seconds: 232),
    );

    test('没有在线库时远端曲目直接 none', () async {
      final lyrics = await const LyricsResolver().resolve(remote);
      expect(lyrics.hasLines, isFalse);
    });

    test('有在线库时按艺术家、标题、时长去问', () async {
      String? askedArtist;
      String? askedTitle;
      final resolver = LyricsResolver(
        online: LrcLibApi(
          client: MockClient((request) async {
            askedArtist = request.url.queryParameters['artist_name'];
            askedTitle = request.url.queryParameters['track_name'];
            return http.Response.bytes(
              utf8.encode(jsonEncode({'syncedLyrics': '[00:01.00]在线找到的'})),
              200,
            );
          }),
        ),
      );
      final lyrics = await resolver.resolve(remote);
      expect(askedArtist, '远灯');
      expect(askedTitle, '夜车窗外');
      expect(lyrics.lines.single.text, '在线找到的');
    });

    test('没有艺术家就不去问', () async {
      var asked = false;
      final resolver = LyricsResolver(
        online: LrcLibApi(
          client: MockClient((_) async {
            asked = true;
            return http.Response('', 404);
          }),
        ),
      );
      final lyrics = await resolver.resolve(
        const Track(
          id: TrackId(kind: SourceKind.local, value: 'x.mp3'),
          title: '没署名',
        ),
      );
      expect(asked, isFalse);
      expect(lyrics.hasLines, isFalse);
    });
  });
}
