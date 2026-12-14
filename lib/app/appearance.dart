import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 一套调色板：背景定了，其余从这里派生。
///
/// 只让用户选背景色，表面、文字、强调色都从这里算——保证文字永远读得清，
/// 也避免用户配出一套自己都看不下去的组合。强调色不派生，沿用琥珀。
/// 派生时按 WCAG 算对比度，文字对背景不到 4.5 就往反方向拉，拉不到就当这套不成立。
class MusePalette {
  const MusePalette({
    required this.background,
    required this.surface,
    required this.text,
    required this.secondaryText,
    required this.accent,
    required this.onAccent,
    required this.error,
  });

  /// 默认的暖白一套。
  static const light = MusePalette(
    background: Color(0xFFFFFAF2),
    surface: Color(0xFFFFFFFF),
    text: Color(0xFF1C1712),
    secondaryText: Color(0xFF6B6257),
    accent: Color(0xFF9A5B00),
    onAccent: Color(0xFFFFFFFF),
    error: Color(0xFFBA1A1A),
  );

  /// 默认的近黑一套。
  static const dark = MusePalette(
    background: Color(0xFF12100D),
    surface: Color(0xFF1A1714),
    text: Color(0xFFEDE7DC),
    secondaryText: Color(0xFFA89F91),
    accent: Color(0xFFF2A33A),
    onAccent: Color(0xFF1C1409),
    error: Color(0xFFFFB4AB),
  );

  /// 按背景色派生一套。返回 null 表示这个背景配不出达标的文字色，调用方该回默认并说明。
  static MusePalette? fromBackground(Color background, {required bool dark}) {
    final bg = _Hsl.fromColor(background);
    // 背景太亮或太暗到极端，文字色没有拉的空间。
    if (bg.l < 0.04 || bg.l > 0.97) return null;
    final textL = dark
        ? math.min(0.95, bg.l + 0.78)
        : math.max(0.05, bg.l - 0.78);
    var text = _Hsl(bg.h, bg.s * 0.3, textL).toColor();
    // 对比度不够就把文字往反方向拉，一次拉 0.04，最多拉 6 次。
    var tries = 0;
    while (contrast(text, background) < 4.5 && tries < 6) {
      final next = dark
          ? textL + 0.04 * (tries + 1)
          : textL - 0.04 * (tries + 1);
      if (next < 0.02 || next > 0.98) break;
      text = _Hsl(bg.h, bg.s * 0.3, next).toColor();
      tries++;
    }
    if (contrast(text, background) < 4.5) return null;
    final surface = _Hsl(
      bg.h,
      bg.s,
      dark ? math.min(0.98, bg.l + 0.04) : math.max(0.02, bg.l - 0.04),
    ).toColor();
    final secondary = text.withValues(alpha: 0.62);
    return MusePalette(
      background: background,
      surface: surface,
      text: text,
      secondaryText: secondary,
      accent: dark ? darkAccent : lightAccent,
      onAccent: dark ? darkOnAccent : lightOnAccent,
      error: dark ? MusePalette.dark.error : MusePalette.light.error,
    );
  }

  static const lightAccent = Color(0xFF9A5B00);
  static const darkAccent = Color(0xFFF2A33A);
  static const lightOnAccent = Color(0xFFFFFFFF);
  static const darkOnAccent = Color(0xFF1C1409);

  final Color background;
  final Color surface;
  final Color text;
  final Color secondaryText;
  final Color accent;
  final Color onAccent;
  final Color error;

  /// 苹果的分隔线：label 的固定透明度（浅色 29%、深色 36%），不是从文字色派生的。
  Color get separator => text.withValues(alpha: isDark ? 0.36 : 0.29);

  /// 第三级文字：占位符、禁用态。label 的 30%（浅）/ 60%（深）。
  Color get tertiaryLabel => text.withValues(alpha: isDark ? 0.60 : 0.30);

  /// 分组列表的页底：比 surface 再退一档，卡片才浮得起来。
  Color get groupedBackground =>
      isDark ? const Color(0xFF000000) : const Color(0xFFF2F2F7);

