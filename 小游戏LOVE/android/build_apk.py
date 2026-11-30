#!/usr/bin/env python3
"""把游戏打成安卓 APK（love-android 11.5 官方 embed 方式），给 Fold8 预览用。

用法：
  source ~/.local/android-env.sh
  python3 -I 小游戏LOVE/android/build_apk.py \
      --base-apk <love-11.5-android-embed-norecording.apk> --apktool <apktool_x.jar> \
      --keystore /path/to/Chiikawa/签名/chiikawa-release.jks \
      --work /path/to/tmp/Chiikawa/<日期>/apk/work --out <输出目录> \
      --version-name 1.0 --version-code 1

- 官方发行包只解包、换资源后重新打包，里面的脚本不执行。
- 游戏内容与网页版同一套：tools/package_assets.py（不含 tests/，--handheld 缩图）+ web_trim（去掉未上架服装图）。
- 签名密码从 macOS 钥匙串（chiikawa-android-keystore）读到环境变量交给 apksigner，不落盘、不打印。
"""
import argparse
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
sys.path.insert(0, str(GAME / "tools"))
sys.path.insert(0, str(GAME / "web"))
from package_assets import build as build_love  # noqa: E402
from build_web import web_trim  # noqa: E402

BASE_SHA256 = "c9d28a1e603b6b6067bf5abf16239e566e1c492c034e7da6c05f1f14f4f9b117"  # love-11.5-android-embed-norecording.apk
OLD_PKG, NEW_PKG = "org.love2d.android", "com.ludan592.chiikawa"
LABEL = "Kawagotchiii"
ICON = GAME.parent / "web_build/apple-touch-icon.png"
ICON_SIZES = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
BT = Path.home() / "Library/Android/sdk/build-tools/36.0.0"
KEYCHAIN_ITEM = "chiikawa-android-keystore"


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def run(cmd, **kw):
    print("+", " ".join(str(c) for c in cmd[:4]), "…" if len(cmd) > 4 else "")
    subprocess.run([str(c) for c in cmd], check=True, **kw)


def patch_manifest(path):
    text = path.read_text()
    text = text.replace(f'package="{OLD_PKG}"', f'package="{NEW_PKG}"')
    # androidx 运行时按「包名.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION」找权限；startup provider 授权名也要跟包名，
    # 否则和别的 LÖVE 应用撞名装不上。Activity 类名保持 org.love2d.android.GameActivity（写的是全名，不受影响）。
    for suffix in (".DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION", ".androidx-startup"):
        text = text.replace(OLD_PKG + suffix, NEW_PKG + suffix)
    n_label = text.count('android:label="LÖVE for Android"')
    text = text.replace('android:label="LÖVE for Android"', f'android:label="{LABEL}"')
    n_orient = text.count('android:screenOrientation="landscape"')
    text = text.replace('android:screenOrientation="landscape"', 'android:screenOrientation="sensorLandscape"')
    # Fold8 折叠/展开时不进「尺寸兼容模式」，交给 LÖVE 的 resize（游戏按窗口大小重排虚拟键）。
    text = text.replace('android:resizeableActivity="false"', 'android:resizeableActivity="true"')
    if n_label != 2 or n_orient != 1 or f'package="{NEW_PKG}"' not in text:
        raise SystemExit(f"Manifest anchors changed (label={n_label}, orientation={n_orient})")
    path.write_text(text)


def patch_apktool_yml(path, version_name, version_code):
    text = path.read_text()
    text = re.sub(r"versionCode: .*", f"versionCode: {version_code}", text)
    text = re.sub(r"versionName: .*", f"versionName: '{version_name}'", text)
    # 音频本身已压缩；不再 deflate，PhysFS 读 APK 资源时可以直接 seek（流式 BGM）。
    for ext in ("ogg", "wav", "mp3"):
        if f"\n- {ext}\n" not in text:
            text = text.replace("doNotCompress:\n", f"doNotCompress:\n- {ext}\n")
    path.write_text(text)


