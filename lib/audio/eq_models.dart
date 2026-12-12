import 'dart:math' as math;

/// 一个 EQ 频段：中心频率、增益（dB）、Q 值。
///
/// 频率用 [EqualLoudness] 曲线上常的十个中心点：31、62、125、250、500、1k、2k、4k、8k、16k。
/// 增益限制在 ±12 dB：再大就会削波，且人耳也分辨不出更细的档位。
class EqBand {
  const EqBand({required this.frequency, required this.gainDb, this.q = 1.0})
    : assert(gainDb >= EqPreset.minGain && gainDb <= EqPreset.maxGain);

  /// 中心频率，赫兹。
  final double frequency;

  /// 增益，dB。
  final double gainDb;

  /// Q 值：越大越窄。1.0 约为一个八度。
  final double q;

  EqBand copyWith({double? gainDb, double? q}) => EqBand(
    frequency: frequency,
    gainDb: gainDb ?? this.gainDb,
    q: q ?? this.q,
  );
}

/// 一组 EQ 设置：十个频段，一个总开关。
///
/// 内置预设按听感场景起名，不按流派：用户想的是「夜听」而不是「爵士」。
/// [flat] 是关闭 EQ 时的状态，所有增益为 0。
class EqPreset {
  const EqPreset({required this.id, required this.name, required this.bands});

  /// 十个中心频率；顺序固定，与 [bands] 一一对应。
  static const frequencies = <double>[
    31,
    62,
    125,
    250,
    500,
    1000,
    2000,
    4000,
    8000,
    16000,
  ];

  static const minGain = -12.0;
  static const maxGain = 12.0;

  /// 关闭 EQ。
  static const flat = EqPreset(id: 'flat', name: '关闭', bands: _allZero);

  /// 内置预设。
  static const builtIn = <EqPreset>[
    flat,
    EqPreset(
      id: 'night',
      name: '夜听',
      bands: [
        EqBand(frequency: 31, gainDb: 2),
        EqBand(frequency: 62, gainDb: 1.5),
        EqBand(frequency: 125, gainDb: 1),
        EqBand(frequency: 250, gainDb: 0),
        EqBand(frequency: 500, gainDb: 0),
        EqBand(frequency: 1000, gainDb: 0),
        EqBand(frequency: 2000, gainDb: 1),
        EqBand(frequency: 4000, gainDb: 2),
        EqBand(frequency: 8000, gainDb: 1.5),
        EqBand(frequency: 16000, gainDb: 1),
      ],
    ),
    EqPreset(
      id: 'vocal',
      name: '人声',
      bands: [
        EqBand(frequency: 31, gainDb: -1),
        EqBand(frequency: 62, gainDb: -1),
        EqBand(frequency: 125, gainDb: 0),
        EqBand(frequency: 250, gainDb: 1.5),
        EqBand(frequency: 500, gainDb: 2.5),
        EqBand(frequency: 1000, gainDb: 3),
        EqBand(frequency: 2000, gainDb: 2.5),
        EqBand(frequency: 4000, gainDb: 1.5),
        EqBand(frequency: 8000, gainDb: 0),
        EqBand(frequency: 16000, gainDb: -1),
      ],
    ),
    EqPreset(
      id: 'bass',
      name: '低音',
      bands: [
        EqBand(frequency: 31, gainDb: 5),
        EqBand(frequency: 62, gainDb: 4),
        EqBand(frequency: 125, gainDb: 2.5),
        EqBand(frequency: 250, gainDb: 1),
        EqBand(frequency: 500, gainDb: 0),
        EqBand(frequency: 1000, gainDb: 0),
        EqBand(frequency: 2000, gainDb: 0),
        EqBand(frequency: 4000, gainDb: 0),
        EqBand(frequency: 8000, gainDb: 0),
        EqBand(frequency: 16000, gainDb: 0),
      ],
    ),
    EqPreset(
      id: 'treble',
      name: '高音',
      bands: [
        EqBand(frequency: 31, gainDb: 0),
        EqBand(frequency: 62, gainDb: 0),
        EqBand(frequency: 125, gainDb: 0),
        EqBand(frequency: 250, gainDb: 0),
        EqBand(frequency: 500, gainDb: 0),
        EqBand(frequency: 1000, gainDb: 0),
        EqBand(frequency: 2000, gainDb: 1),
        EqBand(frequency: 4000, gainDb: 2.5),
        EqBand(frequency: 8000, gainDb: 4),
        EqBand(frequency: 16000, gainDb: 5),
      ],
    ),
  ];

  final String id;

