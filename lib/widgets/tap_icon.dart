import 'package:material_ui/material_ui.dart';

/// 图标按钮：按下去先缩到 82% 再弹回来。
/// 图标本身就是按钮：不加圆形底板、不加边框，激活时才用强调色。
///
/// 自己给出完整的语义节点（名字、按钮标记、点按动作），并排除子树的重复语义：
/// 只靠工具提示时，点按动作可能落在一个没有名字的节点上，读屏软件念不出来。
class TapIcon extends StatelessWidget {
  const TapIcon({
    super.key,
    required this.icon,
    required this.label,
    this.active = false,
    this.size = 24,
    this.onPressed,
  });

  final IconData icon;

  /// 读屏软件念出来的用途，例如「下一首」。
  final String label;
  final bool active;
  final double size;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final onPressed = this.onPressed;
    return Semantics(
      button: true,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: TapScale(
        reduceMotion: reduceMotion,
        child: IconButton(
          icon: Icon(icon, size: size),
          color: active ? scheme.primary : null,
          tooltip: label,
          // 点击区域不小于 44×44。
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          padding: EdgeInsets.zero,
          onPressed: onPressed,
        ),
      ),
    );
  }
}

class TapScale extends StatefulWidget {
  const TapScale({super.key, required this.child, required this.reduceMotion});

  final Widget child;
  final bool reduceMotion;

  @override
  State<TapScale> createState() => TapScaleState();
}

class TapScaleState extends State<TapScale> {
  double _scale = 1;

  void _set(double value) {
    if (widget.reduceMotion) {
      return;
    }
    setState(() => _scale = value);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: (_) => _set(0.82),
      onTapUp: (_) => _set(1),
      onTapCancel: () => _set(1),
      child: AnimatedScale(
        scale: _scale,
        duration: const Duration(milliseconds: 220),
        // 先缩再弹回来。
        curve: Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}
