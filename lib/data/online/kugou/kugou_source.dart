import '../../../audio/audio_backend.dart';
import '../../../audio/playable_resolver.dart' show OnlinePlayable;
import '../../../domain/library_models.dart';
import '../../../domain/music_source.dart';
import '../../../domain/server.dart';
import '../../../domain/track.dart';
import '../../lyrics/lrc.dart';
import 'kugou_api.dart';

/// 把酷狗翻成应用自己的 [MusicSource]。
///
/// 和网易云、QQ 一样：没有「最近添加」、歌单不能改；支持搜索、播放地址、歌词。
/// 酷狗不用登录——搜索与播放地址对游客开放，只是音质低一档。
class KugouSource implements MusicSource, OnlinePlayable {
  KugouSource(this._api);

  final KugouApi _api;

  @override
  String get id => 'kugou';

  @override
  SourceKind get kind => SourceKind.online;

  /// 曲目标识是 `kugou:<hash>`。
  static String? hashOf(Track track) {
    if (track.id.kind != SourceKind.online) return null;
    final value = track.id.value;
    final colon = value.indexOf(':');
    if (colon < 0 || value.substring(0, colon) != 'kugou') return null;
    final hash = value.substring(colon + 1);
    return hash.isEmpty ? null : hash;
  }

  static TrackId idFor(String hash) =>
      TrackId(kind: SourceKind.online, value: 'kugou:$hash');

  @override
  Future<Playable?> playUrl(Track track) async {
    final hash = hashOf(track);
    if (hash == null) return null;
    final uri = await _api.songUrl(hash);
    if (uri == null) {
      throw const MusicSourceException('这首歌在酷狗没有可播放的地址');
    }
    return Playable(track: track, uri: uri);
  }

  @override
  Future<SearchResults> search(String query) async {
    final songs = await _api.search(query);
    return SearchResults(
<<<<<<< HEAD
      tracks: [for (final s in songs) if (s.isValid) s.toTrack()],
=======
      tracks: [
        for (final s in songs)
          if (s.isValid) s.toTrack(),
      ],
>>>>>>> main
    );
  }

  Future<Lyrics> lyrics(Track track) async {
    final hash = hashOf(track);
    if (hash == null) return const Lyrics.none();
    return _api.lyric(hash);
  }

  @override
  Future<Track?> trackById(TrackId id) async => null;

  @override
  Future<List<Track>> recent() async => const [];

  @override
  Playable resolvePlayable(Track track) => Playable(track: track);

  @override
  Uri? coverUri(String? coverId, {int size = 600}) {
    if (coverId == null || coverId.isEmpty) return null;
    return Uri.tryParse(coverId);
  }

  @override
  Future<ServerAccount> ping() async {
    return const ServerAccount(username: '酷狗');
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

  static Future<T> _unsupported<T>(String what) =>
      Future.error(MusicSourceException('酷狗不支持$what'));

  @override
  Future<List<Album>> recentAlbums({int limit = 30}) => _unsupported('最近添加');
  @override
  Future<List<Album>> albums({int page = 0, int pageSize = 50}) =>
      _unsupported('专辑列表');
  @override
  Future<List<Artist>> artists() => _unsupported('歌手列表');
  @override
  Future<List<Album>> artistAlbums(String artistId) => _unsupported('歌手的专辑');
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

extension on KugouSong {
  Track toTrack() => Track(
    id: KugouSource.idFor(hash),
    title: songName,
    artist: singerName.isEmpty ? null : singerName,
    album: (albumName ?? '').isEmpty ? null : albumName,
    duration: duration == null || duration == 0 ? null : Duration(seconds: duration!),
  );
}
