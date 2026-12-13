import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/audio/audio_backend.dart';
import 'package:muse_player/audio/sleep_timer.dart';

void main() {
  late _FakeBackend backend;
  late SleepTimer timer;

  late DateTime now;
  late Duration elapsed;

  setUp(() {
    backend = _FakeBackend();
    now = DateTime(2026, 12, 13, 22);
    elapsed = Duration.zero;
    timer = SleepTimer(
      backend: backend,
      fadeOut: const Duration(seconds: 3),
      now: () => now.add(elapsed),
    );
  });

  tearDown(() => timer.dispose());

  group('SleepTimer 倒计时', () {
    test('状态流报出结束时刻', () async {
      final states = <SleepTimerState>[];
      final sub = timer.state.listen(states.add);
      await Future<void>.delayed(Duration.zero);
      timer.startMinutes(30);
      await Future<void>.delayed(Duration.zero);
      expect(states, isNotEmpty);
      expect(states.last.endsAt, isNotNull);
      expect(states.last.remaining!.inMinutes, 30);
      expect(states.last.isOff, isFalse);
      await sub.cancel();
    });

    test('到点淡出后暂停，再把音量放回', () {
      fakeAsync((async) {
        timer.startMinutes(15);
        // 走到淡出开始前（淡出比截止早 3 秒）。
        elapsed += const Duration(minutes: 14, seconds: 50);
        async.elapse(const Duration(minutes: 14, seconds: 50));
        expect(backend.paused, isFalse);
        // 走完淡出的 3 秒。
        elapsed += const Duration(seconds: 4);
        async.elapse(const Duration(seconds: 4));
        expect(backend.paused, isTrue);
        expect(backend.volumes.last, 1);
        expect(timer.current.isOff, isTrue);
      });
    });

    test('取消后不再触发', () {
      fakeAsync((async) {
        timer.startMinutes(15);
        timer.cancel();
        elapsed += const Duration(minutes: 20);
        async.elapse(const Duration(minutes: 20));
        expect(backend.paused, isFalse);
        expect(timer.current.isOff, isTrue);
      });
    });

    test('再设一个会顶掉前一个', () {
      fakeAsync((async) {
        timer.startMinutes(15);
        elapsed += const Duration(minutes: 5);
        async.elapse(const Duration(minutes: 5));
        timer.startMinutes(60);
        elapsed += const Duration(minutes: 11);
        async.elapse(const Duration(minutes: 11));
        expect(backend.paused, isFalse, reason: '第一个 15 分钟的早该到了');
        elapsed += const Duration(minutes: 50);
        async.elapse(const Duration(minutes: 50));
        expect(backend.paused, isTrue);
      });
    });
  });

  group('SleepTimer 本曲结束', () {
    test('曲目结束时淡出暂停', () {
      fakeAsync((async) {
        timer.startAfterTrack();
        expect(timer.current.endsWithTrack, isTrue);
        expect(timer.current.endsAt, isNull);
        timer.onTrackCompleted();
        elapsed += const Duration(seconds: 4);
        async.elapse(const Duration(seconds: 4));
        expect(backend.paused, isTrue);
      });
    });

    test('没开的时候曲目结束不暂停', () {
      fakeAsync((async) {
        timer.onTrackCompleted();
        elapsed += const Duration(seconds: 4);
        async.elapse(const Duration(seconds: 4));
        expect(backend.paused, isFalse);
      });
    });
  });

  test('淡出是渐变的：音量从 1 一路往下', () {
    fakeAsync((async) {
      timer.startMinutes(15);
      elapsed += const Duration(minutes: 14, seconds: 50);
      async.elapse(const Duration(minutes: 14, seconds: 50));
      elapsed += const Duration(seconds: 2);
      async.elapse(const Duration(seconds: 2));
      expect(backend.volumes.length, greaterThan(5));
      expect(backend.volumes.first, 1);
      expect(backend.volumes.last, lessThan(0.5));
    });
  });
}

class _FakeBackend implements AudioBackend {
  bool paused = false;
  final volumes = <double>[];

  @override
  Future<void> setVolume(double volume) async {
    volumes.add(volume);
  }

  @override
  Future<void> pause() async {
    paused = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
