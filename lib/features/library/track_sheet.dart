import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/track.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';

/// 曲目的操作面板：从底部弹出，顶上是封面与曲名，下面是一列动作。
///
/// 参考开源播放器 sylvakru 的长按菜单（Apache-2.0）：它把「立即播放 / 下一首 /
/// 加入队列 / 加入歌单 / 转到艺人 / 转到专辑 / 歌曲信息」收在一个底部弹层里，
/// 比三个点的弹出菜单能装更多、也好点——拇指够得着。
/// Muse 不做「移动到顶部」「删除」：本地文件不删，队列顺序在队列页改。
Future<void> showTrackSheet(
  BuildContext context, {
  required Track track,
  required VoidCallback onPlayNow,
  required VoidCallback onPlayNext,
  required VoidCallback onAddToQueue,
  VoidCallback? onAddToPlaylist,
  VoidCallback? onGoToArtist,
  VoidCallback? onGoToAlbum,
  VoidCallback? onEditTags,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SheetHeader(track: track),
          const Divider(height: 1),
          _SheetAction(
            icon: Icons.play_arrow_rounded,
            label: '立即播放',
            onTap: () {
              Navigator.of(context).maybePop();
              onPlayNow();
            },
          ),
          _SheetAction(
            icon: Icons.playlist_play_rounded,
            label: '下一首播放',
            onTap: () {
              Navigator.of(context).maybePop();
              onPlayNext();
            },
          ),
          _SheetAction(
            icon: Icons.queue_music_rounded,
            label: '加入队列',
            onTap: () {
              Navigator.of(context).maybePop();
              onAddToQueue();
            },
          ),
          if (onAddToPlaylist != null)
            _SheetAction(
              icon: Icons.playlist_add_rounded,
              label: '加入歌单',
              onTap: () {
                Navigator.of(context).maybePop();
                onAddToPlaylist();
              },
            ),
          if (onGoToArtist != null)
            _SheetAction(
              icon: Icons.person_rounded,
              label: '转到艺人',
              onTap: () {
                Navigator.of(context).maybePop();
                onGoToArtist();
              },
            ),
          if (onGoToAlbum != null)
            _SheetAction(
              icon: Icons.album_rounded,
              label: '转到专辑',
              onTap: () {
                Navigator.of(context).maybePop();
                onGoToAlbum();
              },
            ),
          if (onEditTags != null)
            _SheetAction(
              icon: Icons.edit_outlined,
              label: '编辑信息',
              onTap: () {
                Navigator.of(context).maybePop();
                onEditTags();
              },
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

/// 顶部：封面 + 曲名 + 艺人·专辑，一眼知道在操作哪首。
class _SheetHeader extends ConsumerWidget {
  const _SheetHeader({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final subtitle = [
      track.artist,
      track.album,
    ].where((s) => s != null && s.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Row(
        children: [
          Semantics(
            label: '封面',
            image: true,
            child: CoverArt(track: track, size: 52, borderRadius: 8),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track.displayTitle,
                  style: textTheme.titleSmall,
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
        ],
      ),
    );
  }
}

/// 一行动作：图标 + 文字，整行可点，44pt 高。
class _SheetAction extends StatelessWidget {
  const _SheetAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return MusePressable(
      onPressed: onTap,
      child: Semantics(
        button: true,
        label: label,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          child: Row(
            children: [
              Icon(icon, size: 22, color: scheme.onSurfaceVariant),
              const SizedBox(width: 16),
              Text(label, style: textTheme.bodyLarge),
            ],
          ),
        ),
      ),
    );
  }
}
