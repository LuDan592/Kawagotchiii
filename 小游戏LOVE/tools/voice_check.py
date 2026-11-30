#!/usr/bin/env python3
"""原声「整句完整」检查（2026-11-09，作者：「有很多句都是不完整的」「听不了就想办法」）。

每条片段在来源人声分离轨（素材/原声/raw/stems/<视频ID>.vocals.flac）上做四项自动判定，前四项全过才算完整（E 只报告）：
  A VAD     silero-vad 在「剪切段前后各扩 3 秒」里找人声；相邻人声间隔 < 0.35 s 视为同一句。
            剪切段必须完整包含与它重叠的整句人声，起点前、终点后 0.15 s 内不能有人声。
  B 上下文  whisper large-v3（ja，词级时间戳）转写同一扩展窗口；边界外 0.6 s 内若有与边界词间隔 < 0.35 s、
            且边界词没有句末标点的词，判为同一句没剪全。
  C 能量    剪切点处（首/尾 20 ms）RMS 必须比段内峰值低 35 dB 以上。
  D 复核    whisper turbo 分别转写成品与「成品 ±2 s 上下文」，成品文字须与上下文中落在剪切段内的那句一致
            （假名归一、去标点长音后相似度 ≥ 0.6）。
  E 无背景音乐（参考项，不计入通过；2026-11-09 作者 改为试听后按编号挑）。子项：
            E1 来源剪切窗口里伴奏轨（人声分离出的非人声）RMS 比人声轨低 ≥ 30 dB；
            E2 成品首/尾 0.15 s 的 RMS < -55 dBFS；
            E3 AST（MIT/ast-finetuned-audioset，AudioSet 527 类）音乐类（Music/乐器/曲风，137–282）最大概率 < 0.15；
            E4 成品非人声帧里同一音高峰持续 < 8 帧（约 93 ms）。
            校准（报告「无背景音乐检查」节）：在完整 7 分钟音轨里按 -30/-20/-10/0 dB 混入真实配乐再分离，
            成品残留比来源伴奏只低 3–20 dB；E2、E3 对残留几乎不敏感，起决定作用的是 E1。
--fix：A/B/C 不过就按失败一侧自动外扩（多带到整句 + 0.22 s 空白）重剪，直到四项全过；超过 MAXDUR 秒或 6 轮仍不过 → 标 DELETE。
重剪成品直接写回 assets/voice/（从人声分离轨剪，-16.5 LUFS、真峰值 ≤ -1.5 dBTP），边界写回 tools/voice_sources.json；
之后需跑 工具/voice_gain.py 更新 gain_db。
快速核对（不跑模型，tests/run.py --modes voice 会调用）：python3 小游戏LOVE/tools/voice_check.py --verify-recorded
完整检查（依赖 silero-vad、mlx-whisper，Apple Silicon；改动任何原声后必跑，结果写入 tools/voice_check.json）：
  uv run --python 3.11 --with silero-vad --with mlx-whisper --with transformers --with torch --with soundfile --with numpy python 小游戏LOVE/tools/voice_check.py [--fix] [--only a.ogg ...] [--report 目录]
"""
import argparse, csv, difflib, hashlib, json, os, re, subprocess, sys, unicodedata
from pathlib import Path

RECORD = Path(__file__).with_name("voice_check.json")

def verify_recorded():
    """不跑模型的快速核对（tests/run.py voice 模式调用）：manifest 里每个在用片段都要有
    「四项全过且 SHA-256 一致」的记录——片段改过却没重跑 voice_check 就失败。只用标准库。"""
    game = Path(__file__).resolve().parents[1]
    text = (game / "assets/voice/manifest.lua").read_text(encoding="utf-8")
    body = text.split("-- gain_db END", 1)[1]
    files = sorted(set(re.findall(r'"([\w]+\.ogg)"', body)))
    rec = json.loads(RECORD.read_text()) if RECORD.exists() else {}
    bad = []
    for f in files:
        h = hashlib.sha256((game / "assets/voice" / f).read_bytes()).hexdigest()
        r = rec.get(f)
        if not r or r.get("sha256") != h or not str(r.get("status", "")).startswith("OK"):
            bad.append(f"{f}: {'无记录' if not r else ('文件已改动未重查' if r.get('sha256') != h else r.get('status'))}")
    if bad:
        print("FAIL voice_check record:\n  " + "\n  ".join(bad)); sys.exit(1)
    print(f"PASS voice_check record: {len(files)} clips, four completeness checks OK (music check is advisory) (sha256 matched)")
    sys.exit(0)

