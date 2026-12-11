import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, ListTile, MaterialApp, Scaffold, Scrollable, Size, SizedBox;
import 'package:muse_player/app/app_dependencies.dart';
import 'package:muse_player/app/demo.dart';
import 'package:muse_player/app/providers.dart';
import 'package:muse_player/app/theme.dart';
import 'package:muse_player/data/providers/server_connector.dart';
import 'package:muse_player/data/settings/secret_store.dart';
import 'package:muse_player/domain/server.dart';
import 'package:muse_player/domain/track.dart';
import 'package:muse_player/features/settings/cover_credits.dart';
import 'package:muse_player/features/settings/server_providers.dart';
import 'package:muse_player/features/settings/settings_page.dart';

import '../../support/fake_bridge.dart';

/// 设置页：关于、服务器、演示封面的来源与许可、开源许可入口。
/// 用内存数据库启动，服务器相关的读写都走它。
void main() {
  late AppDependencies deps;

  /// 启动一个异步操作，然后不停推进帧直到它自己完成。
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
    if (!done) {
      fail('操作在限定帧数内没有完成');
    }
    final error = failure;
    if (error != null) {
      throw error;
    }
    return result as T;
  }

  Future<void> settle(WidgetTester tester, [int frames = 8]) async {
    for (var frame = 0; frame < frames; frame++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> pumpSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final directory = Directory.systemTemp.createTempSync('muse-settings-');
    addTearDown(() => directory.deleteSync(recursive: true));
    deps = await flush(
      tester,
      () => bootstrapDemo(
        documentsDirectory: directory.path,
        writeCovers: false,
        bridge: FakeBridge(),
      ),
    );
    final credits = (await tester.runAsync(loadCoverCredits))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          depsProvider.overrideWithValue(deps),
          secretStoreProvider.overrideWithValue(MemorySecretStore()),
        ],
        child: MaterialApp(
          theme: museTheme(Brightness.light),
          home: Scaffold(
            body: SettingsPage(
              loadCredits: () async => credits,
              loadVersion: () async => null,
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> closeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await flush<void>(tester, deps.handler.dispose);
    await flush<void>(tester, deps.snapshots.dispose);
    await flush<void>(tester, deps.player.dispose);
    await flush<void>(tester, deps.library.dispose);
    await flush<void>(tester, deps.db.close);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  final subsonic = ServerDraft(
    kind: SourceKind.subsonic,
    address: 'https://music.example.com',
    username: 'listen',
    password: 'hunter2',
    name: '楼上的音乐',
  );

  testWidgets('还没有服务器时说明下一步；预置的服务器列出来并能进入编辑', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpSettings(tester);

    expect(find.text('服务器'), findsOneWidget);
    expect(find.textContaining('还没有添加服务器'), findsOneWidget);
    expect(find.text('添加服务器'), findsOneWidget);

    final secrets = MemorySecretStore();
    final connector = ServerConnector(
      db: deps.db,
      secrets: secrets,
      clientFactory: _fakeServers.newClient,
    );
    final saved = await flush(tester, () => connector.save(subsonic));
    await settle(tester);

    expect(find.textContaining('还没有添加服务器'), findsNothing);
    expect(find.text('楼上的音乐'), findsOneWidget);
    expect(find.text('music.example.com · Subsonic 兼容'), findsOneWidget);
    expect(saved.kind, SourceKind.subsonic);

    // 列表项能点：进入编辑页的那一跳由表单页自己的测试覆盖。
    final tile = tester.widget<ListTile>(find.widgetWithText(ListTile, '楼上的音乐'));
    expect(tile.onTap, isNotNull);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('封面的署名四条都在；读不到版本时显示预览版；可点击目标都有名字', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpSettings(tester);

    expect(find.text('Muse'), findsOneWidget);
    expect(find.text('预览版'), findsOneWidget);
    // 「服务器」区在上方，署名要先滚到可见范围。
    await tester.scrollUntilVisible(
      find.text('维多利亚港之夜'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await settle(tester, 4);
    expect(find.text('维多利亚港之夜'), findsOneWidget);
    expect(find.text('雾山'), findsOneWidget);
    expect(find.text('里吉山雾海'), findsOneWidget);
    expect(find.text('雾谷'), findsOneWidget);
    expect(
      find.text('Wilfredo Rodríguez (Wilfredor) · CC0 1.0'),
      findsOneWidget,
    );

    final openLicenses = find.text('查看开源许可');
    await tester.scrollUntilVisible(
      openLicenses,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(openLicenses);
    await settle(tester, 4);
    expect(openLicenses, findsOneWidget);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));
}

/// 假的服务器：按主机名返回固定内容，会核对密码。表单页的测试也用它。
class FakeServers {
  String expectedPassword = 'hunter2';
  final requests = <String>[];

  Future<http.Response> handle(http.Request request) async {
    requests.add('${request.method} ${request.url.path}');
    final passwordOk = _passwordOk(request);
    if (request.url.host == 'music.example.com') {
      final status = passwordOk ? 'ok' : 'failed';
      return http.Response(
        jsonEncode({
          'subsonic-response': {
            'status': status,
            'version': '1.16.1',
            'type': 'navidrome',
            if (passwordOk) 'serverVersion': '0.53.3',
            if (!passwordOk) {
              'error': {'code': 40, 'message': 'Wrong username or password'},
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
            }
            }
    }
    if (request.url.host == 'jelly.example.com') {
      if (request.url.path == '/System/Info/Public') {
        return _ok({
          'ServerName': '家里的音乐',
          'Version': '10.10.3',
          'ProductName': 'Jellyfin Server',
        });
      }
      if (request.url.path == '/Users/AuthenticateByName') {
        if (!passwordOk) {
          return _ok({'error': 'unauthorized'}, status: 401);
        }
        return _ok({
          'User': {'Id': 'u-1', 'Name': 'listen'},
          'AccessToken': 'tok-1',
          'ServerId': 's-1',
        });
      }
    }
    return _ok({});
  }

  http.Client newClient() => MockClient(handle);

  bool _passwordOk(http.Request request) {
    if (request.url.host == 'music.example.com') {
      final query = request.url.queryParameters;
      final salt = query['s'] ?? '';
      final token = md5
          .convert(utf8.encode('$expectedPassword$salt'))
          .toString();
      return query['t'] == token;
    }
    if (request.url.path != '/Users/AuthenticateByName' ||
        request.body.isEmpty) {
      return true;
    }
    return (jsonDecode(request.body) as Map<String, Object?>)['Pw'] ==
        expectedPassword;
  }

  static http.Response _ok(Object? body, {int status = 200}) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

final _fakeServers = FakeServers();
