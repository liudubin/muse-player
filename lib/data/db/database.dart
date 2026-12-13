import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../domain/radio_station.dart';
import '../../domain/server.dart';
import '../../domain/track.dart';
import '../lyrics/lyrics_resolver.dart' show LyricsCacheStore;
import 'tables.dart';

export 'tables.dart';

part 'database.g.dart';

/// 本地数据库。生产环境用 [MuseDatabase.open]，测试里传入内存执行器。
@DriftDatabase(
  tables: [
    Folders,
    Tracks,
    Playlists,
    PlaylistItems,
    PlayHistory,
    QueueSnapshots,
    RadioStations,
    Servers,
    DownloadedTracks,
    LyricsCache,
    TagOverrides,
  ],
)
class MuseDatabase extends _$MuseDatabase implements LyricsCacheStore {
  MuseDatabase(super.executor);

  factory MuseDatabase.open() => MuseDatabase(driftDatabase(name: 'muse'));

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      // 第 2 版加入收藏的电台。之前的表原样保留，不丢数据。
      if (from < 2) {
        await m.createTable(radioStations);
      }
      // 第 3 版加入自托管服务器。
      if (from < 3) {
        await m.createTable(servers);
      }
      // 第 4 版加入已下载的曲目。
      if (from < 4) {
        await m.createTable(downloadedTracks);
      }
      // 第 5 版加入歌词缓存。
      if (from < 5) {
        await m.createTable(lyricsCache);
      }
      // 第 6 版加入元数据覆盖。
      if (from < 6) {
        await m.createTable(tagOverrides);
      }
    },
  );

  /// 插入或按主键更新。
  Future<void> upsertTracks(List<TracksCompanion> rows) async {
    await batch((batch) => batch.insertAllOnConflictUpdate(tracks, rows));
  }

  Future<List<TrackRow>> allTracks() async {
    final query = select(tracks)
      ..orderBy([
        (row) => OrderingTerm.asc(row.artist),
        (row) => OrderingTerm.asc(row.album),
        (row) => OrderingTerm.asc(row.discNumber),
        (row) => OrderingTerm.asc(row.trackNumber),
        (row) => OrderingTerm.asc(row.title),
      ]);
    return query.get();
  }

  Stream<List<TrackRow>> watchTracks() {
    final query = select(tracks)
      ..orderBy([
        (row) => OrderingTerm.asc(row.artist),
        (row) => OrderingTerm.asc(row.album),
        (row) => OrderingTerm.asc(row.discNumber),
        (row) => OrderingTerm.asc(row.trackNumber),
        (row) => OrderingTerm.asc(row.title),
      ]);
    return query.watch();
  }

  Future<TrackRow?> trackById(String id) async {
    return (select(
      tracks,
    )..where((row) => row.id.equals(id))).getSingleOrNull();
  }

  /// 删除不在 [keepIds] 里的曲目，返回删除的数量。
  /// 删除库里不在 [keepIds] 里的曲目，返回删除的数量。
  Future<int> removeTracksNotIn(Iterable<String> keepIds) async {
    final ids = await (select(
      tracks,
    )..where((row) => row.id.isNotIn(keepIds))).map((row) => row.id).get();
    return deleteTracks(ids);
  }

  Future<int> removeTracksInFolder(int folderId) async {
    final ids =
        await (select(tracks)..where((row) => row.folderId.equals(folderId)))
            .map((row) => row.id)
            .get();
    return deleteTracks(ids);
  }

  /// 删除曲目前先清掉播放历史与歌单里的引用，避免撞上外键。
  Future<int> deleteTracks(Iterable<String> ids) async {
    final list = ids.toList();
    if (list.isEmpty) {
      return 0;
    }
    return transaction<int>(() async {
      await (delete(playHistory)..where((row) => row.trackId.isIn(list))).go();
      await (delete(
        playlistItems,
      )..where((row) => row.trackId.isIn(list))).go();
      return (delete(tracks)..where((row) => row.id.isIn(list))).go();
    });
  }

  Future<void> markPlayed(String id, DateTime at) async {
    final current = await trackById(id);
    final query = update(tracks)..where((row) => row.id.equals(id));
    await query.write(
      TracksCompanion(
        lastPlayedAt: Value(at),
        playCount: Value((current?.playCount ?? 0) + 1),
      ),
    );
    await into(
      playHistory,
    ).insert(PlayHistoryCompanion.insert(trackId: id, playedAt: at));
  }

  Future<void> saveQueueSnapshot(String payload, DateTime at) async {
    await into(queueSnapshots).insertOnConflictUpdate(
      QueueSnapshotsCompanion.insert(
        id: 'default',
        payload: payload,
        savedAt: at,
      ),
    );
  }

  Future<String?> loadQueueSnapshot() async {
    final row = await (select(
      queueSnapshots,
    )..where((row) => row.id.equals('default'))).getSingleOrNull();
    return row?.payload;
  }

  Future<PlaylistRow> createPlaylist(
    String id,
    String name,
    PlaylistKind kind,
    DateTime at,
  ) async {
    await into(playlists).insert(
      PlaylistsCompanion.insert(id: id, name: name, kind: kind, updatedAt: at),
      mode: InsertMode.insertOrIgnore,
    );
    return (select(playlists)..where((row) => row.id.equals(id))).getSingle();
  }

  /// 一首曲目的下载记录；没下载过返回空。
  Future<DownloadRow?> downloadedTrack(String trackKey) {
    final query = select(downloadedTracks)
      ..where((row) => row.trackKey.equals(trackKey));
    return query.getSingleOrNull();
  }

  /// 记录一次下载完成。
  Future<void> recordDownload({
    required String trackKey,
    required String serverId,
    required String remoteId,
    required String filePath,
    required int sizeBytes,
    required DateTime at,
  }) {
    return into(downloadedTracks).insertOnConflictUpdate(
      DownloadedTracksCompanion.insert(
        trackKey: trackKey,
        serverId: serverId,
        remoteId: remoteId,
        filePath: filePath,
        sizeBytes: Value(sizeBytes),
        downloadedAt: at,
      ),
    );
  }

  /// 删除下载记录；文件由调用方删除。
  Future<int> removeDownload(String trackKey) {
    final query = delete(downloadedTracks)
      ..where((row) => row.trackKey.equals(trackKey));
    return query.go();
  }

  /// 全部歌单，按名字排。
  Future<List<PlaylistRow>> allPlaylists() {
    final query = select(playlists)
      ..orderBy([(row) => OrderingTerm.asc(row.name)]);
    return query.get();
  }

  /// 插入或按主键更新。镜像服务器上的歌单时用：名字变了以服务器为准。
  Future<void> upsertPlaylist(
    String id,
    String name,
    PlaylistKind kind,
    DateTime at, {
    String? remoteRef,
  }) {
    return into(playlists).insertOnConflictUpdate(
      PlaylistsCompanion.insert(
        id: id,
        name: name,
        kind: kind,
        updatedAt: at,
        remoteRef: Value(remoteRef),
      ),
    );
  }

  /// 用给定的曲目列表整体替换歌单内容。
  Future<void> replacePlaylistItems(
    String playlistId,
    List<({String? trackId, String? remoteId})> items,
  ) async {
    await transaction(() async {
      await (delete(
        playlistItems,
      )..where((row) => row.playlistId.equals(playlistId))).go();
      await batch(
        (batch) => batch.insertAll(playlistItems, [
          for (var position = 0; position < items.length; position += 1)
            PlaylistItemsCompanion.insert(
              playlistId: playlistId,
              position: position,
              trackId: Value(items[position].trackId),
              remoteId: Value(items[position].remoteId),
            ),
        ]),
      );
    });
  }

  Future<List<PlaylistItemRow>> itemsOfPlaylist(String playlistId) async {
    final query = select(playlistItems)
      ..where((row) => row.playlistId.equals(playlistId))
      ..orderBy([(row) => OrderingTerm.asc(row.position)]);
    return query.get();
  }

  Future<List<TrackRow>> tracksInFolder(int folderId) {
    final query = select(tracks)..where((row) => row.folderId.equals(folderId));
    return query.get();
  }

  Future<List<FolderRow>> allFolders() {
    final query = select(folders)..orderBy([(row) => OrderingTerm.asc(row.id)]);
    return query.get();
  }

  Future<FolderRow?> folderByBookmark(String bookmark) async {
    final query = select(folders)
      ..where((row) => row.bookmark.equals(bookmark));
    return query.getSingleOrNull();
  }

  Future<int> deleteFolder(int folderId) {
    final query = delete(folders)..where((row) => row.id.equals(folderId));
    return query.go();
  }

  /// 收藏的电台，按收藏先后排。
  Stream<List<RadioStationRow>> watchRadioStations() {
    final query = select(radioStations)
      ..orderBy([
        (row) => OrderingTerm.asc(row.addedAt),
        (row) => OrderingTerm.asc(row.name),
      ]);
    return query.watch();
  }

  Future<RadioStationRow?> radioStationByUuid(String uuid) {
    final query = select(radioStations)..where((row) => row.uuid.equals(uuid));
    return query.getSingleOrNull();
  }

  /// 收藏一台电台；已经收藏过就更新它的信息。
  Future<void> saveRadioStation(
    RadioStation station, {
    required DateTime addedAt,
  }) {
    return into(
      radioStations,
    ).insertOnConflictUpdate(radioStationRow(station, addedAt: addedAt));
  }

  Future<int> removeRadioStation(String uuid) {
    final query = delete(radioStations)..where((row) => row.uuid.equals(uuid));
    return query.go();
  }

  /// 已添加的服务器，按添加先后排。
  Stream<List<ServerRow>> watchServers() {
    final query = select(servers)
      ..orderBy([
        (row) => OrderingTerm.asc(row.createdAt),
        (row) => OrderingTerm.asc(row.name),
      ]);
    return query.watch();
  }

  Future<ServerRow?> serverById(String id) {
    final query = select(servers)..where((row) => row.id.equals(id));
    return query.getSingleOrNull();
  }

  /// 插入或按主键更新。
  Future<void> upsertServer(ServerConfig config) {
    return into(servers).insertOnConflictUpdate(serverRow(config));
  }

  Future<int> removeServer(String id) {
    final query = delete(servers)..where((row) => row.id.equals(id));
    return query.go();
  }

  Future<void> setFolderScanned(int folderId, DateTime at) async {
    final query = update(folders)..where((row) => row.id.equals(folderId));
    await query.write(FoldersCompanion(lastScanAt: Value(at)));
  }

  @override
  Future<String?> read(String trackKey) async {
    final row = await (select(
      lyricsCache,
    )..where((row) => row.trackKey.equals(trackKey))).getSingleOrNull();
    return row?.lrc;
  }

  @override
  Future<void> write(String trackKey, String lrc, String source) {
    return into(lyricsCache).insertOnConflictUpdate(
      LyricsCacheCompanion.insert(
        trackKey: trackKey,
        lrc: lrc,
        source: source,
        cachedAt: DateTime.now(),
      ),
    );
  }

  /// 读某首歌的元数据覆盖；没改过返回空 map。
  Future<Map<String, Object?>> tagOverrideFor(String trackId) async {
    final row = await (select(
      tagOverrides,
    )..where((row) => row.trackId.equals(trackId))).getSingleOrNull();
    if (row == null) return const {};
    final fields = row.fields.split(',');
    return {
      for (final f in fields)
        if (f.isNotEmpty) f: _overrideValue(row, f),
    };
  }

  static Object? _overrideValue(TagOverrideRow row, String field) =>
      switch (field) {
        'title' => row.title,
        'artist' => row.artist,
        'album' => row.album,
        'albumArtist' => row.albumArtist,
        'genre' => row.genre,
        'year' => row.year,
        _ => null,
      };

  /// 写元数据覆盖；[changes] 里的键是字段名，值是新值（null 表示清空）。
  Future<void> setTagOverride(
    String trackId,
    Map<String, Object?> changes,
    DateTime at,
  ) async {
    final existing = await (select(
      tagOverrides,
    )..where((row) => row.trackId.equals(trackId))).getSingleOrNull();
    final merged = <String, Object?>{
      if (existing != null) ...await tagOverrideFor(trackId),
      ...changes,
    };
    await into(tagOverrides).insertOnConflictUpdate(
      TagOverridesCompanion.insert(
        trackId: trackId,
        title: Value(merged['title'] as String?),
        artist: Value(merged['artist'] as String?),
        album: Value(merged['album'] as String?),
        albumArtist: Value(merged['albumArtist'] as String?),
        genre: Value(merged['genre'] as String?),
        year: Value(merged['year'] as int?),
        fields: merged.keys.join(','),
        updatedAt: at,
      ),
    );
  }
}

