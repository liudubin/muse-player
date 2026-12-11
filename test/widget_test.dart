import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/main.dart';

void main() {
  testWidgets('应用启动后显示占位标题', (tester) async {
    await tester.pumpWidget(const MuseApp());
    expect(find.text('Muse'), findsOneWidget);
  });
}
