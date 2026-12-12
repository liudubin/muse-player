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
class SourcePlayableResolver implements PlayableResolver {
  SourcePlayableResolver({
    required this.sourceFor,
    this.fallback = const LocalPlayableResolver(),
  });

  /// 按服务器标识取一个可用的来源；取不到时抛出说得清的原因。
  final Future<MusicSource> Function(String sourceId) sourceFor;
  final PlayableResolver fallback;

  @override
  Future<Playable?> resolve(Track track) async {
    final id = track.id;
    if (id.kind == SourceKind.subsonic || id.kind == SourceKind.jellyfin) {
      final sourceId = id.sourceId;
      if (sourceId == null || sourceId.isEmpty) {
        throw const MusicSourceException('这首曲子不知道属于哪台服务器');
      }
      final source = await sourceFor(sourceId);
      return source.resolvePlayable(track);
    }
    return fallback.resolve(track);
  }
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
