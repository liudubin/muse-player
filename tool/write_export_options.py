#!/usr/bin/env python3
"""生成 iOS 导出用的 ExportOptions.plist。

用法：python3 tool/write_export_options.py <输出路径>

环境变量：
  SIGNED             yes = 签名导出（需要 APPLE_TEAM_ID）；其它值 = 未签名归档的占位配置
  APPLE_TEAM_ID      开发者 Team ID
  EXPORT_METHOD      导出方式名，以 `xcodebuild -help` 列出的键为准（见 docs/ci-environment.md）：
                     release-testing = AdHoc 安装包；app-store-connect = App Store / TestFlight
  EXPORT_DESTINATION export = 导出到本地目录（默认）；upload = 由 xcodebuild 直接上传 App Store Connect
  BUNDLE_ID          应用的 Bundle ID
  PROVISIONING_PROFILE 手动签名用的描述文件名（后台里显示的名字，不是 UUID）
"""

from __future__ import annotations

import os
import plistlib
import sys


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2

    signed = os.environ.get("SIGNED") == "yes"
    team_id = os.environ.get("APPLE_TEAM_ID", "")
    method = os.environ.get("EXPORT_METHOD", "release-testing")
    destination = os.environ.get("EXPORT_DESTINATION", "export")
    bundle_id = os.environ.get("BUNDLE_ID", "com.liudubin.app")
    profile_name = os.environ.get("PROVISIONING_PROFILE", "")
    if destination not in ("export", "upload"):
        print(f"EXPORT_DESTINATION 只能是 export 或 upload，收到 {destination!r}", file=sys.stderr)
        return 2

    options: dict[str, object] = {
        "method": method,
        "destination": destination,
        "signingStyle": "manual",
        "stripSwiftSymbols": True,
        # 构建号由流水线注入（GITHUB_RUN_NUMBER → CFBundleVersion），不让 Xcode 自己改。
        "manageAppVersionAndBuildNumber": False,
    }
    if signed:
        options["teamID"] = team_id
        options["signingCertificate"] = "Apple Distribution"
        # 导出时按 Bundle ID 指定描述文件名（不是 UUID）。
        options["provisioningProfiles"] = {bundle_id: profile_name}
    else:
        options["signingCertificate"] = ""
        options["provisioningProfiles"] = {bundle_id: ""}

    with open(sys.argv[1], "wb") as handle:
        plistlib.dump(options, handle)
    print(f"已写入 {sys.argv[1]}：signed={signed} method={method} destination={destination} bundle={bundle_id} profile={profile_name!r}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
