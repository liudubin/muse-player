import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../domain/server.dart';
import '../../domain/track.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/glass.dart';
import '../../widgets/muse_mark.dart';
import '../../widgets/pressable.dart';
import '../../widgets/row_menu.dart';
import '../../widgets/tap_icon.dart';
import '../settings/server_providers.dart';
import 'tag_editor.dart';

enum _LibraryMenu { addFolder, scan, manageFolders }

const _libraryMenu = <PopupMenuEntry<_LibraryMenu>>[
  PopupMenuItem(value: _LibraryMenu.addFolder, child: Text('添加文件夹')),
  PopupMenuItem(value: _LibraryMenu.scan, child: Text('重新扫描曲库')),
  PopupMenuItem(value: _LibraryMenu.manageFolders, child: Text('管理文件夹')),
];

/// 资料库：所有歌曲按歌手、专辑、音轨号排列；添加文件夹、重新扫描、管理文件夹都在右上角。
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  @override
  Widget build(BuildContext context) {
    // 操作结果用提示条说一声，成功和失败都只出现一次。
    ref.listen<LibraryActionState>(libraryActionProvider, (previous, next) {
      final message = next.message;
      if (message != null && message != previous?.message) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
      }
    });
    final action = ref.watch(libraryActionProvider);
    final tracks = ref.watch(tracksProvider);

    return Scaffold(
      // 页首是玻璃：正文延伸到页首下方，列表从玻璃下方滚过。
      extendBodyBehindAppBar: true,
      appBar: MuseGlassAppBar(
        // 像网易云首页：左边是标志，标题紧挨着靠左，不居中。
        // 标志放进 title 的 Row 里而不是 leading 槽：leading 槽有隐式的 56 宽约束，
        // 塞一个带 Padding 的 widget 会把整行高度算塌（截图整页空白）。
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MuseMark(size: 28),
            SizedBox(width: 10),
            Text('资料库'),
          ],
        ),
        centerTitle: false,
        actions: [
          TapIcon(
            icon: Icons.folder_open,
            label: '管理文件夹',
            onPressed: action.busy ? null : () => _manageFolders(context),
          ),
          Builder(
            builder: (context) => TapIcon(
              icon: Icons.more_vert,
              label: '更多操作',
              onPressed: action.busy
                  ? null
                  : () async {
                      final item = await showMenuBelow<_LibraryMenu>(
                        context: context,
                        items: _libraryMenu,
                      );
                      if (item == null || !context.mounted) {
                        return;
                      }
                      switch (item) {
                        case _LibraryMenu.addFolder:
                          _addFolder();
                        case _LibraryMenu.scan:
                          ref.read(libraryActionProvider.notifier).scanAll();
                        case _LibraryMenu.manageFolders:
                          _manageFolders(context);
                      }
                    },
            ),
          ),
        ],
      ),
      body: Padding(
        // 玻璃页首下方留出滚动起点。
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight,
        ),
        child: Column(
          children: [
            if (action.busy) const LinearProgressIndicator(minHeight: 3),
            // 添加了服务器才有这一排；点一台就进去浏览。
            const _RecentShelf(),
            const _ServerShelf(),
            Expanded(
              child: tracks.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, stackTrace) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('曲库读取失败：$error', textAlign: TextAlign.center),
                  ),
                ),
                data: (tracks) {
                  if (tracks.isEmpty) {
                    return _EmptyLibrary(
                      busy: action.busy,
                      onAddFolder: _addFolder,
                      onScan: () =>
                          ref.read(libraryActionProvider.notifier).scanAll(),
                    );
                  }
                  return ListView.separated(
                    itemCount: tracks.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 1, indent: 76),
                    itemBuilder: (context, index) => _TrackTile(
                      track: tracks[index],
                      onPlay: () => _play(tracks, index),
                      onPlayNext: () =>
                          ref.read(depsProvider).player.playNext(tracks[index]),
                      onEditTags: () =>
                          showTagEditor(context, ref, tracks[index]),
                      onAddToQueue: () => ref
                          .read(depsProvider)
                          .player
                          .addToQueue(tracks[index]),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _play(List<Track> tracks, int index) {
    ref.read(depsProvider).player.setTracks(tracks, startIndex: index);
  }

  Future<void> _addFolder() async {
    final picked = await FilePicker.pickDirectory();
    if (picked == null || !mounted) {
      return;
    }
    ref.read(libraryActionProvider.notifier).addFolder(picked.toFilePath());
  }

  Future<void> _manageFolders(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => const _FolderSheet(),
    );
  }
}

