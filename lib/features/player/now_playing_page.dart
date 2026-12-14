import 'dart:async';
import 'dart:ui';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palette_generator/palette_generator.dart';

import '../../app/theme.dart';
import '../../audio/play_queue.dart';
import '../../audio/player_controller.dart';
import '../../audio/sleep_timer.dart';
import '../../data/lyrics/lrc.dart';
import '../../data/lyrics/lyrics_resolver.dart';
import '../../domain/track.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/glass.dart';
import '../../widgets/pressable.dart';
import '../../widgets/tap_icon.dart';
import 'lyrics_view.dart';
import 'queue_page.dart';
import 'spectrum_bar.dart';

String coverHeroTag(Track track) => 'cover:${track.id.key}';

/// 全屏正在播放页：迷你条里的小封面在这里原地长大。
class NowPlayingPage extends StatefulWidget {
  const NowPlayingPage({
    super.key,
    required this.controller,
    required this.snapshot,
    this.lyricsResolver = const LyricsResolver(),
    this.initialShowLyrics = false,
  });

  final PlayerController controller;
  final PlayerSnapshot snapshot;

  /// 找歌词的策略；演示模式传入带固定歌词的版本。
  final LyricsResolver lyricsResolver;

  /// 打开就停在歌词面；演示截图用，正常使用时点封面才翻过去。
  final bool initialShowLyrics;

