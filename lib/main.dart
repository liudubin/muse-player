import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app_dependencies.dart';
import 'app/appearance.dart';
import 'app/demo.dart';
import 'app/muse_app.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final documents = (await getApplicationDocumentsDirectory()).path;
  // 截图流程写进文档目录的计划文件最可靠；命令行参数与环境变量作为备用。
  var plan = await DemoPlan.readPlan(documents);
  plan ??= DemoPlan.detect(args: args, environment: _environment());
  if (kDebugMode) {
    debugPrint('MUSE 演示计划：${plan?.screen ?? '无'}');
  }
  if (plan == null) {
    final deps = await AppDependencies.bootstrap();
    await loadImportedFont();
    runApp(MuseApp(deps: deps));
    return;
  }
  // 演示模式只用于截图与预览：内存数据库、预置曲目、不出声的引擎。
  final deps = await bootstrapDemo(documentsDirectory: documents);
  runApp(MuseApp(deps: deps, demo: plan));
}

/// iOS 上进程环境是否可读并不确定，读不到就当没有，不让它影响启动。
Map<String, String> _environment() {
  try {
    return Platform.environment;
  } on UnsupportedError {
    return const {};
  } on ProcessException {
    return const {};
  }
}

/// 把用户导入的字体注册进引擎。读不到或文件坏了就跳过——界面用系统默认，不阻塞启动。
Future<void> loadImportedFont() async {
  try {
    final settings = await AppearanceSettings.load();
    final path = settings.fontPath;
    final family = settings.fontFamily;
    if (path == null || family == null) return;
    final file = File(path);
    if (!await file.exists()) return;
    final bytes = await file.readAsBytes();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  } catch (e) {
    debugPrint('导入的字体加载失败，用系统默认：$e');
  }
}