  /// 分组列表的卡片：iOS 的 secondarySystemGroupedBackground。
  Color get groupedSurface =>
      isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);

  bool get isDark => background.computeLuminance() < 0.5;

  ColorScheme toScheme(Brightness brightness) => ColorScheme(
    brightness: brightness,
    primary: accent,
    onPrimary: onAccent,
    secondary: accent,
    onSecondary: onAccent,
    error: error,
    onError: brightness == Brightness.dark
        ? const Color(0xFF690005)
        : const Color(0xFFFFFFFF),
    surface: surface,
    onSurface: text,
    onSurfaceVariant: secondaryText,
    outlineVariant: separator,
    surfaceContainerHighest: groupedSurface,
    surfaceContainerLowest: groupedBackground,
  );

  /// WCAG 相对亮度差。
  static double contrast(Color a, Color b) {
    final la = _relativeLuminance(a);
    final lb = _relativeLuminance(b);
    final hi = math.max(la, lb);
    final lo = math.min(la, lb);
    return (hi + 0.05) / (lo + 0.05);
  }

  static double _relativeLuminance(Color c) {
    double lin(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
  }
}

/// 小的 HSL 包装，派生时用。
class _Hsl {
  const _Hsl(this.h, this.s, this.l);

  factory _Hsl.fromColor(Color c) {
    final hsl = HSLColor.fromColor(c);
    return _Hsl(hsl.hue, hsl.saturation, hsl.lightness);
  }

  final double h;
  final double s;
  final double l;

  Color toColor() =>
      HSLColor.fromAHSL(1, h, s.clamp(0.0, 1.0), l.clamp(0.0, 1.0)).toColor();
}

/// 外观设置：深浅色各自的背景、字体、跟随系统还是固定。
class AppearanceSettings {
  const AppearanceSettings({
    this.lightBackground,
    this.darkBackground,
    this.fontFamily,
    this.fontPath,
    this.themeMode = ThemeMode.system,
    this.eq,
    this.loudness = false,
  });

  /// EQ 预设，序列化成「id」或「id:g1,g2,…」（自定义时带增益）；null 是关闭。
  final String? eq;

  /// 响度均衡。
  final bool loudness;

  /// 读出来；没存过就是默认。
  static Future<AppearanceSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final light = prefs.getInt('appearance.lightBackground');
    final dark = prefs.getInt('appearance.darkBackground');
    final family = prefs.getString('appearance.fontFamily');
    final path = prefs.getString('appearance.fontPath');
    final modeIndex = prefs.getInt('appearance.themeMode') ?? 0;
    final eq = prefs.getString('audio.eq');
    final loudness = prefs.getBool('audio.loudness') ?? false;
    return AppearanceSettings(
      eq: (eq == null || eq.isEmpty) ? null : eq,
      loudness: loudness,
      lightBackground: light == null ? null : Color(light),
      darkBackground: dark == null ? null : Color(dark),
      fontFamily: (family == null || family.isEmpty) ? null : family,
      fontPath: (path == null || path.isEmpty) ? null : path,
      themeMode:
          ThemeMode.values[modeIndex.clamp(0, ThemeMode.values.length - 1)],
    );
  }

  /// 浅色这套调色板：自定义了背景就派生，派生不出来或没自定义就用默认。
  MusePalette get lightPalette => lightBackground == null
      ? MusePalette.light
      : (MusePalette.fromBackground(lightBackground!, dark: false) ??
            MusePalette.light);

  /// 深色这套。
  MusePalette get darkPalette => darkBackground == null
      ? MusePalette.dark
      : (MusePalette.fromBackground(darkBackground!, dark: true) ??
            MusePalette.dark);

  /// 自定义背景在当前模式下是否真的生效了（派生失败时不算）。
  bool get lightBackgroundEffective =>
      lightBackground != null &&
      MusePalette.fromBackground(lightBackground!, dark: false) != null;
  bool get darkBackgroundEffective =>
      darkBackground != null &&
      MusePalette.fromBackground(darkBackground!, dark: true) != null;

  final Color? lightBackground;
  final Color? darkBackground;
  final String? fontFamily;
  final String? fontPath;
  final ThemeMode themeMode;

  AppearanceSettings copyWith({
    Color? lightBackground,
    bool clearLight = false,
    Color? darkBackground,
    bool clearDark = false,
    String? fontFamily,
    String? fontPath,
    ThemeMode? themeMode,
    String? eq,
    bool? loudness,
  }) => AppearanceSettings(
    eq: eq ?? this.eq,
    loudness: loudness ?? this.loudness,
    lightBackground: clearLight
        ? null
        : (lightBackground ?? this.lightBackground),
    darkBackground: clearDark ? null : (darkBackground ?? this.darkBackground),
    fontFamily: fontFamily ?? this.fontFamily,
    fontPath: fontPath ?? this.fontPath,
    themeMode: themeMode ?? this.themeMode,
  );

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      'appearance.lightBackground',
      lightBackground?.toARGB32() ?? 0,
    );
    await prefs.setInt(
      'appearance.darkBackground',
      darkBackground?.toARGB32() ?? 0,
    );
    await prefs.setString('appearance.fontFamily', fontFamily ?? '');
    await prefs.setString('appearance.fontPath', fontPath ?? '');
    await prefs.setInt('appearance.themeMode', themeMode.index);
    await prefs.setString('audio.eq', eq ?? '');
    await prefs.setBool('audio.loudness', loudness);
  }
}

