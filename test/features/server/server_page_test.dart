import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart' show Icons, Size, SizedBox;
import 'package:muse_player/app/app_dependencies.dart';
import 'package:muse_player/app/demo.dart';
import 'package:muse_player/app/muse_app.dart';
import 'package:muse_player/app/providers.dart';
import 'package:muse_player/data/providers/server_connector.dart';
import 'package:muse_player/data/settings/secret_store.dart';
import 'package:muse_player/domain/server.dart';
import 'package:muse_player/domain/track.dart';
import 'package:muse_player/features/settings/server_providers.dart';

import '../../support/fake_bridge.dart';

/// 浏览一台服务器：从资料库进去，看最近添加与歌单，进专辑页，点一首歌播放。
void main() {
  late AppDependencies deps;
  late FakeLibraryServer server;

  final draft = ServerDraft(
    kind: SourceKind.subsonic,
    address: 'https://music.example.com',
    username: 'listen',
    password: 'hunter2',
    name: '楼上的音乐',
  );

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

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final directory = Directory.systemTemp.createTempSync('muse-server-');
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
    final secrets = MemorySecretStore();
    final connector = ServerConnector(
      db: deps.db,
      secrets: secrets,
      clientFactory: server.newClient,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          depsProvider.overrideWithValue(deps),
          serverConnectorProvider.overrideWithValue(connector),
          secretStoreProvider.overrideWithValue(secrets),
        ],
        child: MuseApp(deps: deps),
      ),
    );
    await settle(tester);
    // 先保存一台服务器，资料库顶部才有入口。密码只在内存里。
    await flush(tester, () => connector.save(draft));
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

  testWidgets('资料库顶部列出服务器；进去能看到最近添加、歌单与艺人', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester);

    // 「资料库」既是页面标题，也是底部页签的标签。
    expect(find.text('资料库'), findsNWidgets(2));
    expect(find.text('服务器'), findsOneWidget);
    expect(find.text('楼上的音乐'), findsOneWidget);

    await act(tester, () => tester.tap(find.text('楼上的音乐')));
    expect(find.text('最近添加'), findsOneWidget);
    expect(find.text('夜航'), findsOneWidget);
    // 「歌单」既是这一页的分区标题，也是底部页签的标签。
    expect(find.text('歌单'), findsNWidgets(2));
    expect(find.text('夜跑'), findsOneWidget);
    expect(find.text('2 首'), findsOneWidget);
    expect(find.text('艺人'), findsOneWidget);
    expect(find.text('远灯'), findsWidgets);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('进专辑页；点一首歌，队列就是这张专辑，曲目记得自己属于哪台服务器', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester);
    await act(tester, () => tester.tap(find.text('楼上的音乐')));

    await act(tester, () => tester.tap(find.text('夜航')));
    expect(find.text('专辑'), findsOneWidget);
    expect(find.text('夜航'), findsOneWidget);
    expect(find.text('远灯 · 2026'), findsOneWidget);
    expect(find.text('2 首 · 6:40'), findsOneWidget);
    expect(find.text('末班车站'), findsOneWidget);
    expect(find.text('夜车窗外'), findsOneWidget);

    await act(tester, () => tester.tap(find.text('末班车站')));
    final snapshot = deps.player.snapshot;
    expect(snapshot.queue.items, hasLength(2));
    expect(snapshot.current?.title, '末班车站');
    expect(
      snapshot.current?.id.key,
      'subsonic:${snapshot.current!.id.sourceId}/s-2',
    );
    expect(snapshot.current?.id.sourceId, isNotNull);
    expect(find.byIcon(Icons.graphic_eq), findsWidgets);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('点下载：逐首下载整张专辑并落库；出错时原因在按钮上方', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester);
    await act(tester, () => tester.tap(find.text('楼上的音乐')));
    await act(tester, () => tester.tap(find.text('夜航')));

    await act(tester, () => tester.tap(find.text('下载')));
    // 写文件是真实 IO：交替放真实时间与推帧，让下载跑完、界面跟上。
    for (var round = 0; round < 6; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await settle(tester, 2);
    }
    // 临时诊断。
    final dlScope = ProviderScope.containerOf(
      tester.element(find.text('播放')),
      listen: false,
    );
    final deps_ = dlScope.read(depsProvider);
    final dlRows = await flush(
      tester,
      () => deps_.db.select(deps_.db.downloadedTracks).get(),
    );
    // ignore: avoid_print
    print(
      'DIAG requests=${server.requests.take(14)} dlRows=${[for (final r in dlRows) r.trackKey]} errorText=${find.textContaining('没下载成').evaluate().length} '
      'snack=${find.textContaining('已下载').evaluate().length} '
      'dlButton=${find.textContaining('正在下载').evaluate().length}',
    );
    expect(find.textContaining('已下载 2 首'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.text('播放')),
      listen: false,
    );
    final keys = [
      for (final row in await flush(
        tester,
        () => container
            .read(depsProvider)
            .db
            .select(container.read(depsProvider).db.downloadedTracks)
            .get(),
      ))
        row.trackKey,
    ];
    expect(keys, hasLength(2));
    expect(keys.every((key) => key.startsWith('subsonic:')), isTrue);
    // 两首歌各发了一次流请求。
    expect(
      server.requests.where(
        (view) => view == 'stream.view' || view.contains('stream'),
      ),
      hasLength(2),
    );

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('下载中断：原因出现在按钮上方', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester);
    await act(tester, () => tester.tap(find.text('楼上的音乐')));
    await act(tester, () => tester.tap(find.text('夜航')));
    server.down = true;

    await act(tester, () => tester.tap(find.text('下载')));
    expect(find.textContaining('没下载成'), findsOneWidget);
    expect(find.textContaining('HTTP 503'), findsOneWidget);
    expect(find.textContaining('正在下载'), findsNothing);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('服务器连不上时说明原因；点重试能恢复', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester);
    server.down = true;
    await act(tester, () => tester.tap(find.text('楼上的音乐')));
    // 失败后会先自动重试两次（各等 0.4 秒和 0.8 秒），这段时间里是转圈，不是报错。
    expect(find.textContaining('HTTP 503'), findsNothing);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 900));
    await settle(tester);
    expect(find.textContaining('HTTP 503'), findsOneWidget);
    // 首轮加两次重试：首页的三个请求各发了三遍。
    expect(
      server.requests.where((view) => view == 'getAlbumList2.view'),
      hasLength(3),
    );

    server.down = false;
    await act(tester, () => tester.tap(find.text('重试')));
    expect(find.text('最近添加'), findsOneWidget);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 120)));
}

