import 'package:material_ui/material_ui.dart';

import 'glass.dart';

/// 一排横向滚动的大卡片，上面一个粗黑段标题。
///
/// 资料库的「最近在听」、电台的「我的电台」、歌单页的「歌单」都用它——
/// 内容页的入口是卡片不是列表行（参考网易云首页的「每日推荐」「排行榜」）。
/// 卡片本身由调用方给：封面、文字、点击，这里只管标题、间距和滚动。
class CardShelf extends StatelessWidget {
  const CardShelf({
    super.key,
    required this.title,
    required this.children,
    // 196 是封面卡本身；外面还包了一层玻璃（Padding 4 + 边框），再留 8。
    this.height = 204,
    this.leading,
  });

  final String title;
  final List<Widget> children;

  /// 整条货架的高度，卡片自己撑满。
  final double height;

  /// 标题右边的动作（比如「全部」）。
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    if (children.isEmpty) return const SizedBox(width: 0, height: 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              ?leading,
            ],
          ),
        ),
        SizedBox(
          height: height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: children.length,
            separatorBuilder: (context, index) => const SizedBox(width: 12),
            itemBuilder: (context, index) => children[index],
          ),
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}

/// 货架上的一张卡：方形封面 + 标题 + 副标题。
///
/// 封面用 [cover]（任意 widget，通常是 `CoverArt` 或色块），下面两行字；
/// 宽 140、高 196——封面 140 + 间距 8 + 两行文字（22 + 20）+ 余量。
/// 196 时文字不溢出；176 会溢出 18 像素。
class ShelfCard extends StatelessWidget {
  const ShelfCard({
    super.key,
    required this.cover,
    required this.title,
    this.subtitle,
    this.onTap,
    this.width = 140,
    this.onLongPress,
  });

  final Widget cover;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double width;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final sub = subtitle;
    return _Pressable(
      onTap: onTap,
      onLongPress: onLongPress,
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MuseGlass(
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: cover,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (sub != null && sub.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                sub,
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 轻量按压：不用 MusePressable 是因为它要一个 BuildContext 去读动效偏好，
/// 而 ShelfCard 在 ListView 里重建频繁——这里只用 GestureDetector 的原生反馈。
class _Pressable extends StatelessWidget {
  const _Pressable({required this.child, this.onTap, this.onLongPress});

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: child,
    );
  }
}
