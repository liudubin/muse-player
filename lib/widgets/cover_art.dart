import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../domain/track.dart';

/// 封面。有缓存文件就显示图片，没有就给一张按曲目稳定取色的占位。
/// [heroTag] 相同的两处封面之间会做原地放大的过渡。
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.track,
    this.size = 48,
    this.borderRadius = 8,
    this.heroTag,
    this.elevation = 0,
  });

  final Track track;
  final double size;
  final double borderRadius;
  final String? heroTag;

  /// 全屏播放页的大封面投一点阴影，其余地方不投，避免到处都是浮起的卡片。
  final double elevation;

  @override
  Widget build(BuildContext context) {
    final coverPath = track.coverPath;
    final image = coverPath == null
        ? _PlaceholderCover(track: track)
        : Image.file(
            File(coverPath),
            width: size,
            height: size,
            fit: BoxFit.cover,
            // 列表里的缩略图不需要原图那么大的解码尺寸。
            cacheWidth: size > 200 ? 1024 : 256,
            errorBuilder: (context, error, stackTrace) =>
                _PlaceholderCover(track: track),
          );
    final squared = SizedBox(width: size, height: size, child: image);
    final clipped = ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: squared,
    );
    final surface = elevation > 0
        ? Material(
            elevation: elevation,
            borderRadius: BorderRadius.circular(borderRadius),
            clipBehavior: Clip.antiAlias,
            child: clipped,
          )
        : clipped;
    final tag = heroTag;
    return Semantics(
      image: true,
      label: '封面：${track.album ?? track.displayTitle}',
      child: tag == null ? surface : Hero(tag: tag, child: surface),
    );
  }
}

/// 没有封面时的底图：按曲目标识在两种低饱和色里稳定选一个，压一个音符图标。
class _PlaceholderCover extends StatelessWidget {
  const _PlaceholderCover({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final hash = track.id.key.runes.fold<int>(
      0,
      (sum, rune) => (sum + rune) % 997,
    );
    final tint = hash.isEven ? scheme.primary : scheme.onSurface;
    return Container(
      width: double.infinity,
      height: double.infinity,
      color: Color.alphaBlend(
        tint.withValues(alpha: dark ? 0.16 : 0.10),
        scheme.surface,
      ),
      child: Icon(
        Icons.music_note,
        size: 22,
        color: tint.withValues(alpha: dark ? 0.9 : 0.75),
      ),
    );
  }
}
