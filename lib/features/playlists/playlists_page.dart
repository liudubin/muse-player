import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../data/db/database.dart';
import '../../domain/server.dart';
import '../../domain/track.dart';
import '../../widgets/glass.dart';
import '../server/server_providers.dart';
import '../settings/server_providers.dart';

/// 歌单页签里的一个条目：本地歌单，或某台服务器的歌单。
class PlaylistEntry {
  const PlaylistEntry({
    required this.id,
    required this.name,
    required this.isRemote,
    this.serverId,
    this.serverName,
    this.remoteId,
    this.trackCount,
  });

  final String id;
  final String name;
  final bool isRemote;

  /// 远端歌单所属的服务器。
  final String? serverId;
  final String? serverName;

  /// 服务器上的歌单 id。
  final String? remoteId;
  final int? trackCount;

  /// 列表里的说明行。
  String get subtitle {
    if (!isRemote) {
      return '本地';
    }
    final count = trackCount;
    final name = serverName ?? '服务器';
    return count == null ? name : '$name · $count 首';
  }
}

/// 已添加的服务器，歌单页要按它分组并刷新镜像。监听表：添加服务器后列表会自己更新。
final playlistServersProvider = StreamProvider.autoDispose<List<ServerConfig>>((
  ref,
) {
  final db = ref.watch(depsProvider).db;
  final query = db.select(db.servers)
    ..orderBy([
      (row) => OrderingTerm.asc(row.createdAt),
      (row) => OrderingTerm.asc(row.name),
    ]);
  return query.watch().map((rows) => [for (final row in rows) row.toDomain()]);
});

/// 本地表里的歌单，按名字排；进入歌单页时它随镜像更新。
final localPlaylistsProvider = StreamProvider<List<PlaylistRow>>((ref) {
  final db = ref.watch(depsProvider).db;
  final query = db.select(db.playlists)
    ..orderBy([(row) => OrderingTerm.asc(row.name)]);
  return query.watch();
});

/// 一台服务器上的歌单（实时读取）。失败时把原因带出来，由页面决定怎么显示。
final serverPlaylistsProvider = FutureProvider.autoDispose
    .family<List<PlaylistEntry>, String>((ref, serverId) async {
      final server = await ref.watch(serverConfigProvider(serverId).future);
      final source = await ref
          .watch(serverSourcesProvider.notifier)
          .source(serverId);
      final playlists = await source.playlists();
      return [
        for (final playlist in playlists)
          PlaylistEntry(
            id: 'srv:$serverId:${playlist.id}',
            name: playlist.name,
            isRemote: true,
            serverId: serverId,
            serverName: server.name,
            remoteId: playlist.id,
            trackCount: playlist.trackCount,
          ),
      ];
    });

/// 歌单：本地歌单与各服务器的歌单放在一起。点服务器歌单进详情，点本地歌单直接播。
class PlaylistsPage extends ConsumerWidget {
  const PlaylistsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(localPlaylistsProvider);
    final servers = ref.watch(playlistServersProvider);
    return Scaffold(
      // 页首是玻璃：正文延伸到页首下方，列表从玻璃下方滚过。
      extendBodyBehindAppBar: true,
      appBar: const MuseGlassAppBar(
        title: Text('歌单'),
        centerTitle: false,
        titleSpacing: 16,
      ),
      body: Padding(
        // 玻璃页首下方留出滚动起点。
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight,
        ),
        child: playlists.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('歌单读取失败：$error', textAlign: TextAlign.center),
            ),
          ),
          data: (playlists) {
            // 给每台服务器刷一遍镜像。watch 是为了保活：完成时写库，列表的监听流会自己更新。
            for (final server in (servers.value ?? const <ServerConfig>[])) {
              ref.watch(mirrorProvider(_targetFor(server)));
            }
            if (playlists.isEmpty) {
              return const _EmptyPlaylists();
            }
            // 两列网格，每格一块封面色 + 名字 + 来源。
            // 资料库的「最近在听」是横滚卡片，歌单这里是一屏看全的网格——
            // 歌单数量不多，不用横滚藏。
            return GridView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 150),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 20,
                crossAxisSpacing: 16,
                childAspectRatio: 0.74,
              ),
              itemCount: playlists.length,
              itemBuilder: (context, index) {
                final playlist = playlists[index];
                return _PlaylistTile(
                  playlist: playlist,
                  subtitle: _subtitle(context, ref, playlist),
                  onTap: () => _open(context, ref, playlist),
                );
              },
            );
          },
        ),
      ),
    );
  }

  String _subtitle(BuildContext context, WidgetRef ref, PlaylistRow playlist) {
    if (playlist.kind == PlaylistKind.local) {
      return '本地';
    }
    final servers = ref.watch(playlistServersProvider).value ?? const [];
    final serverId = _serverIdOf(playlist);
    final server = servers.where((s) => s.id == serverId).firstOrNull;
    return server?.name ?? '服务器';
  }

  void _open(BuildContext context, WidgetRef ref, PlaylistRow playlist) {
    if (playlist.kind == PlaylistKind.local) {
      _playLocal(context, ref, playlist);
      return;
    }
    final serverId = _serverIdOf(playlist);
    final remoteId = playlist.remoteRef;
    if (serverId == null || remoteId == null) {
      return;
    }
    context.push('/server/$serverId/playlist/${Uri.encodeComponent(remoteId)}');
  }

  /// 本地歌单：把里面的歌设为队列直接播。
  Future<void> _playLocal(
    BuildContext context,
    WidgetRef ref,
    PlaylistRow playlist,
  ) async {
    final deps = ref.read(depsProvider);
    final items = await deps.db.itemsOfPlaylist(playlist.id);
    final tracks = <Track>[];
    for (final item in items) {
      final trackId = item.trackId;
      if (trackId == null) {
        continue;
      }
      final row = await deps.db.trackById(trackId);
      if (row != null) {
        tracks.add(row.toDomain(folderRoot: deps.library.importedDirectory));
      }
    }
    if (tracks.isEmpty) {
      return;
    }
    await deps.player.setTracks(tracks);
  }

  String? _serverIdOf(PlaylistRow playlist) {
    // 镜像行的标识是 srv:<serverId>:<remoteId>，服务器标识本身不含冒号；
    // remoteRef 存的是远端的歌单 id，里面可能有任意字符，不拿来拆。
    final parts = playlist.id.split(':');
    return parts.length >= 2 && parts.first == 'srv' ? parts[1] : null;
  }
}

