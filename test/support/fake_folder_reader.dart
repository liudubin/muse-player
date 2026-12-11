import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/data/library/folder_reader.dart';
import 'package:muse_player/data/library/scan_planner.dart';

/// 内存里的文件夹：键是绝对路径。真实标签来自 tool/make_fixtures.py 生成的素材。
class FakeFolderReader extends FolderReader {
  final files = <String, Uint8List>{};
  final modified = <String, DateTime>{};
  final written = <String, Uint8List>{};

  @override
  Future<List<FoundFile>> listAudioFiles(String rootPath) async {
    final prefix = rootPath.endsWith('/') ? rootPath : '$rootPath/';
    final names =
        files.keys
            .where((path) => path.startsWith(prefix))
            .map((path) => path.substring(prefix.length))
            .toList()
          ..sort();
    return [
      for (final name in names)
        if (hasAudioExtension(name))
          FoundFile(
            relativePath: name,
            sizeBytes: files['$prefix$name']!.length,
            modifiedAt: modified['$prefix$name'] ?? DateTime(2026, 1, 1),
          ),
    ];
  }

  @override
  Future<Uint8List> readBytes(String absolutePath) async =>
      files[absolutePath]!;

  @override
  Future<void> writeBytes(String absolutePath, Uint8List bytes) async {
    written[absolutePath] = Uint8List.fromList(bytes);
  }
}
