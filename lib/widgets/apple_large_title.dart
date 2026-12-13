import 'package:flutter/material.dart';

/// 苹果的大标题页首：纯色、34pt 标题靠左，滚动时收成 17pt 居中。
///
/// 和 [MuseGlassAppBar] 的区别：
/// - 玻璃是给内容滚过下方用的（资料库、电台、播放列表）；
///   设置、表单这类分组列表，苹果自己用的是纯色大标题，内容不滚过页首。
/// - 没有材质、没有高光、没有底边——就是背景色本身。
///
/// 用法：`slivers: [const AppleLargeTitle('设置'), ...]` 放进 `CustomScrollView`。
class AppleLargeTitle extends StatelessWidget {
  const AppleLargeTitle(this.title, {super.key, this.actions});

  final String title;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SliverAppBar.large(
      title: Text(title),
      actions: actions,
      backgroundColor: scheme.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      pinned: true,
      floating: false,
      stretch: false,
      toolbarHeight: kToolbarHeight,
      expandedHeight: 96,
      titleTextStyle: Theme.of(context).textTheme.titleMedium?.copyWith(
        color: scheme.onSurface,
      ),
      largeTitleTextStyle: Theme.of(context).textTheme.displayLarge?.copyWith(
        color: scheme.onSurface,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}
