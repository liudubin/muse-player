import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/appearance.dart';
import '../../widgets/apple_group.dart';
import '../../widgets/apple_large_title.dart';
import '../../widgets/pressable.dart';

/// 外观：深浅色各选一个背景色，导入字体。
///
/// 只开放背景色——表面、文字从背景派生，保证读得清；强调色不动。
/// 顶部一张预览卡，改色立刻看见。
class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(appearanceProvider).value ?? const AppearanceSettings();
    final textTheme = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final palette = dark ? MusePalette.dark : MusePalette.light;
    return Scaffold(
      backgroundColor: palette.groupedBackground,
      body: CustomScrollView(
        slivers: [
          const AppleLargeTitle('外观'),
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 32),
            sliver: SliverList(
              listDelegate: SliverChildListDelegate([
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _PreviewCard(settings: settings),
          ),
          const AppleGroupTitle('浅色模式的背景'),
          AppleGroup(
            children: [
              _BackgroundRow(
                label: '浅色',
                value: settings.lightBackground,
                fallback: MusePalette.light.background,
                effective: settings.lightBackgroundEffective,
                onChanged: (c) => ref
                    .read(appearanceProvider.notifier)
                    .setLightBackground(c),
              ),
            ],
          ),
          const AppleGroupTitle('深色模式的背景'),
          AppleGroup(
            children: [
              _BackgroundRow(
                label: '深色',
                value: settings.darkBackground,
                fallback: MusePalette.dark.background,
                effective: settings.darkBackgroundEffective,
                onChanged: (c) =>
                    ref.read(appearanceProvider.notifier).setDarkBackground(c),
              ),
            ],
          ),
          const AppleGroupTitle('字体'),
          const AppleGroup(children: [_FontSection()]),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

/// 预览卡：迷你播放条 + 两行曲目，用当前选中的颜色。
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.settings});

  final AppearanceSettings settings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final p = dark ? settings.darkPalette : settings.lightPalette;
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      label: '预览：迷你播放条与两行曲目',
      child: Container(
        decoration: BoxDecoration(
          color: p.background,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: p.accent.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.music_note, color: p.accent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '夜车窗外',
                        style: textTheme.bodyMedium?.copyWith(color: p.text),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '远灯 · 通勤',
                        style: textTheme.bodySmall?.copyWith(
                          color: p.secondaryText,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Icon(Icons.play_arrow, color: p.text),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              height: 3,
              decoration: BoxDecoration(
                color: p.secondaryText.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: 0.38,
                child: Container(
                  height: 3,
                  decoration: BoxDecoration(
                    color: p.accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一行：色块 + 名字 + 「换色」，点开是色盘对话框。
class _BackgroundRow extends StatelessWidget {
  const _BackgroundRow({
    required this.label,
    required this.value,
    required this.fallback,
    required this.effective,
    required this.onChanged,
  });

  final String label;
  final Color? value;
  final Color fallback;
  final bool effective;
  final ValueChanged<Color?> onChanged;

  @override
  Widget build(BuildContext context) {
    final shown = value ?? fallback;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: shown,
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value == null
                        ? '默认'
                        : (effective ? '自定义' : '自定义（对比度不够，已回默认）'),
                    style: textTheme.bodyMedium,
                  ),
                  if (value != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      '#${(shown.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
                      style: textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            MusePressable(
              onPressed: () async {
                final picked = await showDialog<Color>(
                  context: context,
                  builder: (_) =>
                      _ColorPickerDialog(initial: shown, dark: label == '深色'),
                );
                if (picked != null) onChanged(picked);
              },
              child: Text(
                '换色',
                style: textTheme.labelLarge?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 12),
              MusePressable(
                onPressed: () => onChanged(null),
                child: Text(
                  '恢复',
                  style: textTheme.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ],
        ),
    );
  }
}

/// 色盘：色相环 + 饱和度/明度两条滑块。自己画，不引第三方。
class _ColorPickerDialog extends StatefulWidget {
  const _ColorPickerDialog({required this.initial, required this.dark});

  final Color initial;
  final bool dark;

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late HSVColor _hsv;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initial);
  }

  @override
  Widget build(BuildContext context) {
    final color = _hsv.toColor();
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      title: const Text('选背景色'),
      content: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              label: '色相',
              child: SizedBox(
                height: 180,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (d) => _pickHue(d.localPosition),
                  onTapDown: (d) => _pickHue(d.localPosition),
                  child: CustomPaint(
                    painter: _HueRingPainter(_hsv.hue),
                    size: const Size(180, 180),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '#${_hex(color)}',
                    style: textTheme.bodyMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _SliderRow(
              label: '饱和度',
              value: _hsv.saturation,
              activeColor: color,
              onChanged: (v) => setState(() => _hsv = _hsv.withSaturation(v)),
            ),
            _SliderRow(
              label: '明度',
              value: _hsv.value,
              activeColor: color,
              onChanged: (v) => setState(() => _hsv = _hsv.withValue(v)),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(color),
          child: const Text('好'),
        ),
      ],
    );
  }

  void _pickHue(Offset local) {
    final center = const Offset(90, 90);
    final dx = local.dx - center.dx;
    final dy = local.dy - center.dy;
    var hue = math.atan2(dy, dx) * 180 / math.pi;
    if (hue < 0) hue += 360;
    setState(() => _hsv = _hsv.withHue(hue));
  }

  static String _hex(Color c) {
    final v = c.toARGB32() & 0xFFFFFF;
    return v.toRadixString(16).padLeft(6, '0').toUpperCase();
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.activeColor,
    required this.onChanged,
  });

  final String label;
  final double value;
  final Color activeColor;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 52,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Expanded(
          child: Semantics(
            label: label,
            child: Slider(
              value: value,
              activeColor: activeColor,
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}

class _HueRingPainter extends CustomPainter {
  const _HueRingPainter(this.hue);

  final double hue;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 12;
    const sweep = 2 * math.pi / 72;
    final paint = Paint()
      ..strokeWidth = 18
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < 72; i++) {
      paint.color = HSLColor.fromAHSL(1, i * 5, 0.75, 0.55).toColor();
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        i * sweep - math.pi / 2,
        sweep + 0.01,
        false,
        paint,
      );
    }
    final angle = hue * math.pi / 180 - math.pi / 2;
    final dot = center + Offset(math.cos(angle), math.sin(angle)) * radius;
    canvas.drawCircle(dot, 11, Paint()..color = Colors.white);
    canvas.drawCircle(
      dot,
      8,
      Paint()..color = HSVColor.fromAHSV(1, hue, 0.75, 0.9).toColor(),
    );
  }

  @override
  bool shouldRepaint(_HueRingPainter old) => old.hue != hue;
}

/// 字体：导入、选用、删除。
class _FontSection extends ConsumerWidget {
  const _FontSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(appearanceProvider).value ?? const AppearanceSettings();
    final textTheme = Theme.of(context).textTheme;
    return Column(
        children: [
          ListTile(
            leading: const Icon(Icons.text_fields),
            title: Text(
              settings.fontFamily ?? '系统默认',
              style: textTheme.bodyMedium,
            ),
            trailing: settings.fontFamily == null
                ? null
                : TextButton(
                    onPressed: () => ref
                        .read(appearanceProvider.notifier)
                        .setFont(null, null),
                    child: const Text('恢复'),
                  ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.file_upload_outlined),
            title: Text(
              '导入字体文件',
              style: textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            subtitle: Text('.ttf 或 .otf，不超过 20 MB', style: textTheme.bodySmall),
            onTap: () async {
              final error = await ref
                  .read(appearanceProvider.notifier)
                  .importFont();
              if (error != null && context.mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(error)));
              }
            },
          ),
        ],
    );
  }
}
