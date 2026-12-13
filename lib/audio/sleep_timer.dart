import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import 'audio_backend.dart';

/// 睡眠定时：到点淡出后暂停。
///
/// 两种方式：倒计时（15/30/45/60 分钟）或「本曲结束」。
/// 淡出用 3 秒：直接停会吓人，尤其是戴着耳机睡着的时候。
/// 用户在倒计时期间动了播放（暂停、切歌）不打断定时；手动取消才停。
class SleepTimer {
  SleepTimer({
    required this.backend,
    this.fadeOut = const Duration(seconds: 3),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final AudioBackend backend;

  /// 淡出时长；到点前这么久开始把音量往下拉。
  final Duration fadeOut;

  /// 现在几点；测试里固定。
  final DateTime Function() _now;

  Timer? _timer;
  DateTime? _endsAt;
  bool _endsWithTrack = false;
  final _state = StreamController<SleepTimerState>.broadcast();

  /// 状态变化：剩余时间、取消、触发。
  Stream<SleepTimerState> get state => _state.stream;

  SleepTimerState get current => _endsAt == null && !_endsWithTrack
      ? const SleepTimerState.off()
      : SleepTimerState(
          endsAt: _endsAt,
          remaining: _endsAt?.difference(_now()),
          endsWithTrack: _endsWithTrack,
        );

  /// 几分钟后停。
  void startMinutes(int minutes) {
    cancel(silent: true);
    _endsAt = _now().add(Duration(minutes: minutes));
    _endsWithTrack = false;
    _schedule();
    _emit();
  }

  /// 本曲结束就停。
  void startAfterTrack() {
    cancel(silent: true);
    _endsWithTrack = true;
    _emit();
  }

  /// 曲目结束事件；开了「本曲结束」时触发。
  void onTrackCompleted() {
    if (_endsWithTrack) {
      unawaited(fadeAndPause());
    }
  }

  void cancel({bool silent = false}) {
    _timer?.cancel();
    _timer = null;
    _endsAt = null;
    _endsWithTrack = false;
    if (!silent) _emit();
  }

  void _schedule() {
    _timer?.cancel();
    final endsAt = _endsAt;
    if (endsAt == null) return;
    final untilFade = endsAt.difference(_now()) - fadeOut;
    if (untilFade <= Duration.zero) {
      unawaited(fadeAndPause());
      return;
    }
    _timer = Timer(untilFade, () => unawaited(fadeAndPause()));
  }

  /// 淡出后暂停，再把音量放回去（下一首正常）。
  Future<void> fadeAndPause() async {
    _timer?.cancel();
    _timer = null;
    final steps = 30;
    for (var i = steps; i >= 0; i--) {
      await backend.setVolume(i / steps);
      await Future<void>.delayed(fadeOut ~/ steps);
    }
    await backend.pause();
    await backend.setVolume(1);
    _endsAt = null;
    _endsWithTrack = false;
    _emit();
  }

  void _emit() {
    if (_state.isClosed) return;
    _state.add(current);
  }

  void dispose() {
    _timer?.cancel();
    _state.close();
  }
}

/// 某一时刻的睡眠定时状态。
class SleepTimerState {
  const SleepTimerState({
    this.endsAt,
    this.remaining,
    this.endsWithTrack = false,
  });

  /// 关闭。
  const SleepTimerState.off()
    : endsAt = null,
      remaining = null,
      endsWithTrack = false;

  /// 倒计时的结束时刻；「本曲结束」时为空。
  final DateTime? endsAt;

  final bool endsWithTrack;

  bool get isOff => endsAt == null && !endsWithTrack;

  /// 还剩多久；由定时器在发状态时按它的时钟算好，「本曲结束」时为空。
  final Duration? remaining;
}

/// 全应用唯一的睡眠定时器。
final sleepTimerProvider = Provider<SleepTimer>((ref) {
  final timer = SleepTimer(backend: ref.watch(depsProvider).player.backend);
  ref.onDispose(timer.dispose);
  return timer;
});
