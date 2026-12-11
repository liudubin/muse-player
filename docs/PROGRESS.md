# 进度与交接

更新时间：2026-12-11（M1 进行中：数据层、原生桥接、播放核心已完成，下一步接 Riverpod、锁屏控制与界面）

## 里程碑状态

| # | 里程碑 | 状态 | 版本 | 验收 | 备注 |
|---|---|---|---|---|---|
| M0 | 骨架与 CI | CI 已通，TestFlight 待签名材料 | 0.0.1 | Checks / iOS 流水线绿；TestFlight 出现 0.0.1 | 缺 App Store Connect 的三个值 |
| M1 | 本地曲库 + 播放闭环 | 进行中 | 0.1.0 | 真机后台播放与锁屏控制正常 | 解析、队列、实体、数据库已完成 |
| M2 | 电台与直播流 | 未开始 | 0.2.0 | HLS 与 Icecast 可播可切 | |
| M3 | Subsonic + Jellyfin | 未开始 | 0.3.0 | 两类服务器浏览、流播放、歌单与队列同步 | |
| M4 | 歌词 + 网易云 + QQ | 未开始 | 0.4.0 | 搜索、播放、扫码登录、LRC/QRC/YRC | |
| M5 | 引擎 B（EQ / 频谱 / 响度） | 未开始 | 0.5.0 | XCTest 校准通过；真机 EQ 可听出差异 | |
| M6 | Last.fm + 元数据编辑 + 睡眠定时 | 未开始 | 0.6.0 | 写回后重扫一致 | |
| M7 | 酷狗 + 咪咕 + 酷我 | 未开始 | 0.7.0 | 与 M4 同标准 | 酷我先调研 |
| M8 | 打磨与上架材料 | 未开始 | 1.0.0 | 完成标准全满足 | |

## 当前进度

M0 的构建链路已打通（2026-12-11）：

- [x] Bootstrap：`flutter create` 生成的 iOS 工程已入库（AppDelegate 是隐式引擎模式并带 SceneDelegate；RunnerTests 用 Swift Testing）。
- [x] Checks：drift 代码生成与自动格式化（回推 main）、`flutter analyze --fatal-infos`、`flutter test`（5 分钟硬超时，用例打印 ▶/✓ 进度）、覆盖率门槛 80%（排除生成代码）。当前 66 个测试全过，手写代码覆盖率 84.4%。
- [x] iOS：环境探测、模拟器构建 + XCTest、截图证据（推送到 `evidence` 分支）、未签名归档（`flutter build ios --no-codesign` 加 `tool/make_xcarchive.py` 组装，可在 Xcode Organizer 里重签）。五个作业已全绿，原生桥接、隐私清单与 just_audio 都通过了 release 归档构建。
- [ ] 配好 App Store Connect API Key 后走自动签名并上传 TestFlight（`ios.yml` 已写好，缺三个值）。

M1 已完成的部分（都有单测）：

- 标签解析 `lib/data/library/audio_metadata.dart`：ID3v2.2 / 2.3 / 2.4（扩展头、页脚、四种文本编码、APIC）、FLAC、MP4 / M4A（含 esds 的码率与采样率）、无标签 MPEG 帧的时长估算。黄金样本由 `tool/make_fixtures.py` 生成并经 mutagen 独立核对。
- 队列状态机 `lib/audio/play_queue.dart`：顺序、列表循环、单曲循环、随机（当前曲目排首位的洗牌袋）、增删移、上一首语义。
- 领域实体 `lib/domain/track.dart` 与数据库 `lib/data/db/`（drift：文件夹、曲目、歌单、播放历史、队列快照；生成物由 CI 产出并回推）。

M1 已完成（续）：