enum _TrackMenu { playNext, addToQueue, editTags }

const _trackMenu = <PopupMenuEntry<_TrackMenu>>[
  PopupMenuItem(value: _TrackMenu.playNext, child: Text('下一首播放')),
  PopupMenuItem(value: _TrackMenu.addToQueue, child: Text('加入队列')),
  PopupMenuItem(value: _TrackMenu.editTags, child: Text('编辑信息')),
];

/// 资料库顶部的一排服务器：添加了才有。每台一张小卡片，点进去浏览。
/// 「最近在听」：一排带封面的大卡片，横向滚动。
///
/// 参考网易云首页的「每日推荐」——内容页的入口是卡片不是列表行。
/// 按 lastPlayedAt 排，没听过的（或不够 4 首）就不显示这一块，不硬凑。
class _RecentShelf extends ConsumerWidget {
  const _RecentShelf();

  static const _cardWidth = 140.0;
  static const _cardHeight = 176.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(tracksProvider).value ?? const <Track>[];
    final recent = [
      for (final t in tracks)
        if (t.lastPlayedAt != null) t,
    ]..sort((a, b) => b.lastPlayedAt!.compareTo(a.lastPlayedAt!));
    if (recent.length < 4) return const SizedBox(width: 0, height: 0);
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Text(
            '最近在听',
            style: textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
        ),
        SizedBox(
          height: _cardHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: recent.length > 8 ? 8 : recent.length,
            separatorBuilder: (context, index) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final track = recent[index];
              return _RecentCard(track: track, width: _cardWidth);
            },
          ),
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}

class _RecentCard extends ConsumerWidget {
  const _RecentCard({required this.track, required this.width});

  final Track track;
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return MusePressable(
      onPressed: () => ref
          .read(depsProvider)
          .player
          .setTracks([track], startIndex: 0),
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: CoverArt(track: track, size: width, borderRadius: 0),
            ),
            const SizedBox(height: 8),
            Text(
              track.title,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              track.artist ?? '',
              style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _ServerShelf extends ConsumerWidget {
  const _ServerShelf();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servers = ref.watch(serversProvider).value ?? const <ServerConfig>[];
    if (servers.isEmpty) {
      return const SizedBox(width: 0, height: 0);
    }
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text('服务器', style: textTheme.titleSmall),
        ),
        SizedBox(
          height: 64,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: servers.length,
            separatorBuilder: (context, index) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final server = servers[index];
              return ActionChip(
                avatar: const Icon(Icons.dns_outlined, size: 18),
                label: Text(server.name),
                // 同一对象一个说法：卡片上的说明就是设置页里的那一行。
                tooltip: server.subtitle,
                onPressed: () => context.push('/server/${server.id}'),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}

class _TrackTile extends StatelessWidget {
  const _TrackTile({
    required this.track,
    required this.onPlay,
    required this.onPlayNext,
    required this.onAddToQueue,
    required this.onEditTags,
  });

  final Track track;
  final VoidCallback onPlay;
  final VoidCallback onPlayNext;
  final VoidCallback onAddToQueue;
  final VoidCallback onEditTags;

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final subtitle = [
      track.displayArtist,
      if (track.album != null) track.album!,
    ].join(' · ');
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: CoverArt(track: track, size: 44, borderRadius: 6),
      title: Text(
        track.displayTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (track.duration != null)
            Text(
              _format(track.duration!),
              style: TextStyle(fontSize: 12, color: secondary),
            ),
          Builder(
            builder: (context) => TapIcon(
              icon: Icons.more_horiz,
              label: '「${track.displayTitle}」的更多操作',
              size: 22,
              onPressed: () async {
                final item = await showMenuBelow<_TrackMenu>(
                  context: context,
                  items: _trackMenu,
                );
                if (item == null) {
                  return;
                }
                switch (item) {
                  case _TrackMenu.playNext:
                    onPlayNext();
                  case _TrackMenu.addToQueue:
                    onAddToQueue();
                  case _TrackMenu.editTags:
                    onEditTags();
                }
              },
            ),
          ),
        ],
      ),
      onTap: onPlay,
    );
  }
}

