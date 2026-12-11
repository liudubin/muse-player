import 'package:audio_service/audio_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/app/app_dependencies.dart';
import 'package:muse_player/audio/play_queue.dart';
import 'package:muse_player/audio/player_controller.dart';
import 'package:muse_player/data/db/database.dart';

import '../support/fake_backend.dart';
import '../support/fake_bridge.dart';
import '../support/fake_folder_reader.dart';
import '../support/tracks.dart';

void main() {
  test('启动：建内置文件夹、恢复上次的队列，系统媒体控制转到控制器，任务被移除时立即落库', () async {
    final db = MuseDatabase(NativeDatabase.memory());
    final backend = FakeBackend();
    final t0 = DateTime(2026, 5, 1);
    final a = local('a');
    final b = local('b');
    final c = local('c');
    final savedQueue = const PlayQueue().replaceWith([
      a.id.key,
      b.id.key,
      c.id.key,
    ], startIndex: 1);
    await db.saveQueueSnapshot(
      encodeQueueSnapshot(savedQueue, {
        a.id.key: a,
        b.id.key: b,
        c.id.key: c,
      }, const Duration(seconds: 12)),
      t0,
    );

    final deps = await AppDependencies.bootstrap(
      database: db,
      bridge: FakeBridge(),
      reader: FakeFolderReader(),
      backend: backend,
      documentsDirectory: '/documents',
      now: () => t0,
      initializeAudioService: false,
    );

    expect(deps.coversDirectory, '/documents/Covers');
    expect(deps.library.folders(), completion(hasLength(1)));
    expect(deps.player.snapshot.current?.title, 'B');
    expect(backend.index, 1);
    expect(backend.lastSeek, const Duration(seconds: 12));
    expect(deps.handler.mediaItem.value?.title, 'B');
    expect(deps.handler.queue.value.map((item) => item.id), [
      a.id.key,
      b.id.key,
      c.id.key,
    ]);

    // 播放状态是异步派发的：操作之后先让排空的事件送达，再读系统媒体项。
    await deps.handler.skipToNext();
    await pumpEventQueue();
    expect(deps.player.snapshot.current?.title, 'C');
    expect(deps.handler.mediaItem.value?.title, 'C');
    expect(deps.handler.playbackState.value.queueIndex, 2);

    await deps.handler.setRepeatMode(AudioServiceRepeatMode.all);
    await pumpEventQueue();
    expect(deps.player.snapshot.repeat, LoopMode.all);
    expect(
      deps.handler.playbackState.value.repeatMode,
      AudioServiceRepeatMode.all,
    );

    await deps.handler.setShuffleMode(AudioServiceShuffleMode.all);
    await pumpEventQueue();
    expect(deps.player.snapshot.shuffle, isTrue);
    await deps.handler.skipToQueueItem(0);
    expect(deps.player.snapshot.current?.title, 'A');

    await deps.handler.onTaskRemoved();
    final saved = decodeQueueSnapshot((await db.loadQueueSnapshot())!);
    expect(saved!.queue.index, 0);
    expect(saved.queue.shuffle, isTrue);

    await deps.dispose();
    await backend.close();
  });
}