if __name__ == "__main__" and "--verify-recorded" in sys.argv:
    verify_recorded()

import numpy as np, soundfile as sf

GAME = Path(__file__).resolve().parents[1]
VOICE = Path(os.environ.get("CHII_VOICE_DIR", GAME / "assets/voice"))   # 候选试听可指向临时目录，不碰游戏素材
SOURCES = Path(os.environ.get("CHII_VOICE_SOURCES", Path(__file__).with_name("voice_sources.json")))
STEMS = Path(os.environ.get("CHII_VOICE_STEMS", "/path/to/Chiikawa/素材/原声/raw/stems"))
FF = str(Path.home() / ".local/bin/ffmpeg")
SR = 16000
CTX, GAP, GUARD, WORDWIN, EDGE_DB, PAD, MAXDUR = 3.0, 0.35, 0.15, 0.6, 35.0, 0.22, 5.5
END_PUNCT = "。！？!?…"

_stem = {}
def stem(video):
    if video not in _stem:
        y, sr = sf.read(STEMS / f"{video}.vocals.flac", dtype="float32")
        _stem.clear(); _stem[video] = (y, sr)
    return _stem[video]

def window(video, a, b, sr_out=SR):
    y, sr = stem(video)
    a = max(0.0, a); b = min(len(y) / sr, b)
    seg = y[int(a * sr):int(b * sr)]
    if sr_out != sr:
        n = int(len(seg) * sr_out / sr)
        seg = np.interp(np.linspace(0, len(seg) - 1, n), np.arange(len(seg)), seg).astype("float32")
    return seg, a

_vad = None
def vad_segments(video, s, e, cut_l=None, cut_r=None):
    global _vad
    from silero_vad import load_silero_vad, get_speech_timestamps
    import torch
    if _vad is None: _vad = load_silero_vad()
    seg, a0 = window(video, s - CTX, e + CTX)
    ts = get_speech_timestamps(torch.from_numpy(seg), _vad, sampling_rate=SR, threshold=0.5,
                               min_speech_duration_ms=60, min_silence_duration_ms=60, speech_pad_ms=0)
    segs = [[a0 + t["start"] / SR, a0 + t["end"] / SR] for t in ts]
    merged = []
    for x in segs:
        # 人工标注「邻句是别人」的一侧：跨过剪切点的两段不合并（0.15 s 护栏照样检查）
        crosses = merged and any(c is not None and merged[-1][1] <= c + 0.02 and x[0] >= c - 0.02 for c in (cut_l, cut_r))
        if merged and x[0] - merged[-1][1] < GAP and not crosses: merged[-1][1] = x[1]
        else: merged.append(x)
    return merged

def check_vad(video, s, e, other_l=False, other_r=False):
    segs = vad_segments(video, s, e, s if other_l else None, e if other_r else None)
    over = [x for x in segs if x[1] > s and x[0] < e]
    if not over:
        return True, "未检出人声(叫声)", None, None
    lo, hi = min(x[0] for x in over), max(x[1] for x in over)
    near_l = any(x[1] > s - GUARD and x[0] < s for x in segs)
    near_r = any(x[0] < e + GUARD and x[1] > e for x in segs)
    ok = lo >= s and hi <= e and not near_l and not near_r
    need_l = min(lo, s) if (lo < s or near_l) else None
    need_r = max(hi, e) if (hi > e or near_r) else None
    msg = "OK" if ok else f"人声{lo:.2f}-{hi:.2f}超出剪切段"
    return ok, msg, need_l, need_r

