import 'dart:async';

import 'package:muse_player/platform/native_bridge.dart';

class FakeBridge implements NativeBridge {
  String? bookmarkResult = 'bm';
  final resolved = <String, String?>{};
  bool released = false;
  List<String> pending = [];
  final events = StreamController<List<String>>.broadcast();

  @override
  Future<String?> saveBookmark(String path) async => bookmarkResult;

  @override
  Future<String?> resolveBookmark(String bookmark) async => resolved[bookmark];

  @override
  Future<void> releaseAllBookmarks() async {
    released = true;
  }

  @override
  Future<List<String>> takePendingIncomingFiles() async {
    final taken = pending;
    pending = [];
    return taken;
  }

  @override
  Stream<List<String>> incomingFiles() => events.stream;
}

