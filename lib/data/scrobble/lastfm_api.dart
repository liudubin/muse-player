import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Last.fm 的 scrobble 客户端。
///
/// 先用 `auth.getMobileSession` 拿 session key（要账号密码），再用 `track.scrobble` 上报。
/// 签名是 md5(按参数名排序的 k=v 串 + secret)。
/// 离线时攒在 `scrobble_queue` 表里，联网再发；发不出去的留着下次再试。
class LastFmApi {
  LastFmApi({
    required this.apiKey,
    required this.sharedSecret,
    http.Client? client,
    Uri? baseUri,
  }) : _client = client ?? http.Client(),
       _base = baseUri ?? Uri.parse('https://ws.audioscrobbler.com/2.0/');

  final String apiKey;
  final String sharedSecret;
  final http.Client _client;
  final Uri _base;

  void close() => _client.close();

  /// 登录：返回 session key，存进钥匙串。
  Future<String> login(String username, String password) async {
    final data = await _signed({
      'method': 'auth.getMobileSession',
      'username': username,
      'authToken': md5.convert(utf8.encode(password)).toString(),
    });
    final session = data['session'];
    if (session is! Map<String, Object?>) {
      throw const LastFmException('Last.fm 没有返回会话，检查用户名和密码');
    }
    final key = session['key'];
    if (key is! String || key.isEmpty) {
      throw const LastFmException('Last.fm 没有返回会话，检查用户名和密码');
    }
    return key;
  }

  /// 上报一次播放。超过一定比例才算（Last.fm 的规则是听了一半或四分钟）。
  Future<void> scrobble({
    required String sessionKey,
    required String artist,
    required String track,
    String? album,
    required Duration duration,
    required DateTime playedAt,
  }) async {
    await _signed({
      'method': 'track.scrobble',
      'sk': sessionKey,
      'artist': artist,
      'track': track,
      'timestamp': (playedAt.millisecondsSinceEpoch ~/ 1000).toString(),
      if (album != null && album.isNotEmpty) 'album': album,
      'duration': duration.inSeconds.toString(),
    });
  }

  /// 发签名请求；返回响应里的错误码时抛 [LastFmException]。
  Future<Map<String, Object?>> _signed(Map<String, String> params) async {
    final all = {...params, 'api_key': apiKey};
    final signature = md5
        .convert(
          utf8.encode(
            (all.keys.toList()..sort()).map((k) => '$k${all[k]}').join() +
                sharedSecret,
          ),
        )
        .toString();
    try {
      final response = await _client.post(
        _base,
        body: {...all, 'api_sig': signature, 'format': 'json'},
      );
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, Object?>) {
        throw const LastFmException('Last.fm 返回了看不懂的内容');
      }
      final error = decoded['error'];
      if (error is num) {
        throw LastFmException(
          _messageFor(error.toInt(), decoded['message'] as String?),
          code: error.toInt(),
        );
      }
      return decoded;
    } on http.ClientException {
      throw const LastFmException('连不上 Last.fm，请检查网络');
    } on FormatException {
      throw const LastFmException('Last.fm 返回了看不懂的内容');
    }
  }

  static String _messageFor(int code, String? upstream) => switch (code) {
    4 => 'Last.fm 认证失败，检查 API key',
    9 => 'Last.fm 会话过期，重新登录',
    13 => 'Last.fm 的 API key 或签名不对',
    26 => 'API key 被停用',
    _ => upstream ?? 'Last.fm 返回了 $code',
  };
}

class LastFmException implements Exception {
  const LastFmException(this.message, {this.code = 0});

  final String message;
  final int code;

  @override
  String toString() => message;
}
