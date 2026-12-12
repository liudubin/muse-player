import 'dart:async';

import '../domain/library_models.dart';
import '../domain/music_source.dart';
import '../domain/track.dart';
import 'player_controller.dart';

/// 服务器上别的设备正在听的东西，用来问用户要不要接着听。
class QueueOffer {
  const QueueOffer({
    required this.serverId,
    required this.title,
    this.username,
  });

  final String serverId;
  final String title;
  final String? username;
}

class _Pending {
  const _Pending(this.serverId, this.tracks, this.index, this.position);

  final String serverId;
  final List<Track> tracks;
  final int index;
  final Duration position;
}

/// 把播放队列存到服务器，并在回来时接着别的设备听。
///
/// 规则见架构文档的同步一节：队列变化后节流 15 秒保存，进后台和手动时立刻保存；
/// 启动或回到前台时读回服务器上的队列，别的设备五分钟内换过歌、而且和这里不一样，才问一句。
/// 队列里混着本地曲目时只存该服务器的那一部分；当前曲目不是服务器上的就不存。
class QueueSync {
  QueueSync({
    required this.player,
    required this.sourceFor,
    required this.ask,
    this.throttle = const Duration(seconds: 15),
    this.freshness = const Duration(minutes: 5),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final PlayerController player;
  final Future<MusicSource> Function(String sourceId) sourceFor;

  /// 问用户要不要在其它设备继续；返回 true 就接着听。
  final Future<bool> Function(QueueOffer offer) ask;
  final Duration throttle;

  /// 服务器上的队列超过这个时长没变，就不再当成「别的设备正在听」。
  final Duration freshness;
  final DateTime Function() _now;

  StreamSubscription<PlayerSnapshot>? _subscription;
  Timer? _timer;
  _Pending? _pending;
  DateTime? _lastSaved;

  void attach() {
    _subscription ??= player.snapshots.listen(_onSnapshot);
  }

  void detach() {
    _timer?.cancel();
    _timer = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
  }

  /// 从快照里挑出要存的部分：当前曲目所属服务器的那一段曲目。当前曲目不在服务器上时返回空。
  static _Pending? _planFor(PlayerSnapshot snapshot) {
    final current = snapshot.current;
    final serverId = current?.id.sourceId;
    if (current == null || serverId == null) {
      return null;
    }
    final tracks = <Track>[];
    for (final key in snapshot.queue.items) {
      final track = snapshot.tracks[key];
      if (track != null && track.id.sourceId == serverId) {
        tracks.add(track);
      }
    }
    final index = tracks.indexWhere((track) => track.id == current.id);
    if (index < 0) {
      return null;
    }
    return _Pending(serverId, tracks, index, snapshot.position);
  }

  void _onSnapshot(PlayerSnapshot snapshot) {
    final plan = _planFor(snapshot);
    if (plan == null) {
      _pending = null;
      _timer?.cancel();
      _timer = null;
      return;
    }
    _pending = plan;
    final last = _lastSaved;
    final since = last == null ? null : _now().difference(last);
    if (since == null || since >= throttle) {
      unawaited(flush());
    } else {
      _timer ??= Timer(throttle - since, () => unawaited(flush()));
    }
  }

  /// 立刻把待存的内容写到服务器。存不上就算了，等下一次；不打扰用户。
  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    final plan = _pending;
    if (plan == null) {
      return;
    }
    _pending = null;
    _lastSaved = _now();
    try {
      final source = await sourceFor(plan.serverId);
      await source.savePlayQueue(plan.tracks, plan.index, plan.position);
    } on MusicSourceException {
      // 连不上就等下次。
    }
  }

  /// 启动或回到前台时调用：看看这些服务器上有没有别的设备刚换过歌。
  Future<void> restore(Iterable<String> serverIds) async {
    for (final serverId in serverIds) {
      final RemotePlayQueue? remote;
      try {
        remote = await (await sourceFor(serverId)).getPlayQueue();
      } on MusicSourceException {
        continue;
      }
      final changed = remote?.changed;
      final entries = remote?.entries ?? const <Track>[];
      if (remote == null || changed == null || entries.isEmpty) {
        continue;
      }
      final current = remote.current;
      final age = _now().difference(changed);
      if (age > freshness || age.isNegative) {
        continue;
      }
      final index = entries.indexWhere(
<<<<<<< HEAD
        (track) => track.id.remoteId == current,
=======
        (track) => track.id.remoteId == remote.current,
>>>>>>> main
      );
      if (index < 0) {
        continue;
      }
      // 和这里正在听的同一首就不必问。
<<<<<<< HEAD
      final local = _planFor(player.snapshot);
      if (local != null &&
          local.serverId == serverId &&
          local.tracks[local.index].id.remoteId == current) {
=======
      final local = planFor(player.snapshot);
      if (local != null &&
          local.serverId == serverId &&
          local.tracks[local.index].id.remoteId == remote.current) {
>>>>>>> main
        continue;
      }
      final accepted = await ask(
        QueueOffer(
          serverId: serverId,
          title: entries[index].displayTitle,
          username: remote.username,
        ),
      );
      if (accepted) {
        await player.setTracks(entries, startIndex: index);
        if (remote.position > Duration.zero) {
          await player.seek(remote.position);
        }
      }
      return;
    }
  }
}