_models = {}
def transcribe(audio, model, words=True):
    import mlx_whisper
    repo = {"large": "mlx-community/whisper-large-v3-mlx", "turbo": "mlx-community/whisper-large-v3-turbo"}[model]
    r = mlx_whisper.transcribe(audio, path_or_hf_repo=repo, language="ja", word_timestamps=words,
                               condition_on_previous_text=False, temperature=0.0)
    return r

def ctx_words(video, s, e, model, ext):
    seg, a0 = window(video, s - ext, e + ext)
    r = transcribe(seg, model)
    return [(a0 + w["start"], a0 + w["end"], w["word"].strip()) for x in r["segments"] for w in x.get("words", []) if w["word"].strip()]

def check_words(video, s, e, other_l=False, other_r=False):
    """边界外 WORDWIN 秒内有声音（高于段内峰值 -35 dB），离段内第一/最后一个声音不到 GAP 秒，
    且 whisper 在那里的词没有句末标点 → 同一句没剪全。间隔用能量量（whisper 词级起止常被拉进相邻静音，不可靠）。"""
    ws = ctx_words(video, s, e, "large", CTX)
    y, sr = stem(video); hop = int(0.01 * sr)
    def db(t):
        f = y[int(t * sr):int(t * sr) + hop]
        return 20 * np.log10(np.sqrt(np.mean(f ** 2)) + 1e-9) if len(f) else -200
    ts = np.arange(max(0.0, s - WORDWIN), e + WORDWIN, 0.01)
    lv = {round(t, 2): db(t) for t in ts}
    peak = max(v for t, v in lv.items() if s <= t < e)
    keys = sorted(lv); flag = [lv[t] > peak - EDGE_DB for t in keys]
    # 短于 30 ms 的孤立响点（咔哒声）不算人声
    loud = [t for i, t in enumerate(keys) if flag[i] and sum(flag[max(0, i - 2):i + 3]) >= 3]
    inside = [t for t in loud if s <= t < e]
    left = [t for t in loud if t < s]; right = [t for t in loud if t >= e]
    def word_at(t):
        cand = [w for w in ws if w[0] - 0.05 <= t <= w[1] + 0.05]
        return cand[0] if cand else None
    need_l = need_r = None
    if inside and left and not other_l and inside[0] - left[-1] < GAP:
        w = word_at(left[-1])
        if not (w and w[2].endswith(tuple(END_PUNCT))): need_l = left[-1] - 0.05
    if inside and right and not other_r and right[0] - inside[-1] < GAP:
        w = word_at(inside[-1])
        if not (w and w[2].endswith(tuple(END_PUNCT))): need_r = right[0] + 0.05
    ok = need_l is None and need_r is None
    txt = "".join(w[2] for w in ws if s <= (w[0] + w[1]) / 2 <= e)
    side = "前" if need_l is not None else ""; side += "后" if need_r is not None else ""
    return ok, ("OK" if ok else f"边界{side}0.6 s 内有同句声音") + f"〔{txt[:24]}〕", need_l, need_r

