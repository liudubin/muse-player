#!/usr/bin/env python3
"""生成 iOS 导出用的 ExportOptions.plist。

用法：python3 tool/write_export_options.py <输出路径>

环境变量：
  SIGNED        yes = 签名导出（需要 APPLE_TEAM_ID）；其它值 = 未签名归档的占位配置
  APPLE_TEAM_ID 开发者 Team ID
  EXPORT_METHOD 导出方式名，以 `xcodebuild -help` 列出的键为准（见 docs/ci-environment.md）
  BUNDLE_ID     未签名导出时需要占位的 Bundle ID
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
    method = os.environ.get("EXPORT_METHOD", "app-store-connect")
    bundle_id = os.environ.get("BUNDLE_ID", "com.liudubin.app")
    profile_name = os.environ.get("PROVISIONING_PROFILE", "liudubin-adhoc")

    options: dict[str, object] = {
        "method": method,
        "destination": "export",
        "signingStyle": "automatic" if signed else "manual",
        "stripSwiftSymbols": True,
        "manageAppVersionAndBuildNumber": False,
    }
    if signed:
        options["teamID"] = team_id
        # 手动签名：导出时按 Bundle ID 指定描述文件名（不是 UUID）。
        options["signingStyle"] = "manual"
        options["signingCertificate"] = "Apple Distribution"
        options["provisioningProfiles"] = {bundle_id: profile_name}
    else:
        options["signingCertificate"] = ""
        options["provisioningProfiles"] = {bundle_id: ""}

    with open(sys.argv[1], "wb") as handle:
        plistlib.dump(options, handle)
    print(f"已写入 {sys.argv[1]}：signed={signed} method={method}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
