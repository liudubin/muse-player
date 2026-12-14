import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../audio/player_controller.dart';
import '../../data/lyrics/lrc.dart';
import '../../domain/track.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';

/// 歌词视图：全屏播放页的第二面。
///
/// 封面缩到顶部一行，歌词占据主体；当前行用主文字色并居中，其余行淡下去。
/// 歌词随播放滚动，不跟手时也可以上下拖动浏览，松手三秒后回到当前行。
class LyricsView extends StatefulWidget {
  const LyricsView({
    super.key,
    required this.controller,
    required this.snapshot,
    required this.lyrics,
    required this.onBack,
  });

  final PlayerController controller;
  final PlayerSnapshot snapshot;
  final Lyrics lyrics;
  final VoidCallback onBack;

  /// 松手后多久回到当前行。
  static const returnDelay = Duration(seconds: 3);

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final _scroll = ScrollController();
  final _lineKeys = <int, GlobalKey>{};
  bool _browsing = false;
  int? _current;

  @override
  void initState() {
    super.initState();
    // 首次 build 就要有当前行：演示截图直接打开歌词面，不会有后续的快照更新来触发。
    _current = _currentIndex();
  }

  @override
  void didUpdateWidget(LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 父 widget 重建时歌词可能刚加载完（initState 时还是 none）；这里要重建，
    // 不然第一次 build 的「没有当前行」会留在屏上——截图里所有行一个样就是这个原因。
    _sync();
  }

  int? _currentIndex() {
    final line = widget.lyrics.lineAt(widget.snapshot.position);
    return line == null ? null : widget.lyrics.lines.indexOf(line);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// 播放位置变了：算出当前行，不在浏览状态就滚过去。
  void _sync() {
    final line = widget.lyrics.lineAt(widget.snapshot.position);
    final index = line == null ? null : widget.lyrics.lines.indexOf(line);
    if (index == _current) return;
    _current = index;
    if (!_browsing) {
      _scrollTo(index);
    }
  }

  void _scrollTo(int? index) {
    if (index == null) return;
    if (!_scroll.hasClients) {
      // 首帧还没布局完，滚不了——下一帧再试。不重试的话当前行在视口外，
      // 截图（和用户）看到的就是一屏没有高亮的灰字。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollTo(index);
      });
      return;
    }
    final key = _lineKeys[index];
    final box = key?.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final viewport = _scroll.position.context.storageContext.size;
    if (viewport == null) return;
    // 当前行落在视口上三分之一处：下面留出即将唱到的行，上面留出刚唱过的。
    final target =
        _scroll.offset +
        box.localToGlobal(Offset.zero).dy -
        viewport.height / 3;
    _scroll.animateTo(
      target.clamp(0.0, _scroll.position.maxScrollExtent),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  void _onDragStart(_) => setState(() => _browsing = true);

  void _onDragEnd(_) {
    unawaited(_returnToCurrent());
  }

  Future<void> _returnToCurrent() async {
    await Future<void>.delayed(LyricsView.returnDelay);
    if (!mounted) return;
    setState(() => _browsing = false);
    _scrollTo(_current);
  }

  void _seekTo(int index) {
    final line = widget.lyrics.lines[index];
    widget.controller.seek(line.at);
    setState(() {
      _browsing = false;
      _current = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final track = widget.snapshot.current;
    final lines = widget.lyrics.lines;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Header(
          track: track,
          title: track?.displayTitle ?? '',
          onBack: widget.onBack,
        ),
        const SizedBox(height: 16),
        if (widget.lyrics.isInstrumental)
          Expanded(
            child: Center(
              child: Text(
                '纯音乐',
                style: textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else if (lines.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                '这首歌还没有歌词',
                style: textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          Expanded(
            child: GestureDetector(
              onVerticalDragStart: _onDragStart,
              onVerticalDragEnd: _onDragEnd,
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.symmetric(
                  vertical: 120,
                  horizontal: 28,
                ),
                itemCount: lines.length,
                itemBuilder: (context, index) {
                  _lineKeys[index] ??= GlobalKey();
                  final line = lines[index];
                  final isCurrent = index == _current;
                  final style =
                      (isCurrent
                              ? textTheme.headlineMedium?.copyWith(
                                  // 当前行 24pt 半粗、实色；其它 16pt、40% 透明。
                                  // 原来是 22 对 17、55%——截图里看不出哪行在唱。
                                  fontWeight: FontWeight.w700,
                                  height: 1.4,
                                  color: scheme.onSurface,
                                )
                              : textTheme.bodyLarge?.copyWith(
                                  fontSize: 16,
                                  height: 1.4,
                                  color: scheme.onSurfaceVariant.withValues(
                                    alpha: 0.40,
                                  ),
                                ))
                          ?.copyWith(height: 1.4);
                  return MusePressable(
                    key: _lineKeys[index],
                    onPressed: () => _seekTo(index),
                    scale: 0.97,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                        style: style ?? const TextStyle(),
                        child: Semantics(
                          label: isCurrent ? '当前歌词：${line.text}' : line.text,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                line.text.isEmpty ? '···' : line.text,
                                textAlign: TextAlign.center,
                              ),
                              // 当前行下面一条琥珀短线：不靠字号也能一眼找到唱到哪。
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOut,
                                margin: const EdgeInsets.only(top: 6),
                                width: isCurrent ? 28 : 0,
                                height: 3,
                                decoration: BoxDecoration(
                                  color: scheme.primary,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.track,
    required this.title,
    required this.onBack,
  });

  final Track? track;
  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 16, 0),
      child: Row(
        children: [
          if (track != null) CoverArt(track: track!, size: 44, borderRadius: 6),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title.isEmpty ? '歌词' : title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          IconButton(
            tooltip: '回到封面',
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            onPressed: onBack,
          ),
        ],
      ),
    );
  }
}
