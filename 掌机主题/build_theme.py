#!/usr/bin/env python3
"""Kawagotchiii muOS 主题：用游戏里现成的背景、三只立绘和像素字体生成 .muxthm。

用法：python3 掌机主题/build_theme.py --out <输出目录> [--version <主题版本串>]
- 只做整图合成（背景 + 半透明面板 + 原立绘等比缩放），不画角色、不改五官。
- 640x480（RG35XX SP）和 720x480（RG34XX）各一套壁纸；配色 scheme 共用。
- 同时出一张模拟列表的预览图，方便上卡前先看效果（真机以掌机截图为准）。
"""
import argparse
import shutil
import zipfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "小游戏LOVE" / "assets"
FONT = ASSETS / "font" / "fusion-pixel-12px-zh_hans.ttf"

CREAM = (255, 248, 234)
BROWN = (90, 70, 50)
ORANGE = (246, 183, 60)

HEADER = 44
FOOTER = 44
CONTENT_ROWS = 8
CONTENT_PADDING_LEFT = 16
CONTENT_PADDING_TOP = 8
# muOS 从页眉下 2 像素开始，再加上面偏移；最后一行留在壁纸面板的 y=430 以内。
CONTENT_TOP = HEADER + 2 + CONTENT_PADDING_TOP
CONTENT_HEIGHT = 480 - FOOTER - 6 - CONTENT_TOP
PANEL_W = {640: 380, 720: 420}
# 主菜单要给三只留位置，面板窄一点
LAUNCH_PANEL_W = {640: 290, 720: 330}
BOX_WIDTH = 280
BOX_RIGHT_PAD = 14  # 2606 原厂 480p 配置的封面内边距

# 每个界面用哪张背景、角下站谁
SCREENS = {
    "default":  ("bg_forest.png", ["chiikawa"]),
    "muxlaunch": ("bg.png", ["chiikawa", "hachiware", "usagi"]),
    # 游戏列表右边要显示游戏封面，不放角色
    "muxplore": ("bg_home.png", []),
    "muxconfig": ("bg_cafe.png", ["hachiware"]),
}


def fit_bg(name, w):
    im = Image.open(ASSETS / name).convert("RGBA")
    if w != im.width:
        x = (im.width - w) // 2
        im = im.crop((x, 0, x + w, im.height))
    return im


