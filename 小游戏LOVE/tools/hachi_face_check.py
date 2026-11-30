#!/usr/bin/env python3
"""只读小八脸检查。校准阈值来自固定 main 的原版帧，不改任何图片。

calibrate --original-dir DIR --output JSON
check --candidate PNG --reference PNG --standing PNG --calibration JSON [--output JSON]
自动只抓明显几何跑偏：眼距/眼高/脸位/腮红容差为2像素或头宽3%取较宽。
眼径对站立±7%。嘴、下唇与角色相似度以人工对照脸标准为准，不用数值卡。
自动通过仅表示未检出几何超差，仍须人工审图和整套动态。
"""
import argparse
import hashlib
import json
from pathlib import Path
import numpy as np
from PIL import Image
from scipy import ndimage as nd
from scipy.signal import find_peaks


def read(path):
    return np.asarray(Image.open(path).convert('RGBA')).astype(np.int16)


def pieces(mask):
    lab, _ = nd.label(mask, structure=np.ones((3, 3)))
    result = []
    for k, sl in enumerate(nd.find_objects(lab), 1):
        yy, xx = np.nonzero(lab[sl] == k)
        xx += sl[1].start
        yy += sl[0].start
        result.append(dict(mask=lab == k, x=float(xx.mean()), y=float(yy.mean()),
                           box=[int(xx.min()), int(yy.min()), int(xx.max()+1), int(yy.max()+1)],
                           w=int(xx.max()-xx.min()+1), h=int(yy.max()-yy.min()+1), area=len(xx)))
    return result


def eyes(a, allow_blink=False):
    dark = (a[..., 3] > 128) & (a[..., :3].max(2) < 90)
    h, w = dark.shape
    options = []
    for p in pieces(dark):
        x0, y0, x1, y1 = p['box']
        if not (3 <= p['w'] <= w*.17 and 3 <= p['h'] <= h*.15):
            continue
        if not .7 <= p['w']/p['h'] <= 1.4 or p['area']/(p['w']*p['h']) < .4:
            continue
        filled = nd.binary_fill_holes(p['mask'])
        high = filled & ~p['mask'] & (a[..., :3].min(2) > 160)
        if not high.any():
            continue
        if int(high.sum()) >= p['area']*.5:
            continue  # 白心圆掌/装饰不能冒充黑色占多数的小圆眼。
        p['hi'] = int(high.sum())
        glint = max(pieces(high), key=lambda z: z['area'])
        p['hi_w'], p['hi_h'] = glint['w'], glint['h']
        # 用包围框中心保证高光不会拉偏眼睛中心。
        p['x'], p['y'] = (x0+x1-1)/2, (y0+y1-1)/2
        options.append(p)
    best = None
    for l in options:
        for r in options:
            dx, dy = r['x']-l['x'], abs(r['y']-l['y'])
            if not w*.1 <= dx <= w*.5 or dy > max(l['h'], r['h'])*.3:
                continue
            if dx < 1.8*max(l['w'], r['w']) or max(l['area'], r['area'])/min(l['area'], r['area']) > 1.7:
                continue
            my = round((l['y']+r['y'])/2)
            seg = a[my, l['box'][2]+1:r['box'][0]-1, :3]
            if not len(seg) or (seg.min(1) > 150).mean() < .6:
                continue
            score = l['area']+r['area']-dy*20
            if best is None or score > best[0]:
                best = (score, l, r)
    if best is None and allow_blink:
        lids=[p for p in pieces(dark) if w*.05<=p['w']<=w*.15 and 2<=p['h']<=p['w']*.5 and p['area']>=12]
        for l in lids:
            for r in lids:
                dx=r['x']-l['x'];dy=abs(r['y']-l['y'])
                if w*.15<=dx<=w*.4 and dy<2 and max(l['w'],r['w'])/min(l['w'],r['w'])<1.3:
                    score=l['area']+r['area']-dy*20
                    if best is None or score>best[0]:
                        l['hi']=r['hi']=0;l['blink']=r['blink']=True;best=(score,l,r)
    if best is None:
        raise ValueError('未可靠找到两只带高光的黑圆眼；原版眨眼须另行逐帧人工核实，不能自动放行')
    return best[1:]


