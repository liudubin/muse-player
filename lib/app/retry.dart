import 'package:flutter_riverpod/flutter_riverpod.dart' show Retry;

/// 服务器请求失败后的自动重试：最多两次，分别等 0.4 秒和 0.8 秒，然后才把原因交给界面。
///
/// Riverpod 默认会退避重试十次、最长 6.4 秒一次，网络不好时用户要盯着转圈几十秒；
/// 瞬时的抖动两次重试足够救回来，救不回来就该让用户看到原因并自己决定要不要重试。
const Retry serverRetry = _serverRetry;

Duration? _serverRetry(int retryCount, Object error) {
  if (retryCount >= 2) {
    return null;
  }
  return Duration(milliseconds: 400 * (retryCount + 1));
}
