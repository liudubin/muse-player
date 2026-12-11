import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import '../../domain/track.dart';
import '../db/database.dart';
import 'audio_metadata.dart';
import 'folder_reader.dart';
import 'scan_planner.dart';

/// 一次扫描的结果。
class ScanReport {
  const ScanReport({
    required this.found,
    required this.addedOrUpdated,
    required this.removed,
    required this.unchanged,
    required this.unreadable,
  });

  final int found;
  final int addedOrUpdated;
  final int removed;
  final int unchanged;

  /// 读不出来或不是可识别音频的文件数。
  final int unreadable;

  bool get changed => addedOrUpdated > 0 || removed > 0;
}

/// 扫描一个本地文件夹，把解析结果同步进数据库。增量的判定在 [planScan] 里。
class LibraryScanner {
  LibraryScanner({
    required this.db,
    required this.reader,
    required this.coversDirectory,
  });

  final MuseDatabase db;
  final FolderReader reader;
  final String coversDirectory;

  Future<ScanReport> scanFolder({
    required int folderId,
    required String rootPath,
    required DateTime now,
  }) async {
    final found = await reader.listAudioFiles(rootPath);
    final prefix = '$folderId/';
    final existingRows = await db.tracksInFolder(folderId);
    final plan = planScan(
      folderId: folderId,
      existing: [
        for (final row in existingRows)
          ExistingFile(
            relativePath: row.path.startsWith(prefix)
                ? row.path.substring(prefix.length)
                : row.path,
            sizeBytes: row.sizeBytes,
            modifiedAt: row.modifiedAt,
          ),
      ],
      found: found,
    );

    final addedAtByPath = {
      for (final row in existingRows) row.path: row.addedAt,
    };
    var unreadable = 0;
    final companions = <TracksCompanion>[];
    for (final file in plan.changed) {
      final value = localTrackValue(folderId, file.relativePath);
      final absolute = joinPath(rootPath, file.relativePath);
      final Uint8List bytes;
      try {
        bytes = await reader.readBytes(absolute);
      } on Exception {
        unreadable += 1;
        continue;
      }
      final AudioMetadata metadata;
      try {
        metadata = parseAudioMetadata(bytes);
      } on AudioMetadataException {
        unreadable += 1;
        continue;
      }

      String? coverPath;
      final picture = metadata.picture;
      if (picture != null) {
        final digest = crypto.sha1
            .convert(utf8.encode('local:$value'))
            .toString();
        final target = joinPath(
          coversDirectory,
          '$digest.${_extensionFor(picture.mimeType)}',
        );
        await reader.writeBytes(target, picture.bytes);
        coverPath = target;
      }

      final tags = metadata.tags;
      final properties = metadata.properties;
      companions.add(
        trackRow(
          Track(
            id: TrackId(kind: SourceKind.local, value: value),
            title: tags.title ?? '',
            artist: tags.artist,
            album: tags.album,
            albumArtist: tags.albumArtist,
            genre: tags.genre,
            year: tags.year,
            trackNumber: tags.trackNumber,
            trackTotal: tags.trackTotal,
            discNumber: tags.discNumber,
            discTotal: tags.discTotal,
            duration: properties.duration,
            sampleRate: properties.sampleRate,
            channels: properties.channels,
            bitrate: properties.bitrate,
            location: Uri.file(absolute),
            coverPath: coverPath,
            sizeBytes: file.sizeBytes,
            modifiedAt: file.modifiedAt,
            addedAt: addedAtByPath['local:$value'],
          ),
          folderId: folderId,
          addedAt: now,
        ),
      );
    }

    await db.upsertTracks(companions);
    await db.deleteTracks(plan.removedTrackIds);
    await db.setFolderScanned(folderId, now);
    return ScanReport(
      found: found.length,
      addedOrUpdated: companions.length,
      removed: plan.removedTrackIds.length,
      unchanged: plan.unchanged,
      unreadable: unreadable,
    );
  }
}

String joinPath(String base, String relative) =>
    base.endsWith('/') ? '$base$relative' : '$base/$relative';

String _extensionFor(String mimeType) {
  switch (mimeType.toLowerCase()) {
    case 'image/png':
      return 'png';
    case 'image/gif':
      return 'gif';
    case 'image/webp':
      return 'webp';
  }
  return 'jpg';
}
