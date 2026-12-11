import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse_player/app/app_dependencies.dart';
import 'package:muse_player/app/providers.dart';
import 'package:muse_player/data/db/database.dart';
import 'package:muse_player/data/radio/radio_browser_api.dart';
import 'package:muse_player/domain/radio_station.dart';
import 'package:muse_player/features/radio/radio_providers.dart';

import '../../support/fake_backend.dart';
import '../../support/fake_bridge.dart';
import '../../support/fake_folder_reader.dart';

String oneStation(String uuid) => jsonEncode([
  {
    'stationuuid': uuid,
    'name': 'Station $uuid',
    'url': 'https://example.com/$uuid',
    'url_resolved': 'https://edge.example.com/$uuid',
    'tags': 'jazz',
  },
]);

void main() {
  late AppDependencies deps;
  late FakeBackend backend;
  late RadioBrowserApi api;
  late ProviderContainer container;
  final requests = <http.Request>[];
  // 目录只对「down」这个词失败一次，重试时要能恢复。
  var directoryIsDown = true;
  final addedAt = DateTime(2026, 5, 1);

  setUp(() async {
    requests.clear();
    api = RadioBrowserApi(
      client: MockClient((request) async {
        requests.add(request);
        final name = request.url.queryParameters['name'];
        if (name == 'down' && directoryIsDown) {
          return http.Response('busy', 503);
        }
        return http.Response(oneStation(name ?? 'found'), 200);
      }),
    );
    backend = FakeBackend();
    deps = await AppDependencies.bootstrap(
      database: MuseDatabase(NativeDatabase.memory()),
      bridge: FakeBridge(),
      reader: FakeFolderReader(),
      backend: backend,
      documentsDirectory: '/documents',
      now: () => addedAt,
      initializeAudioService: false,
    );
    container = ProviderContainer(
      overrides: [
        depsProvider.overrideWithValue(deps),
        radioBrowserApiProvider.overrideWithValue(api),
      ],
    );
    addTearDown(container.dispose);
  });

  tearDown(() async {
    await deps.dispose();
    await backend.close();
    api.close();
  });

  RadioCatalogNotifier notifier() =>
      container.read(radioCatalogProvider.notifier);
  RadioCatalogState state() => container.read(radioCatalogProvider);

  test('按标签浏览：带上标签，结果放进状态', () async {
    await notifier().browseTag('jazz');
    expect(requests.single.url.queryParameters['tag'], 'jazz');
    expect(state().selectedTag, 'jazz');
    expect(state().query, isNull);
    expect(state().stations?.value, hasLength(1));
    expect(state().stations?.value?.single.name, 'Station found');
  });

  test('搜索：去掉首尾空白，空白搜索词不发请求', () async {
    await notifier().search('   ');
    expect(requests, isEmpty);
    expect(state().stations, isNull);
    expect(state().query, isNull);

    await notifier().search('  night  ');
    expect(requests.single.url.queryParameters['name'], 'night');
    expect(state().query, 'night');
    expect(state().selectedTag, isNull);
    expect(state().stations?.value?.single.name, 'Station night');
  });

  test('失败后保留搜索词，重试用同一个词并恢复', () async {
    await notifier().search('down');
    expect(state().stations, isA<AsyncError<List<RadioStation>>>());
    expect(state().query, 'down');
    directoryIsDown = false;

    await notifier().retry();
    // 第一次失败时把轮询域名和三个镜像都试了一遍（四次），重试时第一个就通了（一次）。
    expect(requests, hasLength(5));
    expect(state().stations, isA<AsyncData<List<RadioStation>>>());
    expect(state().query, 'down');
  });

  test('还没有请求过时重试什么都不做；清空回到初始状态', () async {
    await notifier().retry();
    expect(requests, isEmpty);

    await notifier().browseTag('news');
    notifier().clear();
    expect(state().selectedTag, isNull);
    expect(state().stations, isNull);
  });

  test('收藏与取消收藏：取消时把电台返回来，收藏列表跟着变', () async {
    final station = RadioStation(
      uuid: 'fav1',
      name: 'Favorites FM',
      streamUrl: Uri.parse('https://x.example.com/a'),
    );

    expect(await toggleFavorite(deps, station, now: addedAt), isNull);
    expect(await deps.db.watchRadioStations().first, hasLength(1));

    final removed = await toggleFavorite(deps, station, now: addedAt);
    expect(removed, station);
    expect(await deps.db.watchRadioStations().first, isEmpty);

    await favorite(deps, station, now: addedAt);
    final subscription = container.listen(
      favoriteStationsProvider,
      (previous, next) {},
    );
    addTearDown(subscription.close);
    // 流式提供者要先等到它的第一个值。
    final favorites = await container.read(favoriteStationsProvider.future);
    expect(favorites.single.name, 'Favorites FM');
  });
}
