#!/usr/bin/env python3
"""Measure native/Lua audio memory in a separate LÖVE process without textures."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

parser = argparse.ArgumentParser()
parser.add_argument("--love", default=str(Path.home() / "Applications/love.app/Contents/MacOS/love"))
parser.add_argument("--output", type=Path, required=True)
args = parser.parse_args()
game = Path(__file__).resolve().parents[1]
output = args.output.resolve()
output.parent.mkdir(parents=True, exist_ok=True)
output.unlink(missing_ok=True)
with tempfile.TemporaryDirectory(prefix="chiikawa-audio-memory-") as folder:
    stage = Path(folder)
    for name in ("bgm.lua", "sfx.lua", "sfx_events.lua", "voice.lua"):
        shutil.copyfile(game / name, stage / name)
    shutil.copyfile(game / "tests/audio_memory.lua", stage / "main.lua")
    (stage / "conf.lua").write_text('''function love.conf(t)
    t.identity="chiikawa_audio_memory_" .. tostring(os.getenv("CHII_AUDIO_ID"))
    t.version="11.5"
    t.window=false
    t.modules.graphics=false
    t.modules.video=false
    t.modules.physics=false
end
''')
    asset = Path("assets/bgm/bgm_hitorigotsu_loop.ogg")
    (stage / asset.parent).mkdir(parents=True)
    shutil.copyfile(game / asset, stage / asset)
    env = dict(os.environ, CHII_AUDIO_REPORT=str(output), CHII_AUDIO_ID=str(os.getpid()))
    # 探针使用自己的 conf 和存档身份，不继承其他专项配置。
    for name in ("CHII_TEST", "CHII_TEST_IDENTITY", "CHII_PORTMASTER"):
        env.pop(name, None)
    result = subprocess.run([args.love, str(stage)], env=env, capture_output=True, text=True, timeout=30)
    if result.returncode or not output.is_file() or "PASS isolated audio memory" not in output.read_text():
        raise SystemExit(result.stdout + result.stderr + "FAIL isolated audio memory")
    print(output.read_text(), end="", flush=True)
