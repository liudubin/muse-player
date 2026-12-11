import 'track.dart';

/// 一台已添加的自托管服务器。密码不在这个对象里，在系统钥匙串里。
class ServerConfig {
  const ServerConfig({
    required this.id,
    required this.kind,
    required this.name,
    required this.address,
    required this.username,
    required this.deviceId,
    required this.createdAt,
    this.userId,
    this.serverId,
    this.serverVersion,
    this.lastUsedAt,
  });

  final String id;

  /// 只会是 [SourceKind.subsonic] 或 [SourceKind.jellyfin]。
  final SourceKind kind;

  /// 显示用的名字：用户起的，或者服务器自己的名字。
  final String name;
  final Uri address;
  final String username;

  /// 这台设备在这台服务器上的稳定标识。
  final String deviceId;

  /// Jellyfin 登录后拿到的用户与服务器标识；Subsonic 为空。
  final String? userId;
  final String? serverId;
  final String? serverVersion;
  final DateTime createdAt;
  final DateTime? lastUsedAt;

  /// 给人看的一行：地址加类型。
  String get subtitle =>
      '${address.host}${address.hasPort ? ':${address.port}' : ''} · ${kindLabel(kind)}';

  ServerConfig copyWith({
    String? name,
    Uri? address,
    String? username,
    String? userId,
    String? serverId,
    String? serverVersion,
    DateTime? lastUsedAt,
  }) {
    return ServerConfig(
      id: id,
      kind: kind,
      name: name ?? this.name,
      address: address ?? this.address,
      username: username ?? this.username,
      deviceId: deviceId,
      userId: userId ?? this.userId,
      serverId: serverId ?? this.serverId,
      serverVersion: serverVersion ?? this.serverVersion,
      createdAt: createdAt,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is ServerConfig &&
        other.id == id &&
        other.kind == kind &&
        other.name == name &&
        other.address == address &&
        other.username == username &&
        other.deviceId == deviceId &&
        other.userId == userId &&
        other.serverId == serverId &&
        other.serverVersion == serverVersion &&
        other.createdAt == createdAt &&
        other.lastUsedAt == lastUsedAt;
  }

  @override
  int get hashCode => Object.hash(id, kind, name, address, username, deviceId);

  @override
  String toString() => 'ServerConfig($name, ${kind.name}, $address, $username)';

  static String kindLabel(SourceKind kind) {
    switch (kind) {
      case SourceKind.subsonic:
        return 'Subsonic 兼容';
      case SourceKind.jellyfin:
        return 'Jellyfin';
      case SourceKind.local:
      case SourceKind.online:
      case SourceKind.radio:
        return kind.name;
    }
  }
}

/// 添加或编辑服务器时表单里的内容，还没保存。
class ServerDraft {
  const ServerDraft({
    required this.kind,
    required this.address,
    required this.username,
    this.name = '',
    this.password,
  });

  final SourceKind kind;

  /// 用户填写的原始地址，可能有首尾空白。
  final String address;
  final String username;

  /// 留空就用服务器自己的名字。
  final String name;

  /// 新增时必填；编辑时留空表示不修改。
  final String? password;

  static const supportedKinds = [SourceKind.subsonic, SourceKind.jellyfin];

  Uri? get parsedAddress {
    final text = address.trim();
    if (text.isEmpty) {
      return null;
    }
    final uri = Uri.tryParse(text);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return null;
    }
    return uri;
  }

  /// 第一条不符合要求的地方；都能接受时返回空。说明写给用户看，平实、直接。
  String? validate({required bool isNew}) {
    if (!supportedKinds.contains(kind)) {
      return '请选择服务器类型';
    }
    final text = address.trim();
    if (text.isEmpty) {
      return '需要填写服务器地址';
    }
    final uri = parsedAddress;
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      return '服务器地址要像 https://music.example.com 这样，以 http:// 或 https:// 开头';
    }
    if (username.trim().isEmpty) {
      return '需要填写用户名';
    }
    final secret = password;
    if (isNew && (secret == null || secret.isEmpty)) {
      return '需要填写密码';
    }
    return null;
  }

  ServerDraft copyWith({
    SourceKind? kind,
    String? address,
    String? username,
    String? name,
    String? password,
    bool clearPassword = false,
  }) {
    return ServerDraft(
      kind: kind ?? this.kind,
      address: address ?? this.address,
      username: username ?? this.username,
      name: name ?? this.name,
      password: clearPassword ? null : (password ?? this.password),
    );
  }
}
