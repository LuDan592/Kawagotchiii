#!/usr/bin/env python3
"""Validate every shipped PNG and numbered animation, without changing art."""
import argparse
from collections import defaultdict
from pathlib import Path
import re
from PIL import Image, ImageChops


def audit(root):
    sequences = defaultdict(set)
    total = 0
    for path in sorted(root.rglob('*.png')):
        with Image.open(path) as source:
            source.verify()
        with Image.open(path) as source:
            image = source.convert('RGBA')
            red, green, blue, alpha = image.split()
            assert alpha.getbbox(), f'Blank image: {path}'
            # Near-opaque chroma-key magenta; translucent antialias pixels are not counted.
            mask = ImageChops.multiply(red.point(lambda v: 255 if v > 245 else 0),
                                       blue.point(lambda v: 255 if v > 245 else 0))
            mask = ImageChops.multiply(mask, green.point(lambda v: 255 if v < 10 else 0))
            mask = ImageChops.multiply(mask, alpha.point(lambda v: 255 if v > 200 else 0))
            assert not mask.getbbox(), f'Magenta key left visible: {path}'
        match = re.fullmatch(r'(.*)_(\d+)', path.stem)
        if match and '_hands_' not in path.stem:
            sequences[path.parent / match[1]].add(int(match[2]))
        total += 1
    # 手部遮挡层按 food_hands 的逐帧登记使用；嘴前帧允许没有遮挡层，并非连续播放动画。
    hand_paths = re.findall(r'hand="([^"]+)"', (root.parent / 'food_hands.lua').read_text())
    for name in hand_paths:
        overlay = root.parent / name
        base = overlay.with_name(overlay.name.replace('_hold_hands_', '_hold_'))
        assert overlay.is_file() and base.is_file(), f'Missing registered hand overlay/base: {name}'
        with Image.open(overlay) as hand, Image.open(base) as source:
            assert hand.size == source.size, f'Hand overlay canvas mismatch: {name}'
    checked = 0
    for key, indices in sequences.items():
        assert indices == set(range(1, max(indices) + 1)), f'Animation gap: {key}'
        checked += 1
    return f'PASS {total} PNGs decode/nonempty/no visible magenta; {checked} numbered sequences have no gaps\n'


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    report = audit(Path(__file__).resolve().parents[1] / 'assets')
    args.output.write_text(report)
    print(report, end='')
