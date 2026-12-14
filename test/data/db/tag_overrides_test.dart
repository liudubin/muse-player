import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/data/db/database.dart';
import 'package:muse_player/domain/track.dart';

/// 元数据覆盖：只存改过的字段，多次写合并，读的时候按字段名取。
void main() {
  late MuseDatabase db;
  final at = DateTime(2026, 12, 13, 9);

  setUp(() => db = MuseDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('没改过时返回空 map', () async {
    expect(await db.tagOverrideFor('local:a.mp3'), isEmpty);
  });

  test('写一次后能读回，只含改过的字段', () async {
    await db.setTagOverride('local:a.mp3', {'title': '夜车窗外'}, at);
    final override = await db.tagOverrideFor('local:a.mp3');
    expect(override, {'title': '夜车窗外'});
  });

  test('多次写合并，不丢之前的字段', () async {
    await db.setTagOverride('local:a.mp3', {'title': '夜车窗外'}, at);
    await db.setTagOverride('local:a.mp3', {'artist': '远灯'}, at);
    final override = await db.tagOverrideFor('local:a.mp3');
    expect(override['title'], '夜车窗外');
    expect(override['artist'], '远灯');
  });

  test('同一个字段再写以最新为准', () async {
    await db.setTagOverride('local:a.mp3', {'title': '旧名'}, at);
    await db.setTagOverride('local:a.mp3', {'title': '新名'}, at);
    expect((await db.tagOverrideFor('local:a.mp3'))['title'], '新名');
  });

  test('null 表示清空', () async {
    await db.setTagOverride('local:a.mp3', {'artist': '远灯'}, at);
    await db.setTagOverride('local:a.mp3', {'artist': null}, at);
    final override = await db.tagOverrideFor('local:a.mp3');
    expect(override.containsKey('artist'), isTrue);
    expect(override['artist'], isNull);
  });

  test('不同曲目互不影响', () async {
    await db.setTagOverride('local:a.mp3', {'title': 'A'}, at);
    await db.setTagOverride('local:b.mp3', {'title': 'B'}, at);
    expect((await db.tagOverrideFor('local:a.mp3'))['title'], 'A');
    expect((await db.tagOverrideFor('local:b.mp3'))['title'], 'B');
  });

  test('年份数字能存能读', () async {
    await db.setTagOverride('local:a.mp3', {'year': 2024}, at);
    expect((await db.tagOverrideFor('local:a.mp3'))['year'], 2024);
  });

  test('改了曲名，watchTracks 推出来的标题跟着变', () async {
    final folderId = await db
        .into(db.folders)
        .insert(
          FoldersCompanion.insert(
            bookmark: 'b',
            displayName: 'Music',
            addedAt: at,
          ),
        );
    await db.upsertTracks([
      trackRow(
        Track(
          id: const TrackId(kind: SourceKind.local, value: 'a.mp3'),
          title: '旧名',
          artist: '远灯',
        ),
        addedAt: at,
        folderId: folderId,
      ),
    ]);
    // 先拿到一次基线，再改。
    final first = await db.watchTracks().first;
    expect(first.single.title, '旧名');
    final afterEdit = db.watchTracks().firstWhere(
      (rows) => rows.single.title != '旧名',
    );
    await db.setTagOverride('a.mp3', {'title': '新名'}, at);
    final changed = await afterEdit.timeout(const Duration(seconds: 2));
    final track = changed.single
        .toDomain(folderRoot: '/')
        .applyTagOverrides(
          await db.allTagOverrides().then((m) => m['a.mp3'] ?? const {}),
        );
    expect(track.title, '新名');
    expect(track.artist, '远灯', reason: '没改的字段保留文件里的');
  });
}
