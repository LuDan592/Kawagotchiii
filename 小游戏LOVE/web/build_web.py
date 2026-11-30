#!/usr/bin/env python3
"""Build the Safari/iPhone web version with love.js 11.4.1 (compatibility build, no pthreads).

Usage:
  python3 -I 小游戏LOVE/web/build_web.py --lovejs <dir containing love.js package/> [--out web_build]

The love.js package is the official npm tarball (npm pack love.js@11.4.1), unpacked elsewhere.
Nothing from it is executed: this script reads its compat love.js/love.wasm and the game.js template,
verifies their SHA-256, and renders the template exactly like its node CLI (index.js) would.
The .love is packed by tools/package_assets.py (same as 打包.sh; tests/ excluded) with --handheld,
which caps oversized PNGs at 720×480 and keeps logical sizes via asset_sizes.lua.
"""
import argparse
import hashlib
import json
import shutil
import sys
import tempfile
import uuid
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
sys.path.insert(0, str(GAME / "tools"))
from package_assets import build as build_love  # noqa: E402

PINNED = {  # love.js@11.4.1 from registry.npmjs.org (tarball sha1 4b3772a53713c2404b760ae794562d8a72d457ec)
    "src/compat/love.js": "12db012a5cf4e0661f9eaf154c4c10c3cba7a7db31e6a36856028bbaf5f942f0",
    "src/compat/love.wasm": "ecc9e098bb8af918d20fbe3f26d23495c5184ff6b5d203d2e4b27bf17a771d6f",
    "src/game.js": "223c6f5ca7d2bbe47e039f4101f51bab96ccc7e5ad02d4d3281162b28b6ec2c5",
}
# love.js 只在 beforeunload 时把存档写回 IndexedDB，iOS 常常不触发。暴露 FS 给页面，
# 由 index.html 在存档变化、切后台、关页时主动 syncfs。只加一句赋值，不改其他逻辑。
PATCH_FROM = 'FS.mkdir("/home/web_user/love");FS.mount(IDBFS,{},"/home/web_user/love");'
PATCH_TO = PATCH_FROM + 'Module["FS"]=FS;'


