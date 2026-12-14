import 'dart:async';

import 'package:audio_service/audio_service.dart';

import '../data/db/database.dart';
import 'media_session.dart';
import 'player_controller.dart';

/// 把系统媒体控制的操作转到播放控制器，并把播放状态发布给系统。
class MuseAudioHandler extends BaseAudioHandler {
  MuseAudioHandler({required this.controller, required this.snapshots}) {
    _subscription = controller.snapshots.listen(_publish);
    _publish(controller.snapshot);
  }

  final PlayerController controller;
  final QueueSnapshotStore snapshots;
  late final StreamSubscription<PlayerSnapshot> _subscription;

  /// 按曲目找封面地址。应用一启动时只有本地文件；状态管理建好之后换成会问服务器的那个。
  CoverLocator coverLocator = fileCover;

  /// 换了封面定位方式之后把当前这一首重新发给系统，锁屏上的封面才会更新。
  set cover(CoverLocator locator) {
    coverLocator = locator;
    final current = controller.snapshot.current;
    mediaItem.add(
      current == null ? null : mediaItemFor(current, cover: locator),
    );
  }

  @override
  Future<void> play() => controller.play();

  @override
  Future<void> pause() => controller.pause();

  @override
  Future<void> stop() => controller.pause();

  @override
  Future<void> seek(Duration position) => controller.seek(position);

  @override
  Future<void> skipToNext() => controller.next();

  @override
  Future<void> skipToPrevious() => controller.previous();

  @override
  Future<void> skipToQueueItem(int index) => controller.playAt(index);

  @override
  Future<void> setSpeed(double speed) => controller.setSpeed(speed);

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) {
    return controller.setRepeat(repeatModeFrom(repeatMode));
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) {
    return controller.setShuffle(shuffleMode != AudioServiceShuffleMode.none);
  }

  @override
  Future<void> click([MediaButton button = MediaButton.media]) {
    switch (button) {
      case MediaButton.media:
        return controller.toggle();
      case MediaButton.next:
        return controller.next();
      case MediaButton.previous:
        return controller.previous();
    }
  }

  @override
  Future<void> onTaskRemoved() {
    return snapshots.flush();
  }

  /// 快照到了：进度每次都推给系统；队列和当前曲目只在变了时推。
  ///
  /// 进度现在每 500ms 推一次快照，不筛的话队列（几十首）每半秒重建一次。
  void _publish(PlayerSnapshot snapshot) {
    final queueKey = snapshot.queue.items.join('\u0001');
    if (queueKey != _lastQueueKey) {
      _lastQueueKey = queueKey;
      queue.add(mediaQueueFor(snapshot, cover: coverLocator));
    }
    final current = snapshot.current;
    if (current?.id.key != _lastCurrentKey) {
      _lastCurrentKey = current?.id.key;
      mediaItem.add(
        current == null ? null : mediaItemFor(current, cover: coverLocator),
      );
    }
    playbackState.add(playbackStateFor(snapshot, updateTime: DateTime.now()));
  }

  String? _lastQueueKey;
  String? _lastCurrentKey;

  /// 取消订阅不等待：它只影响通知的送达，返回的 Future 不保证会完成。
  Future<void> dispose() async {
    unawaited(_subscription.cancel());
  }
}

/// 队列快照的存取：播放状态变化后稍等片刻再落库，冷启动时恢复。
class QueueSnapshotStore {
  QueueSnapshotStore({
    required MuseDatabase db,
    required PlayerController controller,
    DateTime Function()? now,
    this.debounce = const Duration(seconds: 3),
  }) : _db = db,
       _controller = controller,
       _now = now ?? DateTime.now {
    // 订阅时会先收到一次当前快照，那不是变化，跳过它再开始延时写库。
    _subscription = controller.snapshots.skip(1).listen((_) => schedule());
  }

  final MuseDatabase _db;
  final PlayerController _controller;
  final DateTime Function() _now;
  final Duration debounce;
  late final StreamSubscription<PlayerSnapshot> _subscription;
  Timer? _timer;

  Future<void> restore() async {
    final saved = await _db.loadQueueSnapshot();
    if (saved == null) {
      return;
    }
    final restored = decodeQueueSnapshot(saved);
    if (restored == null) {
      return;
    }
    await _controller.restore(
      restored.queue,
      restored.tracks,
      restored.position,
    );
  }

  /// 状态有变时稍等片刻再落库，避免频繁写库。
  void schedule() {
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(flush()));
  }

  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    final snapshot = _controller.snapshot;
    await _db.saveQueueSnapshot(
      encodeQueueSnapshot(snapshot.queue, snapshot.tracks, snapshot.position),
      _now(),
    );
  }

  Future<void> dispose() async {
    _timer?.cancel();
    unawaited(_subscription.cancel());
  }
}
