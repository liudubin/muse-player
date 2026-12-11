# 状态、路由、存储类包的 API 笔记

编码前的依据。来源：pub 归档内的 CHANGELOG / README / 源码与 riverpod.dev 的 3.0 说明页（2026-12-11 抓取）。对应版本：`flutter_riverpod 3.5.0`、`go_router 18.2.0`、`drift 2.36.0`、`drift_flutter 0.3.1`、`file_picker 13.6.1`、`flutter_secure_storage 11.2.0`。

## Riverpod 3.5

来自 3.0 说明页的硬性变化：

- `StateProvider`、`StateNotifierProvider`、`ChangeNotifierProvider` 移到 `package:flutter_riverpod/legacy.dart`，不推荐使用。本项目统一用 `Notifier` / `AsyncNotifier`。
- AutoDispose 与 family 的接口统一：只有 `Notifier<T>` / `AsyncNotifier<T>` / `StreamNotifier<T>`；写法是 `NotifierProvider.autoDispose<MyNotifier, State>(MyNotifier.new)`、`NotifierProvider.family<MyNotifier, State, Arg>(MyNotifier.new)`，family 的参数通过 notifier 的构造函数传入。
- `Ref` 统一且无泛型：`Ref ref`。`ref.mounted` 可判断 provider 在 `await` 之后是否还活着；对已释放的 `Ref` / `Notifier` 操作会抛错。
- `ref.listen(provider, (previous, next) {...})` 返回订阅，可 `pause()` / `resume()`，可选 `weak: true`。`ref.onDispose(callback)` 返回移除函数。
- 通知过滤统一用 `==`：状态类不覆写 `==` 就总是通知；覆写 `==` 必须是真正的值相等。
- provider 抛出的异常在被读取时包成 `ProviderException`；`AsyncValue.error`、`ref.listen` 的 `onError`、观察者拿到的仍是原始异常。
- 不可见 widget 里的 `ref.listen` 会被暂停；只被暂停的 provider 使用的 provider 也会暂停。
- `AsyncValue` 是 sealed 类型，可穷尽 `switch (value) { case AsyncData(): ... case AsyncError(): ... case AsyncLoading(): ... }`；`valueOrNull` 改名为 `value`；`AsyncLoading(progress: 0.5)` 可带进度。
- 测试工具：`ProviderContainer.test()`、`NotifierProvider.overrideWithBuild`、`WidgetTester.container`。

本项目约定：

```dart
class LibraryNotifier extends AsyncNotifier<List<Track>> {
  @override
  Future<List<Track>> build() => ref.watch(libraryRepositoryProvider).load();
}

final libraryProvider =
    AsyncNotifierProvider<LibraryNotifier, List<Track>>(LibraryNotifier.new);

class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(libraryProvider);
    return tracks.when(data: ..., error: ..., loading: ...);
  }
}
```

播放器这类长生命周期状态用普通 `Notifier`（不 autoDispose）。

## go_router 18.2

大版本变化：15.0 起 URL 大小写敏感（`caseSensitive` 默认 true）；16.0 改了 `GoRouteData` 的类型安全路由；17.0 起 `ShellRoute` 的导航默认通知根观察者（可用 `notifyRootObserver` 关闭）；18.0 迁移到 `material_ui` / `cupertino_ui`，最低 Flutter 3.44。

手写路由的写法不变：`GoRouter(routes:, initialLocation:, errorBuilder:, refreshListenable:)`、`GoRoute(path:, name:, builder:, routes:)`、`StatefulShellRoute.indexedStack(builder:, branches:)`、`context.go / push / pop`。本项目用手写路由，不用代码生成的类型安全路由。

## drift 2.36 与 drift_flutter 0.3.1

没有影响本项目的破坏性变更（2.32 起依赖 `sqlite3` 3.x）。写法：

```dart
@DriftDatabase(tables: [Tracks, Playlists, PlaylistItems], daos: [...])
class MuseDatabase extends _$MuseDatabase {
  MuseDatabase() : super(driftDatabase(name: 'muse'));

  @override
  int get schemaVersion => 1;
}
```

表用 `Table` 子类加列 getter，查询用 `select(..).get()` / `.watch()`；生成物 `*.g.dart` 提交仓库。

## file_picker 13.6

12.0 起是联邦插件（iOS / macOS 由 `file_picker_darwin` 实现），13.0 移除了 12.0 弃用的参数。入口是顶层静态方法，不再是 `FilePicker.platform`：

```dart
PlatformFile? file = await FilePicker.pickFile();
List<PlatformFile> files = await FilePicker.pickFiles(
  type: FileType.custom,
  allowedExtensions: ['mp3', 'm4a', 'aac', 'wav', 'aiff', 'flac', 'caf'],
);
String? dirPath = await FilePicker.getDirectoryPath();   // iOS 可用
Uri? dirUri = await FilePicker.pickDirectory();           // iOS 可用，返回 file URI
```

- `pickFiles` 多选是默认行为，返回 `List<PlatformFile>`（取消时为空列表）；`pickFile` 返回 `PlatformFile?`。
- `PlatformFile`：`name`、`extension`、`uri`、`path`（仅 file URI 时非空）、`length()`（`Future<int?>`）、`lengthSync()`、`readAsBytes()`、`readAsByteStream()`。
- iOS / macOS 专属参数走 `darwinOptions: DarwinOptions(...)`。
- `file_picker_darwin` 2.7.0 不保存 security-scoped bookmark，持久访问文件夹要靠自写的 `FolderBookmarkStore`。

## flutter_secure_storage 11.2

读写接口未变，iOS 没有破坏性变更（11.0 移除的是 Android 旧算法）：

```dart
const storage = FlutterSecureStorage();
await storage.write(key: 'subsonic.password', value: secret, iOptions: const IOSOptions());
final secret = await storage.read(key: 'subsonic.password');
await storage.delete(key: 'subsonic.password');
```

iOS 与 macOS 的选项类型是 `IOSOptions`（`AppleOptions` 的子类），参数名 `iOptions`；Android 是 `AndroidOptions` / `aOptions`。

## 已确认：Material 的 import

Flutter 3.47 起整个 `package:flutter/material.dart` 库标记为弃用（3.50.3 的 `flutter analyze` 会报 info，`--fatal-infos` 下直接失败）。界面文件统一写：

```dart
import 'package:material_ui/material_ui.dart';
```

`material_ui` 是 Flutter 官方发在 pub 上的包（1.13.0 起，要求 Dart ^3.13、Flutter >= 3.47），需要写进 pubspec；它的入口与原 `material.dart` 内容一致，并同时导出 `package:flutter/widgets.dart`。Cupertino 同理用 `package:cupertino_ui/cupertino_ui.dart`。`flutter_test` 的 widget 测试照常 `import 'package:flutter_test/flutter_test.dart'`。
