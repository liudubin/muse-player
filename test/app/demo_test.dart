import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/app/demo.dart';
import 'package:muse_player/audio/audio_backend.dart';
import 'package:muse_player/audio/silent_backend.dart';
import 'package:muse_player/data/db/database.dart';
import 'package:muse_player/domain/track.dart';

import '../support/fake_bridge.dart';
import '../support/tracks.dart';

void main() {
  group('启动参数', () {
    test('没有 --muse-demo 时按正常方式启动', () {
      expect(DemoPlan.parse(const []), isNull);
      expect(DemoPlan.parse(const ['--some-other-flag']), isNull);
    });

    test('带 --muse-demo 时默认停在资料库，画面参数可以指定', () {
      expect(DemoPlan.parse(const ['--muse-demo'])?.screen, 'library');
      expect(
        DemoPlan.parse(const ['--muse-demo', '--muse-screen=queue'])?.screen,
        'queue',
      );
      expect(
        DemoPlan.parse(const [
          '--muse-demo',
          '--muse-screen=now-playing',
        ])?.screen,
        'now-playing',
      );
      expect(
        DemoPlan.parse(const ['--muse-demo', '--muse-screen=bogus'])?.screen,
        'library',
      );
      expect(
        DemoPlan.parse(const ['--muse-demo', '--muse-screen=radio'])?.screen,
        'radio',
      );
    });
  });

  test('环境变量 MUSE_DEMO_SCREEN 优先于命令行参数，没有打开演示时返回 null', () {
    const environment = {'MUSE_DEMO_SCREEN': 'queue'};
    expect(
      DemoPlan.detect(
        args: const ['--muse-demo', '--muse-screen=library'],
        environment: environment,
      )?.screen,
      'queue',
    );
    expect(
      DemoPlan.detect(args: const [], environment: environment)?.screen,
      'queue',
    );
    expect(
      DemoPlan.detect(
        args: const [],
        environment: const {'MUSE_DEMO_SCREEN': 'bogus'},
      )?.screen,
      'library',
    );
    expect(DemoPlan.detect(args: const [], environment: const {}), isNull);
    expect(
      DemoPlan.detect(
        args: const ['--muse-demo', '--muse-screen=now-playing'],
        environment: const {},
      )?.screen,
      'now-playing',
    );
  });

  test('文档目录里的计划文件决定画面；文件缺失或内容不合法时返回 null', () async {
    final directory = Directory.systemTemp.createTempSync('muse-demo-plan-');
    addTearDown(() => directory.deleteSync(recursive: true));
    expect(await DemoPlan.readPlan(directory.path), isNull);

    final file = File('${directory.path}/${DemoPlan.planFile}');
    await file.writeAsString('{"screen":"queue"}');
    expect((await DemoPlan.readPlan(directory.path))?.screen, 'queue');

    await file.writeAsString('{"screen":"nope"}');
    expect((await DemoPlan.readPlan(directory.path))?.screen, 'library');

    await file.writeAsString('{not json');
    expect(await DemoPlan.readPlan(directory.path), isNull);

    await file.writeAsString('["now-playing"]');
    expect(await DemoPlan.readPlan(directory.path), isNull);
  });

  test('演示电台：六台虚构电台，标识各不相同，jazz 下三台，两台预置为收藏', () async {
    final stations = demoStations();
    expect(stations, hasLength(6));
    expect(stations.map((station) => station.uuid).toSet(), hasLength(6));
    expect(
      stations.every((station) => station.streamUrl.host == 'demo.example.com'),
      isTrue,
    );
    expect(
      stations.where((station) => station.tags.contains('jazz')),
      hasLength(3),
    );
    expect(
      stations.where(
        (station) => kDemoFavoriteStationIds.contains(station.uuid),
      ),
      hasLength(2),
    );
    expect(
      stations.every((station) => station.toTrack().duration == null),
      isTrue,
    );

    final directory = DemoRadioDirectory();
    addTearDown(directory.close);
    expect(await directory.search(tag: 'jazz'), hasLength(3));
    expect(await directory.search(tag: 'nope'), isEmpty);
    // 名字或标签里带 night 的有三台：夜航电台、Night Waves Radio、Late Night Swing。
    expect(await directory.search(name: 'night'), hasLength(3));
    expect((await directory.search()).length, 6);
    expect(await directory.byUuid(const ['demo-night']), isEmpty);
  });

  test('不出声的引擎：播放后进度按秒前进，暂停后停住，定位立即生效', () {
    fakeAsync((async) {
      final backend = SilentBackend();
      final track = local('a');
      final positions = <Duration>[];
      final playing = <bool>[];
      backend.position.listen(positions.add);
      backend.playing.listen(playing.add);

      backend.setQueue([Playable(track: track, uri: track.location)]);
      backend.playIndex(0, startPosition: const Duration(seconds: 10));
      backend.play();
      async.elapse(const Duration(seconds: 3));
      expect(positions.last, const Duration(seconds: 13));
      expect(playing.last, isTrue);

      backend.pause();
      async.elapse(const Duration(seconds: 5));
      expect(positions.last, const Duration(seconds: 13));
      expect(playing.last, isFalse);

      backend.seek(const Duration(seconds: 94));
      expect(positions.last, const Duration(seconds: 94));

      backend.dispose();
      async.flushMicrotasks();
    });
  });

  test('演示曲目是七首虚构的中文歌，封面在四张里轮换', () {
    final tracks = DemoCatalog.tracks(const {});
    expect(tracks, hasLength(7));
    expect(tracks.map((track) => track.id.key).toSet(), hasLength(7));
    expect(tracks.every((track) => track.id.kind == SourceKind.local), isTrue);
    expect(
      tracks.every(
        (track) => track.duration != null && track.duration! > Duration.zero,
      ),
      isTrue,
    );
    final withCovers = DemoCatalog.tracks(const {
      1: '/c/1.jpg',
      2: '/c/2.jpg',
      3: '/c/3.jpg',
      4: '/c/4.jpg',
    });
    expect(withCovers.map((track) => track.coverPath).toSet(), hasLength(4));
    expect(withCovers.first.title, '夜车窗外');
  });

  test('以演示模式启动：内存库里预置七首带封面的曲目，可以直接开始播放', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final directory = Directory.systemTemp.createTempSync('muse-demo-');
    addTearDown(() => directory.deleteSync(recursive: true));

    final deps = await bootstrapDemo(
      documentsDirectory: directory.path,
      bridge: FakeBridge(),
    );

    final rows = await deps.db.allTracks();
    expect(rows, hasLength(7));
    for (final row in rows) {
      final cover = row.coverPath!;
      expect(File(cover).existsSync(), isTrue, reason: '$cover 应该已经写成文件');
      expect(File(cover).lengthSync(), greaterThan(1000));
    }
    expect(deps.library.folders(), completion(hasLength(1)));

    final tracks = [
      for (final row in rows)
        row.toDomain(folderRoot: deps.library.importedDirectory),
    ];
    await deps.player.setTracks(tracks, startIndex: 0, autoplay: true);
    expect(deps.player.snapshot.current, isNotNull);
    expect(deps.player.snapshot.playing, isTrue);
    await deps.player.seek(const Duration(seconds: 94));
    expect(deps.player.snapshot.position, const Duration(seconds: 94));

    await deps.dispose();
  });
}