extension TrackRowMapper on TrackRow {
  /// 数据库行不存绝对路径：本地曲目传入所在文件夹的根目录 [folderRoot]，才能得到播放地址。
  Track toDomain({String? folderRoot}) {
    final prefix = folderId == null ? null : '$folderId/';
    final relative = prefix != null && path.startsWith(prefix)
        ? path.substring(prefix.length)
        : path;
    return Track(
      id: TrackId(kind: kind, value: path),
      title: title,
      artist: artist,
      album: album,
      albumArtist: albumArtist,
      genre: genre,
      year: year,
      trackNumber: trackNumber,
      trackTotal: trackTotal,
      discNumber: discNumber,
      discTotal: discTotal,
      duration: durationMs == null ? null : Duration(milliseconds: durationMs!),
      sampleRate: sampleRate,
      channels: channels,
      bitrate: bitrate,
      coverPath: coverPath,
      sizeBytes: sizeBytes,
      modifiedAt: modifiedAt,
      addedAt: addedAt,
      lastPlayedAt: lastPlayedAt,
      playCount: playCount,
      location: folderRoot == null || relative.isEmpty
          ? null
          : Uri.file(
              folderRoot.endsWith('/')
                  ? '$folderRoot$relative'
                  : '$folderRoot/$relative',
            ),
    );
  }
}

