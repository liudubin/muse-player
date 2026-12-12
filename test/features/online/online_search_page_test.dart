import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muse_player/app/app_dependencies.dart';
import 'package:muse_player/app/demo.dart';
import 'package:muse_player/app/providers.dart';
import 'package:muse_player/data/online/netease/netease_source.dart';
import 'package:muse_player/data/settings/secret_store.dart';
import 'package:muse_player/domain/library_models.dart';
import 'package:muse_player/domain/track.dart';
import 'package:muse_player/features/online/netease_providers.dart';
import 'package:muse_player/features/online/online_search_page.dart';
import 'package:muse_player/features/settings/server_providers.dart';

import '../../support/fake_bridge.dart';

void main() {
  late _FakeSource source;
  late _MemorySecrets secrets;
  late AppDependencies deps;

  setUp(() {
    source = _FakeSource();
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

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final directory = Directory.systemTemp.createTempSync('muse-netease-');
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
          neteaseSourceProvider.overrideWith((ref) async => source),
        ],
        child: const MaterialApp(home: OnlineSearchPage(platform: 'netease')),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(SearchBar), text);
    // 防抖 400 毫秒 + 搜索的 microtask。
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('空查询时提示输入', (tester) async {
    await pumpPage(tester);
    expect(find.text('输入歌名或歌手开始搜索'), findsOneWidget);
  });

  testWidgets('输入后列出结果', (tester) async {
    await pumpPage(tester);
    await type(tester, '夜车');
    expect(find.text('夜车窗外'), findsOneWidget);
    expect(find.text('远灯 · 通勤'), findsOneWidget);
    expect(source.queried, '夜车');
  });

  testWidgets('没结果时说没有', (tester) async {
    source.empty = true;
    await pumpPage(tester);
    await type(tester, '不存在');
    expect(find.text('没有找到'), findsOneWidget);
  });

  testWidgets('搜索出错时显示原因', (tester) async {
    source.error = '连不上网易云音乐';
    await pumpPage(tester);
    await type(tester, 'x');
    expect(find.text('连不上网易云音乐'), findsOneWidget);
  });

  testWidgets('没登录时提示去登录', (tester) async {
    await pumpPage(tester);
    expect(find.text('去登录'), findsOneWidget);
  });

  testWidgets('登录后不提示', (tester) async {
    secrets.values[neteaseCookieKey] = 'MUSIC_U=x';
    await pumpPage(tester);
    await tester.pump();
    expect(find.text('去登录'), findsNothing);
  });
}

class _FakeSource implements NetEaseSource {
  String? error;
  bool empty = false;
  String? queried;

  @override
  Future<SearchResults> search(String query) async {
    queried = query;
    if (error != null) throw MusicSourceException(error!);
    if (empty) return const SearchResults();
    return const SearchResults(
      tracks: [
        Track(
          id: TrackId(kind: SourceKind.online, value: 'netease:1'),
          title: '夜车窗外',
          artist: '远灯',
          album: '通勤',
          duration: Duration(seconds: 232),
        ),
      ],
    );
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
