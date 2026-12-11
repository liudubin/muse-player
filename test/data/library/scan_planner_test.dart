import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/data/library/scan_planner.dart';
import 'package:muse_player/domain/track.dart';

void main() {
  final t0 = DateTime(2026, 1, 1, 8, 0, 0);

  test('按扩展名判断是否音频', () {
    expect(hasAudioExtension('a.MP3'), isTrue);
    expect(hasAudioExtension('dir/b.flac'), isTrue);
    expect(hasAudioExtension('c.m4a?x=1'), isFalse);
    expect(hasAudioExtension('notes.txt'), isFalse);
    expect(hasAudioExtension('noext'), isFalse);
    expect(hasAudioExtension('.hidden'), isFalse);
    expect(audioExtensionOf('A/B/C.WAV'), 'wav');
    expect(
      normalizeRelativePath(r'\Music\.\Album\\a.mp3'),
      'Music/Album/a.mp3',
    );
  });

  test('本地曲目标识带文件夹 id', () {
    final id = localTrackId(3, 'Album/a.mp3');
    expect(id.key, 'local:3/Album/a.mp3');
    expect(TrackId.parse(id.key), id);
  });

  test('首次扫描：全部需要解析，没有要删除的', () {
    final plan = planScan(
      folderId: 1,
      existing: const [],
      found: [
        FoundFile(relativePath: 'a.mp3', sizeBytes: 10, modifiedAt: t0),
        FoundFile(relativePath: r'sub\b.flac', sizeBytes: 20, modifiedAt: t0),
      ],
    );
    expect(plan.changed.map((file) => file.relativePath), [
      'a.mp3',
      'sub/b.flac',
    ]);
    expect(plan.removedTrackIds, isEmpty);
    expect(plan.unchanged, 0);
  });

  test('大小与修改时间都没变才算未变；修改时间精确到秒', () {
    final plan = planScan(
      folderId: 7,
      existing: [
        ExistingFile(relativePath: 'same.mp3', sizeBytes: 10, modifiedAt: t0),
        ExistingFile(
          relativePath: 'resized.mp3',
          sizeBytes: 10,
          modifiedAt: t0,
        ),
        ExistingFile(
          relativePath: 'touched.mp3',
          sizeBytes: 10,
          modifiedAt: t0,
        ),
        ExistingFile(relativePath: 'unknown.mp3'),
        ExistingFile(relativePath: 'gone.mp3', sizeBytes: 10, modifiedAt: t0),
      ],
      found: [
        FoundFile(
          relativePath: 'same.mp3',
          sizeBytes: 10,
          modifiedAt: t0.add(const Duration(milliseconds: 900)),
        ),
        FoundFile(relativePath: 'resized.mp3', sizeBytes: 11, modifiedAt: t0),
        FoundFile(
          relativePath: 'touched.mp3',
          sizeBytes: 10,
          modifiedAt: t0.add(const Duration(seconds: 1)),
        ),
        FoundFile(relativePath: 'unknown.mp3', sizeBytes: 10, modifiedAt: t0),
        FoundFile(relativePath: 'same.mp3', sizeBytes: 10, modifiedAt: t0),
      ],
    );
    expect(plan.changed.map((file) => file.relativePath), [
      'resized.mp3',
      'touched.mp3',
      'unknown.mp3',
    ]);
    expect(plan.unchanged, 1);
    expect(plan.removedTrackIds, ['local:7/gone.mp3']);
  });
}
