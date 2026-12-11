import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 存放秘密的地方。密码与令牌只经过这里，不进数据库、日志或异常。
abstract interface class SecretStore {
  Future<String?> read(String key);

  Future<void> write(String key, String value);

  Future<void> delete(String key);
}

/// 系统钥匙串。iOS 上是钥匙串，卸载应用后条目会留着。
class SecureSecretStore implements SecretStore {
  SecureSecretStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) =>
      _storage.read(key: key, iOptions: const IOSOptions());

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value, iOptions: const IOSOptions());

  @override
  Future<void> delete(String key) =>
      _storage.delete(key: key, iOptions: const IOSOptions());
}

/// 只放在内存里的实现：测试与演示模式用，应用退出就没了。
class MemorySecretStore implements SecretStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}
