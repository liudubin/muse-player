import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app_dependencies.dart';
import 'app/demo.dart';
import 'app/muse_app.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kDebugMode) {
    // 调试构建里记下启动参数：排查截图流程时用得上，里面没有敏感信息。
    debugPrint(
      'MUSE 启动参数：$args；MUSE_DEMO_SCREEN=${Platform.environment['MUSE_DEMO_SCREEN']}',
    );
  }
  final plan = DemoPlan.detect(args: args, environment: Platform.environment);
  if (plan == null) {
    final deps = await AppDependencies.bootstrap();
    runApp(MuseApp(deps: deps));
    return;
  }
  // 演示模式只用于截图与预览：内存数据库、预置曲目、不出声的引擎。
  final documents = (await getApplicationDocumentsDirectory()).path;
  final deps = await bootstrapDemo(documentsDirectory: documents);
  runApp(MuseApp(deps: deps, demo: plan));
}
