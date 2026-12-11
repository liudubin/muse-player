import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/radio_station.dart';

/// 电台目录暂时用不了。[message] 是给用户看的一句说明。
class RadioBrowserException implements Exception {
  const RadioBrowserException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => 'RadioBrowserException: $message';
}

/// RadioBrowser：社区维护的公开电台目录，有一组镜像，任意一个都能用。
class RadioBrowserApi {
  RadioBrowserApi({
    http.Client? client,
    Uri? baseUri,
    this.userAgent = defaultUserAgent,
  }) : _client = client ?? http.Client(),
       _base = baseUri ?? defaultBase;

  /// 目录要求调用方带上可识别的标识。
  static const defaultUserAgent =
      'MusePlayer/0.2 (https://github.com/liudubin/muse-player)';

  /// 官方给的轮询域名，会解析到各个镜像。
  static final Uri defaultBase = Uri(
    scheme: 'https',
    host: 'all.api.radio-browser.info',
  );

  /// 轮询域名不通时逐个试的镜像。
  static const fallbackHosts = [
    'de1.api.radio-browser.info',
    'fi1.api.radio-browser.info',
    'nl1.api.radio-browser.info',
  ];

  final http.Client _client;
  final String userAgent;
  Uri _base;

  /// 按名字、标签或国家找电台，按热度从高到低。
  Future<List<RadioStation>> search({
    String? name,
    String? tag,
    String? country,
    int limit = 40,
  }) async {
    final body = await _getText('/json/stations/search', {
      'hidebroken': 'true',
      'order': 'clickcount',
      'reverse': 'true',
      'limit': '$limit',
      if (_hasText(name)) 'name': name!.trim(),
      if (_hasText(tag)) 'tag': tag!.trim(),
      if (_hasText(country)) 'country': country!.trim(),
    });
    return parseRadioStations(body);
  }

  /// 按目录标识取电台，用来刷新已收藏电台的信息。
  Future<List<RadioStation>> byUuid(Iterable<String> uuids) async {
    final wanted = uuids.where((uuid) => uuid.trim().isNotEmpty).toList();
    if (wanted.isEmpty) {
      return const [];
    }
    final body = await _getText('/json/stations/byuuid', {
      'uuids': wanted.join(','),
    });
    return parseRadioStations(body);
  }

  void close() => _client.close();

  /// 依次试轮询域名和各个镜像；成功的那个会被记住，下次先用它。
  Future<String> _getText(String path, Map<String, String> query) async {
    final attempts = <Uri>[
      _base,
      ...fallbackHosts.map((host) => Uri(scheme: 'https', host: host)),
    ];
    RadioBrowserException? lastError;
    for (final base in attempts) {
      final uri = base.replace(path: path, queryParameters: query);
      try {
        final response = await _client.get(
          uri,
          headers: {'User-Agent': userAgent, 'Accept': 'application/json'},
        );
        if (response.statusCode == 200) {
          _base = base;
          return utf8.decode(response.bodyBytes);
        }
        lastError = RadioBrowserException(
          '电台目录返回了 ${response.statusCode}',
          statusCode: response.statusCode,
        );
      } on http.ClientException {
        lastError = RadioBrowserException('连不上 ${base.host}');
      } on FormatException {
        lastError = const RadioBrowserException('电台目录返回的内容不是文字');
      }
    }
    throw RadioBrowserException('电台目录暂时连不上', statusCode: lastError?.statusCode);
  }

  static bool _hasText(String? value) =>
      value != null && value.trim().isNotEmpty;
}

/// 解析目录接口返回的数组。缺名字或地址的条目会被跳过。
List<RadioStation> parseRadioStations(String body) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on FormatException {
    throw const RadioBrowserException('电台目录返回的内容看不懂');
  }
  if (decoded is! List<Object?>) {
    throw const RadioBrowserException('电台目录返回的内容看不懂');
  }
  final stations = <RadioStation>[];
  for (final item in decoded) {
    if (item is Map<String, Object?>) {
      final station = RadioStation.fromRadioBrowser(item);
      if (station != null) {
        stations.add(station);
      }
    }
  }
  return stations;
}
