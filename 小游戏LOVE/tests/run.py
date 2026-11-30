#!/usr/bin/env python3
"""Run serially: life/reload share an isolated identity unique to this runner."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile
import io
import fcntl
import re
import time
import atexit
import sys
import json

game = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("--love", default=str(Path.home() / "Applications/love.app/Contents/MacOS/love"))
parser.add_argument("--modes", nargs="+", default=["life", "reload", "playbot", "outing", "daytime", "toubatsu", "dodge", "balance", "trio", "i18n", "roam", "anim", "home2", "life2", "cutscene", "festival", "contest", "mp", "visits", "readfix", "minigames", "cooking", "encounters", "outfits", "wallet", "pantry", "logic", "ui", "audio", "sfx", "perf", "text", "layout", "touch"])
parser.add_argument("--layout-suite", choices=["full", "b2"], default="full", help="layout coverage; b2 checks only the assigned B2 items")
parser.add_argument("--languages", nargs="+", default=["zh", "ja", "en"])
parser.add_argument("--shots", type=Path, help="Override capture root (festival: 测试截图/节日; contest: 测试截图/比赛)")
parser.add_argument("--gif", action="store_true")
parser.add_argument("--dates", nargs="+", default=["2026-10-31", "2026-12-24", "2026-01-01", "2026-07-07", "2026-03-15"],
                    help="festival mode runs once per date and language")
parser.add_argument("--playbot-seconds", type=float, default=120, help="minimum simulated seconds per language; directed coverage always finishes")
parser.add_argument("--playbot-seed", type=int, default=20261024)
parser.add_argument("--playbot-days", type=int, default=45, help="active simulated days per language (minimum 41)")
parser.add_argument("--stress-seconds", type=int, default=900, help="random-key stress seconds per language (minimum 600)")
parser.add_argument("--isolated", action="store_true", help="unique save identity and explicit output directory; bypass legacy test lock")
args = parser.parse_args()
if args.isolated and args.shots is None:
    parser.error("--isolated requires --shots with a private output directory")
if args.shots:
    args.shots = args.shots.resolve()
if args.isolated:
    scratch = args.shots / "scratch"
    scratch.mkdir(parents=True, exist_ok=True)
    tempfile.tempdir = str(scratch)
    os.environ["TMPDIR"] = str(scratch)
# 所有 worktree 使用同一个测试存档；整批持锁，并避让仍在运行的旧版测试脚本。
test_marker = Path(tempfile.gettempdir()) / f"chiikawa-love-tests-{os.getpid()}.registered"
test_marker.touch()
atexit.register(test_marker.unlink, missing_ok=True)
test_lock = (Path(tempfile.gettempdir()) / "chiikawa-love-tests.lock").open("a")
if not args.isolated:
    fcntl.flock(test_lock, fcntl.LOCK_EX)
def wait_for_other_tests():
    if args.isolated:
        return
    announced = False
    while True:
        busy = []
        for line in subprocess.check_output(["ps", "-axo", "pid=,args="], text=True, errors="replace").splitlines():
            fields = line.strip().split(None, 1)
            if len(fields) != 2 or int(fields[0]) == os.getpid():
                continue
            command = fields[1]
            love = re.match(r"\S*/love\s", command) and "小游戏LOVE" in command
            registered = (Path(tempfile.gettempdir()) / f"chiikawa-love-tests-{fields[0]}.registered").exists()
            runner = (not registered and re.match(r"(?:\S*/)?(?:python[\d.]*|Python)\s", command)
                      and "小游戏LOVE/tests/run.py" in command)
            if love or runner:
                busy.append(fields[0])
        if not busy:
            return
        if not announced:
            print("WAIT other Chiikawa tests (shared save), PIDs: " + ", ".join(busy), flush=True)
            announced = True
        time.sleep(2)
wait_for_other_tests()
# 兼容 cx3 版运行器使用的 /tmp 锁：两把锁固定顺序获取，不会互相死锁。
if not args.isolated and os.path.realpath("/tmp") != os.path.realpath(tempfile.gettempdir()):
    serial_lock = open("/tmp/chiikawa-love-tests.lock", "a+")
    fcntl.flock(serial_lock, fcntl.LOCK_EX)
# life/reload 同一轮共用这个运行器独有的存档身份，旧版测试误写也碰不到本轮存档。
test_identity = (None if args.isolated else os.environ.get("CHII_TEST_IDENTITY")) or f"chiikawa_pet_test_{os.getpid()}"
shots = args.shots or game.parents[1] / "Chiikawa/测试截图/自由活动"
contest_shots = args.shots or game.parents[1] / "Chiikawa/测试截图/比赛"
cast_shots = args.shots or game.parents[1] / "Chiikawa/测试截图/配角"
perf_shots = args.shots or game.parents[1] / "Chiikawa/测试截图/性能"
festival_shots = args.shots or game.parents[1] / "Chiikawa/测试截图/节日"
ui_shots = args.shots or game.parents[1] / "Chiikawa/测试截图/界面"
layout_failed = False
shots.mkdir(parents=True, exist_ok=True)
# 夹具只在测试目录生成；绝不放入游戏 assets 或发布包。
fixture = shots / "fixtures" / test_identity
fixture.mkdir(parents=True, exist_ok=True)
silent = fixture / "silent.ogg"
subprocess.run([shutil.which("ffmpeg") or "ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi",
                "-i", "anullsrc=r=22050:cl=mono", "-t", "2", "-c:a", "libvorbis", str(silent)], check=True)
sfx_fixture=fixture / "sfx.ogg"
subprocess.run([shutil.which("ffmpeg") or "ffmpeg", "-y", "-loglevel", "error", "-i",
                str(game / "assets/sfx/fallback/coin_1.wav"), "-ac", "2", "-c:a", "libvorbis", str(sfx_fixture)], check=True)

MP_PORTS = [0]
def check_mp_results(scenario, texts):
    """Cross-process checks for the three-handheld scenarios (texts: role -> result.txt content)."""
    def lines(role, prefix):
        return [l for l in texts[role].splitlines() if l.startswith(prefix)]
    def parse(line):
        return dict(re.findall(r"(\w+)=([^\s]+)", line))
    for role, text in texts.items():
        assert "FAIL " not in text, f"{scenario}/{role}: FAIL in result"
    if scenario == "full":
        finals = {r: parse(lines(r, "FINAL")[0]) for r in texts}
        for r, f in finals.items():
            assert lines(r, "DONE"), f"{r} did not finish back at the ramen shop"
        ref = finals["host"]
        for r, f in finals.items():
            assert f["chars"] == ref["chars"], f"characters differ: {f['chars']} vs {ref['chars']}"
            assert f["scores"] == ref["scores"], f"final scores differ on {r}: {f['scores']} vs {ref['scores']}"
            assert f["ranks"] == ref["ranks"], f"ranks differ on {r}"
            seat = int(f["me"]); ranks = [int(x) for x in f["ranks"].split(",")]
            assert int(f["rank"]) == ranks[seat - 1], f"{r}: own rank matches the table"
            assert f["won"] == str(ranks[seat - 1] == 1 and int(f["scores"].split(",")[seat - 1]) > 0).lower()
        seats = sorted(int(f["me"]) for f in finals.values())
        assert seats == [1, 2, 3], f"three distinct seats: {seats}"
        assert len(set(ref["chars"].split(","))) == 3
        for rnd in ("1", "2"):
            inter = {r: lines(r, f"INTER {rnd} ") for r in texts}
            assert all(len(v) == 1 for v in inter.values()), f"round {rnd} summary missing"
            vals = {r: parse(v[0])["scores"] for r, v in inter.items()}
            assert len(set(vals.values())) == 1, f"round {rnd} scores differ: {vals}"
        for r in ("c1", "c2"):
            f = finals[r]; ratio = int(f["snaps"]) / max(1, int(f["frames"]))
            assert 0.2 <= ratio <= 0.36, f"{r}: snapshot rate {ratio:.3f} per logic frame (expect ~1/3 = 20 Hz)"
        c2_chars = parse(lines("c2", "MATCH")[0])["chars"]
        assert "6" in ref["chars"].split(","), "an Rakko (6) seat exists because c2 picked it"
    elif scenario == "drop":
        assert lines("host", "DONE"), "host finished"
        assert lines("host", "TAKEOVER1") and lines("host", "TAKEOVER2"), "AI took over both seats"
        assert lines("c2", "LEFT"), "c2 left through the menu"
        assert lines("c1", "C1 HARD EXIT"), "c1 was killed"
    elif scenario == "hostdrop":
        for r in ("c1", "c2"):
            ls = lines(r, "HOSTLOST")
            assert ls and parse(ls[0])["coins"] == "100", f"{r}: returned to the shop with coins untouched"
        assert lines("host", "HOST HARD EXIT")

def run_mp(language, out, love):
    """mp mode: one unit process + three scenarios of 3 LÖVE processes each (all 127.0.0.1)."""
    speed = os.environ.get("CHII_MP_SPEED", "4")
    def start(role, scenario, d, port, disc, targets, extra=None):
        d.mkdir(parents=True, exist_ok=True)
        (d / "result.txt").unlink(missing_ok=True)
        env = dict(os.environ, CHII_TEST="mp", CHII_LANG=language, CHII_SHOTS=str(d), CHII_MP_ROLE=role, CHII_MP_SCENARIO=scenario,
                   CHII_TEST_IDENTITY=f"{test_identity}_mp_{role}_{scenario}_{language}", CHII_SPEED=speed,
                   CHII_NET_PORT=str(port), CHII_NET_DISC=str(disc), CHII_NET_TARGETS=targets,
                   CHII_SFX_FIXTURE=str(sfx_fixture), CHII_VOICE_FIXTURE=str(silent))
        env.update(extra or {})
        log = (d / "love.log").open("w")
        return subprocess.Popen([love, str(game)], env=env, stdout=log, stderr=subprocess.STDOUT), log
    def finish_all(procs, timeout):
        deadline = time.monotonic() + timeout
        for role, (p, log) in procs.items():
            try:
                p.wait(timeout=max(1, deadline - time.monotonic()))
            except subprocess.TimeoutExpired:
                p.kill(); p.wait(); raise SystemExit(f"FAIL {language}/mp: {role} timed out")
            finally:
                log.close()
    only = os.environ.get("CHII_MP_ONLY", "unit,full,drop,hostdrop").split(",")   # 调试用：只跑其中几个场景
    unit_dir = out / "unit"
    if "unit" in only:
        procs = {"unit": start("unit", "unit", unit_dir, 48510, 48500, "127.0.0.1:48500")}
        finish_all(procs, 120)
        text = (unit_dir / "result.txt").read_text() if (unit_dir / "result.txt").exists() else ""
        if "mp unit=OK" not in text or "FAIL " in text:
            raise SystemExit(f"FAIL {language}/mp/unit: {unit_dir / 'love.log'}")
    for k, scenario in enumerate(("full", "drop", "hostdrop")):
        if scenario not in only:
            continue
        MP_PORTS[0] += 1
        base = 48600 + 20 * MP_PORTS[0]
        disc = {"host": base + 1, "c1": base + 2, "c2": base + 3}
        targets = f"127.0.0.1:{disc['c1']},127.0.0.1:{disc['c2']}"
        procs = {}
        for role in ("host", "c1", "c2"):
            procs[role] = start(role, scenario, out / scenario / role, base, disc[role], targets if role == "host" else "")
            time.sleep(0.3)
        finish_all(procs, 400)
        texts = {}
        for role in procs:
            f = out / scenario / role / "result.txt"
            texts[role] = f.read_text() if f.exists() else ""
            if not texts[role]:
                raise SystemExit(f"FAIL {language}/mp/{scenario}/{role}: no result: {out / scenario / role / 'love.log'}")
        try:
            check_mp_results(scenario, texts)
        except AssertionError as error:
            raise SystemExit(f"FAIL {language}/mp/{scenario}: {error}\n" + "\n".join(f"--- {r}\n{t}" for r, t in texts.items()))
        print(f"  PASS {language}/mp/{scenario}", flush=True)

# 原声「整句完整」检查记录（小游戏LOVE/tools/voice_check.py，2026-11-09）：每个在用片段都要四项全过且哈希一致。
if "voice" in args.modes:
    check = subprocess.run([sys.executable, str(game / "tools/voice_check.py"), "--verify-recorded"], capture_output=True, text=True)
    print(check.stdout.strip(), flush=True)
    if check.returncode:
        raise SystemExit("FAIL voice_check record (run tools/voice_check.py after changing any voice clip)")

for language in args.languages:
    for mode in args.modes:
        for date in args.dates if mode == "festival" else ["2026-03-15"]:
            wait_for_other_tests()
            out = perf_shots / language if mode == "perf" else ui_shots / language if mode == "ui" else cast_shots / language / mode if mode in ("visits", "minigames", "encounters") else festival_shots / language / date if mode == "festival" else contest_shots / language if mode == "contest" else shots / language / mode
            # 自定义根目录下按模式分开，避免 contest/ui/perf 的 result.txt 相互覆盖。
            if args.shots:
                out = args.shots / language / mode
                if mode == "festival":
                    out = out / date
            out.mkdir(parents=True, exist_ok=True)
            if mode == "mp":
                run_mp(language, out, args.love)
                print(f"PASS {language}/mp (" + " + ".join(os.environ.get("CHII_MP_ONLY","unit,full,drop,hostdrop").split(",")) + ")", flush=True)
                continue
            (out / "result.txt").unlink(missing_ok=True)
            (out / "runner.txt").unlink(missing_ok=True)
            if mode == "layout":
                (out / "layout.json").unlink(missing_ok=True)
            env = dict(os.environ, CHII_TEST=mode, CHII_LANG=language, CHII_DATE=date, CHII_SHOTS=str(out), CHII_TEST_IDENTITY=test_identity,
                       CHII_SFX_FIXTURE=str(sfx_fixture), CHII_SPEED=os.environ.get("CHII_SPEED", "4"), CHII_VOICE_FIXTURE=str(silent))
            env.pop("CHII_GIF", None)
            if mode == "layout":
                env["CHII_LAYOUT_SUITE"] = args.layout_suite
            if mode == "ui":
                env["CHII_SCREENSHOTS"] = "1"
            if args.gif and mode == "roam":
                env["CHII_GIF"] = "1"
            if mode == "playbot":
                env.update(CHII_PLAYBOT_SECONDS=str(args.playbot_seconds), CHII_PLAYBOT_SEED=str(args.playbot_seed),
                           CHII_PLAYBOT_DAYS=str(args.playbot_days), CHII_STRESS_SECONDS=str(args.stress_seconds), CHII_PLAYBOT_PHASE="run")
                checkpoint = out / "checkpoint.ready"
                checkpoint.unlink(missing_ok=True)
                with (out / "love.log").open("w") as log:
                    process = subprocess.Popen([args.love, str(game)], env=env, stdout=log, stderr=subprocess.STDOUT)
                    deadline = time.monotonic() + max(int(os.environ.get("CHII_RUN_TIMEOUT", "0")), 1800, args.playbot_seconds * 3)
                    try:
                        while process.poll() is None and not checkpoint.exists() and time.monotonic() < deadline:
                            time.sleep(.05)
                        if not checkpoint.exists():
                            raise SystemExit(f"FAIL playbot {language}: exit={process.poll()} checkpoint missing; {out / 'love.log'}")
                    finally:
                        if process.poll() is None:
                            process.kill()  # SIGKILL: love.quit cannot save or tidy up
                        process.wait()
                        (out / "runner.txt").write_text(f"playbot exit={process.returncode}; checkpoint={checkpoint.exists()}\n")
                env["CHII_PLAYBOT_PHASE"] = "resume"
                # Keep the long-run report, then append the independent cold restart report.
                main_report = (out / "result.txt").read_text() if (out / "result.txt").exists() else ""
                (out / "run_result.txt").write_text(main_report)
                with (out / "resume.log").open("w") as log:
                    result = subprocess.run([args.love, str(game)], env=env, stdout=log, stderr=subprocess.STDOUT, timeout=300)
                if result.returncode or not (out / "result.txt").exists() or "FAIL " in (out / "result.txt").read_text():
                    with (out / "runner.txt").open("a") as log:
                        log.write(f"restart exit={result.returncode}; report={(out / 'result.txt').is_file()}\n")
                    raise SystemExit(f"FAIL playbot restart {language}: exit={result.returncode}; {out / 'resume.log'}")
                (out / "result.txt").write_text(main_report + (out / "result.txt").read_text())
                print(f"PASS {language}/playbot + SIGKILL/restart", flush=True)
                continue
            with (out / "love.log").open("w") as log:
                try:
                    timeout = int(os.environ.get("CHII_RUN_TIMEOUT", "0")) or (900 if mode in ("layout", "text") else 300)
                    if mode == "perf":
                        # 全进程启动（含 LÖVE/SDL/窗口）单列；游戏内部时钟从 main.lua 开始。
                        ready = out / "first_frame.ready"
                        ready.unlink(missing_ok=True)
                        launched = time.monotonic()
                        process = subprocess.Popen([args.love, str(game)], env=env, stdout=log, stderr=subprocess.STDOUT)
                        first_frame_ms = None
                        try:
                            while process.poll() is None:
                                if first_frame_ms is None and ready.exists():
                                    first_frame_ms = (time.monotonic() - launched) * 1000
                                if time.monotonic() - launched > timeout:
                                    raise subprocess.TimeoutExpired(process.args, timeout)
                                time.sleep(.005)
                        finally:
                            if process.poll() is None:
                                process.kill()
                            process.wait()
                        result = subprocess.CompletedProcess(process.args, process.returncode)
                        metrics = out / "metrics.json"
                        if result.returncode == 0 and metrics.exists():
                            data = json.loads(metrics.read_text())
                            data["process_first_frame_ms"] = first_frame_ms
                            data["process_poll_resolution_ms"] = 5
                            metrics.write_text(json.dumps(data, indent=2) + "\n")
                    else:
                        result = subprocess.run([args.love, str(game)], env=env, stdout=log, stderr=subprocess.STDOUT, timeout=timeout)
                except subprocess.TimeoutExpired:
                    if mode != "layout":
                        raise
                    layout_failed = True
                    print(f"FAIL {language}/layout: timeout; {out / 'love.log'}", flush=True)
                    continue
            if result.returncode or not (out / "result.txt").is_file() or "FAIL " in (out / "result.txt").read_text():
                (out / "runner.txt").write_text(f"exit={result.returncode}; report={(out / 'result.txt').is_file()}\n")
                if mode == "layout":
                    layout_failed = True
                    print(f"FAIL {language}/layout: exit={result.returncode}, report={(out / 'result.txt').exists()}; {out / 'love.log'}", flush=True)
                    continue  # 收齐三语报告，不在第一种语言退出。
                raise SystemExit(f"FAIL {language}/{mode}/{date}: exit={result.returncode}, result_exists={(out / 'result.txt').is_file()}; {out / 'love.log'}")
            if mode == "smooth":
                assert len(list(out.glob("frame_*.png"))) == 600
                assert (out / "smooth.mp4").is_file()
            print(f"PASS {language}/{mode}" + (f"/{date}" if mode == "festival" else ""), flush=True)

if "layout" in args.modes:
    from layout_report import report as layout_report
    if not layout_report(shots, args.languages) or layout_failed:
        raise SystemExit(f"FAIL layout: {shots / 'report.md'}")

# 使用完整隔离副本验证“未来加入 assets/voice 也会被收包”，不改工作区的素材。
with tempfile.TemporaryDirectory(prefix="chiikawa-voice-package-") as tmp:
    copy = Path(tmp) / "game"
    shutil.copytree(game, copy)
    voices = copy / "assets/voice"
    voices.mkdir(exist_ok=True)
    shutil.copyfile(silent, voices / "packaging_silent.ogg")
    shutil.copyfile(sfx_fixture, copy / "assets/sfx/sfx_bite_3.ogg")
    (voices / "manifest.lua").write_text('return {usagi={yaha={"packaging_silent.ogg"}}}\n')
    subprocess.run(["bash", str(copy / "打包.sh"), "roam-test"], check=True, stdout=subprocess.DEVNULL)
    with zipfile.ZipFile(Path(tmp) / "ROM/Chiikawa养成_PortMaster_vroam-test.zip") as outer:
        metadata = json.loads(outer.read("chiikawa/port.json"))["attr"]
        assert metadata["title"] == "Kawagotchiii" and "Kawagotchiii" in metadata["desc"]
        assert "Chiikawa" not in metadata["desc"]
        with zipfile.ZipFile(io.BytesIO(outer.read("chiikawa/chiikawa.love"))) as inner:
            names = set(inner.namelist())
            assert {"persistence.lua", "economy.lua", "pantry.lua", "food_shop.lua", "wardrobe.lua", "activities.lua", "outings.lua", "outdoor.lua", "roam.lua", "voice.lua", "motion.lua", "particles.lua",
                    "festival.lua", "npc_festival.lua", "npc_anchors.lua", "npc_hats.lua", "assets/festival_npc/hats/rakko_christmas.png", "cast.lua", "net.lua", "mp.lua", "interact.lua", "study.lua", "visits.lua", "encounters.lua", "life.lua", "minigames.lua",
                    "interface.lua", "settings.lua", "bgm.lua", "scene_art.lua", "weapon_points.lua",
                    "toubatsu.lua", "toubatsu_rhythm.lua", "toubatsu_touch.lua", "rpg.lua", "rpg_shop.lua", "rpg_ui.lua",
                    "assets/rpg/book_base.png", "assets/rpg/chiikawa_hurt.png", "assets/rpg/chiikawa_down.png",
                    "assets/rpg/hachiware_hurt.png", "assets/rpg/hachiware_down.png", "assets/rpg/usagi_hurt.png", "assets/rpg/usagi_down.png",
                    "assets/bgm/bgm_hitorigotsu_loop.ogg",
                    "assets/voice/manifest.lua", "assets/voice/packaging_silent.ogg",
                    "sfx_events.lua", "assets/sfx/fallback/bite_1.wav", "assets/sfx/sfx_bite_3.ogg", "assets/sfx/音效清单.md"} <= names
            assert not any(name.startswith("tests/") for name in names)
            assert not {"cutscene.lua", "album.lua"} & names
            assert not any(name.startswith(("assets/cut/", "assets/album/")) for name in names)
            assert not any("usagi_act_daze_" in name or "hk_sausageroll" in name for name in names)
            # 官方原样留档不进包（游戏只读 assets/sfx/ 一级的裁剪副本），来源说明保留。
            assert not any(name.startswith("assets/sfx/official/") and name.endswith((".ogg", ".wav")) for name in names)
            assert {"assets/sfx/official/来源.md", "assets/sfx/fallback/wrong_1.wav"} <= names
print("PASS package includes cast/study/visits/life/minigames/festival/activities/roam/voice/bgm/interface/settings/sfx events/fallback/official Ogg/manifest; test fixtures excluded", flush=True)

# 可选降采样工具依赖 Pillow；验证打包副本和原逻辑尺寸，不修改正式素材。
subprocess.run(["python3", str(game / "tests/package_assets.py")], check=True)
subprocess.run([sys.executable, str(game / "tests/mood_faces.py")], check=True)
subprocess.run([sys.executable, str(game / "tests/assets_integrity.py"), "--output", str(shots / "assets_integrity.txt")], check=True)
subprocess.run([sys.executable, str(game / "tools/hachi_ears.py"), "check"], check=True)
subprocess.run([sys.executable, str(game / "tools/hachi_ears.py"), "selftest"], check=True)
subprocess.run([sys.executable, str(game / "tools/kyoryu_palette.py")], check=True)
if "audio" in args.modes:
    subprocess.run([sys.executable, str(game / "tests/audio_memory.py"), "--love", args.love,
                    "--output", str(shots / "audio_memory.txt")], check=True)
