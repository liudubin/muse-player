import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart'
    show
        Brightness,
        ChoiceChip,
        Icons,
        MaterialApp,
        Size,
        SizedBox,
        TextField,
        TextInputAction;
import 'package:muse_player/app/app_dependencies.dart';
import 'package:muse_player/app/demo.dart';
import 'package:muse_player/app/home_shell.dart';
import 'package:muse_player/app/providers.dart';
import 'package:muse_player/app/theme.dart';
import 'package:muse_player/data/radio/radio_browser_api.dart';
import 'package:muse_player/features/radio/radio_providers.dart';

import '../../support/fake_bridge.dart';

String stationJson(String uuid, String name, {String tag = 'jazz'}) =>
    jsonEncode({
      'stationuuid': uuid,
      'name': name,
      'url': 'https://example.com/$uuid',
      'url_resolved': 'https://edge.example.com/$uuid/128',
      'tags': tag,
      'country': 'The Netherlands',
      'countrycode': 'NL',
      'codec': 'AAC',
      'bitcode': 128,
    });

void main() {
  late AppDependencies deps;
  late RadioBrowserApi api;
  late GoRouter router;
  final requests = <http.Request>[];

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

  Future<void> settle(WidgetTester tester) async {
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> pumpRadio(
    WidgetTester tester,
    Future<http.Response> Function(http.Request) handler,
  ) async {
    requests.clear();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final directory = Directory.systemTemp.createTempSync('muse-radio-');
    addTearDown(() => directory.deleteSync(recursive: true));
    api = RadioBrowserApi(
      client: MockClient((request) async {
        requests.add(request);
        return handler(request);
      }),
    );
    deps = await flush(
      tester,
      () => bootstrapDemo(
        documentsDirectory: directory.path,
        writeCovers: false,
        bridge: FakeBridge(),
      ),
    );
    router = buildRouter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          depsProvider.overrideWithValue(deps),
          radioBrowserApiProvider.overrideWithValue(api),
        ],
        child: MaterialApp.router(
          theme: museTheme(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    router.go('/radio');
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
    api.close();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  /// 让一次点击之后的保存、读取和界面刷新都做完。
  /// 点击本身是受保护的测试接口，必须先等它返回，再推进帧；不能塞进 [flush] 里。
  Future<void> act(WidgetTester tester, Future<void> Function() action) async {
    await action();
    await settle(tester);
  }

  testWidgets('刚进来：还没有收藏，搜索框有标签，有一排标签可以点', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpRadio(tester, (request) async => http.Response('[]', 200));

    expect(find.text('电台'), findsNWidgets(2));
    expect(find.text('资料库'), findsOneWidget);
    expect(find.text('歌单'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
    expect(find.textContaining('还没有收藏的电台'), findsOneWidget);
    expect(find.text('搜索电台'), findsOneWidget);
    expect(find.text('输入电台名字'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'jazz'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'news'), findsOneWidget);
    expect(find.text('点一个标签，或者搜一个名字。'), findsOneWidget);
    expect(requests, isEmpty);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('点标签，点一台电台就开始播放它；正在播放的电台显示暂停', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpRadio(
      tester,
      (request) async =>
          http.Response('[${stationJson('u1', 'Night Waves Radio')}]', 200),
    );

    await tester.tap(find.widgetWithText(ChoiceChip, 'jazz'));
    await settle(tester);

    expect(requests.single.url.path, '/json/stations/search');
    expect(requests.single.url.queryParameters['tag'], 'jazz');
    expect(find.text('Night Waves Radio'), findsOneWidget);
    expect(find.text('jazz · 128 kbps · AAC · NL'), findsOneWidget);

    await act(tester, () async {
      await tester.tap(find.text('Night Waves Radio'));
    });

    final current = deps.player.snapshot.current;
    expect(current?.title, 'Night Waves Radio');
    expect(current?.location.toString(), 'https://edge.example.com/u1/128');
    expect(current?.duration, isNull);
    expect(deps.player.snapshot.playing, isTrue);
    // 列表行会把子节点的语义合并进自己，所以直接找正在播放的图标。
    expect(find.byIcon(Icons.graphic_eq), findsWidgets);
    // 电台行和迷你条上都有暂停。
    expect(find.byTooltip('暂停'), findsWidgets);

    await act(tester, () async {
      await tester.tap(find.byTooltip('暂停').first);
    });
    expect(deps.player.snapshot.playing, isFalse);
    expect(find.byTooltip('播放Night Waves Radio'), findsOneWidget);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('收藏一台电台后它出现在「我的电台」；取消收藏可以撤销', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpRadio(
      tester,
      (request) async =>
          http.Response('[${stationJson('u1', 'Night Waves Radio')}]', 200),
    );
    await tester.tap(find.widgetWithText(ChoiceChip, 'jazz'));
    await settle(tester);

    await act(tester, () async {
      await tester.tap(find.byTooltip('收藏「Night Waves Radio」'));
    });
    expect(await deps.db.radioStationByUuid('u1'), isNotNull);
    expect(find.text('Night Waves Radio'), findsNWidgets(2));
    expect(find.textContaining('还没有收藏的电台'), findsNothing);
    expect(find.byTooltip('取消收藏「Night Waves Radio」'), findsNWidgets(2));

    await act(tester, () async {
      await tester.tap(find.byTooltip('取消收藏「Night Waves Radio」').first);
    });
    expect(await deps.db.radioStationByUuid('u1'), isNull);
    expect(find.text('已取消收藏「Night Waves Radio」'), findsOneWidget);

    await act(tester, () async {
      await tester.tap(find.text('撤销'));
    });
    expect(await deps.db.radioStationByUuid('u1'), isNotNull);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('搜索：带上搜索词；没有结果时说清楚；清空搜索词回到标签浏览', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpRadio(tester, (request) async => http.Response('[]', 200));

    await tester.enterText(find.byType(TextField), 'night');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);

    expect(requests.single.url.queryParameters['name'], 'night');
    expect(find.text('搜索结果'), findsOneWidget);
    expect(find.text('没有找到名字里有「night」的电台。'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'jazz'), findsNothing);

    await tester.tap(find.byTooltip('清除搜索词'));
    await settle(tester);
    expect(find.widgetWithText(ChoiceChip, 'jazz'), findsOneWidget);
    expect(find.text('按标签浏览'), findsOneWidget);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('目录连不上时说明原因，点重试能恢复', (tester) async {
    final handle = tester.ensureSemantics();
    var failing = true;
    await pumpRadio(
      tester,
      (request) async => failing
          ? http.Response('busy', 503)
          : http.Response('[${stationJson('u2', 'News Talk')}]', 200),
    );

    await tester.tap(find.widgetWithText(ChoiceChip, 'news'));
    await settle(tester);
    expect(find.text('电台目录暂时连不上'), findsOneWidget);

    failing = false;
    await tester.tap(find.text('重试'));
    await settle(tester);
    expect(find.text('News Talk'), findsOneWidget);
    expect(find.text('电台目录暂时连不上'), findsNothing);

    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));
}
