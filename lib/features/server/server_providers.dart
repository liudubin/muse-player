import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/retry.dart';
import '../../data/db/database.dart' show ServerRowMapper;
import '../../domain/library_models.dart';
import '../../domain/server.dart';
import '../../domain/track.dart';
import '../settings/server_providers.dart';

/// 一台服务器首页一次取齐的内容。
class ServerHome {
  const ServerHome({
    required this.server,
    required this.recent,
    required this.playlists,
    required this.artists,
  });

  final ServerConfig server;
  final List<Album> recent;
  final List<Playlist> playlists;
  final List<Artist> artists;
}

/// 按服务器标识取首页内容；来源加载失败时把原因带出来。
final serverHomeProvider = FutureProvider.autoDispose
    .family<ServerHome, String>((ref, serverId) async {
      final server = await ref.watch(serverConfigProvider(serverId).future);
      final source = await ref
          .watch(serverSourcesProvider.notifier)
          .source(serverId);
      final results = await Future.wait<Object>([
        source.recentAlbums(limit: 30),
        source.playlists(),
        source.artists(),
      ]);
      return ServerHome(
        server: server,
        recent: results[0] as List<Album>,
        playlists: results[1] as List<Playlist>,
        artists: results[2] as List<Artist>,
      );
    }, retry: serverRetry);

/// 服务器配置；找不到时说清楚。
final serverConfigProvider = FutureProvider.autoDispose
    .family<ServerConfig, String>((ref, serverId) async {
      final row = await ref.watch(depsProvider).db.serverById(serverId);
      final config = row?.toDomain();
      if (config == null) {
        throw const MusicSourceException('这台服务器已经被移除了');
      }
      return config;
    });

/// 带曲目的专辑或歌单。
final remoteCollectionProvider = FutureProvider.autoDispose
    .family<RemoteCollection, (String, String, RemoteCollectionKind)>((
      ref,
      key,
    ) async {
      final source = await ref
          .watch(serverSourcesProvider.notifier)
          .source(key.$1);
      switch (key.$3) {
        case RemoteCollectionKind.album:
          final album = await source.album(key.$2);
          return RemoteCollection(
            id: album.id,
            title: album.name,
            subtitle: [
              album.artist,
              if (album.year != null) '${album.year}',
            ].whereType<String>().join(' · '),
            coverId: album.coverId,
            tracks: album.tracks ?? const [],
          );
        case RemoteCollectionKind.playlist:
          final playlist = await source.playlist(key.$2);
          return RemoteCollection(
            id: playlist.id,
            title: playlist.name,
            subtitle: [playlist.comment].whereType<String>().join(' · '),
            coverId: playlist.coverId,
            tracks: playlist.tracks ?? const [],
          );
      }
    }, retry: serverRetry);

enum RemoteCollectionKind { album, playlist }

/// 专辑或歌单详情页要的东西。
class RemoteCollection {
  const RemoteCollection({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.tracks,
    this.coverId,
  });

  final String id;
  final String title;
  final String subtitle;
  final String? coverId;
  final List<Track> tracks;
}

/// 在一台服务器上搜索。
final serverSearchProvider = FutureProvider.autoDispose
    .family<SearchResults, (String, String)>((ref, key) async {
      final source = await ref
          .watch(serverSourcesProvider.notifier)
          .source(key.$1);
      return source.search(key.$2);
    }, retry: serverRetry);
