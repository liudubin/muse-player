import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/data/db/database.dart';
import 'package:muse_player/domain/radio_station.dart';
import 'package:muse_player/domain/track.dart';

/// 收藏的电台：存取、更新、监听，以及从只存歌曲的旧版本数据库升级上来。
void main() {
  final addedAt = DateTime(2026, 5, 1, 9, 30);
  final jazz = RadioStation(
    uuid: 'uuid-jazz',
    name: 'Night Waves Radio',
    streamUrl: Uri.parse('https://edge.example.com/aac/128'),
    homepage: Uri.parse('https://example.com/'),
    tags: ['jazz', 'night'],
    country: 'The Netherlands',
    countryCode: 'NL',
    codec: 'AAC',
    bitrate: 128,
    clickCount: 42,
    voteCount: 310,
  );
  final news = RadioStation(
    uuid: 'uuid-news',
    name: '晨间新闻台',
    streamUrl: Uri.parse('https://news.example.com/live'),
  );

  late MuseDatabase db;

  setUp(() => db = MuseDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('收藏、监听、更新与移除', () async {
    final seen = <int>[];
    final subscription = db.watchRadioStations().listen(
      (rows) => seen.add(rows.length),
    );
    await db.saveRadioStation(jazz, addedAt: addedAt);
    await db.saveRadioStation(
      news,
      addedAt: addedAt.add(const Duration(minutes: 1)),
    );
    await Future<void>.delayed(Duration.zero);

    final rows = await db.watchRadioStations().first;
    expect(rows.map((row) => row.name), ['Night Waves Radio', '晨间新闻台']);
    expect(seen.last, 2);

    final restored = rows.first.toDomain();
    expect(restored, jazz);
    expect(restored.tags, ['jazz', 'night']);
    expect(restored.toTrack().id.kind, SourceKind.radio);

    // 再收藏同一台电台只更新信息，不会多出一条。
    await db.saveRadioStation(
      RadioStation(
        uuid: 'uuid-news',
        name: '晨间新闻台',
        streamUrl: news.streamUrl,
        tags: const ['新闻'],
        bitrate: 64,
      ),
      addedAt: addedAt,
    );
    final updated = (await db.radioStationByUuid('uuid-news'))!;
    expect(updated.tags, '新闻');
    expect(updated.bitrate, 64);
    expect(await db.watchRadioStations().first, hasLength(2));

    expect(await db.removeRadioStation('uuid-jazz'), 1);
    expect(await db.removeRadioStation('uuid-jazz'), 0);
    expect(await db.radioStationByUuid('uuid-jazz'), isNull);
    await subscription.cancel();
  });

  test('没有标签的电台往返后副标题仍然成立', () async {
    await db.saveRadioStation(news, addedAt: addedAt);
    final restored = (await db.radioStationByUuid('uuid-news'))!.toDomain();
    expect(restored.tags, isEmpty);
    expect(restored.subtitle, '电台');
    expect(restored.homepage, isNull);
    expect(restored.favicon, isNull);
  });

  test('从只存歌曲的第 1 版数据库升级：歌曲还在，电台表是空的', () async {
    await db.close();
    final directory = Directory.systemTemp.createTempSync('muse-upgrade-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/muse.sqlite');

    // 先建一个第 2 版的库并写入歌曲，再把电台表删掉、版本号改回 1，模拟已装了旧版本的用户。
    var old = MuseDatabase(NativeDatabase(file));
    final folderId = await old
        .into(old.folders)
        .insert(
          FoldersCompanion.insert(
            bookmark: '',
            displayName: 'Imported',
            addedAt: addedAt,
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
            addedAt: addedAt,
          ),
        );
    await old.customStatement(
      'DROP TABLE "${old.radioStations.actualTableName}"',
    );
    await old.customStatement('PRAGMA user_version = 1');
    await old.close();

    db = MuseDatabase(NativeDatabase(file));
    final titles = (await db.allTracks()).map((row) => row.title).toList();
    expect(titles, ['旧歌']);
    expect(await db.select(db.radioStations).get(), isEmpty);
    await db.saveRadioStation(news, addedAt: addedAt);
    expect((await db.radioStationByUuid('uuid-news'))!.name, '晨间新闻台');
  });

  test('companion 把可空字段写成空，而不是丢掉这一列', () {
    final row = radioStationRow(news, addedAt: addedAt);
    expect(row.uuid.value, 'uuid-news');
    expect(row.tags.value, '');
    expect(row.bitrate, const Value<int?>(null));
    expect(row.addedAt.value, addedAt);
  });
}
