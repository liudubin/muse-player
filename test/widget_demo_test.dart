import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show ListTile, NavigationBar, Size, SizedBox;
import 'package:muse_player/app/app_dependencies.dart';
import 'package:muse_player/app/demo.dart';
import 'package:muse_player/app/muse_app.dart';
import 'package:muse_player/features/player/queue_page.dart';

import 'support/fake_bridge.dart';

/// 演示模式的三个画面：资料库、全屏播放页、队列。全程留在模拟时间里。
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

  /// 推进指定时长：页面转场、封面到位后的淡入、演示计划的延时都在里面。
  Future<void> advance(WidgetTester tester, Duration total) async {
    var remaining = total;
    while (remaining > Duration.zero) {
      const step = Duration(milliseconds: 200);
      await tester.pump(step);
      remaining -= step;
    }
  }

  Future<void> pumpDemo(
    WidgetTester tester,
    String screen, {
    required Duration settleFor,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final directory = Directory.systemTemp.createTempSync('muse-demo-');
    addTearDown(() => directory.deleteSync(recursive: true));
    deps = await flush(
      tester,
      // 不写封面：测试里不去解码图片，画面显示占位封面。
      () => bootstrapDemo(
        documentsDirectory: directory.path,
        writeCovers: false,
        bridge: FakeBridge(),
      ),
    );
    await tester.pumpWidget(
      MuseApp(
        deps: deps,
        demo: DemoPlan(screen: screen),
      ),
    );
    await advance(tester, settleFor);
  }

  Future<void> closeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await flush(tester, deps.handler.dispose);
    await flush(tester, deps.snapshots.dispose);
    await flush(tester, deps.player.dispose);
    await flush(tester, deps.library.dispose);
    await flush(tester, deps.db.close);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('画面 library：资料库里是七首演示曲目', (tester) async {
    await pumpDemo(
      tester,
      'library',
      settleFor: const Duration(milliseconds: 1400),
    );

    expect(find.text('还没有歌曲'), findsNothing);
    expect(find.byType(ListTile), findsNWidgets(7));
    // 「夜车窗外」在「最近在听」的卡片里和列表里各一次。
    expect(find.text('夜车窗外'), findsNWidgets(2));
    expect(find.text('最近在听'), findsOneWidget);
    expect(find.text('远灯 · 通勤'), findsNWidgets(2));
    expect(find.text('3:52'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('正在播放：')), findsNothing);

    await closeApp(tester);
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('画面 now-playing：自动开始播放并停在全屏播放页', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpDemo(
      tester,
      'now-playing',
      settleFor: const Duration(milliseconds: 2000),
    );

    expect(find.text('正在播放'), findsOneWidget);
    expect(find.text('夜车窗外'), findsWidgets);
    expect(find.text('远灯'), findsWidgets);
    // 进度定在 1:34 起步：演示引擎每秒往前走一格，所以只断言它在 1:30 到 1:39 之间。
    expect(find.textContaining(RegExp(r'^1:3\d$')), findsOneWidget);
    // 下层资料库已被导航标为离屏，总时长只出现在全屏播放页。
    expect(find.text('3:52'), findsOneWidget);
    expect(find.bySemanticsLabel('暂停'), findsOneWidget);
    expect(find.byTooltip('收起播放页'), findsOneWidget);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('画面 queue：在全屏播放页上打开播放队列', (tester) async {
    final handle = tester.ensureSemantics();
    // 队列要等演示计划的延时走完才打开，多推进一会儿。
    await pumpDemo(
      tester,
      'queue',
      settleFor: const Duration(milliseconds: 3200),
    );

    expect(find.byType(QueueSheet), findsOneWidget);
    expect(find.text('接下来播放'), findsOneWidget);
    expect(find.text('慢船'), findsOneWidget);
    expect(find.byTooltip('从队列移除'), findsNWidgets(7));

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('画面 radio：电台页有两台收藏，jazz 标签下三台，不联网', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpDemo(
      tester,
      'radio',
      settleFor: const Duration(milliseconds: 2200),
    );

    expect(find.text('我的电台'), findsOneWidget);
    expect(find.text('夜航电台'), findsOneWidget);
    expect(find.text('晨间新闻'), findsOneWidget);
    expect(find.text('Night Waves Radio'), findsOneWidget);
    expect(find.text('Blue Harbor Jazz'), findsOneWidget);
    expect(find.text('City Pop 88'), findsNothing);
    expect(find.byTooltip('取消收藏「夜航电台」'), findsOneWidget);
    expect(find.byTooltip('收藏「Night Waves Radio」'), findsOneWidget);
    expect(find.textContaining('电台目录暂时连不上'), findsNothing);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('画面 settings：设置页里有一台预置的服务器', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpDemo(
      tester,
      'settings',
      settleFor: const Duration(milliseconds: 2200),
    );

    // 「设置」是页面大标题（SliverAppBar.large 同时渲染收起与展开两个）、底部页签的标签。
    expect(find.text('设置'), findsNWidgets(3));
    expect(find.text('服务器'), findsOneWidget);
    expect(find.text('家里的音乐'), findsOneWidget);
    expect(find.text('music.demo.example.com · Subsonic 兼容'), findsOneWidget);
    expect(find.text('添加服务器'), findsOneWidget);
    expect(find.textContaining('还没有添加服务器'), findsNothing);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('画面 server-form：盖在页签外壳上的添加服务器表单', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpDemo(
      tester,
      'server-form',
      settleFor: const Duration(milliseconds: 2600),
    );

    expect(find.text('添加服务器'), findsOneWidget);
    expect(find.text('服务器地址'), findsOneWidget);
    expect(find.text('用户名'), findsOneWidget);
    expect(find.text('密码'), findsOneWidget);
    expect(find.text('名字（可选）'), findsOneWidget);
    expect(find.text('测试连接'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('画面 server：服务器首页有最近添加、歌单与艺人，内容是固定的', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpDemo(
      tester,
      'server',
      settleFor: const Duration(milliseconds: 3200),
    );

    expect(find.text('最近添加'), findsOneWidget);
    expect(find.text('夜航'), findsOneWidget);
    expect(find.text('慢船'), findsOneWidget);
    expect(find.text('夜跑'), findsOneWidget);
    expect(find.text('12 首'), findsOneWidget);
    expect(find.text('远灯'), findsWidgets);
    // 苏晚既是专辑的署名，也是艺人一排里的标签。
    expect(find.text('苏晚'), findsNWidgets(2));
    expect(find.textContaining('HTTP'), findsNothing);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('画面 server-album：专辑页有封面、说明、播放和曲目', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpDemo(
      tester,
      'server-album',
      settleFor: const Duration(milliseconds: 3600),
    );

    expect(find.text('夜航'), findsOneWidget);
    expect(find.text('远灯 · 2026'), findsOneWidget);
    expect(find.textContaining('6 首'), findsOneWidget);
    expect(find.text('播放'), findsOneWidget);
    expect(find.text('夜车窗外'), findsOneWidget);
    expect(find.text('隧道尽头'), findsOneWidget);

    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));
}
