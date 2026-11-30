#!/usr/bin/env python3
"""Serial alternating baseline/lazy startup samples; same host, current read-only assets."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import statistics
import subprocess
import tempfile

p=argparse.ArgumentParser()
p.add_argument('--samples',type=int,default=3)
p.add_argument('--love',default=str(Path.home()/'Applications/love.app/Contents/MacOS/love'))
p.add_argument('--output',type=Path)
a=p.parse_args()
if a.samples<1:p.error('--samples must be positive')
game=Path(__file__).resolve().parents[1];out=a.output or game.parents[1]/'Chiikawa/测试截图/性能'
out.mkdir(parents=True,exist_ok=True)
lock=open(Path(tempfile.gettempdir())/'chiikawa-love-tests.lock','a')
fcntl.flock(lock.fileno(),fcntl.LOCK_EX)
samples={'baseline':[],'lazy':[]}
for i in range(1,a.samples+1):
    b=out/'startup-samples'/f'baseline-{i}';b.mkdir(parents=True,exist_ok=True)
    subprocess.run(['python3',str(game/'tools/measure_baseline.py'),'--love',a.love,'--output',str(b)],check=True,stdout=subprocess.DEVNULL)
    samples['baseline'].append(json.loads((b/'baseline.json').read_text()))
    target=out/'startup-samples'/f'lazy-{i}';target.mkdir(parents=True,exist_ok=True)
    env=dict(os.environ,CHII_TEST='perf',CHII_LANG='zh',CHII_DATE='2026-03-15',CHII_PERF_STARTUP_ONLY='1',CHII_SHOTS=str(target.resolve()))
    with (target/'love.log').open('w') as log:
        subprocess.run([a.love,str(game)],env=env,stdout=log,stderr=subprocess.STDOUT,check=True,timeout=90)
    assert 'FAIL ' not in (target/'result.txt').read_text()
    d=json.loads((target/'metrics.json').read_text())
    samples['lazy'].append({k:d[k] for k in ('load_ms','first_home_ms','after_load','first_home','home_settled')})
    print(f'PASS alternating startup sample {i}/{a.samples}',flush=True)
samples['medians']={k:{field:statistics.median(d[field] for d in values) for field in ('load_ms','first_home_ms')} for k,values in samples.items() if k in ('baseline','lazy')}
(out/'startup-comparison.json').write_text(json.dumps(samples,indent=2)+'\n')
# 报告的基线用最近这组同机交替测量的中位数；逐次数据完整保留。
base={k:statistics.median(d[k] for d in samples['baseline']) for k in samples['baseline'][0]}
(out/'baseline.json').write_text(json.dumps(base,indent=2)+'\n')
print(json.dumps(samples['medians']),flush=True)
