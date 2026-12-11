import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/data/db/database.dart';
import 'package:muse_player/domain/server.dart';
import 'package:muse_player/domain/track.dart';

/// 服务器表：读写，以及从第 2 版升级上来时旧数据还在。
void main() {
  final createdAt = DateTime(2026, 5, 1, 9);
  final base = ServerConfig(
    id: 'srv-1',
    kind: SourceKind.subsonic,
    name: '楼上的音乐',
    address: Uri.parse('https://music.example.com'),
    username: 'listen',
    deviceId: 'device-1',
    createdAt: DateTime(2026, 5, 1, 9),
  );

  late MuseDatabase db;
  setUp(() => db = MuseDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('保存、按添加先后读、更新、删除；行里没有密码列', () async {
    await db.upsertServer(base);
    // 标识与类型不会变，另一台服务器要整个重新构造。
    final jellyfin = ServerConfig(
      id: 'srv-2',
      kind: SourceKind.jellyfin,
      name: '客厅',
      address: Uri.parse('https://jelly.example.com'),
      username: 'listen',
      deviceId: 'device-2',
      userId: 'u-1',
      serverId: 's-1',
      serverVersion: '10.10.3',
      createdAt: DateTime(2026, 5, 1, 10),
    );
    await db.upsertServer(jellyfin);
    await db.upsertServer(base.copyWith(name: '楼上的音乐（新）'));

    final rows = await db.watchServers().first;
    // 临时诊断：对照带排序的查询与原生 SQL。
    for (final row in await db.select(db.servers).get()) {
      // ignore: avoid_print
      print('DIAG row ${row.id} createdAt=${row.createdAt}');
    }
    final raw = await db
        .customSelect(
          'SELECT id, created_at, typeof(created_at) AS t FROM servers ORDER BY created_at ASC, name ASC',
        )
        .get();
    for (final row in raw) {
      // ignore: avoid_print
      print(
        'DIAG sql ${row.read<String>('id')} created=${row.read<Object>('created_at')} type=${row.read<String>('t')}',
      );
    }
    for (final row in rows) {
      // ignore: avoid_print
      print('DIAG watch ${row.id} createdAt=${row.createdAt}');
    }
    expect(rows.map((row) => row.id), ['srv-1', 'srv-2']);
    expect(rows.first.toDomain().name, '楼上的音乐（新）');
    expect(rows.first.toDomain(), base.copyWith(name: '楼上的音乐（新）'));
    final restored = rows.last.toDomain();
    expect(restored.kind, SourceKind.jellyfin);
    expect(restored.userId, 'u-1');
    expect(restored.serverVersion, '10.10.3');
    expect(restored.subtitle, 'music.example.com · Jellyfin');
    expect(restored.lastUsedAt, isNull);
    for (final row in rows) {
      expect(row.toJson().keys, isNot(contains('password')));
    }

    expect(await db.removeServer('srv-1'), 1);
    expect(await db.serverById('srv-1'), isNull);
  });

  test('类型标签只有两种服务器有专门的说法', () {
    expect(ServerConfig.kindLabel(SourceKind.subsonic), 'Subsonic 兼容');
    expect(ServerConfig.kindLabel(SourceKind.jellyfin), 'Jellyfin');
    expect(ServerDraft.supportedKinds, [
      SourceKind.subsonic,
      SourceKind.jellyfin,
    ]);
  });

  test('从没有服务器表的第 2 版升级：歌曲和电台都在，服务器表是空的', () async {
    await db.close();
    final directory = Directory.systemTemp.createTempSync('muse-upgrade-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/muse.sqlite');

    var old = MuseDatabase(NativeDatabase(file));
    final folderId = await old
        .into(old.folders)
        .insert(
          FoldersCompanion.insert(
            bookmark: '',
            displayName: 'Imported',
            addedAt: createdAt,
          ),
        );
    await old
        .into(old.tracks)
        .insert(
          trackRow(
            const Track(
              id: TrackId(kind: SourceKind.local, value: '1/a.mp3'),
              title: '旧歌',
            ),
            folderId: folderId,
            addedAt: createdAt,
          ),
        );
    await old
        .into(old.radioStations)
        .insert(
          RadioStationsCompanion.insert(
            uuid: 'r-1',
            name: '夜航电台',
            streamUrl: 'https://demo.example.com/night',
            addedAt: createdAt,
          ),
        );
    await old.customStatement('DROP TABLE "${old.servers.actualTableName}"');
    await old.customStatement('PRAGMA user_version = 2');
    await old.close();

    db = MuseDatabase(NativeDatabase(file));
    expect((await db.allTracks()).single.title, '旧歌');
    expect((await db.select(db.radioStations).get()).single.name, '夜航电台');
    expect(await db.select(db.servers).get(), isEmpty);
    await db.upsertServer(base);
    expect((await db.serverById('srv-1'))!.name, '楼上的音乐');
  });
}
