import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../audio/player_controller.dart';
import '../../data/radio/radio_browser_api.dart';
import '../../domain/radio_station.dart';
import '../../domain/track.dart';
import '../../widgets/card_shelf.dart';
import '../../widgets/glass.dart';
import '../../widgets/tap_icon.dart';
import 'radio_providers.dart';

/// 电台：我的电台、搜索、按标签浏览。点一台电台就播，星标收藏或取消收藏。
class RadioPage extends ConsumerStatefulWidget {
  const RadioPage({super.key});

  @override
  ConsumerState<RadioPage> createState() => _RadioPageState();
}

class _RadioPageState extends ConsumerState<RadioPage> {
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    // 清掉搜索词后回到标签浏览。
    _search.addListener(() {
      if (!_search.text.trim().isNotEmpty) {
        final catalog = ref.read(radioCatalogProvider);
        if (catalog.query != null) {
          ref.read(radioCatalogProvider.notifier).clear();
        }
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _play(RadioStation station) async {
    // 直播流没有队列可言：点一台电台就是把播放列表换成它。
    await ref.read(depsProvider).player.setTracks([station.toTrack()]);
  }

  Future<void> _toggleFavorite(RadioStation station) async {
    final deps = ref.read(depsProvider);
    final removed = await toggleFavorite(deps, station, now: DateTime.now());
    // 取消收藏是可以撤销的：告诉用户做了什么，并给一个撤销的动作。
    if (removed == null || !mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已取消收藏「${station.name}」'),
          action: SnackBarAction(
            label: '撤销',
            onPressed: () => favorite(deps, station, now: DateTime.now()),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final favorites =
        ref.watch(favoriteStationsProvider).value ?? const <RadioStation>[];
    final catalog = ref.watch(radioCatalogProvider);
    final snapshot =
        ref.watch(playerSnapshotProvider).value ?? PlayerSnapshot.empty;
    final savedUuids = {for (final station in favorites) station.uuid};

    return Scaffold(
      // 页首是玻璃：正文延伸到页首下方，列表从玻璃下方滚过。
      extendBodyBehindAppBar: true,
      appBar: MuseGlassAppBar(title: const Text('电台')),
      body: Padding(
        // 玻璃页首下方留出滚动起点。
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight,
        ),
        child: ListView(
          children: [
            if (favorites.isEmpty)
              const _Hint(text: '还没有收藏的电台。浏览下面的标签或搜一个名字，找到后点右边的星标收藏。')
            else
              CardShelf(
                title: '我的电台',
                height: 176,
                children: [
                  for (final station in favorites)
                    ShelfCard(
                      cover: _StationCover(station: station),
                      title: station.name,
                      subtitle: station.tags.isEmpty
                          ? null
                          : station.tags.first,
                      onTap: () => _play(station),
                      onLongPress: () => _toggleFavorite(station),
                    ),
                ],
              ),
            const _SectionTitle('搜索'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                onSubmitted: (value) =>
                    ref.read(radioCatalogProvider.notifier).search(value),
                decoration: InputDecoration(
                  // 标签始终在，占位只放补充提示。
                  labelText: '搜索电台',
                  hintText: '输入电台名字',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: ListenableBuilder(
                    listenable: _search,
                    builder: (context, child) {
                      if (_search.text.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return TapIcon(
                        icon: Icons.clear,
                        label: '清除搜索词',
                        onPressed: _search.clear,
                      );
                    },
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            _SectionTitle(catalog.query == null ? '按标签浏览' : '搜索结果'),
            if (catalog.query == null) ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    for (final tag in kRadioTags)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(tag),
                          // 这些是目录的检索词，按原文显示。
                          tooltip: '看 $tag 标签下的电台',
                          selected: tag == catalog.selectedTag,
                          onSelected: (_) => ref
                              .read(radioCatalogProvider.notifier)
                              .browseTag(tag),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            _CatalogResults(
              catalog: catalog,
              snapshot: snapshot,
              savedUuids: savedUuids,
              onPlay: _play,
              onPause: () => ref.read(depsProvider).player.pause(),
              onToggleFavorite: _toggleFavorite,
            ),
          ],
        ),
      ),
    );
  }

  static bool _isPlaying(PlayerSnapshot snapshot, RadioStation station) {
    final current = snapshot.current;
    return current != null &&
        current.id.kind == SourceKind.radio &&
        current.id.value == station.uuid;
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(
        text,
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(color: secondary, letterSpacing: 0.3),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.6),
      ),
    );
  }
}

/// 目录的结果：还没请求、加载中、出错、没有结果、列表，五种状态。
class _CatalogResults extends StatelessWidget {
  const _CatalogResults({
    required this.catalog,
    required this.snapshot,
    required this.savedUuids,
    required this.onPlay,
    required this.onPause,
    required this.onToggleFavorite,
  });

  final RadioCatalogState catalog;
  final PlayerSnapshot snapshot;
  final Set<String> savedUuids;
  final Future<void> Function(RadioStation) onPlay;
  final VoidCallback onPause;
  final Future<void> Function(RadioStation) onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final stations = catalog.stations;
    if (stations == null) {
      return const _Hint(text: '点一个标签，或者搜一个名字。');
    }
    return stations.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      ),
      // 错误出现在用户刚才操作的地方，并且能被读屏播报。
      error: (error, stackTrace) => Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  error is RadioBrowserException ? error.message : '电台目录暂时连不上',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              TextButton(
                onPressed: () => onRetry(context),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      ),
      data: (list) {
        if (list.isEmpty) {
          final query = catalog.query;
          return _Hint(
            text: query == null ? '这个标签下现在没有电台。' : '没有找到名字里有「$query」的电台。',
          );
        }
        return Column(
          children: [
            for (final station in list)
              _StationTile(
                station: station,
                playing: _RadioPageState._isPlaying(snapshot, station),
                sounding:
                    _RadioPageState._isPlaying(snapshot, station) &&
                    snapshot.playing &&
                    !snapshot.isStoppedAtEnd,
                favorited: savedUuids.contains(station.uuid),
                onPlay: () => onPlay(station),
                onPause: onPause,
                onToggleFavorite: () => onToggleFavorite(station),
              ),
          ],
        );
      },
    );
  }

  void onRetry(BuildContext context) {
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(radioCatalogProvider.notifier).retry();
  }
}

class _StationTile extends StatelessWidget {
  const _StationTile({
    required this.station,
    required this.playing,
    required this.sounding,
    required this.favorited,
    required this.onPlay,
    required this.onPause,
    required this.onToggleFavorite,
  });

  final RadioStation station;

  /// 是当前曲目：决定高亮与「正在播放」标记。
  final bool playing;

  /// 现在正在出声：决定按钮是暂停还是播放。
  final bool sounding;
  final bool favorited;
  final VoidCallback onPlay;
  final VoidCallback onPause;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final details = [
      if (station.bitrate != null) '${station.bitrate} kbps',
      if (station.codec != null && station.codec!.isNotEmpty) station.codec!,
      if (station.countryCode != null && station.countryCode!.isNotEmpty)
        station.countryCode!,
    ].join(' · ');
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: StationIcon(station: station),
      title: Text(
        station.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: playing
            ? textTheme.bodyLarge?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w600,
              )
            : null,
      ),
      subtitle: Text(
        [station.subtitle, if (details.isNotEmpty) details].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (playing)
            Icon(
              Icons.graphic_eq,
              color: scheme.primary,
              semanticLabel: '正在播放',
            ),
          // 按钮上的字和它做的事必须一致：正在出声就是暂停，暂停了就是播放。
          TapIcon(
            icon: sounding ? Icons.pause_rounded : Icons.play_arrow_rounded,
            label: sounding ? '暂停' : '播放${station.name}',
            onPressed: sounding ? onPause : onPlay,
          ),
          TapIcon(
            icon: favorited ? Icons.star_rounded : Icons.star_border_rounded,
            label: favorited ? '取消收藏「${station.name}」' : '收藏「${station.name}」',
            active: favorited,
            onPressed: onToggleFavorite,
          ),
        ],
      ),
      onTap: onPlay,
    );
  }
}

