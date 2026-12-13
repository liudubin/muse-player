import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../audio/native_engine_backend.dart';
import '../../audio/switchable_backend.dart';

/// 一排随音乐起伏的细条，放在进度条上方。
///
/// 这不是频谱墙（那是非目标）：高度只有 24，颜色用主色带一点透明，
/// 安静地呼吸。只在引擎 B 激活时显示——引擎 A 拿不到 FFT。
class SpectrumBar extends ConsumerStatefulWidget {
  const SpectrumBar({super.key, this.height = 24, this.stream});

  /// 测试里注入假数据流。
  final Stream<List<double>>? stream;
  final double height;

  @override
  ConsumerState<SpectrumBar> createState() => _SpectrumBarState();
}

class _SpectrumBarState extends ConsumerState<SpectrumBar> {
  StreamSubscription<List<double>>? _sub;
  List<double> _values = List<double>.filled(32, 0);

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listen();
  }

  void _listen() {
    if (_sub != null) return;
    final stream = widget.stream ?? _engineStream();
    if (stream == null) return;
    _sub = stream.listen((values) {
      if (!mounted) return;
      setState(() => _values = values);
    });
  }

  Stream<List<double>>? _engineStream() {
    final backend = ref.read(depsProvider).player.backend;
    if (backend is! SwitchableBackend) return null;
    return backend.spectrum;
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: '频谱',
      child: SizedBox(
        height: widget.height,
        child: CustomPaint(
          size: Size.infinite,
          painter: _SpectrumPainter(
            values: _values,
            color: scheme.primary.withValues(alpha: 0.55),
          ),
        ),
      ),
    );
  }
}

class _SpectrumPainter extends CustomPainter {
  const _SpectrumPainter({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final paint = Paint()..color = color;
    final gap = size.width / values.length * 0.3;
    final barWidth = size.width / values.length - gap;
    for (var i = 0; i < values.length; i++) {
      final h = (values[i].clamp(0.0, 1.0)) * size.height;
      if (h < 0.5) continue;
      final x = i * (barWidth + gap) + gap / 2;
      // 从中线向上向下同时长，条在中间对齐，看起来像呼吸而不是柱子。
      final y = (size.height - h) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, barWidth, h),
          Radius.circular(barWidth / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SpectrumPainter old) =>
      old.color != color || old.values != values;
}
