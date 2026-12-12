import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../lyrics/lrc.dart';

/// QQ 音乐接口：搜索、播放地址、歌词。
///
/// 和网易云不同，QQ 的接口不需要加密——GET 请求带 query，复杂参数以 JSON 字符串放进 `data`。
/// 走 `c.y.qq.com`（搜索）与 `u.y.qq.com`（播放地址、歌词）。
/// 登录态靠 cookie 里的 `uin` 与 `qqmusic_key`；游客 `uin` 为 0，很多歌拿不到地址。
class QqMusicApi {
  QqMusicApi({http.Client? client, this.cookie = ''})
    : _client = client ?? http.Client();

  static const cHost = 'https://c.y.qq.com';
  static const uHost = 'https://u.y.qq.com';
  static const userAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';
  static const referer = 'https://y.qq.com/';

  final http.Client _client;

  /// 登录态 cookie（`uin=...; qqmusic_key=...`）；游客为空。
  final String cookie;

  void close() => _client.close();

  int get _uin {
    final match = RegExp(r'(?:^|;\s*)uin=(\d+)').firstMatch(cookie);
    return int.tryParse(match?.group(1) ?? '') ?? 0;
  }

  Future<Object?> _getJson(Uri uri, {Map<String, String>? extra}) async {
    final response = await _client.get(
      uri,
      headers: {
        'User-Agent': userAgent,
        'Referer': referer,
        if (cookie.isNotEmpty) 'Cookie': cookie,
        ...?extra,
      },
    );
    if (response.statusCode != 200) {
      throw QqMusicException('QQ 音乐返回了 HTTP ${response.statusCode}');
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const QqMusicException('QQ 音乐返回了看不懂的内容');
    }
  }

  /// 搜索单曲。
  Future<List<QqSong>> search(String keywords, {int limit = 30}) async {
    final uri = Uri.parse('$cHost/soso/fcgi-bin/client_search_cp').replace(
      queryParameters: {
        'cr': '1',
        't': '0',
        'flag_qc': '0',
        'g_tk': '5381',
        'loginUin': '0',
        'hostUin': '0',
        'format': 'json',
        'inCharset': 'utf8',
        'outCharset': 'utf-8',
        'notice': '0',
        'platform': 'yqq.json',
        'needNewCode': '0',
        'w': keywords,
        'n': limit.toString(),
        'p': '1',
        'remoteplace': 'txt.yqq.song',
      },
    );
    final data = await _getJson(uri);
    if (data is! Map<String, Object?>) return const [];
    final song = data['data'] is Map<String, Object?>
        ? (data['data'] as Map<String, Object?>)['song']
        : null;
    if (song is! Map<String, Object?>) return const [];
    final list = song['list'];
    if (list is! List<Object?>) return const [];
    return [
      for (final item in list)
        if (item is Map<String, Object?>) QqSong.fromJson(item),
    ];
  }

  /// 播放地址；没版权或游客受限时返回空。[quality] 是码率：128、320、flac。
  Future<Uri?> songUrl(String songmid, {String quality = '320'}) async {
    const prefix = {'128': 'M500', '320': 'M800', 'flac': 'F000'};
    final ext = quality == 'flac' ? '.flac' : '.mp3';
    final file = '${prefix[quality] ?? 'M800'}$songmid$ext';
    final data = {
      'req_0': {
        'module': 'vkey.GetVkeyServer',
        'method': 'CgiGetVkey',
        'param': {
          'filename': [file],
          'guid': '1429839143',
          'songmid': [songmid],
          'songtype': [0],
          'uin': _uin.toString(),
          'loginflag': 1,
          'platform': '20',
        },
      },
      'loginUin': _uin.toString(),
      'comm': {'uin': _uin.toString(), 'format': 'json', 'ct': 24, 'cv': 0},
    };
    final uri = Uri.parse(
      '$uHost/cgi-bin/musicu.fcg',
    ).replace(queryParameters: {'format': 'json', 'data': jsonEncode(data)});
    final response = await _getJson(uri);
    if (response is! Map<String, Object?>) return null;
    final req0 = response['req_0'];
    if (req0 is! Map<String, Object?>) return null;
    final payload = req0['data'];
    if (payload is! Map<String, Object?>) return null;
    final sip = payload['sip'];
    final midurlinfo = payload['midurlinfo'];
    if (sip is! List<Object?> || sip.isEmpty) return null;
    if (midurlinfo is! List<Object?> || midurlinfo.isEmpty) return null;
    final entry = midurlinfo.first;
    if (entry is! Map<String, Object?>) return null;
    final purl = entry['purl'];
    if (purl is! String || purl.isEmpty) return null;
    final domain = sip.whereType<String>().firstWhere(
      (s) => s.startsWith('https://'),
      orElse: () => sip.first as String,
    );
    // sip 是主机（没有结尾斜杠），purl 是路径；中间补斜杠，不然会被当成主机名的一部分。
    final base = domain.endsWith('/') ? domain : '$domain/';
    return Uri.parse('$base$purl');
  }

  /// 歌词：QQ 返回的是 LRC 原文（Base64 或明文，看接口版本）。
  Future<Lyrics> lyric(String songmid) async {
    final uri = Uri.parse('$cHost/lyric/fcgi-bin/fcg_query_lyric_new.fcg')
        .replace(
          queryParameters: {
            'songmid': songmid,
            'format': 'json',
            'nobase64': '1',
            'g_tk': '5381',
            'inCharset': 'utf8',
            'outCharset': 'utf-8',
          },
        );
    final data = await _getJson(uri);
    if (data is! Map<String, Object?>) return const Lyrics.none();
    final lyric = data['lyric'];
    if (lyric is String && lyric.trim().isNotEmpty) {
      final lyrics = parseLrc(lyric);
      if (lyrics.hasLines) return lyrics;
    }
    if (data['islyric'] == 0 || data['retcode'] == -1) {
      return const Lyrics.instrumental();
    }
    return const Lyrics.none();
  }
}

/// QQ 音乐的一首歌，字段按它的接口原样；翻成 [Track] 由适配器做。
class QqSong {
  const QqSong({
    required this.songmid,
    required this.name,
    required this.singers,
    required this.album,
    required this.albumCover,
    required this.duration,
  });

  factory QqSong.fromJson(Map<String, Object?> json) {
    final singer = json['singer'];
    final album = json['albummid'] is String
        ? {
            'mid': json['albummid'],
            'name': json['albumname'],
            'pic': json['albumminortype'] ?? json['pic'],
          }
        : null;
    return QqSong(
      songmid: json['songmid'] as String? ?? '',
      name: json['songname'] as String? ?? json['title'] as String? ?? '',
      singers: [
        if (singer is List<Object?>)
          for (final s in singer)
            if (s is Map<String, Object?>) s['name'] as String? ?? '',
      ],
      album: album?['name'] as String? ?? '',
      albumCover: _coverFor(album?['mid'] as String?),
      duration: Duration(seconds: (json['interval'] as num?)?.toInt() ?? 0),
    );
  }

  /// QQ 的封面按专辑 mid 拼；没有 mid 时为空。
  static String? _coverFor(String? albummid) {
    if (albummid == null || albummid.isEmpty) return null;
    return 'https://y.qq.com/music/photo_new/T002R300x300M000$albummid.jpg';
  }

  final String songmid;
  final String name;
  final List<String> singers;
  final String album;
  final String? albumCover;
  final Duration duration;

  String get singer => singers.isEmpty ? '' : singers.join(' / ');
}

class QqMusicException implements Exception {
  const QqMusicException(this.message);

  final String message;

  @override
  String toString() => message;
}