/// 电台的小图标：有图标地址就用，没有或加载失败就给一张按标识稳定取色的占位。
class StationIcon extends StatelessWidget {
  const StationIcon({super.key, required this.station, this.size = 44});

  final RadioStation station;
  final double size;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(6);
    final favicon = station.favicon;
    if (favicon == null) {
      return Semantics(
        label: station.name,
        image: true,
        child: _placeholder(context, radius),
      );
    }
    return Semantics(
      label: '${station.name} 的图标',
      image: true,
      child: ClipRRect(
        borderRadius: radius,
        child: Image.network(
          favicon.toString(),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) =>
              _placeholder(context, radius),
        ),
      ),
    );
  }

  Widget _placeholder(BuildContext context, BorderRadius radius) {
    final scheme = Theme.of(context).colorScheme;
    final hash = station.uuid.runes.fold<int>(
      0,
      (sum, rune) => (sum + rune) % 997,
    );
    final tint = hash.isEven ? scheme.primary : scheme.onSurface;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Color.alphaBlend(tint.withValues(alpha: 0.16), scheme.surface),
        borderRadius: radius,
      ),
      child: Icon(Icons.radio, size: 20, color: tint.withValues(alpha: 0.85)),
    );
  }
}

/// 电台卡片封面：有 favicon 用它，没有就按 uuid 取色相铺一块色、中间一个电波图标。
class _StationCover extends StatelessWidget {
  const _StationCover({required this.station});

  final RadioStation station;

  @override
  Widget build(BuildContext context) {
    final favicon = station.favicon;
    if (favicon != null) {
      return Image.network(
        favicon.toString(),
        width: 140,
        height: 140,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _block(context),
      );
    }
    return _block(context);
  }

  Widget _block(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // uuid 的哈希取色相，同一台电台每次都是同一个颜色。
    final hue = (station.uuid.hashCode % 360).toDouble();
    final color = HSLColor.fromAHSL(1, hue, 0.45, 0.55).toColor();
    return Container(
      width: 140,
      height: 140,
      color: color,
      alignment: Alignment.center,
      child: Icon(Icons.sensors_rounded, color: scheme.onPrimary, size: 40),
    );
  }
}
