#!/usr/bin/env python3
"""把 Runner 目标改成手动签名。CI 专用：改的是工作区里的 project.pbxproj，不提交。

用法：python3 tool/apply_signing.py --bundle-id com.liudubin.app --team TEAM \
        --identity "Apple Distribution" --profile liudubin-adhoc

为什么要有这个脚本：签名参数（PROVISIONING_PROFILE_SPECIFIER 等）走 xcodebuild 命令行或
-xcconfig 时会落到每一个目标上，包括 SwiftPM 插件包，归档直接报
“does not support provisioning profiles”。它们必须只写在 Runner 目标自己的构建配置里。

只改含 `INFOPLIST_FILE = Runner/Info.plist;` 的构建配置（Runner 的 Debug / Release / Profile），
RunnerTests 的配置不碰。可重复执行：后一次的值覆盖前一次。
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

BLOCK_START = re.compile(r"^\t\t(?P<id>[0-9A-F]{24}) /\* (?P<name>\w+) \*/ = \{$")
SETTING = re.compile(r'^\t{4}(?P<key>"[^"]+"|[A-Za-z_][A-Za-z0-9_]*) = (?P<value>.*);$')
CONDITIONAL_IDENTITY = '"CODE_SIGN_IDENTITY[sdk=iphoneos*]"'
# profile 必须是无条件的：Xcode 只认无条件形式，条件形式等于没设。
CONDITIONAL_PROFILE = "PROVISIONING_PROFILE_SPECIFIER"


def literal(value: str) -> str:
    """能不带引号就不带（Bundle ID、Team ID），其余加引号（带空格或横线的名字）。"""
    if re.fullmatch(r"[A-Za-z0-9_.-]+", value) and not value.isdigit():
        return value
    return f'"{value}"'


def patch_block(block: list[str], settings: dict[str, str], order: list[str]) -> list[str]:
    """改写一个 XCBuildConfiguration 块的 buildSettings 区；块内其余行原样保留。"""
    open_index = block.index("\t\t\tbuildSettings = {")
    close_index = block.index("\t\t\t};", open_index)
    kept: list[str] = []
    seen: set[str] = set()
    for line in block[open_index + 1 : close_index]:
        match = SETTING.match(line)
        if match and match.group("key") in settings:
            key = match.group("key")
            if key not in seen:
                kept.append(f"\t\t\t\t{key} = {settings[key]};")
                seen.add(key)
            continue
        kept.append(line)
    missing = [key for key in order if key not in seen]
    if missing:
        anchor = next((i for i, line in enumerate(kept) if line.startswith("\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = ")), len(kept) - 1)
        kept[anchor + 1 : anchor + 1] = [f"\t\t\t\t{key} = {settings[key]};" for key in missing]
    return block[: open_index + 1] + kept + block[close_index :]


def rewrite(lines: list[str], settings: dict[str, str], order: list[str]) -> tuple[list[str], int]:
    out: list[str] = []
    index = 0
    patched = 0
    while index < len(lines):
        if not BLOCK_START.match(lines[index]):
            out.append(lines[index])
            index += 1
            continue
        end = index
        while end < len(lines) and lines[end] != "\t\t};":
            end += 1
        block = lines[index : end + 1]
        if "\t\t\tisa = XCBuildConfiguration;" in block and "\t\t\t\tINFOPLIST_FILE = Runner/Info.plist;" in block:
            out.extend(patch_block(block, settings, order))
            patched += 1
        elif "\t\t\tisa = XCBuildConfiguration;" in block and "\t\t\t\tINFOPLIST_FILE" not in block:
            # 项目级配置：把 profile 设空，Flutter 的 SPM 包从这里继承到空值，才不会报“不支持 profile”。
            out.extend(patch_block(block, {CONDITIONAL_PROFILE: '""'}, [CONDITIONAL_PROFILE]))
        else:
            out.extend(block)
        index = end + 1
    return out, patched


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--bundle-id", required=True)
    parser.add_argument("--team", required=True)
    parser.add_argument("--identity", default="Apple Distribution")
    parser.add_argument("--profile", required=True)
    parser.add_argument("--project", default="ios/Runner.xcodeproj/project.pbxproj")
    args = parser.parse_args()

    path = Path(args.project)
    original = path.read_text(encoding="utf-8")
    if "\t\t\tisa = XCBuildConfiguration;" not in original:
        print(f"{path} 里没有构建配置，路径不对。", file=sys.stderr)
        return 2

    identity = f'"{args.identity}"'
    settings = {
        "PRODUCT_BUNDLE_IDENTIFIER": args.bundle_id,
        "CODE_SIGN_STYLE": "Manual",
        "DEVELOPMENT_TEAM": args.team,
        "CODE_SIGN_IDENTITY": identity,
        CONDITIONAL_IDENTITY: identity,
        CONDITIONAL_PROFILE: literal(args.profile),
    }
    order = ["PRODUCT_BUNDLE_IDENTIFIER", "CODE_SIGN_STYLE", "DEVELOPMENT_TEAM", "CODE_SIGN_IDENTITY", CONDITIONAL_IDENTITY, CONDITIONAL_PROFILE]

    lines, patched = rewrite(original.split("\n"), settings, order)
    if patched == 0:
        print("没有找到 Runner 目标的构建配置（INFOPLIST_FILE = Runner/Info.plist）。", file=sys.stderr)
        return 1
    path.write_text("\n".join(lines), encoding="utf-8")

    # 回读核对：三份配置都带上了新的 Bundle ID 与描述文件，花括号数量没变（只改值、补缺的键）。
    check = path.read_text(encoding="utf-8")
    ok = (
        check.count(f"PRODUCT_BUNDLE_IDENTIFIER = {args.bundle_id};") == patched
        and check.count(f"{CONDITIONAL_PROFILE} = {literal(args.profile)};") == patched
        and check.count("{") == original.count("{")
        and check.count("}") == original.count("}")
        and check.count("\n") >= original.count("\n")
    )
    if not ok:
        print("写入后回读与预期不一致，放弃。", file=sys.stderr)
        return 1
    print(f"已改 {patched} 份 Runner 构建配置：{args.bundle_id} / {args.profile} / {args.identity} / team {args.team}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
