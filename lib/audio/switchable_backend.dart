import 'dart:async';

import 'package:flutter/foundation.dart';

import 'audio_backend.dart';
import 'eq_models.dart';
import 'native_engine_backend.dart';
import 'play_queue.dart';

/// 按规则在引擎 A 和 B 之间切换。
///
/// 规则：iOS 且（EQ 不是关闭、或响度均衡开着、或频谱开着）且曲目是本地文件 → B；
/// 其余都走 A。远端曲目、直播流、没开任何音效时 A 更稳。
/// 决定在每首歌唱之前做，切换时把位置带过去；运行中改设置从下一首生效。
class SwitchableBackend implements AudioBackend {
  SwitchableBackend({
    required AudioBackend primary,
    required NativeEngineBackend secondary,
    this.eqPreset = EqPreset.flat,
    this.loudness = false,
    this.spectrumOn = false,
  }) : _a = primary,
       _b = secondary;

  final AudioBackend _a;
  final NativeEngineBackend _b;

  EqPreset eqPreset;
  bool loudness;
  bool spectrumOn;

  AudioBackend get _active => _usingB ? _b : _a;
  bool _usingB = false;
  List<Playable> _queue = const [];

  /// 现在选 B 划不划算：iOS、有音效要处理、曲目是本地文件。
  bool shouldUseB(Playable item) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return false;
    final wantsProcessing = !eqPreset.isFlat || loudness || spectrumOn;
    if (!wantsProcessing) return false;
    final uri = item.uri;
    return uri != null && uri.isScheme('file');
  }

  /// 引擎 B 的频谱流；只在走 B 时有数据。频谱页据此画条。
  Stream<List<double>> get spectrum => _b.spectrum;

  /// 换 EQ 预设；下一首歌生效。
  void setEq(EqPreset preset) {
    eqPreset = preset;
    if (_usingB) _b.setEq(preset);
  }

  void setLoudness(bool on) {
    loudness = on;
  }

  void setSpectrum(bool on) {
    spectrumOn = on;
  }

  @override
  Future<void> setQueue(List<Playable> items) async {
    _queue = items;
    await _a.setQueue(items);
    await _b.setQueue(items);
  }

  @override
  Future<void> playIndex(int index, {Duration? startPosition}) async {
    if (index < 0 || index >= _queue.length) return;
    final useB = shouldUseB(_queue[index]);
    if (useB != _usingB) {
      // 切换前停掉另一个，避免两边同时出声。
      if (_usingB) {
        await _b.pause();
      } else {
        await _a.pause();
      }
      _usingB = useB;
      if (useB) {
        await _b.setEq(eqPreset);
      }
    }
    await _active.playIndex(index, startPosition: startPosition);
  }

  @override
  Future<void> play() => _active.play();

  @override
  Future<void> pause() => _active.pause();

  @override
  Future<void> seek(Duration position) => _active.seek(position);

  @override
  Future<void> setVolume(double volume) => _active.setVolume(volume);

  @override
  Future<void> setSpeed(double speed) => _active.setSpeed(speed);

  @override
  Future<void> setRepeat(LoopMode mode) => _active.setRepeat(mode);

  @override
  Stream<Duration> get position => _merge(_a.position, _b.position);

  @override
  Stream<Duration?> get duration => _merge(_a.duration, _b.duration);

  @override
  Stream<bool> get playing => _merge(_a.playing, _b.playing);

  @override
  Stream<int?> get currentIndex => _merge(_a.currentIndex, _b.currentIndex);

  @override
  Stream<PlayerStatus> get status => _merge(_a.status, _b.status);

  @override
  Stream<Object> get errors => _merge(_a.errors, _b.errors);

  /// 两个引擎的事件合成一条：只听当前活跃的那个。
  Stream<T> _merge<T>(Stream<T> a, Stream<T> b) {
    final controller = StreamController<T>.broadcast();
    final subA = a.listen((v) {
      if (!_usingB) controller.add(v);
    });
    final subB = b.listen((v) {
      if (_usingB) controller.add(v);
    });
    controller.onCancel = () {
      subA.cancel();
      subB.cancel();
    };
    return controller.stream;
  }

  @override
  Future<void> dispose() async {
    await _a.dispose();
    await _b.dispose();
  }
}
