import 'dart:async';

import '../../platform/native_bridge.dart';
import '../db/database.dart';
import 'folder_reader.dart';
import 'library_scanner.dart';

/// 选中的文件夹没能保存成书签。
class FolderAccessDenied implements Exception {
  const FolderAccessDenied(this.path);

  final String path;

  @override
  String toString() => 'FolderAccessDenied: $path';
}

/// 一个已登记的本地文件夹。[rootPath] 为空表示暂时访问不了（书签失效，等用户重新选择）。
class FolderRecord {
  const FolderRecord({
    required this.id,
    required this.displayName,
    required this.bookmark,
    required this.rootPath,
    this.lastScanAt,
  });

  final int id;
  final String displayName;
  final String bookmark;
  final String? rootPath;
  final DateTime? lastScanAt;

  /// 内置的 Imported 文件夹没有书签：「用 Muse 打开」的文件和用户在文件 App 里放进来的文件都在这里。
  bool get isBuiltIn => bookmark.isEmpty;
}

/// 本地曲库的编排：文件夹的登记与访问恢复、扫描、「用 Muse 打开」的事件。
class LibraryManager {
  LibraryManager({
    required this.db,
    required this.bridge,
    required this.reader,
    required this.documentsDirectory,
    required this.coversDirectory,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final MuseDatabase db;
  final NativeBridge bridge;
  final FolderReader reader;
  final String documentsDirectory;
  final String coversDirectory;
  final DateTime Function() _now;

  static const importedFolderName = 'Imported';
  final Map<int, String> _roots = {};
  final StreamController<List<String>> _incoming =
      StreamController<List<String>>.broadcast();
  StreamSubscription<List<String>>? _subscription;
  bool _started = false;

  String get importedDirectory =>
      joinPath(documentsDirectory, importedFolderName);

  /// 新到来的文件路径，每个事件是一批。
  late final Stream<List<String>> incomingFiles = _incoming.stream;

  Future<void> start() async {
    if (_started) {
      return;
    }
    _started = true;
    _subscription = bridge.incomingFiles().listen(_incoming.add);
    await ensureBuiltInFolder();
    await restoreAccess();
    final pending = await bridge.takePendingIncomingFiles();
    if (pending.isNotEmpty) {
      _incoming.add(pending);
    }
  }

  /// 取消订阅与关闭广播流都不等待：它们只影响通知的送达，
  /// 还有监听器没处理完时，返回的 Future 不会完成。
  Future<void> dispose() async {
    final subscription = _subscription;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    unawaited(_incoming.close());
  }

  Future<FolderRecord> ensureBuiltInFolder() async {
    final existing = await db.folderByBookmark('');
    if (existing != null) {
      return _toRecord(existing);
    }
    final id = await db
        .into(db.folders)
        .insert(
          FoldersCompanion.insert(
            bookmark: '',
            displayName: importedFolderName,
            addedAt: _now(),
          ),
        );
    return FolderRecord(
      id: id,
      displayName: importedFolderName,
      bookmark: '',
      rootPath: importedDirectory,
    );
  }

  /// 逐个把书签换回路径；换不回来的文件夹保持不可访问，等用户重新选择。
  Future<void> restoreAccess() async {
    _roots.clear();
    for (final row in await db.allFolders()) {
      if (row.bookmark.isEmpty) {
        continue;
      }
      final path = await bridge.resolveBookmark(row.bookmark);
      if (path != null) {
        _roots[row.id] = path;
      }
    }
  }

  Future<List<FolderRecord>> folders() async {
    final rows = await db.allFolders();
    return [for (final row in rows) _toRecord(row)];
  }

  Future<FolderRecord> addPickedFolder(
    String path, {
    String? displayName,
  }) async {
    final bookmark = await bridge.saveBookmark(path);
    if (bookmark == null) {
      throw FolderAccessDenied(path);
    }
    final name = displayName ?? lastSegment(path);
    final id = await db
        .into(db.folders)
        .insert(
          FoldersCompanion.insert(
            bookmark: bookmark,
            displayName: name,
            addedAt: _now(),
          ),
        );
    _roots[id] = path;
    return FolderRecord(
      id: id,
      displayName: name,
      bookmark: bookmark,
      rootPath: path,
    );
  }

  /// 移除文件夹及其曲目。访问权统一释放，再重新解析其余书签。
  Future<void> removeFolder(int folderId) async {
    await db.removeTracksInFolder(folderId);
    await db.deleteFolder(folderId);
    _roots.remove(folderId);
    await bridge.releaseAllBookmarks();
    await restoreAccess();
  }

  /// 文件夹不可访问时返回 null。
  Future<ScanReport?> scan(FolderRecord folder) async {
    final root = folder.rootPath;
    if (root == null) {
      return null;
    }
    return LibraryScanner(
      db: db,
      reader: reader,
      coversDirectory: coversDirectory,
    ).scanFolder(folderId: folder.id, rootPath: root, now: _now());
  }

  /// 扫描所有可访问的文件夹。
  Future<List<ScanReport>> scanAll() async {
    final reports = <ScanReport>[];
    for (final folder in await folders()) {
      final report = await scan(folder);
      if (report != null) {
        reports.add(report);
      }
    }
    return reports;
  }

  FolderRecord _toRecord(FolderRow row) {
    return FolderRecord(
      id: row.id,
      displayName: row.displayName,
      bookmark: row.bookmark,
      rootPath: row.bookmark.isEmpty ? importedDirectory : _roots[row.id],
      lastScanAt: row.lastScanAt,
    );
  }
}

String lastSegment(String path) {
  final segments = path
      .split(RegExp(r'[\\/]'))
      .where((segment) => segment.isNotEmpty)
      .toList();
  return segments.isEmpty ? path : segments.last;
}
