import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../audio/player_controller.dart';
import '../data/db/database.dart';
import '../data/library/library_manager.dart';
import '../data/lyrics/lrclib_api.dart';
import '../data/lyrics/lyrics_resolver.dart';
import '../domain/track.dart';
import 'app_dependencies.dart';

/// 应用运行所需的全部对象，由 `MuseApp` 用 override 注入。
final depsProvider = Provider<AppDependencies>((ref) {
  throw UnimplementedError('depsProvider 需要在 MuseApp 里用 overrideWithValue 提供');
});

/// 曲库里的全部曲目，数据库一变就刷新。播放地址由曲目所在文件夹的根目录拼出来。
final tracksProvider = StreamProvider<List<Track>>((ref) {
  final deps = ref.watch(depsProvider);
  // 两张表都要监听：用户在编辑页改了曲名，列表要跟着变。
  // 以前只看 tracks 表——编辑页改了，资料库里还是旧的。
  return deps.db.watchTracks().asyncMap((rows) async {
    final roots = {
      for (final folder in await deps.library.folders())
        folder.id: folder.rootPath,
    };
    final overrides = await deps.db.allTagOverrides();
    return [
      for (final row in rows)
        row
            .toDomain(folderRoot: roots[row.folderId])
            .applyTagOverrides(overrides[row.id] ?? const {}),
    ];
  });
});

final foldersProvider = FutureProvider<List<FolderRecord>>((ref) {
  return ref.watch(depsProvider).library.folders();
});

/// 当前播放状态；一订阅就先给当前快照，之后跟着变化。
final playerSnapshotProvider = StreamProvider<PlayerSnapshot>((ref) {
  return ref.watch(depsProvider).player.snapshots;
});

/// 扫描与文件夹操作的状态。
class LibraryActionState {
  const LibraryActionState({this.busy = false, this.message});

  final bool busy;

  /// 上一次操作的结果说明，给提示条用。
  final String? message;

  static const idle = LibraryActionState();
}

class LibraryActionNotifier extends Notifier<LibraryActionState> {
  @override
  LibraryActionState build() => LibraryActionState.idle;

  AppDependencies get _deps => ref.read(depsProvider);

  Future<void> scanAll() async {
    state = const LibraryActionState(busy: true);
    try {
      final reports = await _deps.library.scanAll();
      final changed = reports.fold<int>(
        0,
        (sum, report) => sum + report.addedOrUpdated,
      );
      final removed = reports.fold<int>(
        0,
        (sum, report) => sum + report.removed,
      );
      _refresh();
      state = LibraryActionState(
        message: '整理完成：新增或更新 $changed 首，移除 $removed 首',
      );
    } on Exception catch (error) {
      state = LibraryActionState(message: '整理没有完成：$error');
    }
  }

  Future<void> addFolder(String path) async {
    state = const LibraryActionState(busy: true);
    try {
      final folder = await _deps.library.addPickedFolder(path);
      final report = await _deps.library.scan(folder);
      _refresh();
      state = LibraryActionState(
        message:
            '已添加「${folder.displayName}」，收录 ${report?.addedOrUpdated ?? 0} 首',
      );
    } on FolderAccessDenied {
      state = const LibraryActionState(message: '没能访问这个文件夹，请重新选择');
    } on Exception catch (error) {
      state = LibraryActionState(message: '添加文件夹没有完成：$error');
    }
  }

  Future<void> removeFolder(int folderId) async {
    state = const LibraryActionState(busy: true);
    await _deps.library.removeFolder(folderId);
    _refresh();
    state = LibraryActionState.idle;
  }

  void clearMessage() {
    state = LibraryActionState(busy: state.busy);
  }

  /// 曲目与文件夹都来自数据库或管理器，操作完成后让它们重新读取。
  void _refresh() {
    ref.invalidate(tracksProvider);
    ref.invalidate(foldersProvider);
  }
}

final libraryActionProvider =
    NotifierProvider<LibraryActionNotifier, LibraryActionState>(
      LibraryActionNotifier.new,
    );

/// 找歌词的策略；演示模式覆盖成带固定歌词的版本，这样歌词页有内容可拍。
final lyricsResolverProvider = Provider<LyricsResolver>((ref) {
  final api = LrcLibApi();
  ref.onDispose(api.close);
  return LyricsResolver(online: api, cache: ref.watch(depsProvider).db);
});
