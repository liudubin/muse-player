import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        Brightness,
        Builder,
        FilledButton,
        MaterialApp,
        MaterialPageRoute,
        Navigator,
        OutlinedButton,
        Scaffold,
        SegmentedButton,
        Size,
        SizedBox,
        TextButton,
        Text,
        TextFormField;
import 'package:muse_player/app/app_dependencies.dart';
import 'package:muse_player/app/demo.dart';
import 'package:muse_player/app/providers.dart';
import 'package:muse_player/app/theme.dart';
import 'package:muse_player/data/db/database.dart';
import 'package:muse_player/data/providers/server_connector.dart';
import 'package:muse_player/data/settings/secret_store.dart';
import 'package:muse_player/domain/track.dart';
import 'package:muse_player/features/settings/server_form_page.dart';
import 'package:muse_player/features/settings/server_providers.dart';

import '../../support/fake_bridge.dart';
import 'settings_page_test.dart' show FakeServers;

/// 添加与编辑服务器的表单。
void main() {
  late AppDependencies deps;
  late MemorySecretStore secrets;
  late FakeServers servers;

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

  /// 交互：先等点击本身返回，再推进帧让触发的异步操作做完。
  Future<void> act(WidgetTester tester, Future<void> Function() action) async {
    await action();
    await settle(tester);
  }

  /// [fresh] 为假时沿用上一次的数据库与钥匙串，只在同一个用例里再次进入表单时用。
  Future<void> pumpForm(
    WidgetTester tester, {
    String? serverId,
    bool fresh = true,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    if (fresh) {
      final directory = Directory.systemTemp.createTempSync(
        'muse-server-form-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      deps = await flush(
        tester,
        () => bootstrapDemo(
          documentsDirectory: directory.path,
          writeCovers: false,
          bridge: FakeBridge(),
        ),
      );
      secrets = MemorySecretStore();
      servers = FakeServers();
    }
    final connector = ServerConnector(
      db: deps.db,
      secrets: secrets,
      clientFactory: servers.newClient,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          depsProvider.overrideWithValue(deps),
          secretStoreProvider.overrideWithValue(secrets),
          serverConnectorProvider.overrideWithValue(connector),
        ],
        child: MaterialApp(
          theme: museTheme(Brightness.light),
          // 表单页是从上一页推入的，保存或移除后要能返回；所以首页放一个入口按钮。
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) =>
                        Scaffold(body: ServerFormPage(serverId: serverId)),
                  ),
                ),
                child: const Text('打开表单'),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester, 4);
    await tester.tap(find.text('打开表单'));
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

  Future<void> fill(
    WidgetTester tester, {
    String address = 'https://music.example.com',
    String username = 'listen',
    String password = 'hunter2',
  }) async {
    await tester.enterText(
      find.widgetWithText(TextFormField, '服务器地址'),
      address,
    );
    await tester.enterText(find.widgetWithText(TextFormField, '用户名'), username);
    // 空字符串就是把密码框清空。
    await tester.enterText(find.widgetWithText(TextFormField, '密码'), password);
  }

  Finder saveButton() => find.widgetWithText(FilledButton, '保存');
  Finder testButton() => find.widgetWithText(OutlinedButton, '测试连接');

  testWidgets('不符合要求的表单：错误说明出现在保存按钮上方，标签始终在', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpForm(tester);

    expect(find.text('添加服务器'), findsOneWidget);
    expect(find.byType(SegmentedButton<SourceKind>), findsOneWidget);
    expect(find.text('Subsonic 兼容'), findsOneWidget);
    expect(find.text('Jellyfin'), findsOneWidget);
    // 标签常驻，占位只放示例。
    expect(find.text('服务器地址'), findsOneWidget);
    expect(find.text('https://music.example.com'), findsOneWidget);
    expect(find.text('密码'), findsOneWidget);
    expect(find.text('留空表示不修改'), findsNothing);

    await act(tester, () => tester.tap(saveButton()));
    expect(find.text('需要填写服务器地址'), findsOneWidget);
    // 错误在保存按钮上方。
    expect(
      tester.getTopLeft(find.text('需要填写服务器地址')).dy,
      lessThan(tester.getTopLeft(saveButton()).dy),
    );

    await fill(tester, address: 'music.example.com');
    await act(tester, () => tester.tap(saveButton()));
    expect(
      find.text('服务器地址要像 https://music.example.com 这样，以 http:// 或 https:// 开头'),
      findsOneWidget,
    );

    await fill(tester, username: ' ');
    await act(tester, () => tester.tap(saveButton()));
    expect(find.text('需要填写用户名'), findsOneWidget);

    await fill(tester, password: '');
    await act(tester, () => tester.tap(saveButton()));
    expect(find.text('需要填写密码'), findsOneWidget);
    expect(servers.requests, isEmpty);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('测试连接：连上说清连的是哪台；密码不对就照实说；保存后回到上一页并入库', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpForm(tester);
    await fill(tester);

    await act(tester, () => tester.tap(testButton()));
    expect(find.text('连上了：navidrome · 0.53.3'), findsOneWidget);
    expect(servers.requests.single, startsWith('GET /rest/ping.view'));

    servers.expectedPassword = 'rotated';
    await fill(tester, password: 'wrong');
    await act(tester, () => tester.tap(testButton()));
    expect(find.text('用户名或密码不对'), findsOneWidget);
    expect(find.text('连上了：navidrome · 0.53.3'), findsNothing);

    servers.expectedPassword = 'hunter2';
    await fill(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, '名字（可选）'),
      '楼上的音乐',
    );
    await act(tester, () => tester.tap(saveButton()));
    final rows = await flush(
      tester,
      () => deps.db.select(deps.db.servers).get(),
    );
    expect(rows.single.name, '楼上的音乐');
    expect(
      await secrets.read(ServerConnector.passwordKey(rows.single.id)),
      'hunter2',
    );

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('编辑：密码留空不修改，改了名字能保存；移除后可以撤销', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpForm(tester);
    await fill(tester);
    await act(tester, () => tester.tap(saveButton()));
    final id = (await flush(
      tester,
      () => deps.db.select(deps.db.servers).get(),
    )).single.id;

    await pumpForm(tester, serverId: id, fresh: false);
    await settle(tester);
    expect(find.text('编辑服务器'), findsOneWidget);
    expect(find.byType(SegmentedButton<SourceKind>), findsNothing);
    expect(find.text('Subsonic 兼容'), findsOneWidget);
    // 没填名字时默认用了主机名。
    final nameField = tester.widget<TextFormField>(
      find.widgetWithText(TextFormField, '名字（可选）'),
    );
    expect(nameField.controller!.text, 'music.example.com');
    expect(find.text('留空表示不修改'), findsOneWidget);

    // 密码框是空的，直接改名字保存：沿用的是原来的密码。
    servers.expectedPassword = 'hunter2';
    await tester.enterText(find.widgetWithText(TextFormField, '名字（可选）'), '客厅');
    await act(tester, () => tester.tap(saveButton()));
    final updated = (await flush(
      tester,
      () => deps.db.select(deps.db.servers).get(),
    )).single;
    expect(updated.name, '客厅');
    expect(await secrets.read(ServerConnector.passwordKey(id)), 'hunter2');

    // 移除：行和密码都没了；撤销后都回来。
    await pumpForm(tester, serverId: id, fresh: false);
    await settle(tester);
    await act(tester, () => tester.tap(find.text('移除这台服务器')));
    expect(
      await flush(tester, () => deps.db.select(deps.db.servers).get()),
      isEmpty,
    );
    expect(await secrets.read(ServerConnector.passwordKey(id)), isNull);
    await act(tester, () => tester.tap(find.text('撤销')));
    expect(
      (await flush(
        tester,
        () => deps.db.select(deps.db.servers).get(),
      )).single.id,
      id,
    );
    expect(await secrets.read(ServerConnector.passwordKey(id)), 'hunter2');

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('Jellyfin 类型的服务器：切换类型只是切换；测试连接走登录', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpForm(tester);
    await act(tester, () => tester.tap(find.text('Jellyfin')));
    expect(find.text('Navidrome、Airsonic 这类用 Subsonic 兼容。'), findsNothing);
    expect(servers.requests, isEmpty);

    await fill(tester, address: 'https://jelly.example.com');
    await act(tester, () => tester.tap(testButton()));
    expect(find.text('连上了：家里的音乐 · Jellyfin Server · 10.10.3'), findsOneWidget);
    expect(
      servers.requests,
      containsAll([
        'GET /System/Info/Public',
        'POST /Users/AuthenticateByName',
      ]),
    );

    await act(tester, () => tester.tap(saveButton()));
    final saved = (await flush(
      tester,
      () => deps.db.select(deps.db.servers).get(),
    )).single;
    expect(saved.kind, SourceKind.jellyfin);
    expect(saved.userId, 'u-1');

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));
}
