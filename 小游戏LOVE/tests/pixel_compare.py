#!/usr/bin/env python3
"""Exact RGBA comparison of deterministic screenshots; no fuzzy threshold or resizing."""
import argparse
import json
from pathlib import Path
from PIL import Image


def compare(before, after):
    left = {p.relative_to(before): p for p in before.rglob('*.png')}
    right = {p.relative_to(after): p for p in after.rglob('*.png')}
    missing = sorted(str(p) for p in left.keys() ^ right.keys())
    different = []
    for name in sorted(left.keys() & right.keys()):
        with Image.open(left[name]) as a, Image.open(right[name]) as b:
            if a.size != b.size or a.convert('RGBA').tobytes() != b.convert('RGBA').tobytes():
                different.append(str(name))
    return dict(compared=len(left.keys() & right.keys()), missing=missing, different=different)


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('before', type=Path)
    p.add_argument('after', type=Path)
    p.add_argument('--report', type=Path)
    args = p.parse_args()
    result = compare(args.before, args.after)
    message = json.dumps(result, ensure_ascii=False, indent=2)
    print(message)
    if args.report:
        args.report.write_text(message + '\n')
    raise SystemExit(bool(not result['compared'] or result['missing'] or result['different']))
