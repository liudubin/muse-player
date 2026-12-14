import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/track.dart';
import '../features/settings/server_providers.dart';

/// 封面。本地曲目读缓存文件；远端曲目用服务器给的地址（来源已经加载时才有）；
/// 都没有就给一张按曲目稳定取色的占位。
/// [heroTag] 相同的两处封面之间会做原地放大的过渡。
class CoverArt extends ConsumerWidget {
  const CoverArt({
    super.key,
    required this.track,
    this.size = 48,
    this.fill = false,
    this.borderRadius = 8,
    this.heroTag,
    this.elevation = 0,
  });

  final Track track;
  final double size;

  /// 撑满父容器而不是固定 size；全屏页的背景用。
  final bool fill;
  final double borderRadius;
  final String? heroTag;

  /// 全屏播放页的大封面投一点阴影，其余地方不投，避免到处都是浮起的卡片。
  final double elevation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 远端曲目的封面引用要由它所属服务器的来源换成地址；来源加载好了这里会重建。
    final sources = ref.watch(serverSourcesProvider);
    final coverPath = track.coverPath;
    final remote =
        track.id.kind == SourceKind.subsonic ||
        track.id.kind == SourceKind.jellyfin;
    final ImageProvider? provider;
    if (coverPath == null) {
      provider = null;
    } else if (remote) {
      final uri = sources[track.id.sourceId]?.coverUri(
        coverPath,
        size: size > 200 ? 1024 : 600,
      );
      provider = uri == null ? null : NetworkImage(uri.toString());
    } else {
      provider = FileImage(File(coverPath));
    }
    final image = provider == null
        ? _PlaceholderCover(track: track)
        : Image(
            // 列表里的缩略图不需要原图那么大的解码尺寸；fill 模式要原图。
            image: ResizeImage(
              provider,
              width: fill ? 2048 : (size > 200 ? 1024 : 256),
            ),
            // fill 模式不约束尺寸，由父容器撑满；列表里按 size 方形。
            width: fill ? null : size,
            height: fill ? null : size,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) =>
                _PlaceholderCover(track: track),
          );
    // fill 模式：不约束尺寸，由父容器决定——给全屏页的模糊背景用。
    if (fill) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: image,
      );
    }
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