def patch_icons(res):
    from PIL import Image
    with Image.open(ICON) as src:
        icon = src.convert("RGBA")
    for dpi, size in ICON_SIZES.items():
        target = res / f"drawable-{dpi}/love.png"
        if not target.exists():
            raise SystemExit(f"Missing icon slot {target}")
        icon.resize((size, size), Image.Resampling.LANCZOS).save(target, optimize=True)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--base-apk", type=Path, required=True)
    p.add_argument("--apktool", type=Path, required=True)
    p.add_argument("--keystore", type=Path, required=True)
    p.add_argument("--work", type=Path, required=True)
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--version-name", default="1.0")
    p.add_argument("--version-code", type=int, default=1)
    p.add_argument("--alias", default="chiikawa")
    p.add_argument("--no-trial", dest="trial", action="store_false", help="不写 trial.flag（正式版，不送 99999 金币）")
    a = p.parse_args()

    if sha256(a.base_apk) != BASE_SHA256:
        raise SystemExit("Base APK SHA-256 mismatch")
    for d in (a.work, a.out):
        if d.resolve() == GAME or GAME in d.resolve().parents:
            raise SystemExit("work/out must be outside 小游戏LOVE")
    a.work.mkdir(parents=True, exist_ok=True)
    a.out.mkdir(parents=True, exist_ok=True)

    # 1) game.love（不含 tests/）
    with tempfile.TemporaryDirectory(prefix="stage-", dir=a.work) as tmp:
        stage = Path(tmp) / "stage"
        (stage / "chiikawa").mkdir(parents=True)
        build_love(GAME, stage, Path(tmp) / "portmaster.zip", handheld=True)
        love_bytes = web_trim((stage / "chiikawa/chiikawa.love").read_bytes())
    import io, zipfile
    names = zipfile.ZipFile(io.BytesIO(love_bytes)).namelist()
    if any(n.startswith("tests/") for n in names) or "main.lua" not in names:
        raise SystemExit("game.love content check failed")
    love_path = a.work / "game.love"
    love_path.write_bytes(love_bytes)
    print(f"game.love {len(love_bytes)/1e6:.1f} MB, {len(names)} files")

    # 2) 解包官方 embed APK
    dec = a.work / "dec"
    if dec.exists():
        shutil.rmtree(dec)
    run(["java", "-jar", a.apktool, "d", "-f", "-o", dec, a.base_apk])
    assets = dec / "assets"
    for placeholder in ("main.lua", "main.love"):  # 官方包里的示例游戏
        (assets / placeholder).unlink()
    shutil.rmtree(assets / "a")
    # love-android 11.5 embed 版只从 assets/ 根目录读解开的游戏（main.lua 在根）；assets/game.love 只在
    # 「用 LÖVE 打开 .love 文件」的 intent 路径才会被复制加载，embed 启动时不读（2026-11-06 模拟器实测：找不到游戏）。
    with zipfile.ZipFile(love_path) as z:
        for info in z.infolist():
            target = (assets / info.filename).resolve()
            if assets.resolve() not in target.parents:
                raise SystemExit(f"Unsafe path in game.love: {info.filename}")
        z.extractall(assets)
    if a.trial:
        # 试玩版（2026-11-06）：游戏读到包根目录的 trial.flag 就把三只钱包补到 99999（见 trial.lua）。只有 APK 写它。
        (assets / "trial.flag").write_text("trial coins 99999\n")
    patch_manifest(dec / "AndroidManifest.xml")
    patch_apktool_yml(dec / "apktool.yml", a.version_name, a.version_code)
    patch_icons(dec / "res")

    # 3) 重新打包 → zipalign → apksigner
    unsigned = a.work / "unsigned.apk"
    aligned = a.work / "aligned.apk"
    run(["java", "-jar", a.apktool, "b", "-f", "-o", unsigned, dec])
    run([BT / "zipalign", "-P", "16", "-f", "4", unsigned, aligned])
    final = a.out / f"Chiikawa-android-{a.version_name}.apk"
    pw = subprocess.run(["security", "find-generic-password", "-s", KEYCHAIN_ITEM, "-w"],
                        capture_output=True, text=True, check=True).stdout.strip()
    env = dict(os.environ, CHII_KS_PASS=pw)
    run([BT / "apksigner", "sign", "--ks", a.keystore, "--ks-key-alias", a.alias,
         "--ks-pass", "env:CHII_KS_PASS", "--key-pass", "env:CHII_KS_PASS",
         "--out", final, aligned], env=env)
    run([BT / "apksigner", "verify", "--verbose", final])
    print(f"OK {final}  {final.stat().st_size} bytes  sha256={sha256(final)}")


if __name__ == "__main__":
    main()
