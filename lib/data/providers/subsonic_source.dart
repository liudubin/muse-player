import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../../audio/audio_backend.dart';
import '../../domain/library_models.dart';
import '../../domain/music_source.dart';
import '../../domain/track.dart';

/// 连接 Subsonic 兼容服务器（Navidrome 等）用的凭据。
class SubsonicCredentials {
  const SubsonicCredentials({
    required this.address,
    required this.username,
    required this.password,
  });

  /// 服务器根地址，可以带子路径（反向代理）。
  final Uri address;
  final String username;

  /// 运行时从系统钥匙串读出。不写进日志、异常或 [toString]。
  final String password;

  @override
  String toString() => 'SubsonicCredentials($address, $username)';
}

/// Subsonic 兼容服务器的来源。接口版本 1.16.1，JSON 形式。
class SubsonicSource implements MusicSource {
  SubsonicSource({
    required this.id,
    required this.credentials,
    http.Client? client,
    this.clientName = 'Muse',
    this.appVersion = '0.3.0',
    Random? random,
  }) : _client = client ?? http.Client(),
       _random = random ?? Random();

  static const apiVersion = '1.16.1';

  @override
  final String id;

  final SubsonicCredentials credentials;
  final String clientName;
  final String appVersion;
  final http.Client _client;
  final Random _random;

  @override
  SourceKind get kind => SourceKind.subsonic;

  void close() => _client.close();

  Uri get _base {
    final address = credentials.address;
    return Uri(
      scheme: address.scheme.isEmpty ? 'https' : address.scheme,
      host: address.host,
      port: address.hasPort ? address.port : null,
      path: address.path.replaceAll(RegExp(r'/+$'), ''),
    );
  }

  String _salt() =>
      List.generate(8, (_) => _random.nextInt(16).toRadixString(16)).join();

  /// 请求里的令牌是「密码加盐」的摘要，密码本身不出现在地址里。
  String _token(String salt) =>
      md5.convert(utf8.encode('${credentials.password}$salt')).toString();

  Uri _uri(String view, Map<String, List<String>> params) {
    final salt = _salt();
    final base = _base;
    final query = <String, List<String>>{
      'u': [credentials.username],
      't': [_token(salt)],
      's': [salt],
      'v': [apiVersion],
      'c': [clientName],
      'f': const ['json'],
      // 空列表的参数不写进地址，免得留下一个没有值的键。
      for (final entry in params.entries)
        if (entry.value.isNotEmpty) entry.key: entry.value,
    };
    // Uri 不认重复的键（一首歌单里有多首歌就是同一个键多个值），查询串自己拼。
    return Uri(
      scheme: base.scheme,
      host: base.host,
      port: base.hasPort ? base.port : null,
      path: '${base.path}/rest/$view',
      query: [
        for (final entry in query.entries)
          for (final value in entry.value)
            '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(value)}',
      ].join('&'),
    );
  }

