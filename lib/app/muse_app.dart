import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app_dependencies.dart';
import 'home_shell.dart';
import 'providers.dart';
import 'theme.dart';

/// 应用根组件：注入依赖、接上系统媒体控制、装上路由。
class MuseApp extends StatelessWidget {
  const MuseApp({super.key, required this.deps});

  final AppDependencies deps;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [depsProvider.overrideWithValue(deps)],
      child: AudioServiceWidget(
        // AudioServiceWidget 负责与系统媒体控制的连接，本身不是界面。
        child: MaterialApp(
          title: 'Muse',
          debugShowCheckedModeBanner: false,
          theme: museTheme(Brightness.light),
          darkTheme: museTheme(Brightness.dark),
          routerConfig: buildRouter(),
        ),
      ),
    );
  }
}
