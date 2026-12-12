import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muse_player/audio/audio_backend.dart';
import 'package:muse_player/audio/play_queue.dart';
import 'package:muse_player/audio/player_controller.dart';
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
        child: MaterialApp(
          home: Scaffold(
            body: NowPlayingPage(
              controller: _FakeController(),
              snapshot: snapshot,
              lyricsResolver: LyricsResolver(overrides: {'a.mp3': lyrics}),
              initialShowLyrics: true,
            ),
          ),
        ),
      ),
    );
    // 等 resolve 的 microtask 和它触发的重建。
    await tester.pump();
    await tester.pump();

    expect(find.byType(LyricsView), findsOneWidget);
    // 把 LyricsView 的尺寸和它构建出来的子树打出来：截图里它是空的，这里看它到底建了什么。
    final viewBox = tester.renderObject<RenderBox>(find.byType(LyricsView));
    // ignore: avoid_print
    print('VIEW SIZE: ${viewBox.size}, constraints: ${viewBox.constraints}');
    final viewElement = tester.element(find.byType(LyricsView));
    void walk(Element e, int depth) {
      final widget = e.widget;
      final box = e.renderObject is RenderBox
          ? (e.renderObject as RenderBox).size
          : null;
      // ignore: avoid_print
      print('  ${'  ' * depth}${widget.runtimeType} $box');
      e.visitChildren((c) => walk(c, depth + 1));
    }

    walk(viewElement, 0);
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
