# 进度与交接

更新时间：2026-12-11（M1、M2 的代码和 CI 已完成，M3 的来源接口与两类适配器已完成；待 TestFlight 凭据做真机验证，待看图评审）

## 里程碑状态

| # | 里程碑 | 状态 | 版本 | 验收 | 备注 |
|---|---|---|---|---|---|
| M0 | 骨架与 CI | CI 已通，TestFlight 待签名材料 | 0.0.1 | Checks / iOS 流水线绿；TestFlight 出现 0.0.1 | 缺 App Store Connect 的三个值 |
| M1 | 本地曲库 + 播放闭环 | 代码与 CI 已完成，待真机验证 | 0.1.0 | 真机后台播放与锁屏控制正常 | 四个页面与无障碍验收已过；版本号等真机验证后升到 0.1.0 |
| M2 | 电台与直播流 | 代码与 CI 已完成，待真机验证 | 0.2.0 | HLS 与 Icecast 可播可切 | 电台页截图已进证据库（等看图）；真机上 HLS 与 Icecast 的表现未验证 |
| M3 | Subsonic + Jellyfin | 进行中：来源接口与两类适配器已完成 | 0.3.0 | 两类服务器浏览、流播放、歌单与队列同步 | 下一块：服务器表与钥匙串、添加服务器的设置页、浏览界面、歌单同步、离线下载 |
| M4 | 歌词 + 网易云 + QQ | 未开始 | 0.4.0 | 搜索、播放、扫码登录、LRC/QRC/YRC | |
| M5 | 引擎 B（EQ / 频谱 / 响度） | 未开始 | 0.5.0 | XCTest 校准通过；真机 EQ 可听出差异 | |
| M6 | Last.fm + 元数据编辑 + 睡眠定时 | 未开始 | 0.6.0 | 写回后重扫一致 | |
| M7 | 酷狗 + 咪咕 + 酷我 | 未开始 | 0.7.0 | 与 M4 同标准 | 酷我先调研 |
| M8 | 打磨与上架材料 | 未开始 | 1.0.0 | 完成标准全满足 | |

## 当前进度

M0 的构建链路已打通（2026-12-11）：

- [x] Bootstrap：`flutter create` 生成的 iOS 工程已入库（AppDelegate 是隐式引擎模式并带 SceneDelegate；RunnerTests 用 Swift Testing）。
- [x] Checks：drift 代码生成与自动格式化（回推 main）、`flutter analyze --fatal-infos`、`flutter test`（5 分钟硬超时，用例打印 ▶/✓ 进度）、覆盖率门槛 80%（排除生成代码）。当前 140 个测试全过（含九个跑完整界面的用例、演示模式的四个画面、四条无障碍验收，以及 Subsonic 与 Jellyfin 两个适配器的二十八个用例），手写代码覆盖率 86.0%。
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

M1 已完成的部分（续）：

- 应用接线 `lib/app/`：启动时打开数据库、恢复文件夹访问权和上次的队列、接上系统媒体控制（`AppDependencies`）；Riverpod 提供者（曲库、文件夹、播放快照、扫描与文件夹操作）；go_router 路由（资料库 / 歌单 / 设置三个页签加一层全屏播放页）。
- 系统媒体控制 `lib/audio/media_session.dart`、`muse_audio_handler.dart`：锁屏与控制中心的播放、暂停、切歌、循环、随机、选队列项都转到播放控制器；队列快照在状态变化 3 秒后落库，冷启动恢复。
- 界面 `lib/features/`、`lib/widgets/`：资料库页（空状态说明三种导入方式、歌曲列表、添加文件夹、重新扫描、文件夹管理）、迷你播放条（顶部是真实进度）、全屏正在播放页（封面主导、背景取封面主色、进度条、随机 / 上一首 / 播放 / 下一首 / 循环）、队列（点选、拖动排序、移除、清空）。歌单与设置两页还是如实说明的占位。
- 主题 `lib/app/theme.dart`：强调色深色模式琥珀配深字 8.74:1、浅色模式深琥珀配白字 5.43:1；正文与次要文字的搭配都在 5:1 以上。
- 两个界面用例走通「空曲库 → 添加文件夹并扫描 → 点歌 → 迷你条 → 全屏播放页 → 循环 → 队列 → 收起」，并通过可点击目标有名字、文字对比度两条无障碍验收。

