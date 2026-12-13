import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;

import '../audio/silent_backend.dart';
import '../data/db/database.dart';
import '../data/library/library_scanner.dart' show joinPath;
import '../data/lyrics/lrc.dart';
import '../data/providers/server_connector.dart';
import '../data/radio/radio_browser_api.dart';
import '../domain/radio_station.dart';
import '../domain/server.dart';
import '../domain/track.dart';
import '../features/player/queue_page.dart';
import '../features/radio/radio_providers.dart';
import '../features/settings/server_providers.dart';
import '../platform/native_bridge.dart';
import 'app_dependencies.dart';

/// 截图与预览用的启动参数：`--muse-demo` 开启演示模式，`--muse-screen=<画面>` 指定停在哪一页。
/// 演示用的歌词：给正在播的那首（「夜车窗外」）配一段，时间按演示的播放位置（94 秒）排，
/// 截图时当前行落在视口中间。
/// 演示用的歌词：给「夜车窗外」配一段，时间按演示的播放位置（94 秒）排，
/// 截图时当前行落在视口中间。常量构造，provider 覆盖能用 const。
const Lyrics kDemoLyrics = Lyrics(
  lines: [
    LyricLine(at: Duration(minutes: 00, seconds: 00), text: '夜车窗外'),
    LyricLine(at: Duration(minutes: 00, seconds: 04), text: '路灯一盏一盏往后退'),
    LyricLine(at: Duration(minutes: 00, seconds: 08), text: '你靠着窗睡着了'),
    LyricLine(at: Duration(minutes: 00, seconds: 12), text: '我把音量调低了一点'),
    LyricLine(at: Duration(minutes: 00, seconds: 16), text: '城市在玻璃上流成一条河'),
    LyricLine(at: Duration(minutes: 00, seconds: 20), text: '我们谁都没说话'),
    LyricLine(at: Duration(minutes: 00, seconds: 24), text: '电台里放着一首老歌'),
    LyricLine(at: Duration(minutes: 00, seconds: 28), text: '是你在 KTV 唱过的那首'),
    LyricLine(at: Duration(minutes: 00, seconds: 32), text: '你当时站在沙发上说'),
    LyricLine(at: Duration(minutes: 00, seconds: 36), text: '这首要唱给十年后的自己'),
    LyricLine(at: Duration(minutes: 00, seconds: 40), text: '十年后就是这个晚上'),
    LyricLine(at: Duration(minutes: 00, seconds: 44), text: '你却不记得这句了'),
    LyricLine(at: Duration(minutes: 00, seconds: 48), text: '我也没有提醒你'),
    LyricLine(at: Duration(minutes: 00, seconds: 52), text: '车过了江'),
    LyricLine(at: Duration(minutes: 00, seconds: 56), text: '桥上的灯是暖黄色的'),
    LyricLine(at: Duration(minutes: 01, seconds: 00), text: '你说想看海'),
    LyricLine(at: Duration(minutes: 01, seconds: 04), text: '这条路不经过海'),
    LyricLine(at: Duration(minutes: 01, seconds: 08), text: '但末班车会经过江'),
    LyricLine(at: Duration(minutes: 01, seconds: 12), text: '江和海差不多'),
    LyricLine(at: Duration(minutes: 01, seconds: 16), text: '都是黑的一片亮'),
    LyricLine(at: Duration(minutes: 01, seconds: 20), text: '副歌来的时候你醒了'),
    LyricLine(at: Duration(minutes: 01, seconds: 24), text: '你跟着哼了两句'),
    LyricLine(at: Duration(minutes: 01, seconds: 28), text: '又闭上眼睛'),
    LyricLine(at: Duration(minutes: 01, seconds: 32), text: '这一段路好像特别长'),
    LyricLine(at: Duration(minutes: 01, seconds: 36), text: '又好像一下子就到了'),
    LyricLine(at: Duration(minutes: 01, seconds: 40), text: '司机说终点站到了'),
    LyricLine(at: Duration(minutes: 01, seconds: 44), text: '你没有动'),
    LyricLine(at: Duration(minutes: 01, seconds: 48), text: '我也没有动'),
    LyricLine(at: Duration(minutes: 01, seconds: 52), text: '车灯灭了又亮'),
    LyricLine(at: Duration(minutes: 01, seconds: 56), text: '我们就坐到了最后一站'),
  ],
);

class DemoPlan {
  const DemoPlan({required this.screen});

  final String screen;

