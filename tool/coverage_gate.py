#!/usr/bin/env python3
"""覆盖率门槛：按路径前缀汇总 lcov.info 的行覆盖率。

用法：
  python3 tool/coverage_gate.py coverage/lcov.info \
      --prefix lib/domain --prefix lib/data --min 80 --summary "$GITHUB_STEP_SUMMARY"

匹配不到任何源文件时视为「暂无可统计代码」：输出提示并以 0 退出，不拦流水线。
生成代码（*.g.dart、*.freezed.dart 等）不计入：它们不是手写逻辑，会严重拉低分母。
低于门槛时输出 GitHub 的 error 注解并以 1 退出。
"""

from __future__ import annotations

import argparse
import fnmatch
import sys

GENERATED_SUFFIXES = (".g.dart", ".freezed.dart", ".gr.dart", ".mocks.dart", ".pigeon.dart")


def parse_lcov(path: str) -> list[dict[str, object]]:
    records: list[dict[str, object]] = []
    current: dict[str, object] | None = None
    with open(path, encoding="utf-8") as handle:
        for raw in handle:
            line = raw.rstrip("\n")
            if line.startswith("SF:"):
                current = {"file": line[3:], "lf": 0, "lh": 0}
            elif line.startswith("LF:") and current is not None:
                current["lf"] = int(line[3:])
            elif line.startswith("LH:") and current is not None:
                current["lh"] = int(line[3:])
            elif line == "end_of_record" and current is not None:
                records.append(current)
                current = None
    return records


def matches(file: str, prefix: str) -> bool:
    if file.startswith(prefix + "/") or file == prefix:
        return True
    return fnmatch.fnmatch(file, prefix + "*")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("lcov")
    parser.add_argument("--prefix", action="append", default=[])
    parser.add_argument("--exclude", action="append", default=[], help="额外排除的路径通配符，可重复")
    parser.add_argument("--min", type=float, default=80.0)
    parser.add_argument("--summary", help="把 Markdown 摘要追加到该文件")
    args = parser.parse_args()

    records = parse_lcov(args.lcov)

    def generated(file: str) -> bool:
        return file.endswith(GENERATED_SUFFIXES) or any(fnmatch.fnmatch(file, pattern) for pattern in args.exclude)

    selected = [
        record
        for record in records
        if not generated(str(record["file"]))
        and (not args.prefix or any(matches(str(record["file"]), prefix) for prefix in args.prefix))
    ]
    lines_found = sum(int(record["lf"]) for record in selected)
    lines_hit = sum(int(record["lh"]) for record in selected)
    percent = 100.0 * lines_hit / lines_found if lines_found else None

    scope = ", ".join(args.prefix) or "全部"
    lines = [f"### 覆盖率（{scope}）", ""]
    if percent is None:
        lines.append("暂无可统计的源文件，跳过门槛。")
    else:
        lines.append(f"- 行覆盖：{lines_hit}/{lines_found} = {percent:.1f}%（门槛 {args.min:.0f}%）")
    text = "\n".join(lines)
    print(text)

    if args.summary:
        with open(args.summary, "a", encoding="utf-8") as handle:
            handle.write(text + "\n")

    if percent is not None and percent < args.min:
        print(f"::error::覆盖率 {percent:.1f}% 低于门槛 {args.min:.0f}%")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
