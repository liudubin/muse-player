# 音频包 API 笔记

编码前的依据。来源：`audio_service` 的 `minor` 分支与 `just_audio` 的 `master` 分支源码（2026-12-11 抓取），对应 pub 版本 `audio_service 0.18.19`、`just_audio 0.10.6`。0.18.x 线没有破坏性变更，只有修复与 SwiftPM 支持。

## audio_service 0.18.19

### 初始化

```dart
final handler = await AudioService.init(
  builder: () => MuseAudioHandler(),
  config: const AudioServiceConfig(
    androidNotificationChannelId: 'com.liudubin.museplayer.channel.audio',
    androidNotificationChannelName: 'Muse 播放',
  ),
);
runApp(AudioServiceWidget(child: MuseApp(handler: handler)));
```

服务在 handler 进入 playing 状态时自动启动，不再有 `AudioService.start`（已弃用）。

### handler

继承 `BaseAudioHandler`，状态是 `BehaviorSubject`，用 `.add()` 更新、`.value` 读取：

| 成员 | 类型 | 用途 |
|---|---|---|
| `playbackState` | `BehaviorSubject<PlaybackState>` | 已用 `PlaybackState()` 播种 |
| `queue` | `BehaviorSubject<List<MediaItem>>` | 已用空列表播种 |
| `mediaItem` | `BehaviorSubject<MediaItem?>` | 已用 null 播种 |
| `queueTitle` | `BehaviorSubject<String>` | |
| `customState` | `BehaviorSubject<dynamic>` | 给 UI 的自定义状态 |
| `customEvent` | `PublishSubject<dynamic>` | 自定义事件 |

`AudioService.setMediaItem` / `setQueue` / `updateQueue` / `setState` 等静态方法全部标注 `@Deprecated`，一律改用 handler 的成员。

可覆写的方法（默认空实现，`click` 与 `stop` 有默认行为）：

`play`、`pause`、`stop`、`seek(Duration)`、`skipToNext`、`skipToPrevious`、`skipToQueueItem(int)`、`fastForward`、`rewind`、`click([MediaButton])`、`setSpeed(double)`、`setRepeatMode(AudioServiceRepeatMode)`、`setShuffleMode(AudioServiceShuffleMode)`、`prepare`、`playFromMediaId(String, [Map])`、`playFromSearch`、`playFromUri`、`playMediaItem(MediaItem)`、`addQueueItem`、`addQueueItems`、`insertQueueItem(int, MediaItem)`、`removeQueueItem`、`updateQueue(List<MediaItem>)`、`updateMediaItem(MediaItem)`、`onTaskRemoved`、`onNotificationDeleted`。

- `click`：`MediaButton.media` 按 playing 取反 play / pause，`next` / `previous` 转发到 skipToNext / skipToPrevious。
- `stop`：默认把 processingState 置为 idle（通知随之消失）。

### 类型

```dart
PlaybackState({
  AudioProcessingState processingState = AudioProcessingState.idle,
  bool playing = false,
  List<MediaControl> controls = const [],
  List<int>? androidCompactActionIndices,        // 最多 3 个
  Set<MediaAction> systemActions = const {},
  Duration updatePosition = Duration.zero,
  Duration bufferedPosition = Duration.zero,
  double speed = 1.0,
  DateTime? updateTime,
  int? errorCode,
  String? errorMessage,
  AudioServiceRepeatMode repeatMode = AudioServiceRepeatMode.none,
  AudioServiceShuffleMode shuffleMode = AudioServiceShuffleMode.none,
  bool captioningEnabled = false,
  int? queueIndex,
})
```

- `copyWith` 会把 `updateTime` 设为现在、`updatePosition` 设为当前推算位置；`errorCode` / `errorMessage` 在非 error 状态下清空。
- `AudioProcessingState { idle, loading, buffering, ready, completed, error }`。

```dart
const MediaItem({
  required String id,
  required String title,
  String? album, String? artist, String? genre,
  Duration? duration,
  Uri? artUri, Map<String, String>? artHeaders,
  bool playable = true,
  String? displayTitle, String? displaySubtitle, String? displayDescription,
  Rating? rating, bool? isLive,
  Map<String, dynamic>? extras,
})
```