  @override
  State<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends State<NowPlayingPage> {
  Color? _ambient;
  Track? _ambientFor;
  late bool _showLyrics = widget.initialShowLyrics;
  Lyrics? _lyrics;
  Track? _lyricsFor;

  /// 换歌时收起歌词面，并去找新歌的歌词；找到之前先显示「还没有」。
  Future<void> _ensureLyrics() async {
    final track = widget.snapshot.current;
    if (identical(track, _lyricsFor)) return;
    _lyricsFor = track;
    _lyrics = null;
    _showLyrics = widget.initialShowLyrics;
    if (track == null) return;
    final found = await widget.lyricsResolver.resolve(track);
    if (!mounted || !identical(track, widget.snapshot.current)) return;
    setState(() => _lyrics = found);
  }

  @override
  void initState() {
    super.initState();
    // 直接打开就停在歌词面时（演示截图），首次 build 就要有歌词可找，不能等快照更新。
    unawaited(_ensureLyrics());
  }

  @override
  void didUpdateWidget(NowPlayingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 歌词异步找，找到了再 setState；这里不等它。
    unawaited(_ensureLyrics());
    _updateAmbient();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateAmbient();
  }

  /// 背景取封面主色：深色模式压暗，浅色模式提亮，并限制饱和度，保证文字始终读得清。
  void _updateAmbient() {
    final track = widget.snapshot.current;
    if (identical(track, _ambientFor)) {
      return;
    }
    _ambientFor = track;
    final coverPath = track?.coverPath;
    if (track == null || coverPath == null || !File(coverPath).existsSync()) {
      setState(() => _ambient = null);
      return;
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    PaletteGenerator.fromImageProvider(
          FileImage(File(coverPath)),
          size: const Size(48, 48),
          maximumColorCount: 8,
        )
        .then((palette) {
          if (!mounted || !identical(track, widget.snapshot.current)) {
            return;
          }
          final color = palette.dominantColor ?? palette.mutedColor;
          setState(
            () => _ambient = color == null
                ? null
                : _ambientFrom(color.color, dark),
          );
        })
        .catchError((Object error) {
          if (mounted) {
            setState(() => _ambient = null);
          }
        });
  }

  static Color _ambientFrom(Color source, bool dark) {
    final hsl = HSLColor.fromColor(source);
    final saturation = hsl.saturation.clamp(0.0, dark ? 0.45 : 0.35);
    final lightness = dark ? 0.18 : 0.92;
    return HSLColor.fromAHSL(1, hsl.hue, saturation, lightness).toColor();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final snapshot = widget.snapshot;
    final track = snapshot.current;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final background = _ambient ?? scheme.surface;
    final dark = Theme.of(context).brightness == Brightness.dark;

    // 背景是封面放大再重模糊：所有玻璃面板浮在上面，底下永远有封面的颜色在流。
    // 以前是单色——玻璃下面没东西可透，截图里和实色没区别。
    final cover = track;
    return Scaffold(
      backgroundColor: background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (cover != null)
            IgnorePointer(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 60, sigmaY: 60),
                child: Transform.scale(
                  scale: 1.6,
                  child: CoverArt(
                    track: cover,
                    fill: true,
                    borderRadius: BorderRadius.zero,
                  ),
                ),
              ),
            ),
          // ambient 色盖一层，压住封面的细节，只留颜色。
          ColoredBox(color: background.withValues(alpha: dark ? 0.55 : 0.62)),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final contentWidth = width > 720 ? 560.0 : width - 48.0;
                final coverSize = contentWidth.clamp(0.0, 420.0);
                return AnimatedContainer(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 380),
                  curve: Curves.easeOutCubic,
                  color: background,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _TopBar(
                        onCollapse: () => Navigator.of(context).maybePop(),
                        onOpenQueue: () => showQueuePage(
                          context,
                          widget.controller,
                          widget.snapshot,
                        ),
                      ),
                      Expanded(
                        child: _showLyrics && track != null
                            ? LyricsView(
                                controller: widget.controller,
                                snapshot: snapshot,
                                lyrics: _lyrics ?? const Lyrics.none(),
                                onBack: () =>
                                    setState(() => _showLyrics = false),
                              )
                            : SingleChildScrollView(
                                padding: const EdgeInsets.fromLTRB(
                                  24,
                                  8,
                                  24,
                                  24,
                                ),
                                child: Center(
                                  child: SizedBox(
                                    width: contentWidth,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Center(
                                          child: track == null
                                              ? const SizedBox.shrink()
                                              : MusePressable(
                                                  scale: 0.96,
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  onPressed: () => setState(
                                                    () => _showLyrics = true,
                                                  ),
                                                  child: Semantics(
                                                    button: true,
                                                    label: '查看歌词',
                                                    child: CoverArt(
                                                      track: track,
                                                      size: coverSize,
                                                      borderRadius: 12,
                                                      elevation: 6,
                                                      heroTag: coverHeroTag(
                                                        track,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                        ),
                                        const SizedBox(height: 32),
                                        _FadeIn(
                                          reduceMotion: reduceMotion,
                                          delay: const Duration(
                                            milliseconds: 120,
                                          ),
                                          child: Text(
                                            track?.displayTitle ?? '还没有在播的歌',
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: textTheme.headlineSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                  height: 1.25,
                                                  color: scheme.onSurface,
                                                ),
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        _FadeIn(
                                          reduceMotion: reduceMotion,
                                          delay: const Duration(
                                            milliseconds: 160,
                                          ),
                                          child: Text(
                                            track?.displayArtist ?? '去资料库挑一首',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: textTheme.bodyLarge
                                                ?.copyWith(
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                          ),
                                        ),
                                        const SizedBox(height: 20),
                                        // 频谱：只有引擎 B 在跑时才有数据，其余时候是一排安静的零。
                                        const SpectrumBar(),
                                        const SizedBox(height: 8),
                                        _Progress(
                                          controller: widget.controller,
                                          snapshot: snapshot,
                                        ),
                                        const SizedBox(height: 8),
                                        _TransportRow(
                                          controller: widget.controller,
                                          snapshot: snapshot,
                                        ),
                                        const SizedBox(height: 20),
                                        _BottomRow(
                                          lyrics: _lyrics,
                                          track: track,
                                          position: snapshot.position,
                                          onShowLyrics: () => setState(
                                            () => _showLyrics = true,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 睡眠定时：顶栏上的月亮按钮，弹出时长选项；开着时图标点亮并显示剩余。
class _SleepTimerButton extends ConsumerWidget {
  const _SleepTimerButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.watch(sleepTimerProvider);
    final scheme = Theme.of(context).colorScheme;
    return StreamBuilder<SleepTimerState>(
      stream: timer.state,
      initialData: timer.current,
      builder: (context, snapshot) {
        final s = snapshot.data ?? timer.current;
        final active = !s.isOff;
        final label = active
            ? (s.endsWithTrack
                  ? '睡眠定时：本曲结束'
                  : '睡眠定时：${_remaining(s.remaining)}')
            : '睡眠定时';
        return Semantics(
          button: true,
          label: label,
          child: PopupMenuButton<String>(
            tooltip: label,
            icon: Icon(
              active ? Icons.bedtime : Icons.bedtime_outlined,
              color: active ? scheme.primary : null,
            ),
            onSelected: (value) {
              if (value == 'off') {
                timer.cancel();
              } else if (value == 'track') {
                timer.startAfterTrack();
              } else {
                timer.startMinutes(int.parse(value));
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: '15', child: Text('15 分钟后')),
              const PopupMenuItem(value: '30', child: Text('30 分钟后')),
              const PopupMenuItem(value: '45', child: Text('45 分钟后')),
              const PopupMenuItem(value: '60', child: Text('60 分钟后')),
              const PopupMenuItem(value: 'track', child: Text('本曲结束')),
              if (active)
                const PopupMenuItem(value: 'off', child: Text('取消定时')),
            ],
          ),
        );
      },
    );
  }

  static String _remaining(Duration? d) {
    if (d == null) return '';
    final m = d.inMinutes;
    return m >= 1 ? '$m 分钟' : '${d.inSeconds} 秒';
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onCollapse, required this.onOpenQueue});

  final VoidCallback onCollapse;
  final VoidCallback onOpenQueue;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          TapIcon(
            icon: Icons.keyboard_arrow_down,
            label: '收起播放页',
            size: 28,
            onPressed: onCollapse,
          ),
          Expanded(
            child: Text(
              '正在播放',
              textAlign: TextAlign.center,
              style: textTheme.labelLarge?.copyWith(
                letterSpacing: 0.4,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const _SleepTimerButton(),
          TapIcon(
            icon: Icons.queue_music,
            label: '打开播放队列',
            onPressed: onOpenQueue,
          ),
        ],
      ),
    );
  }
}

/// 新出现的控件淡入，封面放大到位后再出现。
class _FadeIn extends StatefulWidget {
  const _FadeIn({
    required this.child,
    required this.reduceMotion,
    this.delay = Duration.zero,
  });

  final Widget child;
  final bool reduceMotion;
  final Duration delay;

  @override
  State<_FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<_FadeIn> {
  double _opacity = 0;

  @override
  void initState() {
    super.initState();
    if (widget.reduceMotion) {
      _opacity = 1;
    } else {
      Future<void>.delayed(widget.delay, () {
        if (mounted) {
          setState(() => _opacity = 1);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _opacity,
      duration: widget.reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      child: widget.child,
    );
  }
}

class _Progress extends StatefulWidget {
  const _Progress({required this.controller, required this.snapshot});

  final PlayerController controller;
  final PlayerSnapshot snapshot;

  @override
  State<_Progress> createState() => _ProgressState();
}

class _ProgressState extends State<_Progress> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(child: _build(context));
  }

  Widget _build(BuildContext context) {
    final duration = widget.snapshot.current?.duration;
    if (duration == null) {
      // 直播流没有进度可言：不放一条永远不会动的进度条，直接说明这是直播。
      final scheme = Theme.of(context).colorScheme;
      return Semantics(
        label: '直播中',
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              Icon(Icons.circle, size: 8, color: scheme.primary),
              const SizedBox(width: 8),
              Text(
                '直播',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: scheme.primary),
              ),
            ],
          ),
        ),
      );
    }
    final total = duration.inMilliseconds.toDouble();
    final position =
        (_dragging ?? widget.snapshot.position.inMilliseconds.toDouble()).clamp(
          0.0,
          total <= 0 ? 0.0 : total,
        );
    final canSeek = total > 0 && widget.snapshot.current != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 28,
          child: Slider(
            value: position,
            max: total <= 0 ? 1 : total,
            onChanged: canSeek
                ? (value) => setState(() => _dragging = value)
                : null,
            onChangeEnd: canSeek
                ? (value) {
                    widget.controller.seek(
                      Duration(milliseconds: value.round()),
                    );
                    setState(() => _dragging = null);
                  }
                : null,
            semanticFormatterCallback: canSeek
                ? (value) =>
                      '播放进度 ${_format(Duration(milliseconds: value.round()))}，共 ${_format(duration)}'
                : null,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _format(Duration(milliseconds: position.round())),
                style: timeCodeStyle(context),
              ),
              Text(_format(duration), style: timeCodeStyle(context)),
            ],
          ),
        ),
      ],
    );
  }
}

String _format(Duration duration) {
  final minutes = duration.inMinutes;
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

/// 控制行下面的一行：左边是歌词的当前句（没歌词时是专辑名），右边「歌词」按钮。
///
/// 以前这下面是四分之一屏的空白，页面重心偏上。歌词本来就能点封面进去，
/// 但没有任何提示——这里把下一句露出来，既填了底部，也让人知道有歌词。
class _BottomRow extends StatelessWidget {
  const _BottomRow({
    required this.lyrics,
    required this.track,
    required this.position,
    required this.onShowLyrics,
  });

  final Lyrics? lyrics;
  final Track? track;
  final Duration position;
  final VoidCallback onShowLyrics;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final l = lyrics;
    final hasLyrics = l != null && l.lines.isNotEmpty;
    final current = hasLyrics ? l.lineAt(position) : null;
    final text = current?.text.isNotEmpty == true
        ? current!.text
        : (track?.album ?? (hasLyrics ? '· · ·' : '纯音乐'));
    return MuseGlass(
      borderRadius: BorderRadius.circular(18),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              label: hasLyrics ? '歌词：$text' : '专辑：$text',
              child: Text(
                text,
                style: textTheme.bodyMedium?.copyWith(
                  color: hasLyrics ? scheme.onSurface : scheme.onSurfaceVariant,
                  fontStyle: hasLyrics ? null : FontStyle.italic,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: 12),
          if (hasLyrics)
            MusePressable(
              onPressed: onShowLyrics,
              child: Semantics(
                button: true,
                label: '查看歌词',
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Text(
                    '歌词',
                    style: textTheme.labelLarge?.copyWith(
                      color: scheme.primary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TransportRow extends StatefulWidget {
  const _TransportRow({required this.controller, required this.snapshot});

  final PlayerController controller;
  final PlayerSnapshot snapshot;

  /// 常用倍速：0.5 / 0.75 / 1 / 1.25 / 1.5 / 2。
  static const speeds = <double>[0.5, 0.75, 1, 1.25, 1.5, 2];

  @override
  State<_TransportRow> createState() => _TransportRowState();
}

class _TransportRowState extends State<_TransportRow> {
  /// 当前倍速；只在本页活着时记，重启回 1x（速度是临时的，不该跨启动）。
  double _speed = 1;

  PlayerController get controller => widget.controller;
  PlayerSnapshot get snapshot => widget.snapshot;

  Future<void> _pickSpeed() async {
    final picked = await showModalBottomSheet<double>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                '播放速度',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            for (final speed in _TransportRow.speeds)
              ListTile(
                title: Text(speed == 1 ? '正常' : '${speed}x'),
                trailing: speed == _speed
                    ? const Icon(Icons.check, size: 20)
                    : null,
                onTap: () => Navigator.of(context).pop(speed),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked == null || picked == _speed) return;
    setState(() => _speed = picked);
    await controller.setSpeed(picked);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasTrack = snapshot.current != null;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final playing = snapshot.playing && !snapshot.isStoppedAtEnd;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        TapIcon(
          icon: Icons.shuffle,
          label: snapshot.shuffle ? '关闭随机播放' : '随机播放',
          active: snapshot.shuffle,
          onPressed: hasTrack
              ? () => controller.setShuffle(!snapshot.shuffle)
              : null,
        ),
        TapIcon(
          icon: Icons.skip_previous,
          label: '上一首',
          size: 34,
          onPressed: hasTrack ? controller.previous : null,
        ),
        // 播放键是这一页唯一有实心底的控件。
        Semantics(
          button: true,
          label: playing ? '暂停' : '播放',
          hint: '长按选倍速',
          onTap: hasTrack ? controller.toggle : null,
          onLongPress: hasTrack ? _pickSpeed : null,
          excludeSemantics: true,
          child: TapScale(
            reduceMotion: reduceMotion,
            child: MuseGlass(
              borderRadius: BorderRadius.circular(36),
              child: Material(
                color: scheme.primary.withValues(alpha: 0.35),
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: hasTrack ? controller.toggle : null,
                  // 长按选倍速——和视频 App 一个惯例；速度不是 1x 时右下角亮一个小角标。
                  onLongPress: hasTrack ? _pickSpeed : null,
                  child: SizedBox(
                    width: 72,
                    height: 72,
                    child: Stack(
                      children: [
                        Center(
                          child: Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 40,
                            color: scheme.onPrimary,
                          ),
                        ),
                        if (_speed != 1)
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: Text(
                              '${_speed}x',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: scheme.onPrimary,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        TapIcon(
          icon: Icons.skip_next,
          label: '下一首',
          size: 34,
          onPressed: hasTrack ? controller.next : null,
        ),
        TapIcon(
          icon: switch (snapshot.repeat) {
            LoopMode.off => Icons.repeat,
            LoopMode.all => Icons.repeat,
            LoopMode.one => Icons.repeat_one,
          },
          label: switch (snapshot.repeat) {
            LoopMode.off => '列表循环',
            LoopMode.all => '单曲循环',
            LoopMode.one => '关闭循环',
          },
          active: snapshot.repeat != LoopMode.off,
          onPressed: hasTrack
              ? () => controller.setRepeat(_nextRepeat(snapshot.repeat))
              : null,
        ),
      ],
    );
  }
}

LoopMode _nextRepeat(LoopMode mode) {
  switch (mode) {
    case LoopMode.off:
      return LoopMode.all;
    case LoopMode.all:
      return LoopMode.one;
    case LoopMode.one:
      return LoopMode.off;
  }
}
