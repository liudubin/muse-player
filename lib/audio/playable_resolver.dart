import 'dart:io';

import '../domain/library_models.dart';
import '../domain/music_source.dart';
import '../domain/track.dart';
import 'audio_backend.dart';

/// 播放前把一首曲目变成可播放的地址。
///
/// 本地曲目的地址就是文件；远端曲目的地址带着可能过期的凭据，必须在播放前才向服务器换。
/// 解析不了的曲目返回空，播放器会跳过它。
abstract interface class PlayableResolver {
  Future<Playable?> resolve(Track track);
}

/// 只认本地文件地址。
class LocalPlayableResolver implements PlayableResolver {
  const LocalPlayableResolver();

  @override
  Future<Playable?> resolve(Track track) async {
    final location = track.location;
    if (location == null) {
      return null;
    }
    return Playable(track: track, uri: location);
  }
}

/// 按曲目的来源分发：远端曲目交给它所属服务器的来源，其余交给 [fallback]。
/// 有 [downloads] 时先查本地已下载的文件——下载过的歌断网也能播。
class SourcePlayableResolver implements PlayableResolver {
  SourcePlayableResolver({
    required this.sourceFor,
    this.onlineFor,
    this.downloads,
    this.fallback = const LocalPlayableResolver(),
  });

  /// 按服务器标识取一个可用的来源；取不到时抛出说得清的原因。
  final Future<MusicSource> Function(String sourceId) sourceFor;

  /// 按平台名取在线来源（`netease`、`qq`）；没有接入在线平台时为空。
  final Future<MusicSource?> Function(String platform)? onlineFor;

  /// 已下载曲目的存放处；没有接入下载功能时为空。
  final DownloadLookup? downloads;
  final PlayableResolver fallback;

  @override
  Future<Playable?> resolve(Track track) async {
    final id = track.id;
    if (id.kind == SourceKind.online) {
      // 在线平台的地址有时效，每次播之前重新解析；来源自己知道怎么拿。
      final platform = id.value.split(':').first;
      final source = await onlineFor?.call(platform);
      if (source == null) {
        throw MusicSourceException('没有接入 $platform');
      }
      // 接口类型的变量做 is 检查不会提升（MusicSource 没声明实现它），先放宽成 Object。
      final Object? resolved = source;
      if (resolved is OnlinePlayable) {
        return resolved.playUrl(track);
      }
      throw MusicSourceException('$platform 不支持在线播放');
    }
    if (id.kind == SourceKind.subsonic || id.kind == SourceKind.jellyfin) {
      final sourceId = id.sourceId;
      if (sourceId == null || sourceId.isEmpty) {
        throw const MusicSourceException('这首曲子不知道属于哪台服务器');
      }
      final local = await downloads?.localFile(track);
      if (local != null) {
        return Playable(track: track, uri: Uri.file(local.path));
      }
      final source = await sourceFor(sourceId);
      return source.resolvePlayable(track);
    }
    return fallback.resolve(track);
  }
}

/// 在线平台解析播放地址的异步路径：地址有时效，不能在同步的 resolvePlayable 里给。
abstract interface class OnlinePlayable {
  Future<Playable?> playUrl(Track track);
}

/// 下载查询的最小接口：解析器只关心「本地有没有文件」。
abstract interface class DownloadLookup {
  Future<File?> localFile(Track track);
}

/// 可以事后安装委托的解析器：应用一启动时只有本地，状态管理建好之后再装上服务器。
class ResolverRegistry implements PlayableResolver {
  PlayableResolver _delegate = const LocalPlayableResolver();

  void install(PlayableResolver resolver) {
    _delegate = resolver;
  }

  @override
  Future<Playable?> resolve(Track track) => _delegate.resolve(track);
}