/// 把领域曲目写成数据库行；本地曲目的位置就是 [TrackId.value]。
TracksCompanion trackRow(
  Track track, {
  int? folderId,
  required DateTime addedAt,
}) {
  return TracksCompanion(
    id: Value(track.id.key),
    kind: Value(track.id.kind),
    path: Value(track.id.value),
    folderId: Value(folderId),
    title: Value(track.title),
    artist: Value(track.artist),
    album: Value(track.album),
    albumArtist: Value(track.albumArtist),
    genre: Value(track.genre),
    year: Value(track.year),
    trackNumber: Value(track.trackNumber),
    trackTotal: Value(track.trackTotal),
    discNumber: Value(track.discNumber),
    discTotal: Value(track.discTotal),
    durationMs: Value(track.duration?.inMilliseconds),
    sampleRate: Value(track.sampleRate),
    channels: Value(track.channels),
    bitrate: Value(track.bitrate),
    coverPath: Value(track.coverPath),
    sizeBytes: Value(track.sizeBytes),
    modifiedAt: Value(track.modifiedAt),
    // 再次扫描时保留第一次入库的时间。
    addedAt: Value(track.addedAt ?? addedAt),
    lastPlayedAt: Value(track.lastPlayedAt),
    playCount: Value(track.playCount),
  );
}