def check_energy(video, s, e):
    y, sr = stem(video)
    seg = y[int(s * sr):int(e * sr)]
    if len(seg) < sr * 0.05: return False, "过短", s, e
    hop = int(0.02 * sr)
    rms = lambda x: 20 * np.log10(np.sqrt(np.mean(x ** 2)) + 1e-9)
    frames = [rms(seg[i:i + hop]) for i in range(0, len(seg) - hop, hop // 2)]
    peak = max(frames)
    l, r = rms(seg[:hop]) - peak, rms(seg[-hop:]) - peak
    ok = l <= -EDGE_DB and r <= -EDGE_DB
    return ok, f"首{l:.0f}/尾{r:.0f} dB", (s - 0.1 if l > -EDGE_DB else None), (e + 0.1 if r > -EDGE_DB else None)

def norm(t):
    t = unicodedata.normalize("NFKC", t)
    t = "".join(chr(ord(c) - 0x60) if "ァ" <= c <= "ヶ" else c for c in t)
    t = re.sub(r"[\s、。，,．.！!？?…ー〜~「」『』（）()ッっぁぃぅぇぉ]", "", t)   # 小写元音 = 拖长音
    t = re.sub(r"(.)\1{2,}", r"\1\1", t)   # 拖长/连发归一
    return t

def similar(a, b):
    a, b = norm(a), norm(b)
    if not a or not b: return 0.0
    r = difflib.SequenceMatcher(None, a, b).ratio()
    return 1.0 if (b in a or (a in b and len(a) >= 0.6 * len(b))) else r

def check_turbo(path, video, s, e, expected=""):
    prod = transcribe(str(path), "turbo", words=False)["text"].strip()
    ws = ctx_words(video, s, e, "turbo", 2.0)
    ctx = "".join(w[2] for w in ws if s <= (w[0] + w[1]) / 2 <= e)
    # 上下文转写对短叫声常给空或「ご視聴…」幻听；这时改和登记的原句/叫声记音比
    unusable = len(norm(ctx)) <= 1 or "視聴" in ctx or len(set(norm(ctx))) == 1 and len(norm(ctx)) > 6
    ref, tag = (expected, "登记原句") if unusable and expected else (ctx, "上下文")
    r = similar(prod, ref)
    # 纯叫声（上下文没有汉字、归一后 ≤ 6 字）不是「句子」，上下文转写不稳定：也接受和登记记音一致
    if r < 0.6 and expected and not re.search(r"[一-龥]", ctx) and len(norm(ctx)) <= 6:
        r2 = similar(prod, expected)
        if r2 > r: r, ref, tag = r2, expected, "叫声·登记记音"
    return r >= 0.6, f"成品「{prod[:16]}」/{tag}「{ref[:16]}」{r:.2f}"

MUSIC_IDX = list(range(137, 283))
_ast = None
def check_music(path, video, s, e):
    global _ast
    import torch
    from transformers import ASTFeatureExtractor, ASTForAudioClassification
    if _ast is None:
        rid = "MIT/ast-finetuned-audioset-10-10-0.4593"
        _ast = (ASTFeatureExtractor.from_pretrained(rid), ASTForAudioClassification.from_pretrained(rid).eval())
    rms = lambda x: 20 * np.log10(np.sqrt(np.mean(np.square(x))) + 1e-9) if len(x) else -200
    v, sr = sf.read(STEMS / f"{video}.vocals.flac", dtype="float32", start=int(s * 44100), stop=int(e * 44100))
    acc, _ = sf.read(STEMS / f"{video}.accomp.flac", dtype="float32", start=int(s * 44100), stop=int(e * 44100))
    e1 = rms(acc) - rms(v)
    tmp = Path("/tmp") / ("_vc_" + Path(path).stem + ".wav")
    subprocess.run([FF, "-nostdin", "-y", "-loglevel", "error", "-i", str(path), "-ac", "1", "-ar", "44100", str(tmp)], check=True)
    y, sr = sf.read(tmp, dtype="float32"); tmp.unlink()
    n = int(0.15 * sr); e2 = max(rms(y[:n]), rms(y[-n:]))
    y16 = np.interp(np.linspace(0, len(y) - 1, int(len(y) * 16000 / sr)), np.arange(len(y)), y).astype("float32")
    if len(y16) < 16000: y16 = np.pad(y16, (0, 16000 - len(y16)))
    fe, model = _ast
    with torch.no_grad():
        prob = torch.sigmoid(model(**fe(y16, sampling_rate=16000, return_tensors="pt")).logits)[0].numpy()
    e3 = float(prob[MUSIC_IDX].max())
    win, hop = 2048, 512
    frames = [y[i:i + win] * np.hanning(win) for i in range(0, len(y) - win, hop)]
    e4 = 0
    if frames:
        S = np.abs(np.fft.rfft(np.array(frames), axis=1)) + 1e-9
        en = 20 * np.log10(np.sqrt((S ** 2).mean(1))); pk = en.max()
        nonsp = (en < pk - 25) & (en > -75 + 20 * np.log10(win / 2))
        lo, hi = int(80 * win / sr), int(4000 * win / sr); run, last = 0, None
        for i in range(len(S)):
            if not nonsp[i]: run, last = 0, None; continue
            seg = S[i, lo:hi]; b = int(seg.argmax()); prom = 20 * np.log10(seg[b] / np.median(seg))
            run = run + 1 if (prom > 15 and last is not None and abs(b - last) <= 1) else (1 if prom > 15 else 0)
            last = b if prom > 15 else None; e4 = max(e4, run)
    ok = e1 <= -30 and e2 < -55 and e3 < 0.15 and e4 < 8
    return ok, f"伴奏{e1:.0f}dB 边{e2:.0f}dBFS AST{e3:.2f} 音高{e4}帧"

def cut(video, s, e, out):
    y, sr = stem(video)
    clip = y[int(s * sr):int(e * sr)]
    tmp = Path(out).with_suffix(".tmp.wav"); sf.write(tmp, clip, sr)
    fade = f"afade=t=in:d=0.01,afade=t=out:st={max(0, len(clip) / sr - 0.01):.3f}:d=0.01"
    m = subprocess.run([FF, "-nostdin", "-hide_banner", "-i", str(tmp), "-af", fade + ",ebur128=peak=true", "-f", "null", "-"],
                       capture_output=True, text=True).stderr
    summ = m[m.rindex("Summary:"):]
    I = float(re.search(r"I:\s+(-?[\d.]+) LUFS", summ).group(1)); TP = float(re.search(r"Peak:\s+(-?[\d.]+)", summ).group(1))
    gain = -16.5 - I; chain = fade + f",volume={gain:.2f}dB"
    if TP + gain > -1.5: chain += ",alimiter=limit=0.84:attack=1:release=40:level=disabled"
    subprocess.run([FF, "-nostdin", "-y", "-loglevel", "error", "-i", str(tmp), "-af", chain, "-ac", "1", "-ar", "44100",
                    "-c:a", "libvorbis", "-q:a", "5", str(out)], check=True)
    tmp.unlink()

def snap_silence(video, t, direction):
    """从 t 往 direction（-1 左 / +1 右）找连续 ≥0.15 s 的静音（比附近峰值低 38 dB），
    返回「人声边缘再往外留 min(PAD, 静音长度)」的时间点。"""
    y, sr = stem(video)
    hop = int(0.01 * sr); n = len(y) // hop; i = min(n - 1, max(0, int(t / 0.01)))
    lo, hi = max(0, i - 400), min(n, i + 400)
    db = np.array([20 * np.log10(np.sqrt(np.mean(y[k * hop:(k + 1) * hop] ** 2)) + 1e-9) for k in range(lo, hi)])
    thr = db.max() - 38
    k = i - lo
    while 0 <= k < len(db):
        if db[k] < thr:
            j = k
            while 0 <= j < len(db) and db[j] < thr and abs(j - k) < 40: j += direction
            run = abs(j - k)
            if run >= 15 or not (0 <= j < len(db)):
                edge = (k + lo) * 0.01 if direction > 0 else (k + 1 + lo) * 0.01
                return max(0.0, edge + direction * min(PAD, run * 0.01))
            k = j
        else:
            k += direction
    return max(0.0, t + direction * 0.3)

def main():
    ap = argparse.ArgumentParser(); ap.add_argument("--fix", action="store_true"); ap.add_argument("--verify-recorded", action="store_true"); ap.add_argument("--only", nargs="*")
    ap.add_argument("--report", default=str(GAME / "../../tmp_voice_check")); a = ap.parse_args()
    src = json.loads(SOURCES.read_text()); report = Path(a.report); report.mkdir(parents=True, exist_ok=True)
    rows = []
    for name, it in src.items():
        if a.only and name not in a.only: continue
        v, s, e = it["video"], it["start"], it["end"]; s0, e0 = s, e
        path = VOICE / name; status = "OK"; recut = False
        for rnd in range(7):
            ol, orr = bool(it.get("other_l")), bool(it.get("other_r"))
            A = check_vad(v, s, e, ol, orr); B = check_words(v, s, e, ol, orr); C = check_energy(v, s, e)
            ok3 = A[0] and B[0] and C[0]
            if ok3 or not a.fix:
                break
            ns = min([x for x in (A[2], B[2], C[2]) if x is not None] + [s]); ne = max([x for x in (A[3], B[3], C[3]) if x is not None] + [e])
            if ns < s: ns = snap_silence(v, ns, -1)
            if ne > e: ne = snap_silence(v, ne, +1)
            ns = max(0.0, round(ns, 3)); ne = round(ne, 3)
            if (ns, ne) == (s, e): ns, ne = s - 0.1, e + 0.1
            s, e = ns, ne; recut = True
            if e - s > MAXDUR: break
        if recut and a.fix and e - s <= MAXDUR:
            cut(v, s, e, path); it.update(start=round(s, 3), end=round(e, 3), stem=True)
        D = check_turbo(path, v, it["start"], it["end"], it.get("text", "")) if (not recut or e - s <= MAXDUR) else (False, "未复核")
        ol, orr = bool(it.get("other_l")), bool(it.get("other_r"))
        A = check_vad(v, it["start"], it["end"], ol, orr); B = check_words(v, it["start"], it["end"], ol, orr); C = check_energy(v, it["start"], it["end"])
        E = check_music(path, v, it["start"], it["end"]) if path.exists() else (False, "无文件")
        # 2026-11-09 作者：第五项（背景音乐）先作参考，不作硬门槛——由他按编号试听决定
        allok = A[0] and B[0] and C[0] and D[0]
        status = "OK" if allok else ("DELETE?" if e - s > MAXDUR else "FAIL")
        # 作者 耳听认可（voice_sources.json 的 author_ok 写明原因）：自动判定没过的项照样列出，但不阻塞
        if not allok and it.get("author_ok"): status = "OK·作者耳听"
        note = "；".join(x for x in (it.get("other_l"), it.get("other_r"), it.get("author_ok")) if x)
        rows.append(dict(file=name, note=note, A=("✓ " if A[0] else "✗ ") + A[1], B=("✓ " if B[0] else "✗ ") + B[1], C=("✓ " if C[0] else "✗ ") + C[1],
                         D=("✓ " if D[0] else "✗ ") + D[1], E=("✓ " if E[0] else "△ ") + E[1], before=f"{e0 - s0:.2f}", after=f"{it['end'] - it['start']:.2f}",
                         recut="重剪" if recut and status != "DELETE?" else "", status=status))
        print(name, status, rows[-1]["before"], "->", rows[-1]["after"], "|", rows[-1]["A"], "|", rows[-1]["B"], "|", rows[-1]["C"], "|", rows[-1]["D"], "|", rows[-1]["E"], flush=True)
    if a.fix: SOURCES.write_text(json.dumps(src, ensure_ascii=False, indent=1) + "\n")
    with open(report / "voice_check.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)
    if os.environ.get("CHII_VOICE_SOURCES"):   # 候选模式：记录写进报告目录，不动游戏的 voice_check.json
        globals()["RECORD"] = report / "voice_check.json"
    if not a.only:   # 全量跑完才覆盖记录；--only 只更新这几条
        rec = {}
    else:
        rec = json.loads(RECORD.read_text()) if RECORD.exists() else {}
    for r in rows:
        rec[r["file"]] = dict(status=r["status"], sha256=hashlib.sha256((VOICE / r["file"]).read_bytes()).hexdigest()
                              if (VOICE / r["file"]).exists() else None, A=r["A"], B=r["B"], C=r["C"], D=r["D"], E=r["E"], note=r["note"])
    RECORD.write_text(json.dumps(dict(sorted(rec.items())), ensure_ascii=False, indent=1) + "\n")
    bad = [r for r in rows if not r["status"].startswith("OK")]
    print(f"voice_check: {len(rows) - len(bad)}/{len(rows)} complete; report {report / 'voice_check.csv'}")
    sys.exit(1 if bad else 0)

if __name__ == "__main__":
    main()
