import 'package:material_ui/material_ui.dart';

import 'appearance.dart';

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
/// [palette] 为空就用内置的一套；[fontFamily] 为空就用系统默认。
ThemeData museTheme(
  Brightness brightness, {
  MusePalette? palette,
  String? fontFamily,
}) {
  final dark = brightness == Brightness.dark;
  final p = palette ?? (dark ? MusePalette.dark : MusePalette.light);
  final accent = p.accent;
  final text = p.text;
  final secondaryText = p.secondaryText;
  final surface = p.surface;
  final background = p.background;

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
    colorScheme: p.toScheme(brightness),
    scaffoldBackgroundColor: background,
    textTheme: appleTextTheme(text, secondaryText, fontFamily: fontFamily),
    iconTheme: IconThemeData(color: secondaryText),
    dividerTheme: DividerThemeData(
      color: secondaryText.withValues(alpha: 0.18),
      thickness: 1,
      space: 1,
    ),
    listTileTheme: ListTileThemeData(
      textColor: text,
      iconColor: secondaryText,
      titleTextStyle: TextStyle(fontSize: 17, height: 22 / 17, color: text),
      subtitleTextStyle: TextStyle(
        fontSize: 15,
        height: 20 / 15,
        color: secondaryText,
      ),
      minVerticalPadding: 11,
      minLeadingWidth: 24,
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
          height: 13 / 11,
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
    color: secondary ? colors.onSurfaceVariant : colors.onSurface,
  );
}

/// 苹果的 Dynamic Type 阶梯（iOS 默认 Large 尺寸，点数与行高来自 HIG）。
///
/// Flutter 的 Material 阶梯是 Body 14/16、靠 Roboto 的度量；苹果是 Body 17、靠 SF 的度量。
/// 换成这套后列表、标题、说明的节奏和系统 App 对得上——同一个页面里混用苹果的分享面板时
/// 不会一边大一边小。中文落到苹方，英文落到 SF，由系统决定。
///
/// | 样式 | 点 | 行高 | 用在哪 |
/// | Large Title | 34 | 41 | 页面大标题 |
/// | Title 2 | 22 | 28 | 段落标题 |
/// | Title 3 | 20 | 25 | 卡片标题 |
/// | Headline | 17 半粗 | 22 | 列表主文字（强调） |
/// | Body | 17 | 22 | 列表主文字、正文 |
/// | Callout | 16 | 21 | 次级正文 |
/// | Subhead | 15 | 20 | 列表副文字 |
/// | Footnote | 13 | 18 | 说明 |
/// | Caption | 12 | 16 | 时间码、标签 |
/// | Caption 2 | 11 | 13 | 导航栏标签、极小字 |
TextTheme appleTextTheme(Color text, Color secondary, {String? fontFamily}) {
  TextTheme base = Typography.material2021(platform: TargetPlatform.iOS).white;
  if (fontFamily != null) base = base.apply(fontFamily: fontFamily);
  TextStyle s(double size, double leading, FontWeight w, Color c) => TextStyle(
    fontSize: size,
    height: leading / size,
    fontWeight: w,
    color: c,
  );
  return base.copyWith(
    displayLarge: s(34, 41, FontWeight.w400, text),
    displayMedium: s(28, 34, FontWeight.w400, text),
    displaySmall: s(22, 28, FontWeight.w400, text),
    headlineLarge: s(22, 28, FontWeight.w400, text),
    headlineMedium: s(20, 25, FontWeight.w400, text),
    headlineSmall: s(17, 22, FontWeight.w600, text),
    titleLarge: s(22, 28, FontWeight.w400, text),
    titleMedium: s(17, 22, FontWeight.w600, text),
    titleSmall: s(15, 20, FontWeight.w400, text),
    bodyLarge: s(17, 22, FontWeight.w400, text),
    bodyMedium: s(17, 22, FontWeight.w400, text),
    bodySmall: s(15, 20, FontWeight.w400, secondary),
    labelLarge: s(17, 22, FontWeight.w600, text),
    labelMedium: s(15, 20, FontWeight.w400, secondary),
    labelSmall: s(12, 16, FontWeight.w400, secondary),
  );
}
