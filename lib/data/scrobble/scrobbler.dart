import 'dart:async';

import '../../domain/track.dart';
import 'lastfm_api.dart';

/// 把播放上报给 Last.fm；离线时攒着，联网再发。
///
/// Last.fm 的规则：一首歌唱到一半或满四分钟才算一次播放。这里在曲目结束
/// （或切走时已经听够了）时入队，不实时上报。
/// 队列里的条目按时间排序发；发不出去的留着下次再试，不丢。
class Scrobbler {
  Scrobbler({
    required this.api,
    required this.store,
    required this.sessionKey,
    this.now,
  });

  final LastFmApi api;
  final ScrobbleQueueStore store;

  /// 登录后的会话密钥；没登录时为空，什么都不做。
  final String? sessionKey;

  final DateTime Function()? now;

  /// 这首歌算不算一次播放：听了一半或满四分钟。
  static bool countsAsPlay(Duration listened, Duration? total) {
    if (listened >= const Duration(minutes: 4)) return true;
    if (total == null) return listened >= const Duration(minutes: 2);
    return listened >= total * 0.5;
  }

  /// 曲目结束或切走时调；[listened] 是实际听了多久。
  Future<void> onTrackFinished(
    Track track,
    Duration listened,
    Duration? total,
  ) async {
    if (!countsAsPlay(listened, total)) return;
    final artist = track.artist ?? track.albumArtist;
    if (artist == null || artist.isEmpty) return;
    await store.add(
      ScrobbleEntry(
        artist: artist,
        track: track.title,
        album: track.album,
        duration: total ?? listened,
        playedAt: (now ?? DateTime.now)(),
      ),
    );
    await flush();
  }

  /// 把队列里的都发出去；没登录或网络不通时留着。
  Future<void> flush() async {
    final key = sessionKey;
    if (key == null || key.isEmpty) return;
    final pending = await store.pending();
    for (final entry in pending) {
      try {
        await api.scrobble(
          sessionKey: key,
          artist: entry.artist,
          track: entry.track,
          album: entry.album,
          duration: entry.duration,
          playedAt: entry.playedAt,
        );
        final id = entry.id;
        if (id != null) await store.remove(id);
      } on LastFmException catch (e) {
        // 会话过期、签名不对：再发也没用，停下来等用户重新登录。
        if (e.code == 9 || e.code == 4 || e.code == 13) rethrow;
        // 网络不通：留着下次再试。
        return;
      }
    }
  }
}

/// 一条待发的 scrobble。
class ScrobbleEntry {
  const ScrobbleEntry({
    this.id,
    required this.artist,
    required this.track,
    this.album,
    required this.duration,
    required this.playedAt,
  });

  final int? id;
  final String artist;
  final String track;
  final String? album;
  final Duration duration;
  final DateTime playedAt;
}

/// 队列的读写；由数据库实现，Scrobbler 只认这个接口。
abstract interface class ScrobbleQueueStore {
  Future<List<ScrobbleEntry>> pending();
  Future<void> add(ScrobbleEntry entry);
  Future<void> remove(int id);
}
