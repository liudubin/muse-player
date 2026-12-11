import 'package:flutter/widgets.dart';

import 'app/app_dependencies.dart';
import 'app/muse_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final deps = await AppDependencies.bootstrap();
  runApp(MuseApp(deps: deps));
}