/// 镜像刷新：读服务器上的歌单，写进本地表。
Future<void> _mirror(Ref ref, PlaylistMirrorTarget target) async {
  final source = await ref
      .watch(serverSourcesProvider.notifier)
      .source(target.serverId);
  final playlists = await source.playlists();
  final db = ref.read(depsProvider).db;
  final now = DateTime.now();
  for (final playlist in playlists) {
    await db.upsertPlaylist(
      'srv:${target.serverId}:${playlist.id}',
      playlist.name,
      target.kind,
      now,
      remoteRef: playlist.id,
    );
  }
}

final mirrorProvider = FutureProvider.autoDispose
    .family<void, PlaylistMirrorTarget>((ref, target) => _mirror(ref, target));

PlaylistMirrorTarget _targetFor(ServerConfig server) {
  final kind = switch (server.kind) {
    SourceKind.subsonic => PlaylistKind.subsonic,
    SourceKind.jellyfin => PlaylistKind.jellyfin,
    _ => PlaylistKind.local,
  };
  return PlaylistMirrorTarget(serverId: server.id, kind: kind);
}

/// 镜像刷新的参数：哪台服务器、歌单是什么类型。
class PlaylistMirrorTarget {
  const PlaylistMirrorTarget({required this.serverId, required this.kind});

  final String serverId;
  final PlaylistKind kind;

  @override
  bool operator ==(Object other) =>
      other is PlaylistMirrorTarget &&
      other.serverId == serverId &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(serverId, kind);
}

/// 没有任何歌单时说明下一步。
class _EmptyPlaylists extends StatelessWidget {
  const _EmptyPlaylists();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          '还没有歌单。在「设置」里添加自托管的音乐服务器后，上面的歌单会出现在这里；也可以把歌加入队列，队列会在下次启动时恢复。',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    );
  }
}

/// 网格里的一格：方形封面色块（中间一个图标）+ 名字 + 来源。
///
/// 歌单没有自己的封面——服务器的 `coverId` 多半是空的，本地的根本没有。
/// 按歌单 id 取色相铺一块色，同一个歌单每次都是同一个颜色，比灰图标好认。
class _PlaylistTile extends StatelessWidget {
  const _PlaylistTile({
    required this.playlist,
    required this.subtitle,
    required this.onTap,
  });

  final PlaylistRow playlist;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final hue = (playlist.id.hashCode % 360).toDouble();
    final local = playlist.kind == PlaylistKind.local;
    final color = HSLColor.fromAHSL(
      1,
      hue,
      local ? 0.35 : 0.50,
      local ? 0.62 : 0.52,
    ).toColor();
    return Semantics(
      button: true,
      label: playlist.name,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  color: color,
                  alignment: Alignment.center,
                  child: Icon(
                    local ? Icons.queue_music_rounded : Icons.dns_rounded,
                    color: scheme.onPrimary,
                    size: 44,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              playlist.name,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
