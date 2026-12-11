import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app_dependencies.dart';
import 'app/demo.dart';
import 'app/muse_app.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final documents = (await getApplicationDocumentsDirectory()).path;
  // 截图流程写进文档目录的计划文件最可靠；命令行参数与环境变量作为备用。
  var plan = await DemoPlan.readPlan(documents);
  if (plan == null) {
    plan = DemoPlan.detect(args: args, environment: _environment());
  }
  if (kDebugMode) {
    debugPrint('MUSE 演示计划：${plan?.screen ?? '无'}');
  }
  if (plan == null) {
    final deps = await AppDependencies.bootstrap();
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
