import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/settings/secret_store.dart';
import '../features/radio/radio_providers.dart';
import '../features/settings/server_providers.dart';
import 'app_dependencies.dart';
import 'demo.dart';
import 'home_shell.dart';
import 'providers.dart';
import 'theme.dart';

/// 应用根组件：注入依赖、装上路由；带演示计划时，第一帧之后把应用带到指定画面。
class MuseApp extends StatefulWidget {
  const MuseApp({super.key, required this.deps, this.demo});

  final AppDependencies deps;

  /// 只在以 `--muse-demo` 启动时有值。
  final DemoPlan? demo;

  @override
  State<MuseApp> createState() => _MuseAppState();
}

class _MuseAppState extends State<MuseApp> {
  late final GoRouter _router = buildRouter();

  /// 演示模式下的电台目录：固定内容，不联网，截图可复现。
  DemoRadioDirectory? _demoDirectory;

  @override
  void dispose() {
    _demoDirectory?.close();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    final demo = widget.demo;
    if (demo != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(runDemoPlan(demo, widget.deps, _router));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        depsProvider.overrideWithValue(widget.deps),
        // 演示模式不联网：电台目录换成固定内容。
        if (widget.demo != null)
          radioBrowserApiProvider.overrideWithValue(
            _demoDirectory ??= DemoRadioDirectory(),
          ),
        // 演示模式不碰系统钥匙串。
        if (widget.demo != null)
          secretStoreProvider.overrideWithValue(MemorySecretStore()),
      ],
      child: MaterialApp.router(
        title: 'Muse',
        debugShowCheckedModeBanner: false,
        theme: museTheme(Brightness.light),
        darkTheme: museTheme(Brightness.dark),
        routerConfig: _router,
      ),
    );
  }
}
