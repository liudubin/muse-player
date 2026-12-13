import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muse_player/app/appearance.dart';

void main() {
  group('MusePalette.fromBackground', () {
    test('浅背景派生深字，对比度过 4.5', () {
      final p = MusePalette.fromBackground(
        const Color(0xFFE8F0E8),
        dark: false,
      );
      expect(p, isNotNull);
      expect(
        MusePalette.contrast(p!.text, p.background),
        greaterThanOrEqualTo(4.5),
      );
      expect(p.accent, MusePalette.lightAccent);
    });

    test('深背景派生浅字', () {
      final p = MusePalette.fromBackground(const Color(0xFF1A2030), dark: true);
      expect(p, isNotNull);
      expect(
        MusePalette.contrast(p!.text, p.background),
        greaterThanOrEqualTo(4.5),
      );
      expect(p.accent, MusePalette.darkAccent);
    });

    test('纯黑纯白配不出来，返回 null', () {
      expect(MusePalette.fromBackground(Colors.black, dark: true), isNull);
      expect(MusePalette.fromBackground(Colors.white, dark: false), isNull);
    });

    test('中等灰能拉到达标', () {
      final p = MusePalette.fromBackground(
        const Color(0xFF808080),
        dark: false,
      );
      expect(p, isNotNull);
      expect(
        MusePalette.contrast(p!.text, p.background),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('内置两套的对比度都达标', () {
      expect(
        MusePalette.contrast(
          MusePalette.light.text,
          MusePalette.light.background,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        MusePalette.contrast(
          MusePalette.dark.text,
          MusePalette.dark.background,
        ),
        greaterThanOrEqualTo(4.5),
      );
    });
  });

  group('AppearanceSettings', () {
    test('没自定义时用默认调色板', () {
      const s = AppearanceSettings();
      expect(s.lightPalette.background, MusePalette.light.background);
      expect(s.darkPalette.background, MusePalette.dark.background);
      expect(s.lightBackgroundEffective, isFalse);
    });

    test('自定义了且能派生，才算生效', () {
      const s = AppearanceSettings(lightBackground: Color(0xFFE8F0E8));
      expect(s.lightBackgroundEffective, isTrue);
      expect(s.lightPalette.background, const Color(0xFFE8F0E8));
    });

    test('自定义了但派生不出，回默认且不生效', () {
      const s = AppearanceSettings(lightBackground: Colors.white);
      expect(s.lightBackgroundEffective, isFalse);
      expect(s.lightPalette.background, MusePalette.light.background);
    });

    test('copyWith 清空背景', () {
      const s = AppearanceSettings(lightBackground: Color(0xFFE8F0E8));
      final cleared = s.copyWith(clearLight: true);
      expect(cleared.lightBackground, isNull);
      expect(cleared.themeMode, s.themeMode);
    });
  });

  group('toScheme', () {
    test('浅色方案的 onSurfaceVariant 是次级文字', () {
      final scheme = MusePalette.light.toScheme(Brightness.light);
      expect(scheme.onSurfaceVariant, MusePalette.light.secondaryText);
      expect(scheme.brightness, Brightness.light);
    });
  });
}
