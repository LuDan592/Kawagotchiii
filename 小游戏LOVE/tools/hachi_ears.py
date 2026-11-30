#!/usr/bin/env python3
"""小八耳根黑线：修复与检查。

耳朵蓝和头顶蓝之间不应有深色横带（原作是连成一片）。
  fix   <png...>   就地修复（只把「蓝—深色带—蓝」整列填成蓝）
  check [根目录]   检查所有小八服装图和动作帧；有残留则退出码 1
  selftest         把一条线故意画回去，检查必须抓到
"""
import sys
from collections import Counter
from pathlib import Path
import numpy as np
from PIL import Image

ASSETS = Path(__file__).resolve().parent.parent / 'assets'
OIDS = ['ana_crew', 'pk_fruit', 'pk_picnic', 'amaou', 'sh_retro', 'shinsengumi']
K = 9          # 带最厚 9 像素
TOL = 10


def _blue(p):
    r, g, b, a = [int(x) for x in p]
    return a > 200 and b > r + 40 and g > r + 20 and b >= g and b > 170


def _dark(p):
    r, g, b, a = [int(x) for x in p]
    return a > 200 and max(r, g, b) < 90


def base_blue(a):
    c = Counter(tuple(int(v) for v in p[:3]) for p in a.reshape(-1, 4) if _blue(p))
    return c.most_common(1)[0][0] if c else None


def _near(p, c, t=TOL):
    return p[3] > 200 and all(abs(int(p[i]) - c[i]) <= t for i in range(3))


