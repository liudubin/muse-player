import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// 液态玻璃表面：背景模糊叠一层带底色色相的薄雾，顶部一道定向高光，边缘亮暗过渡。
///
/// **所有表面都是玻璃**：导航栏、页首、封面卡片、分组卡、按钮透镜、歌词 pill。
/// 用户明确要「所有都是玻璃效果」——之前「只到结构层」的非目标已作废。
/// 背景模糊只在 iOS 上启用；其余平台（含测试环境）退化为纯薄雾——
/// 视觉断言只看薄雾、高光与文字，不依赖模糊效果。
///
/// 薄雾不是纯白：取页面底色的色相再提亮，这样玻璃和页面是同一种"材质"，
/// 不会像贴了一块冷白的纸。高光只在顶部：光从上方来，底边留一道暗边收住。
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
    final base = scheme.surface;
    final hsl = HSLColor.fromColor(base);

    // 薄雾：底色提亮到接近白（浅色）或压暗到接近黑（深色），保留色相。
    final mist = HSLColor.fromAHSL(
      1,
      hsl.hue,
      (hsl.saturation * 0.6).clamp(0.0, 0.25),
      dark ? 0.10 : 0.97,
    ).toColor();
    // 顶部高光：与薄雾同色相，再亮一档；深色下用一点冷白，浅色下几乎纯白。
    final highlight = HSLColor.fromAHSL(
      1,
      hsl.hue,
      hsl.saturation * 0.3,
      dark ? 0.55 : 1.0,
    ).toColor();
    // 底边收光：比薄雾暗一档，让玻璃有厚度。
    final shade = HSLColor.fromAHSL(
      1,
      hsl.hue,
      hsl.saturation * 0.5,
      dark ? 0.04 : 0.88,
    ).toColor();

    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          // 薄雾要淡：浓了就是一块实色纸，看不出底下有东西。
          // 真玻璃是「透」——底下的颜色要能流动过来，只靠模糊和高光边认出它是一片玻璃。
          stops: const [0, 0.08, 0.5, 1],
          colors: [
            highlight.withValues(alpha: dark ? 0.22 : 0.60),
            mist.withValues(alpha: dark ? 0.30 : 0.28),
            mist.withValues(alpha: dark ? 0.26 : 0.22),
            shade.withValues(alpha: dark ? 0.32 : 0.30),
          ],
        ),
        border: Border.all(
          color: highlight.withValues(alpha: dark ? 0.28 : 0.55),
          width: 1,
        ),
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
  const MuseGlassAppBar({
    super.key,
    this.title,
    this.actions,
    this.bottom,
    this.leading,
    this.centerTitle = true,
    this.titleSpacing,
  });

  final Widget? title;
  final Widget? leading;

  /// 资料库页顶是「标志 + 标题」靠左（像网易云的 logo 位），其它页居中。
  final bool centerTitle;

  /// 标题离左边缘的距离；靠左的页传 16 和正文对齐。
  final double? titleSpacing;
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
        leading: leading,
        centerTitle: centerTitle,
        titleSpacing: titleSpacing ?? (leading == null ? null : 8),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
    );
  }
}

/// 让 ListView 最后一项不被玻璃底栏盖住的下边距（导航胶囊 + 迷你条的估算高度）。
const kGlassBottomInset = 150.0;
