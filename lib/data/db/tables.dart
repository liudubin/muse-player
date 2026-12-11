import 'package:drift/drift.dart';

import '../../domain/track.dart';

/// 本地曲目所在文件夹。iOS 上靠 security-scoped bookmark 重新获得访问权。
@DataClassName('FolderRow')
class Folders extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get bookmark => text()();
  TextColumn get displayName => text()();
  DateTimeColumn get addedAt => dateTime()();
  DateTimeColumn get lastScanAt => dateTime().nullable()();
}

@DataClassName('TrackRow')
class Tracks extends Table {
  /// [TrackId.key]。
  TextColumn get id => text()();
  TextColumn get kind => textEnum<SourceKind>()();

  /// 本地：相对所属文件夹的路径；远端：服务器上的 id。
  TextColumn get path => text()();
  IntColumn get folderId => integer().nullable().references(Folders, #id)();
  TextColumn get title => text()();
  TextColumn get artist => text().nullable()();
  TextColumn get album => text().nullable()();
  TextColumn get albumArtist => text().nullable()();
  TextColumn get genre => text().nullable()();
  IntColumn get year => integer().nullable()();
  IntColumn get trackNumber => integer().nullable()();
  IntColumn get trackTotal => integer().nullable()();
  IntColumn get discNumber => integer().nullable()();
  IntColumn get discTotal => integer().nullable()();
  IntColumn get durationMs => integer().nullable()();
  IntColumn get sampleRate => integer().nullable()();
  IntColumn get channels => integer().nullable()();
  IntColumn get bitrate => integer().nullable()();
  TextColumn get coverPath => text().nullable()();
  IntColumn get sizeBytes => integer().nullable()();
  DateTimeColumn get modifiedAt => dateTime().nullable()();
  DateTimeColumn get addedAt => dateTime()();
  DateTimeColumn get lastPlayedAt => dateTime().nullable()();
  IntColumn get playCount => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PlaylistRow')
class Playlists extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get kind => textEnum<PlaylistKind>()();

  /// 服务器上的歌单 id，本地歌单为空。
  TextColumn get remoteRef => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PlaylistItemRow')
class PlaylistItems extends Table {
  TextColumn get playlistId => text().references(Playlists, #id)();
  IntColumn get position => integer()();

  /// 服务器歌单里尚未入库的曲目，这一列为空，只保留 [remoteId]。
  TextColumn get trackId => text().nullable().references(Tracks, #id)();
  TextColumn get remoteId => text().nullable()();

  @override
  Set<Column> get primaryKey => {playlistId, position};
}

class PlayHistory extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get trackId => text().references(Tracks, #id)();
  DateTimeColumn get playedAt => dateTime()();
}

/// 播放队列快照，只有一行（id 固定为 default）。
@DataClassName('QueueSnapshotRow')
class QueueSnapshots extends Table {
  TextColumn get id => text()();
  TextColumn get payload => text()();
  DateTimeColumn get savedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}