String _format(Duration duration) {
  return '${duration.inMinutes}:${duration.inSeconds.remainder(60).toString().padLeft(2, '0')}';
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({
    required this.busy,
    required this.onAddFolder,
    required this.onScan,
  });

  final bool busy;
  final VoidCallback onAddFolder;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '还没有歌曲',
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '三种方式把歌放进 Muse：\n'
              '1. 添加一个文件夹，Muse 会整理里面的歌。\n'
              '2. 在「文件」App 里把歌放进 Muse 的 Imported 文件夹。\n'
              '3. 在其它 App 里选中歌曲，选「用 Muse 打开」。',
              style: textTheme.bodyMedium?.copyWith(height: 1.7),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: busy ? null : onAddFolder,
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('添加文件夹'),
            ),
            TextButton(
              onPressed: busy ? null : onScan,
              child: const Text('我已经放好歌了，重新扫描'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 文件夹管理：列出已登记的文件夹，不可访问的提示重新选择，可移除。
class _FolderSheet extends ConsumerWidget {
  const _FolderSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folders = ref.watch(foldersProvider);
    final action = ref.watch(libraryActionProvider);
    final textTheme = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '文件夹',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: action.busy
                      ? null
                      : () async {
                          final picked = await FilePicker.pickDirectory();
                          if (picked != null && ref.context.mounted) {
                            ref
                                .read(libraryActionProvider.notifier)
                                .addFolder(picked.toFilePath());
                          }
                        },
                  icon: const Icon(Icons.add),
                  label: const Text('添加'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            folders.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(16),
                child: CircularProgressIndicator(),
              ),
              error: (error, stackTrace) => Text('读取失败：$error'),
              data: (folders) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final folder in folders)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        folder.rootPath == null
                            ? Icons.folder_off_outlined
                            : Icons.folder_outlined,
                      ),
                      title: Text(folder.displayName),
                      subtitle: Text(
                        folder.isBuiltIn
                            ? '「用 Muse 打开」和手动放进来的歌都在这里'
                            : (folder.rootPath == null
                                  ? '访问不了这个文件夹了，请移除后重新添加'
                                  : '上次整理：${_when(folder.lastScanAt)}'),
                      ),
                      trailing: folder.isBuiltIn
                          ? null
                          : TapIcon(
                              icon: Icons.delete_outline,
                              label: '移除文件夹「${folder.displayName}」',
                              onPressed: action.busy
                                  ? null
                                  : () => ref
                                        .read(libraryActionProvider.notifier)
                                        .removeFolder(folder.id),
                            ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _when(DateTime? time) {
  if (time == null) {
    return '还没整理过';
  }
  final now = DateTime.now();
  final difference = now.difference(time);
  if (difference.inMinutes < 1) {
    return '刚刚';
  }
  if (difference.inHours < 1) {
    return '${difference.inMinutes} 分钟前';
  }
  if (difference.inDays < 1) {
    return '${difference.inHours} 小时前';
  }
  return '${time.year}-${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')}';
}
