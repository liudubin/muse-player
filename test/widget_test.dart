import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show CircularProgressIndicator, SizedBox;
import 'package:muse_player/app/app_dependencies.dart';
import 'package:muse_player/app/home_shell.dart';
import 'package:muse_player/app/muse_app.dart';
import 'package:muse_player/app/providers.dart';
import 'package:muse_player/data/db/database.dart';
import 'package:muse_player/domain/track.dart';
import 'package:muse_player/features/player/queue_page.dart';

import 'support/fake_backend.dart';
import 'support/fake_bridge.dart';
import 'support/fake_folder_reader.dart';
import 'support/tracks.dart';

/// 用内存数据库与假引擎把整个应用跑起来：资料库 → 点歌 → 迷你条 → 全屏播放页 → 队列。
void main() {
  late AppDependencies deps;
  late FakeBackend backend;
  late MuseDatabase db;
  final addedAt = DateTime(2026, 5, 1);

  final songs = [
    local('a').copyWith(artist: '歌手甲', album: '专辑一'),
    local('b').copyWith(artist: '歌手乙', album: '专辑二'),
    local('c').copyWith(artist: '歌手丙', album: '专辑三'),
  ];

  /// 依赖是否已经在测试体内关闭；tearDown 只兜底。
  bool closed = false;

  tearDown(() async {
    if (!closed) {
      await deps.dispose();
      await backend.close();
      await db.close();
    }
  });

  /// 有界推进：页面转场 380 毫秒、淡入约 400 毫秒，1.2 秒足够；
  /// 不用 pumpAndSettle，画面里只要有持续动画它就永远等不到头。
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// 界面测试跑在模拟时间里，而数据库操作内部会排定时器，
  /// 所以准备数据要放进真实异步区域，否则 await 会一直等下去。
  Future<void> pumpApp(WidgetTester tester, List<Track> tracks) async {
    closed = false;
    await tester.runAsync(() async {
      db = MuseDatabase(NativeDatabase.memory());
      backend = FakeBackend();
      deps = await AppDependencies.bootstrap(
        database: db,
        bridge: FakeBridge(),
        reader: FakeFolderReader(),
        backend: backend,
        documentsDirectory: '/documents',
        now: () => addedAt,
        initializeAudioService: false,
      );
        debugPrintSynchronously('STEP bootstrap done');
      if (tracks.isNotEmpty) {
        final folder = await deps.library.ensureBuiltInFolder();
        debugPrintSynchronously('STEP inserting ${tracks.length} rows');
        await db.upsertTracks([
          for (final track in tracks)
            trackRow(
              track.copyWith(location: null),
              folderId: folder.id,
              addedAt: addedAt,
            ),
        ]);
        debugPrintSynchronously('STEP inserted');
      }
    });
    await tester.pumpWidget(MuseApp(deps: deps));
    debugPrintSynchronously('STEP pumped');
    await settle(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeShell)),
    );
    debugPrintSynchronously(
      'STEP tracks=${container.read<AsyncValue<List<Track>>>(tracksProvider)}',
    );
    await tester.runAsync(() async {
      final rows = (await db.allTracks()).length;
      final folders = (await db.allFolders()).length;
      debugPrintSynchronously('STEP rows in db=$rows folders=$folders');
    });
    debugPrintSynchronously(
      'STEP visible A=${find.text('A').evaluate().length} loading=${find.byType(CircularProgressIndicator).evaluate().length}',
    );
  }

  /// 卸载界面并关闭依赖后再推进几帧：数据库关闭时会排一个零时长的清理任务，
  /// 留到测试框架检查时就成了「挂起的定时器」。必须在测试体内做完，不能放进 tearDown。
  Future<void> closeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await tester.runAsync(() async {
      await deps.dispose();
      await backend.close();
      await db.close();
    });
    closed = true;
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
  }

  Finder miniPlayer() => find.bySemanticsLabel(RegExp('正在播放：'));

  Finder inQueue(String text) =>
      find.descendant(of: find.byType(QueueSheet), matching: find.text(text));

  testWidgets('空曲库：说明三种导入方式，没有迷你播放条', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester, const []);

    expect(find.text('资料库'), findsWidgets);
    expect(find.text('还没有歌曲'), findsOneWidget);
    expect(find.text('添加文件夹'), findsOneWidget);
    expect(find.text('歌单'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('正在播放'), findsNothing);
    expect(miniPlayer(), findsNothing);
    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('点一首歌开始播放，迷你条出现并能收发播放控制', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester, songs);
    debugPrintSynchronously('STEP pumpApp');

    expect(find.text('A'), findsOneWidget);
    expect(find.text('歌手乙 · 专辑二'), findsOneWidget);

    await tester.tap(find.text('B'));
    debugPrintSynchronously('STEP tap B');
    await settle(tester);

    expect(backend.index, 1);
    expect(backend.isPlaying, isTrue);
    expect(miniPlayer(), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('正在播放：B，歌手乙')), findsOneWidget);

    await tester.tap(find.byTooltip('暂停'));
    debugPrintSynchronously('STEP tap pause');
    await settle(tester);
    expect(backend.isPlaying, isFalse);
    expect(find.byTooltip('播放'), findsOneWidget);

    await tester.tap(find.byTooltip('下一首'));
    debugPrintSynchronously('STEP tap next');
    await settle(tester);
    expect(backend.index, 2);
    expect(find.bySemanticsLabel(RegExp('正在播放：C，歌手丙')), findsOneWidget);
    await closeApp(tester);
    debugPrintSynchronously('STEP close');
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('迷你条展开成全屏播放页：循环切换、切歌、队列、收起都可用，可点目标有名字、文字对比达标', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester, songs);

    await tester.tap(find.text('A'));
    await settle(tester);
    await tester.tap(miniPlayer());
    await settle(tester);

    expect(find.text('正在播放'), findsOneWidget);
    expect(find.byTooltip('收起播放页'), findsOneWidget);
    expect(find.byTooltip('上一首'), findsOneWidget);
    expect(find.byTooltip('下一首'), findsOneWidget);
    expect(find.byTooltip('随机播放'), findsOneWidget);
    expect(find.byTooltip('列表循环'), findsOneWidget);
    expect(find.byTooltip('暂停'), findsOneWidget);

    // 关闭循环 → 列表循环 → 单曲循环 → 关闭循环，点一次换一种。
    await tester.tap(find.byTooltip('列表循环'));
    await settle(tester);
    expect(deps.player.snapshot.repeat.name, 'all');
    expect(find.byTooltip('单曲循环'), findsOneWidget);

    await tester.tap(find.byTooltip('下一首'));
    await settle(tester);
    expect(deps.player.snapshot.current?.title, 'B');

    await tester.tap(find.byTooltip('打开播放队列'));
    await settle(tester);
    expect(find.text('接下来播放'), findsOneWidget);
    expect(inQueue('C'), findsOneWidget);
    expect(find.byTooltip('从队列移除'), findsNWidgets(3));

    await tester.tap(inQueue('C'));
    await settle(tester);
    expect(deps.player.snapshot.current?.title, 'C');
    expect(find.text('接下来播放'), findsNothing);

    await tester.tap(find.byTooltip('收起播放页'));
    await settle(tester);
    expect(find.text('正在播放'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('正在播放：C，歌手丙')), findsOneWidget);

    // 可点击目标都有可读的名字，文字对比度达标。
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await closeApp(tester);
    handle.dispose();
  }, timeout: const Timeout(Duration(seconds: 90)));
}
