import 'package:material_ui/material_ui.dart';

import '../app/appearance.dart';

/// 苹果的分组列表：灰底上一张张白色圆角卡片，段标题在卡片左上方用小字灰。
///
/// iOS 设置、音乐、备忘录都是这个结构。和 Material 的区别：
/// - 卡片是 10pt 圆角，不是 Material 的 4/12/28
/// - 卡片之间隔 24pt（一个大格），不是 8
/// - 段标题是 Footnote 13pt 大写灰，缩进到卡片内 16pt，不是 titleSmall
/// - 行高 44pt，分隔线从文字起点开始（缩进 leading 之后），不贯穿到左边缘
/// - 卡片底色是 secondarySystemGroupedBackground，页底是 systemGroupedBackground
class AppleGroup extends StatelessWidget {
  const AppleGroup({super.key, required this.children, this.footer});

  final List<Widget> children;

  /// 卡片下方的说明文字（Footnote，灰色，缩进 16）。
  final String? footer;

  static const radius = 10.0;
  static const gap = 16.0;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? MusePalette.dark
        : MusePalette.light;
    return Padding(
      // 左右 16 是 iOS 的页边距；上下各半个 gap，两张卡片之间就是 16。
      padding: const EdgeInsets.fromLTRB(16, gap / 2, 16, gap / 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: Material(
              color: palette.groupedSurface,
              child: Column(children: _withSeparators(context, children)),
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 16, 0),
              child: Text(
                footer!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 13,
                  height: 18 / 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 行与行之间插分隔线，缩进对齐 leading 之后（苹果的 inset grouped 样式）。
  List<Widget> _withSeparators(BuildContext context, List<Widget> items) {
    final out = <Widget>[];
    final separator = Theme.of(context).colorScheme.outlineVariant;
    for (var i = 0; i < items.length; i++) {
      out.add(items[i]);
      if (i < items.length - 1) {
        out.add(
          Padding(
            padding: const EdgeInsets.only(left: 16 + 24 + 12),
            child: Container(height: 0.5, color: separator),
          ),
        );
      }
    }
    return out;
  }
}

/// 段标题：Footnote 13pt，灰色，缩进到卡片内文字起点。
/// 段标题：Title 2 22pt 粗黑，用文字色。
/// 参考网易云首页的「排行榜」「新碟上架」——段标题是内容的入口，要压得住，
/// 不是苹果设置里那种 Footnote 13 灰（那是给表单分组用的，用户说太小太灰）。
class AppleGroupTitle extends StatelessWidget {
  const AppleGroupTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, AppleGroup.gap + 8, 20, 6),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          fontSize: 22,
          height: 28 / 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: scheme.onSurface,
        ),
      ),
    );
  }
}

/// 分组列表的页底：systemGroupedBackground，不是普通 scaffold 背景。
class AppleGroupedScaffold extends StatelessWidget {
  const AppleGroupedScaffold({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final palette = dark ? MusePalette.dark : MusePalette.light;
    return Scaffold(
      backgroundColor: palette.groupedBackground,
      appBar: AppBar(
        title: Text(title),
        backgroundColor: palette.groupedBackground,
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: children,
      ),
    );
  }
}
