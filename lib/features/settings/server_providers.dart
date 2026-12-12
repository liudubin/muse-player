import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/db/database.dart' show ServerRowMapper;
import '../../data/downloads/download_manager.dart';
import '../../data/providers/server_connector.dart';
import '../../data/settings/secret_store.dart';
import '../../domain/library_models.dart' show MusicSourceException;
import '../../domain/music_source.dart';
import '../../domain/server.dart';

/// 秘密的存放处：正式使用时是系统钥匙串。
final secretStoreProvider = Provider<SecretStore>((ref) => SecureSecretStore());

/// 测试连接、保存、移除、按配置造出来源。
final serverConnectorProvider = Provider<ServerConnector>(
  (ref) => ServerConnector(
    db: ref.watch(depsProvider).db,
    secrets: ref.watch(secretStoreProvider),
  ),
);

/// 已添加的服务器，按添加先后排。
final serversProvider = StreamProvider<List<ServerConfig>>((ref) {
  return ref
      .watch(depsProvider)
      .db
      .watchServers()
      .map((rows) => [for (final row in rows) row.toDomain()]);
});

/// 离线下载的存放处：根目录在应用文档目录下的 Downloads。
final downloadManagerProvider = Provider<DownloadManager>((ref) {
  final deps = ref.watch(depsProvider);
  final connector = ref.watch(serverConnectorProvider);
  return DownloadManager(
    db: deps.db,
    root: Directory('${deps.documentsDirectory}/Downloads'),
    sourceFor: (sourceId) =>
        ref.read(serverSourcesProvider.notifier).source(sourceId),
    clientFactory: connector.newClient,
  );
});

/// 按服务器标识缓存已经能用的来源；Jellyfin 的令牌过期或换了密码就重新造。
class ServerSources extends Notifier<Map<String, MusicSource>> {
  @override
  Map<String, MusicSource> build() => const {};

  Future<MusicSource> source(String serverId) async {
    final cached = state[serverId];
    if (cached != null) {
      return cached;
    }
    final connector = ref.read(serverConnectorProvider);
    final server = (await ref.read(depsProvider).db.serverById(serverId))
        ?.toDomain();
    if (server == null) {
      throw const MusicSourceException('这台服务器已经被移除了');
    }
    final source = await connector.sourceFor(server);
    state = {...state, serverId: source};
    return source;
  }

  /// 配置变了（改了地址或密码）之后让缓存失效。
  void invalidate(String serverId) {
    final current = Map<String, MusicSource>.from(state);
    current.remove(serverId);
    state = current;
  }
}

final serverSourcesProvider =
    NotifierProvider<ServerSources, Map<String, MusicSource>>(
      ServerSources.new,
    );
