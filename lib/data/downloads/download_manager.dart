import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:http/http.dart' as http;

import '../../audio/playable_resolver.dart';
import '../../domain/library_models.dart' show MusicSourceException;
import '../../domain/music_source.dart';
import '../../domain/track.dart';
import '../db/database.dart';

/// 把远端曲目下载到本地，断网也能播。
///
/// 文件放在 `<根>/<服务器标识>/<远端标识的安全名>`；重复下载直接返回已有文件。
/// 下载失败的说明写给用户看，不含任何凭据。
class DownloadManager implements DownloadLookup {
  DownloadManager({
    required this.db,
    required this.root,
    required this.sourceFor,
    http.Client Function()? clientFactory,
    DateTime Function()? now,
  }) : _clientFactory = clientFactory ?? newClient,
       _now = now ?? DateTime.now;

  final MuseDatabase db;
  final Directory root;
  final Future<MusicSource> Function(String sourceId) sourceFor;
  final http.Client Function() _clientFactory;
  final DateTime Function() _now;

  static http.Client newClient() => http.Client();

  /// 下载一首曲目，返回本地文件。已下载过（文件还在）就直接返回。
  Future<File> download(Track track) async {
    final serverId = track.id.sourceId;
    if (serverId == null || serverId.isEmpty) {
      throw const MusicSourceException('这首曲子不知道属于哪台服务器');
    }
    final existing = await db.downloadedTrack(track.id.key);
    debugPrint('DL start ${track.id.key} existing=${existing != null}');
    if (existing != null && File(existing.filePath).existsSync()) {
      return File(existing.filePath);
    }
    final source = await sourceFor(serverId);
    final playable = source.resolvePlayable(track);
    debugPrint('DL resolved ${playable.uri}');
    final uri = playable.uri;
    if (uri == null) {
      throw const MusicSourceException('这首曲子没有可下载的地址');
    }
    final client = _clientFactory();
    final http.Response response;
    try {
      final request = http.Request('GET', uri)
        ..headers.addAll(playable.headers ?? const {});
      response = await client.send(request).then(http.Response.fromStream);
    } on http.ClientException {
      throw const MusicSourceException('连不上服务器，请检查地址和网络');
    } finally {
      client.close();
    }
    debugPrint(
      'DL status ${response.statusCode} len=${response.bodyBytes.length}',
    );
    if (response.statusCode != 200) {
      throw MusicSourceException(
        '下载失败：服务器返回了 HTTP ${response.statusCode}',
        code: response.statusCode,
      );
    }
    final file = await _fileFor(track);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(response.bodyBytes, flush: true);
    debugPrint('DL wrote ${file.path}');
    await db.recordDownload(
      trackKey: track.id.key,
      serverId: serverId,
      remoteId: track.id.remoteId,
      filePath: file.path,
      sizeBytes: response.bodyBytes.length,
      at: _now(),
    );
    debugPrint('DL recorded');
    return file;
  }

  /// 本地文件；没下载过或文件已被删掉时返回空。
  @override
  Future<File?> localFile(Track track) async {
    final row = await db.downloadedTrack(track.id.key);
    if (row == null) {
      return null;
    }
    final file = File(row.filePath);
    return file.existsSync() ? file : null;
  }

  /// 删除本地文件与记录。文件不存在也算成功。
  Future<void> remove(Track track) async {
    final row = await db.downloadedTrack(track.id.key);
    if (row != null) {
      final file = File(row.filePath);
      if (file.existsSync()) {
        await file.delete();
      }
    }
    await db.removeDownload(track.id.key);
  }

  Future<File> _fileFor(Track track) async {
    final serverId = track.id.sourceId ?? 'unknown';
    final name = track.id.remoteId.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return File('${root.path}/$serverId/$name');
  }
}
