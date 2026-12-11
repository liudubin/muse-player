import '../audio/audio_backend.dart';
import 'library_models.dart';
import 'track.dart';

/// 一个自托管音乐服务器。界面与播放器只认这些方法，不认各家接口的细节。
///
/// 远端 [Track] 的 [Track.coverPath] 存的是封面引用，不是文件路径，
/// 要用 [coverUri] 解析成能加载的地址。播放地址在播放前才解析（[resolvePlayable]），
/// 因为它可能带会过期的凭据。
abstract interface class MusicSource {
  String get id;
  SourceKind get kind;

  /// 验证地址与凭据，返回账号信息。
  Future<ServerAccount> ping();

  Future<List<Album>> recentAlbums({int limit = 30});

  /// 按添加时间从新到旧分页。
  Future<List<Album>> albums({int page = 0, int pageSize = 50});

  Future<List<Artist>> artists();

  Future<List<Album>> artistAlbums(String artistId);

  /// 带曲目的专辑。
  Future<Album> album(String id);

  Future<SearchResults> search(String query);

  Future<List<Playlist>> playlists();

  /// 带曲目的歌单。
  Future<Playlist> playlist(String id);

  /// 新建歌单，返回远端标识。
  Future<String> createPlaylist(String name, List<Track> items);

  Future<void> addToPlaylist(String playlistId, List<Track> items);

  /// 按位置移除，位置从 0 起，按传入顺序移除时以移除前的位置为准。
  Future<void> removeFromPlaylist(String playlistId, List<int> positions);

  /// 播放前解析出地址与请求头。
  Playable resolvePlayable(Track track);

  /// 封面地址；[coverId] 为空时返回空。
  Uri? coverUri(String? coverId, {int size = 600});

  /// 把当前队列存到服务器（节流与时机由调用方决定，见架构文档的同步规则）。
  Future<void> savePlayQueue(List<Track> queue, int current, Duration position);

  /// 读回服务器上的队列；没有时返回空。
  Future<RemotePlayQueue?> getPlayQueue();
}
