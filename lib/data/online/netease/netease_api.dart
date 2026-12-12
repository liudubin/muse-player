import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../lyrics/lrc.dart';
import 'crypto.dart';

/// 网易云音乐接口：搜索、播放地址、歌词。
///
/// 走网页端（weapi）：加密在 [NetEaseCrypto]，这里只管拼请求、解响应、把各家字段翻成
/// 应用自己的模型。cookie 只带设备信息和游客标识，登录态由调用方注入 `MUSIC_U`。
/// 一次请求失败就抛 [NetEaseException]，带一句说得清的原因；不重试。
class NetEaseApi {
  NetEaseApi({
    http.Client? client,
    NetEaseCrypto? crypto,
    this.cookie = '',
    this.deviceId = '',
  }) : _client = client ?? http.Client(),
       _crypto = crypto ?? NetEaseCrypto();

  static const domain = 'https://music.163.com';
  static const userAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

  final http.Client _client;
  final NetEaseCrypto _crypto;

  /// 最近一次响应的 Set-Cookie；登录成功时 MUSIC_U 从这里拿。
  /// `http` 包把多值头合并成一个字符串（逗号分隔），解析时按逗号再拆。
  String? _lastSetCookie;

  /// 登录态 cookie（含 `MUSIC_U`）；游客为空。
  final String cookie;

  /// 设备标识，cookie 里要带；同一个设备一直用同一个值。
  final String deviceId;

  void close() => _client.close();

  Future<Map<String, Object?>> _post(
    String path,
    Map<String, Object?> data,
  ) async {
    final body = _crypto.weapi({...data, 'csrf_token': _csrfToken()});
    final request =
        http.Request(
            'POST',
            Uri.parse(
              '$domain/weapi/${path.replaceFirst(RegExp(r'^/api/'), '')}',
            ),
          )
          ..headers.addAll(_headers())
          ..bodyFields = body;
    final http.Response response;
    try {
      response = await _client.send(request).then(http.Response.fromStream);
    } on http.ClientException {
      throw const NetEaseException('连不上网易云音乐，请检查网络');
    }
    if (response.statusCode != 200) {
      throw NetEaseException('网易云音乐返回了 HTTP ${response.statusCode}');
    }
    _lastSetCookie = response.headers['set-cookie'];
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const NetEaseException('网易云音乐返回了看不懂的内容');
    }
    if (decoded is! Map<String, Object?>) {
      throw const NetEaseException('网易云音乐返回了看不懂的内容');
    }
    final code = decoded['code'];
    if (code is num && code != 200 && !_isLoginPollCode(code)) {
      throw NetEaseException(_messageFor(code.toInt()), code: code.toInt());
    }
    return decoded;
  }

  /// 登录轮询的 800/801/802/803 是状态码不是错误，交给 qrCheck 解释。
  static bool _isLoginPollCode(num code) =>
      code == 800 || code == 801 || code == 802 || code == 803;

  Map<String, String> _headers() {
    final cookies = <String, String>{
      '__remember_me': 'true',
      'ntes_kaola_ad': '1',
      'WEVNSM': '1.0.0',
      'os': 'pc',
      'appver': '3.0.18.203152',
      'osver': 'Microsoft-Windows-10-Professional-build-22631-64bit',
      'channel': 'netease',
      if (deviceId.isNotEmpty) 'deviceId': deviceId,
    };
    for (final pair in cookie.split(';')) {
      final eq = pair.indexOf('=');
      if (eq <= 0) continue;
      final key = pair.substring(0, eq).trim();
      if (key.isEmpty) continue;
      cookies[key] = pair.substring(eq + 1).trim();
    }
    return {
      'Referer': domain,
      'User-Agent': userAgent,
      'Content-Type': 'application/x-www-form-urlencoded',
      'Cookie': cookies.entries.map((e) => '${e.key}=${e.value}').join('; '),
    };
  }

  String _csrfToken() {
    for (final pair in cookie.split(';')) {
      if (pair.trim().startsWith('__csrf=')) {
        return pair.trim().substring('__csrf='.length);
      }
    }
    return '';
  }

  static String _messageFor(int code) {
    switch (code) {
      case 301:
        return '需要登录网易云音乐';
      case 400:
      case 403:
        return '这首歌在当前账号下不能播放';
      case 404:
        return '没有找到这首歌';
      case 502:
      case 503:
        return '网易云音乐暂时不可用';
      default:
        return '网易云音乐返回了 $code';
    }
  }

  /// 搜索单曲。
  Future<List<NetEaseSong>> search(String keywords, {int limit = 30}) async {
    final data = await _post('/api/cloudsearch/pc', {
      's': keywords,
      'type': 1,
      'limit': limit,
      'offset': 0,
      'total': true,
    });
    final result = data['result'];
    if (result is! Map<String, Object?>) return const [];
    final songs = result['songs'];
    if (songs is! List<Object?>) return const [];
    return [
      for (final song in songs)
        if (song is Map<String, Object?>) NetEaseSong.fromJson(song),
    ];
  }

  /// 播放地址；没有版权或需要 VIP 时返回空。
  Future<Uri?> songUrl(int id, {String level = 'exhigh'}) async {
    final data = await _post('/api/song/enhance/player/url/v1', {
      'ids': '[$id]',
      'level': level,
      'encodeType': 'flac',
    });
    final list = data['data'];
    if (list is! List<Object?> || list.isEmpty) return null;
    final entry = list.first;
    if (entry is! Map<String, Object?>) return null;
    final url = entry['url'];
    if (url is! String || url.isEmpty) return null;
    // fee 1 = VIP，4 = 付费专辑，8 = 非会员可听低音质：有地址就放，音质由账号决定。
    return Uri.tryParse(url);
  }

  /// 扫码登录第一步：拿一个 key，二维码内容是 `https://music.163.com/login?codekey=<key>`。
  Future<String> qrKey() async {
    final data = await _post('/api/login/qrcode/unikey', {'type': 3});
    final unikey = data['unikey'];
    if (unikey is! String || unikey.isEmpty) {
      throw const NetEaseException('拿不到登录二维码');
    }
    return unikey;
  }

  /// 扫码登录二维码的地址。
  static Uri qrUrl(String key) => Uri.parse('$domain/login?codekey=$key');

  /// 扫码登录第三步：轮询。成功时返回 cookie（含 `MUSIC_U`），调用方存起来。
  ///
  /// 返回值：`null` 还没扫；空串 扫了但还没确认；非空 成功后的 cookie。
  Future<String?> qrCheck(String key) async {
    final data = await _post('/api/login/qrcode/client/login', {
      'key': key,
      'type': 3,
    });
    final code = data['code'];
    if (code == 800) {
      throw const NetEaseException('二维码已过期，请重新获取');
    }
    if (code == 803) {
      return _cookieFromSetCookie();
    }
    // 801 未扫，802 已扫待确认。
    return code == 802 ? '' : null;
  }

  /// 从 Set-Cookie 里挑出登录态相关的几项，拼成请求能用的 cookie 串。
  String? _cookieFromSetCookie() {
    final set = _lastSetCookie;
    if (set == null || set.isEmpty) return null;
    final kept = <String>[];
    for (final line in set.split(',')) {
      final pair = line.split(';').first;
      final eq = pair.indexOf('=');
      if (eq <= 0) continue;
      final name = pair.substring(0, eq).trim();
      if (name == 'MUSIC_U' || name == '__csrf' || name == '__remember_me') {
        kept.add(pair.trim());
      }
    }
    if (kept.where((c) => c.startsWith('MUSIC_U=')).isEmpty) return null;
    return kept.join('; ');
  }

  /// 歌词：优先逐字（yrc），其次逐行（lrc），都没有就原文。
  Future<Lyrics> lyric(int id) async {
    final data = await _post('/api/song/lyric/v1', {
      'id': id,
      'cp': false,
      'tv': 0,
      'lv': 0,
      'rv': 0,
      'kv': 0,
      'yv': 0,
      'ytv': 0,
      'yrv': 0,
    });
    final lrc = data['lrc'];
    if (lrc is Map<String, Object?> && lrc['lyric'] is String) {
      final lyrics = parseLrc(lrc['lyric'] as String);
      if (lyrics.hasLines) return lyrics;
    }
    if (data['pureMusic'] == true || data['uncollected'] == true) {
      return const Lyrics.instrumental();
    }
    return const Lyrics.none();
  }
}

