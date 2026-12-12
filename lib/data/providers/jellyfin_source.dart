import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:http/http.dart' as http;

import '../../audio/audio_backend.dart';
import '../../domain/library_models.dart';
import '../../domain/music_source.dart';
import '../../domain/track.dart';

/// 连接 Jellyfin 用的凭据。[deviceId] 是这台设备稳定的标识，服务器用它区分设备。
class JellyfinCredentials {
  const JellyfinCredentials({
    required this.address,
    required this.username,
    required this.password,
    required this.deviceId,
  });

  final Uri address;
  final String username;

  /// 运行时从系统钥匙串读出。不写进日志、异常或 [toString]。
  final String password;
  final String deviceId;

  @override
  String toString() => 'JellyfinCredentials($address, $username, $deviceId)';
}

/// 登录后拿到的会话。令牌只在内存里用，不写进日志。
class JellyfinSession {
  const JellyfinSession({
    required this.userId,
    required this.token,
    this.serverId,
  });

  final String userId;
  final String token;
  final String? serverId;

  @override
  String toString() => 'JellyfinSession($userId)';
}

/// Jellyfin 服务器的来源。端点与字段按官方 OpenAPI（12.4.0）核对过，见 docs/notes/server-apis.md。
class JellyfinSource implements MusicSource {
  JellyfinSource({
    required this.id,
    required this.credentials,
    required this.session,
    http.Client? client,
    this.clientName = 'Muse',
    this.deviceName = 'Muse',
    this.appVersion = '0.3.0',
  }) : _client = client ?? http.Client();

  @override
  final String id;

  final JellyfinCredentials credentials;
  final JellyfinSession session;
  final String clientName;
  final String deviceName;
  final String appVersion;
  final http.Client _client;

  /// 一刻是 100 纳秒。
  static const ticksPerMicrosecond = 10;

  @override
  SourceKind get kind => SourceKind.jellyfin;

  void close() => _client.close();

  static Uri baseOf(Uri address) {
    final path = address.path.replaceAll(RegExp(r'/+$'), '');
    return Uri(
      scheme: address.scheme.isEmpty ? 'https' : address.scheme,
      host: address.host,
      port: address.hasPort ? address.port : null,
      path: path,
    );
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = baseOf(credentials.address);
    return base.replace(path: '${base.path}$path', queryParameters: query);
  }

  Map<String, String> get _authHeaders => {
    'Accept': 'application/json',
    'Authorization':
        'MediaBrowser Token="${session.token}", Client="$clientName", Device="$deviceName", '
        'DeviceId="${credentials.deviceId}", Version="$appVersion"',
  };

  /// 读取公共信息，不需要登录。
  static Future<ServerAccount> publicInfo(
    Uri address, {
    http.Client? client,
  }) async {
    final owned = client == null;
    final transport = _clientOf(client);
    try {
      final base = baseOf(address);
      return await _unwrap(
        transport,
        base.replace(path: '${base.path}/System/Info/Public'),
        null,
        (body) {
          final productName = _text(body['ProductName']);
          final isJellyfin =
              productName == null ||
              productName.toLowerCase().contains('jellyfin');
          if (!isJellyfin) {
            throw MusicSourceException('这是一台 $productName，不是 Jellyfin');
          }
          return ServerAccount(
            username: '',
            serverName: _text(body['ServerName']),
            serverVersion: _text(body['Version']),
            software: productName ?? 'jellyfin',
          );
        },
      );
    } finally {
      if (owned) {
        transport.close();
      }
    }
  }

