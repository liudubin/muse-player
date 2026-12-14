import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../data/db/database.dart';
import '../../data/scrobble/lastfm_api.dart';
import '../../data/scrobble/scrobbler.dart';
import 'server_providers.dart';

/// 钥匙串里的三个键：API key、secret、登录后的会话。
const lastFmApiKeyKey = 'lastfm.apiKey';
const lastFmSecretKey = 'lastfm.secret';
const lastFmSessionKey = 'lastfm.session';

/// 登录后的会话；没登录是 null。
final lastFmSessionProvider = FutureProvider<String?>((ref) async {
  final secrets = ref.watch(secretStoreProvider);
  final session = await secrets.read(lastFmSessionKey);
  return (session == null || session.isEmpty) ? null : session;
});

/// 有会话才有 API 客户端——key 和 secret 是用户自己申请的，存在钥匙串。
final lastFmApiProvider = FutureProvider<LastFmApi?>((ref) async {
  final session = await ref.watch(lastFmSessionProvider.future);
  if (session == null) return null;
  final secrets = ref.watch(secretStoreProvider);
  final apiKey = await secrets.read(lastFmApiKeyKey);
  final sharedSecret = await secrets.read(lastFmSecretKey);
  if (apiKey == null || sharedSecret == null) return null;
  final api = LastFmApi(apiKey: apiKey, sharedSecret: sharedSecret);
  ref.onDispose(api.close);
  return api;
});

/// 队列存在数据库的 scrobble_queue 表里；离线攒着，联网再发。
final scrobbleQueueStoreProvider = Provider<ScrobbleQueueStore>((ref) {
  return ref.watch(depsProvider).db;
});

final scrobblerProvider = FutureProvider<Scrobbler?>((ref) async {
  final api = await ref.watch(lastFmApiProvider.future);
  final session = await ref.watch(lastFmSessionProvider.future);
  if (api == null || session == null) return null;
  return Scrobbler(
    api: api,
    store: ref.watch(scrobbleQueueStoreProvider),
    sessionKey: session,
  );
});
