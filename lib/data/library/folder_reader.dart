import 'dart:io';
import 'dart:typed_data';

import 'scan_planner.dart';

/// 文件夹访问的抽象：真机用 [IoFolderReader]，测试用内存实现。
abstract class FolderReader {
  const FolderReader();

  /// 递归列出文件夹里的音频文件，路径相对 [rootPath]。
  Future<List<FoundFile>> listAudioFiles(String rootPath);

  Future<Uint8List> readBytes(String absolutePath);

  Future<void> writeBytes(String absolutePath, Uint8List bytes);
}

class IoFolderReader extends FolderReader {
  const IoFolderReader();

  @override
  Future<List<FoundFile>> listAudioFiles(String rootPath) async {
    final prefix = rootPath.endsWith('/')
        ? rootPath.length
        : rootPath.length + 1;
    final result = <FoundFile>[];
    await for (final entity in Directory(
      rootPath,
    ).list(recursive: true, followLinks: false)) {
      if (entity is! File || !hasAudioExtension(entity.path)) {
        continue;
      }
      final stat = await entity.stat();
      if (stat.type != FileSystemEntityType.file) {
        continue;
      }
      result.add(
        FoundFile(
          relativePath: normalizeRelativePath(entity.path.substring(prefix)),
          sizeBytes: stat.size,
          modifiedAt: stat.modified,
        ),
      );
    }
    return result;
  }

  @override
  Future<Uint8List> readBytes(String absolutePath) =>
      File(absolutePath).readAsBytes();

  @override
  Future<void> writeBytes(String absolutePath, Uint8List bytes) async {
    final file = File(absolutePath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }
}
