import 'dart:async';

import 'package:flutter/services.dart';

/// 原生桥接的抽象：真机走方法与事件通道，测试用内存实现。
abstract class NativeBridge {
  /// 把用户选中的文件夹存成书签，返回 base64；失败返回 null。
  Future<String?> saveBookmark(String path);

  /// 用书签换回可访问的路径；书签失效或用户拒绝了访问时返回 null。
  Future<String?> resolveBookmark(String bookmark);

  Future<void> releaseAllBookmarks();

  /// 引擎还没连上时收到的「用 Muse 打开」文件。
  Future<List<String>> takePendingIncomingFiles();

  /// 新到来的文件（已经放进共享目录的 Imported 子目录）。
  Stream<List<String>> incomingFiles();
}

class MethodChannelNativeBridge implements NativeBridge {
  const MethodChannelNativeBridge();

  static const MethodChannel _methods = MethodChannel('muse/native');
  static const EventChannel _events = EventChannel('muse/incoming_files');

  @override
  Future<String?> saveBookmark(String path) async {
    return await _methods.invokeMethod<String>('saveBookmark', path);
  }

  @override
  Future<String?> resolveBookmark(String bookmark) async {
    return await _methods.invokeMethod<String>('resolveBookmark', bookmark);
  }

  @override
  Future<void> releaseAllBookmarks() async {
    await _methods.invokeMethod<void>('releaseAllBookmarks');
  }

  @override
  Future<List<String>> takePendingIncomingFiles() async {
    final raw = await _methods.invokeMethod<List<Object?>>(
      'takePendingIncomingFiles',
    );
    return [
      if (raw != null)
        for (final item in raw)
          if (item is String) item,
    ];
  }

  @override
  Stream<List<String>> incomingFiles() {
    return _events.receiveBroadcastStream().map(_toStringList);
  }
}

List<String> _toStringList(Object? event) {
  if (event is! List<Object?>) {
    return const [];
  }
  return [
    for (final item in event)
      if (item is String) item,
  ];
}
