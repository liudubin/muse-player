import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muse_player/audio/audio_backend.dart';
import 'package:muse_player/audio/play_queue.dart';
import 'package:muse_player/audio/player_controller.dart';
import 'package:muse_player/data/lyrics/lrc.dart';
import 'package:muse_player/domain/track.dart';
import 'package:muse_player/features/player/lyrics_view.dart';

void main() {
  testWidgets('歌词面渲染出每一行，当前行高亮', (tester) async {
    final track = Track(
      id: const TrackId(kind: SourceKind.local, value: 'a.mp3'),
      title: '夜车窗外',
      artist: '远灯',
      duration: const Duration(seconds: 200),
    );
    final lyrics = parseLrc('[00:00.00]第一句\n[01:30.00]第二句\n[03:00.00]第三句');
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
            body: LyricsView(
              controller: _FakeController(),
              snapshot: snapshot,
              lyrics: lyrics,
              onBack: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('第一句'), findsOneWidget);
    expect(find.text('第二句'), findsOneWidget);
    expect(find.text('第三句'), findsOneWidget);
    // 94 秒落在第二句（90 秒）上：当前行用主文字色，其余行是次级色。
    final scheme = Theme.of(tester.element(find.text('第二句'))).colorScheme;
    // 取最近的那一层：歌词行外还可能套着别的默认文字样式。
    Color? colorOf(String text) => tester
        .widget<AnimatedDefaultTextStyle>(
          find
              .ancestor(
                of: find.text(text),
                matching: find.byType(AnimatedDefaultTextStyle),
              )
              .first,
        )
        .style
        .color;
    expect(colorOf('第二句'), scheme.onSurface);
    expect(colorOf('第一句'), isNot(scheme.onSurface));
    expect(colorOf('第三句'), isNot(scheme.onSurface));
    // 列表要真的占住中部：高度为零时一行都看不见（截图里就是这个问题）。
    final listSize = tester.getSize(find.byType(ListView));
    expect(listSize.height, greaterThan(300));
  });

  testWidgets('没有歌词时说明原因', (tester) async {
    final snapshot = PlayerSnapshot.empty;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LyricsView(
            controller: _FakeController(),
            snapshot: snapshot,
            lyrics: const Lyrics.none(),
            onBack: () {},
          ),
        ),
      ),
    );
    expect(find.text('这首歌还没有歌词'), findsOneWidget);
  });

  testWidgets('纯音乐显示纯音乐', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LyricsView(
            controller: _FakeController(),
            snapshot: PlayerSnapshot.empty,
            lyrics: const Lyrics.instrumental(),
            onBack: () {},
          ),
        ),
      ),
    );
    expect(find.text('纯音乐'), findsOneWidget);
  });
}

class _FakeController implements PlayerController {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
