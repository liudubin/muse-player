import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muse_player/data/online/netease/netease_api.dart';
import 'package:muse_player/data/settings/secret_store.dart';
import 'package:muse_player/features/settings/netease_login_page.dart';
import 'package:muse_player/features/settings/server_providers.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  late _FakeApi api;
  late _MemorySecrets secrets;

  setUp(() {
    api = _FakeApi();
    secrets = _MemorySecrets();
  });

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [secretStoreProvider.overrideWithValue(secrets)],
        child: MaterialApp(
          home: NetEaseLoginPage(api: api),
        ),
      ),
    );
    // 拿 key 的 microtask 和它触发的重建。
    await tester.pump();
    await tester.pump();
  }

  testWidgets('拿到 key 后显示二维码和提示', (tester) async {
    await pumpPage(tester);
    expect(find.text('用网易云音乐 App 扫一扫'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(api.checkedTimes, greaterThanOrEqualTo(1));
  });

  testWidgets('扫了但没确认时提示在手机上确认', (tester) async {
    api.nextCheck = '';
    await pumpPage(tester);
    expect(find.text('在手机上确认登录'), findsOneWidget);
  });

  testWidgets('登录成功后存 cookie 并显示成功', (tester) async {
    api.nextCheck = 'MUSIC_U=token; __csrf=csrf';
    await pumpPage(tester);
    expect(find.text('登录成功'), findsOneWidget);
    expect(secrets.values[netEaseCookieKey], 'MUSIC_U=token; __csrf=csrf');
    expect(find.text('完成'), findsOneWidget);
  });

  testWidgets('二维码过期时说明并给重新获取', (tester) async {
    api.nextCheck = NetEaseException('二维码已过期，请重新获取');
    await pumpPage(tester);
    expect(find.text('二维码已过期'), findsOneWidget);
    expect(find.text('二维码已过期，请重新获取'), findsOneWidget);
    expect(find.text('重新获取二维码'), findsOneWidget);
  });

  testWidgets('离开页面时停轮询', (tester) async {
    await pumpPage(tester);
    final before = api.checkedTimes;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
    expect(api.checkedTimes, before);
  });
}

class _FakeApi implements NetEaseApi {
  Object? nextCheck;
  int checkedTimes = 0;

  @override
  Future<String> qrKey() async => 'key123';

  @override
  Future<String?> qrCheck(String key) async {
    checkedTimes += 1;
    final next = nextCheck;
    if (next is Exception) throw next;
    return next as String?;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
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
