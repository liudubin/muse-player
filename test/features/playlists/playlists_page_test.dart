import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart'
    show MaterialApp, Scaffold, Size, SizedBox, Text;
import 'package:muse_player/app/app_dependencies.dart';
import 'package:muse_player/app/demo.dart';
import 'package:muse_player/app/providers.dart';
import 'package:muse_player/data/providers/server_connector.dart';
import 'package:muse_player/data/settings/secret_store.dart';
import 'package:muse_player/domain/server.dart';
import 'package:muse_player/domain/track.dart';
import 'package:muse_player/features/playlists/playlists_page.dart';
import 'package:muse_player/features/settings/server_providers.dart';

import '../../support/fake_bridge.dart';
import '../server/server_page_test.dart' show FakeLibraryServer;

/// 歌单页：服务器的歌单镜像进本地表后出现在列表里，点进去是详情。
void main() {
  late AppDependencies deps;
  late FakeLibraryServer server;
  late MemorySecretStore secrets;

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

  Future<void> settle(WidgetTester tester, [int frames = 10]) async {
    for (var frame = 0; frame < frames; frame++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> act(WidgetTester tester, Future<void> Function() action) async {
    await action();
    await settle(tester);
  }

  /// 页面点服务器歌单会用 go_router 跳详情：给它一条最小路由，落到一个占位页。
  Future<void> pumpPlaylists(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final directory = Directory.systemTemp.createTempSync('muse-playlists-');
    addTearDown(() => directory.deleteSync(recursive: true));
    deps = await flush(
      tester,
      () => bootstrapDemo(
        documentsDirectory: directory.path,
        writeCovers: false,
        bridge: FakeBridge(),
      ),
    );
    server = FakeLibraryServer();
    secrets = MemorySecretStore();
    final connector = ServerConnector(
      db: deps.db,
      secrets: secrets,
      clientFactory: server.newClient,
    );
    final router = GoRouter(
      initialLocation: '/playlists',
      routes: [
        GoRoute(
          path: '/playlists',
          builder: (context, state) => const Scaffold(body: PlaylistsPage()),
        ),
        GoRoute(
          path: '/server/:serverId/playlist/:playlistId',
          builder: (context, state) => Scaffold(
            body: Text('详情:${state.pathParameters['playlistId']}'),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          depsProvider.overrideWithValue(deps),
          serverConnectorProvider.overrideWithValue(connector),
          secretStoreProvider.overrideWithValue(secrets),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await settle(tester);
    // 预置一台服务器：连接测试通过后入库。
    await flush(
      tester,
      () => connector.save(
        const ServerDraft(
          kind: SourceKind.subsonic,
          address: 'https://music.example.com',
          username: 'listen',
          password: 'hunter2',
          name: '楼上的音乐',
        ),
      ),
    );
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

  testWidgets('服务器上的歌单出现在列表里，并镜像进了本地表；点进去是详情', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpPlaylists(tester);

    // 镜像刷新会触发页面重算；多推几帧等它完成。
    await settle(tester, 6);
    // 临时诊断。
    final diagRows = await flush(tester, () => deps.db.allPlaylists());
    // ignore: avoid_print
    print(
      'DIAG rows=${[for (final r in diagRows) r.name]} requests=${server.requests.take(12)}',
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ListTile).first),
      listen: false,
    );
    // ignore: avoid_print
    print('DIAG stream=${container.read(localPlaylistsProvider)}');
    // ignore: avoid_print
    print(
      'DIAG listTiles=${find.byType(ListTile).evaluate().length} '
      'titles=${find.byType(ListTile).evaluate().map((element) {
        final tile = element.widget as ListTile;
        final title = tile.title;
        final subtitle = tile.subtitle;
        final sub = subtitle is Text ? (subtitle.data ?? '(无)') : subtitle?.runtimeType.toString() ?? '(没有)';
        final t2 = title is Text ? (title.data ?? '(无)') : title.runtimeType.toString();
        return '$t2 / $sub';
      }).toList()}',
    );
    expect(find.text('夜跑'), findsOneWidget);
    // 临时诊断：可达树里的所有 Text。
    // ignore: avoid_print
    print(
      'DIAG allTexts=${[
        for (final element in find.byType(Text, skipOffstage: false).evaluate())
          ((element.widget as Text).data ?? '(rich)'),
      ]} '
      'containing=${find.textContaining('楼上的音乐', skipOffstage: true).evaluate().length} '
      'containingAll=${find.textContaining('楼上的音乐', skipOffstage: false).evaluate().length}',
    );
    expect(find.textContaining('楼上的音乐'), findsOneWidget);

    final rows = await flush(tester, () => deps.db.allPlaylists());
    expect(rows.map((row) => row.name), contains('夜跑'));
    final mirror = rows.singleWhere((row) => row.name == '夜跑');
    expect(mirror.kind, PlaylistKind.subsonic);
    expect(mirror.remoteRef, isNotNull);

    await act(tester, () => tester.tap(find.text('夜跑')));
    // 落在详情页：占位文本里带着远端歌单的标识。
    expect(find.text('详情:pl-1'), findsOneWidget);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('没有服务器也没有歌单时说明下一步', (tester) async {
    final handle = tester.ensureSemantics();
    // 不预置服务器：直接建依赖并打开空页面。
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final directory = Directory.systemTemp.createTempSync(
      'muse-playlists-empty-',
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
    await tester.pumpWidget(
      ProviderScope(
        overrides: [depsProvider.overrideWithValue(deps)],
        child: const MaterialApp(home: Scaffold(body: PlaylistsPage())),
      ),
    );
    await settle(tester);
    expect(find.text('歌单'), findsWidgets);
    expect(find.textContaining('还没有歌单'), findsOneWidget);
    expect(find.textContaining('添加自托管的音乐服务器'), findsOneWidget);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  test('镜像行的标识能拆出服务器标识', () {
    // 镜像 id 约定：srv:<serverId>:<remoteId>，服务器标识不含冒号。
    const id = 'srv:abc123:pl-1';
    final parts = id.split(':');
    expect(parts.length, 3);
    expect(parts[1], 'abc123');
    expect(parts[2], 'pl-1');
  });
}