def web_trim(love_bytes):
    import io, re, zipfile
    src = zipfile.ZipFile(io.BytesIO(love_bytes))
    names = src.namelist()
    listed = set()
    for lua in ("outfits.lua", "outfits_ltd.lua"):
        if lua in names:
            listed |= set(re.findall(r'id *= *"([a-z0-9_]+)"', src.read(lua).decode("utf8")))
    pat = re.compile(r"^assets/(?:anim/)?outfit/(?:chiikawa|hachiware|usagi)_(.+?)(?:_(?:walk|run|hold|hold_hands|sit|hop|eat|act_[a-z_]+)_\d+)?\.png$")
    out, dropped = io.BytesIO(), 0
    with zipfile.ZipFile(out, "w") as dst:
        for info in src.infolist():
            m = pat.match(info.filename)
            if m and m.group(1) not in listed:
                dropped += 1; continue
            dst.writestr(info, src.read(info.filename))
    print(f"web_trim: 去掉未上架服装图 {dropped} 张")
    return out.getvalue()


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--lovejs", type=Path, required=True, help="unpacked npm package dir (contains package.json)")
    p.add_argument("--out", type=Path, default=GAME.parent / "web_build")
    p.add_argument("--memory", type=int, default=256 * 1024 * 1024, help="INITIAL_MEMORY bytes (heap still grows to 2 GiB)")
    p.add_argument("--scratch", type=Path, default=Path("/path/to/tmp_tests/web"))
    p.add_argument("--love-file", type=Path, help="debug only: use this prebuilt .love instead of packing the game")
    a = p.parse_args()

    pkg = a.lovejs.resolve()
    meta = json.loads((pkg / "package.json").read_text())
    if meta.get("name") != "love.js" or meta.get("version") != "11.4.1":
        raise SystemExit(f"Unexpected package {meta.get('name')}@{meta.get('version')}")
    for rel, want in PINNED.items():
        got = sha256(pkg / rel)
        if got != want:
            raise SystemExit(f"SHA-256 mismatch for {rel}: {got}")

    out = a.out.resolve()
    if out == GAME or GAME in out.parents:
        raise SystemExit("Output must not be inside 小游戏LOVE (it would be packed into the .love)")
    out.mkdir(parents=True, exist_ok=True)
    a.scratch.mkdir(parents=True, exist_ok=True)

    # 1) .love：与 打包.sh 同一套打包函数（不含 tests/），暂存目录与输出 zip 分开，绝不把 zip 写进被打包的目录。
    if a.love_file:
        love_bytes = a.love_file.read_bytes()
    else:
      with tempfile.TemporaryDirectory(prefix="stage-", dir=a.scratch) as tmp:
        stage = Path(tmp) / "stage"
        (stage / "chiikawa").mkdir(parents=True)
        zip_out = Path(tmp) / "portmaster.zip"
        build_love(GAME, stage, zip_out, handheld=True)
        love_bytes = (stage / "chiikawa/chiikawa.love").read_bytes()

    # 1b) 2026-11-02：143 MB 的包在 love.js 里点开始后黑屏（同一个包 Mac 上能跑，116 MB 时网页正常）。
    #     网页版只带已上架衣服的图；未上架的服装图（等审、等动作）留在掌机/电脑完整包里。
    love_bytes = web_trim(love_bytes)

    # 2) game.data + game.js（与 love.js CLI 处理单个 .love 的方式一致）
    (out / "game.data").write_bytes(love_bytes)
    metadata = {
        "package_uuid": str(uuid.uuid4()),
        "remote_package_size": len(love_bytes),
        "files": [{"filename": "/game.love", "crunched": 0, "start": 0, "end": len(love_bytes), "audio": False}],
    }
    template = (pkg / "src/game.js").read_text()
    for tag in ("{{{create_file_paths}}}", "{{{metadata}}}"):
        if template.count(tag) != 1:
            raise SystemExit(f"Template tag {tag} not found exactly once")
    game_js = template.replace("{{{create_file_paths}}}", "").replace("{{{metadata}}}", json.dumps(metadata))
    (out / "game.js").write_text(game_js)

    # 3) 引擎：兼容版（无 pthreads，iOS Safari 不需要 COOP/COEP）
    engine = (pkg / "src/compat/love.js").read_bytes()  # 按字节处理，不改换行符
    if engine.count(PATCH_FROM.encode()) != 1:
        raise SystemExit("love.js patch anchor not found exactly once")
    (out / "love.js").write_bytes(engine.replace(PATCH_FROM.encode(), PATCH_TO.encode()))
    shutil.copyfile(pkg / "src/compat/love.wasm", out / "love.wasm")

    # 4) 页面 + 主屏幕图标
    page = (HERE / "index.html").read_text()
    page = page.replace("__MEMORY__", str(a.memory)).replace("__DATA_SIZE__", str(len(love_bytes)))
    page = page.replace("__BUILD__", metadata["package_uuid"][:8])
    (out / "index.html").write_text(page)
    make_icon(out / "apple-touch-icon.png")
    shutil.copyfile(HERE / "serve.py", out / "serve.py")
    print(f"OK {out}  game.data={len(love_bytes)/1e6:.1f} MB  memory={a.memory >> 20} MiB")


def make_icon(path):
    from PIL import Image, ImageDraw
    size = 180
    bg = Image.new("RGBA", (size, size), (255, 236, 240, 255))
    draw = ImageDraw.Draw(bg)
    draw.ellipse((14, 26, 166, 178), fill=(255, 250, 238, 255))  # 柔和的米白圆底
    with Image.open(GAME / "assets/anim/chiikawa_idle_1.png") as src:
        char = src.convert("RGBA")
    box = char.getbbox()
    if box:
        char = char.crop(box)  # 只去掉透明边，不裁角色本身
    scale = min(140 / char.width, 140 / char.height)
    char = char.resize((max(1, round(char.width * scale)), max(1, round(char.height * scale))), Image.Resampling.LANCZOS)
    bg.alpha_composite(char, ((size - char.width) // 2, size - char.height - 14))
    bg.convert("RGB").save(path, optimize=True)


if __name__ == "__main__":
    main()
