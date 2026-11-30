#!/usr/bin/env python3
"""核验实际掌机包缩图/逻辑尺寸/原图，随后在实际包中跑三语 perf；测试 Lua 只加到审计副本。"""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import shlex
import subprocess
import sys
from zipfile import ZipFile, ZIP_DEFLATED
from PIL import Image

p = argparse.ArgumentParser()
p.add_argument('--package', type=Path, required=True)
p.add_argument('--output', type=Path, required=True)
p.add_argument('--scale', type=float, default=.75)
p.add_argument('--love', default=str(Path.home() / 'Applications/love.app/Contents/MacOS/love'))
p.add_argument('--prepare-only', action='store_true')
a = p.parse_args()
game = Path(__file__).resolve().parents[1]
a.output.mkdir(parents=True, exist_ok=True)
with ZipFile(a.package) as outer:
    data = outer.read('chiikawa/chiikawa.love')
with ZipFile(io.BytesIO(data)) as packed:
    names = set(packed.namelist())
    assert not any(n.startswith('tests/') for n in names)
    for lua in game.glob('*.lua'):
        assert packed.read(lua.name)==lua.read_bytes(), f'Package code is stale: {lua.name}'
    manifest = packed.read('asset_sizes.lua').decode()
    changed, total, rgba, original_rgba = [], 0, 0, 0
    for source in sorted((game / 'assets').rglob('*.png')):
        name = source.relative_to(game).as_posix()
        original_bytes = source.read_bytes()
        with Image.open(io.BytesIO(original_bytes)) as original, Image.open(io.BytesIO(packed.read(name))) as actual:
            w, h = original.size
            factor = min(a.scale, 720/w, 480/h, 1)
            target = max(1, round(w*factor)), max(1, round(h*factor))
            assert actual.size == target, name
            expected = original.convert('RGBA')
            if target != original.size:
                expected = expected.resize(target, Image.Resampling.LANCZOS)
                changed.append(name)
            assert actual.convert('RGBA').tobytes() == expected.tobytes(), name
            entry = f'["{name}"]={{{w},{h},{target[0]},{target[1]}}}'
            assert entry in manifest, name
            total += 1
            original_rgba += w*h*4
            rgba += target[0]*target[1]*4
        assert source.read_bytes() == original_bytes, name
    audit = a.output / 'packaged_perf.love'
    with ZipFile(audit, 'w', ZIP_DEFLATED, compresslevel=9) as dest:
        for name in packed.namelist():
            dest.writestr(name, packed.read(name))
        for test in (game / 'tests').rglob('*.lua'):
            dest.write(test, test.relative_to(game).as_posix())
summary = dict(zip_bytes=a.package.stat().st_size, love_bytes=len(data), png_count=total,
               resized_count=len(changed), source_rgba_bytes=original_rgba, packed_rgba_bytes=rgba,
               scale=a.scale, sha256=hashlib.sha256(a.package.read_bytes()).hexdigest(), resized=changed)
(a.output / 'package_metrics.json').write_text(json.dumps(summary, ensure_ascii=False, indent=2)+'\n')
wrapper = a.output / 'packaged-love'
wrapper.write_text('#!/bin/sh\nexec '+shlex.quote(a.love)+' '+shlex.quote(str(audit.resolve()))+'\n')
wrapper.chmod(0o755)
print(f'PASS 实包 {total} 张PNG：{len(changed)} 张缩图、逐像素匹配预期、逻辑尺寸保留、原素材不变', flush=True)
if not a.prepare_only:
    env = dict(os.environ, CHII_RUN_TIMEOUT='1800')
    subprocess.run([sys.executable, str(game / 'tests/run.py'), '--love', str(wrapper.resolve()),
                    '--isolated', '--shots', str((a.output / 'runtime').resolve()), '--modes', 'perf'], env=env, check=True)
