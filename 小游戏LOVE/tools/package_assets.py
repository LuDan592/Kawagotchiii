#!/usr/bin/env python3
"""Build in staging only. Handheld packages cap oversized PNGs while retaining logical dimensions."""
import argparse
import io
import struct
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED


def build(source, stage, output, handheld=False, texture_scale=1.0):
    sizes = {}
    if handheld or texture_scale != 1:
        from PIL import Image
    with ZipFile(stage / 'chiikawa/chiikawa.love', 'w', ZIP_DEFLATED, compresslevel=9) as archive:
        paths = sorted(list(source.glob('*.lua')) + list((source / 'assets').rglob('*')))
        for path in paths:
            if not path.is_file() or path.name.startswith('.') or path.name == 'asset_sizes.lua':
                continue
            name = path.relative_to(source).as_posix()
            # assets/sfx/official/ 是官方片段原样留档（来源.md 对照用）；游戏只读上一级已裁剪的副本。
            if name.startswith('assets/sfx/official/') and path.suffix.lower() in ('.ogg', '.wav'):
                continue
            if path.suffix.lower() == '.png':
                with path.open('rb') as file: header=file.read(24)
                if header[:8] != b'\x89PNG\r\n\x1a\n' or header[12:16] != b'IHDR':
                    raise ValueError(f'Invalid PNG header: {path}')
                width,height=struct.unpack('>II',header[16:24])
                sizes[name]=(width,height,width,height)
            if path.suffix.lower() == '.png' and (handheld or texture_scale != 1):
                with Image.open(path) as image:
                    w, h = image.size
                    # 掌机包所有目录统一缩小超出画布的图片，运行时按 manifest 保留逻辑尺寸。
                    factor = min(texture_scale, 720 / w, 480 / h, 1) if handheld else texture_scale
                    target = max(1, round(w * factor)), max(1, round(h * factor))
                    if target != image.size:
                        sizes[name] = (w, h, *target)
                        image = image.convert('RGBA').resize(target, Image.Resampling.LANCZOS)
                    data = io.BytesIO(); image.save(data, format='PNG', optimize=True)
                    archive.writestr(name, data.getvalue())
            else:
                archive.write(path, name)
        if sizes:
            manifest = 'return {\n' + ''.join(f'  ["{p}"]={{{w},{h},{pw},{ph}}},\n' for p, (w, h, pw, ph) in sorted(sizes.items())) + '}\n'
            archive.writestr('asset_sizes.lua', manifest)
    with ZipFile(output, 'w', ZIP_DEFLATED, compresslevel=9) as archive:
        for path in sorted(stage.rglob('*')):
            archive.write(path, path.relative_to(stage))


if __name__ == '__main__':
    p = argparse.ArgumentParser()
    p.add_argument('source', type=Path); p.add_argument('stage', type=Path); p.add_argument('output', type=Path)
    p.add_argument('--handheld', action='store_true', help='Resize oversized PNGs to 720×480 recursively; preserve logical size (Pillow)')
    p.add_argument('--texture-scale', type=float, default=1.0, help='Opt-in resolution scale (0.25–1); logical size and character scale unchanged')
    a = p.parse_args()
    if not 0.25 <= a.texture_scale <= 1: p.error('--texture-scale must be between 0.25 and 1')
    build(a.source, a.stage, a.output, a.handheld, a.texture_scale)