  /// 显示名；自定义预设由用户起。
  final String name;

  /// 十个频段，顺序与 [frequencies] 一致。
  final List<EqBand> bands;

  bool get isFlat => bands.every((b) => b.gainDb == 0);

  /// 改一个频段的增益，返回新预设（自定义时用）。
  EqPreset withGain(int index, double gainDb) {
    final clamped = gainDb.clamp(minGain, maxGain);
    return EqPreset(
      id: id,
      name: name,
      bands: [
        for (var i = 0; i < bands.length; i++)
          i == index ? bands[i].copyWith(gainDb: clamped) : bands[i],
      ],
    );
  }

  static EqPreset? byId(String id) {
    for (final preset in builtIn) {
      if (preset.id == id) return preset;
    }
    return null;
  }

  static const _allZero = [
    EqBand(frequency: 31, gainDb: 0),
    EqBand(frequency: 62, gainDb: 0),
    EqBand(frequency: 125, gainDb: 0),
    EqBand(frequency: 250, gainDb: 0),
    EqBand(frequency: 500, gainDb: 0),
    EqBand(frequency: 1000, gainDb: 0),
    EqBand(frequency: 2000, gainDb: 0),
    EqBand(frequency: 4000, gainDb: 0),
    EqBand(frequency: 8000, gainDb: 0),
    EqBand(frequency: 16000, gainDb: 0),
  ];
}

/// 响度均衡：把每首歌的响度拉到同一目标，换歌时不用调音量。
///
/// 目标 −14 LUFS 是流媒体的常用值（Spotify、YouTube 都在这附近）。
/// 没有响度数据的歌不动：乱猜一个增益比不处理更糟。
class LoudnessNormalizer {
  const LoudnessNormalizer({this.targetLufs = -14, this.maxGainDb = 8});

  /// 目标响度，LUFS。
  final double targetLufs;

  /// 最大提升，dB：再大就把底噪也提起来了。
  final double maxGainDb;

  /// 这首歌需要的增益，dB。没有数据时为 0。
  ///
  /// 只有衰减没有提升的引擎（引擎 A）传 [allowBoost] 为 false：需要提升的歌就不动。
  double gainFor({
    double? trackLufs,
    double? trackPeak,
    bool allowBoost = true,
  }) {
    if (trackLufs == null) return 0;
    var gain = targetLufs - trackLufs;
    if (!allowBoost && gain > 0) return 0;
    gain = gain.clamp(-EqPreset.maxGain, maxGainDb);
    // true-peak 不超过 −1 dBTP：有峰值数据时按峰值再压一道。
    if (trackPeak != null && gain + trackPeak > -1) {
      gain = -1 - trackPeak;
    }
    return gain.isFinite ? gain : 0;
  }
}

/// 频谱：把 FFT 的线性功率分成对数间隔的条，供可视化用。
///
/// [bands] 是条数（通常 32 或 64），[sampleRate] 是采样率，[fftSize] 是 FFT 点数。
class SpectrumBands {
  const SpectrumBands({this.bands = 32, this.lowHz = 30, this.highHz = 16000});

  final int bands;

  /// 可视化覆盖的频率范围；低于 30 Hz 看不见也听不清，高于 16 kHz 多数人听不到。
  final double lowHz;
  final double highHz;

  /// 把 [magnitudes]（FFT 各 bin 的功率）聚合成 [bands] 个值，每个 0 到 1。
  ///
  /// 频率按对数分：人耳听 100→200 Hz 和 1k→2k Hz 是一样的距离，条才均匀。
  List<double> bin(List<double> magnitudes, {required int sampleRate}) {
    final nyquist = sampleRate / 2;
    final hzPerBin = nyquist / magnitudes.length;
    final out = List<double>.filled(bands, 0);
    final ratio = math.pow(highHz / lowHz, 1 / bands);
    var low = lowHz;
    for (var i = 0; i < bands; i++) {
      final high = low * ratio;
      final from = (low / hzPerBin).floor().clamp(0, magnitudes.length - 1);
      final to = (high / hzPerBin).ceil().clamp(from + 1, magnitudes.length);
      var peak = 0.0;
      for (var k = from; k < to; k++) {
        if (magnitudes[k] > peak) peak = magnitudes[k];
      }
      // 功率转 dB 再压到 0–1：−60 dB 以下当 0，0 dB 当 1。
      final db = peak > 0 ? 20 * math.log(peak) / math.ln10 : -60;
      out[i] = ((db + 60) / 60).clamp(0.0, 1.0);
      low = high;
    }
    return out;
  }
}
