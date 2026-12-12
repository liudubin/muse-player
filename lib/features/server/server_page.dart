import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/retry.dart';
import '../../audio/player_controller.dart';
import '../../domain/library_models.dart';
import '../../domain/track.dart';
import '../../widgets/glass.dart';
import '../../widgets/tap_icon.dart';
import '../settings/server_providers.dart';
import 'server_providers.dart';

/// 一台服务器的首页：最近添加、歌单、艺人，顶部可以搜索。
class ServerPage extends ConsumerStatefulWidget {
  const ServerPage({super.key, required this.serverId});

  final String serverId;

  @override
  ConsumerState<ServerPage> createState() => _ServerPageState();
}

class _ServerPageState extends ConsumerState<ServerPage> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final server = ref.watch(serverConfigProvider(widget.serverId)).value;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: MuseGlassAppBar(
        title: Text(server?.name ?? '服务器'),
        actions: [
          TapIcon(
            icon: Icons.search,
            label: '搜索',
            onPressed: () async {
              final query = await _askSearch(context, server?.name ?? '这台服务器');
              if (query == null || !context.mounted) {
                return;
              }
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => _ServerSearchPage(
                    serverId: widget.serverId,
                    query: query,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: Padding(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight,
        ),
        child: _ServerHome(serverId: widget.serverId),
      ),
    );
  }

  /// 问用户要搜什么；取消就回到浏览。
  Future<String?> _askSearch(BuildContext context, String serverName) {
    return showDialog<String>(
      context: context,
      builder: (context) => _SearchDialog(serverName: serverName),
    );
  }
}

class _ServerHome extends ConsumerWidget {
  const _ServerHome({required this.serverId});

  final String serverId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(serverHomeProvider(serverId));
    return home.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stackTrace) => _ServerError(
        message: error is MusicSourceException ? error.message : '读取失败：$error',
        onRetry: () => ref.invalidate(serverHomeProvider(serverId)),
      ),
      data: (home) => ListView(
        padding: const EdgeInsets.only(bottom: 150),
        children: [
          _SectionTitle('最近添加'),
          if (home.recent.isEmpty)
            const _Hint('服务器上还没有专辑。')
          else
            SizedBox(
              height: 196,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: home.recent.length,
                separatorBuilder: (context, index) => const SizedBox(width: 12),
                itemBuilder: (context, index) =>
                    _AlbumTile(serverId: serverId, album: home.recent[index]),
              ),
            ),
          const SizedBox(height: 20),
          _SectionTitle('歌单'),
          if (home.playlists.isEmpty)
            const _Hint('服务器上还没有歌单。')
          else
            for (final playlist in home.playlists)
              ListTile(
                leading: const Icon(Icons.queue_music),
                title: Text(playlist.name),
                subtitle: Text(
                  playlist.trackCount == null ? '' : '${playlist.trackCount} 首',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(
                  '/server/$serverId/playlist/${Uri.encodeComponent(playlist.id)}',
                ),
              ),
          const SizedBox(height: 12),
          _SectionTitle('艺人'),
          if (home.artists.isEmpty)
            const _Hint('服务器上还没有艺人。')
          else
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: home.artists.length,
                separatorBuilder: (context, index) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final artist = home.artists[index];
                  return ActionChip(
                    label: Text(artist.name),
                    onPressed: () => context.push(
                      '/server/$serverId/artist/${Uri.encodeComponent(artist.id)}?name=${Uri.encodeComponent(artist.name)}',
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// 搜索这台服务器：搜词来自上一页的对话框，结果分专辑与曲目。
class _ServerSearchPage extends ConsumerWidget {
  const _ServerSearchPage({required this.serverId, required this.query});

  final String serverId;
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final results = ref.watch(serverSearchProvider((serverId, query)));
    return Scaffold(
      appBar: MuseGlassAppBar(title: Text('「$query」')),
      body: Padding(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight,
        ),
        child: results.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => _ServerError(
            message: error is MusicSourceException
                ? error.message
                : '搜索失败：$error',
            onRetry: () =>
                ref.invalidate(serverSearchProvider((serverId, query))),
          ),
          data: (results) {
            if (results.isEmpty) {
              return const Center(child: Text('没有找到'));
            }
            return ListView(
              padding: const EdgeInsets.only(bottom: 150),
              children: [
                if (results.albums.isNotEmpty) ...[
                  const _SectionTitle('专辑'),
                  for (final album in results.albums)
                    ListTile(
                      leading: const Icon(Icons.album),
                      title: Text(album.name),
                      subtitle: album.artist == null
                          ? null
                          : Text(album.artist!),
                      onTap: () => context.push(
                        '/server/$serverId/album/${Uri.encodeComponent(album.id)}',
                      ),
                    ),
                ],
                if (results.tracks.isNotEmpty) ...[
                  const _SectionTitle('曲目'),
                  for (final track in results.tracks)
                    _RemoteTrackTile(track: track, queue: results.tracks),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 搜索词的对话框：标签常驻，占位放示例，取消就回到浏览。
class _SearchDialog extends StatefulWidget {
  const _SearchDialog({required this.serverName});

  final String serverName;

  @override
  State<_SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<_SearchDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('在「${widget.serverName}」里搜索'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(
          labelText: '搜索',
          hintText: '歌名、艺人或专辑',
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('搜索'),
        ),
      ],
    );
  }
}

/// 专辑或歌单的详情：封面、名字、说明，一个「播放」主按钮，下面是曲目。
class RemoteCollectionPage extends ConsumerStatefulWidget {
  const RemoteCollectionPage({
    super.key,
    required this.serverId,
    required this.collectionId,
    required this.kind,
  });

  final String serverId;
  final String collectionId;

  /// album 或 playlist。
  final String kind;

  @override
  ConsumerState<RemoteCollectionPage> createState() =>
      _RemoteCollectionPageState();
}

class _RemoteCollectionPageState extends ConsumerState<RemoteCollectionPage> {
  bool _downloading = false;
  var _downloaded = 0;
  int? _downloadTotal;

  /// 下载中断的原因；显示在按钮上方。
  String? _downloadError;

  RemoteCollectionKind get _type => widget.kind == 'playlist'
      ? RemoteCollectionKind.playlist
      : RemoteCollectionKind.album;

  /// 逐首下载整个列表；出错就停，原因显示在按钮上方。
  Future<void> _downloadAll(List<Track> tracks) async {
    final manager = ref.read(downloadManagerProvider);
    setState(() {
      _downloading = true;
      _downloaded = 0;
      _downloadTotal = tracks.length;
      _downloadError = null;
    });
    var failure = '';
    for (final track in tracks) {
      try {
        await manager.download(track);
      } on MusicSourceException catch (error) {
        failure = '「${track.displayTitle}」没下载成：${error.message}';
        break;
      }
      setState(() => _downloaded += 1);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _downloading = false;
      _downloadError = failure.isEmpty ? null : failure;
    });
    if (failure.isEmpty) {
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('已下载 ${tracks.length} 首，可离线播放')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = _type;
    final collection = ref.watch(
      remoteCollectionProvider((widget.serverId, widget.collectionId, type)),
    );
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: MuseGlassAppBar(
        title: Text(type == RemoteCollectionKind.playlist ? '歌单' : '专辑'),
      ),
      body: Padding(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight,
        ),
        child: collection.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => _ServerError(
            message: error is MusicSourceException
                ? error.message
                : '读取失败：$error',
            onRetry: () => ref.invalidate(
              remoteCollectionProvider((
                widget.serverId,
                widget.collectionId,
                type,
              )),
            ),
          ),
          data: (collection) {
            final tracks = collection.tracks;
            final total = tracks.fold<Duration>(
              Duration.zero,
              (sum, track) => sum + (track.duration ?? Duration.zero),
            );
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 0, 24),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _CollectionCover(
                      serverId: widget.serverId,
                      coverId: collection.coverId,
                      size: 148,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            collection.title,
                            style: textTheme.titleLarge,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (collection.subtitle.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              collection.subtitle,
                              style: textTheme.bodyMedium,
                            ),
                          ],
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (tracks.isNotEmpty) '${tracks.length} 首',
                              if (total > Duration.zero) _minutes(total),
                            ].join(' · '),
                            style: textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 16, 16, 8),
                  child: Row(
                    children: [
                      FilledButton.icon(
                        onPressed: tracks.isEmpty
                            ? null
                            : () => ref
                                  .read(depsProvider)
                                  .player
                                  .setTracks(tracks),
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('播放'),
                      ),
                      const SizedBox(width: 12),
                      OutlinedButton.icon(
                        onPressed:
                            tracks.isEmpty ||
                                _downloading ||
                                _type == RemoteCollectionKind.playlist &&
                                    collection.tracks.isEmpty
                            ? null
                            : () => _downloadAll(tracks),
                        icon: const Icon(Icons.download_outlined),
                        label: Text(
                          _downloading
                              ? '正在下载 $_downloaded/$_downloadTotal…'
                              : '下载',
                        ),
                      ),
                    ],
                  ),
                ),
                // 下载中断的原因，出现在操作的位置，读屏能播报。
                if (_downloadError != null)
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _downloadError!,
                        style: textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                for (var index = 0; index < tracks.length; index++)
                  _RemoteTrackTile(
                    track: tracks[index],
                    queue: tracks,
                    index: index,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 艺人的专辑。
class ArtistPage extends ConsumerWidget {
  const ArtistPage({
    super.key,
    required this.serverId,
    required this.artistId,
    required this.name,
  });

  final String serverId;
  final String artistId;
  final String name;

  static final albums = FutureProvider.autoDispose
      .family<List<Album>, (String, String)>((ref, key) async {
        final source = await ref
            .watch(serverSourcesProvider.notifier)
            .source(key.$1);
        return source.artistAlbums(key.$2);
      }, retry: serverRetry);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albums = ref.watch(ArtistPage.albums((serverId, artistId)));
    return Scaffold(
      appBar: MuseGlassAppBar(title: Text(name)),
      body: Padding(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight,
        ),
        child: albums.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => _ServerError(
            message: error is MusicSourceException
                ? error.message
                : '读取失败：$error',
            onRetry: () =>
                ref.invalidate(ArtistPage.albums((serverId, artistId))),
          ),
          data: (albums) {
            if (albums.isEmpty) {
              return const Center(child: Text('这位艺人还没有专辑'));
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                for (final album in albums)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _AlbumTile(
                      serverId: serverId,
                      album: album,
                      wide: true,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 最近添加里的一张专辑：封面在上面，名字与艺人在下面。
class _AlbumTile extends StatelessWidget {
  const _AlbumTile({
    required this.serverId,
    required this.album,
    this.wide = false,
  });

  final String serverId;
  final Album album;

  /// 在艺人页里横着排一行：封面在左，文字在右。
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final cover = _CollectionCover(
      serverId: serverId,
      coverId: album.coverId,
      size: wide ? 72 : 132,
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          album.name,
          maxLines: wide ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.bodyMedium,
        ),
        if (album.artist != null)
          Text(
            album.artist!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodySmall,
          ),
      ],
    );
    void onTap() => context.push(
      '/server/$serverId/album/${Uri.encodeComponent(album.id)}',
    );
    final semantics = Semantics(
      button: true,
      label: [album.name, if (album.artist != null) album.artist!].join('，'),
      child: ExcludeSemantics(
        child: wide
            ? InkWell(
                onTap: onTap,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    cover,
                    const SizedBox(width: 12),
                    Expanded(child: text),
                  ],
                ),
              )
            : SizedBox(
                width: 132,
                child: InkWell(
                  onTap: onTap,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [cover, const SizedBox(height: 6), text],
                  ),
                ),
              ),
      ),
    );
    return semantics;
  }
}

/// 远端封面：来源加载好了就有图，没有就占位。
class _CollectionCover extends ConsumerWidget {
  const _CollectionCover({
    required this.serverId,
    required this.coverId,
    required this.size,
  });

  final String serverId;
  final String? coverId;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(serverSourcesProvider)[serverId];
    final uri = coverId == null
        ? null
        : source?.coverUri(coverId, size: size > 200 ? 1024 : 600);
    final scheme = Theme.of(context).colorScheme;
    final placeholder = Container(
      width: size,
      height: size,
      color: Color.alphaBlend(
        scheme.primary.withValues(alpha: 0.12),
        scheme.surface,
      ),
      child: Icon(Icons.album, size: size / 3, color: scheme.primary),
    );
    return Semantics(
      image: true,
      label: '封面',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: uri == null
            ? placeholder
            : Image.network(
                uri.toString(),
                width: size,
                height: size,
                fit: BoxFit.cover,
                cacheWidth: size > 200 ? 1024 : 600,
                errorBuilder: (context, error, stackTrace) => placeholder,
              ),
      ),
    );
  }
}

/// 远端曲目的一行：序号（或专辑封面小图）、标题、时长；点它就把所在的列表设为队列。
class _RemoteTrackTile extends ConsumerWidget {
  const _RemoteTrackTile({
    required this.track,
    required this.queue,
    this.index,
  });

  final Track track;
  final List<Track> queue;

  /// 在专辑或歌单里显示序号；搜索结果里不显示。
  final int? index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(depsProvider).player;
    final current =
        (ref.watch(playerSnapshotProvider).value ?? PlayerSnapshot.empty)
            .current;
    final playing = current?.id == track.id;
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: index == null
          ? const SizedBox(width: 24, child: Icon(Icons.music_note))
          : SizedBox(
              width: 24,
              child: Center(
                child: playing
                    ? Icon(
                        Icons.graphic_eq,
                        color: scheme.primary,
                        semanticLabel: '正在播放',
                      )
                    : Text('${index! + 1}', style: textTheme.bodyMedium),
              ),
            ),
      title: Text(
        track.displayTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: track.artist == null
          ? null
          : Text(track.artist!, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: track.duration == null
          ? null
          : Text(_minutes(track.duration!), style: textTheme.bodySmall),
      onTap: () => player.setTracks(queue, startIndex: queue.indexOf(track)),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Text(title, style: textTheme.titleMedium),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
    );
  }
}

/// 读不到时说明原因，并给「重试」；读屏能播报。
class _ServerError extends StatelessWidget {
  const _ServerError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: onRetry, child: const Text('重试')),
            ],
          ),
        ),
      ),
    );
  }
}

String _minutes(Duration duration) {
  final total = duration.inSeconds;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  if (hours > 0) {
    return '$hours 小时 $minutes 分';
  }
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
