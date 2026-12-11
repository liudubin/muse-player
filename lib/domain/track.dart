import 'package:collection/collection.dart';

/// 曲目来源。
enum SourceKind { local, subsonic, jellyfin, online, radio }

/// 歌单来源。
enum PlaylistKind { local, subsonic, jellyfin, online }

/// 曲目的稳定标识：来源类型加该来源内的唯一值。
///
/// 本地曲目的值是相对所属文件夹的路径，远端曲目是服务器上的 id，在线平台是「平台:歌曲 id」。
class TrackId {
  const TrackId({required this.kind, required this.value});

  final SourceKind kind;
  final String value;

  /// 写进数据库与播放队列的字符串形式。
  String get key => '${kind.name}:$value';

  static TrackId parse(String key) {
    final separator = key.indexOf(':');
    if (separator <= 0 || separator == key.length - 1) {
      throw FormatException('不是合法的曲目标识', key);
    }
    final SourceKind kind;
    try {
      kind = SourceKind.values.byName(key.substring(0, separator));
    } on ArgumentError {
      throw FormatException('未知的曲目来源', key);
    }
    return TrackId(kind: kind, value: key.substring(separator + 1));
  }

  @override
  bool operator ==(Object other) =>
      other is TrackId && other.kind == kind && other.value == value;

  @override
  int get hashCode => Object.hash(kind, value);

  @override
  String toString() => key;
}

/// 一首曲目。界面与播放器只认这个对象，不认数据库行。
class Track {
  const Track({
    required this.id,
    required this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.genre,
    this.year,
    this.trackNumber,
    this.trackTotal,
    this.discNumber,
    this.discTotal,
    this.duration,
    this.sampleRate,
    this.channels,
    this.bitrate,
    this.location,
    this.coverPath,
    this.sizeBytes,
    this.modifiedAt,
    this.addedAt,
    this.lastPlayedAt,
    this.playCount = 0,
  });

  final TrackId id;
  final String title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? genre;
  final int? year;
  final int? trackNumber;
  final int? trackTotal;
  final int? discNumber;
  final int? discTotal;
  final Duration? duration;
  final int? sampleRate;
  final int? channels;

  /// 每秒比特数。
  final int? bitrate;

  /// 播放地址：本地文件 URI，或远端曲目的定位信息。
  final Uri? location;

  /// 封面缓存文件路径。
  final String? coverPath;
  final int? sizeBytes;
  final DateTime? modifiedAt;
  final DateTime? addedAt;
  final DateTime? lastPlayedAt;
  final int playCount;

  /// 标题为空时退回到文件名（去掉扩展名）。
  String get displayTitle {
    if (title.trim().isNotEmpty) return title;
    final name =
        location?.pathSegments.lastOrNull ??
        id.value.split('/').lastOrNull ??
        id.value;
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  String get displayArtist {
    final value = artist;
    if (value == null || value.trim().isEmpty) return '未知艺术家';
    return value;
  }

  bool get isLocal => id.kind == SourceKind.local;

  Track copyWith({
    String? title,
    String? artist,
    String? album,
    String? albumArtist,
    String? genre,
    int? year,
    int? trackNumber,
    int? trackTotal,
    int? discNumber,
    int? discTotal,
    Duration? duration,
    int? sampleRate,
    int? channels,
    int? bitrate,
    Uri? location,
    String? coverPath,
    int? sizeBytes,
    DateTime? modifiedAt,
    DateTime? addedAt,
    DateTime? lastPlayedAt,
    int? playCount,
  }) {
    return Track(
      id: id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      albumArtist: albumArtist ?? this.albumArtist,
      genre: genre ?? this.genre,
      year: year ?? this.year,
      trackNumber: trackNumber ?? this.trackNumber,
      trackTotal: trackTotal ?? this.trackTotal,
      discNumber: discNumber ?? this.discNumber,
      discTotal: discTotal ?? this.discTotal,
      duration: duration ?? this.duration,
      sampleRate: sampleRate ?? this.sampleRate,
      channels: channels ?? this.channels,
      bitrate: bitrate ?? this.bitrate,
      location: location ?? this.location,
      coverPath: coverPath ?? this.coverPath,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      modifiedAt: modifiedAt ?? this.modifiedAt,
      addedAt: addedAt ?? this.addedAt,
      lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
      playCount: playCount ?? this.playCount,
    );
  }

  @override
  bool operator ==(Object other) => other is Track && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Track($id, $displayTitle)';
}