def _badged_hat_border(a):
    r, g, b, alpha = [a[..., k].astype(np.int16) for k in range(4)]
    navy = ((alpha > 200) & (r < 80) & (g < 120) & (b >= 65)
            & (b <= 180) & (b >= r + 40) & (b >= g + 25))
    ys = np.nonzero(alpha > 0)[0]
    border = np.zeros(navy.shape, dtype=bool)
    if not len(ys):
        return border
    y0 = int(ys.min())
    navy[:y0] = False
    navy[y0 + max(16, a.shape[0] // 4):] = False
    seen = np.zeros(navy.shape, dtype=bool)
    pieces = []
    for y, x in zip(*np.nonzero(navy)):
        if seen[y, x]:
            continue
        stack = [(int(y), int(x))]
        seen[y, x] = True
        points = []
        while stack:
            yy, xx = stack.pop()
            points.append((yy, xx))
            for ny, nx in ((yy-1, xx), (yy+1, xx), (yy, xx-1), (yy, xx+1)):
                if (0 <= ny < navy.shape[0] and 0 <= nx < navy.shape[1]
                        and navy[ny, nx] and not seen[ny, nx]):
                    seen[ny, nx] = True
                    stack.append((ny, nx))
        yy, xx = np.array(points).T
        left, right = int(xx.min()), int(xx.max()) + 1
        top, bottom = int(yy.min()), int(yy.max()) + 1
        white = ((alpha[top:bottom, left:right] > 200)
                 & (a[top:bottom, left:right, :3].min(2) > 220))
        pieces.append((left, top, right, bottom, len(points), int(white.sum())))
    for left, top, right, bottom, area, white in pieces:
        if (area < 80 or right-left < 20 or bottom-top < 6
                or not a.shape[1]*.3 <= (left+right)/2 <= a.shape[1]*.7
                or white < 4):
            continue
        body = (left, top, right, bottom)
        pad = max(2, (right-left)//3)
        parts = [body]
        for ql, qt, qr, qb, qa, qw in pieces:
            if (qa >= 30 and qr-ql >= (right-left)*.75
                    and qb-qt <= max(8, (bottom-top)*.6)
                    and bottom-3 <= qt <= bottom+6 and qb <= bottom+8
                    and ql >= left-pad and qr <= right+pad):
                parts.append((ql, qt, qr, qb))
        for pl, pt, pr, pb in parts:
            border[max(0, pt-2):min(a.shape[0], pb+2),
                   max(0, pl-2):min(a.shape[1], pr+2)] = True
    return border


def _hat_only_run(a, run, border, dark):
    x, y, z = run
    for t in range(y + 1, z):
        if not dark(a[t, x]):
            continue
        if not border[t, x]:
            return False
        left = right = x
        while left > 0 and dark(a[t, left-1]):
            left -= 1
        while right + 1 < a.shape[1] and dark(a[t, right+1]):
            right += 1
        # A real horizontal ear seam extending outside the hat is still a fault,
        # including columns where that seam meets the brim.
        if not border[t, left:right+1].all():
            return False
    return True


def _round_ornament_border(a):
    """只读识别浅蓝圆帽饰的外描边；须同时有白纹及下垂黄流苏。"""
    r,g,b,alpha=[a[...,k].astype(np.int16) for k in range(4)]
    mask=((alpha>200)&(r>=55)&(r<220)&(g>=130)&(b>=175)
          &(b>=r+35)&(g>=r+15))
    ys=np.nonzero(alpha>0)[0];border=np.zeros(mask.shape,dtype=bool)
    if not len(ys):return border
    y0=int(ys.min());mask[:y0]=False;mask[y0+max(20,a.shape[0]//3):]=False
    seen=np.zeros(mask.shape,dtype=bool)
    for y,x in zip(*np.nonzero(mask)):
        if seen[y,x]:continue
        stack=[(int(y),int(x))];seen[y,x]=True;points=[]
        while stack:
            yy,xx=stack.pop();points.append((yy,xx))
            for ny,nx in ((yy-1,xx),(yy+1,xx),(yy,xx-1),(yy,xx+1)):
                if 0<=ny<a.shape[0] and 0<=nx<a.shape[1] and mask[ny,nx] and not seen[ny,nx]:
                    seen[ny,nx]=True;stack.append((ny,nx))
        yy,xx=np.array(points).T;left,right=int(xx.min()),int(xx.max())+1;top,bottom=int(yy.min()),int(yy.max())+1
        width,height=right-left,bottom-top
        if (len(points)<25 or width<10 or height<8 or not .7<=width/height<=1.6
                or not a.shape[1]*.3<=(left+right)/2<=a.shape[1]*.7):continue
        white=((alpha[top:bottom,left:right]>200)&(a[top:bottom,left:right,:3].min(2)>220))
        if int(white.sum())<4:continue
        # 黄色须在该圆饰正下方，不能把额发、普通蓝耳或白眼当成帽饰。
        cx=(left+right)//2;half=max(3,width//3);yb=min(a.shape[0],bottom+max(12,height))
        yellow=((alpha[max(top,bottom-2):yb,max(0,cx-half):min(a.shape[1],cx+half+1)]>200)
                &(r[max(top,bottom-2):yb,max(0,cx-half):min(a.shape[1],cx+half+1)]>170)
                &(g[max(top,bottom-2):yb,max(0,cx-half):min(a.shape[1],cx+half+1)]>140)
                &(b[max(top,bottom-2):yb,max(0,cx-half):min(a.shape[1],cx+half+1)]<145))
        if int(yellow.sum())<6:continue
        border[max(0,top-2):min(a.shape[0],bottom+2),max(0,left-2):min(a.shape[1],right+2)]=True
    return border



def find_runs(a, c=None):
    """逐列找 蓝 / 深色带 / 蓝 的竖向区间 (x, y上蓝, z下蓝)。"""
    c = c or base_blue(a)
    if c is None:
        return [], None
    H, W = a.shape[:2]
    ys = np.where(a[..., 3].max(1) > 0)[0]
    y0 = ys[0]
    h = int((ys[-1] - y0) * 0.5)
    res = []
    for x in range(W):
        y = y0
        while y < y0 + h:
            if _near(a[y, x], c) and y + 1 < H and not _near(a[y + 1, x], c) and a[y + 1, x, 3] > 0:
                z = y + 1
                while z < H and z <= y + K + 1 and a[z, x, 3] > 0 and not _near(a[z, x], c):
                    z += 1
                if z < H and z <= y + K + 1 and _near(a[z, x], c) and any(_dark(a[t, x]) for t in range(y + 1, z)):
                    res.append((x, y, z))
                    y = z
                    continue
            y += 1
    if res:
        hat = _badged_hat_border(a) | _round_ornament_border(a)
        res = [run for run in res if not _hat_only_run(a, run, hat, _dark)]
    return res, c


def find_hruns(a, c=None, upto=None):
    """逐行找 蓝 / 深色 / 蓝 的横向区间 (y, x左蓝, x右蓝)，用于抓陡峭的线尾。
    只在已有竖向修复的列附近用 (upto=那些列的范围)。"""
    c = c or base_blue(a)
    if c is None or not upto:
        return []
    xlo, xhi, ylo, yhi = upto
    W = a.shape[1]
    res = []
    for y in range(ylo, yhi + 1):
        x = xlo
        while x < xhi:
            if _near(a[y, x], c) and x + 1 < W and not _near(a[y, x + 1], c) and a[y, x + 1, 3] > 0:
                z = x + 1
                while z < W and z <= x + K + 1 and a[y, z, 3] > 0 and not _near(a[y, z], c):
                    z += 1
                if z < W and z <= x + 6 and _near(a[y, z], c) and any(_dark(a[y, t]) for t in range(x + 1, z)):
                    res.append((y, x, z))
                    x = z
                    continue
            x += 1
    return res


def fix_array(a):
    b = a.copy()
    res, c = find_runs(b)
    for x, y, z in res:
        for t in range(y + 1, z):
            b[t, x, :3] = c
    if res:
        box = (min(x for x, _, _ in res), max(x for x, _, _ in res),
               min(y for _, y, _ in res) - 4, max(z for _, _, z in res) + 4)
        box = (box[0] - 8, box[1] + 8, box[2], box[3])
        for y, x, z in find_hruns(b, c, box):
            for t in range(x + 1, z):
                b[y, t, :3] = c
    if not res:
        return b, res
    H, W = b.shape[:2]
    ymin = min(y for _, y, _ in res) - 3
    ymax = max(z for _, _, z in res) + 3
    # 清掉线尾留下的零星杂点：夹在两侧蓝色之间、紧挨已修列的小块
    for _ in range(4):
        ch = []
        for y in range(ymin, ymax):
            for x in range(1, W - 1):
                p = b[y, x]
                if p[3] < 200 or _near(p, c):
                    continue
                if not any(abs(x - rx) <= 3 and ry - 3 <= y <= rz + 3 for rx, ry, rz in res):
                    continue
                lr = _near(b[y, x - 1], c) and _near(b[y, x + 1], c)
                ud = _near(b[y - 1, x], c) and _near(b[y + 1, x], c)
                if lr or ud:
                    ch.append((x, y))
                    continue
                nb = sum(_near(b[y + dy, x + dx], c) for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)))
                if nb >= 3:
                    ch.append((x, y))
        for x, y in ch:
            b[y, x, :3] = c
        if not ch:
            break
    return b, res


def targets(root=ASSETS):
    out = []
    for oid in OIDS:
        p = root / 'outfit' / f'hachiware_{oid}.png'
        if p.exists():
            out.append(p)
        out += sorted((root / 'anim' / 'outfit').glob(f'hachiware_{oid}_*.png'))
    return out


def check(root=ASSETS):
    bad = []
    for p in targets(root):
        a = np.array(Image.open(p).convert('RGBA'))
        res, _ = find_runs(a)
        if res:
            bad.append((p.name, len(res)))
    return bad


def selftest():
    p = ASSETS / 'outfit' / 'hachiware_ana_crew.png'
    a = np.array(Image.open(p).convert('RGBA'))
    assert not find_runs(a)[0], '干净图不应报线'
    c = base_blue(a)
    # 在耳朵内部(x=26..36, y=16..18 附近全是蓝)画一条 3 像素厚的黑线
    b = a.copy()
    for x in range(28, 38):
        for y in (17, 18, 19):
            assert _near(b[y, x], c), (x, y)
            b[y, x, :3] = (0, 0, 0)
    n = len(find_runs(b)[0])
    assert n >= 8, f'没抓到故意加的线: {n}'
    f, _ = fix_array(b)
    assert not find_runs(f)[0]
    print(f'selftest OK：故意加的线被抓到 {n} 列，修复后 0')


if __name__ == '__main__':
    cmd = sys.argv[1] if len(sys.argv) > 1 else 'check'
    if cmd == 'fix':
        for f in sys.argv[2:]:
            a = np.array(Image.open(f).convert('RGBA'))
            b, res = fix_array(a)
            Image.fromarray(b).save(f)
            print(Path(f).name, len(res), '列')
    elif cmd == 'selftest':
        selftest()
    else:
        bad = check(Path(sys.argv[2]) if len(sys.argv) > 2 else ASSETS)
        n = len(targets(Path(sys.argv[2]) if len(sys.argv) > 2 else ASSETS))
        if bad:
            print('耳根黑线残留：', bad)
            sys.exit(1)
        print(f'耳根检查通过：{n} 张')
