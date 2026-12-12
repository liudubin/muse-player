import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muse_player/app/app_dependencies.dart';
import 'package:muse_player/app/demo.dart';
import 'package:muse_player/app/providers.dart';
import 'package:muse_player/data/settings/secret_store.dart';
import 'package:muse_player/features/online/netease_providers.dart';
import 'package:muse_player/features/settings/qq_login_page.dart';
import 'package:muse_player/features/settings/server_providers.dart';

import '../../support/fake_bridge.dart';

void main() {
  late _MemorySecrets secrets;
  late AppDependencies deps;

  setUp(() {
    secrets = _MemorySecrets();
  });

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
    Future<String?> Function(String)? verify,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final directory = Directory.systemTemp.createTempSync('muse-qq-');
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
        overrides: [
          depsProvider.overrideWithValue(deps),
          secretStoreProvider.overrideWithValue(secrets),
        ],
        child: MaterialApp(home: QqLoginPage(verify: verify)),
      ),
    );
    await tester.pump();
  }

  Future<void> fill(WidgetTester tester, String uin, String key) async {
    await tester.enterText(find.byType(TextFormField).at(0), uin);
    await tester.enterText(find.byType(TextFormField).at(1), key);
    await tester.tap(find.text('验证并保存'));
    await tester.pump();
  }

  testWidgets('空字段有校验', (tester) async {
    await pumpPage(tester, verify: (_) async => null);
    await tester.tap(find.text('验证并保存'));
    await tester.pump();
    expect(find.text('要填 uin'), findsOneWidget);
    expect(find.text('要填 qqmusic_key'), findsOneWidget);
  });

  testWidgets('验证通过时存 cookie', (tester) async {
    String? seen;
    await pumpPage(
      tester,
      verify: (cookie) async {
        seen = cookie;
        return null;
      },
    );
    await fill(tester, '123', 'abc');
    await tester.pump();
    expect(seen, 'uin=123; qqmusic_key=abc');
    expect(secrets.values[qqCookieKey], 'uin=123; qqmusic_key=abc');
  });

  testWidgets('验证失败时显示原因', (tester) async {
    await pumpPage(tester, verify: (_) async => 'cookie 可能过期了');
    await fill(tester, '123', 'abc');
    await tester.pump();
    await tester.pump();
    expect(find.text('cookie 可能过期了'), findsOneWidget);
    expect(secrets.values, isEmpty);
  });
}

class _MemorySecrets implements SecretStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}
