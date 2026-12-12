import 'package:material_ui/material_ui.dart';

/// 可点卡片和列表行的统一按压反馈：按下去缩到 [scale]、表面提亮一档，松手弹回。
///
/// 液态玻璃的反馈是「光被按住」——不是颜色翻转，是材质本身的亮度变一下。
/// 缩放幅度比图标按钮小（图标 82%，卡片和行 94%）：卡片缩太多像在躲手指。
/// 减弱动效时只保留亮度变化，不缩放。
///
/// 图标按钮不包这一层：[IconButton] 自己有涟漪，再套 [GestureDetector] 会和它抢点击。
/// 图标按钮的动效在 [TapIcon] 里，主题里的涟漪色在 `museTheme` 里统一成玻璃提亮。
class MusePressable extends StatefulWidget {
  const MusePressable({
    super.key,
    required this.child,
    this.onPressed,
    this.scale = 0.94,
    this.borderRadius = BorderRadius.zero,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final double scale;

  /// 提亮区域的圆角；卡片传自己的圆角，行用零。
  final BorderRadius borderRadius;
  final HitTestBehavior behavior;

  @override
  State<MusePressable> createState() => _MusePressableState();
}

class _MusePressableState extends State<MusePressable> {
  bool _down = false;

  void _set(bool value) {
    if (!mounted || _down == value) return;
    setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.onPressed != null;
    final hsl = HSLColor.fromColor(Theme.of(context).colorScheme.surface);
    final glow = HSLColor.fromAHSL(
      1,
      hsl.hue,
      (hsl.saturation * 0.5).clamp(0.0, 0.2),
      dark ? 0.22 : 1.0,
    ).toColor();

    return GestureDetector(
      behavior: widget.behavior,
      onTap: widget.onPressed,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTapCancel: enabled ? () => _set(false) : null,
      child: AnimatedScale(
        scale: _down && !reduceMotion ? widget.scale : 1,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            borderRadius: widget.borderRadius,
            color: _down
                ? glow.withValues(alpha: dark ? 0.10 : 0.35)
                : Colors.transparent,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
