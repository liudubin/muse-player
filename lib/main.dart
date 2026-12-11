import 'package:material_ui/material_ui.dart';

void main() {
  runApp(const MuseApp());
}

/// 应用根组件。
///
/// M0 只提供占位首页，用于打通 CI 与 TestFlight；M1 起接入路由、主题与播放器。
class MuseApp extends StatelessWidget {
  const MuseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Muse',
      theme: ThemeData(colorSchemeSeed: const Color(0xFFF2A33A)),
      home: const Scaffold(body: Center(child: Text('Muse'))),
    );
  }
}
