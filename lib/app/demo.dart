import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;

import '../audio/silent_backend.dart';
import '../data/db/database.dart';
import '../data/library/library_scanner.dart' show joinPath;
import '../data/providers/server_connector.dart';
import '../data/radio/radio_browser_api.dart';
import '../data/settings/secret_store.dart';
import '../domain/radio_station.dart';
import '../domain/server.dart';
import '../domain/track.dart';
import '../features/player/queue_page.dart';
import '../features/radio/radio_providers.dart';
import '../features/settings/server_providers.dart';
import '../platform/native_bridge.dart';
import 'app_dependencies.dart';

/// 截图与预览用的启动参数：`--muse-demo` 开启演示模式，`--muse-screen=<画面>` 指定停在哪一页。
class DemoPlan {
  const DemoPlan({required this.screen});

  final String screen;

  static const screens = [
    'library',
    'now-playing',
    'queue',
    'radio',
    'settings',
    'server-form',
  ];

  /// 参数里没有 `--muse-demo` 时返回 null，应用按正常方式启动。
  static DemoPlan? parse(List<String> args) {
    if (!args.contains('--muse-demo')) {
      return null;
    }
    const prefix = '--muse-screen=';
    for (final arg in args) {
      if (arg.startsWith(prefix)) {
        final name = arg.substring(prefix.length);
        if (screens.contains(name)) {
          return DemoPlan(screen: name);
        }
      }
    }
    return const DemoPlan(screen: 'library');
  }

  /// 同时看两种来源。iOS 上以 `SIMCTL_CHILD_` 开头的环境变量会原样交给被启动的应用，
  /// 比 `simctl launch` 后面的命令行参数可靠，所以截图流程优先用它。
  static DemoPlan? detect({
    required List<String> args,
    required Map<String, String> environment,
  }) {
    final fromEnvironment = environment['MUSE_DEMO_SCREEN'];
    if (fromEnvironment != null) {
      return DemoPlan(
        screen: screens.contains(fromEnvironment) ? fromEnvironment : 'library',
      );
    }
    return parse(args);
  }

  static const planFile = '.muse-demo-plan.json';

  /// 从文档目录里的计划文件读取，内容形如 `{"screen":"now-playing"}`。
  /// 截图流程在启动前把它写进应用容器：文件系统没有歧义，
  /// 而 `simctl launch` 的命令行参数和环境变量在隐式引擎模板下都到不了 Dart 入口。
  /// 文件不存在或内容不合法时返回 null。
  static Future<DemoPlan?> readPlan(String documentsDirectory) async {
    final file = File(joinPath(documentsDirectory, planFile));
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) {
        return null;
      }
      final screen = decoded['screen'];
      if (screen is! String) {
        return null;
      }
      return DemoPlan(screen: screens.contains(screen) ? screen : 'library');
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }
}

/// 演示曲目：几张虚构的中文专辑。封面是公开授权的照片，来源与许可见 assets/demo/CREDITS.md。
class DemoCatalog {
  const DemoCatalog._();

  static const coverAssetPrefix = 'assets/demo/covers/cover-';
  static const coverCount = 4;

  /// [coverPaths] 把封面序号映射到本地文件；没有写出的封面传 null，界面会显示占位封面。
  static List<Track> tracks(Map<int, String> coverPaths) {
    var number = 0;
    Track make(
      String title,
      String artist,
      String album,
      int seconds,
      int cover,
    ) {
      number += 1;
      return Track(
        id: TrackId(
          kind: SourceKind.local,
          value: 'demo/${number.toString().padLeft(2, '0')}.mp3',
        ),
        title: title,
        artist: artist,
        album: album,
        trackNumber: number,
        duration: Duration(seconds: seconds),
        coverPath: coverPaths[cover],
      );
    }

    return [
      make('夜车窗外', '远灯', '通勤', 232, 1),
      make('末班车站', '远灯', '通勤', 258, 1),
      make('雾谷', '林间电台', '晨雾', 306, 4),
      make('山的呼吸', '林间电台', '晨雾', 273, 2),
      make('海上来信', '苏晚', '慢船', 227, 3),
      make('慢船', '苏晚', '慢船', 372, 3),
      make('灯下', '木岛', '夜航', 245, 1),
    ];
  }
}

