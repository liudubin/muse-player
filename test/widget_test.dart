import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListTile, SizedBox;
import 'package:muse_player/app/app_dependencies.dart';
import 'package:muse_player/app/muse_app.dart';
import 'package:muse_player/data/db/database.dart';
import 'package:muse_player/features/player/queue_page.dart';

import 'support/fake_backend.dart';
import 'support/fake_bridge.dart';
import 'support/fake_folder_reader.dart';

/// 用内存数据库与假引擎把整个应用跑起来：
/// 空曲库 → 添加文件夹并扫描 → 点歌 → 迷你条 → 全屏播放页 → 队列。
void main() {
  late AppDependencies deps;
  late FakeBackend backend;
  late MuseDatabase db;
  late FakeFolderReader reader;
  final addedAt = DateTime(2026, 5, 1);

  /// 依赖是否已经在测试体内关闭；tearDown 只兜底。
  bool closed = false;

  /// 同步打印：节流版 debugPrint 靠定时器放行，在测试的模拟时间里不会输出。
  void mark(String text) => debugPrintSynchronously('MUSE $text');

  tearDown(() async {
    mark('TEARDOWN closed=$closed');
    if (!closed) {
      await deps.dispose();
      await backend.close();
      await db.close();
    }
  });

  /// 有界推进：页面转场 380 毫秒、淡入约 400 毫秒，1.2 秒足够。
  /// 不用 pumpAndSettle：画面里只要有持续动画它就等不到头。
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// 界面测试跑在模拟时间里，而数据库操作内部会排定时器，
  /// 所以启动依赖要放进真实异步区域，否则 await 会一直等下去。
  Future<void> pumpApp(WidgetTester tester) async {
    closed = false;
    mark('pumpApp begin');
    await tester.runAsync(() async {
      db = MuseDatabase(NativeDatabase.memory());
      backend = FakeBackend();
      reader = FakeFolderReader();
      deps = await AppDependencies.bootstrap(
        database: db,
        bridge: FakeBridge(),
        reader: reader,
        backend: backend,
        documentsDirectory: '/documents',
        now: () => addedAt,
        initializeAudioService: false,
      );
      mark('pumpApp bootstrap done');
    });
    mark('pumpApp real-time part returned');
    await tester.pumpWidget(MuseApp(deps: deps));
    await settle(tester);
    mark('pumpApp pumped');
  }

  /// 卸载界面后在模拟时间里关闭依赖：这些对象是在模拟时间里被界面订阅的，
  /// 关闭时的回调也排在模拟时间的队列上。启动关闭后不停推进帧，直到它自己完成；
  /// 放进真实异步区域去 await 反而会让两种时间互相等待。
  Future<void> closeApp(WidgetTester tester) async {
    mark('closeApp begin');
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    mark('closeApp unmounted');
    Object? failure;
    var done = false;
    deps.dispose().then(
      (_) {
        done = true;
      },
      onError: (Object error) {
        failure = error;
        done = true;
      },
    );
    for (var frame = 0; !done && frame < 200; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    backend.close();
    mark('closeApp dispose done=$done failure=$failure');
    expect(done, isTrue, reason: '关闭依赖在 200 帧内没有完成');
    expect(failure, isNull);
    closed = true;
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    mark('closeApp end');
  }

  Finder miniPlayer() => find.bySemanticsLabel(RegExp('正在播放：'));

  Finder inQueue(String text) =>
      find.descendant(of: find.byType(QueueSheet), matching: find.text(text));

  testWidgets('空曲库：说明三种导入方式，没有迷你播放条', (tester) async {
    final handle = tester.ensureSemantics();
    mark('TEST empty begin');
    await pumpApp(tester);

    expect(find.text('资料库'), findsWidgets);
    expect(find.text('还没有歌曲'), findsOneWidget);
    expect(find.text('添加文件夹'), findsOneWidget);
    expect(find.text('歌单'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('正在播放'), findsNothing);
    expect(miniPlayer(), findsNothing);
    mark('TEST empty asserts done');

    await closeApp(tester);
    handle.dispose();
    mark('TEST empty end');
  }, timeout: const Timeout(Duration(seconds: 90)));

  testWidgets('添加文件夹后歌曲出现；点歌播放，迷你条展开成全屏播放页，循环、切歌、队列、收起都可用', (tester) async {
    final handle = tester.ensureSemantics();
    mark('TEST flow begin');
    await pumpApp(tester);
    expect(find.text('还没有歌曲'), findsOneWidget);
    mark('TEST flow empty shown');

    // 用户添加一个文件夹并扫描。三首都没有内嵌封面，测试里不用解码图片。
    await tester.runAsync(() async {
      reader.files['/music/a.mp3'] = File(
        'test/fixtures/tags/id3v23_basic.mp3',
      ).readAsBytesSync();
      reader.files['/music/b.mp3'] = File(
        'test/fixtures/tags/id3v24_footer.mp3',
      ).readAsBytesSync();
      reader.files['/music/c.mp3'] = File(
        'test/fixtures/tags/id3v24_utf16be.mp3',
      ).readAsBytesSync();
      final folder = await deps.library.addPickedFolder(
        '/music',
        displayName: '我的音乐',
      );
      final report = await deps.library.scan(folder);
      mark('TEST flow scanned=${report?.addedOrUpdated}');
    });
    await settle(tester);
    mark('TEST flow list tiles=${find.byType(ListTile).evaluate().length}');

    expect(find.text('还没有歌曲'), findsNothing);
    expect(find.text('Night Song'), findsOneWidget);
    expect(find.text('Footer Tag'), findsOneWidget);
    expect(find.text('Big Endian Title'), findsOneWidget);
    expect(find.text('Muse Fixture · Fixture Album'), findsOneWidget);
    mark('TEST flow listed');

    await tester.tap(find.text('Big Endian Title'));
    await settle(tester);
    mark('TEST flow tapped');
    final position = deps.player.snapshot.queue.index!;
    final length = deps.player.snapshot.queue.items.length;
    expect(length, 3);
    expect(deps.player.snapshot.current?.title, 'Big Endian Title');
    expect(backend.isPlaying, isTrue);
    expect(miniPlayer(), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('正在播放：Big Endian Title，未知艺术家')),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('暂停'));
    await settle(tester);
    expect(backend.isPlaying, isFalse);
    expect(find.byTooltip('播放'), findsOneWidget);

    await tester.tap(find.byTooltip('下一首'));
    await settle(tester);
    expect(deps.player.snapshot.queue.index, (position + 1) % length);
    mark('TEST flow mini controls done');

    await tester.tap(miniPlayer());
    await settle(tester);
    mark('TEST flow opened');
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
    mark('TEST flow next on full screen');

    await tester.tap(find.byTooltip('打开播放队列'));
    await settle(tester);
    mark('TEST flow queue opened');
    expect(find.text('接下来播放'), findsOneWidget);
    expect(find.byTooltip('从队列移除'), findsNWidgets(3));
    final firstTitle = deps
        .player
        .snapshot
        .tracks[deps.player.snapshot.queue.items.first]
        ?.displayTitle;
    expect(inQueue(firstTitle!), findsOneWidget);

    await tester.tap(inQueue(firstTitle));
    await settle(tester);
    expect(deps.player.snapshot.queue.index, 0);
    expect(find.text('接下来播放'), findsNothing);

    await tester.tap(find.byTooltip('收起播放页'));
    await settle(tester);
    expect(find.text('正在播放'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('正在播放：$firstTitle')), findsOneWidget);
    mark('TEST flow collapsed');

    // 可点击目标都有可读的名字，文字对比度达标。
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    mark('TEST flow guidelines passed');

    await closeApp(tester);
    handle.dispose();
    mark('TEST flow end');
  }, timeout: const Timeout(Duration(seconds: 90)));
}