/// 网易云的一首歌，字段按它的接口原样；翻成 [Track] 由适配器做。
class NetEaseSong {
  const NetEaseSong({
    required this.id,
    required this.name,
    required this.artists,
    required this.album,
    required this.albumCover,
    required this.duration,
  });

  factory NetEaseSong.fromJson(Map<String, Object?> json) {
    final ar = json['ar'] ?? json['artists'];
    final al = json['al'] ?? json['album'];
    return NetEaseSong(
      id: (json['id'] as num).toInt(),
      name: json['name'] as String? ?? '',
      artists: [
        if (ar is List<Object?>)
          for (final a in ar)
            if (a is Map<String, Object?>) a['name'] as String? ?? '',
      ],
      album: al is Map<String, Object?> ? al['name'] as String? ?? '' : '',
      albumCover: al is Map<String, Object?>
          ? al['picUrl'] as String? ?? al['pic_str'] as String?
          : null,
      duration: Duration(milliseconds: (json['dt'] as num?)?.toInt() ?? 0),
    );
  }

  final int id;
  final String name;
  final List<String> artists;
  final String album;
  final String? albumCover;
  final Duration duration;

  String get artist => artists.isEmpty ? '' : artists.join(' / ');
}

/// 网易云接口出错；[code] 是它自己的错误码，0 表示网络层问题。
class NetEaseException implements Exception {
  const NetEaseException(this.message, {this.code = 0});

  final String message;
  final int code;

  @override
  String toString() => message;
}
