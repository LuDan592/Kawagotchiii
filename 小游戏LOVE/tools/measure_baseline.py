#!/usr/bin/env python3
"""Measure pre-cache git revision in a disposable copy, using current read-only assets."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

p=argparse.ArgumentParser()
p.add_argument('--ref',default='c9b3060')
p.add_argument('--love',default=str(Path.home()/'Applications/love.app/Contents/MacOS/love'))
p.add_argument('--output',type=Path)
a=p.parse_args()
game=Path(__file__).resolve().parents[1];out=a.output or game.parents[1]/'Chiikawa/测试截图/性能'
out.mkdir(parents=True,exist_ok=True)
with tempfile.TemporaryDirectory(prefix='chii-perf-baseline-') as tmp:
    dst=Path(tmp)
    names=subprocess.check_output(['git','ls-tree','-r','--name-only',a.ref,'小游戏LOVE'],cwd=game.parent,text=True).splitlines()
    for name in names:
        path=Path(name)
        if path.parent.as_posix()=='小游戏LOVE' and path.suffix=='.lua':
            (dst/path.name).write_bytes(subprocess.check_output(['git','show',f'{a.ref}:{name}'],cwd=game.parent))
    (dst/'assets').symlink_to(game/'assets',target_is_directory=True)
    main=dst/'main.lua'
    prefix='''local perf_start=love.timer.getTime()
local perf_newImage=love.graphics.newImage
local perf_count,perf_bytes=0,0
love.graphics.newImage=function(...)
 local im=perf_newImage(...); perf_count=perf_count+1; perf_bytes=perf_bytes+im:getWidth()*im:getHeight()*4; return im
end
love.filesystem.setIdentity("chiikawa_perf_baseline")
'''
    suffix='''
local perf_load,perf_draw=love.load,love.draw
local perf_load_ms
love.load=function() perf_load(); perf_load_ms=(love.timer.getTime()-perf_start)*1000; love.keypressed("z"); love.update(1/60) end
love.quit=function() end
love.draw=function()
 perf_draw(); love.graphics.flushBatch()
 local first=(love.timer.getTime()-perf_start)*1000
 collectgarbage("collect")
 local s=love.graphics.getStats()
 local f=assert(io.open(os.getenv("CHII_BASELINE_OUT"),"w"))
 f:write(string.format('{"load_ms":%.4f,"first_home_ms":%.4f,"new_images":%d,"decoded_bytes":%d,"images":%d,"texture_bytes":%d,"lua_kib":%.4f}',perf_load_ms,first,perf_count,perf_bytes,s.images,s.texturememory,collectgarbage("count"))); f:close(); love.event.quit()
end
'''
    main.write_text(prefix+main.read_text()+suffix)
    env=dict(os.environ,CHII_BASELINE_OUT=str(out.resolve()/'baseline.json'),CHII_DATE='2026-03-15');env.pop('CHII_TEST',None)
    with (out/'baseline.log').open('w') as log:
        subprocess.run([a.love,str(dst)],env=env,stdout=log,stderr=subprocess.STDOUT,check=True,timeout=60)
    print((out/'baseline.json').read_text())