- 扫描入库 `lib/data/library/`：`scan_planner`（新增、大小或修改时间变化、消失的判定，修改时间精确到秒）、`library_scanner`（解析、封面按曲目标识的摘要落盘、首次入库时间保留）、`library_manager`（内置 Imported 文件夹、用户选的文件夹存 security-scoped bookmark、启动时恢复访问权、失效的文件夹保持不可访问、移除文件夹连带清理、转发「用 Muse 打开」的文件）。
- 原生桥接 `ios/Runner/MuseNative.swift`：方法通道 `muse/native`（saveBookmark / resolveBookmark / releaseAllBookmarks / takePendingIncomingFiles）与事件通道 `muse/incoming_files`；`SceneDelegate` 截下文件 URL 交给它，其余 URL 才转给 Flutter；`Info.plist` 已加后台音频、文件共享与原地打开、文档类型、本地网络与传输安全；`PrivacyInfo.xcprivacy` 已加。新增的 Swift 与资源都登记进了 `project.pbxproj`。
- 播放核心 `lib/audio/`：`AudioBackend` 抽象、`PlayerController`（队列、循环、随机以重新下发洗牌后的列表实现、上一首语义、状态快照、冷启动快照编解码；用假引擎单测），`JustAudioBackend`（引擎 A，已随 release 归档构建验证能编译，实际播放行为要等 TestFlight）。

M1 接下来：

1. 用 Riverpod 把曲库管理器、播放控制器、数据库接起来（`lib/app/`），`audio_service` 的 `BaseAudioHandler` 把锁屏与控制中心的操作转到控制器。
2. 界面：资料库页（歌曲 / 专辑 / 歌手 / 文件夹、添加文件夹、扫描进度）、迷你播放条、正在播放页（紧凑态展开）、队列页。
3. 每个主要页面走审美闭环：截图由 iOS 流水线推到 `evidence` 分支，数值测量用本机工具，看图判质量交给用户。

## 需要用户提供

1. App Store Connect：新建 App 记录（Bundle ID `com.liudubin.museplayer`，显示名「Muse」），生成 Admin 角色 API Key，然后在仓库 Settings → Secrets and variables → Actions 添加 Secret `APPSTORE_API_PRIVATE_KEY`，以及 Variables `APPSTORE_ISSUER_ID`、`APPSTORE_API_KEY_ID`、`APPLE_TEAM_ID`。
2. 审美评审：当前驱动开发的模型不支持图像输入，界面截图需要你过目（见交接说明）。
3. 带 workflow 权限的令牌已提供，存放在本机 `~/.config/muse/gh_token`。它的权限比需要的大，建议事后换成只含 `repo` 与 `workflow` 的细粒度令牌，或吊销重发。

## 交接说明

- 本机没有 Dart 与 Xcode：一切验证看 CI 日志。本机 git 不支持 rebase 与 `checkout --ours`；推送用 `~/.config/muse/push.sh`（先合并再推送，冲突时停下）。
- 本机工具都在 `~/.config/muse/`：`ci.py`（runs / wait / jobs / log）、`check_workflows.py`（提交前必跑）、`brace_ifs.py`（给 if 补花括号）、`ref_audio_metadata.py`（解析器的 Python 对照模型）。
- CI 会往 main 回推两类提交：Checks 的代码生成与格式化、iOS 的环境探测（内容变化时）；截图证据推到 `evidence` 分支。推送前先同步。
- 写 Dart 的纪律（每条都踩过）：`package:flutter/material.dart` 已整体弃用，界面用 `package:material_ui/material_ui.dart`；多行 `if` 一律带花括号；`switch` 的 `case` 后面不要直接写记录赋值；自定义查询方法不要与 drift 生成的表访问器同名；测试里 drift 与 matcher 的 `isNull` 会冲突，用 `show` 限定导入；生成代码不计入覆盖率。
- 当前驱动开发的模型不支持图像输入：看图判质量由用户或支持图像的模型执行，数值测量由本机工具做；没有看图只能写「技术通过，审美暂定」。
- 架构与规则见 `docs/architecture.md`；音频与状态管理包的 API 见 `docs/notes/`。
