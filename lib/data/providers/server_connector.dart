import 'dart:math';

import 'package:http/http.dart' as http;

import '../../data/db/database.dart';
import '../../domain/library_models.dart';
import '../../domain/music_source.dart';
import '../../domain/server.dart';
import '../../domain/track.dart';
import '../settings/secret_store.dart';
import 'jellyfin_source.dart';
import 'subsonic_source.dart';

/// 表单内容不符合要求。[message] 是给用户看的一句说明。
class ServerDraftException implements Exception {
  const ServerDraftException(this.message);

  final String message;

  @override
  String toString() => 'ServerDraftException: $message';
}

/// 添加、测试、移除服务器，以及按已保存的配置造出可用的来源。
class ServerConnector {
  ServerConnector({
    required this.db,
    required this.secrets,
    http.Client Function()? clientFactory,
    Random? random,
    DateTime Function()? now,
  }) : _clientFactory = clientFactory ?? _newClient,
       _random = random ?? Random.secure(),
       _now = now ?? DateTime.now;

  final MuseDatabase db;
  final SecretStore secrets;
  final http.Client Function() _clientFactory;

  /// 连接用的客户端工厂；下载也用它，保证测试注入的假服务器能被两个流程共用。
  http.Client Function() get newClient => _clientFactory;
  final Random _random;
  final DateTime Function() _now;

  /// 钥匙串里密码的键。
  static String passwordKey(String serverId) => 'server.$serverId.password';

  /// 测试连接：只验证地址与凭据，不保存任何东西。
  Future<ServerAccount> test(ServerDraft draft) async {
    final problem = draft.validate(isNew: true);
    if (problem != null) {
      throw ServerDraftException(problem);
    }
    final client = _clientFactory();
    try {
      return await _probe(draft, client);
    } finally {
      client.close();
    }
  }

  Future<ServerAccount> _probe(ServerDraft draft, http.Client client) async {
    final address = draft.parsedAddress!;
    final username = draft.username.trim();
    final password = draft.password ?? '';
    switch (draft.kind) {
      case SourceKind.subsonic:
        final source = SubsonicSource(
          id: 'probe',
          credentials: SubsonicCredentials(
            address: address,
            username: username,
            password: password,
          ),
          client: client,
        );
        return source.ping();
      case SourceKind.jellyfin:
        final info = await JellyfinSource.publicInfo(address, client: client);
        final session = await JellyfinSource.login(
          JellyfinCredentials(
            address: address,
            username: username,
            password: password,
            deviceId: 'probe',
          ),
          client: client,
        );
        return ServerAccount(
          username: username,
          serverName: info.serverName,
          serverVersion: info.serverVersion,
          software: info.software,
          userId: session.userId,
        );
      case SourceKind.local:
      case SourceKind.online:
      case SourceKind.radio:
        throw const ServerDraftException('请选择服务器类型');
    }
  }

  /// 保存：先验证能连上，再写数据库与钥匙串。编辑时密码留空表示不修改。
  Future<ServerConfig> save(ServerDraft draft, {ServerConfig? existing}) async {
    final problem = draft.validate(isNew: existing == null);
    if (problem != null) {
      throw ServerDraftException(problem);
    }
    // 先定下用哪个密码去验证：填了新的用新的；编辑时留空就用钥匙串里原来的。
    final typedPassword = draft.password ?? '';
    final savedPassword = existing == null
        ? null
        : await secrets.read(passwordKey(existing.id));
    final password = typedPassword.isNotEmpty ? typedPassword : savedPassword;
    if (password == null || password.isEmpty) {
      throw const ServerDraftException('需要填写密码');
    }
    final toVerify = draft.copyWith(password: password);
    final client = _clientFactory();
    final ServerAccount account;
    final JellyfinSession? session;
    try {
      account = await _probe(toVerify, client);
      session = draft.kind == SourceKind.jellyfin
          ? await JellyfinSource.login(
              JellyfinCredentials(
                address: toVerify.parsedAddress!,
                username: toVerify.username.trim(),
                password: password,
                deviceId: existing?.deviceId ?? _newId(),
              ),
              client: client,
            )
          : null;
    } finally {
      client.close();
    }

    final id = existing?.id ?? _newId();
    final config = ServerConfig(
      id: id,
      kind: draft.kind,
      name: _displayName(draft, existing, account),
      address: toVerify.parsedAddress!,
      username: toVerify.username.trim(),
      deviceId: existing?.deviceId ?? _newId(),
      userId: session?.userId,
      serverId: session?.serverId,
      serverVersion: account.serverVersion,
      createdAt: existing?.createdAt ?? _now(),
      lastUsedAt: existing?.lastUsedAt,
    );
    // 只有用户填了新密码才改钥匙串。
    if (typedPassword.isNotEmpty) {
      await secrets.write(passwordKey(id), typedPassword);
    }
    await db.upsertServer(config);
    return config;
  }

  /// 显示用的名字：用户起的优先，其次沿用原来的，再次用服务器自己的，最后用主机名。
  static String _displayName(
    ServerDraft draft,
    ServerConfig? existing,
    ServerAccount account,
  ) {
    final typed = draft.name.trim();
    if (typed.isNotEmpty) {
      return typed;
    }
    final previous = existing?.name;
    if (previous != null && previous.isNotEmpty) {
      return previous;
    }
    final fromServer = account.serverName;
    if (fromServer != null && fromServer.isNotEmpty) {
      return fromServer;
    }
    return draft.parsedAddress?.host ?? draft.address.trim();
  }

  /// 移除：先删钥匙串里的密码，再删这一行。删密码失败时行还在，可以再试一次。
  Future<void> remove(ServerConfig config) async {
    await secrets.delete(passwordKey(config.id));
    await db.removeServer(config.id);
  }

  /// 按已保存的配置造出可用的来源。Jellyfin 每次都要重新登录换令牌。
  Future<MusicSource> sourceFor(ServerConfig config) async {
    final password = await secrets.read(passwordKey(config.id));
    if (password == null || password.isEmpty) {
      throw const MusicSourceException('这台服务器的密码读不出来，请重新登录');
    }
    final credentials = JellyfinCredentials(
      address: config.address,
      username: config.username,
      password: password,
      deviceId: config.deviceId,
    );
    final client = _clientFactory();
    switch (config.kind) {
      case SourceKind.subsonic:
        return SubsonicSource(
          id: config.id,
          credentials: SubsonicCredentials(
            address: config.address,
            username: config.username,
            password: password,
          ),
          client: client,
        );
      case SourceKind.jellyfin:
        final session = await JellyfinSource.login(credentials, client: client);
        return JellyfinSource(
          id: config.id,
          credentials: credentials,
          session: session,
          client: client,
        );
      case SourceKind.local:
      case SourceKind.online:
      case SourceKind.radio:
        client.close();
        throw MusicSourceException(
          '不支持的服务器类型：${ServerConfig.kindLabel(config.kind)}',
        );
    }
  }

  static http.Client _newClient() => http.Client();

  String _newId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}
