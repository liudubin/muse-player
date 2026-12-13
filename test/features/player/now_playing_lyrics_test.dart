import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muse_player/audio/audio_backend.dart';
import 'package:muse_player/audio/play_queue.dart';
import 'package:muse_player/audio/player_controller.dart';
import 'package:muse_player/audio/sleep_timer.dart';
import 'package:muse_player/data/lyrics/lrc.dart';
import 'package:muse_player/data/lyrics/lyrics_resolver.dart';
import 'package:muse_player/domain/track.dart';
import 'package:muse_player/features/player/lyrics_view.dart';
import 'package:muse_player/features/player/now_playing_page.dart';

/// 复现截图路径：全屏播放页直接打开歌词面，歌词由解析器的覆盖表给。
/// 截图里歌词区是空的，这个测试断言列表真的占住了中部。
void main() {
  testWidgets('直接打开歌词面时，列表占住屏幕中部', (tester) async {
    final track = Track(
      id: const TrackId(kind: SourceKind.local, value: 'a.mp3'),
      title: '夜车窗外',
      artist: '远灯',
      duration: const Duration(seconds: 200),
    );
    final lyrics = parseLrc(
      List.generate(
        30,
        (i) => '[00:${i.toString().padLeft(2, '0')}.00]第 $i 句',
      ).join('\n'),
    );
    final snapshot = PlayerSnapshot(
      queue: const PlayQueue(items: ['a.mp3'], index: 0),
      tracks: {'a.mp3': track},
      status: PlayerStatus.ready,
      playing: true,
      position: const Duration(seconds: 94),
      repeat: LoopMode.off,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // 全屏页顶栏有睡眠定时按钮，它要 depsProvider；这里给一个不依赖真实引擎的。
          sleepTimerProvider.overrideWith(
            (ref) => SleepTimer(backend: _FakeBackend()),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: NowPlayingPage(
              controller: _FakeController(),
              snapshot: snapshot,
              lyricsResolver: LyricsResolver(overrides: {track.id.key: lyrics}),
              initialShowLyrics: true,
            ),
          ),
        ),
      ),
    );
    // 等解析歌词的 microtask 和它触发的重建都落定。
    await tester.pumpAndSettle();

    expect(find.byType(LyricsView), findsOneWidget);
    final size = tester.getSize(find.byType(ListView));
    // ignore: avoid_print
    print('LIST SIZE: $size');
    expect(size.height, greaterThan(300));
    expect(find.text('第 94 句'), findsNothing); // 只有 30 行
    expect(find.textContaining('第 '), findsWidgets);
  });
}

class _FakeController implements PlayerController {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeBackend implements AudioBackend {
  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> pause() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
