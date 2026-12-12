import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/data/lyrics/lyrics_resolver.dart';
import 'package:muse_player/domain/track.dart';

void main() {
  late Directory dir;
  late Track track;

  Track trackAt(String file) => Track(
    id: TrackId(kind: SourceKind.local, value: file),
    title: '歌',
    artist: '人',
    location: Uri.file('${dir.path}${Platform.pathSeparator}$file'),
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('muse-lrc-');
    track = trackAt('song.mp3');
    File('${dir.path}${Platform.pathSeparator}song.mp3').writeAsStringSync('');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  group('LyricsResolver', () {
    test('同名 .lrc 被找到并解析', () async {
      File(
        '${dir.path}${Platform.pathSeparator}song.lrc',
      ).writeAsString('[00:01.00]第一句\n[00:05.00]第二句\n');
      final lyrics = await const LyricsResolver().resolve(track);
      expect(lyrics.lines.map((l) => l.text), ['第一句', '第二句']);
    });

    test('没有 .lrc 时返回 none', () async {
      final lyrics = await const LyricsResolver().resolve(track);
      expect(lyrics.hasLines, isFalse);
      expect(lyrics.isInstrumental, isFalse);
    });

    test('UTF-8 BOM 不进第一行文字', () async {
      File(
        '${dir.path}${Platform.pathSeparator}song.lrc',
      ).writeAsBytesSync([0xEF, 0xBB, 0xBF, ...utf8.encode('[00:01.00]开头')]);
      final lyrics = await const LyricsResolver().resolve(track);
      expect(lyrics.lines.single.text, '开头');
    });

    test('不是 UTF-8 的文件当没有歌词', () async {
      File(
        '${dir.path}${Platform.pathSeparator}song.lrc',
      ).writeAsBytesSync([0xFF, 0xFE, 0x00, 0x5B]);
      final lyrics = await const LyricsResolver().resolve(track);
      expect(lyrics.hasLines, isFalse);
    });

    test('文件名里有点的只去最后一个扩展名', () async {
      final dotted = trackAt('a.b.mp3');
      File(
        '${dir.path}${Platform.pathSeparator}a.b.lrc',
      ).writeAsStringSync('[00:01.00]x');
      final lyrics = await const LyricsResolver().resolve(dotted);
      expect(lyrics.lines.single.text, 'x');
    });

    test('远端曲目没有本地文件，直接 none', () async {
      final remote = Track(
        id: const TrackId.remote(
          kind: SourceKind.subsonic,
          sourceId: 's',
          remoteId: 'r',
        ),
        title: '远',
        artist: '人',
      );
      final lyrics = await const LyricsResolver().resolve(remote);
      expect(lyrics.hasLines, isFalse);
    });
  });
}
