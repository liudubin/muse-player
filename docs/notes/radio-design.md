# 电台直播流（M2）设计笔记

状态：设计稿，未实现。实现前先核对各包的确切 API，写进 `docs/notes/`。

## 目标与验收

- HLS（m3u8）与 Icecast（HTTP 音频流，AAC 或 MP3）都能播、能切台，切台到出声要快。
- 能从公开的电台目录浏览与搜索，能收藏，收藏在冷启动后还在。
- 后台播放与锁屏控制沿用 M1 的 audio_service 链路，不另起一套。
- 验收：CI 全绿加 TestFlight；电台页经审美闭环。

## 复用现有管线

电台就是一首没有时长的曲目：`Track(kind: radio, value: 电台标识, title: 电台名, artist: 标签或国家, duration: null, location: 流地址)`。
`PlayerController`、队列、快照、系统媒体控制都不需要改。

- `Playable.location` 就是流地址，just_audio 原生支持 HLS 与 Icecast。
- 没有时长：进度条在 `duration == null` 时显示为直播状态（「直播」字样，不显示时间码）。这一条 M1 的全屏页还没处理，M2 要补。
- 冷启动恢复队列时电台也在里面；流地址失效时跳到下一首并提示。

## 目录数据源

RadioBrowser 是社区维护的公开电台目录，有一组镜像，任意一个都能用，需要轮换与失败重试。

- 搜索：`GET /json/stations/search?name=<关键词>&limit=<n>&hidebroken=true`
- 按标签或国家浏览：`GET /json/stations/search?tag=<标签>&order=clickcount&reverse=true&limit=<n>`
- 热门：`GET /json/stations/search?order=clickcount&reverse=true&limit=<n>`
- 取单个：`GET /json/stations/byuuid?uuids=<uuid>`
- 镜像列表：`GET /json/servers`（返回带 `ip`、`name` 的数组），启动时挑一个能连通的并记住。

返回字段里要用到的：`stationuuid`、`name`、`url`、`url_resolved`（真正可播的地址，优先用它）、`homepage`、`favicon`、`tags`（逗号分隔）、`country`、`countrycode`、`bitcode`（码率，可为 0）、`codec`、`clickcount`、`votes`。

新增依赖：`http`（M3 的 Subsonic 与 Jellyfin 也要用）。网络层写成一个小的 `RadioBrowserApi`，构造函数接收 `http.Client`，测试用 `MockClient`。

## 存储

新增 drift 表 `RadioStations`（收藏）：

| 列 | 类型 | 说明 |
|---|---|---|
| `uuid` | text，主键 | RadioBrowser 的 `stationuuid`；手动添加的电台用地址的摘要 |
| `name` | text | |
| `streamUrl` | text | 优先 `url_resolved` |
| `homepage` | text，可空 | |
| `favicon` | text，可空 | |
| `tags` | text | 逗号分隔 |
| `country` | text，可空 | |
| `codec` | text，可空 | |
| `bitrate` | int，可空 | kbps |
| `addedAt` | datetime | |
| `sortOrder` | int | 手动排序用 |

改表要升 schema 版本并写迁移；`database.g.dart` 由 CI 重新生成并回推。

## 界面

底部导航从三个页签变成四个：资料库、电台、歌单、设置（和已定的视觉方向一致）。

电台页从上到下：

1. 「我的电台」：收藏的电台，网格或列表，长按可排序与移除。
2. 「按标签浏览」：横向滚动的标签（新闻、音乐、爵士、粤语……），点一个出该标签的热门电台。
3. 搜索：按名字搜目录，结果可直接播或收藏。

点击电台即播放并把它设为当前曲目；迷你条显示电台名与标签。封面用 `favicon`，没有就占位。网络图片需要缓存（M3 的封面也用得上），到时统一选一个图片缓存方案。

文案按文案规范：按钮写动词（「收藏这台电台」「停止播放」），空状态说明下一步（「还没有收藏的电台。去浏览或搜索，找到后点右侧的收藏。」）。

## 需要先验证的事

- just_audio 0.10.6 在 iOS 上播 Icecast（含重定向与 `content-type: audio/aac`）与 HLS 的实际表现，需要真机。
- RadioBrowser 各镜像的可达性与限流约定（官方要求设置合理的 User-Agent，带联系方式）。
- 没有时长的曲目在全屏页与锁屏上的呈现。

## 不在 M2 里

- 节目单（EPG）、录音、定时开关。
- 电台的离线缓存（直播流没有意义）。
