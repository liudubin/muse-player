import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/data/db/database.dart';
import 'package:muse_player/data/library/library_manager.dart';
import 'package:muse_player/platform/native_bridge.dart';

import '../../support/fake_folder_reader.dart';

class FakeBridge implements NativeBridge {
  String? bookmarkResult = 'bm';
  final resolved = <String, String?>{};
  bool released = false;
  List<String> pending = [];
  final events = StreamController<List<String>>.broadcast();

  @override
  Future<String?> saveBookmark(String path) async => bookmarkResult;

  @override
  Future<String?> resolveBookmark(String bookmark) async => resolved[bookmark];

  @override
  Future<void> releaseAllBookmarks() async {
    released = true;
  }

  @override
  Future<List<String>> takePendingIncomingFiles() async {
    final taken = pending;
    pending = [];
    return taken;
  }

  @override
  Stream<List<String>> incomingFiles() => events.stream;
}

void main() {
  late MuseDatabase db;
  late FakeBridge bridge;
  late FakeFolderReader reader;
  late LibraryManager manager;
  final t0 = DateTime(2026, 5, 1);

  setUp(() {
    db = MuseDatabase(NativeDatabase.memory());
    bridge = FakeBridge();
    reader = FakeFolderReader();
    manager = LibraryManager(
      db: db,
      bridge: bridge,
      reader: reader,
      documentsDirectory: '/documents',
      coversDirectory: '/covers',
      now: () => t0,
    );
  });

  tearDown(() async {
    await manager.dispose();
    await bridge.events.close();
    await db.close();
  });

  Future<int> addRow(String bookmark, String name) {
    return db
        .into(db.folders)
        .insert(
          FoldersCompanion.insert(
            bookmark: bookmark,
            displayName: name,
            addedAt: t0,
          ),
        );
  }

  test('启动：建内置文件夹、恢复书签、转发还没送达的文件，重复启动无副作用', () async {
    await addRow('bm-picked', 'Picked');
    await addRow('bm-dead', 'Dead');
    bridge.resolved['bm-picked'] = '/picked';
    bridge.pending = ['/documents/Imported/late.mp3'];
    final seen = <List<String>>[];
    final subscription = manager.incomingFiles.listen(seen.add);

    await manager.start();
    await manager.start();
    await Future<void>.delayed(Duration.zero);

    final folders = await manager.folders();
    expect(folders.map((folder) => folder.displayName), [
      'Picked',
      'Dead',
      'Imported',
    ]);
    expect(folders[0].rootPath, '/picked');
    expect(folders[1].rootPath, isNull);
    expect(folders[2].isBuiltIn, isTrue);
    expect(folders[2].rootPath, '/documents/Imported');
    expect(seen, [
      ['/documents/Imported/late.mp3'],
    ]);
    await subscription.cancel();
  });

  test('登记用户选的文件夹：保存书签并可直接扫描；保存失败则报错', () async {
    await manager.start();
    final record = await manager.addPickedFolder(
      '/music',
      displayName: 'My Music',
    );
    expect(record.bookmark, 'bm');
    expect(record.rootPath, '/music');
    expect(record.isBuiltIn, isFalse);
    expect(
      (await manager.folders()).map((folder) => folder.displayName).toSet(),
      {'Imported', 'My Music'},
    );

    reader.files['/music/a.mp3'] = File(
      'test/fixtures/tags/id3v23_basic.mp3',
    ).readAsBytesSync();
    final report = await manager.scan(record);
    expect(report!.addedOrUpdated, 1);
    expect((await db.tracksInFolder(record.id)).single.title, 'Night Song');

    bridge.bookmarkResult = null;
    expect(
      () => manager.addPickedFolder('/denied'),
      throwsA(isA<FolderAccessDenied>()),
    );
    expect(manager.folders(), completion(hasLength(2)));
  });

  test('移除文件夹：连带删除曲目、释放访问权、其余文件夹重新解析', () async {
    await manager.start();
    final picked = await manager.addPickedFolder('/music');
    final another = await manager.addPickedFolder('/other');
    reader.files['/music/a.mp3'] = File(
      'test/fixtures/tags/id3v23_basic.mp3',
    ).readAsBytesSync();
    await manager.scan(picked);
    expect(await db.tracksInFolder(picked.id), hasLength(1));

    // 两个书签都是 bm：重新解析后，剩下的那个文件夹指向 /music。
    bridge.resolved['bm'] = '/music';
    await manager.removeFolder(picked.id);

    expect(await db.tracksInFolder(picked.id), isEmpty);
    expect(
      (await db.allFolders()).map((row) => row.id),
      isNot(contains(picked.id)),
    );
    expect(bridge.released, isTrue);
    final rest = await manager.folders();
    expect(rest.map((folder) => folder.id), contains(another.id));
    expect(
      rest.firstWhere((folder) => folder.id == another.id).rootPath,
      '/music',
    );
  });

  test('扫描所有可访问的文件夹，跳过书签失效的', () async {
    await manager.start();
    final dead = await addRow('gone', 'Gone');
    reader.files['/documents/Imported/x.flac'] = File(
      'test/fixtures/tags/flac_utf8.flac',
    ).readAsBytesSync();

    final reports = await manager.scanAll();

    expect(reports, hasLength(1));
    expect(reports.single.addedOrUpdated, 1);
    expect((await db.folderByBookmark('gone'))?.id, dead);
    final imported = await db.folderByBookmark('');
    expect((await db.tracksInFolder(imported!.id)).single.title, '海边的一天');
  });

  test('新文件事件经曲库管理器转发', () async {
    await manager.start();
    final seen = <List<String>>[];
    final subscription = manager.incomingFiles.listen(seen.add);

    bridge.events.add(['/documents/Imported/new.mp3']);
    await Future<void>.delayed(Duration.zero);

    expect(seen, hasLength(1));
    expect(seen.single, ['/documents/Imported/new.mp3']);
    await subscription.cancel();
  });
}
