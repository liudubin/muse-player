import 'dart:async';

import 'package:flutter/services.dart';

import 'audio_backend.dart';
import 'eq_models.dart';
import 'play_queue.dart';

/// 引擎 B：原生 AVAudioEngine，带 EQ、响度增益、播放速度和频谱。
///
/// 只在 iOS 上、且 EQ 或响度或频谱开着、且曲目是本地文件时才被选中（见 `PlayerController`）。
/// 列表由这里管：每次 [playIndex] 把那一项的文件交给原生；远端曲目走不了这条路。
class NativeEngineBackend implements AudioBackend {
  NativeEngineBackend({MethodChannel? channel, EventChannel? spectrum})
    : _channel = channel ?? const MethodChannel('muse/engine_b'),
      _spectrum = spectrum ?? const EventChannel('muse/spectrum');

  final MethodChannel _channel;
  final EventChannel _spectrum;

  List<Playable> _queue = const [];
  int? _index;
  Duration? _duration;
  final _position = StreamController<Duration>.broadcast();
  final _durationStream = StreamController<Duration?>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _indexStream = StreamController<int?>.broadcast();
  final _status = StreamController<PlayerStatus>.broadcast();
  final _errors = StreamController<Object>.broadcast();
  StreamSubscription<Object?>? _spectrumSub;
  Timer? _ticker;

  /// 引擎里的当前下标；还没播过时为空。
  int? get index => _index;

  /// 当前频谱，32 条，每条 0 到 1。
  Stream<List<double>> get spectrum => _spectrum.receiveBroadcastStream().map(
    (event) =>
        (event as List<Object?>).cast<num>().map((v) => v.toDouble()).toList(),
  );

  @override
  Future<void> setQueue(List<Playable> items) async {
    _queue = items;
    _index = null;
    _duration = null;
    _indexStream.add(null);
    _durationStream.add(null);
  }

  @override
  Future<void> playIndex(int index, {Duration? startPosition}) async {
    if (index < 0 || index >= _queue.length) return;
    final item = _queue[index];
    final uri = item.uri;
    if (uri == null || !uri.isScheme('file')) {
      _errors.add('引擎 B 只能播本地文件：${item.track.title}');
      return;
    }
    _index = index;
    _indexStream.add(index);
    try {
      final ms = await _channel.invokeMethod<int>('load', uri.toFilePath());
      _duration = Duration(milliseconds: ms ?? 0);
      _durationStream.add(_duration);
      if (startPosition != null && startPosition > Duration.zero) {
        await seek(startPosition);
      }
      await play();
    } on PlatformException catch (e) {
      _errors.add(e.message ?? '引擎 B 加载失败');
    } on MissingPluginException {
      _errors.add('这个平台没有引擎 B');
    }
  }

  @override
  Future<void> play() async {
    await _channel.invokeMethod<void>('play');
    _playing.add(true);
    _startTicker();
  }

  @override
  Future<void> pause() async {
    await _channel.invokeMethod<void>('pause');
    _playing.add(false);
    _ticker?.cancel();
  }

  @override
  Future<void> seek(Duration position) async {
    await _channel.invokeMethod<void>('seek', position.inMilliseconds);
    _position.add(position);
  }

  @override
  Future<void> setVolume(double volume) async {
    // 音量在引擎 B 里由响度增益管；用户音量走系统。
  }

  @override
  Future<void> setSpeed(double speed) async {
    await _channel.invokeMethod<void>('setRate', speed);
  }

  @override
  Future<void> setRepeat(LoopMode mode) async {
    // 循环由 PlayerController 重新下发列表。
  }

  /// 十个频段的 EQ。
  Future<void> setEq(EqPreset preset) async {
    await _channel.invokeMethod<void>('setEq', [
      for (final band in preset.bands)
        {'hz': band.frequency, 'gain': band.gainDb, 'q': band.q},
    ]);
  }

  /// 响度均衡的增益，dB。
  Future<void> setLoudnessGain(double db) async {
    await _channel.invokeMethod<void>('setGain', db);
  }

  void _startTicker() {
    _ticker?.cancel();
    // 原生不推位置，这里按时钟估；seek 后以 seek 的值为准。
    var last = DateTime.now();
    var position = _lastPosition ?? Duration.zero;
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      final now = DateTime.now();
      position += now.difference(last);
      last = now;
      _lastPosition = position;
      _position.add(position);
    });
  }

  Duration? _lastPosition;

  @override
  Stream<Duration> get position => _position.stream;

  @override
  Stream<Duration?> get duration => _durationStream.stream;

  @override
  Stream<bool> get playing => _playing.stream;

  @override
  Stream<int?> get currentIndex => _indexStream.stream;

  @override
  Stream<PlayerStatus> get status => _status.stream;

  @override
  Stream<Object> get errors => _errors.stream;

  @override
  Future<void> dispose() async {
    _ticker?.cancel();
    await _spectrumSub?.cancel();
    await _channel.invokeMethod<void>('stop');
    await _position.close();
    await _durationStream.close();
    await _playing.close();
    await _indexStream.close();
    await _status.close();
    await _errors.close();
  }
}
