#!/usr/bin/env python3
"""在 Mac 上顺序运行，避免共享的测试存档互相覆盖。不会读取正式玩家存档。"""
from pathlib import Path
import json
import os
import subprocess


source = Path(__file__).resolve().parents[1]
shots = source.parent.parent / "Chiikawa" / "测试截图" / "三主角"
love = Path(os.environ.get("LOVE_BIN", str(Path.home() / "Applications/love.app/Contents/MacOS/love")))
results = []
for language in os.environ.get("CHII_TEST_LANGS", "zh ja en").split():
    for mode in os.environ.get("CHII_TEST_MODES", "life reload toubatsu outing trio i18n").split():
        folder = shots / language / mode
        folder.mkdir(parents=True, exist_ok=True)
        env = {**os.environ, "CHII_TEST": mode, "CHII_LANG": language, "CHII_SHOTS": str(folder)}
        process = subprocess.run([str(love), str(source)], env=env, capture_output=True, text=True, timeout=100)
        (folder / "console.txt").write_text(process.stdout + process.stderr)
        report = (folder / "result.txt").read_text() if (folder / "result.txt").exists() else ""
        passed = process.returncode == 0 and "glyphs=OK" in report and "TIMEOUT" not in report
        results.append({"language": language, "test": mode, "passed": passed,
                        "screenshots": len(list(folder.glob("*.png")))})
        print(f"{language}/{mode}: {'PASS' if passed else 'FAIL'} ({results[-1]['screenshots']} screenshots)", flush=True)
        if not passed:
            raise SystemExit(process.stdout + process.stderr + report)
manifest = shots / "results.json"
previous = json.loads(manifest.read_text()) if manifest.exists() else []
merged = {(r["language"], r["test"]): r for r in previous}
merged.update({(r["language"], r["test"]): r for r in results})
manifest.write_text(json.dumps(list(merged.values()), indent=2) + "\n")
