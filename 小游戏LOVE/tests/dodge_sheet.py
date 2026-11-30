#!/usr/bin/env python3
"""Assemble the real CHII_TEST=dodge frames, captured once per simulated second."""
import argparse
from pathlib import Path
from PIL import Image, ImageDraw

parser = argparse.ArgumentParser()
parser.add_argument('frames', type=Path, help='suite/zh/dodge')
parser.add_argument('output', type=Path)
args = parser.parse_args()
frames = sorted(args.frames.glob('dodge_[0-9][0-9].png'))
assert len(frames) == 24, f'Expected 24 consecutive one-second captures, got {len(frames)}'
sheet = Image.new('RGB', (1440, 6 * 266), '#201f25')
draw = ImageDraw.Draw(sheet)
for i, path in enumerate(frames):
    x, y = i % 4 * 360, i // 4 * 266
    with Image.open(path) as frame:
        assert frame.size == (720, 480)
        sheet.paste(frame.convert('RGB').resize((360, 240), Image.Resampling.LANCZOS), (x, y + 24))
    draw.text((x + 10, y + 5), f'{i:02d}s | hard / bird / real game frames', fill='white')
args.output.parent.mkdir(parents=True, exist_ok=True)
sheet.save(args.output)
print(f'24 frames at 1 Hz: {args.output}')
