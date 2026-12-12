import '../../../audio/audio_backend.dart';
import '../../../audio/playable_resolver.dart' show OnlinePlayable;
import '../../../domain/library_models.dart';
import '../../../domain/music_source.dart';
import '../../../domain/track.dart';
import '../../lyrics/lrc.dart';
import 'netease_api.dart';

/// 把网易云翻成应用自己的 [MusicSource]。
///
/// 在线平台和自托管服务器语义不同：没有「最近添加」、没有「艺人专辑列表」、
/// 歌单不能改；这些方法直接抛 [MusicSourceException] 说明「网易云不支持」。
/// 支持的是搜索、播放地址、歌词、封面。
///
/// 播放地址有时效，每次播之前重新解析；[resolvePlayable] 是同步的，所以在线曲目
/// 走 [onlineResolver] 那条异步路径，不在这里返回地址。
class NetEaseSource implements MusicSource, OnlinePlayable {
  NetEaseSource(this._api);

  final NetEaseApi _api;

  @override
  String get id => 'netease';

  @override
  SourceKind get kind => SourceKind.online;

  /// 平台内的歌曲 id 从曲目标识里拆出来：标识是 `netease:<id>`。
  static int? songIdOf(Track track) {
    if (track.id.kind != SourceKind.online) return null;
    final value = track.id.value;
    final colon = value.indexOf(':');
    if (colon < 0 || value.substring(0, colon) != 'netease') return null;
    return int.tryParse(value.substring(colon + 1));
  }

  static TrackId idFor(int songId) =>
      TrackId(kind: SourceKind.online, value: 'netease:$songId');

  /// 播放前解析地址；在线平台走这条异步路径。
  Future<Playable?> playUrl(Track track) async {
    final id = songIdOf(track);
    if (id == null) return null;
    final uri = await _api.songUrl(id);
    if (uri == null) {
      throw const MusicSourceException('这首歌在网易云没有可播放的地址');
    }
    return Playable(track: track, uri: uri);
  }

  @override
  Future<SearchResults> search(String query) async {
    final songs = await _api.search(query);
    return SearchResults(tracks: [for (final song in songs) song.toTrack()]);
  }

  /// 歌词按平台自己的接口拿；缓存由 [LyricsResolver] 管。
  Future<Lyrics> lyrics(Track track) async {
    final id = songIdOf(track);
    if (id == null) return const Lyrics.none();
    return _api.lyric(id);
  }

  @override
  Playable resolvePlayable(Track track) {
    // 同步签名拿不到有时效的地址；在线曲目由 SourcePlayableResolver 走 playUrl。
    return Playable(track: track);
  }

  @override
  Uri? coverUri(String? coverId, {int size = 600}) {
    if (coverId == null || coverId.isEmpty) return null;
    final uri = Uri.tryParse(coverId);
    if (uri == null) return null;
    // 网易云的封面地址支持 `?param=WxH` 缩放。
    return uri.replace(queryParameters: {'param': '${size}y$size'});
  }

  @override
  Future<ServerAccount> ping() async {
    return const ServerAccount(username: '网易云音乐', email: null);
  }

  @override
  Future<void> savePlayQueue(
    List<Track> queue,
    int current,
    Duration position,
  ) {
    return Future.value();
  }

  @override
  Future<RemotePlayQueue?> getPlayQueue() async => null;

  /// 在线平台没有这些概念；调用方会把它翻成一句提示。
  static Future<T> _unsupported<T>(String what) =>
      Future.error(MusicSourceException('网易云音乐不支持$what'));

  @override
  Future<List<Album>> recentAlbums({int limit = 30}) => _unsupported('最近添加');
  @override
  Future<List<Album>> albums({int page = 0, int pageSize = 50}) =>
      _unsupported('专辑列表');
  @override
  Future<List<Artist>> artists() => _unsupported('艺人列表');
  @override
  Future<List<Album>> artistAlbums(String artistId) => _unsupported('艺人的专辑');
  @override
  Future<Album> album(String id) => _unsupported('专辑');
  @override
  Future<List<Playlist>> playlists() => _unsupported('歌单列表');
  @override
  Future<Playlist> playlist(String id) => _unsupported('歌单');
  @override
  Future<String> createPlaylist(String name, List<Track> items) =>
      _unsupported('新建歌单');
  @override
  Future<void> addToPlaylist(String playlistId, List<Track> items) =>
      _unsupported('往歌单里加歌');
  @override
  Future<void> removeFromPlaylist(String playlistId, List<int> positions) =>
      _unsupported('从歌单里移除');
}

extension on NetEaseSong {
  Track toTrack() {
    return Track(
      id: NetEaseSource.idFor(id),
      title: name,
      artist: artist.isEmpty ? null : artist,
      album: album.isEmpty ? null : album,
      duration: duration.inMilliseconds == 0 ? null : duration,
      coverPath: albumCover,
    );
  }
}
