import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:rxdart/rxdart.dart';

import '../domain/library_models.dart';
import '../domain/track.dart';
import 'audio_backend.dart';
import 'play_queue.dart';
import 'playable_resolver.dart';

/// 给界面与系统媒体控制看的一份播放状态。
class PlayerSnapshot {
  const PlayerSnapshot({
    required this.queue,
    required this.tracks,
    required this.status,
    required this.playing,
    required this.position,
    required this.repeat,
  });

  final PlayQueue queue;
  final Map<String, Track> tracks;
  final PlayerStatus status;
  final bool playing;
  final Duration position;
  final LoopMode repeat;
  bool get shuffle => queue.shuffle;

  Track? get current {
    final key = queue.current;
    return key == null ? null : tracks[key];
  }

  /// 列表播完后停在下标上，但已经没有「正在播放」的曲目。
  bool get isStoppedAtEnd => status == PlayerStatus.completed;

  static const empty = PlayerSnapshot(
    queue: PlayQueue(),
    tracks: {},
    status: PlayerStatus.idle,
    playing: false,
    position: Duration.zero,
    repeat: LoopMode.off,
  );
}

/// 播放控制：队列、循环、随机、上一首语义、状态快照。不依赖具体引擎。
class PlayerController {
  PlayerController({
    required AudioBackend backend,
    PlayableResolver? resolver,
    Random? random,
    void Function(PlayQueue queue, Duration position, bool playing)? onSnapshot,
  }) : _backend = backend,
       resolver = resolver ?? const LocalPlayableResolver(),
       _random = random ?? Random(),
       _onSnapshot = onSnapshot {
    _subscriptions.addAll([
      backend.currentIndex.distinct().listen(_onEngineIndexChanged),
      backend.status.distinct().listen(_onEngineStatus),
      backend.position.listen(_onPositionChanged),
      backend.playing.distinct().listen(_onPlayingChanged),
      backend.errors.listen(_errors.add),
    ]);
  }

  static const restartThreshold = Duration(seconds: 3);

  final AudioBackend _backend;

  /// 底下的引擎；EQ 页要看它是不是可切换的（A/B）后端来决定能不能调。
  AudioBackend get backend => _backend;
  final Random _random;
  final void Function(PlayQueue queue, Duration position, bool playing)?
  _onSnapshot;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  final Map<String, Track> _tracks = {};

  /// 播放状态：新订阅者先拿到当前快照，之后跟着变化。
  late final BehaviorSubject<PlayerSnapshot> _snapshots =
      BehaviorSubject<PlayerSnapshot>.seeded(snapshot);
  final StreamController<Object> _errors = StreamController<Object>.broadcast();

  /// 播放前把曲目变成可播放的地址。应用可以在状态管理建好之后再换成会问服务器的那个。
  PlayableResolver resolver;

  PlayQueue _queue = const PlayQueue();
  List<String> _engineOrder = const [];
  bool _playing = false;
  bool _completed = false;
  bool _applying = false;
  Duration _position = Duration.zero;

  Stream<PlayerSnapshot> get snapshots => _snapshots.stream;
  Stream<Object> get errors => _errors.stream;
  PlayQueue get queue => _queue;
  Duration get position => _position;

  PlayerSnapshot get snapshot => PlayerSnapshot(
    queue: _queue,
    tracks: Map.unmodifiable(_tracks),
    status: _completed ? PlayerStatus.completed : PlayerStatus.ready,
    playing: _playing,
    position: _position,
    repeat: _queue.repeat,
  );

  /// 用一批曲目替换队列并从 [startIndex] 开始播。
  Future<void> setTracks(
    List<Track> tracks, {
    int startIndex = 0,
    bool autoplay = true,
  }) async {
    if (tracks.isEmpty) {
      return;
    }
    for (final track in tracks) {
      _tracks[track.id.key] = track;
    }
    _queue = _queue.replaceWith([
      for (final track in tracks) track.id.key,
    ], startIndex: startIndex);
    _completed = false;
    await _applyQueue();
    if (autoplay) {
      await _backend.play();
    }
    _emit();
  }

