import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/audio/eq_models.dart';

void main() {
  group('EqPreset', () {
    test('内置预设都有十个频段，频率与固定表一致', () {
      for (final preset in EqPreset.builtIn) {
        expect(preset.bands, hasLength(10), reason: preset.name);
        for (var i = 0; i < 10; i++) {
          expect(preset.bands[i].frequency, EqPreset.frequencies[i]);
        }
      }
    });

    test('关闭时所有增益为 0', () {
      expect(EqPreset.flat.isFlat, isTrue);
      expect(EqPreset.flat.bands.every((b) => b.gainDb == 0), isTrue);
    });

    test('按 id 找预设', () {
      expect(EqPreset.byId('night')?.name, '夜听');
      expect(EqPreset.byId('nope'), isNull);
    });

    test('改一个频段的增益，其它不动', () {
      final tuned = EqPreset.byId('night')!.withGain(6, 5.5);
      expect(tuned.bands[6].gainDb, 5.5);
      expect(tuned.bands[0].gainDb, 2);
      expect(tuned.name, '夜听');
    });

    test('增益超出范围时夹到边界', () {
      final tuned = EqPreset.flat.withGain(0, 30);
      expect(tuned.bands[0].gainDb, EqPreset.maxGain);
      final low = EqPreset.flat.withGain(0, -30);
      expect(low.bands[0].gainDb, EqPreset.minGain);
    });
  });

  group('LoudnessNormalizer', () {
    const normalizer = LoudnessNormalizer();

    test('比目标响的歌衰减到目标', () {
      expect(normalizer.gainFor(trackLufs: -8), -6);
    });

    test('比目标轻的歌提升，但不超过上限', () {
      expect(normalizer.gainFor(trackLufs: -18), 4);
      expect(normalizer.gainFor(trackLufs: -30), normalizer.maxGainDb);
    });

    test('没有响度数据时不动', () {
      expect(normalizer.gainFor(), 0);
    });

    test('只衰减的引擎不提升', () {
      expect(normalizer.gainFor(trackLufs: -18, allowBoost: false), 0);
      expect(normalizer.gainFor(trackLufs: -8, allowBoost: false), -6);
    });

    test('有峰值数据时保证 true-peak 不超过 −1 dBTP', () {
      // 响度 −18（想提 4 dB），峰值已经 −3：只能提到 −1，也就是提 2 dB。
      expect(normalizer.gainFor(trackLufs: -18, trackPeak: -3), 2);
    });
  });

  group('SpectrumBands', () {
    const spectrum = SpectrumBands(bands: 8);

    test('输出条数与设置一致，每个值在 0 到 1 之间', () {
      final mags = List<double>.filled(1024, 0.5);
      final out = spectrum.bin(mags, sampleRate: 44100);
      expect(out, hasLength(8));
      expect(out.every((v) => v >= 0 && v <= 1), isTrue);
    });

    test('全零输入全是零', () {
      final out = spectrum.bin(List<double>.filled(1024, 0), sampleRate: 44100);
      expect(out.every((v) => v == 0), isTrue);
    });

    test('满幅输入接近 1', () {
      final out = spectrum.bin(List<double>.filled(1024, 1), sampleRate: 44100);
      expect(out.every((v) => v > 0.9), isTrue);
    });

    test('只在高频有能量时，高条亮、低条不亮', () {
      final mags = List<double>.filled(1024, 0);
      // bin 宽 = nyquist / 点数 = 22050 / 1024 ≈ 21.5 Hz；12 kHz 约在 bin 557。
      for (var i = 550; i < 565; i++) {
        mags[i] = 1;
      }
      final out = spectrum.bin(mags, sampleRate: 44100);
      expect(out.last, greaterThan(0.5));
      expect(out.first, 0);
    });
  });
}
