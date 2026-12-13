import 'package:material_ui/material_ui.dart';

/// Muse 的标志：琥珀方块里一个音符。
///
/// 资料库页顶左侧、设置页「关于」行、锁屏——同一个标志，同一套尺寸。
class MuseMark extends StatelessWidget {
  const MuseMark({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Muse 图标',
      image: true,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: scheme.primary,
          borderRadius: BorderRadius.circular(size / 4),
        ),
        child: Icon(
          Icons.music_note_rounded,
          color: scheme.onPrimary,
          size: size * 0.6,
        ),
      ),
    );
  }
}
