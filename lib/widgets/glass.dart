import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// 液态玻璃表面：背景模糊叠半透明薄雾，一圈高光描边。
///
/// 只用于结构层（底部导航、迷你条、页首），正文卡片不玻璃化。
/// 背景模糊只在 iOS 上启用；其余平台（含测试环境）退化为纯薄雾——
/// 视觉断言只看薄雾、描边与文字，不依赖模糊效果。
class MuseGlass extends StatelessWidget {
  const MuseGlass({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.padding,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    // 薄雾：浅色偏白、深色偏黑。透明度以「模糊后的背景透得出来、文字对比度仍够」为准——
    // 浅色页面本身就是暖白，薄雾太厚会糊成一块白板，看不出玻璃。
    final mist = (dark ? scheme.surface : Colors.white).withValues(
      alpha: dark ? 0.60 : 0.38,
    );
    // 高光描边：浅色下白描边叠白雾等于没有，改用正文次级色压一档（与分隔线同源）；
    // 深色下一圈淡淡的白边就够了。
    final highlight = (dark ? Colors.white : scheme.onSurface).withValues(
      alpha: dark ? 0.12 : 0.14,
    );
    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        color: mist,
        borderRadius: borderRadius,
        border: Border.all(color: highlight, width: 1),
      ),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
    final blurred = BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
      child: decorated,
    );
    if (borderRadius == BorderRadius.zero) {
      return ClipRect(child: blurred);
    }
    return ClipRRect(borderRadius: borderRadius, child: blurred);
  }

  /// 背景模糊是否在当前平台启用（决定外壳要不要给内容留出玻璃下方的滚动空间）。
  static bool get blurEnabled =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
}

/// 页首：玻璃表面上的应用栏。页面用 `extendBodyBehindAppBar: true` 并给正文留出
/// 「安全区 + 工具栏」的顶部内边距，内容就会从玻璃页首下方滚过。
class MuseGlassAppBar extends StatelessWidget implements PreferredSizeWidget {
  const MuseGlassAppBar({super.key, this.title, this.actions, this.bottom});

  final Widget? title;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    return MuseGlass(
      child: AppBar(
        title: title,
        actions: actions,
        bottom: bottom,
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
    );
  }
}

/// 让 ListView 最后一项不被玻璃底栏盖住的下边距（导航胶囊 + 迷你条的估算高度）。
const kGlassBottomInset = 150.0;