这一轮调试定下的规矩（都写进了项目记忆）：

- 界面测试全程留在模拟时间，异步操作用「启动后推进帧直到完成」来等待；同一个数据库不能横跨真实时间和模拟时间。
- 关闭资源时不等待订阅取消和广播流的关闭通知，只等待引擎释放。
- 图标按钮自带完整的语义节点；只给工具提示时，读屏软件念不出名字。
- 判断哪个测试卡住，靠带名字的同步标记，不靠日志里的全局计数；手机界面要先把测试视口设成手机尺寸。

这一轮补上的：

- 设置页不再是占位：关于与版本号、演示封面的来源（作者、许可、一句平实的许可说明、许可链接）、「查看开源许可」入口；封面的许可同时登记进系统的许可注册表。数据在 `assets/demo/credits.json`，与 `CREDITS.md` 对应。
- 已知缺口：系统的许可页是 Flutter 自带的英文界面，中文 App 里应当本地化，需要引入 flutter_localizations 并补中文文案，留到打磨时做。

## M2 电台与直播流

已完成的部分：

- 一台电台就是一首没有时长的曲目（`lib/domain/radio_station.dart`），播放、队列、锁屏控制沿用 M1 的链路；手动添加的电台用流地址的摘要当标识。
- 收藏表 `RadioStations`（`lib/data/db/tables.dart`），数据库升到第 2 版并带迁移：只存歌曲的旧版本升级后歌曲还在。这一步踩过一次：新表写了却没登记进 `@DriftDatabase(tables: […])`，生成器不会为它生成任何代码，所有引用都报「未定义」。加表要同时改三处：表类、表列表、迁移。
- 目录接口 `lib/data/radio/radio_browser_api.dart`：RadioBrowser，轮询域名不通时逐个换镜像并记住可用的那个；所有镜像都失败时给出说得清的原因。解析是纯函数，测试不联网。
- 电台页 `lib/features/radio/radio_page.dart`（底部第二个页签）：我的电台、搜索（浮动标签，占位只放补充提示）、按标签浏览（标签是检索词，按原文显示）；点一台电台就播；星标收藏，取消收藏可撤销；目录出错时说明原因并给「重试」，读屏能播报。
- 直播在全屏页显示「直播」而不是一条不会动的进度条，迷你条不画进度线。
- 演示模式有 `radio` 画面：两台收藏加 jazz 标签下三台虚构电台，目录是固定内容，截图可复现。

还没验证的：

- 真机上 just_audio 播 HLS 与 Icecast（含重定向、AAC 与 MP3）的实际表现，要等 TestFlight 凭据。
- RadioBrowser 各镜像的可达性与限流约定，只在模拟器上间接验证过解析，没有在真机网络上长时间用过。

## M3 Subsonic 与 Jellyfin

已完成的部分：

- 来源接口 `lib/domain/music_source.dart`：界面与播放器只认它，不认各家接口。远端曲目的 `coverPath` 存的是封面引用，要用来源的 `coverUri` 解析；播放地址在播放前才解析，因为可能带会过期的凭据。远端模型在 `lib/domain/library_models.dart`（专辑、艺人、歌单、搜索结果、账号信息、远端播放队列）。
- Jellyfin 适配器 `lib/data/providers/jellyfin_source.dart`：端点与字段按官方 OpenAPI（12.4.0）逐条核对过，和凭记忆的三处不同已改正：歌单列表没有专用端点要走通用查询；新建歌单的参数在查询串里并直接返回标识；移除歌单曲目用的是歌单条目标识，所以先按位置查出标识再删。浏览限定在用户的音乐库视图里（不把电影算进来）；播放地址是原文件直出、不转码，令牌放在请求头；封面是公开端点不需要令牌；续播按架构文档的规则，记当前曲目与进度，读其它设备的会话。登录与公共信息是静态方法，令牌只在内存里用。
- 两类接口的细节、差异与测试约定记在 `docs/notes/server-apis.md`。
- Subsonic 适配器 `lib/data/providers/subsonic_source.dart`：兼容 Navidrome 等。认证用「密码加随机盐」的摘要，密码不进地址、日志、异常和 `toString`；浏览（最近添加、分页、专辑详情、艺人、艺人的专辑）、搜索、歌单（列表、详情、新建、增删曲目）、播放地址与封面地址、播放队列的保存与读回。服务器的错误码翻成看得懂的中文；所有镜像都连不上、HTTP 出错、内容不是 JSON、连接被拒，各有说明。只有一条记录时有些实现写成对象而不是数组，解析时容错。

