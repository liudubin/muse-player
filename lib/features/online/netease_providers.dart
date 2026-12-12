import 'package:flutter/widgets.dart' show WidgetRef;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/online/netease/netease_api.dart';
import '../../data/online/netease/netease_source.dart';
import '../../domain/library_models.dart';
import '../../domain/music_source.dart';
import '../settings/server_providers.dart';

/// 网易云的登录 cookie 在钥匙串里的键名。
const neteaseCookieKey = 'netease.cookie';

/// 钥匙串里存的登录 cookie；没登录时为空串。
final neteaseCookieProvider = FutureProvider<String>((ref) async {
  final store = ref.watch(secretStoreProvider);
  return await store.read(neteaseCookieKey) ?? '';
});

/// 网易云的来源：带登录态（有就用）和固定设备标识。
/// cookie 变了就重建——登录页写完钥匙串后，这里会拿到新值。
final neteaseSourceProvider = FutureProvider<NetEaseSource>((ref) async {
  final cookie = await ref.watch(neteaseCookieProvider.future);
  final api = NetEaseApi(
    cookie: cookie,
    deviceId: 'muse-${_stableDeviceId()}',
  );
  ref.onDispose(api.close);
  return NetEaseSource(api);
});

/// 在线平台按名字分发：现在只有网易云。
Future<MusicSource?> onlineSourceFor(WidgetRef ref, String platform) async {
  switch (platform) {
    case 'netease':
      return await ref.read(neteaseSourceProvider.future);
    default:
      return null;
  }
}

/// 设备标识要稳定：同一个安装一直用同一个值。没有可靠的设备 id，用随机数存一次。
String _stableDeviceId() => const String.fromEnvironment(
  'MUSE_DEVICE_ID',
  defaultValue: 'default-device',
);
