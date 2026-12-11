# 进度与交接

更新时间：2026-12-11

## 里程碑状态

| # | 里程碑 | 状态 | 版本 | 验收 | 备注 |
|---|---|---|---|---|---|
| M0 | 骨架与 CI | 进行中 | 0.0.1 | Checks / iOS 流水线绿；TestFlight 出现 0.0.1 | 工作流文件推送受阻，见下 |
| M1 | 本地曲库 + 播放闭环 | 未开始 | 0.1.0 | 真机后台播放与锁屏控制正常 | 引擎 A |
| M2 | 电台与直播流 | 未开始 | 0.2.0 | HLS 与 Icecast 可播可切 | |
| M3 | Subsonic + Jellyfin | 未开始 | 0.3.0 | 两类服务器浏览、流播放、歌单与队列同步 | |
| M4 | 歌词 + 网易云 + QQ | 未开始 | 0.4.0 | 搜索、播放、扫码登录、LRC/QRC/YRC | |
| M5 | 引擎 B（EQ / 频谱 / 响度） | 未开始 | 0.5.0 | XCTest 校准通过；真机 EQ 可听出差异 | |
| M6 | Last.fm + 元数据编辑 + 睡眠定时 | 未开始 | 0.6.0 | 写回后重扫一致 | |
| M7 | 酷狗 + 咪咕 + 酷我 | 未开始 | 0.7.0 | 与 M4 同标准 | 酷我先调研 |
| M8 | 打磨与上架材料 | 未开始 | 1.0.0 | 完成标准全满足 | |

## 当前焦点（M0）

- [x] 建仓库与骨架文件
- [ ] Bootstrap 工作流跑通，iOS 工程文件入库
- [ ] Checks 工作流（格式 / analyze / 单测）
- [ ] iOS 工作流（未签名构建 + XCTest + 模拟器截图 + ci-environment.md）
- [ ] 自动签名与 TestFlight 0.0.1

## 当前阻塞

`.github/workflows/*.yml` 的写入需要带 `workflow` 权限的凭据，当前 GitHub 集成凭据缺少该权限（GitHub 返回 `insufficient scopes`）。解决：提供一个带 `workflow` 权限的 PAT，由本机 git 推送工作流文件。

## 待用户提供

1. PAT（classic 勾选 `repo` + `workflow`；或 fine-grained：仓库 `liudubin/muse-player` 的 Contents: Read and write、Workflows: Read and write、Actions: Read）。
2. App Store Connect：新建 App 记录（Bundle ID `com.liudubin.museplayer`，显示名「Muse」）→ 生成 Admin 角色 API Key → 在仓库 Settings → Secrets and variables → Actions 添加：
   - Secret `APPSTORE_API_PRIVATE_KEY`（.p8 文件内容）
   - Variable `APPSTORE_ISSUER_ID`、`APPSTORE_API_KEY_ID`、`APPLE_TEAM_ID`

## 交接说明

- 仓库里没有 Dart 与 Xcode：一切验证看 CI 日志。
- 本机没有推送凭据时，仓库写入经 GitHub MCP；工作流文件经 PAT 推送。
- 架构与规则见 `docs/architecture.md`；CI 环境事实见 `docs/ci-environment.md`。