`MediaItem` 的相等性只看 `id`，所以 `id` 用稳定的曲目键（来源 + 远端 id 或路径）。

### iOS 配置

`Info.plist` 里加 `UIBackgroundModes` 含 `audio`。后台只保证在播放时存活：曲间等待不要用空闲计时器，否则进程可能被回收。

## just_audio 0.10.6

### 构造

```dart
AudioPlayer({
  String? userAgent,
  bool handleInterruptions = true,
  bool androidApplyAudioAttributes = true,
  bool handleAudioSessionActivation = true,
  AudioLoadConfiguration? audioLoadConfiguration,
  AudioPipeline? audioPipeline,
  AndroidAudioOffloadPreferences? androidAudioOffloadPreferences,
  bool useProxyForRequestHeaders = true,
  bool useLazyPreparation = true,
  ShuffleOrder? shuffleOrder,
  int maxSkipsOnError = 0,
})
```

### 队列

```dart
Future<Duration?> setAudioSources(List<AudioSource> sources, {bool preload = true, int? initialIndex, Duration? initialPosition, ShuffleOrder? shuffleOrder});
Future<Duration?> setAudioSource(AudioSource source, {bool preload = true, int? initialIndex, Duration? initialPosition});
Future<void> addAudioSource(AudioSource source);      // 追加到末尾
Future<void> removeAudioSourceAt(int index);
Future<void> moveAudioSource(int currentIndex, int newIndex);
Future<void> clearAudioSources();
Future<void> seek(Duration? position, {int? index});
```

队列由 just_audio 自己维护（内部是 `ConcatenatingAudioSource`），我们自己的队列状态机在 `PlayerController`，两边按 `tag` 对齐。

### 音频源

```dart
AudioSource.uri(Uri uri, {Map<String, String>? headers, dynamic tag});
AudioSource.file(String filePath, {dynamic tag});
ProgressiveAudioSource(Uri uri, {Map<String, String>? headers, dynamic tag, Duration? duration, ProgressiveAudioSourceOptions? options});
ConcatenatingAudioSource({required List<AudioSource> children, bool useLazyPreparation = true, ShuffleOrder? shuffleOrder});
LockCachingAudioSource(Uri uri, {Map<String, String>? headers, File? cacheFile, dynamic tag});   // experimental
```

- 带 `headers` 的请求在非 Web 平台经本地 HTTP 代理转发（`useProxyForRequestHeaders`）。
- `LockCachingAudioSource` 边播边把文件写到 `cacheFile`，用于「已完整缓存文件」的判定与引擎 B 接管。
- `StreamAudioSource`（experimental）子类实现 `Future<StreamAudioResponse> request([int? start, int? end])`，响应字段：`rangeRequestsSupported`、`sourceLength`、`contentLength`、`offset`、`stream`、`contentType`。

### 控制与状态

```dart
Future<void> play(); pause(); stop();
Future<void> setVolume(double volume);
Future<void> setSpeed(double speed);
Future<void> setLoopMode(LoopMode mode);                       // LoopMode { off, one, all }
Future<void> setShuffleOrderEnabled(bool enabled);
Future<void> setSkipSilenceEnabled(bool enabled);
Future<void> setCanUseNetworkResourcesForLiveStreamingWhilePaused(bool enabled);
```

| 流 | 类型 |
|---|---|
| `positionStream` | `Stream<Duration>` |
| `bufferedPositionStream` | `Stream<Duration>` |
| `durationStream` | `Stream<Duration?>` |
| `currentIndexStream` | `Stream<int?>` |
| `playerStateStream` | `Stream<PlayerState>`（`playing`、`processingState`） |
| `processingStateStream` | `Stream<ProcessingState>` |
| `sequenceStateStream` | `Stream<SequenceState>`（`sequence`、`currentIndex`、`shuffleMode`、`loopMode`） |
| `playbackEventStream` | `Stream<PlaybackEvent>` |
| `icyMetadataStream` | `Stream<IcyMetadata?>` |
| `errorStream` | `Stream<PlayerException>` |

`ProcessingState { idle, loading, buffering, ready, completed }`。

### 已知限制

- 均衡器与响度增强只在 Android（`AudioPipeline`），iOS 没有对应能力。
- 0.10.6 没有 `interruptionEventStream`，中断由 `handleInterruptions = true` 自动处理。
