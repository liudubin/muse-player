import 'package:material_ui/material_ui.dart';

/// 配色的每一组搭配都按 WCAG 算过对比度，数值写在旁边。
///
/// 强调色只有一个：深色模式是琥珀（配深字），浅色模式换成深琥珀（配白字）。
/// 琥珀配白字只有 2.08:1，所以浅色模式下不直接用琥珀。
abstract final class MuseColors {
  static const amber = Color(0xFFF2A33A);
  static const onAmber = Color(0xFF1C1409);
  static const deepAmber = Color(0xFF9A5B00);

  static const darkBackground = Color(0xFF12100D);
  static const darkSurface = Color(0xFF1A1714);
  static const darkText = Color(0xFFEDE7DC);
  static const darkSecondaryText = Color(0xFFA89F91);

  static const lightBackground = Color(0xFFFFFAF2);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightText = Color(0xFF1C1712);
  static const lightSecondaryText = Color(0xFF6B6257);
}

/// 字体用平台默认的中文字体栈（iOS 苹方、Android 思源黑体）：
/// 中文可读、跟随系统的动态字体、读屏软件认得，也不用为几万字形增加包体。
/// 只有时间码用等宽数字，免得秒数跳动时整行发抖。
ThemeData museTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final accent = dark ? MuseColors.amber : MuseColors.deepAmber;
  final text = dark ? MuseColors.darkText : MuseColors.lightText;
  final secondaryText = dark
      ? MuseColors.darkSecondaryText
      : MuseColors.lightSecondaryText;
  final surface = dark ? MuseColors.darkSurface : MuseColors.lightSurface;
  final background = dark
      ? MuseColors.darkBackground
      : MuseColors.lightBackground;
  final error = dark ? const Color(0xFFFFB4AB) : const Color(0xFFBA1A1A);

  return ThemeData(
    // 所有 Material 按钮（IconButton、ListTile、TextButton、Switch）的按压反馈统一成
    // 玻璃提亮：涟漪和高亮都取底色再提一档，不是 Material 默认的蓝灰。
    // 按下的时长与 MusePressable / TapIcon 同拍，整套界面的手感一致。
    useMaterial3: true,
    // InkSparkle 只有 Android 有；iOS 上会直接报错。Ripple 全平台一致。
    splashFactory: InkRipple.splashFactory,
    splashColor: HSLColor.fromAHSL(
      1,
      HSLColor.fromColor(background).hue,
      0.2,
      dark ? 0.30 : 0.98,
    ).toColor().withValues(alpha: dark ? 0.10 : 0.45),
    highlightColor: HSLColor.fromAHSL(
      1,
      HSLColor.fromColor(background).hue,
      0.2,
      dark ? 0.26 : 0.96,
    ).toColor().withValues(alpha: dark ? 0.14 : 0.35),
    hoverColor: Colors.transparent,
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: accent,
      onPrimary: dark ? MuseColors.onAmber : const Color(0xFFFFFFFF),
      secondary: accent,
      onSecondary: dark ? MuseColors.onAmber : const Color(0xFFFFFFFF),
      error: error,
      onError: dark ? const Color(0xFF690005) : const Color(0xFFFFFFFF),
      surface: surface,
      onSurface: text,
      onSurfaceVariant: secondaryText,
    ),
    scaffoldBackgroundColor: background,
    textTheme:
        (dark
                ? Typography.material2021().white
                : Typography.material2021().black)
            .apply(bodyColor: text, displayColor: text),
    iconTheme: IconThemeData(color: secondaryText),
    dividerTheme: DividerThemeData(
      color: secondaryText.withValues(alpha: 0.18),
      thickness: 1,
      space: 1,
    ),
    listTileTheme: ListTileThemeData(
      textColor: text,
      iconColor: secondaryText,
      titleTextStyle: TextStyle(fontSize: 16, height: 1.35, color: text),
      subtitleTextStyle: TextStyle(
        fontSize: 13,
        height: 1.4,
        color: secondaryText,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: background,
      indicatorColor: accent.withValues(alpha: 0.16),
      iconTheme: WidgetStateProperty.resolveWith<IconThemeData>((
        Set<WidgetState> states,
      ) {
        return IconThemeData(
          color: states.contains(WidgetState.selected) ? accent : secondaryText,
        );
      }),
      labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>((
        Set<WidgetState> states,
      ) {
        return TextStyle(
          fontSize: 11,
          color: states.contains(WidgetState.selected) ? accent : secondaryText,
        );
      }),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: surface,
      contentTextStyle: TextStyle(color: text),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      modalBackgroundColor: surface,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: accent),
    sliderTheme: SliderThemeData(
      activeTrackColor: accent,
      inactiveTrackColor: secondaryText.withValues(alpha: 0.24),
      thumbColor: accent,
      overlayColor: accent.withValues(alpha: 0.12),
    ),
  );
}

/// 时间码专用：等宽数字，免得秒数变化时宽度抖动。
TextStyle timeCodeStyle(BuildContext context, {bool secondary = true}) {
  final colors = Theme.of(context).colorScheme;
  return TextStyle(
    fontSize: 12,
    fontFeatures: const [FontFeature.tabularFigures()],
    color: secondary
        ? (Theme.of(context).brightness == Brightness.dark
              ? MuseColors.darkSecondaryText
              : MuseColors.lightSecondaryText)
        : colors.onSurface,
  );
}
