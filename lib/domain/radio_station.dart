import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';

import 'track.dart';

/// 一台电台直播流。它没有时长，界面上按「直播」处理。
class RadioStation {
  const RadioStation({
    required this.uuid,
    required this.name,
    required this.streamUrl,
    this.homepage,
    this.favicon,
    this.tags = const [],
    this.country,
    this.countryCode,
    this.codec,
    this.bitrate,
    this.clickCount,
    this.voteCount,
  });

  /// 电台目录里的标识；手动添加的电台用 [idForUrl] 由地址算出来。
  final String uuid;
  final String name;

  /// 真正可播的地址。
  final Uri streamUrl;
  final Uri? homepage;
  final Uri? favicon;
  final List<String> tags;
  final String? country;
  final String? countryCode;
  final String? codec;

  /// 码率，kbps。
  final int? bitrate;
  final int? clickCount;
  final int? voteCount;

  /// 列表里放在名字下面的一行：先标签，没有标签再写国家。
  String get subtitle {
    if (tags.isNotEmpty) {
      return tags.take(3).join(' · ');
    }
    final place = country;
    return place == null || place.isEmpty ? '电台' : place;
  }

  /// 电台当作一首没有时长的曲目，播放、队列与锁屏控制都沿用同一条链路。
  Track toTrack() {
    return Track(
      id: TrackId(kind: SourceKind.radio, value: uuid),
      title: name,
      artist: subtitle,
      duration: null,
      bitrate: bitrate,
      location: streamUrl,
    );
  }

  /// 手动添加的电台没有目录标识，用流地址的摘要当一个稳定的标识。
  static String idForUrl(Uri streamUrl) {
    final normalized = streamUrl.replace(fragment: '').toString().toLowerCase();
    return sha1.convert(utf8.encode(normalized)).toString();
  }

  /// 从 RadioBrowser 目录接口的一条记录解析。缺名字或地址的记录返回 null。
  static RadioStation? fromRadioBrowser(Map<String, Object?> json) {
    final name = _text(json['name']);
    final stream = _uri(json['url_resolved']) ?? _uri(json['url']);
    final uuid = _text(json['stationuuid']);
    if (name == null || stream == null || uuid == null) {
      return null;
    }
    return RadioStation(
      uuid: uuid,
      name: name,
      streamUrl: stream,
      homepage: _uri(json['homepage']),
      favicon: _uri(json['favicon']),
      tags: (_text(json['tags']) ?? '')
          .split(',')
          .map((tag) => tag.trim())
          .where((tag) => tag.isNotEmpty)
          .toList(),
      country: _text(json['country']),
      countryCode: _text(json['countrycode']),
      codec: _text(json['codec']),
      bitrate: _positiveInt(json['bitcode']),
      clickCount: _nonNegativeInt(json['clickcount']),
      voteCount: _nonNegativeInt(json['votes']),
    );
  }

  /// 目录接口返回的字符串形式：标签以逗号分隔，其余原样。
  Map<String, Object?> toRadioBrowserJson() {
    return {
      'stationuuid': uuid,
      'name': name,
      'url_resolved': streamUrl.toString(),
      'homepage': homepage?.toString(),
      'favicon': favicon?.toString(),
      'tags': tags.join(','),
      'country': country,
      'countrycode': countryCode,
      'codec': codec,
      'bitcode': bitrate,
      'clickcount': clickCount,
      'votes': voteCount,
    };
  }

  static String? _text(Object? value) {
    if (value is! String || value.trim().isEmpty) {
      return null;
    }
    return value.trim();
  }

  static Uri? _uri(Object? value) {
    if (value is! String || value.trim().isEmpty) {
      return null;
    }
    return Uri.tryParse(value.trim());
  }

  static int? _positiveInt(Object? value) {
    final number = _nonNegativeInt(value);
    return number == null || number <= 0 ? null : number;
  }

  /// 目录接口偶尔把数字写成字符串，两种都认。
  static int? _nonNegativeInt(Object? value) {
    final int? number;
    switch (value) {
      case int():
        number = value;
      case num():
        number = value.toInt();
      case String():
        number = int.tryParse(value.trim());
      default:
        number = null;
    }
    return number == null || number < 0 ? null : number;
  }

  @override
  bool operator ==(Object other) {
    return other is RadioStation &&
        other.uuid == uuid &&
        other.streamUrl == streamUrl &&
        const ListEquality<String>().equals(other.tags, tags) &&
        other.name == name;
  }

  @override
  int get hashCode => Object.hash(uuid, streamUrl, name);

  @override
  String toString() => 'RadioStation($name, $streamUrl)';
}
