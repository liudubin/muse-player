import 'package:material_ui/material_ui.dart';

/// 按下去先缩到 82% 再弹回来的图标按钮。
/// 图标本身就是按钮：不加圆形底板、不加边框，激活时才用强调色。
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
    // IconButton 的 tooltip 就是读屏软件念出来的名字，不再包一层重复的语义。
    return TapScale(
      reduceMotion: reduceMotion,
      child: IconButton(
        // 图标自带语义标签：工具提示只管长按提示，读屏念的是这个标签。
        icon: Icon(icon, size: size, semanticLabel: label),
        color: active ? scheme.primary : null,
        tooltip: label,
        // 点击区域不小于 44×44。
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        padding: EdgeInsets.zero,
        onPressed: onPressed,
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
