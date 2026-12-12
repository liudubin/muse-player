import 'package:material_ui/material_ui.dart';

import '../../audio/player_controller.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/tap_icon.dart';
import 'now_playing_page.dart';

/// 底部导航上方的迷你播放条。封面与全屏播放页共享同一个过渡标识。
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({
    super.key,
    required this.controller,
    required this.snapshot,
    required this.onOpen,
  });

  final PlayerController controller;
  final PlayerSnapshot snapshot;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final track = snapshot.current;
    if (track == null) {
      return const SizedBox.shrink();
    }
    final total = track.duration?.inMilliseconds.toDouble() ?? 0;
    final progress = total <= 0
        ? 0.0
        : (snapshot.position.inMilliseconds / total).clamp(0.0, 1.0);
    final playing = snapshot.playing && !snapshot.isStoppedAtEnd;
    final scheme = Theme.of(context).colorScheme;
    // 玻璃底壳提供表面；这里透明，让液态玻璃透出来。
    return Material(
      color: Colors.transparent,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 顶上那条是真实的播放进度；直播没有进度，就不画。
          if (track.duration != null)
            SizedBox(
              height: 2,
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 2,
                backgroundColor: scheme.onSurface.withValues(alpha: 0.08),
              ),
            ),
          Semantics(
            label: '正在播放：${track.displayTitle}，${track.displayArtist}。点按打开播放页',
            button: true,
            child: InkWell(
              onTap: onOpen,
              child: SizedBox(
                height: 64,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                  child: Row(
                    children: [
                      CoverArt(
                        track: track,
                        size: 44,
                        borderRadius: 6,
                        heroTag: coverHeroTag(track),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track.displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyLarge,
                            ),
                            Text(
                              track.displayArtist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      TapIcon(
                        icon: playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        label: playing ? '暂停' : '播放',
                        size: 30,
                        onPressed: controller.toggle,
                      ),
                      TapIcon(
                        icon: Icons.skip_next_rounded,
                        label: '下一首',
                        size: 28,
                        onPressed: controller.next,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
