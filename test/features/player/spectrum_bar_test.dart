import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muse_player/features/player/spectrum_bar.dart';

void main() {
  testWidgets('有数据时画条', (tester) async {
    final controller = StreamController<List<double>>.broadcast();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: SpectrumBar(stream: controller.stream),
            ),
          ),
        ),
      ),
    );
    controller.add(List<double>.filled(32, 0.8));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(SpectrumBar),
        matching: find.byType(CustomPaint),
      ),
<<<<<<< HEAD
      findsWidgets,
=======
      findsOneWidget,
>>>>>>> main
    );
    expect(find.bySemanticsLabel('频谱'), findsOneWidget);
    await controller.close();
  });

  testWidgets('没数据时不画', (tester) async {
    final controller = StreamController<List<double>>.broadcast();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: SpectrumBar(stream: controller.stream),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // 初始值全零，painter 跳过所有条；CustomPaint 还在，但没有 RRect。
    final painter = tester
        .widget<CustomPaint>(
          find
              .descendant(
                of: find.byType(SpectrumBar),
                matching: find.byType(CustomPaint),
              )
              .first,
        )
        .painter;
    expect(painter, isNotNull);
    await controller.close();
  });

  testWidgets('dispose 时取消订阅', (tester) async {
    final controller = StreamController<List<double>>.broadcast();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SpectrumBar(stream: controller.stream)),
      ),
    );
    await tester.pumpWidget(const SizedBox());
    expect(controller.hasListener, isFalse);
    await controller.close();
  });
}
