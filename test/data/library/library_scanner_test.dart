import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/data/db/database.dart';
import 'package:muse_player/data/library/folder_reader.dart';
import 'package:muse_player/data/library/library_scanner.dart';
import 'package:muse_player/data/library/scan_planner.dart';

/// 内存里的文件夹：键是相对路径。真实标签来自 tool/make_fixtures.py 生成的素材。
class FakeFolderReader extends FolderReader {
  final files = <String, Uint8List>{};
  final modified = <String, DateTime>{};
  final written = <String, Uint8List>{};

  @override
  Future<List<FoundFile>> listAudioFiles(String rootPath) async {
    final names = files.keys.toList()..sort();
    return [
      for (final name in names)
        if (hasAudioExtension(name))
          FoundFile(
            relativePath: name,
            sizeBytes: files[name]!.length,
            modifiedAt: modified[name] ?? DateTime(2026, 1, 1),
          ),
    ];
  }

  @override
  Future<Uint8List> readBytes(String absolutePath) async =>
      files[_key(absolutePath)]!;

  @override
  Future<void> writeBytes(String absolutePath, Uint8List bytes) async {
    written[_key(absolutePath)] = Uint8List.fromList(bytes);
  }

  /// 扫描器用「文件夹根路径 + 相对路径」读取，封面写入的是缓存目录里的绝对路径。
  static String _key(String absolutePath) {
    const root = '/music/';
    if (absolutePath.startsWith(root)) {
      return absolutePath.substring(root.length);
    }
    return absolutePath.split('/').last;
  }
}

void main() {
  late MuseDatabase db;
  late FakeFolderReader reader;
  late LibraryScanner scanner;
  late int folderId;
  final t0 = DateTime(2026, 1, 1);
  final t1 = DateTime(2026, 2, 1);

  Uint8List fixture(String name) =>
      File('test/fixtures/tags/$name').readAsBytesSync();

  Future<ScanReport> scan(DateTime at) {
    return scanner.scanFolder(folderId: folderId, rootPath: '/music', now: at);
  }

  setUp(() async {
    db = MuseDatabase(NativeDatabase.memory());
    reader = FakeFolderReader();
    scanner = LibraryScanner(
      db: db,
      reader: reader,
      coversDirectory: '/covers',
    );
    folderId = await db
        .into(db.folders)
        .insert(
          FoldersCompanion.insert(
            bookmark: 'bookmark',
            displayName: 'Music',
            addedAt: t0,
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  test('首次扫描：解析标签、封面落盘、跳过损坏文件与非音频', () async {
    reader.files['a.mp3'] = fixture('id3v23_basic.mp3');
    reader.files['sub/b.flac'] = fixture('flac_basic.flac');
    reader.files['c.m4a'] = fixture('m4a_basic.m4a');
    reader.files['broken.mp3'] = fixture('truncated_id3.mp3');
    reader.files['notes.txt'] = Uint8List.fromList([1, 2, 3]);

    final report = await scan(t0);
    expect(report.found, 4);
    expect(report.addedOrUpdated, 3);
    expect(report.unreadable, 1);
    expect(report.unchanged, 0);
    expect(report.removed, 0);
    expect(report.changed, isTrue);

    final rows = await db.tracksInFolder(folderId);
    expect(rows.map((row) => row.path).toSet(), {
      '$folderId/a.mp3',
      '$folderId/sub/b.flac',
      '$folderId/c.m4a',
    });
    final mp3 = rows.firstWhere((row) => row.path == '$folderId/a.mp3');
    final flac = rows.firstWhere((row) => row.path == '$folderId/sub/b.flac');
    final m4a = rows.firstWhere((row) => row.path == '$folderId/c.m4a');
    expect(mp3.toDomain().id, localTrackId(folderId, 'a.mp3'));
    expect(mp3.title, 'Night Song');
    expect(mp3.artist, 'Muse Fixture');
    expect(mp3.trackNumber, 3);
    expect(mp3.coverPath, isNull);
    expect(mp3.addedAt, t0);
    expect(flac.durationMs, 1000);
    expect(flac.sampleRate, 44100);
    expect(flac.coverPath, startsWith('/covers/'));
    expect(m4a.bitrate, 128000);
    expect(m4a.trackTotal, 8);
    expect(m4a.toDomain().location, isNull);
    expect(
      m4a.toDomain(folderRoot: '/music').location,
      Uri.file('/music/c.m4a'),
    );
    expect(
      rows
          .firstWhere((row) => row.path == '$folderId/sub/b.flac')
          .toDomain(folderRoot: '/music/')
          .location,
      Uri.file('/music/sub/b.flac'),
    );

    expect(reader.written, hasLength(2));
    expect(reader.written.keys.every((name) => name.endsWith('.png')), isTrue);
    expect(
      reader.written.values.every(
        (bytes) => bytes[0] == 0x89 && bytes[1] == 0x50,
      ),
      isTrue,
    );
    final folder = await (db.select(
      db.folders,
    )..where((row) => row.id.equals(folderId))).getSingle();
    expect(folder.lastScanAt, t0);
  });

  test('再次扫描：没变的不动，变了的更新且保留首次入库时间，消失的删除', () async {
    reader.files['a.mp3'] = fixture('id3v23_basic.mp3');
    reader.files['b.flac'] = fixture('flac_basic.flac');
    reader.files['c.m4a'] = fixture('m4a_basic.m4a');
    await scan(t0);

    final again = await scan(t1);
    expect(again.unchanged, 3);
    expect(again.addedOrUpdated, 0);
    expect(again.changed, isFalse);

    reader.files['a.mp3'] = fixture('id3v24_footer.mp3');
    reader.modified['a.mp3'] = t0.add(const Duration(minutes: 5));
    reader.files.remove('c.m4a');
    final third = await scan(t1);
    expect(third.addedOrUpdated, 1);
    expect(third.removed, 1);
    expect(third.unchanged, 1);
    expect(third.found, 2);

    final rows = await db.tracksInFolder(folderId);
    expect(rows, hasLength(2));
    final updated = rows.firstWhere((row) => row.path == '$folderId/a.mp3');
    expect(updated.title, 'Footer Tag');
    expect(updated.addedAt, t0);
    expect(updated.modifiedAt, t0.add(const Duration(minutes: 5)));
    expect(rows.any((row) => row.path == '$folderId/c.m4a'), isFalse);
  });
}
