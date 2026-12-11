#!/usr/bin/env python3
"""生成 iOS 导出用的 ExportOptions.plist。

用法：python3 tool/write_export_options.py <输出路径>

环境变量：
  SIGNED        1 = 自动签名导出（需要 APPLE_TEAM_ID）；其它值 = 未签名归档的占位配置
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

    signed = os.environ.get("SIGNED") == "1"
    team_id = os.environ.get("APPLE_TEAM_ID", "")
    method = os.environ.get("EXPORT_METHOD", "app-store-connect")
    bundle_id = os.environ.get("BUNDLE_ID", "com.liudubin.museplayer")

    options: dict[str, object] = {
        "method": method,
        "destination": "export",
        "signingStyle": "automatic" if signed else "manual",
        "stripSwiftSymbols": True,
        "manageAppVersionAndBuildNumber": False,
    }
    if signed:
        options["teamID"] = team_id
    else:
        options["signingCertificate"] = ""
        options["provisioningProfiles"] = {bundle_id: ""}

    with open(sys.argv[1], "wb") as handle:
        plistlib.dump(options, handle)
    print(f"已写入 {sys.argv[1]}：signed={signed} method={method}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
