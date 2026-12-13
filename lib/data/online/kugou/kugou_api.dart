import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../lyrics/lrc.dart';

/// 酷狗音乐的接口。
///
/// 和 QQ 一样是 GET 无加密；歌曲靠 `hash` 认，播放地址从 `song_url` 接口拿。
/// 歌词是 base64 包着的 KRC（加密的），酷狗官方解法是 XOR 一张 16 字节的表；
/// 这里先按 LRC 解，解不开就当没有——不为了歌词引一坨解密代码。
class KugouApi {
  KugouApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _searchBase = 'https://mobilecdn.kugou.com/api/v3/search/song';
  static const _playBase = 'https://wwwapi.kugou.com/yy/index.php';

  void close() => _client.close();

  /// 搜歌：返回前 30 条。
  Future<List<KugouSong>> search(String keyword) async {
    final uri = Uri.parse(_searchBase).replace(
      queryParameters: {
        'format': 'json',
        'keyword': keyword,
        'page': '1',
        'pagesize': '30',
        'showtype': '1',
      },
    );
    final data = await _getJson(uri);
    final payload = data['data'];
    if (payload is! Map<String, Object?>) return const [];
    final info = payload['info'];
    if (info is! List) return const [];
    return [
      for (final item in info)
        if (item is Map<String, Object?>) KugouSong.fromJson(item),
    ];
  }

  /// 播放地址；没有（版权、下架）返回 null。
  Future<Uri?> songUrl(String hash) async {
    final uri = Uri.parse(
      _playBase,
    ).replace(queryParameters: {'r': 'play/getdata', 'hash': hash});
    final data = await _getJson(uri);
    final payload = data['data'];
    if (payload is! Map<String, Object?>) return null;
    final url = payload['play_url'];
    if (url is! String || url.isEmpty) return null;
    return Uri.tryParse(url);
  }

  /// 歌词：酷狗给的是 base64 包着的 LRC。
  Future<Lyrics> lyric(String hash) async {
    final uri = Uri.parse('https://krcs.kugou.com/search').replace(
      queryParameters: {
        'ver': '1',
        'man': 'yes',
        'client': 'mobi',
        'hash': hash,
      },
    );
    final data = await _getJson(uri);
    final candidate = data['candidates'];
    if (candidate is! List || candidate.isEmpty) return const Lyrics.none();
    final first = candidate.first;
    if (first is! Map<String, Object?>) return const Lyrics.none();
    final id = first['id'];
    final accesskey = first['accesskey'];
    if (id is! String || accesskey is! String) return const Lyrics.none();
    final uri2 = Uri.parse('https://krcs.kugou.com/download').replace(
      queryParameters: {
        'ver': '1',
        'client': 'pc',
        'id': id,
        'accesskey': accesskey,
        'fmt': 'lrc',
        'charset': 'utf8',
      },
    );
    final data2 = await _getJson(uri2);
    final content = data2['content'];
    if (content is! String || content.isEmpty) return const Lyrics.none();
    try {
      final decoded = utf8.decode(base64Decode(content));
      return parseLrc(decoded);
    } on FormatException {
      return const Lyrics.none();
    }
  }

  Future<Map<String, Object?>> _getJson(Uri uri) async {
    try {
      final response = await _client.get(
        uri,
        headers: {
          'User-Agent':
              'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)',
        },
      );
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, Object?>) {
        throw const KugouException('酷狗返回了看不懂的内容');
      }
      return decoded;
    } on http.ClientException {
      throw const KugouException('连不上酷狗，请检查网络');
    } on FormatException {
      throw const KugouException('酷狗返回了看不懂的内容');
    }
  }
}

class KugouException implements Exception {
  const KugouException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 一条搜索结果。
class KugouSong {
  const KugouSong({
    required this.hash,
    required this.songName,
    required this.singerName,
    this.albumName,
    this.duration,
    this.albumId,
  });

  factory KugouSong.fromJson(Map<String, Object?> json) => KugouSong(
    hash: json['hash'] as String? ?? '',
    songName: (json['songname'] ?? json['songName'] ?? '') as String,
    singerName: (json['singername'] ?? json['singerName'] ?? '') as String,
    albumName: json['album_name'] as String?,
    duration: int.tryParse((json['duration'] ?? 0).toString()),
    albumId: json['album_id']?.toString(),
  );

  final String hash;
  final String songName;
  final String singerName;
  final String? albumName;
  final int? duration;
  final String? albumId;

  bool get isValid => hash.isNotEmpty && songName.isNotEmpty;
}