/// 假的 Subsonic 服务器：首页、专辑详情、封面各返回固定内容。
class FakeLibraryServer {
  bool down = false;
  final requests = <String>[];

  http.Response ok(Object? body) => http.Response(
    jsonEncode({
      'subsonic-response': {
        'status': 'ok',
        'version': '1.16.1',
        'type': 'navidrome',
        ..._spread(body),
      },
    }),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  static Map<String, Object?> _spread(Object? body) =>
      body is Map<String, Object?> ? body : const {};

  Map<String, Object?> album(String id, String name, int count) => {
    'id': id,
    'name': name,
    'artist': '远灯',
    'artistId': 'ar-1',
    'coverArt': id,
    'songCount': count,
    'duration': count * 200,
    'year': 2026,
    'created': '2026-05-01T09:30:00.000Z',
  };

  Map<String, Object?> song(
    String id,
    String title,
    int track, {
    int duration = 200,
  }) => {
    'id': id,
    'title': title,
    'album': '夜航',
    'artist': '远灯',
    'track': track,
    'coverArt': 'al-1',
    'duration': duration,
    'suffix': 'mp3',
    'bitRate': 320,
    'type': 'music',
  };

  Future<http.Response> handle(http.Request request) async {
    final view = request.url.path.split('/').last;
    requests.add(view);
    if (view == 'getCoverArt.view') {
      return http.Response('', 404);
    }
    if (down) {
      return http.Response('later', 503);
    }
    switch (view) {
      case 'ping.view':
        return ok({'serverVersion': '0.53.3'});
      case 'getAlbumList2.view':
        return ok({
          'albumList2': {
            'album': [album('al-1', '夜航', 2)],
          },
        });
      case 'getPlaylists.view':
        return ok({
          'playlists': {
            'playlist': [
              {'id': 'pl-1', 'name': '夜跑', 'songCount': 2},
            ],
          },
        });
      case 'getArtists.view':
        return ok({
          'artists': {
            'index': [
              {
                'name': 'Y',
                'artist': [
                  {'id': 'ar-1', 'name': '远灯', 'albumCount': 1},
                ],
              },
            ],
          },
        });
      case 'getAlbum.view':
        return ok({
          'album': {
            ...album('al-1', '夜航', 2),
            'song': [song('s-1', '夜车窗外', 1), song('s-2', '末班车站', 2)],
          },
        });
    }
    return ok(const {});
  }

  http.Client newClient() => MockClient(handle);
}
