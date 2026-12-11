# 架构

本文是实施的依据。跨会话接手时先读 `PROGRESS.md`，再读本文。

## 1. 约束

- iOS 15.0+ 首发；Flutter 3.50.3 / Dart 3.14.3。
- 开发机没有 Dart 与 Xcode：编译、测试、截图、签名全部在 GitHub Actions。
- 单 Flutter 包，严格分层；原生调用只经 pigeon 接口。
- 只用两种代码生成：drift（数据库）与 pigeon（通道），生成物提交仓库。

## 2. 目录与依赖方向

```
lib/
  app/          入口、go_router、主题、国际化（简中 + 英）
  core/         Result、日志、时钟、配置
  domain/       实体与仓库接口（纯 Dart，不 import Flutter）
  data/
    db/         drift 表、DAO、迁移
    library/    文件扫描、标签解析器、封面提取与缓存（LRU 512MB）
    providers/  MusicSource 适配器
    lyrics/     LRC 解析、LRCLIB、各平台歌词接口
    scrobble/   Last.fm 与离线队列
    sync/       队列 / 歌单 / 续播同步
    settings/   shared_preferences + flutter_secure_storage
  audio/        AudioBackend 接口、引擎 A、引擎 B、PlayerController
  platform/     pigeon 接口封装
  features/     library / search / playlists / now_playing / lyrics / queue / eq / settings
ios/Runner/     AppDelegate、Info.plist、PrivacyInfo.xcprivacy、原生引擎与桥接
ios/RunnerTests/ XCTest
test/           Dart 单测与 widget 测试
integration_test/ 模拟器流程与截图
pigeons/        pigeon 接口定义
server/         在线 API 的 docker-compose（可选自建）
```

依赖方向：`features → audio / data → domain → core`。

## 3. 核心接口

```dart
abstract interface class MusicSource {
  String get id;
  SourceKind get kind; // local | subsonic | jellyfin | online | radio
  Future<Page<Track>> search(SearchQuery q, Cursor? c);
  Future<Playable> resolvePlayable(TrackRef r); // 播放前实时解析 URI、headers、过期时间
  Future<List<Playlist>> listPlaylists();
  Future<Playlist> createPlaylist(String name, List<TrackRef> items);
  Future<void> updatePlaylist(String remoteId, {String? name, List<TrackRef>? items});
  Future<Lyrics?> lyrics(TrackRef r);
}

abstract interface class AudioBackend {
  Future<void> load(Playable p, {Playable? preloadedNext});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> setSpeed(double rate);
  Future<void> setEq(List<double> bands); // 仅引擎 B 生效
  Future<void> setGainDb(double db);
  Stream<PlaybackState> get state;
  Stream<Float32List>? get spectrum; // 仅引擎 B
  Stream<BackendEvent> get events; // ended | error
}
```

pigeon 接口 `NativeAudio`：`load(url, headers)`、`play`、`pause`、`seek`、`scheduleNext`、`setEq(bands)`、`setGainDb`、`setSpeed`、`startSpectrum(bool)`；事件通道 `muse/native_audio/events`、`muse/spectrum`（64 bins，30 fps）。

## 4. 播放状态机（PlayerController）

- 状态：idle → loading → ready(playing | paused) → completed | error。
- 循环：off / all / one；随机用洗牌袋，一轮内不重复。
- `ended`：one → 回到 0 播放；all → 下一首；off 且到队尾 → completed。
- `prev`：进度大于 3 秒回到开头，否则上一首（设置可关）。
- 持久化：队列与位置每 5 秒及状态变化时写 `queue_snapshot`，冷启动恢复。
- Scrobble：累计播放达到 min(30 秒, 50%) 入队。
- 中断（来电）暂停；路由变化（拔耳机）暂停（可关）。
- Gapless：引擎 B 用 `scheduleFile` 预排；引擎 A 用 `addAudioSource` 预排；不做样本级无缝。

## 5. 引擎选择

- 引擎 A：`just_audio` + `audio_service`，默认路径，负责后台、锁屏、AirPlay、HLS、Icecast。
- 引擎 B：自写 Swift `AVAudioEngine`（`AVAudioPlayerNode` + `AVAudioUnitEQ` + `AVAudioUnitTimePitch` + mixer tap）。
- `load` 时决定：iOS 且（EQ 或响度或频谱开启）且曲目为本地或已完整缓存文件 → B，否则 A。运行中改设置从下一首生效。
- 引擎 B 报错 → 自动回退 A，并提示「均衡器暂不可用」。
- 响度均衡目标 −14 LUFS；引擎 A 只做衰减（`setVolume`），引擎 B 增益并做 true-peak 限幅。

## 6. 数据模型（drift）

`sources`、`tracks`、`albums`、`artists`、`playlists`、`playlist_items`、`play_history`、`lyrics_cache`、`scrobble_queue`、`eq_presets`、`tag_overrides`、`sync_state`、`queue_snapshot`。

`tracks` 关键列：`source_kind`、`remote_id`、`path_uri`、`mtime`、`duration_ms`、`replaygain_lufs`、`replaygain_peak`、`lyrics_cached`、`cover_path`。

## 7. 同步规则

- Subsonic：`savePlayQueue(id*, current, position)` 节流 15 秒 + 进后台 + 手动；前台时 `getPlayQueue`，远端 5 分钟内更新且与本地不同则询问「在其它设备继续？」。非服务器曲目以占位跳过。
- Jellyfin：歌单 `POST /Playlists`、`/Playlists/{id}`、`/Items`、`/Items/{id}/Move`；续播 `POST /UserItems/{id}/UserData`；接续用 `GET /Sessions` 读其它设备正在播放。
- 歌单冲突：比较远端 `changed` 与本地 `updated_at`，新者胜；本地编辑为增删源，拉取时按位置重排。

## 8. iOS 工程配置

- `Info.plist`：`UIBackgroundModes: audio`、`UIFileSharingEnabled`、`LSSupportsOpeningDocumentsInPlace`、`CFBundleDocumentTypes(audio/*)`、`NSLocalNetworkUsageDescription`、`NSAppTransportSecurity { NSAllowsArbitraryLoads, NSAllowsLocalNetworking }`。
- `PrivacyInfo.xcprivacy`：UserDefaults、文件时间戳、磁盘空间三类 Required Reason API。
- `AVAudioSession` 类别 playback。
- 本地文件夹访问：自写 `FolderBookmarkStore`（security-scoped bookmark）；「用 Muse 打开」经 AppDelegate → `IncomingFiles` 通道。

## 9. 视觉方向

- 命题：面向在通勤与夜间戴耳机听歌的中文用户，完成找歌、播放、看歌词时呈现安静、专注、封面主导的沉浸感，通过大面积真实封面、单一强调色、以封面放大为标志动作的紧凑态展开、真实波形进度条表达。
- 标志性动作：迷你条的小封面原地长成全屏播放页的大封面（380 ms，`Cubic(0.2, 0.8, 0.2, 1)`）；正在播放页背景由封面取色，其余页面保持中性色。
- 非目标：玻璃拟态 / 发光 / 频谱墙；多色渐变与卡片堆叠；仿系统样式的模板脸；首屏推荐算法流。
- 每个主要页面走 aesthetics-os 闭环：`aos_init → propose → decide → brief →` CI 两种宽度截图 → `evidence → measure → critique → verdict → delivery_gate`。