  static const screens = [
    'library',
    'now-playing',
    'lyrics',
    'queue',
    'radio',
    'settings',
    'appearance',
    'server-form',
    'server',
    'server-album',
    'playlists',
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

/// 截图用的 Subsonic 服务器：首页、专辑、歌单、艺人与搜索都返回固定的虚构内容，不联网；
/// 封面用随包的四张演示图。
class DemoLibraryServer extends http.BaseClient {
  DemoLibraryServer({Future<Uint8List> Function(String asset)? loadAsset})
    : _loadAsset = loadAsset ?? _loadFromBundle;

  final Future<Uint8List> Function(String asset) _loadAsset;

  static Future<Uint8List> _loadFromBundle(String asset) async {
    final data = await rootBundle.load(asset);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final view = request.url.path.split('/').last;
    if (view == 'getCoverArt.view') {
      final id = request.url.queryParameters['id'] ?? 'al-1';
      final digit = int.tryParse(id.split('-').last) ?? 1;
      final asset = 'assets/demo/covers/cover-0${digit % 4 + 1}.jpg';
      try {
        final bytes = await _loadAsset(asset);
        return http.StreamedResponse(
          Stream.value(bytes),
          200,
          headers: {'content-type': 'image/jpeg'},
        );
      } on Exception {
        return http.StreamedResponse(const Stream<List<int>>.empty(), 404);
      }
    }
    final body = switch (view) {
      'ping.view' => {'serverVersion': '0.53.3'},
      'getAlbumList2.view' => {
        'albumList2': {
          'album': [for (final album in _albums.values) album],
        },
      },
      'getArtists.view' => {
        'artists': {
          'index': [
            {
              'name': 'L',
              'artist': [
                {
                  'id': 'ar-1',
                  'name': '远灯',
                  'coverArt': 'ar-1',
                  'albumCount': 2,
                },
                {
                  'id': 'ar-2',
                  'name': '林之洋',
                  'coverArt': 'ar-2',
                  'albumCount': 1,
                },
              ],
            },
            {
              'name': 'S',
              'artist': [
                {
                  'id': 'ar-3',
                  'name': '苏晚',
                  'coverArt': 'ar-3',
                  'albumCount': 2,
                },
                {
                  'id': 'ar-4',
                  'name': '无名乐队',
                  'coverArt': 'ar-4',
                  'albumCount': 1,
                },
              ],
            },
          ],
        },
      },
      'getPlaylists.view' => {
        'playlists': {
          'playlist': [
            {
              'id': 'pl-1',
              'name': '夜跑',
              'songCount': 12,
              'duration': 2540,
              'coverArt': 'pl-1',
            },
            {
              'id': 'pl-2',
              'name': '开车',
              'songCount': 8,
              'duration': 1712,
              'coverArt': 'pl-2',
            },
            {
              'id': 'pl-3',
              'name': '雨天',
              'songCount': 15,
              'duration': 3390,
              'coverArt': 'pl-3',
            },
          ],
        },
      },
      'getAlbum.view' => {
        'album': {
          ..._albums[request.url.queryParameters['id']] ?? _albums.values.first,
          'song': _songsOf(request.url.queryParameters['id'] ?? ''),
        },
      },
      'getArtist.view' => {
        'artist': {
          'id': request.url.queryParameters['id'],
          'name': '远灯',
          'album': _albums.values.toList(),
        },
      },
      'search3.view' => {
        'searchResult3': {
          'album': [_albums['al-1']!, _albums['al-6']!],
          'artist': [
            {'id': 'ar-1', 'name': '远灯', 'coverArt': 'ar-1', 'albumCount': 2},
          ],
          'song': [..._songsOf('al-1').take(3), ..._songsOf('al-6').take(2)],
        },
      },
      _ => const <String, Object?>{},
    };
    return http.StreamedResponse(
      Stream.value(
        utf8.encode(
          jsonEncode({
            'subsonic-response': {
              'status': 'ok',
              'version': '1.16.1',
              'type': 'navidrome',
              ...body,
            },
          }),
        ),
      ),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }

  static final Map<String, Map<String, Object?>> _albums = {
    'al-1': {
      'id': 'al-1',
      'name': '夜航',
      'artist': '远灯',
      'artistId': 'ar-1',
      'coverArt': 'al-1',
      'songCount': 6,
      'duration': 1284,
      'year': 2026,
      'created': '2026-05-01T09:30:00.000Z',
    },
    'al-2': {
      'id': 'al-2',
      'name': '慢船',
      'artist': '苏晚',
      'artistId': 'ar-3',
      'coverArt': 'al-2',
      'songCount': 9,
      'duration': 2417,
      'year': 2025,
      'created': '2026-04-12T08:00:00.000Z',
    },
    'al-3': {
      'id': 'al-3',
      'name': '雾中列车',
      'artist': '远灯',
      'artistId': 'ar-1',
      'coverArt': 'al-3',
      'songCount': 8,
      'duration': 2033,
      'year': 2024,
      'created': '2026-03-02T10:00:00.000Z',
    },
    'al-4': {
      'id': 'al-4',
      'name': '南方的夏天',
      'artist': '林之洋',
      'artistId': 'ar-2',
      'coverArt': 'al-4',
      'songCount': 10,
      'duration': 2688,
      'year': 2025,
      'created': '2026-02-18T12:00:00.000Z',
    },
    'al-5': {
      'id': 'al-5',
      'name': '雨停之后',
      'artist': '苏晚',
      'artistId': 'ar-3',
      'coverArt': 'al-5',
      'songCount': 7,
      'duration': 1902,
      'year': 2023,
      'created': '2026-01-25T09:00:00.000Z',
    },
    'al-6': {
      'id': 'al-6',
      'name': '深夜电台',
      'artist': '无名乐队',
      'artistId': 'ar-4',
      'coverArt': 'al-6',
      'songCount': 11,
      'duration': 2960,
      'year': 2026,
      'created': '2025-12-30T23:00:00.000Z',
    },
  };

  static const _titles = {
    'al-1': ['夜车窗外', '末班车站', '路灯下', '沿海公路', '凌晨三点', '隧道尽头'],
    'al-2': ['慢船', '港口', '咸风', '旧船票', '灯塔', '潮汐', '锚', '海上来信', '返航'],
    'al-3': ['雾中列车', '第一节车厢', '窗外有雾', '过桥', '终点站', '信号灯', '夜行', '到站'],
    'al-4': ['南方的夏天', '蝉鸣', '冰镇汽水', '午后的雨', '树荫', '晚风', '夜市', '凉茶', '竹席', '蒲扇'],
    'al-5': ['雨停之后', '水洼', '屋檐', '湿漉漉的街', '云缝里', '彩虹之前', '放晴'],
    'al-6': [
      '深夜电台',
      '失眠者',
      '点歌',
      '热线',
      '电波',
      '午夜新闻',
      '最后一通电话',
      '片尾曲',
      '杂音',
      '收听',
      '晚安',
    ],
  };

  static List<Map<String, Object?>> _songsOf(String albumId) {
    final album = _albums[albumId];
    final titles = _titles[albumId] ?? const <String>[];
    return [
      for (var i = 0; i < titles.length; i++)
        {
          'id': '$albumId-${i + 1}',
          'title': titles[i],
          'album': album?['name'] ?? '',
          'artist': album?['artist'] ?? '',
          'track': i + 1,
          'coverArt': albumId,
          'duration': 180 + (i * 37) % 120,
          'suffix': 'mp3',
          'bitRate': 320,
          'type': 'music',
        },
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
  // 前 5 首标成「最近在听」，资料库页顶的大卡片才有东西可显示。
  final recent = DemoCatalog.tracks(coverPaths).take(5).toList();
  for (var i = 0; i < recent.length; i++) {
    await db.markPlayed(
      recent[i].id.key,
      DateTime.now().subtract(Duration(hours: i * 3 + 1)),
    );
  }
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
    } else if (plan.screen == 'appearance') {
      router.push('/settings/appearance');
    }
    return;
  }
  if (plan.screen == 'server' || plan.screen == 'server-album') {
    // 资料库里有本地曲目，顶部才看得见服务器这一排；点进去看最近添加。
    await deps.db.upsertServer(kDemoServer);
    final container = router.routerDelegate.navigatorKey.currentContext;
    if (container != null && container.mounted) {
      await ProviderScope.containerOf(container, listen: false)
          .read(secretStoreProvider)
          .write(ServerConnector.passwordKey(kDemoServer.id), 'demo');
    }
    router.push('/server/${kDemoServer.id}');
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    if (plan.screen == 'server-album') {
      router.push('/server/${kDemoServer.id}/album/al-1');
      await Future<void>.delayed(const Duration(milliseconds: 800));
    }
    return;
  }
  if (plan.screen == 'playlists') {
    // 服务器歌单镜像进本地表后，歌单页签就有东西可看。
    await deps.db.upsertServer(kDemoServer);
    final container = router.routerDelegate.navigatorKey.currentContext;
    if (container != null && container.mounted) {
      await ProviderScope.containerOf(container, listen: false)
          .read(secretStoreProvider)
          .write(ServerConnector.passwordKey(kDemoServer.id), 'demo');
    }
    router.go('/playlists');
    // 镜像由页签自己触发；等它写完。
    await Future<void>.delayed(const Duration(milliseconds: 1500));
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
  router.push(
    plan.screen == 'lyrics' ? '/now-playing?face=lyrics' : '/now-playing',
  );
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  if (plan.screen == 'queue') {
    final context = router.routerDelegate.navigatorKey.currentContext;
    if (context != null && context.mounted) {
      await showQueuePage(context, deps.player, deps.player.snapshot);
    }
  }
}
