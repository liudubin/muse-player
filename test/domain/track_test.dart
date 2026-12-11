import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/domain/track.dart';

void main() {
  test('曲目标识的字符串形式与解析', () {
    const id = TrackId(kind: SourceKind.local, value: 'Album/a.mp3');
    expect(id.key, 'local:Album/a.mp3');
    expect(TrackId.parse(id.key), id);
    expect(TrackId.parse('online:netease:12345').value, 'netease:12345');
    expect(TrackId.parse('online:netease:12345').kind, SourceKind.online);
    expect(() => TrackId.parse('bogus:x'), throwsA(isA<FormatException>()));
    expect(() => TrackId.parse('local'), throwsA(isA<FormatException>()));
    expect(() => TrackId.parse('local:'), throwsA(isA<FormatException>()));
  });

  test('标题为空时退回去掉扩展名的文件名', () {
    const track = Track(
      id: TrackId(kind: SourceKind.local, value: 'Album/夜曲.flac'),
      title: '  ',
    );
    expect(track.displayTitle, '夜曲');
    expect(track.displayArtist, '未知艺术家');
    expect(track.isLocal, isTrue);
    expect(
      const Track(
        id: TrackId(kind: SourceKind.radio, value: 'x'),
        title: '  ',
        location: Uri.parse('https://a/b/c.mp3'),
      ).displayTitle,
      'c',
    );
  });

  test('copyWith 只改指定字段，相等性只看标识', () {
    const track = Track(
      id: TrackId(kind: SourceKind.local, value: 'a.mp3'),
      title: 'A',
      artist: 'X',
      playCount: 2,
    );
    final changed = track.copyWith(title: 'B');
    expect(changed.title, 'B');
    expect(changed.artist, 'X');
    expect(changed.playCount, 2);
    expect(changed, equals(track));
    expect(changed.hashCode, track.hashCode);
    expect(track.copyWith(playCount: 3).playCount, 3);
  });
}
