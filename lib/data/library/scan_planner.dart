import 'package:collection/collection.dart';

import '../../domain/track.dart';

/// 首版支持的本地音频扩展名（小写），都在 AVFoundation 的解码集合内。
const Set<String> kLocalAudioExtensions = {
  'mp3',
  'm4a',
  'aac',
  'wav',
  'aiff',
  'aif',
  'flac',
  'alac',
  'caf',
};

/// 本地曲目标识的值：「文件夹 id/相对路径」。
String localTrackValue(int folderId, String relativePath) =>
    '$folderId/$relativePath';

TrackId localTrackId(int folderId, String relativePath) {
  return TrackId(
    kind: SourceKind.local,
    value: localTrackValue(folderId, relativePath),
  );
}

/// 小写扩展名；没有扩展名时为空。
String? audioExtensionOf(String path) {
  final name = path.split(RegExp(r'[\\/]')).lastOrNull ?? path;
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) {
    return null;
  }
  return name.substring(dot + 1).toLowerCase();
}

bool hasAudioExtension(String path) {
  final extension = audioExtensionOf(path);
  return extension != null && kLocalAudioExtensions.contains(extension);
}

/// 统一分隔符为正斜杠，去掉开头的分隔符与当前目录段。
String normalizeRelativePath(String path) {
  return path
      .split(RegExp(r'[\\/]'))
      .where((segment) => segment.isNotEmpty && segment != '.')
      .join('/');
}

/// 扫描时发现的一个文件。
class FoundFile {
  const FoundFile({
    required this.relativePath,
    required this.sizeBytes,
    required this.modifiedAt,
  });

  final String relativePath;
  final int sizeBytes;
  final DateTime modifiedAt;
}

/// 数据库里已有的一个本地曲目，用来判断文件有没有变。
class ExistingFile {
  const ExistingFile({
    required this.relativePath,
    this.sizeBytes,
    this.modifiedAt,
  });

  final String relativePath;
  final int? sizeBytes;
  final DateTime? modifiedAt;
}

/// 一次扫描要做的事。
class ScanPlan {
  const ScanPlan({
    required this.changed,
    required this.removedTrackIds,
    required this.unchanged,
  });

  /// 需要重新解析的文件：新出现的，或大小、修改时间变了的。
  final List<FoundFile> changed;

  /// 库里有、这次没找到的曲目标识。
  final List<String> removedTrackIds;
  final int unchanged;
}

/// 比较库里的记录与这次找到的文件。修改时间精确到秒（数据库按秒存储）。
ScanPlan planScan({
  required int folderId,
  required Iterable<ExistingFile> existing,
  required Iterable<FoundFile> found,
}) {
  final seen = <String>{};
  final priorByPath = {
    for (final file in existing) normalizeRelativePath(file.relativePath): file,
  };
  final changed = <FoundFile>[];
  var unchanged = 0;
  for (final file in found) {
    final path = normalizeRelativePath(file.relativePath);
    if (!seen.add(path)) {
      continue;
    }
    final prior = priorByPath[path];
    if (prior != null && _isUnchanged(prior, file)) {
      unchanged += 1;
    } else {
      changed.add(
        FoundFile(
          relativePath: path,
          sizeBytes: file.sizeBytes,
          modifiedAt: file.modifiedAt,
        ),
      );
    }
  }
  final removed = <String>[
    for (final file in existing)
      if (!seen.contains(normalizeRelativePath(file.relativePath)))
        localTrackId(folderId, normalizeRelativePath(file.relativePath)).key,
  ];
  return ScanPlan(
    changed: changed,
    removedTrackIds: removed,
    unchanged: unchanged,
  );
}

bool _isUnchanged(ExistingFile prior, FoundFile file) {
  final modified = prior.modifiedAt;
  if (prior.sizeBytes == null || modified == null) {
    return false;
  }
  return prior.sizeBytes == file.sizeBytes &&
      modified.millisecondsSinceEpoch ~/ 1000 ==
          file.modifiedAt.millisecondsSinceEpoch ~/ 1000;
}
