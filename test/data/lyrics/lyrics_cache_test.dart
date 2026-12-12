import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse_player/data/lyrics/lrclib_api.dart';
import 'package:muse_player/data/lyrics/lyrics_resolver.dart';
import 'package:muse_player/domain/track.dart';

void main() {
  const remote = Track(
    id: TrackId.remote(kind: SourceKind.subsonic, sourceId: 's', remoteId: 'r'),
    title: '夜车窗外',
    artist: '远灯',
    duration: Duration(seconds: 232),
  );

  late _MemoryStore store;
  late int asked;

  setUp(() {
    store = _MemoryStore();
    asked = 0;
  });

  LyricsResolver resolverWith(http.Response Function() respond) {
    return LyricsResolver(
      online: LrcLibApi(
        client: MockClient((_) async {
          asked += 1;
          return respond();
        }),
      ),
      cache: store,
    );
  }

  group('歌词缓存', () {
    test('第一次问在线，第二次读缓存', () async {
      final resolver = resolverWith(
        () => http.Response.bytes(
          utf8.encode(jsonEncode({'syncedLyrics': '[00:01.00]在线找到的'})),
          200,
        ),
      );
      final first = await resolver.resolve(remote);
      expect(first.lines.single.text, '在线找到的');
      expect(asked, 1);
      expect(store.values[remote.id.key]?.lrc, contains('在线找到的'));
      expect(store.values[remote.id.key]?.source, 'lrclib');

      final second = await resolver.resolve(remote);
      expect(second.lines.single.text, '在线找到的');
      expect(asked, 1, reason: '第二次不该再联网');
    });

    test('在线没找到的不缓存，下次再问', () async {
      final resolver = resolverWith(() => http.Response('', 404));
      expect((await resolver.resolve(remote)).hasLines, isFalse);
      expect(store.values, isEmpty);
      await resolver.resolve(remote);
      expect(asked, 2);
    });

    test('纯音乐也缓存成空串', () async {
      final resolver = resolverWith(
        () => http.Response.bytes(
          utf8.encode(jsonEncode({'instrumental': true})),
          200,
        ),
      );
      expect((await resolver.resolve(remote)).isInstrumental, isTrue);
      expect(store.values[remote.id.key]?.lrc, '');
      expect((await resolver.resolve(remote)).isInstrumental, isTrue);
      expect(asked, 1);
    });

    test('缓存里的原文回到带时间的歌词', () async {
      store.values['local:x'] = (lrc: '[00:05.00]缓存里的', source: 'file');
      final resolver = LyricsResolver(cache: store);
      final lyrics = await resolver.resolve(
        const Track(
          id: TrackId(kind: SourceKind.local, value: 'x'),
          title: 't',
        ),
      );
      expect(lyrics.lines.single.at, const Duration(seconds: 5));
      expect(lyrics.lines.single.text, '缓存里的');
    });
  });
}

class _MemoryStore implements LyricsCacheStore {
  final values = <String, ({String lrc, String source})>{};

  @override
  Future<String?> read(String trackKey) async => values[trackKey]?.lrc;

  @override
  Future<void> write(String trackKey, String lrc, String source) async {
    values[trackKey] = (lrc: lrc, source: source);
  }
}