extension RadioStationRowMapper on RadioStationRow {
  RadioStation toDomain() {
    return RadioStation(
      uuid: uuid,
      name: name,
      streamUrl: Uri.parse(streamUrl),
      homepage: homepage == null ? null : Uri.tryParse(homepage!),
      favicon: favicon == null ? null : Uri.tryParse(favicon!),
      tags: RadioStationRowMapper.splitTags(tags),
      country: country,
      countryCode: countryCode,
      codec: codec,
      bitrate: bitrate,
      clickCount: clickCount,
      voteCount: voteCount,
    );
  }

  static List<String> splitTags(String joined) {
    return joined
        .split(',')
        .map((tag) => tag.trim())
        .where((tag) => tag.isNotEmpty)
        .toList();
  }
}

/// 把一台电台写成数据库行。
RadioStationsCompanion radioStationRow(
  RadioStation station, {
  required DateTime addedAt,
}) {
  return RadioStationsCompanion.insert(
    uuid: station.uuid,
    name: station.name,
    streamUrl: station.streamUrl.toString(),
    homepage: Value(station.homepage?.toString()),
    favicon: Value(station.favicon?.toString()),
    tags: Value(station.tags.join(',')),
    country: Value(station.country),
    countryCode: Value(station.countryCode),
    codec: Value(station.codec),
    bitrate: Value(station.bitrate),
    clickCount: Value(station.clickCount),
    voteCount: Value(station.voteCount),
    addedAt: addedAt,
  );
}

extension ServerRowMapper on ServerRow {
  ServerConfig toDomain() => ServerConfig(
    id: id,
    kind: kind,
    name: name,
    address: Uri.parse(address),
    username: username,
    deviceId: deviceId,
    userId: userId,
    serverId: serverId,
    serverVersion: serverVersion,
    createdAt: createdAt,
    lastUsedAt: lastUsedAt,
  );
}

/// 把一台服务器写成数据库行。密码不在这里。
ServersCompanion serverRow(ServerConfig config) {
  return ServersCompanion.insert(
    id: config.id,
    kind: config.kind,
    name: config.name,
    address: config.address.toString(),
    username: config.username,
    deviceId: config.deviceId,
    userId: Value(config.userId),
    serverId: Value(config.serverId),
    serverVersion: Value(config.serverVersion),
    createdAt: config.createdAt,
    lastUsedAt: Value(config.lastUsedAt),
  );
}
