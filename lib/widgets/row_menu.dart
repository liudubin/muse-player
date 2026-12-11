import 'package:material_ui/material_ui.dart';

/// 在触发它的按钮正下方弹出菜单，返回选中的项；点外面取消时返回 null。
///
/// [context] 必须是按钮自己的 context（用 [Builder] 取得），菜单位置按它算。
Future<T?> showMenuBelow<T>({
  required BuildContext context,
  required List<PopupMenuEntry<T>> items,
}) async {
  final button = context.findRenderObject() as RenderBox;
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  final topLeft = button.localToGlobal(Offset.zero, ancestor: overlay);
  final bottomRight = button.localToGlobal(
    button.size.bottomRight(Offset.zero),
    ancestor: overlay,
  );
  return showMenu<T>(
    context: context,
    position: RelativeRect.fromRect(
      Rect.fromPoints(topLeft, bottomRight),
      Offset.zero & overlay.size,
    ),
    items: items,
  );
}