/// 外观设置的读写与通知；应用启动时读一次，改了就写盘并重建。
class AppearanceController extends AsyncNotifier<AppearanceSettings> {
  @override
  Future<AppearanceSettings> build() => AppearanceSettings.load();

  Future<void> setLightBackground(Color? color) async {
    final next = state.requireValue.copyWith(
      lightBackground: color,
      clearLight: color == null,
    );
    state = AsyncValue.data(next);
    await next.save();
  }

  Future<void> setDarkBackground(Color? color) async {
    final next = state.requireValue.copyWith(
      darkBackground: color,
      clearDark: color == null,
    );
    state = AsyncValue.data(next);
    await next.save();
  }

  Future<void> setFont(String? family, String? path) async {
    final next = state.requireValue.copyWith(
      fontFamily: family,
      fontPath: path,
    );
    state = AsyncValue.data(next);
    await next.save();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    final next = state.requireValue.copyWith(themeMode: mode);
    state = AsyncValue.data(next);
    await next.save();
  }

  Future<void> setEq(String? eq) async {
    final next = state.requireValue.copyWith(eq: eq);
    state = AsyncValue.data(next);
    await next.save();
  }

  Future<void> setLoudness(bool on) async {
    final next = state.requireValue.copyWith(loudness: on);
    state = AsyncValue.data(next);
    await next.save();
  }

  /// 全部恢复默认。
  Future<void> reset() async {
    const next = AppearanceSettings();
    state = const AsyncValue.data(next);
    await next.save();
  }
}

final appearanceProvider =
    AsyncNotifierProvider<AppearanceController, AppearanceSettings>(
      AppearanceController.new,
    );

extension AppearanceImport on AppearanceController {
  /// 从文件选一个 .ttf/.otf，复制进应用目录，设为当前字体。
  /// 返回错误文案；成功返回 null。
  Future<String?> importFont() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['ttf', 'otf'],
    );
    final path = file?.path;
    if (file == null || path == null) return null;
    final size = await File(path).length();
    if (size > 20 * 1024 * 1024) return '字体文件超过 20 MB';
    final dir = await getApplicationDocumentsDirectory();
    final fontsDir = Directory('${dir.path}/Fonts');
    await fontsDir.create(recursive: true);
    final family = _familyFromName(file.name);
    final ext = path.contains('.')
        ? path.substring(path.lastIndexOf('.') + 1)
        : 'ttf';
    final dest = File('${fontsDir.path}/${family}_$size.$ext');
    await File(path).copy(dest.path);
    await setFont(family, dest.path);
    return null;
  }

  static String _familyFromName(String name) {
    final base = name.contains('.')
        ? name.substring(0, name.lastIndexOf('.'))
        : name;
    final cleaned = base.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return cleaned.isEmpty ? 'Imported' : cleaned;
  }
}