  /// 冷启动时恢复上次的队列与进度。
  Future<void> restore(
    PlayQueue queue,
    List<Track> tracks,
    Duration position,
  ) async {
    for (final track in tracks) {
      _tracks[track.id.key] = track;
    }
    _queue = queue;
    _position = position;
    _completed = false;
    await _applyQueue(startPosition: position);
    await _backend.pause();
    _emit();
  }

  Future<void> playAt(int queueIndex) async {
    _queue = _queue.playAt(queueIndex);
    _completed = false;
    _position = Duration.zero;
    final engineIndex = _engineOrder.indexOf(_queue.current ?? '');
    if (engineIndex < 0) {
      return;
    }
    await _backend.playIndex(engineIndex);
    await _backend.play();
    _emit();
  }

  Future<void> play() async {
    if (_queue.isEmpty) {
      return;
    }
    if (_completed) {
      await playAt(0);
      return;
    }
    await _backend.play();
  }

  Future<void> pause() async {
    if (_playing) {
      await _backend.pause();
    }
  }

  Future<void> toggle() async {
    if (_playing) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> setSpeed(double speed) => _backend.setSpeed(speed);

  Future<void> setVolume(double volume) => _backend.setVolume(volume);

  Future<void> next({bool userInitiated = true}) async {
    final target = _queue.next(userInitiated: userInitiated);
    if (target == null) {
      await _backend.pause();
      _completed = true;
      _emit();
      return;
    }
    await playAt(target);
  }

  /// 进度超过阈值时回到开头，否则跳到上一首。
  Future<void> previous() async {
    switch (_queue.previous(atStart: _position <= restartThreshold)) {
      case RestartCurrent():
      case StayAtFirst():
        await _backend.seek(Duration.zero);
      case JumpTo(:final index):
        await playAt(index);
    }
    _emit();
  }

  Future<void> seek(Duration position) async {
    _position = position;
    await _backend.seek(position);
    _emit();
  }

  Future<void> setRepeat(LoopMode mode) async {
    _queue = _queue.setRepeat(mode);
    await _backend.setRepeat(mode);
    _emit();
  }

  Future<void> setShuffle(bool enabled) async {
    _queue = _queue.setShuffle(enabled, random: _random);
    await _refreshQueue();
  }

  Future<void> addToQueue(Track track) async {
    _tracks[track.id.key] = track;
    _queue = _queue.append(track.id.key);
    await _refreshQueue();
  }

  Future<void> playNext(Track track) async {
    _tracks[track.id.key] = track;
    _queue = _queue.insertNext(track.id.key);
    await _refreshQueue();
  }

  Future<void> removeAt(int queueIndex) async {
    final wasCurrent = queueIndex == _queue.index;
    _queue = _queue.removeAt(queueIndex);
    if (_queue.isEmpty) {
      await _backend.pause();
      await _backend.setQueue(const []);
      _engineOrder = const [];
      _playing = false;
      _position = Duration.zero;
      _emit();
      return;
    }
    await _refreshQueue(startOver: wasCurrent);
  }

  Future<void> move(int from, int to) async {
    _queue = _queue.move(from, to);
    await _refreshQueue();
  }

  Future<void> clear() async {
    await _backend.pause();
    await _backend.setQueue(const []);
    _queue = _queue.clear();
    _engineOrder = const [];
    _playing = false;
    _position = Duration.zero;
    _emit();
  }

  /// 取消订阅与关闭广播流都不等待：它们只影响通知的送达，
  /// 还有监听器没处理完时，返回的 Future 不会完成。只等待真正要释放资源的引擎。
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_snapshots.close());
    unawaited(_errors.close());
    await _backend.dispose();
  }

  /// 把队列按播放顺序下发给引擎，并回到当前曲目的位置。
  Future<void> _applyQueue({
    Duration? startPosition,
    bool startOver = false,
  }) async {
    _applying = true;
    try {
      final ordered = _orderedKeys();
      final playable = <Playable>[];
      final order = <String>[];
      for (final key in ordered) {
        final track = _tracks[key];
        if (track == null) {
          continue;
        }
        // 远端曲目在这里才换到带凭据的地址；换不到就跳过，并把原因告诉用户。
        final Playable? item;
        try {
          item = await resolver.resolve(track);
        } on MusicSourceException catch (error) {
          _errors.add('「${track.displayTitle}」没法播放：${error.message}');
          continue;
        }
        if (item == null) {
          continue;
        }
        playable.add(item);
        order.add(key);
      }
      _engineOrder = order;
      await _backend.setQueue(playable);
      await _backend.setRepeat(_queue.repeat);
      final current = _queue.current;
      final engineIndex = current == null ? -1 : order.indexOf(current);
      if (engineIndex >= 0) {
        await _backend.playIndex(
          engineIndex,
          startPosition: startOver ? Duration.zero : startPosition,
        );
      }
    } finally {
      _applying = false;
    }
  }

  /// 队列变动后保持当前曲目与进度；当前曲目被移除时从新的当前曲目开头播。
  Future<void> _refreshQueue({bool startOver = false}) async {
    final wasPlaying = _playing;
    final position = _position;
    await _applyQueue(startPosition: position, startOver: startOver);
    if (wasPlaying) {
      await _backend.play();
    } else {
      await _backend.pause();
    }
    _emit();
  }

  List<String> _orderedKeys() {
    if (!_queue.shuffle) {
      return List.of(_queue.items);
    }
    return [
      for (final index in _queue.shuffleOrder)
        if (index < _queue.items.length) _queue.items[index],
    ];
  }

  void _onEngineIndexChanged(int? engineIndex) {
    if (_applying ||
        engineIndex == null ||
        engineIndex < 0 ||
        engineIndex >= _engineOrder.length) {
      return;
    }
    final key = _engineOrder[engineIndex];
    final queueIndex = _queue.items.indexOf(key);
    if (queueIndex < 0 || queueIndex == _queue.index) {
      return;
    }
    // 切走之前，前一首听到这了——先告诉监听者，再清进度。
    final previousKey = _queue.items.isEmpty ? null : _queue.current;
    final previous = previousKey == null ? null : _tracks[previousKey];
    if (previous != null && _position > Duration.zero) {
      _onTrackFinished?.call(previous, _position, previous.duration);
    }
    _queue = _queue.playAt(queueIndex);
    _position = Duration.zero;
    _completed = false;
    _emit();
  }

  /// 一首播完切到下一首（或队列到头）时触发；睡眠定时和 Last.fm 都靠它。
  void Function(Track track, Duration listened, Duration? total)?
  _onTrackFinished;

  /// 挂「一首播完」的监听——睡眠定时和 Last.fm 在应用起来后接，不在构造时。
  set onTrackFinished(
    void Function(Track track, Duration listened, Duration? total)? listener,
  ) => _onTrackFinished = listener;

  void _onEngineStatus(PlayerStatus status) {
    if (_applying || status != PlayerStatus.completed) {
      return;
    }
    if (_queue.repeat == LoopMode.off) {
      _playing = false;
      _completed = true;
      final current = _tracks[_queue.current];
      if (current != null) {
        _onTrackFinished?.call(
          current,
          current.duration ?? _position,
          current.duration,
        );
      }
      _emit();
    }
  }

  void _onPlayingChanged(bool playing) {
    _playing = playing;
    if (playing) {
      _completed = false;
    }
    _emit();
  }

  /// 进度变了：更新字段，每 500ms 推一次快照。
  ///
  /// 以前只更新字段不推快照——歌词页、锁屏、任何看 `snapshot.position` 的地方
  /// 都停在 0，只有进度条（直接听 controller）会动。
  void _onPositionChanged(Duration position) {
    _position = position;
    final now = DateTime.now();
    final since = now.difference(_lastPositionEmit);
    // 定位（跳超过 2 秒）立即推；正常播放每 500ms 推一次就够。
    final jumped =
        (position - _lastEmittedPosition).abs() > const Duration(seconds: 2);
    if (jumped || since >= const Duration(milliseconds: 500)) {
      _lastPositionEmit = now;
      _lastEmittedPosition = position;
      _emit();
    }
  }

  DateTime _lastPositionEmit = DateTime.fromMillisecondsSinceEpoch(0);
  Duration _lastEmittedPosition = Duration.zero;

  void _emit() {
    final current = snapshot;
    _onSnapshot?.call(_queue, _position, _playing);
    // 没有订阅者时也记下最新快照，后来的订阅者一上来就能拿到。
    _snapshots.add(current);
  }
}

