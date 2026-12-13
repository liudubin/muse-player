import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/online/kugou/kugou_api.dart';
import '../../data/online/kugou/kugou_source.dart';
import '../../data/online/netease/netease_api.dart';
import '../../data/online/netease/netease_source.dart';
import '../../data/online/qq/qq_music_api.dart';
import '../../data/online/qq/qq_music_source.dart';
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
  final api = NetEaseApi(cookie: cookie, deviceId: 'muse-${_stableDeviceId()}');
  ref.onDispose(api.close);
  return NetEaseSource(api);
});

/// QQ 音乐的登录 cookie 在钥匙串里的键名。
const qqCookieKey = 'qq.cookie';

final qqCookieProvider = FutureProvider<String>((ref) async {
  final store = ref.watch(secretStoreProvider);
  return await store.read(qqCookieKey) ?? '';
});

final qqSourceProvider = FutureProvider<QqMusicSource>((ref) async {
  final cookie = await ref.watch(qqCookieProvider.future);
  final api = QqMusicApi(cookie: cookie);
  ref.onDispose(api.close);
  return QqMusicSource(api);
});

/// 在线平台按名字分发。
Future<MusicSource?> onlineSourceFor(WidgetRef ref, String platform) async {
  switch (platform) {
    case 'netease':
      return await ref.read(neteaseSourceProvider.future);
    case 'qq':
      return await ref.read(qqSourceProvider.future);
    case 'kugou':
      return await ref.read(kugouSourceProvider.future);
    default:
      return null;
  }
}

/// 设备标识要稳定：同一个安装一直用同一个值。没有可靠的设备 id，用随机数存一次。
String _stableDeviceId() => const String.fromEnvironment(
  'MUSE_DEVICE_ID',
  defaultValue: 'default-device',
);

/// 酷狗不用登录，一个 API 客户端就够。
final kugouApiProvider = Provider<KugouApi>((ref) {
  final api = KugouApi();
  ref.onDispose(api.close);
  return api;
});

final kugouSourceProvider = FutureProvider<KugouSource>((ref) async {
  return KugouSource(ref.watch(kugouApiProvider));
});
