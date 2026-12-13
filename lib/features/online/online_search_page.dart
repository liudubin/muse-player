import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../audio/player_controller.dart';
import '../../domain/library_models.dart';
import '../../domain/music_source.dart';
import '../../domain/track.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/glass.dart';
import 'netease_providers.dart';

/// 在线平台搜索页：输入框在页面上，结果按曲目列出，点一首就把整个结果列表排进队列。
///
/// 搜索框防抖 400 毫秒；没登录时顶部说明并给去登录的入口，游客也能搜（结果可能播不了）。
/// 网易云与 QQ 音乐共用这一个页面，按 [platform] 取来源与 cookie。
class OnlineSearchPage extends ConsumerStatefulWidget {
  const OnlineSearchPage({super.key, required this.platform, this.source});

  /// `netease` 或 `qq`。
  final String platform;

  /// 测试里注入假的来源。
  final MusicSource? source;

  @override
  ConsumerState<OnlineSearchPage> createState() => _OnlineSearchPageState();
}

class _OnlineSearchPageState extends ConsumerState<OnlineSearchPage> {
  String get _platform => widget.platform;

  /// 酷狗不用登录；cookie 为空字符串表示「这平台不需要登录」。
  static const _needsLogin = {'qq': true, 'netease': true};
  String get _title => switch (_platform) {
    'qq' => '搜索 QQ 音乐',
    'kugou' => '搜索酷狗',
    _ => '搜索网易云音乐',
  };
  String get _loginPath => switch (_platform) {
    'qq' => '/settings/qq/login',
    _ => '/settings/netease/login',
  };
  bool get _loginRequired => _needsLogin[_platform] ?? false;
  final _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      setState(() => _query = value.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final source =
        widget.source ??
        switch (_platform) {
          'qq' => ref.watch(qqSourceProvider).value,
          'kugou' => ref.watch(kugouSourceProvider).value,
          _ => ref.watch(neteaseSourceProvider).value,
        } ??
        widget.source;
    final cookie = !_loginRequired
        ? ''
        : switch (_platform) {
            'qq' => ref.watch(qqCookieProvider).value,
            _ => ref.watch(neteaseCookieProvider).value,
          };
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: MuseGlassAppBar(title: Text(_title)),
      body: Padding(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight,
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: SearchBar(
                controller: _controller,
                hintText: '歌名、歌手、专辑',
                onChanged: _onChanged,
                leading: const Icon(Icons.search),
              ),
            ),
            if (_loginRequired && (cookie == null || cookie.isEmpty))
              _LoginHint(onLogin: () => context.push(_loginPath)),
            Expanded(child: _buildResults(source, cookie)),
          ],
        ),
      ),
    );
  }

  Widget _buildResults(MusicSource? source, String? cookie) {
    if (_query.isEmpty) {
      return const Center(child: Text('输入歌名或歌手开始搜索'));
    }
    if (source == null) {
      return const Center(child: Text('还没准备好'));
    }
    return FutureBuilder<SearchResults>(
      future: source.search(_query),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          final error = snapshot.error;
          return Center(
            child: Text(
              error is MusicSourceException ? error.message : '搜索失败，请稍后再试',
            ),
          );
        }
        final results = snapshot.data ?? const SearchResults();
        if (results.tracks.isEmpty) {
          return const Center(child: Text('没有找到'));
        }
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 150),
          itemCount: results.tracks.length,
          itemBuilder: (context, index) => _OnlineTrackTile(
            track: results.tracks[index],
            queue: results.tracks,
          ),
        );
      },
    );
  }
}

/// 没登录时的说明：游客能搜，但很多歌播不了。
class _LoginHint extends StatelessWidget {
  const _LoginHint({required this.onLogin});

  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '还没登录。游客能搜，但很多歌播不了。',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          TextButton(onPressed: onLogin, child: const Text('去登录')),
        ],
      ),
    );
  }
}

class _OnlineTrackTile extends ConsumerWidget {
  const _OnlineTrackTile({required this.track, required this.queue});

  final Track track;
  final List<Track> queue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(depsProvider).player;
    final current =
        (ref.watch(playerSnapshotProvider).value ?? PlayerSnapshot.empty)
            .current;
    final playing = current?.id == track.id;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return ListTile(
      leading: SizedBox(
        width: 44,
        height: 44,
        child: playing
            ? Icon(Icons.graphic_eq, color: scheme.primary)
            : CoverArt(track: track, size: 44, borderRadius: 6),
      ),
      title: Text(
        track.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: playing
            ? textTheme.bodyLarge?.copyWith(color: scheme.primary)
            : null,
      ),
      subtitle: Text(
        [track.artist, track.album].whereType<String>().join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: track.duration == null
          ? null
          : Text(
              _format(track.duration!),
              style: textTheme.bodySmall?.copyWith(color: scheme.outline),
            ),
      onTap: () => player.setTracks(queue, startIndex: queue.indexOf(track)),
    );
  }
}

String _format(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$m:$s';
}
