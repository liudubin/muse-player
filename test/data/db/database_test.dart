import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/data/db/database.dart';
import 'package:muse_player/domain/track.dart';

void main() {
  late MuseDatabase db;
  final addedAt = DateTime(2026, 1, 1, 12);

  setUp(() {
    db = MuseDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Track local(String path, String title, {String? artist}) {
    return Track(
      id: TrackId(kind: SourceKind.local, value: path),
      title: title,
      artist: artist,
    );
  }

  Future<int> addFolder() async {
    return db
        .into(db.folders)
        .insert(
          FoldersCompanion.insert(
            bookmark: 'bookmark',
            displayName: 'Music',
            addedAt: addedAt,
          ),
        );
  }

  test('按主键插入或更新，并按艺术家、专辑、音轨号排序', () async {
    final folderId = await addFolder();
    await db.upsertTracks([
      trackRow(
        local('zzz.mp3', 'C', artist: 'B'),
        addedAt: addedAt,
        folderId: folderId,
      ),
      trackRow(
        local('aaa.mp3', 'A', artist: 'A'),
        addedAt: addedAt,
        folderId: folderId,
      ),
    ]);
    await db.upsertTracks([
      trackRow(
        local('zzz.mp3', 'B', artist: 'B'),
        addedAt: addedAt,
        folderId: folderId,
      ),
    ]);

    final rows = await db.allTracks();
    expect(rows.map((row) => row.title), ['A', 'B']);
    final domain = rows.last.toDomain();
    expect(domain.id.key, 'local:zzz.mp3');
    expect(domain.artist, 'B');
    expect((await db.trackById('local:zzz.mp3'))?.title, 'B');
    expect(await db.trackById('local:none.mp3'), isNull);
  });

  test('移除不在清单内的曲目与整个文件夹的曲目', () async {
    final folderId = await addFolder();
    await db.upsertTracks([
      trackRow(local('a.mp3', 'A'), addedAt: addedAt, folderId: folderId),
      trackRow(local('b.mp3', 'B'), addedAt: addedAt, folderId: folderId),
    ]);
    expect(await db.removeTracksNotIn(['local:a.mp3', 'local:other.mp3']), 1);
    expect((await db.allTracks()).map((row) => row.path), ['a.mp3']);
    expect(await db.removeTracksInFolder(folderId), 1);
    expect(await db.allTracks(), isEmpty);
  });

  test('记录播放次数、最近播放时间与播放历史', () async {
    final folderId = await addFolder();
    await db.upsertTracks([
      trackRow(local('a.mp3', 'A'), addedAt: addedAt, folderId: folderId),
    ]);
    final first = DateTime(2026, 2, 1);
    final second = DateTime(2026, 3, 1);
    await db.markPlayed('local:a.mp3', first);
    await db.markPlayed('local:a.mp3', second);

    final row = (await db.trackById('local:a.mp3'))!;
    expect(row.playCount, 2);
    expect(row.lastPlayedAt, second);
    final history = await (db.select(
      db.playHistory,
    )..orderBy([(row) => OrderingTerm.asc(row.playedAt)])).get();
    expect(history.map((row) => row.playedAt), [first, second]);
  });

  test('队列快照只有一行，后写覆盖先写', () async {
    await db.saveQueueSnapshot('{"a":1}', addedAt);
    await db.saveQueueSnapshot(
      '{"a":2}',
      addedAt.add(const Duration(minutes: 1)),
    );
    expect(await db.loadQueueSnapshot(), '{"a":2}');
    final rows = await db.select(db.queueSnapshots).get();
    expect(rows, hasLength(1));
  });

  test('歌单与条目：整体替换并按位置读取', () async {
    final folderId = await addFolder();
    await db.upsertTracks([
      trackRow(local('a.mp3', 'A'), addedAt: addedAt, folderId: folderId),
    ]);
    await db.createPlaylist('p1', ' favourites', PlaylistKind.local, addedAt);
    await db.replacePlaylistItems('p1', [
      (trackId: 'local:a.mp3', remoteId: null),
      (trackId: null, remoteId: 'srv-9'),
    ]);
    await db.replacePlaylistItems('p1', [
      (trackId: null, remoteId: 'srv-7'),
      (trackId: 'local:a.mp3', remoteId: null),
    ]);

    final items = await db.itemsOfPlaylist('p1');
    expect(items.map((row) => row.position), [0, 1]);
    expect(items.first.trackId, isNull);
    expect(items.first.remoteId, 'srv-7');
    expect(items.last.trackId, 'local:a.mp3');
    final playlists = await db.select(db.playlists).get();
    expect(playlists.single.kind, PlaylistKind.local);
  });
}
