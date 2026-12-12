import 'dart:convert';

import 'package:http/http.dart' as http;

import 'lrc.dart';

/// LRCLIB 的客户端：免费、不需要密钥的歌词库，按艺术家、标题和时长查。
///
/// 一次查不到就当没有，不重试：歌词是锦上添花，卡住播放才是问题。
/// 服务端偶尔会返回不带时间的纯歌词，那种也接住，只是没法随播放滚动。
class LrcLibApi {
  LrcLibApi({http.Client? client, Uri? baseUri})
    : _client = client ?? http.Client(),
      _base = baseUri ?? defaultBase;

  static final Uri defaultBase = Uri(
    scheme: 'https',
    host: 'lrclib.net',
    path: '/api/',
  );

  final http.Client _client;
  final Uri _base;

  void close() => _client.close();

  /// 按曲目找歌词。[duration] 给了就一起传，服务端用它排除同名不同版本的歌。
  Future<Lyrics> find({
    required String artist,
    required String title,
    Duration? duration,
  }) async {
    final query = <String, String>{
      'artist_name': artist,
      'track_name': title,
      if (duration != null) 'duration': duration.inSeconds.toString(),
    };
    final uri = _base.replace(
      path: '${_base.path}get',
      queryParameters: query,
    );
    final http.Response response;
    try {
      response = await _client.get(
        uri,
        headers: const {'Accept': 'application/json'},
      );
    } on http.ClientException {
      return const Lyrics.none();
    }
    // 404 是「没有这首歌」，不是错误。
    if (response.statusCode == 404) {
      return const Lyrics.none();
    }
    if (response.statusCode != 200) {
      return const Lyrics.none();
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return const Lyrics.none();
    }
    if (decoded is! Map<String, Object?>) {
      return const Lyrics.none();
    }
    final synced = decoded['syncedLyrics'];
    if (synced is String && synced.trim().isNotEmpty) {
      final lyrics = parseLrc(synced);
      if (lyrics.hasLines) return lyrics;
    }
    final plain = decoded['plainLyrics'];
    if (plain is String && plain.trim().isNotEmpty) {
      return Lyrics(
        lines: [
          for (final line in plain.split('\n'))
            if (line.trim().isNotEmpty)
              LyricLine(at: Duration.zero, text: line.trim()),
        ],
      );
    }
    // 有 instrumental 标记或什么都没给：按纯音乐处理，界面显示「纯音乐」而不是空白。
    if (decoded['instrumental'] == true) {
      return const Lyrics.instrumental();
    }
    return const Lyrics.none();
  }
}
