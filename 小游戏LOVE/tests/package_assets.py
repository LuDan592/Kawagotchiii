#!/usr/bin/env python3
"""Verify package-only resizing and logical size metadata; source files must remain byte-identical."""
import hashlib
import importlib.util
import io
from pathlib import Path
import tempfile
from zipfile import ZipFile
from PIL import Image

def audit(game):
    spec=importlib.util.spec_from_file_location('package_assets',game/'tools/package_assets.py')
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    with tempfile.TemporaryDirectory(prefix='chii-package-test-') as tmp:
        root=Path(tmp);source=root/'source';stage=root/'stage';stage.joinpath('chiikawa').mkdir(parents=True)
        source.joinpath('assets/anim').mkdir(parents=True)
        (source/'main.lua').write_text('-- fixture\n')
        image=source/'assets/anim/a.png';Image.new('RGBA',(1000,600),(255,20,40,255)).save(image)
        before=hashlib.sha256(image.read_bytes()).digest()
        module.build(source,stage,root/'packed.zip',True,0.75)
        assert hashlib.sha256(image.read_bytes()).digest()==before
        with ZipFile(stage/'chiikawa/chiikawa.love') as z:
            with Image.open(io.BytesIO(z.read('assets/anim/a.png'))) as im: assert im.size==(720,432)
            assert '["assets/anim/a.png"]={1000,600,720,432}' in z.read('asset_sizes.lua').decode()
            assert not any(n.startswith(('tests/','tools/')) for n in z.namelist())
        # 新目录及以后新增目录都必须递归覆盖；默认掌机包不能偷偷缩图/改透明像素。
        dirs=['outfit','anim/outfit','time','cooking','cast','anim/mood','interact','scene','toubatsu','future/deep']
        for directory in dirs:
            target=source/'assets'/directory/'probe.png'
            target.parent.mkdir(parents=True,exist_ok=True)
            im=Image.new('RGBA',(901,503)); im.putdata([((i*17)%256,(i*31)%256,(i*53)%256,i%256) for i in range(901*503)])
            im.save(target)
        hashes={p:hashlib.sha256(p.read_bytes()).digest() for p in source.rglob('*.png')}
        module.build(source,stage,root/'handheld.zip',True)
        with ZipFile(stage/'chiikawa/chiikawa.love') as z:
            for p,digest in hashes.items():
                assert hashlib.sha256(p.read_bytes()).digest()==digest
                name=p.relative_to(source).as_posix()
                with Image.open(p) as original, Image.open(io.BytesIO(z.read(name))) as packed:
                    factor=min(1,720/original.width,480/original.height)
                    target=(round(original.width*factor),round(original.height*factor))
                    assert packed.size==target, name
                    expected=original.convert('RGBA').resize(target,Image.Resampling.LANCZOS)
                    assert expected.tobytes()==packed.convert('RGBA').tobytes(), name
                    entry=f'["{name}"]={{{original.width},{original.height},{target[0]},{target[1]}}}'
                    assert entry in z.read('asset_sizes.lua').decode(), name
        module.build(source,stage,root/'normal.zip')
        with ZipFile(stage/'chiikawa/chiikawa.love') as z:
            assert z.read('assets/anim/a.png')==image.read_bytes()
            assert '["assets/anim/a.png"]={1000,600,1000,600}' in z.read('asset_sizes.lua').decode()
    print('PASS package-only resizing/PNG/source hash/logical dimensions/default lossless/handheld cap/recursive new directories',flush=True)

if __name__=='__main__': audit(Path(__file__).resolve().parents[1])
