#!/usr/bin/env python3
"""Aggregate real LÖVE draw audits. No screenshots are synthesized or substituted."""
import argparse
import json
from pathlib import Path


def report(root: Path, languages=("zh", "ja", "en")) -> bool:
    lines = ["# 自动布局检查", "", "画布 720×480；真实 LÖVE 绘制；角色边界来自 alpha ≥ 0.5 的像素。",
             "遮挡按后绘制对象覆盖的不透明像素并集计算，阈值 15%；镜像、旋转、缩放和 scissor 均参与计算。",
             "系统提示使用保守的头部保护区（实际轮廓上方 72%，含耳朵），不是五官识别。", "",
             "每个不同的场景／违规类型／对象组合保留首次截图；逐帧矩形与全部命中在各语言 `frames.jsonl`。", "",
             "| 语言 | 状态 | 帧数 | 已测贴图数 | 违规 |", "|---|---:|---:|---:|---:|"]
    results = []
    ok = True
    for lang in languages:
        path = root / lang / "layout.json"
        if not path.is_file():
            path = root / lang / "layout" / "layout.json"
        if not path.is_file():
            lines.append(f"| {lang} | 未完成 | — | — | — |")
            ok = False
            continue
        data = json.loads(path.read_text())
        failures = data["violations"] or []
        scope = "（筛选运行）" if data.get("filtered") else "（B2 指定项）" if data.get("suite") == "b2" else ""
        lines.append(f"| {lang} | {len(data['cases'])}{scope} | {data['frames']} | {len(data['images'])} | {len(failures)} |")
        data["shot_prefix"] = str(path.parent.relative_to(root))
        results.append((lang, data))
        ok &= not failures and not data.get("filtered")
    selected_ok = len(results) == len(languages) and all(not data["violations"] for _, data in results)
    summary = "定向检查0违规；筛选运行，未作全量验收。" if selected_ok and not ok else "未通过；下列违规或缺失语言仍需处理。"
    lines += ["", f"结果：{'通过，0 违规。' if ok else summary}", ""]
    lines += [f"- {lang}：{data.get('timestamp', '未记录时间')}；源码 `{data.get('source', '未记录路径')}`。" for lang, data in results]
    lines.append("")
    fixes = root / "修复记录.md"
    if fixes.exists():
        lines += ["[本轮确认的问题、修复和前后截图](修复记录.md)", ""]
    for lang, data in results:
        lines += [f"## {lang} 违规", ""]
        if not data["violations"]:
            lines += ["0。", ""]
        else:
            lines += ["| 场景／帧 | 检查项 | 对象 | 遮挡方／详情 | 截图 |", "|---|---|---|---|---|"]
            for f in data["violations"]:
                clean = lambda s: str(s or "").replace("|", "\\|").replace("\n", " ")
                lines.append(f"| {f['case']} / {f['frame']} | {f['code']} | {clean(f['object'])} ({f.get('source', 'semantic relation')}) | "
                             f"{clean(f.get('other'))} {clean(f.get('detail'))} | [查看]({data['shot_prefix']}/{f['screenshot']}) |")
            lines.append("")
        lines += [f"## {lang} 覆盖清单", "", "| 状态 | 逐帧数 | 实际阶段 |", "|---|---:|---|"]
        lines += [f"| {case['name']} | {case['frames']} | {', '.join(case.get('states', []))} |" for case in data["cases"]]
        lines.append("")
    (root / "report.md").write_text("\n".join(lines).rstrip() + "\n")
    return ok


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("--languages", nargs="+", default=["zh", "ja", "en"])
    args = parser.parse_args()
    raise SystemExit(0 if report(args.root, args.languages) else 1)