/// 把快照里的队列序列化成可存库的 JSON。
String encodeQueueSnapshot(
  PlayQueue queue,
  Map<String, Track> tracks,
  Duration position,
) {
  return const _QueueCodec().encode(
    _Snapshot(queue: queue, tracks: tracks, position: position),
  );
}

/// 解析存下来的队列快照；内容不合法时返回 null。
({PlayQueue queue, List<Track> tracks, Duration position})? decodeQueueSnapshot(
  String json,
) {
  return const _QueueCodec().decode(json);
}

typedef RestoredQueue = ({
  PlayQueue queue,
  List<Track> tracks,
  Duration position,
});

class _Snapshot {
  const _Snapshot({
    required this.queue,
    required this.tracks,
    required this.position,
  });

  final PlayQueue queue;
  final Map<String, Track> tracks;
  final Duration position;
}

class _QueueCodec {
  const _QueueCodec();

  String encode(_Snapshot snapshot) {
    final tracks = [
      for (final key in snapshot.queue.items)
        if (snapshot.tracks[key] case final track?) _encodeTrack(track),
    ];
    return jsonEncode({
      'v': 1,
      'positionMs': snapshot.position.inMilliseconds,
      'repeat': snapshot.queue.repeat.name,
      'shuffle': snapshot.queue.shuffle,
      'items': snapshot.queue.items,
      'index': snapshot.queue.index,
      'shuffleOrder': snapshot.queue.shuffleOrder,
      'tracks': tracks,
    });
  }

