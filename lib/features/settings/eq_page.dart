import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../audio/eq_models.dart';
import '../../audio/switchable_backend.dart';
import '../../widgets/apple_large_title.dart';

/// EQ 与响度页：选预设、调频段、开关响度均衡。
///
/// 预设按听感场景起名（夜听、人声、低音、高音），不按流派。改了频段就变成「自定义」，
/// 下次进来还在。改动下一首生效（引擎在每首歌开始前决定走 A 还是 B）。
class EqPage extends ConsumerStatefulWidget {
  const EqPage({
    super.key,
    this.onPreset,
    this.onLoudness,
    this.initialPreset,
    this.initialLoudness,
  });

  /// 测试里注入：改预设/响度时的回调，避免碰真的播放器。
  final void Function(EqPreset)? onPreset;
  final void Function(bool)? onLoudness;
  final EqPreset? initialPreset;
  final bool? initialLoudness;

  @override
  ConsumerState<EqPage> createState() => _EqPageState();
}

class _EqPageState extends ConsumerState<EqPage> {
  late EqPreset _preset;
  late bool _loudness;

  @override
  void initState() {
    super.initState();
    _preset = widget.initialPreset ?? EqPreset.flat;
    _loudness = widget.initialLoudness ?? false;
  }

  void _apply(EqPreset preset) {
    setState(() => _preset = preset);
    final hook = widget.onPreset;
    if (hook != null) {
      hook(preset);
    } else {
      _backend()?.setEq(preset);
    }
  }

  void _setLoudness(bool on) {
    setState(() => _loudness = on);
    final hook = widget.onLoudness;
    if (hook != null) {
      hook(on);
    } else {
      _backend()?.setLoudness(on);
    }
  }

  SwitchableBackend? _backend() {
    final backend = ref.read(depsProvider).player.backend;
    return backend is SwitchableBackend ? backend : null;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final isCustom = EqPreset.byId(_preset.id) == null;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          const AppleLargeTitle('均衡器与响度'),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 150),
            sliver: SliverList(
              listDelegate: SliverChildListDelegate([
                Text('预设', style: textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in EqPreset.builtIn)
                      FilterChip(
                        label: Text(preset.name),
                        selected: !isCustom && _preset.id == preset.id,
                        onSelected: (_) => _apply(preset),
                      ),
                    if (isCustom)
                      FilterChip(
                        label: const Text('自定义'),
                        selected: true,
                        onSelected: (_) {},
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                Text('频段', style: textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  '改了任何一个频段就变成自定义；改动从下一首歌开始生效。',
                  style: textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < _preset.bands.length; i++)
                  _BandRow(
                    band: _preset.bands[i],
                    onChanged: _preset.id == 'flat'
                        ? null
                        : (gain) => _apply(_preset.withGain(i, gain)),
                  ),
                const SizedBox(height: 24),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('响度均衡'),
                  subtitle: const Text('把每首歌拉到同一响度，换歌时不用调音量。需要歌曲带响度数据。'),
                  value: _loudness,
                  onChanged: _setLoudness,
                ),
                const SizedBox(height: 8),
                Text(
                  '这些效果只在 iPhone 上、播本地文件时生效；其它情况走原来的引擎。',
                  style: textTheme.bodySmall?.copyWith(color: scheme.outline),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  static String _label(double hz) {
    if (hz >= 1000) return '${(hz / 1000).round()}k';
    return hz.round().toString();
  }
}

/// 一个频段：频率标签 + 滑块 + 当前 dB。
class _BandRow extends StatelessWidget {
  const _BandRow({required this.band, required this.onChanged});

  final EqBand band;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        SizedBox(
          width: 44,
          child: Text(
            _label(band.frequency),
            style: textTheme.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Slider(
            value: band.gainDb,
            min: EqPreset.minGain,
            max: EqPreset.maxGain,
            divisions: 24,
            label: '${band.gainDb.toStringAsFixed(1)} dB',
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 52,
          child: Text(
            '${band.gainDb > 0 ? '+' : ''}${band.gainDb.toStringAsFixed(1)}',
            textAlign: TextAlign.end,
            style: textTheme.bodySmall?.copyWith(
              color: onChanged == null ? scheme.outline : null,
            ),
          ),
        ),
      ],
    );
  }
}
