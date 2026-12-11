import 'package:material_ui/material_ui.dart';

import '../../audio/player_controller.dart';
import '../../domain/track.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/tap_icon.dart';

/// 以底部弹层打开播放队列。
Future<void> showQueuePage(
  BuildContext context,
  PlayerController controller,
  PlayerSnapshot snapshot,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => FractionallySizedBox(
      heightFactor: 0.78,
      child: QueueSheet(controller: controller, initialSnapshot: snapshot),
    ),
  );
}

/// 播放队列：点一首就播，长按拖动排序，右侧移除。
class QueueSheet extends StatefulWidget {
  const QueueSheet({
    super.key,
    required this.controller,
    required this.initialSnapshot,
  });

  final PlayerController controller;
  final PlayerSnapshot initialSnapshot;

  @override
  State<QueueSheet> createState() => _QueueSheetState();
}

class _QueueSheetState extends State<QueueSheet> {
  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return StreamBuilder<PlayerSnapshot>(
      stream: widget.controller.snapshots,
      initialData: widget.initialSnapshot,
      builder: (context, async) {
        final snapshot = async.data ?? widget.initialSnapshot;
        final keys = snapshot.queue.items;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '接下来播放',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (keys.isNotEmpty)
                      TapIcon(
                        icon: Icons.clear_all,
                        label: '清空队列',
                        onPressed: widget.controller.clear,
                      ),
                  ],
                ),
              ),
              if (keys.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('队列是空的。去资料库点一首歌。', style: TextStyle(height: 1.5)),
                )
              else
                Expanded(
                  child: ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    itemCount: keys.length,
                    // Flutter 已经把「拖到下方时多算一位」调整过了，直接用新位置。
                    onReorderItem: (oldIndex, newIndex) =>
                        widget.controller.move(oldIndex, newIndex),
                    proxyDecorator: (child, index, animation) => Material(
                      elevation: 4,
                      color: Theme.of(context).colorScheme.surface,
                      child: child,
                    ),
                    itemBuilder: (context, index) {
                      final track = snapshot.tracks[keys[index]];
                      if (track == null) {
                        return SizedBox.shrink(key: ValueKey('missing-$index'));
                      }
                      final current = index == snapshot.queue.index;
                      return _QueueTile(
                        key: ValueKey(track.id.key),
                        index: index,
                        track: track,
                        current: current,
                        playing:
                            current &&
                            snapshot.playing &&
                            !snapshot.isStoppedAtEnd,
                        onTap: () => widget.controller.playAt(index),
                        onRemove: () => widget.controller.removeAt(index),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({
    super.key,
    required this.index,
    required this.track,
    required this.current,
    required this.playing,
    required this.onTap,
    required this.onRemove,
  });

  final int index;
  final Track track;
  final bool current;
  final bool playing;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final titleStyle = Theme.of(context).listTileTheme.titleTextStyle?.copyWith(
      color: current ? scheme.primary : null,
      fontWeight: current ? FontWeight.w600 : null,
    );
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: SizedBox(
        width: 44,
        child: current
            ? Icon(
                Icons.graphic_eq,
                color: scheme.primary,
                semanticLabel: '正在播放',
              )
            : CoverArt(track: track, size: 40, borderRadius: 4),
      ),
      title: Text(
        track.displayTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: titleStyle,
      ),
      subtitle: Text(
        track.displayArtist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (playing)
            Icon(
              Icons.volume_up_outlined,
              size: 18,
              color: scheme.primary,
              semanticLabel: '正在播放',
            ),
          // 长按把手会成为一个带长按动作的节点：把名字和动作合并到同一个节点上。
          MergeSemantics(
            child: Semantics(
              label: '拖动排序',
              child: ReorderableDragStartListener(
                index: index,
                child: Tooltip(
                  message: '拖动排序',
                  child: Icon(
                    Icons.drag_handle,
                    color: scheme.onSurface.withValues(alpha: 0.45),
                  ),
                ),
              ),
            ),
          ),
          TapIcon(
            icon: Icons.close,
            label: '从队列移除',
            size: 20,
            onPressed: onRemove,
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}