  RestoredQueue? decode(String text) {
    try {
      final raw = jsonDecode(text);
      if (raw is! Map<String, Object?>) {
        return null;
      }
      final tracks = <Track>[];
      for (final item in raw['tracks'] as List<Object?>? ?? const []) {
        final track = _decodeTrack(item);
        if (track != null) {
          tracks.add(track);
        }
      }
      if (tracks.isEmpty) {
        return null;
      }
      final byKey = {for (final track in tracks) track.id.key: track};
      final items = [
        for (final item in raw['items'] as List<Object?>? ?? const [])
          if (byKey.containsKey(item) && item is String) item,
      ];
      if (items.isEmpty) {
        return null;
      }
      var queue = const PlayQueue().replaceWith(items);
      final index = raw['index'] as int?;
      if (index != null && index >= 0 && index < items.length) {
        queue = queue.playAt(index);
      }
      final repeat = LoopMode.values.firstWhereOrNull(
        (mode) => mode.name == raw['repeat'],
      );
      if (repeat != null) {
        queue = queue.setRepeat(repeat);
      }
      if (raw['shuffle'] == true) {
        final order = [
          for (final value in raw['shuffleOrder'] as List<Object?>? ?? const [])
            if (value is int && value >= 0 && value < items.length) value,
        ];
        if (order.length == items.length &&
            order.toSet().length == items.length) {
          queue = queue.setShuffle(true).copyWith(shuffleOrder: order);
        }
      }
      final positionMs = raw['positionMs'] as int?;
      return (
        queue: queue,
        tracks: tracks,
        position: positionMs == null || positionMs < 0
            ? Duration.zero
            : Duration(milliseconds: positionMs),
      );
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  static Map<String, Object?> _encodeTrack(Track track) {
    return {
      'kind': track.id.kind.name,
      'value': track.id.value,
      'title': track.title,
      'artist': track.artist,
      'album': track.album,
      'durationMs': track.duration?.inMilliseconds,
      'location': track.location?.toString(),
      'coverPath': track.coverPath,
    };
  }

  static Track? _decodeTrack(Object? raw) {
    if (raw is! Map<String, Object?>) {
      return null;
    }
    final kind = raw['kind'];
    final value = raw['value'];
    if (kind is! String || value is! String) {
      return null;
    }
    final SourceKind source;
    try {
      source = SourceKind.values.byName(kind);
    } on ArgumentError {
      return null;
    }
    final location = raw['location'];
    final durationMs = raw['durationMs'];
    return Track(
      id: TrackId(kind: source, value: value),
      title: raw['title'] as String? ?? '',
      artist: raw['artist'] as String?,
      album: raw['album'] as String?,
      duration: durationMs is int ? Duration(milliseconds: durationMs) : null,
      location: location is String ? Uri.tryParse(location) : null,
      coverPath: raw['coverPath'] as String?,
    );
  }
}
