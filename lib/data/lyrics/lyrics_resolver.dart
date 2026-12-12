import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../domain/track.dart';
import 'lrc.dart';
import 'lrclib_api.dart';

/// 歌词缓存的读写；由数据库实现，解析器只认这个接口。
abstract interface class LyricsCacheStore {
  /// 读缓存的原文；没缓存过返回 null。
  Future<String?> read(String trackKey);

  /// 写缓存；同一曲目覆盖。
  Future<void> write(String trackKey, String lrc, String source);
}

/// 找一首歌的歌词。
///
/// 现在只认本地同名 `.lrc`（`歌.mp3` → `歌.lrc`，同一个文件夹）；在线来源（LRCLIB、
/// 各平台接口）接到这里时按同一顺序往后排，先本地再联网。找不到返回 [Lyrics.none]。
class LyricsResolver {
  const LyricsResolver({
    this.encoding = utf8,
    this.overrides = const {},
    this.overridesByTitle = const {},
    this.online,
    this.cache,
  });

  /// 文件编码：LRC 绝大多数是 UTF-8；GBK 的老文件需要额外依赖，遇到了再加。
  final Encoding encoding;

  /// 按曲目标识直接给的歌词，优先于文件；演示模式用，真实使用时为空。
  final Map<String, Lyrics> overrides;

  /// 按标题给的歌词：曲目经过数据库往返后标识会变，演示模式按标题对更稳。
  final Map<String, Lyrics> overridesByTitle;

  /// 本地找不到时问的在线歌词库；不传就只认本地文件。
  final LrcLibApi? online;

  /// 歌词缓存；不传就每次都重新找。
  final LyricsCacheStore? cache;

  Future<Lyrics> resolve(Track track) async {
    final byKey = overrides[track.id.key];
    if (byKey != null) return byKey;
    final byTitle = overridesByTitle[track.title];
    if (byTitle != null) return byTitle;
    final key = track.id.key;
    final store = cache;
    if (store != null) {
      final hit = await store.read(key);
      if (hit != null) return _fromCached(hit);
    }
    // 本地文件：先看同目录同名的 .lrc。远端曲目没有本地文件，直接跳到在线。
    final location = track.location;
    if (location != null && location.isScheme('file')) {
      final audio = File.fromUri(location);
      final lrc = File(
        '${audio.parent.path}${Platform.pathSeparator}'
        '${_basenameWithoutExtension(audio.path)}.lrc',
      );
      if (await lrc.exists()) {
        final bytes = await lrc.readAsBytes();
        final text = _decode(bytes);
        final lyrics = parseLrc(text);
        if (lyrics.hasLines || lyrics.isInstrumental) {
          await store?.write(key, text, 'file');
          return lyrics;
        }
      }
    }
    // 本地没有：远端曲目、或者本地曲目没配 .lrc，再问在线歌词库。
    final api = online;
    if (api == null) return const Lyrics.none();
    final artist = track.artist ?? track.albumArtist;
    if (artist == null || artist.isEmpty) return const Lyrics.none();
    final found = await api.find(
      artist: artist,
      title: track.title,
      duration: track.duration,
    );
    // 在线找到的才缓存（纯音乐也缓存，省得每次都问）；没找到不写，下次再试。
    if (found.hasLines || found.isInstrumental) {
      await store?.write(key, _toLrc(found), 'lrclib');
    }
    return found;
  }

  /// 缓存里的原文回到歌词：空串是纯音乐。
  static Lyrics _fromCached(String lrc) {
    if (lrc.isEmpty) return const Lyrics.instrumental();
    final lyrics = parseLrc(lrc);
    return lyrics.hasLines ? lyrics : const Lyrics.none();
  }

  /// 在线找到的歌词写回 LRC 原文，缓存里存的就是文件格式。
  static String _toLrc(Lyrics lyrics) {
    if (lyrics.isInstrumental) return '';
    return lyrics.lines.map((l) => '[${_stamp(l.at)}]${l.text}').join('\n');
  }

  static String _stamp(Duration at) {
    final minutes = at.inMinutes.toString().padLeft(2, '0');
    final seconds = at.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hundredths = (at.inMilliseconds.remainder(1000) ~/ 10)
        .toString()
        .padLeft(2, '0');
    return '$minutes:$seconds.$hundredths';
  }

  /// 去掉最后一个扩展名；隐藏文件（以点开头、没有其它扩展名）整个保留。
  static String _basenameWithoutExtension(String path) {
    final name = path.split(Platform.pathSeparator).last;
    final dot = name.lastIndexOf('.');
    return dot <= 0 ? name : name.substring(0, dot);
  }

  String _decode(Uint8List bytes) {
    // UTF-8 BOM 去掉；解码失败（不是合法 UTF-8）时换备用编码。
    var data = bytes;
    if (data.length >= 3 &&
        data[0] == 0xEF &&
        data[1] == 0xBB &&
        data[2] == 0xBF) {
      data = data.sublist(3);
    }
    try {
      return encoding.decode(data);
    } on FormatException {
      // 不是合法的 UTF-8：当没有歌词，不把乱码显示给用户。
      return '';
    }
  }
}
