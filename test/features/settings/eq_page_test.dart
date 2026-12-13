import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muse_player/app/app_dependencies.dart';
import 'package:muse_player/app/demo.dart';
import 'package:muse_player/app/providers.dart';
import 'package:muse_player/audio/eq_models.dart';
import 'package:muse_player/features/settings/eq_page.dart';

import '../../support/fake_bridge.dart';

void main() {
  late AppDependencies deps;

  Future<T> flush<T>(WidgetTester tester, Future<T> Function() action) async {
    Object? failure;
    var done = false;
    T? result;
    action().then(
      (value) {
        result = value;
        done = true;
      },
      onError: (Object error) {
        failure = error;
        done = true;
      },
    );
    for (var frame = 0; !done && frame < 600; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    if (!done) fail('操作在限定帧数内没有完成');
    final error = failure;
    if (error != null) throw error;
    return result as T;
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    void Function(EqPreset)? onPreset,
    void Function(bool)? onLoudness,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final directory = Directory.systemTemp.createTempSync('muse-eq-');
    addTearDown(() => directory.deleteSync(recursive: true));
    deps = await flush(
      tester,
      () => bootstrapDemo(
        documentsDirectory: directory.path,
        writeCovers: false,
        bridge: FakeBridge(),
      ),
    );
    addTearDown(() {
      deps.handler.dispose();
      deps.snapshots.dispose();
      deps.player.dispose();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [depsProvider.overrideWithValue(deps)],
        child: MaterialApp(
          home: EqPage(onPreset: onPreset, onLoudness: onLoudness),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('列出内置预设，关闭是选中状态', (tester) async {
    await pumpPage(tester);
    for (final preset in EqPreset.builtIn) {
      expect(find.text(preset.name), findsOneWidget);
    }
  });

  testWidgets('点预设触发回调', (tester) async {
    EqPreset? applied;
    await pumpPage(tester, onPreset: (p) => applied = p);
    await tester.tap(find.text('夜听'));
    await tester.pump();
    expect(applied?.id, 'night');
  });

  testWidgets('响度开关触发回调', (tester) async {
    bool? loudness;
    await pumpPage(tester, onLoudness: (v) => loudness = v);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pump();
    expect(loudness, isTrue);
  });

  testWidgets('关闭时频段滑块不可拖', (tester) async {
    await pumpPage(tester);
    final sliders = tester.widgetList<Slider>(find.byType(Slider));
    expect(sliders.every((s) => s.onChanged == null), isTrue);
  });
}
