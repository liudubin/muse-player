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

/// 收藏的电台直播流。
@DataClassName('RadioStationRow')
class RadioStations extends Table {
  /// 电台目录里的标识；手动添加的电台是流地址的摘要。
  TextColumn get uuid => text()();
  TextColumn get name => text()();

  /// 真正可播的地址。
  TextColumn get streamUrl => text()();
  TextColumn get homepage => text().nullable()();
  TextColumn get favicon => text().nullable()();

  /// 逗号分隔。
  TextColumn get tags => text().withDefault(const Constant(''))();
  TextColumn get country => text().nullable()();
  TextColumn get countryCode => text().nullable()();
  TextColumn get codec => text().nullable()();

  /// 码率，kbps。
  IntColumn get bitrate => integer().nullable()();
  IntColumn get clickCount => integer().nullable()();
  IntColumn get voteCount => integer().nullable()();
  DateTimeColumn get addedAt => dateTime()();

  /// 手动排序用；现在按收藏时间排。
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {uuid};
}

/// 一台自托管服务器。密码不在这里，存在系统钥匙串里，按 [id] 索引。
@DataClassName('ServerRow')
class Servers extends Table {
  TextColumn get id => text()();

  /// subsonic 或 jellyfin。
  TextColumn get kind => textEnum<SourceKind>()();

  /// 显示用的名字：用户起的，或者服务器的名字。
  TextColumn get name => text()();
  TextColumn get address => text()();
  TextColumn get username => text()();

  /// 这台设备在这台服务器上的稳定标识，服务器用它区分设备。
  TextColumn get deviceId => text()();

  /// Jellyfin 登录后拿到的用户与服务器标识；Subsonic 没有这两项。
  TextColumn get userId => text().nullable()();
  TextColumn get serverId => text().nullable()();
  TextColumn get serverVersion => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get lastUsedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// 已下载到本地的远端曲目。播放时优先用本地文件，断网也能播。
@DataClassName('DownloadRow')
class DownloadedTracks extends Table {
  /// 曲目标识的字符串形式（TrackId.key），例如 `subsonic:<serverId>:<remoteId>`。
  TextColumn get trackKey => text()();
  TextColumn get serverId => text()();
  TextColumn get remoteId => text()();
  TextColumn get filePath => text()();
  IntColumn get sizeBytes => integer().nullable()();
  DateTimeColumn get downloadedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {trackKey};
}

/// 找到的歌词，按曲目标识存一份 LRC 原文。
///
/// 存解析前的原文而不是解析后的行：格式改动时不用迁移，纯音乐与「没有」也能分开存。
/// 纯音乐存空串；没找到不写行（下次再问）。
@DataClassName('LyricsCacheRow')
class LyricsCache extends Table {
  /// 曲目标识的字符串形式（TrackId.key）。
  TextColumn get trackKey => text()();

  /// LRC 原文；空串表示纯音乐。
  TextColumn get lrc => text()();

  /// 歌词来自哪里：`file`、`lrclib`、`netease`、`qq`。排查问题时知道该查哪条路。
  TextColumn get source => text()();

  DateTimeColumn get cachedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {trackKey};
}

/// 用户改过的曲目元数据；不改原文件，读的时候叠在文件标签上。
///
/// 只存改过的字段（空值表示用户清空了这个字段）；远端曲目的元数据由服务器决定，不进这里。
@DataClassName('TagOverrideRow')
class TagOverrides extends Table {
  /// 曲目标识（TrackId.key）。
  TextColumn get trackId => text()();

  TextColumn get title => text().nullable()();
  TextColumn get artist => text().nullable()();
  TextColumn get album => text().nullable()();
  TextColumn get albumArtist => text().nullable()();
  TextColumn get genre => text().nullable()();
  IntColumn get year => integer().nullable()();

  /// 哪些字段是用户明确改过的；没在表里的字段仍读文件。
  TextColumn get fields => text()();

  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {trackId};
}

/// 待发给 Last.fm 的播放记录；离线时攒着，联网再发。
///
/// 一行一次播放。发出去就删；发不出去（网络、会话过期）留着下次再试。
@DataClassName('ScrobbleQueueRow')
class ScrobbleQueue extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get artist => text()();
  TextColumn get track => text()();
  TextColumn get album => text().nullable()();
  IntColumn get durationSeconds => integer()();
  DateTimeColumn get playedAt => dateTime()();
}