def compose(name, chars, w, h=480, pw=None):
    bg = fit_bg(name, w)
    # 背景稍微柔一点、提亮，列表文字更好认
    soft = bg.filter(ImageFilter.GaussianBlur(1.2))
    soft = Image.blend(soft, Image.new("RGBA", soft.size, CREAM + (255,)), 0.18)
    layer = Image.new("RGBA", soft.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    pw = pw or PANEL_W[w]
    d.rounded_rectangle((12, HEADER + 6, 12 + pw, h - FOOTER - 6), radius=16,
                        fill=CREAM + (215,), outline=BROWN + (90,), width=2)
    out = Image.alpha_composite(soft, layer)
    # 右下角站角色：原图等比放大 1.5 倍（像素风用最近邻）
    x_right = w - 14
    for c in reversed(chars):
        sp = Image.open(ASSETS / f"{c}.png").convert("RGBA")
        s = 1.5 if len(chars) == 1 else (1.0 if w == 720 else 0.88)
        sp = sp.resize((int(sp.width * s), int(sp.height * s)), Image.NEAREST)
        x = x_right - sp.width
        y = h - FOOTER - 4 - sp.height
        out.alpha_composite(sp, (x, y))
        x_right = x + 14
    return out.convert("RGB")


def hx(c):
    return '%02X%02X%02X' % c


# 沿用 muOS 自带 MustardOS 主题（2606）的 global.ini 作为基准。
OVERRIDES = {
    "background": {"BACKGROUND": hx(CREAM), "BACKGROUND_GRADIENT_COLOR": hx(CREAM)},
    "header": {"HEADER_BACKGROUND": hx(CREAM), "HEADER_BACKGROUND_ALPHA": 235,
               "HEADER_TEXT": hx(BROWN)},
    "footer": {"FOOTER_BACKGROUND": hx(CREAM), "FOOTER_BACKGROUND_ALPHA": 235,
               "FOOTER_TEXT": hx(BROWN)},
    # 导航提示有独立配色，不能只换 FOOTER_TEXT。
    "navigation": {
        f"NAV_{button}_{part}": hx(BROWN)
        for button in ("LR", "UD", "A", "B", "C", "X", "Y", "Z", "MENU")
        for part in ("GLYPH", "TEXT")
    },
    # 帮助弹窗也用 [navigation] 的按键提示，需要对应的浅底。
    "help": {"HELP_BACKGROUND": hx(CREAM), "HELP_BORDER": hx(BROWN),
             "HELP_CONTENT": hx(BROWN), "HELP_TITLE": hx(BROWN)},
    "date": {"DATETIME_TEXT": hx(BROWN)},
    "battery": {"BATTERY_NORMAL": hx(BROWN), "BATTERY_ACTIVE": "6DBE45", "BATTERY_LOW": "E0604E"},
    "network": {"NETWORK_NORMAL_ALPHA": 0, "NETWORK_ACTIVE": hx(BROWN)},
    "bluetooth": {"BLUETOOTH_NORMAL_ALPHA": 0, "BLUETOOTH_ACTIVE": hx(BROWN)},
    "list": {
        "LIST_DEFAULT_RADIUS": 12, "LIST_DEFAULT_BACKGROUND": hx(CREAM),
        "LIST_DEFAULT_TEXT": hx(BROWN), "LIST_DEFAULT_GLYPH_RECOLOUR": hx(BROWN),
        "LIST_DISABLED_TEXT": "B09A80",
        "LIST_FOCUS_BACKGROUND": hx(ORANGE), "LIST_FOCUS_TEXT": hx(BROWN),
        "LIST_FOCUS_GLYPH_RECOLOUR": hx(BROWN),
        "LIST_DEFAULT_BORDER_WIDTH": 0, "LIST_FOCUS_BORDER_WIDTH": 0,
        "LIST_DEFAULT_SHADOW_ALPHA": 0, "LIST_FOCUS_SHADOW_ALPHA": 0,
    },
    # 主菜单用列表、不用图标格子
    "grid": {"COLUMN_COUNT": 0, "ROW_COUNT": 0},
}


def build_scheme():
    base = (Path(__file__).resolve().parent / "base_global_2606.ini").read_text().splitlines()
    out, sec, done = [], None, set()

    def flush(sec):
        for k, v in OVERRIDES.get(sec, {}).items():
            if (sec, k) not in done:
                out.append(f"{k} = {v}")

    for line in base:
        t = line.strip()
        if t.startswith("[") and t.endswith("]"):
            if sec:
                flush(sec)
            sec = t[1:-1]
        elif "=" in t and not t.startswith(";") and sec in OVERRIDES:
            k = t.split("=", 1)[0].strip()
            if k in OVERRIDES[sec]:
                line = f"{k} = {OVERRIDES[sec][k]}"
                done.add((sec, k))
        out.append(line)
    if sec:
        flush(sec)
    return "\n".join(out) + "\n"


def misc(content_width):
    return f"""
[misc]
CONTENT_ITEM_COUNT = {CONTENT_ROWS}
CONTENT_HEIGHT = {CONTENT_HEIGHT}
CONTENT_WIDTH = {content_width}
CONTENT_PADDING_LEFT = {CONTENT_PADDING_LEFT}
CONTENT_PADDING_TOP = {CONTENT_PADDING_TOP}
NAVIGATION_TYPE = 0
"""


def preview(wall, w, items, title, content_width, buttons):
    """模拟列表效果，主菜单效果图缩小后用作主题选择器预览。"""
    im = wall.convert("RGBA")
    d = ImageDraw.Draw(im)
    f = ImageFont.truetype(str(FONT), 24)
    fh = ImageFont.truetype(str(FONT), 18)
    d.rectangle((0, 0, w, HEADER), fill=CREAM + (235,))
    d.text((w // 2, HEADER // 2), title, font=fh, fill=BROWN, anchor="mm")
    d.text((w - 12, HEADER // 2), "▮▮▮ 12:00", font=fh, fill=BROWN, anchor="rm")
    d.rectangle((0, 480 - FOOTER, w, 480), fill=CREAM + (235,))
    d.text((20, 480 - FOOTER // 2), buttons, font=fh, fill=BROWN, anchor="lm")
    y = CONTENT_TOP
    rowh = CONTENT_HEIGHT // CONTENT_ROWS
    for i, t in enumerate(items):
        if i == 0:
            d.rounded_rectangle((CONTENT_PADDING_LEFT, y, CONTENT_PADDING_LEFT + content_width - 1,
                                 y + rowh - 3), radius=12, fill=ORANGE)
        d.text((CONTENT_PADDING_LEFT + 36, y + (rowh - 2) // 2), t, font=f, fill=BROWN, anchor="lm")
        y += rowh
    return im.convert("RGB")


def box_art():
    """游戏封面：标题画面裁上半，缩到 280 宽，放在列表右下不挡字。"""
    p = Path(__file__).resolve().parent / "title_screen.png"
    im = Image.open(p).convert("RGB").crop((0, 0, 720, 345))
    return im.resize((BOX_WIDTH, round(345 * BOX_WIDTH / 720)), Image.LANCZOS)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--version", default="2606.0")
    a = ap.parse_args()
    src = a.out / "Kawagotchiii"
    if src.exists():
        shutil.rmtree(src)
    (src / "scheme").mkdir(parents=True)
    (src / "name.txt").write_text("Kawagotchiii\n")
    (src / "version.txt").write_text(a.version + "\n")
    (src / "credits.txt").write_text(
        "Kawagotchiii theme.\n"
        "Backgrounds and characters from the Kawagotchiii game.\n"
        "Font: muOS default (mockup font: Fusion Pixel 12px, SIL OFL 1.1).\n")
    # 沿用 muOS 自带字体，Fusion Pixel 仅用于预览。
    (src / "scheme" / "global.ini").write_text(build_scheme())
    for w in (640, 720):
        res = src / f"{w}x480"
        (res / "image" / "wall").mkdir(parents=True)
        (res / "scheme").mkdir(parents=True)
        launch_width = LAUNCH_PANEL_W[w] - 8
        # 封面靠右显示，浏览列表的选中框与封面之间留 8 像素。
        explore_width = w - CONTENT_PADDING_LEFT - BOX_WIDTH - BOX_RIGHT_PAD - 8
        (res / "scheme" / "default.ini").write_text(misc(PANEL_W[w] - 8))
        (res / "scheme" / "muxlaunch.ini").write_text(misc(launch_width))
        (res / "scheme" / "muxplore.ini").write_text(misc(explore_width))
        for screen, (bg, chars) in SCREENS.items():
            compose(bg, chars, w, pw=LAUNCH_PANEL_W[w] if screen == "muxlaunch" else None).save(res / "image" / "wall" / f"{screen}.png", optimize=True)
        wall = Image.open(res / "image" / "wall" / "muxlaunch.png")
        pv = preview(wall, w, ["Explore Content", "Collection", "History", "Applications",
                              "Information", "Configuration", "Reboot", "Shutdown"],
                     "MAIN MENU", launch_width, "A Select")
        pv.resize((int(w * 0.45), int(480 * 0.45)), Image.LANCZOS).save(res / "preview.png")
        pv.save(a.out / f"效果图_主菜单_{w}x480.png")
        wall2 = Image.open(res / "image" / "wall" / "muxplore.png")
        pv2 = preview(wall2, w, ["Kawagotchiii"], "PORTS", explore_width, "A Open    B Back")
        box = box_art()
        pv2.paste(box, (w - box.width - BOX_RIGHT_PAD, 480 - FOOTER - box.height - 10))
        pv2.save(a.out / f"效果图_游戏列表_{w}x480.png")
    box_art().save(a.out / "Kawagotchiii_box.png")
    pkg = a.out / "Kawagotchiii.muxthm"
    with zipfile.ZipFile(pkg, "w", zipfile.ZIP_DEFLATED) as z:
        for f in sorted(src.rglob("*")):
            if f.is_file():
                z.write(f, f.relative_to(src).as_posix())
    print("OK", pkg, pkg.stat().st_size)


if __name__ == "__main__":
    main()
