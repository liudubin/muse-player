import 'track.dart';

/// 远端的一张专辑。列表接口通常不带曲目，[tracks] 为空；取详情后才有。
class Album {
  const Album({
    required this.id,
    required this.name,
    this.artist,
    this.artistId,
    this.year,
    this.trackCount,
    this.duration,
    this.coverId,
    this.kind,
    this.tracks,
    this.addedAt,
    this.genre,
  });

  final String id;
  final String name;
  final String? artist;
  final String? artistId;
  final int? year;
  final int? trackCount;
  final Duration? duration;

  /// 封面引用，交给来源解析成可加载的地址；为空表示没有封面。
  final String? coverId;
  final SourceKind? kind;
  final List<Track>? tracks;
  final DateTime? addedAt;
  final String? genre;

  Album withTracks(List<Track> tracks) => Album(
    id: id,
    name: name,
    artist: artist,
    artistId: artistId,
    year: year,
    trackCount: trackCount,
    duration: duration,
    coverId: coverId,
    kind: kind,
    tracks: tracks,
    addedAt: addedAt,
    genre: genre,
  );
}

/// 远端的一位艺人。
class Artist {
  const Artist({
    required this.id,
    required this.name,
    this.albumCount,
    this.coverId,
  });

  final String id;
  final String name;
  final int? albumCount;
  final String? coverId;
}

/// 远端的一份歌单。[tracks] 取详情后才有。
class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    this.comment,
    this.owner,
    this.trackCount,
    this.duration,
    this.changed,
    this.created,
    this.coverId,
    this.isPublic,
    this.tracks,
  });

  final String id;
  final String name;
  final String? comment;
  final String? owner;
  final int? trackCount;
  final Duration? duration;

  /// 远端的修改时间；和本地的更新时间比较，新的赢。
  final DateTime? changed;
  final DateTime? created;
  final String? coverId;
  final bool? isPublic;
  final List<Track>? tracks;

  Playlist withTracks(List<Track> tracks) => Playlist(
    id: id,
    name: name,
    comment: comment,
    owner: owner,
    trackCount: trackCount,
    duration: duration,
    changed: changed,
    created: created,
    coverId: coverId,
    isPublic: isPublic,
    tracks: tracks,
  );
}

/// 一次搜索的三类结果。
class SearchResults {
  const SearchResults({
    this.albums = const [],
    this.artists = const [],
    this.tracks = const [],
  });

  final List<Album> albums;
  final List<Artist> artists;
  final List<Track> tracks;

  bool get isEmpty => albums.isEmpty && artists.isEmpty && tracks.isEmpty;
}

/// 连上服务器后拿到的账号信息，用来在设置页确认连的是哪一台。
class ServerAccount {
  const ServerAccount({
    required this.username,
    this.serverName,
    this.serverVersion,
    this.software,
    this.userId,
  });

  final String username;
  final String? serverName;
  final String? serverVersion;

  /// 服务器软件，例如 navidrome、jellyfin。
  final String? software;

  /// Jellyfin 的用户标识；Subsonic 没有。
  final String? userId;
}

/// 服务器上保存的播放队列，用来在另一台设备上接着听。
class RemotePlayQueue {
  const RemotePlayQueue({
    required this.entries,
    required this.position,
    this.current,
    this.changed,
    this.username,
  });

  final List<Track> entries;
  final String? current;
  final Duration position;
  final DateTime? changed;
  final String? username;
}

/// 来源接口抛出的错误。[message] 是给用户看的一句说明，不含任何凭据。
class MusicSourceException implements Exception {
  const MusicSourceException(this.message, {this.code});

  final String message;
  final int? code;

  @override
  String toString() => 'MusicSourceException: $message';
}