/// 截图用的电台目录：永远返回同一批虚构电台，不联网。
class DemoRadioDirectory extends RadioBrowserApi {
  DemoRadioDirectory() : super(client: _FixedClient('[]'));

  @override
  Future<List<RadioStation>> search({
    String? name,
    String? tag,
    String? country,
    int limit = 40,
  }) async {
    // 留一点时间让加载状态过去。
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final stations = demoStations();
    final text = (name ?? '').trim().toLowerCase();
    if (text.isNotEmpty) {
      return [
        for (final station in stations)
          if (station.name.toLowerCase().contains(text) ||
              station.tags.any((item) => item.contains(text)))
            station,
      ];
    }
    final wanted = (tag ?? '').trim().toLowerCase();
    return [
      for (final station in stations)
        if (wanted.isEmpty || station.tags.contains(wanted)) station,
    ];
  }
}

/// 只会返回固定内容的 HTTP 客户端，给不联网的假目录当底座。
class _FixedClient extends http.BaseClient {
  _FixedClient(this.body);

  final String body;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

/// 截图时预置的一台服务器。地址指向不存在的域名。
final kDemoServer = ServerConfig(
  id: 'demo-server',
  kind: SourceKind.subsonic,
  name: '家里的音乐',
  address: Uri.parse('https://music.demo.example.com'),
  username: 'listen',
  deviceId: 'demo-device',
  serverVersion: '0.53.3',
  createdAt: DateTime(2026, 5, 1, 9),
);

/// 截图时预置为收藏的两台电台。
const kDemoFavoriteStationIds = {'demo-night', 'demo-news'};

/// 一批虚构的电台，给截图与预览用；地址都指向不存在的域名。
List<RadioStation> demoStations() => [
  RadioStation(
    uuid: 'demo-night',
    name: '夜航电台',
    streamUrl: Uri.parse('https://demo.example.com/night/128'),
    homepage: Uri.parse('https://demo.example.com/night'),
    tags: ['night', 'chill'],
    country: '中国',
    countryCode: 'CN',
    codec: 'AAC',
    bitrate: 128,
  ),
  RadioStation(
    uuid: 'demo-news',
    name: '晨间新闻',
    streamUrl: Uri.parse('https://demo.example.com/news/64'),
    tags: ['news'],
    country: '中国',
    countryCode: 'CN',
    codec: 'MP3',
    bitrate: 64,
  ),
  RadioStation(
    uuid: 'demo-jazz-1',
    name: 'Night Waves Radio',
    streamUrl: Uri.parse('https://demo.example.com/jazz/1/192'),
    homepage: Uri.parse('https://demo.example.com/jazz/1'),
    tags: ['jazz', 'night'],
    country: 'The Netherlands',
    countryCode: 'NL',
    codec: 'AAC',
    bitrate: 192,
  ),
  RadioStation(
    uuid: 'demo-jazz-2',
    name: 'Blue Harbor Jazz',
    streamUrl: Uri.parse('https://demo.example.com/jazz/2/128'),
    tags: ['jazz'],
    country: 'United States',
    countryCode: 'US',
    codec: 'AAC',
    bitrate: 128,
  ),
  RadioStation(
    uuid: 'demo-jazz-3',
    name: 'Late Night Swing',
    streamUrl: Uri.parse('https://demo.example.com/jazz/3/128'),
    tags: ['jazz', 'swing'],
    country: 'United Kingdom',
    countryCode: 'GB',
    codec: 'MP3',
    bitrate: 128,
  ),
  RadioStation(
    uuid: 'demo-pop-1',
    name: 'City Pop 88',
    streamUrl: Uri.parse('https://demo.example.com/pop/1/128'),
    tags: ['pop'],
    country: 'Japan',
    countryCode: 'JP',
    codec: 'AAC',
    bitrate: 128,
  ),
];

/// 以演示模式启动：内存数据库、预置曲目、不出声的引擎。正常使用不会走到这里。
Future<AppDependencies> bootstrapDemo({
  required String documentsDirectory,
  DateTime Function()? now,
  bool writeCovers = true,
  NativeBridge? bridge,
}) async {
  final coverPaths = <int, String>{};
  if (writeCovers) {
    // 封面写成普通文件，这样封面组件、背景取色和锁屏封面都走同一条路径。
    final covers = joinPath(documentsDirectory, 'DemoCovers');
    await Directory(covers).create(recursive: true);
    for (var i = 1; i <= DemoCatalog.coverCount; i++) {
      final name = 'cover-${i.toString().padLeft(2, '0')}.jpg';
      final data = await rootBundle.load(
        '${DemoCatalog.coverAssetPrefix}${i.toString().padLeft(2, '0')}.jpg',
      );
      final file = File(joinPath(covers, name));
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      coverPaths[i] = file.path;
    }
  }
  final db = MuseDatabase(NativeDatabase.memory());
  final deps = await AppDependencies.bootstrap(
    database: db,
    bridge: bridge,
    backend: SilentBackend(),
    documentsDirectory: documentsDirectory,
    now: now,
    initializeAudioService: false,
  );
  final folder = await deps.library.ensureBuiltInFolder();
  await db.upsertTracks([
    for (final track in DemoCatalog.tracks(coverPaths))
      trackRow(track, folderId: folder.id, addedAt: DateTime(2026, 1, 1)),
  ]);
  return deps;
}

/// 按计划把应用带到指定画面，供截图使用。要在第一帧画出来之后调用。
Future<void> runDemoPlan(
  DemoPlan plan,
  AppDependencies deps,
  GoRouter router,
) async {
  if (plan.screen == 'library') {
    return;
  }
  if (plan.screen == 'radio') {
    // 预置两台收藏的电台，打开电台页并选中 jazz 标签。目录是固定的假数据，截图可复现。
    final now = DateTime.now();
    for (final station in demoStations()) {
      if (kDemoFavoriteStationIds.contains(station.uuid)) {
        await deps.db.saveRadioStation(station, addedAt: now);
      }
    }
    router.go('/radio');
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final context = router.routerDelegate.navigatorKey.currentContext;
    if (context != null && context.mounted) {
      ProviderScope.containerOf(
        context,
        listen: false,
      ).read(radioCatalogProvider.notifier).browseTag('jazz');
    }
    return;
  }
  if (plan.screen == 'settings' || plan.screen == 'server-form') {
    // 预置一台服务器，设置页才有东西可看；密码只在内存里。
    await deps.db.upsertServer(kDemoServer);
    final container = router.routerDelegate.navigatorKey.currentContext;
    if (container != null && container.mounted) {
      await ProviderScope.containerOf(container, listen: false)
          .read(secretStoreProvider)
          .write(ServerConnector.passwordKey(kDemoServer.id), 'demo');
    }
    router.go('/settings');
    await Future<void>.delayed(const Duration(milliseconds: 800));
    if (plan.screen == 'server-form') {
      router.push('/settings/servers/new');
    }
    return;
  }
  final tracks = [
    for (final row in await deps.db.allTracks())
      row.toDomain(folderRoot: deps.library.importedDirectory),
  ];
  if (tracks.isEmpty) {
    return;
  }
  final start = tracks.indexWhere((track) => track.title == '夜车窗外');
  await deps.player.setTracks(
    tracks,
    startIndex: start < 0 ? 0 : start,
    autoplay: true,
  );
  await deps.player.seek(const Duration(seconds: 94));
  await Future<void>.delayed(const Duration(milliseconds: 700));
  router.push('/now-playing');
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  if (plan.screen == 'queue') {
    final context = router.routerDelegate.navigatorKey.currentContext;
    if (context != null && context.mounted) {
      await showQueuePage(context, deps.player, deps.player.snapshot);
    }
  }
}