def extract(path, reference=False, allow_blink=False):
    a = read(path)
    h, w = a.shape[:2]
    left, right = eyes(a, allow_blink)
    mx, my = (left['x']+right['x'])/2, (left['y']+right['y'])/2
    gap = right['x']-left['x']
    yy, xx = np.mgrid[:h, :w]
    alpha = a[..., 3] > 128
    dark = alpha & (a[..., :3].max(2) < 90)
    row = round(my)
    xl = xr = round(mx)
    while xl > 0 and alpha[row, xl-1]: xl -= 1
    while xr+1 < w and alpha[row, xr+1]: xr += 1
    head = xr-xl+1
    # 中央额发/兜帽与肤色边界为头内的垂直锚；帽尖高度不计入眼高。
    skin = np.median(a[max(0, round(my)):min(h, round(my+gap*.15)),
                       max(0, round(mx-gap*.1)):min(w, round(mx+gap*.1)), :3], axis=(0, 1))
    outer_width = head
    # 服装/兜帽外沿不是角色头部。用眼睛所在三行的肤色开口量实际可见头脸，
    # 跳过眼睛与腮红；与规则60的「相对露出来的脸」保持同一口径。
    spans = []
    for ry in range(max(0, row-1), min(h, row+2)):
        ends = []
        for step in (-1, 1):
            x = round(mx); last = x
            while 0 <= x < w:
                if not alpha[ry, x]: break
                in_eye = any(e['box'][0]-1 <= x <= e['box'][2] and
                             e['box'][1]-1 <= ry <= e['box'][3] for e in (left, right))
                px = a[ry, x, :3]
                pink_px = px[0] > 185 and px[0]-px[1] > 25 and px[2] > 100
                if not in_eye and (dark[ry, x] or
                                   (not pink_px and np.abs(px-skin).max() > 45)):
                    break
                last = x; x += step
            ends.append(last)
        spans.append((ends[1]-ends[0]+1, ends[0], ends[1]))
    head, xl, xr = sorted(spans)[len(spans)//2]
    if head <= gap+max(left['w'], right['w']):
        raise ValueError('可见头脸开口未可靠分离，禁止把帽子外沿当头宽')
    # 刘海中央尖的一格台阶会让单列测量随眼中心取整跳动一像素。
    # 与头宽的三行取中位口径一致，中央三列取中位；不放宽位置容差。
    forehead_samples = []
    for cx in range(max(0, round(mx)-1), min(w, round(mx)+2)):
        fy = round(my)
        while fy > 0 and alpha[fy-1, cx] and np.abs(a[fy-1, cx, :3]-skin).max() < 45:
            fy -= 1
        forehead_samples.append(fy)
    forehead = int(np.median(forehead_samples))
    mouth_roi = (abs(xx-mx) < gap*.47) & (yy > my+.07*gap) & (yy < my+1.15*gap)
    eye_mask = nd.binary_dilation(left['mask'] | right['mask'], iterations=1)
    candidates = pieces(dark & mouth_roi & ~eye_mask)
    mouth = [p for p in candidates if p['area'] >= 6 and p['w'] >= gap*.2
             and abs(p['x']-mx) < gap*.18 and my+.12*gap < p['y'] < my+.8*gap]
    if not mouth: raise ValueError('无法可靠分离猫嘴主体')
    mouth = min(mouth, key=lambda p: abs(p['x']-mx)+abs(p['y']-(my+gap*.43)))
    x0, y0, x1, y1 = mouth['box']
    lips = [p for p in candidates if 2 <= p['area'] <= mouth['area']*.7 and p['w'] <= gap*.42
            and abs(p['x']-mx) <= gap*.2 and p['box'][1] >= y1
            and 1 <= p['box'][1]-y1 <= gap*.3 and p['h'] <= gap*.23]
    if not lips and not reference: raise ValueError('缺少可分离、居中且短小的下唇')
    lip = min(lips, key=lambda p: abs(p['x']-mx)+abs(p['box'][1]-y1-gap*.1)) if lips else None
    pink = alpha & (a[..., 0] > 185) & (a[..., 0]-a[..., 1] > 25) & (a[..., 2] > 100)
    internal = nd.binary_fill_holes(mouth['mask'])
    is_open = bool((pink & internal).sum() >= 2)
    # ω 上沿的两个下凹圆弧：以每列最上面的黑像素为轮廓，所有图同一算法。
    top = []
    for x in range(x0, x1):
        ys = np.nonzero(mouth['mask'][:, x])[0]
        top.append(float(ys.min()) if len(ys) else np.nan)
    top = np.asarray(top)
    valid = np.isfinite(top)
    top = np.interp(np.arange(len(top)), np.where(valid)[0], top[valid])
    smooth = nd.gaussian_filter1d(top, .55)
    peaks, _ = find_peaks(smooth, prominence=.45, distance=max(2, mouth['w']//4))
    # 左右分别量弧深，中心小尖位于较高处；不把口腔下缘当ω。
    n = len(top); mid = n//2
    center_y = float(np.min(top[max(0, mid-1):mid+2]))
    ld = float(np.max(top[1:max(2,mid)])-center_y)
    rd = float(np.max(top[min(n-2,mid+1):-1])-center_y)
    lip_profile = []
    for x in (range(lip['box'][0], lip['box'][2]) if lip else []):
        ys = np.nonzero(lip['mask'][:, x])[0]
        if len(ys): lip_profile.append(float(ys.max()))
    blushes = []
    for sign in (-1, 1):
        target_x = mx+sign*gap*.87
        ps = pieces(pink & (sign*(xx-mx) > gap*.45) & (sign*(xx-mx) < gap*1.6)
                    & (yy > my-gap*.12) & (yy < my+gap*.7))
        ps = [p for p in ps if p['area'] >= 6]
        if not ps: raise ValueError('未可靠找到两侧腮红')
        p = min(ps, key=lambda p: abs(p['x']-target_x)+abs(p['y']-(my+gap*.25)))
        blushes.extend([(p['x']-mx)/head, (p['y']-my)/head])
    ed = sum(p[k] for p in (left,right) for k in ('w','h'))/4
    features = dict(eye_diameter=ed/head, eye_gap=gap/head,
                    eye_height=(my-forehead)/head, face_x=(mx-(xl+xr)/2)/head,
                    mouth_width=mouth['w']/head, mouth_x=(mouth['x']-mx)/head,
                    mouth_top=(y0-my)/head, left_arc=ld/head, right_arc=rd/head,
                    arc_count=float(len(peaks)), lip_length=lip['w']/head if lip else None,
                    lip_x=(lip['x']-mx)/head if lip else None, lip_gap=(lip['box'][1]-y1)/head if lip else None,
                    lip_curve=(max(lip_profile)-min(lip_profile))/head if lip else None,
                    highlight_fraction=(left['hi']+right['hi'])/(left['area']+right['area']))
    for side, eye in (('l', left), ('r', right)):
        features[f'highlight_{side}_w'] = eye.get('hi_w', 0)/eye['w'] if not eye.get('blink') else None
        features[f'highlight_{side}_h'] = eye.get('hi_h', 0)/eye['h'] if not eye.get('blink') else None
    features.update({f'blush_{i}':v for i,v in enumerate(blushes)})
    # 上沿轮廓按眼睛中心/头宽对齐；仅量测，不写回图片。
    outline = np.interp(np.linspace(0,1,33), np.linspace(0,1,n), top)
    outline = (outline-center_y)/head
    return dict(path=str(path), sha256=hashlib.sha256(Path(path).read_bytes()).hexdigest(),
                features=features, eye_mode='blink' if left.get('blink') else 'open', outline=outline.tolist(), expression='open' if is_open else 'closed',
                geometry=dict(eyes=[[left['x'],left['y']],[right['x'],right['y']]],
                              eye_d=ed, head_width=head, forehead=forehead,
                              forehead_samples=forehead_samples,
                              outer_width=outer_width,
                              head_width_basis='眼行可见头脸开口，不计兜帽/衣帽外沿',
                              eye_black_area=left['area']+right['area'],
                              eye_highlight_area=left['hi']+right['hi'],
                              eye_sizes=[[left['w'],left['h']],[right['w'],right['h']]],
                              mouth=mouth['box'], lip=lip['box'] if lip else None))


def distance(a,b):
    return {k:abs(v-b['features'][k]) for k,v in a['features'].items() if v is not None and b['features'][k] is not None}


def calibrate(directory, output):
    records=[]; undetected=[]
    for p in sorted(Path(directory).glob('*.png')):
        try:records.append(extract(p, reference=True, allow_blink=True))
        except ValueError as e:undetected.append(dict(path=str(p),reason=str(e)))
    if len(records)<16:raise ValueError('可定位原版帧不足16，禁止自动定阈值')
    keys=list(records[0]['features'])
    # 原版自然最大帧间差＋原版最小一像素量化误差；不使用候选反向放宽。
    pixel=1/min(r['geometry']['head_width'] for r in records)
    limits={k:float(np.ptp([r['features'][k] for r in records if r['features'][k] is not None])+pixel) for k in keys}
    # 高光是面积比，量化单位须按眼睛面积计算，不能误用长度/头宽。
    # 两只眼各一个像素由黑变亮（或反向）的测量误差，只用原版面积推导。
    def highlight_quantization(pool):
        return max((r['geometry']['eye_highlight_area']+2)/(r['geometry']['eye_black_area']-2)
                   - r['features']['highlight_fraction'] for r in pool
                   if r['eye_mode']=='open')
    open_records=[r for r in records if r['eye_mode']=='open']
    limits['highlight_fraction']=float(np.ptp([r['features']['highlight_fraction'] for r in open_records])
                                      +highlight_quantization(open_records))
    def glint_limit(pool, key):
        side, axis = (0 if '_l_' in key else 1), (0 if key.endswith('_w') else 1)
        valid=[r for r in pool if r['features'][key] is not None]
        return float(np.ptp([r['features'][key] for r in valid])
                     +max(1/r['geometry']['eye_sizes'][side][axis] for r in valid))
    glint_keys=('highlight_l_w','highlight_l_h','highlight_r_w','highlight_r_h')
    for key in glint_keys: limits[key]=glint_limit(open_records,key)
    # 眼睛相对站立硬限另加±7%；ω弧数不凭宽泛自然范围放过零弧。
    outlines=[np.array(r['outline']) for r in records]
    shape=max(float(np.mean(abs(a-b))) for a in outlines for b in outlines)+pixel
    per_clip={}
    for clip in sorted({Path(r['path']).stem.rsplit('_',1)[0] for r in records}):
        pool=[r for r in records if Path(r['path']).stem.rsplit('_',1)[0]==clip and r['eye_mode']=='open']
        per_clip[clip]={k:float(np.ptp([r['features'][k] for r in pool if r['features'][k] is not None])+pixel) if any(r['features'][k] is not None for r in pool) else limits[k] for k in keys}
        per_clip[clip]['highlight_fraction']=float(np.ptp([r['features']['highlight_fraction'] for r in pool])
                                                 +highlight_quantization(pool))
        for key in glint_keys: per_clip[clip][key]=glint_limit(pool,key)
    calibration=dict(version=8,thresholds_per_clip=per_clip,method='原版自然差只作诊断；位置门槛为2游戏像素或头宽3%取较宽，眼径对站立±7%；嘴/下唇/高光由人工判断',
                     pixel_quantization=pixel, thresholds=limits, outline_threshold=shape,
                     originals=records, undetected=undetected,
                     scope='只读脸部门槛；原版眨眼仅对同号闭眼线比较，不把检测失败当眨眼；仍须逐帧人工审图，整套未通过不安装')
    Path(output).write_text(json.dumps(calibration,ensure_ascii=False,indent=2)+'\n')
    return dict(原版可测=len(records),未可靠定位=undetected,校准文件=str(output),阈值=limits)


def _eye_aligned_vertical(candidate, reference):
    """眼睛等比对齐后比较纵向原始像素，不借横向衣帽开口换算纵向长度。"""
    cg, rg = candidate['geometry'], reference['geometry']
    scale = rg['eye_d'] / cg['eye_d']
    differences, rows = {}, {}
    for key in ('eye_height', 'blush_1', 'blush_3'):
        current_pixels = candidate['features'][key] * cg['head_width']
        reference_pixels = reference['features'][key] * rg['head_width']
        aligned_pixels = current_pixels * scale
        delta = abs(aligned_pixels - reference_pixels)
        differences[key] = delta / rg['head_width']
        rows[key] = dict(candidate_pixels=current_pixels, reference_pixels=reference_pixels,
                         aligned_candidate_pixels=aligned_pixels, difference_game_pixels=delta)
    return differences, dict(scale=scale, rows=rows,
                             scope='只读眼睛等比对齐的纵向量尺；不改变图片、位置容差或站立眼径检查')


def _eye_aligned_face_offsets(candidate, reference):
    """脸位和横向腮红的点位偏移按眼对齐原始坐标，排除帽圈横向开口的量尺偏差。"""
    cg, rg = candidate['geometry'], reference['geometry']
    scale = rg['eye_d'] / cg['eye_d']
    differences, rows = {}, {}
    for key in ('face_x', 'blush_0', 'blush_2'):
        current_pixels = candidate['features'][key] * cg['head_width']
        reference_pixels = reference['features'][key] * rg['head_width']
        aligned_pixels = current_pixels * scale
        delta = abs(aligned_pixels - reference_pixels)
        differences[key] = delta / rg['head_width']
        rows[key] = dict(candidate_pixels=current_pixels, reference_pixels=reference_pixels,
                         aligned_candidate_pixels=aligned_pixels, difference_game_pixels=delta)
    return differences, dict(scale=scale, rows=rows,
                             scope='仅校正姜饼帽圈的脸位与横向腮红点位量尺；眼距比例、原容差和站立眼径不变')


def check(candidate, reference, standing, calibration):
    r=extract(reference, reference=True, allow_blink=True)
    # reference=True允许测不到独立下唇；嘴/下唇全部交给人工，不能借提取阶段卡住。
    c=extract(candidate, reference=True, allow_blink=r['eye_mode']=='blink');s=extract(standing, reference=True, allow_blink=False)
    cfg=json.loads(Path(calibration).read_text());diff=distance(c,r);reasons=[]
    clip=Path(reference).stem.rsplit('_',1)[0]
    limits=cfg['thresholds_per_clip'].get(clip,cfg['thresholds'])
    source_highlights=[o['features']['highlight_fraction'] for o in cfg['originals']
                       if o['eye_mode']=='open' and Path(o['path']).stem.rsplit('_',1)[0]==clip]
    source_highlights += [s['features']['highlight_fraction']]
    highlight_range=[min(source_highlights)-limits['highlight_fraction'],
                     max(source_highlights)+limits['highlight_fraction']]
    glint_ranges={k:[min(r['features'][k],s['features'][k])-limits[k],
                     max(r['features'][k],s['features'][k])+limits[k]]
                  for k in ('highlight_l_w','highlight_l_h','highlight_r_w','highlight_r_h')
                  if r['features'][k] is not None}
    if c['eye_mode']!=r['eye_mode']:reasons.append('眼睛开闭与原版同号不一致')
    grid_width=r['geometry']['head_width']
    compared_diff=dict(diff)
    # 用原版同号头宽换算游戏像素，边界包含±2像素；不沿用旧的自然差硬阈值。
    position_tolerance=max(2/grid_width,.03)
    position_keys=('eye_gap','eye_height','face_x','blush_0','blush_1','blush_2','blush_3')
    position_basis='原版同号可见头宽'
    vertical_alignment=None
    face_offset_alignment=None
    # 黑猫兜帽遮住两侧脸，白脸开口不是完整头宽。仅位置比较先按同号
    # 眼行完整轮廓等比对齐，再换回原版头宽单位；眼径仍严格对本套站立
    # 的相同白脸开口计算。不得因衣服遮挡而把2像素眼高差放大成10像素。
    if Path(standing).stem in ('blackcat','hachiware_blackcat'):
        cg,rg=c['geometry'],r['geometry']
        complete_width=cg['outer_width']*rg['head_width']/rg['outer_width']
        position_scale=cg['head_width']/complete_width
        for k in position_keys:
            compared_diff[k]=abs(c['features'][k]*position_scale-r['features'][k])
        position_basis='黑猫兜帽：按眼行完整轮廓等比对齐，只校正位置量尺；眼径仍对站立白脸开口'
    # 东坡肉帽、幽灵及姜饼帽圈横向收窄白脸开口，不能据此假定额发到眼睛也被纵向缩短。
    # 睁眼帧先按同号眼睛整体大小等比对齐，再比较原始纵向距离；水平量尺
    # 仍用可见白脸开口，容差仍按原版头宽换算，眼径仍严格对main±7%。
    ginger_same_blink=Path(standing).stem in ('gingerman','hachiware_gingerman') and c['eye_mode']==r['eye_mode']=='blink'
    if Path(standing).stem in ('dongpo','hachiware_dongpo','ghost','hachiware_ghost','gingerman','hachiware_gingerman') and (c['eye_mode']==r['eye_mode']=='open' or ginger_same_blink):
        vertical_diff,vertical_alignment=_eye_aligned_vertical(c,r)
        compared_diff.update(vertical_diff)
        vertical_outfit=('幽灵' if Path(standing).stem in ('ghost','hachiware_ghost')
                         else '姜饼' if Path(standing).stem in ('gingerman','hachiware_gingerman') else '东坡肉')
        mode_label='同号闭眼线外框尺度对齐' if ginger_same_blink else '睁眼'
        position_basis=f'{vertical_outfit}{mode_label}：水平按白脸开口，纵向按同号眼睛等比对齐后的原始像素；不以横向衣帽开口缩放纵向距离'
    if Path(standing).stem in ('gingerman','hachiware_gingerman') and c['eye_mode']==r['eye_mode'] and c['eye_mode'] in ('open','blink'):
        point_diff,face_offset_alignment=_eye_aligned_face_offsets(c,r)
        compared_diff.update(point_diff)
        position_basis+='；脸位与横向腮红点位同样按眼对齐原始坐标，眼距比例仍按白脸开口'
    for k in position_keys:
        if compared_diff[k] > position_tolerance+1e-9:
            reasons.append(f'{k} 数值超差提示：{compared_diff[k]:.5f}>{position_tolerance:.5f}（±2像素或头宽±3%）')
    shape=float(np.mean(abs(np.array(c['outline'])-np.array(r['outline']))))
    f=c['features']
    eye_change=f['eye_diameter']/s['features']['eye_diameter']-1
    if r['eye_mode']=='blink':
        eye_change=None
        if abs(c['geometry']['eye_d']/r['geometry']['eye_d']-1)>.07+1e-9:reasons.append('眨眼线外框尺度对原版同号超过±7%')
    if eye_change is not None and abs(eye_change)>.07+1e-9:reasons.append(f'眼径/头宽对站立{eye_change:+.2%}，超过±7%')
    return dict(passed=not reasons,reasons=reasons,candidate=c,reference=r,standing=s,
                policy_version=16,position_tolerance=position_tolerance,position_comparison_basis=position_basis,
                vertical_alignment=vertical_alignment,
                face_offset_alignment=face_offset_alignment,
                position_tolerance_pixels=position_tolerance*grid_width,
                manual_required=['对照小八脸标准判断相似度','猫嘴双圆弧与中间小尖','短小居中略弯下唇','张嘴上黑下粉','高光、耳根、手脚、服装、贴地与套内稳定'],
                same_number_differences=diff,omega_outline_difference=shape,eye_vs_standing=eye_change,
                compared_differences=compared_diff,integer_length_grid_width=grid_width,
                highlight_area_diagnostic_range=highlight_range,highlight_size_allowed_ranges=glint_ranges,
                note='嘴、下唇、高光数值只作诊断，不参与通过判定；人工对照脸标准为主，自动过不能代替艺术验收')


def position_boundary_info(result):
    """只判断能否进入人工像素边界复核；不修改自动结果或扩大原容差。"""
    keys=('eye_gap','eye_height','face_x','blush_0','blush_1','blush_2','blush_3')
    reasons=result.get('reasons',[])
    if result.get('passed') or not reasons:
        return dict(eligible=False,excess_game_pixels={},reason='无需边界复核')
    if not all(any(reason.startswith(key+' ') for key in keys) for reason in reasons):
        return dict(eligible=False,excess_game_pixels={},reason='包含眼径、开闭或其他非位置问题')
    c,r=result['candidate'],result['reference']
    if c['eye_mode']!=r['eye_mode']:
        return dict(eligible=False,excess_game_pixels={},reason='眼睛开闭不一致')
    eye=result.get('eye_vs_standing')
    if eye is not None and abs(eye)>.07+1e-9:
        return dict(eligible=False,excess_game_pixels={},reason='站立眼径超过±7%')
    if eye is None and abs(c['geometry']['eye_d']/r['geometry']['eye_d']-1)>.07+1e-9:
        return dict(eligible=False,excess_game_pixels={},reason='眨眼线外框尺度超过±7%')
    grid=float(r['geometry']['head_width']);tol=result['position_tolerance']
    excess={key:max(0.,result['compared_differences'][key]-tol)*grid for key in keys}
    # 头脸轮廓、眼中线和色块边缘会受整像素取样影响。双图合计按2像素
    # 允许进入人眼复核；这不是附加自动容差，更不会自动判艺术通过。
    eligible=0<max(excess.values())<=2.+1e-9
    return dict(eligible=eligible,excess_game_pixels=excess,
                reason='须逐张人眼复核并绑定图片SHA' if eligible else '超出双图2像素边界复核范围')


def make_position_boundary_review(result, note):
    """调用者已亲自看图后记录证据；自动警告原样保留。"""
    import datetime
    info=position_boundary_info(result)
    if not info['eligible'] or len(note.strip())<40:
        raise ValueError('不符合人工像素边界复核条件或缺少具体人眼依据')
    return dict(kind='人工像素边界复核',approved=True,version=2,note=note,
                candidate_sha256=result['candidate']['sha256'],
                reference_sha256=result['reference']['sha256'],
                standing_sha256=result['standing']['sha256'],
                position_tolerance=result['position_tolerance'],
                automatic_passed=False,automatic_reasons=list(result['reasons']),
                excess_game_pixels=info['excess_game_pixels'],
                reviewed_at=datetime.datetime.now().astimezone().isoformat(timespec='seconds'))


def costume_geometry_info(result):
    """原版与同款main自身冲突时的人工结构复核资格；原自动读数完全保留。"""
    keys=('eye_gap','eye_height','face_x','blush_0','blush_1','blush_2','blush_3')
    no=lambda reason:dict(eligible=False,reason=reason)
    reasons=result.get('reasons',[])
    if result.get('passed') or not reasons:return no('无需结构复核')
    if not all(any(reason.startswith(k+' ') for k in keys) for reason in reasons):return no('包含非位置问题')
    c,r,s=result['candidate'],result['reference'],result['standing']
    outfit=Path(s['path']).stem
    if outfit not in ('gingerman','hachiware_gingerman','hanbok','hachiware_hanbok'):return no('尚无本款衣帽结构证据')
    if not c['eye_mode']==r['eye_mode']==s['eye_mode']=='open':return no('结构复核仅用于同为睁眼的本款对照')
    eye=result.get('eye_vs_standing')
    if eye is None or abs(eye)>.07+1e-9:return no('站立眼径超过±7%或模式错误')
    def compare(a,b):
        d={k:abs(a['features'][k]-b['features'][k]) for k in keys}
        if outfit in ('gingerman','hachiware_gingerman'):
            d.update(_eye_aligned_vertical(a,b)[0]);d.update(_eye_aligned_face_offsets(a,b)[0])
        return d
    to_main=compare(c,s);main_grid=float(s['geometry']['head_width']);main_tol=max(2/main_grid,.03)
    baseline=compare(s,r);grid=float(r['geometry']['head_width']);tol=result['position_tolerance']
    baseline_excess={k:max(0.,baseline[k]-tol)*grid for k in keys}
    candidate_excess={k:max(0.,result['compared_differences'][k]-tol)*grid for k in keys}
    # 不是因为候选警告大就放行：main自己须在同一项目产生>2像素的边界外预警。
    structural_keys=[k for k in keys if baseline_excess[k]>2.+1e-9 and candidate_excess[k]>2.+1e-9]
    main_pass=all(to_main[k]<=main_tol+1e-9 for k in keys)
    within_baseline=all(result['compared_differences'][k]<=max(tol,baseline[k])+2/grid+1e-9 for k in keys)
    eligible=bool(structural_keys) and main_pass and within_baseline
    return dict(eligible=eligible,reason='须人眼核对同款结构并绑定三SHA' if eligible else '同款main或原版基线守门未过',
                structural_warning_keys=structural_keys,candidate_to_main_differences=to_main,
                candidate_to_main_tolerance=main_tol,candidate_to_main_tolerance_pixels=main_tol*main_grid,
                candidate_to_main_automatic_position_passed=main_pass,
                standing_to_original_differences=baseline,standing_to_original_excess_game_pixels=baseline_excess,
                candidate_within_main_original_baseline_plus_two_pixels=within_baseline,
                scope='原版同号自动预警原样留档；main须自身有同项结构预警，候选对main全部位置须在同样±2像素或头宽3%内，眼径仍±7%；不自动作艺术批准')


def make_costume_geometry_review(result,note):
    """已亲自对照原版、同款main和标准脸后写独立结构证据，不改自动阈值。"""
    import datetime
    info=costume_geometry_info(result)
    if not info['eligible'] or len(note.strip())<40:raise ValueError('衣帽结构守门未过或缺少具体人眼依据')
    return dict(kind='衣帽结构人眼复核',version=1,approved=True,automatic_passed=False,note=note,
                candidate_sha256=result['candidate']['sha256'],reference_sha256=result['reference']['sha256'],
                standing_sha256=result['standing']['sha256'],position_tolerance=result['position_tolerance'],
                automatic_reasons=list(result['reasons']),costume_geometry_info=info,
                reviewed_at=datetime.datetime.now().astimezone().isoformat(timespec='seconds'))


def face_review_passed(result, review=None):
    """总体复核口径：自动无超差，或有逐图绑定的人工位置边界证据。"""
    if result.get('passed'):
        return True
    if not review:
        return False
    kind=review.get('kind')
    eligible=(position_boundary_info(result)['eligible'] if kind=='人工像素边界复核'
              else costume_geometry_info(result)['eligible'] if kind=='衣帽结构人眼复核' else False)
    return (eligible and review.get('approved') is True
            and review.get('automatic_passed') is False
            and len(review.get('note','').strip())>=40
            and review.get('candidate_sha256')==result['candidate']['sha256']
            and review.get('reference_sha256')==result['reference']['sha256']
            and review.get('standing_sha256')==result['standing']['sha256']
            and abs(review.get('position_tolerance',-1)-result['position_tolerance'])<1e-12)


def main():
    ap=argparse.ArgumentParser(description=__doc__);sub=ap.add_subparsers(dest='command',required=True)
    p=sub.add_parser('calibrate');p.add_argument('--original-dir',required=True);p.add_argument('--output',required=True)
    p=sub.add_parser('check')
    for key in ('candidate','reference','standing','calibration'):p.add_argument('--'+key,required=True)
    p.add_argument('--output')
    args=ap.parse_args()
    if args.command=='calibrate':result=calibrate(args.original_dir,args.output);code=0
    else:
        try:result=check(args.candidate,args.reference,args.standing,args.calibration)
        except (ValueError,IndexError) as e:result=dict(passed=False,reasons=[str(e)])
        if args.output:Path(args.output).write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
        code=0 if result['passed'] else 1
    print(json.dumps(result,ensure_ascii=False,indent=2));return code

if __name__=='__main__':raise SystemExit(main())