  /// 用用户名和密码换会话。失败时给出看得懂的原因，不带任何凭据。
  static Future<JellyfinSession> login(
    JellyfinCredentials credentials, {
    http.Client? client,
    String clientName = 'Muse',
    String deviceName = 'Muse',
    String appVersion = '0.3.0',
  }) async {
    final owned = client == null;
    final transport = _clientOf(client);
    final base = baseOf(credentials.address);
    try {
      final response = await transport.post(
        base.replace(path: '${base.path}/Users/AuthenticateByName'),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'Authorization':
              'MediaBrowser Client="$clientName", Device="$deviceName", '
              'DeviceId="${credentials.deviceId}", Version="$appVersion"',
        },
        // 请求体只走加密连接，不落盘、不记日志。
        body: jsonEncode({
          'Username': credentials.username,
          'Pw': credentials.password,
        }),
      );
      final body = await _decode(response);
      if (response.statusCode == 401) {
        throw const MusicSourceException('用户名或密码不对', code: 401);
      }
      _ensureSuccess(response, body);
      final token = _text(_map(body)['AccessToken']);
      final userId = _text(_map(_map(body)['User'])['Id']);
      if (token == null || userId == null) {
        throw const MusicSourceException('服务器没有返回登录结果');
      }
      return JellyfinSession(
        userId: userId,
        token: token,
        serverId: _text(_map(body)['ServerId']),
      );
    } on http.ClientException {
      throw const MusicSourceException('连不上服务器，请检查地址和网络');
    } finally {
      if (owned) {
        transport.close();
      }
    }
  }

  @override
  Future<ServerAccount> ping() async {
    // 令牌还有效，才算连得上。
    final user = _map(await _get('/Users/${session.userId}', null));
    return ServerAccount(
      username: _text(user['Name']) ?? '',
      userId: session.userId,
      software: 'jellyfin',
    );
  }

  String? _musicLibraryId;

  /// 用户里第一个音乐库的标识；找不到就用空，让查询扫全部资料库。
  Future<String?> _musicLibrary() async {
    final cached = _musicLibraryId;
    if (cached != null) {
      return cached;
    }
    // Items 是数组；先取外层对象再取数组，顺序不能反。
    final views = _list(
      _map(await _get('/UserViews', {'userId': session.userId}))['Items'],
    );
    for (final raw in views) {
      final view = _map(raw);
      if (view['CollectionType'] == 'music') {
        final id = _text(view['Id']);
        if (id != null) {
          _musicLibraryId = id;
          return id;
        }
      }
    }
    return null;
  }

  /// 返回原始的 JSON：多数端点返回对象，会话这类端点返回数组。
  Future<Object?> _get(String path, Map<String, String>? query) async {
    try {
      final response = await _client.get(
        _uri(path, query),
        headers: _authHeaders,
      );
      final body = await _decode(response);
      _ensureSuccess(response, body);
      return body;
    } on http.ClientException {
      throw const MusicSourceException('连不上服务器，请检查地址和网络');
    }
  }

  /// 发一个不返回内容的写请求。
  Future<void> _send(
    String method,
    String path,
    Map<String, String> query, {
    Object? body,
  }) async {
    try {
      final request = http.Request(method, _uri(path, query));
      request.headers.addAll(_authHeaders);
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(body);
      }
      final response = await _client
          .send(request)
          .then(http.Response.fromStream);
      final decoded = await _decode(response);
      _ensureSuccess(response, decoded);
    } on http.ClientException {
      throw const MusicSourceException('连不上服务器，请检查地址和网络');
    }
  }

  Future<List<Map<String, Object?>>> _items(
    String path,
    Map<String, String> query, {
    bool inMusicLibrary = true,
  }) async {
    final library = inMusicLibrary ? await _musicLibrary() : null;
    final merged = {'parentId': ?library, 'userId': session.userId, ...query};
    return [
      for (final raw in _list(_map(await _get(path, merged))['Items']))
        _map(raw),
    ];
  }

  @override
  Future<List<Album>> recentAlbums({int limit = 30}) =>
      albums(page: 0, pageSize: limit);

  @override
  Future<List<Album>> albums({int page = 0, int pageSize = 50}) async {
    final items = await _items('/Items', {
      'includeItemTypes': 'MusicAlbum',
      'recursive': 'true',
      'sortBy': 'DateCreated',
      'sortOrder': 'Descending',
      'startIndex': '${page * pageSize}',
      'limit': '$pageSize',
    });
    return [for (final item in items) ?_album(item)];
  }

  @override
  Future<List<Artist>> artists() async {
    final items = await _items('/Artists', {
      'recursive': 'true',
      'limit': '500',
    });
    return [for (final item in items) ?_artist(item)];
  }

  @override
  Future<List<Album>> artistAlbums(String artistId) async {
    final items = await _items('/Items', {
      'includeItemTypes': 'MusicAlbum',
      'recursive': 'true',
      'albumArtistIds': artistId,
    });
    return [for (final item in items) ?_album(item)];
  }

  @override
  Future<Album> album(String albumId) async {
    final raw = _map(await _get('/Items/$albumId', {'userId': session.userId}));
    final album = _album(raw);
    if (album == null) {
      throw const MusicSourceException('服务器上找不到这张专辑');
    }
    final songs = await _items('/Items', {
      'parentId': albumId,
      'sortBy': 'ParentIndexNumber,IndexNumber',
      'includeItemTypes': 'Audio',
    }, inMusicLibrary: false);
    return album.withTracks([for (final song in songs) ?_track(song, this.id)]);
  }

  @override
  Future<SearchResults> search(String query) async {
    final text = query.trim();
    if (text.isEmpty) {
      return const SearchResults();
    }
    final items = await _items('/Items', {
      'searchTerm': text,
      'recursive': 'true',
      'includeItemTypes': 'MusicAlbum,MusicArtist,Audio',
      'limit': '60',
    });
    return SearchResults(
      albums: [
        for (final item in items)
          if (item['Type'] == 'MusicAlbum') ?_album(item),
      ],
      artists: [
        for (final item in items)
          if (item['Type'] == 'MusicArtist') ?_artist(item),
      ],
      tracks: [
        for (final item in items)
          if (item['Type'] == 'Audio') ?_track(item, this.id),
      ],
    );
  }

  @override
  Future<List<Playlist>> playlists() async {
    final items = await _items('/Items', {
      'includeItemTypes': 'Playlist',
      'recursive': 'true',
    }, inMusicLibrary: false);
    return [for (final item in items) ?_playlist(item)];
  }

  @override
  Future<Playlist> playlist(String playlistId) async {
    final raw = _map(
      await _get('/Items/$playlistId', {'userId': session.userId}),
    );
    final playlist = _playlist(raw);
    if (playlist == null) {
      throw const MusicSourceException('服务器上找不到这份歌单');
    }
    final entries = _map(
      await _get('/Playlists/$playlistId/Items', {'userId': session.userId}),
    );
    final tracks = [
      for (final entry in _list(entries['Items']))
        ?_track(_map(entry), this.id),
    ];
    return playlist.withTracks(tracks);
  }

  @override
  Future<String> createPlaylist(String name, List<Track> items) async {
    // 没有曲目就不带 ids 这个参数。
    final ids = items.isEmpty
        ? null
        : [for (final track in items) track.id.remoteId].join(',');
    final body = _map(
      await _json('/Playlists', 'POST', {
        'userId': session.userId,
        'name': name,
        'ids': ?ids,
      }),
    );
    final id = _text(body['Id']);
    if (id == null) {
      throw const MusicSourceException('歌单建好了，但服务器没有返回它的标识');
    }
    return id;
  }

  @override
  Future<void> addToPlaylist(String playlistId, List<Track> items) async {
    if (items.isEmpty) {
      return;
    }
    await _send('POST', '/Playlists/$playlistId/Items', {
      'userId': session.userId,
      'ids': [for (final track in items) track.id.remoteId].join(','),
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
    // 服务器只认歌单条目的标识，先按位置把它查出来。
    final entries = _list(
      _map(
        await _get('/Playlists/$playlistId/Items', {'userId': session.userId}),
      )['Items'],
    );
    final entryIds = <String>[];
    for (final position in positions) {
      if (position < 0 || position >= entries.length) {
        continue;
      }
      final entryId = _text(_map(entries[position])['PlaylistItemId']);
      if (entryId != null) {
        entryIds.add(entryId);
      }
    }
    if (entryIds.isEmpty) {
      return;
    }
    await _send('DELETE', '/Playlists/$playlistId/Items', {
      'entryIds': entryIds.join(','),
    });
  }

  @override
  Playable resolvePlayable(Track track) {
    return Playable(
      track: track,
      // 原文件直出，不转码；令牌放在请求头里，不进地址。
      uri: _uri('/Videos/${track.id.remoteId}/stream', {
        'static': 'true',
        'userId': session.userId,
        'deviceId': credentials.deviceId,
      }),
      headers: _authHeaders,
    );
  }

  @override
  Uri? coverUri(String? coverId, {int size = 600}) {
    final id = coverId;
    if (id == null || id.isEmpty) {
      return null;
    }
    return _uri('/Items/$id/Images/Primary', {
      'fillWidth': '$size',
      'quality': '90',
    });
  }

  /// 续播：只记下当前曲目和进度，服务器上没有「整个队列」这个概念。
  @override
  Future<void> savePlayQueue(
    List<Track> queue,
    int current,
    Duration position,
  ) async {
    if (queue.isEmpty) {
      return;
    }
    final track = queue[current.clamp(0, queue.length - 1)];
    await _send(
      'POST',
      '/UserItems/${track.id.remoteId}/UserData',
      {'userId': session.userId},
      body: {
        'PlaybackPositionTicks': position.inMicroseconds * ticksPerMicrosecond,
      },
    );
  }

  /// 其它设备最近五分钟在播的曲目；没有就返回空。
  @override
  Future<RemotePlayQueue?> getPlayQueue() async {
    // 会话接口返回的是数组。
    final sessions = _list(
      await _get('/Sessions', {
        'controllableByUserId': session.userId,
        'activeWithinSeconds': '300',
      }),
    );
    for (final raw in sessions) {
      final sessionJson = _map(raw);
      final nowPlaying = _map(sessionJson['NowPlayingItem']);
      final track = _track(nowPlaying, this.id);
      if (track == null) {
        continue;
      }
      final positionTicks = _toInt(
        _map(sessionJson['PlayState'])['PositionTicks'],
      );
      return RemotePlayQueue(
        entries: [track],
        current: track.id.remoteId,
        position: Duration(
          microseconds: (positionTicks ?? 0) ~/ ticksPerMicrosecond,
        ),
        username: _text(sessionJson['UserName']),
      );
    }
    return null;
  }

  /// 发一个会返回 JSON 的写请求。
  Future<Object?> _json(
    String path,
    String method,
    Map<String, String> query,
  ) async {
    try {
      final request = http.Request(method, _uri(path, query));
      request.headers.addAll(_authHeaders);
      final response = await _client
          .send(request)
          .then(http.Response.fromStream);
      final decoded = await _decode(response);
      _ensureSuccess(response, decoded);
      return decoded;
    } on http.ClientException {
      throw const MusicSourceException('连不上服务器，请检查地址和网络');
    }
  }

  static http.Client _clientOf(http.Client? client) => client ?? http.Client();

  static Future<Object?> _decode(http.Response response) async {
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (text.trim().isEmpty) {
      return null;
    }
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  static void _ensureSuccess(http.Response response, Object? decoded) {
    final status = response.statusCode;
    if (status >= 200 && status < 300) {
      return;
    }
    final problem = _map(decoded);
    final detail =
        _text(problem['detail']) ??
        _text(problem['title']) ??
        _text(problem['message']);
    switch (status) {
      case 401:
        throw const MusicSourceException('登录已过期，请重新登录', code: 401);
      case 403:
        throw MusicSourceException('这个账号没有权限做这件事', code: 403);
      case 404:
        throw MusicSourceException('服务器上找不到这样东西', code: 404);
      default:
        throw MusicSourceException(
          detail ?? '服务器返回了 HTTP $status',
          code: status,
        );
    }
  }

  /// 把 JSON 响应交给 [parse]，出错时统一翻译。
  static Future<T> _unwrap<T>(
    http.Client client,
    Uri uri,
    Map<String, String>? headers,
    T Function(Map<String, Object?> body) parse,
  ) async {
    final http.Response response;
    try {
      response = await client.get(
        uri,
        headers: headers ?? {'Accept': 'application/json'},
      );
    } on http.ClientException {
      throw const MusicSourceException('连不上服务器，请检查地址和网络');
    }
    final decoded = await _decode(response);
    _ensureSuccess(response, decoded);
    return parse(_map(decoded));
  }
}

List<Object?> _list(Object? value) {
  if (value == null) {
    return const [];
  }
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

DateTime? _toDate(Object? value) => DateTime.tryParse(_text(value) ?? '');

/// 刻换成时长；一刻 100 纳秒，丢掉不足一微秒的零头。
Duration? _ticksToDuration(Object? value) {
  final ticks = _toInt(value);
  return ticks == null
      ? null
      : Duration(microseconds: ticks ~/ JellyfinSource.ticksPerMicrosecond);
}

String? _names(Object? value) {
  if (value is! List<Object?>) {
    return _text(value);
  }
  final names = [
    for (final item in value) _text(_map(item)['Name']) ?? _text(item),
  ].whereType<String>().where((name) => name.isNotEmpty).toList();
  return names.isEmpty ? null : names.join('、');
}

Track? _track(Object? value, String sourceId) {
  final raw = _map(value);
  final remoteId = _text(raw['Id']);
  if (remoteId == null) {
    return null;
  }
  final media = _map(_list(raw['MediaSources']).firstOrNull);
  final userData = _map(raw['UserData']);
  final bitrate = _toInt(media['Bitrate']);
  return Track(
    id: TrackId.remote(
      kind: SourceKind.jellyfin,
      sourceId: sourceId,
      remoteId: remoteId,
    ),
    title: _text(raw['Name']) ?? '',
    artist: _names(raw['Artists']) ?? _text(raw['AlbumArtist']),
    albumArtist: _text(raw['AlbumArtist']) ?? _names(raw['AlbumArtists']),
    album: _text(raw['Album']),
    genre: _names(raw['Genres']),
    year: _toInt(raw['ProductionYear']),
    trackNumber: _toInt(raw['IndexNumber']),
    discNumber: _toInt(raw['ParentIndexNumber']),
    duration: _ticksToDuration(raw['RunTimeTicks']),
    // 服务器给的是比特每秒。
    bitrate: bitrate == null ? null : bitrate ~/ 1000,
    sizeBytes: _toInt(media['Size']),
    // 歌曲自己的封面引用指向它的专辑。
    coverPath: _text(raw['AlbumId']) ?? remoteId,
    addedAt: _toDate(raw['DateCreated']),
    lastPlayedAt: _toDate(userData['LastPlayedDate']),
    playCount: _toInt(userData['PlayCount']) ?? 0,
  );
}

Album? _album(Object? value) {
  final raw = _map(value);
  final id = _text(raw['Id']);
  if (id == null) {
    return null;
  }
  return Album(
    id: id,
    name: _text(raw['Name']) ?? '',
    artist:
        _text(raw['AlbumArtist']) ??
        _names(raw['AlbumArtists']) ??
        _names(raw['Artists']),
    artistId: _text(_map(_list(raw['ArtistItems']).firstOrNull)['Id']),
    year: _toInt(raw['ProductionYear']),
    trackCount: _toInt(raw['ChildCount']) ?? _toInt(raw['SongCount']),
    coverId: id,
    kind: SourceKind.jellyfin,
    addedAt: _toDate(raw['DateCreated']),
    genre: _names(raw['Genres']),
  );
}

Artist? _artist(Object? value) {
  final raw = _map(value);
  final id = _text(raw['Id']);
  final name = _text(raw['Name']);
  if (id == null || name == null) {
    return null;
  }
  return Artist(id: id, name: name);
}

Playlist? _playlist(Object? value) {
  final raw = _map(value);
  final id = _text(raw['Id']);
  if (id == null) {
    return null;
  }
  return Playlist(
    id: id,
    name: _text(raw['Name']) ?? '',
    trackCount: _toInt(raw['ChildCount']),
    created: _toDate(raw['DateCreated']),
  );
}
