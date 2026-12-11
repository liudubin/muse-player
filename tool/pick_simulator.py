#!/usr/bin/env python3
"""从 `xcrun simctl list devices available -j` 的标准输入里挑一台模拟器。

选择规则：运行时版本最高的 iOS / iPadOS，同一运行时里机型名称末尾数字最大、名称最长
（Pro Max 排在 Pro 前）。输出 `name=...` 与 `udid=...` 两行，可直接追加到 GITHUB_OUTPUT。

用法：xcrun simctl list devices available -j | python3 tool/pick_simulator.py [--family iPhone|iPad]
"""

from __future__ import annotations

import argparse
import json
import re
import sys


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--family", choices=("iPhone", "iPad"), default="iPhone")
    args = parser.parse_args()

    data = json.load(sys.stdin)
    best: tuple[tuple[int, ...], tuple[int, int], str, str] | None = None
    for runtime, devices in data.get("devices", {}).items():
        match = re.search(r"i(?:Pad)?OS-([\d.]+)", runtime)
        if not match:
            continue
        runtime_version = tuple(int(part) for part in match.group(1).split("."))
        for device in devices:
            name = device.get("name", "")
            if not name.startswith(args.family) or not device.get("isAvailable", True):
                continue
            model_match = re.match(re.escape(args.family) + r"\s*(\d+)", name)
            key = (runtime_version, (int(model_match.group(1)) if model_match else 0, len(name)))
            if best is None or key > best[0]:
                best = (key, name, device["udid"], runtime)

    if best is None:
        print(f"::error::没有可用的 {args.family} 模拟器")
        return 1

    _, name, udid, runtime = best
    print(f"name={name}")
    print(f"udid={udid}")
    print(f"runtime={runtime}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