  Future<Map<String, Object?>> _call(
    String view,
    Map<String, List<String>> params,
  ) async {
    final uri = _uri(view, params);
    final http.Response response;
    try {
      response = await _client.get(
        uri,
        headers: {'Accept': 'application/json'},
      );
    } on http.ClientException {
      throw const MusicSourceException('连不上服务器，请检查地址和网络');
    }
    if (response.statusCode != 200) {
      throw MusicSourceException(
        '服务器返回了 HTTP ${response.statusCode}',
        code: response.statusCode,
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const MusicSourceException('服务器返回的内容看不懂，这可能不是一个 Subsonic 兼容服务');
    }
    final body = _map(_map(decoded)['subsonic-response']);
    if (body['status'] != 'ok') {
      final error = _map(body['error']);
      final code = _toInt(error['code']);
      throw MusicSourceException(
        _messageFor(code, _text(error['message'])),
        code: code,
      );
    }
    return body;
  }

  /// 把服务器的错误码翻成用户看得懂的话；密码绝不出现。
  static String _messageFor(int? code, String? serverMessage) {
    switch (code) {
      case 40:
        return '用户名或密码不对';
      case 41:
        return '服务器不支持这种登录方式';
      case 10:
      case 20:
      case 30:
        return serverMessage ?? '服务器拒绝了这次请求';
      case 50:
        return '这个账号没有权限做这件事';
      case 60:
      case 70:
        return '服务器上找不到这样东西';
      case 0:
        return serverMessage ?? '服务器没有响应';
      default:
        return serverMessage ?? '服务器出了点问题';
    }
  }

  @override
  Future<ServerAccount> ping() async {
    final body = await _call('ping.view', const {});
    return ServerAccount(
      username: credentials.username,
      serverVersion: _text(body['serverVersion']),
      software: _text(body['type']),
    );
  }

  @override
  Future<List<Album>> recentAlbums({int limit = 30}) async {
    final body = await _call('getAlbumList2.view', {
      'type': const ['newest'],
      'size': ['$limit'],
      'offset': const ['0'],
    });
    return [
      for (final raw in _list(_map(body['albumList2'])['album'])) ?_album(raw),
    ];
  }

  @override
  Future<List<Album>> albums({int page = 0, int pageSize = 50}) async {
    final body = await _call('getAlbumList2.view', {
      'type': const ['newest'],
      'size': ['$pageSize'],
      'offset': ['${page * pageSize}'],
    });
    return [
      for (final raw in _list(_map(body['albumList2'])['album'])) ?_album(raw),
    ];
  }

  @override
  Future<List<Artist>> artists() async {
    final body = await _call('getArtists.view', const {});
    final artists = <Artist>[];
    for (final index in _list(_map(body['artists'])['index'])) {
      for (final raw in _list(_map(index)['artist'])) {
        final artist = _artist(raw);
        if (artist != null) {
          artists.add(artist);
        }
      }
    }
    return artists;
  }

  @override
  Future<List<Album>> artistAlbums(String artistId) async {
    final body = await _call('getArtist.view', {
      'id': [artistId],
    });
    return [
      for (final raw in _list(_map(body['artist'])['album'])) ?_album(raw),
    ];
  }

  @override
  Future<Album> album(String id) async {
    final body = await _call('getAlbum.view', {
      'id': [id],
    });
    final raw = _map(body['album']);
    final album = _album(raw);
    if (album == null) {
      throw const MusicSourceException('服务器上找不到这张专辑');
    }
    return album.withTracks([
      for (final song in _list(raw['song'])) ?_track(song, this.id),
    ]);
  }

  @override
  Future<SearchResults> search(String query) async {
    final text = query.trim();
    if (text.isEmpty) {
      return const SearchResults();
    }
    final body = await _call('search3.view', {
      'query': [text],
      'albumCount': const ['30'],
      'artistCount': const ['15'],
      'songCount': const ['60'],
    });
    final result = _map(body['searchResult3']);
    return SearchResults(
      albums: [for (final raw in _list(result['album'])) ?_album(raw)],
      artists: [for (final raw in _list(result['artist'])) ?_artist(raw)],
      tracks: [for (final raw in _list(result['song'])) ?_track(raw, this.id)],
    );
  }

  @override
  Future<List<Playlist>> playlists() async {
    final body = await _call('getPlaylists.view', const {});
    return [
      for (final raw in _list(_map(body['playlists'])['playlist']))
        ?_playlist(raw),
    ];
  }

  @override
  Future<Playlist> playlist(String id) async {
    final body = await _call('getPlaylist.view', {
      'id': [id],
    });
    final raw = _map(body['playlist']);
    final playlist = _playlist(raw);
    if (playlist == null) {
      throw const MusicSourceException('服务器上找不到这份歌单');
    }
    return playlist.withTracks([
      for (final entry in _list(raw['entry'])) ?_track(entry, this.id),
    ]);
  }

  @override
  Future<String> createPlaylist(String name, List<Track> items) async {
    // 这个接口不返回新歌单的标识：记下建之前的列表，建完再找多出来的那一份。
    final before = (await playlists()).map((playlist) => playlist.id).toSet();
    await _call('createPlaylist.view', {
      'name': [name],
      'songId': [for (final track in items) track.id.remoteId],
    });
    final created = (await playlists()).where(
      (playlist) => !before.contains(playlist.id) && playlist.name == name,
    );
    if (created.isEmpty) {
      throw const MusicSourceException('歌单建好了，但没能确认它的标识');
    }
    return created.first.id;
  }

  @override
  Future<void> addToPlaylist(String playlistId, List<Track> items) async {
    if (items.isEmpty) {
      return;
    }
    await _call('updatePlaylist.view', {
      'playlistId': [playlistId],
      'songIdToAdd': [for (final track in items) track.id.remoteId],
    });
  }

  @override
  Future<void> removeFromPlaylist(
    String playlistId,
    List<int> positions,
  ) async {
    if (positions.isEmpty) {
      return;
    }
    await _call('updatePlaylist.view', {
      'playlistId': [playlistId],
      'songIndexToRemove': [for (final position in positions) '$position'],
    });
  }

  @override
  Playable resolvePlayable(Track track) {
    return Playable(
      track: track,
      uri: _uri('stream.view', {
        'id': [track.id.remoteId],
      }),
    );
  }

  @override
  Uri? coverUri(String? coverId, {int size = 600}) {
    final id = coverId;
    if (id == null || id.isEmpty) {
      return null;
    }
    return _uri('getCoverArt.view', {
      'id': [id],
      'size': ['$size'],
    });
  }

  @override
  Future<void> savePlayQueue(
    List<Track> queue,
    int current,
    Duration position,
  ) async {
    if (queue.isEmpty) {
      return;
    }
    final index = current.clamp(0, queue.length - 1);
    await _call('savePlayQueue.view', {
      'id': [for (final track in queue) track.id.remoteId],
      'current': [queue[index].id.remoteId],
      'positionMs': ['${position.inMilliseconds}'],
    });
  }

  @override
  Future<RemotePlayQueue?> getPlayQueue() async {
    final body = await _call('getPlayQueue.view', const {});
    final raw = _map(body['playQueue']);
    final entries = [
      for (final entry in _list(raw['entry'])) ?_track(entry, this.id),
    ];
    if (entries.isEmpty) {
      return null;
    }
    return RemotePlayQueue(
      entries: entries,
      current: _text(raw['current']),
      position: Duration(milliseconds: _toInt(raw['position']) ?? 0),
      changed: _toDate(raw['changed']),
      username: _text(raw['username']),
    );
  }
}

List<Object?> _list(Object? value) {
  if (value == null) {
    return const [];
  }
  // 只有一条时，有些实现把它写成对象而不是数组。
  return value is List<Object?> ? value : [value];
}

Map<String, Object?> _map(Object? value) =>
    value is Map<String, Object?> ? value : const {};

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

int? _toInt(Object? value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  return value is String ? int.tryParse(value.trim()) : null;
}

DateTime? _toDate(Object? value) {
  final text = _text(value);
  if (text == null) {
    return null;
  }
  return DateTime.tryParse(text);
}

Duration? _seconds(Object? value) {
  final seconds = _toInt(value);
  return seconds == null ? null : Duration(seconds: seconds);
}

Track? _track(Object? value, String sourceId) {
  final raw = _map(value);
  final remoteId = _text(raw['id']);
  if (remoteId == null) {
    return null;
  }
  return Track(
    id: TrackId.remote(
      kind: SourceKind.subsonic,
      sourceId: sourceId,
      remoteId: remoteId,
    ),
    title: _text(raw['title']) ?? '',
    artist: _text(raw['artist']),
    album: _text(raw['album']),
    albumArtist: _text(raw['albumArtist']),
    genre: _text(raw['genre']),
    year: _toInt(raw['year']),
    trackNumber: _toInt(raw['track']),
    discNumber: _toInt(raw['discNumber']),
    duration: _seconds(raw['duration']),
    bitrate: _toInt(raw['bitRate']),
    sizeBytes: _toInt(raw['size']),
    coverPath: _text(raw['coverArt']),
    addedAt: _toDate(raw['created']),
    lastPlayedAt: _toDate(raw['played']),
    playCount: _toInt(raw['playCount']) ?? 0,
  );
}

Album? _album(Object? value) {
  final raw = _map(value);
  final id = _text(raw['id']);
  if (id == null) {
    return null;
  }
  return Album(
    id: id,
    name: _text(raw['name']) ?? '',
    artist: _text(raw['artist']),
    artistId: _text(raw['artistId']),
    year: _toInt(raw['year']),
    trackCount: _toInt(raw['songCount']),
    duration: _seconds(raw['duration']),
    coverId: _text(raw['coverArt']),
    kind: SourceKind.subsonic,
    addedAt: _toDate(raw['created']),
    genre: _text(raw['genre']),
  );
}

Artist? _artist(Object? value) {
  final raw = _map(value);
  final id = _text(raw['id']);
  final name = _text(raw['name']);
  if (id == null || name == null) {
    return null;
  }
  return Artist(
    id: id,
    name: name,
    albumCount: _toInt(raw['albumCount']),
    coverId: _text(raw['coverArt']),
  );
}

Playlist? _playlist(Object? value) {
  final raw = _map(value);
  final id = _text(raw['id']);
  if (id == null) {
    return null;
  }
  return Playlist(
    id: id,
    name: _text(raw['name']) ?? '',
    comment: _text(raw['comment']),
    owner: _text(raw['owner']),
    trackCount: _toInt(raw['songCount']),
    duration: _seconds(raw['duration']),
    changed: _toDate(raw['changed']),
    created: _toDate(raw['created']),
    coverId: _text(raw['coverArt']),
    isPublic: raw['public'] is bool ? raw['public'] as bool : null,
  );
}
