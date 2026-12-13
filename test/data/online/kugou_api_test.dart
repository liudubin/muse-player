import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse_player/data/online/kugou/kugou_api.dart';
import 'package:muse_player/data/online/kugou/kugou_source.dart';
import 'package:muse_player/domain/track.dart';

void main() {
  group('KugouApi.search', () {
    test('解析搜索结果', () async {
      final api = KugouApi(
        client: MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': {
                  'info': [
                    {
                      'hash': 'ABC123',
                      'songname': '夜车窗外',
                      'singername': '远灯',
                      'album_name': '通勤',
                      'duration': 232,
                    },
                  ],
                },
              }),
            ),
            200,
          ),
        ),
      );
      final songs = await api.search('夜车');
      expect(songs, hasLength(1));
      expect(songs.single.hash, 'ABC123');
      expect(songs.single.songName, '夜车窗外');
      expect(songs.single.duration, 232);
      expect(songs.single.isValid, isTrue);
    });

    test('没有结果返回空', () async {
      final api = KugouApi(
<<<<<<< HEAD
        client: MockClient((_) async => http.Response.bytes(
          utf8.encode(jsonEncode({'data': {'info': <Object?>[]}})),
          200,
        )),
=======
        client: MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': {'info': []},
              }),
            ),
            200,
          ),
        ),
>>>>>>> main
      );
      expect(await api.search('不存在的歌'), isEmpty);
    });

    test('hash 为空的条目 isValid 为 false', () {
      const song = KugouSong(hash: '', songName: 'x', singerName: 'y');
      expect(song.isValid, isFalse);
    });
  });

  group('KugouApi.songUrl', () {
    test('拿到播放地址', () async {
      final api = KugouApi(
        client: MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': {'play_url': 'https://example.com/a.mp3'},
              }),
            ),
            200,
          ),
        ),
      );
      expect(await api.songUrl('h'), Uri.parse('https://example.com/a.mp3'));
    });

    test('没有地址返回 null', () async {
      final api = KugouApi(
        client: MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': {'play_url': ''},
              }),
            ),
            200,
          ),
        ),
      );
      expect(await api.songUrl('h'), isNull);
    });
  });

  group('KugouApi.lyric', () {
    test('base64 包着的 LRC 能解开', () async {
      final lrc = '[00:01.00]夜车窗外\n[00:05.00]远灯\n';
      var calls = 0;
      final api = KugouApi(
        client: MockClient((req) async {
          calls++;
          if (req.url.path.contains('search')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'candidates': [
                    {'id': '1', 'accesskey': 'k'},
                  ],
                }),
              ),
              200,
            );
          }
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({'content': base64Encode(utf8.encode(lrc))}),
            ),
            200,
          );
        }),
      );
      final lyrics = await api.lyric('h');
      expect(calls, 2);
      expect(lyrics.lines, hasLength(2));
      expect(lyrics.lines.first.text, '夜车窗外');
    });

    test('没有候选返回 none', () async {
      final api = KugouApi(
<<<<<<< HEAD
        client: MockClient((_) async => http.Response.bytes(
          utf8.encode(jsonEncode({'candidates': <Object?>[]})),
          200,
        )),
=======
        client: MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(jsonEncode({'candidates': []})),
            200,
          ),
        ),
>>>>>>> main
      );
      expect((await api.lyric('h')).lines, isEmpty);
    });
  });

  group('KugouSource', () {
    const track = Track(
      id: TrackId(kind: SourceKind.online, value: 'kugou:ABC'),
      title: '夜车窗外',
      artist: '远灯',
    );

    test('从曲目标识里拆出 hash', () {
      expect(KugouSource.hashOf(track), 'ABC');
      const other = Track(
        id: TrackId(kind: SourceKind.online, value: 'qq:XYZ'),
        title: 'x',
      );
      expect(KugouSource.hashOf(other), isNull);
    });

    test('搜索结果转成曲目，标识带平台前缀', () async {
      final api = KugouApi(
        client: MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': {
                  'info': [
                    {'hash': 'H1', 'songname': '歌', 'singername': '人'},
                  ],
                },
              }),
            ),
            200,
          ),
        ),
      );
      final results = await KugouSource(api).search('歌');
      expect(results.tracks.single.id.value, 'kugou:H1');
    });
  });
}