这一轮踩到的坑：

- iOS 流水线里归档与截图两个作业以「已取消」结束，作业的标注写着「作业多次尝试后仍未被 Runner 接管」并提示 macOS arm64 的容量限制：排了 15 分钟没拿到机器，被平台取消，不是构建问题。遇到这种取消就重跑失败的作业；模拟器构建与 XCTest 不受影响时，代码本身已经在那一步验证过。
- `Uri` 没有多值查询参数的入口（构造函数和 `replace` 都只有单值的 `queryParameters`）。一个键多个值（歌单里的多首歌）要自己拼查询串并逐项编码。
- `http.Response` 用字符串构造时按响应头里的字符集编码，没有声明就按 latin1，遇到中文直接抛异常。测试里的 JSON 响应要像真实服务器一样声明 UTF-8。
- 测试日志里找不到失败详情时，它在 CI 上传的产物 `coverage-and-test-log` 里的 `flutter-test.log`，不在作业日志尾部。
- 读取 JSON 时「先取外层对象、再取数组」的顺序不能反：把数组当对象去读会得到一个空对象，不报错，但音乐库识别会悄悄失效，浏览就不再限定在音乐库里。这种错静态检查抓不到，是适配器的用例抓到的。
- 分析器把信息级提示也当错误：映射字面量里「有值才带上这一项」要写成空值感知的映射项（`'键': ?值`），空的列表字面量在没有上下文类型时要标明类型。

还没做的：

- 服务器表（地址、用户名、类型）与钥匙串里存的密码，添加与编辑服务器的设置页，连接测试。
- 浏览服务器的界面（专辑、艺人、歌单）、把远端歌单同步到本地表、离线下载。
- 两类适配器都只在模拟数据上验证过，没有连过真实服务器；真实服务器（Navidrome 与 Jellyfin 各一台）的验证需要真机或至少能联网的环境。

M1 还差的三件事：

1. 真机验证：后台播放、锁屏控制、「用 Muse 打开」、文件 App 共享目录。需要 App Store Connect 的凭据走自动签名与 TestFlight（见下）。
2. 审美评审：命题、简报和五条设计决策已建在 `.aos/state.json`，证据库里有 12 份成品，覆盖手机（359×780）与平板（585×780，iPad Pro 13 英寸降采样）两种宽度，截图可复现（同一提交重跑逐字节一致）。交付门禁还缺两样，都要人看图：质量审判与验收结论。
   数值已经说明的事：两张手机全屏播放页的熵是 4.1 到 4.3，资料库页只有 1.9，「封面主导」在手机上成立。
   等你看图确认的三个疑点（都有数值依据，我没看图，不敢擅改）：
   - 手机深色全屏页：彩色占比 90%、平均饱和度 0.47，背景几乎完全被封面主色染满，可能不够「安静」。我倾向把背景往中性色收一些，让封面成为唯一的彩色重心。
   - 手机浅色全屏页：明暗反差 0.83，夜景封面压在浅底上可能显得很重。
   - 平板布局是手机的直接拉宽，没有专门设计：全屏页视觉重心在纵向 0.29 处，上方两个象限占 92%、下方各只占 4%，下半幅基本是空的（手机上重心在 0.42）；封面只占画面宽度约四成（手机上近九成）；资料库页留白 98%。平板深色页的彩色占比更到了 97%。候选方向：全屏页改成封面与信息左右分栏、封面按画面高度取尺寸；资料库改成专辑网格；背景色向中性色混合。
3. 验证通过后把版本号升到 0.1.0。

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
