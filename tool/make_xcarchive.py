#!/usr/bin/env python3
"""把未签名的 Runner.app 组装成 .xcarchive。

CI 没有配置签名材料时，`xcodebuild archive` 仍会要求开发团队；改用 Flutter 的
`flutter build ios --release --no-codesign` 产出 .app，再由本脚本组成归档，
用户可以在 Xcode 的 Organizer 里打开并重新签名。

用法：python3 tool/make_xcarchive.py <Runner.app> <输出 .xcarchive 目录>
版本号与构建号从 Runner.app/Info.plist 读取。
"""

from __future__ import annotations

import datetime
import plistlib
import shutil
import sys
from pathlib import Path


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    app = Path(sys.argv[1]).resolve()
    archive = Path(sys.argv[2]).resolve()
    app_info_path = app / "Info.plist"
    if not app_info_path.is_file():
        print(f"找不到 {app_info_path}", file=sys.stderr)
        return 1

    with app_info_path.open("rb") as handle:
        app_info = plistlib.load(handle)

    products = archive / "Products" / "Applications"
    if archive.exists():
        shutil.rmtree(archive)
    products.mkdir(parents=True)
    shutil.copytree(app, products / app.name, symlinks=True)

    archive_info = {
        "ArchiveVersion": 2,
        "CreationDate": datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None),
        "ApplicationProperties": {
            "ApplicationPath": f"Applications/{app.name}",
            "Archs": ["arm64"],
            "CFBundleIdentifier": app_info.get("CFBundleIdentifier", ""),
            "CFBundleShortVersionString": app_info.get("CFBundleShortVersionString", ""),
            "CFBundleVersion": app_info.get("CFBundleVersion", ""),
            "CFBundleSupportedPlatforms": ["iPhoneOS"],
            "SigningIdentity": "",
            "Team": "",
        },
    }
    with (archive / "Info.plist").open("wb") as handle:
        plistlib.dump(archive_info, handle)

    size = sum(path.stat().st_size for path in archive.rglob("*") if path.is_file())
    print(f"已生成 {archive}（{size / 1024 / 1024:.1f} MB），版本 {archive_info['ApplicationProperties']['CFBundleShortVersionString']}（{archive_info['ApplicationProperties']['CFBundleVersion']}）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
