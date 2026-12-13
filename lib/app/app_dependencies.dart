import 'package:audio_service/audio_service.dart';
import 'package:path_provider/path_provider.dart';

import '../audio/audio_backend.dart';
import '../audio/just_audio_backend.dart';
import '../audio/muse_audio_handler.dart';
import '../audio/native_engine_backend.dart';
import '../audio/player_controller.dart';
import '../audio/switchable_backend.dart';
import '../data/db/database.dart';
import '../data/library/folder_reader.dart';
import '../data/library/library_manager.dart';
import '../data/library/library_scanner.dart' show joinPath;
import '../platform/native_bridge.dart';

/// 应用运行所需的全部长生命周期对象，在 `main` 里一次性建好。
class AppDependencies {
  AppDependencies._({
    required this.db,
    required this.library,
    required this.player,
    required this.handler,
    required this.snapshots,
    required this.documentsDirectory,
    required this.coversDirectory,
  });

  final MuseDatabase db;
  final LibraryManager library;
  final PlayerController player;
  final MuseAudioHandler handler;
  final QueueSnapshotStore snapshots;
  final String documentsDirectory;
  final String coversDirectory;

  /// 打开数据库、恢复文件夹访问权与上次的播放队列、接上系统媒体控制。
  ///
  /// 测试时传入内存数据库、假桥接、假文件夹与假引擎，并关掉 [initializeAudioService]。
  static Future<AppDependencies> bootstrap({
    MuseDatabase? database,
    NativeBridge? bridge,
    FolderReader? reader,
    AudioBackend? backend,
    String? documentsDirectory,
    DateTime Function()? now,
    bool initializeAudioService = true,
  }) async {
    final db = database ?? MuseDatabase.open();
    final documents =
        documentsDirectory ?? (await getApplicationDocumentsDirectory()).path;
    final covers = joinPath(documents, 'Covers');
    final library = LibraryManager(
      db: db,
      bridge: bridge ?? const MethodChannelNativeBridge(),
      reader: reader ?? const IoFolderReader(),
      documentsDirectory: documents,
      coversDirectory: covers,
      now: now,
    );
    await library.start();
    // iOS 上有 EQ/响度/频谱要处理、且曲目是本地文件时走引擎 B；其余走 A。
    final player = PlayerController(
      backend:
          backend ??
          SwitchableBackend(
            primary: JustAudioBackend(),
            secondary: NativeEngineBackend(),
          ),
    );
    final snapshots = QueueSnapshotStore(db: db, controller: player, now: now);
    await snapshots.restore();
    final handler = MuseAudioHandler(controller: player, snapshots: snapshots);
    if (initializeAudioService) {
      await AudioService.init(
        builder: () => handler,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.liudubin.melodyhub.channel.audio',
          androidNotificationChannelName: 'Muse 播放',
        ),
      );
    }
    return AppDependencies._(
      db: db,
      library: library,
      player: player,
      handler: handler,
      snapshots: snapshots,
      documentsDirectory: documents,
      coversDirectory: covers,
    );
  }

  Future<void> dispose() async {
    await handler.dispose();
    await snapshots.dispose();
    await player.dispose();
    await library.dispose();
    await db.close();
  }
}
