# -*- coding: utf-8 -*-
"""
曼巴球素材加工（一次性，但可以反复重跑）

输入：
  人头照   C:/Users/liudianban/Downloads/IMG_1794196600603.jpg
  肘击视频 C:/Users/liudianban/Desktop/比赛/202611091200.mp4

输出：
  balls/art/mamba/body.png        人头抠图（透明底，512×512）
  balls/art/mamba/elbow_XX.png    肘击序列帧（320×320，圆形柔和边缘）
  audio/sfx/mamba_elbow.ogg       肘击音效（用户单独给的 mp3 → 归一化 → ogg）

用法：
  <python> _工具/做素材_曼巴.py          # 人头 + 肘击帧 + 音效
  <python> _工具/做素材_曼巴.py --no-sfx # 只做图
  <python> _工具/做素材_曼巴.py --sfx-video  # 音效改从视频音轨里切（备用）
依赖：pillow, numpy, imageio-ffmpeg（ffmpeg 二进制来自后者）
"""
import os
import sys
import glob
import math
import wave
import shutil
import subprocess

import numpy as np
import cv2
from PIL import Image, ImageFilter, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TMP = os.path.join(ROOT, "_素材临时")
OUT_ART = os.path.join(ROOT, "balls", "art", "mamba")
OUT_SFX = os.path.join(ROOT, "audio", "sfx")

HEAD_SRC = r"C:\Users\liudianban\Downloads\IMG_1794196600603.jpg"
VIDEO_SRC = r"C:\Users\liudianban\Desktop\比赛\202611091200.mp4"

# ── 人头：裁框（源图 396×223，头在 (137,12)-(273,185)），抠掉蓝底
HEAD_BOX = (110, 2, 300, 196)   # 略留余量，靠色相抠图去掉背景
HEAD_OUT = 512
BLUE_HUE = 200.0                # 背景色相（度）
BLUE_SIG = 26.0                 # 色相容差：偏离多少度开始不认作背景
BOTTOM_FADE = 0.10              # 底下这一小段渐隐（.10 = 10%），把球衣那道硬切口化掉
                                # ⚠ 背景蓝其实很淡（(66,136,181)，b-max(r,g) 只有 45），
                                #   按「蓝-红」差值抠会留一层半透明蓝膜，必须走色相

# ── 肘击：视频里第 2 次挥肘（0.87–1.33s，视频实际 30fps）
FX_T0 = 0.85
FX_T1 = 1.35
FX_FPS = 30
FX_OUT = 400
# 固定正方形裁框（原视频有效画面 1466×1078 里的坐标）。
# ⚠ 手肘的鼓包在这段画面的右下，框要把它和上臂、前臂都包进去 ——
#   只框鼓包就是一个肉团（第一版被否掉的就是这个）
FX_CX = 820
FX_CY = 480
FX_SIDE = 1000
EDGE_FADE = 0.13                # 被画框切断的那三条边，往里渐隐多少（占边长比例）

# ── 音效：用户单独给的肘击音效（手机录的 mp3）；--sfx-video 时改用视频音轨
SFX_SRC = r"C:\Users\liudianban\Downloads\SVID_20261109_120755_1_trimmed.mp3"
SFX_DB = -1.5               # 归一化峰值
SFX_AT = 2.45               # 仅 --sfx-video 用：视频音轨里从第几秒切
SFX_LEN = 0.60              # 仅 --sfx-video 用：切多长


def ffmpeg_exe():
    import imageio_ffmpeg
    return imageio_ffmpeg.get_ffmpeg_exe()


def ensure_dirs():
    for d in (OUT_ART, OUT_SFX, TMP):
        os.makedirs(d, exist_ok=True)


# ⚠ cv2.imread / imwrite 走不了中文路径（本工程路径里有「弹球对战」），必须自己转字节
def _imread(p):
    return cv2.imdecode(np.fromfile(p, dtype=np.uint8), cv2.IMREAD_COLOR)


def _imwrite(p, im):
    cv2.imencode(".png", im)[1].tofile(p)


# 手臂轮廓：皮肤色相抠图 + 形态学去噪 + 按外轮廓填实（手肘内侧的洞自动补上）
def _arm_mask(bgr, thr=0.004):
    hsv = cv2.cvtColor(bgr, cv2.COLOR_BGR2HSV)
    h = hsv[:, :, 0].astype(np.int16)
    s = hsv[:, :, 1].astype(np.int16)
    v = hsv[:, :, 2].astype(np.int16)
    skin = ((h >= 4) & (h <= 23) & (s > 40) & (s < 200) & (v > 40)).astype(np.uint8)
    m = cv2.morphologyEx(skin, cv2.MORPH_OPEN, np.ones((7, 7), np.uint8))
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, np.ones((15, 15), np.uint8))
    # 把毛刺磨平：先糊再二值化。不磨的话轮廓是一圈锯齿，放大到游戏里像被撕开的肉
    m = (cv2.GaussianBlur(m.astype(np.float32), (0, 0), 4.0) > 0.5).astype(np.uint8)
    cnts, _ = cv2.findContours(m, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    out = np.zeros_like(m)
    tot = m.size
    for c in cnts:
        if cv2.contourArea(c) > tot * thr:
            cv2.drawContours(out, [c], -1, 1, -1)
    # 再磨一遍：轮廓线本身也带锯齿
    out = (cv2.GaussianBlur(out.astype(np.float32), (0, 0), 3.0) > 0.5).astype(np.uint8)
    return out


# ══════════════════════════════════════════════════════════
#  ① 人头
# ══════════════════════════════════════════════════════════
def make_head():
    im = Image.open(HEAD_SRC).convert("RGB").crop(HEAD_BOX)
    a = np.asarray(im).astype(np.float32) / 255.0
    r, g, b = a[:, :, 0], a[:, :, 1], a[:, :, 2]
    mx, mn = a.max(2), a.min(2)
    df = mx - mn
    v = mx
    s = np.where(mx > 1e-6, df / np.maximum(mx, 1e-6), 0.0)
    h = np.zeros_like(mx)
    m = df > 1e-6
    safe = np.maximum(df, 1e-6)
    i = m & (mx == r)
    h[i] = (60.0 * (((g - b) / safe) % 6.0))[i]
    i = m & (mx == g)
    h[i] = (60.0 * ((b - r) / safe + 2.0))[i]
    i = m & (mx == b)
    h[i] = (60.0 * ((r - g) / safe + 4.0))[i]

    # 蓝色键：色相接近 BLUE_HUE、有点饱和、不太暗 —— 三条同时满足才算背景
    hd = np.minimum(np.abs(h - BLUE_HUE), 360.0 - np.abs(h - BLUE_HUE))
    key = np.exp(-(hd / BLUE_SIG) ** 2) \
        * np.clip((s - 0.08) / 0.18, 0.0, 1.0) \
        * np.clip((v - 0.12) / 0.18, 0.0, 1.0)
    alpha = np.clip(1.0 - key * 1.25, 0.0, 1.0)
    # 底下那一小段渐隐，免得球衣被切出一道生硬的直边
    if BOTTOM_FADE > 0:
        hh = alpha.shape[0]
        f0 = int(hh * (1.0 - BOTTOM_FADE))
        ramp = np.ones(hh, dtype=np.float32)
        ramp[f0:] = np.linspace(1.0, 0.0, hh - f0)
        alpha *= ramp[:, None]
    am = Image.fromarray((alpha * 255).astype(np.uint8))
    am = am.filter(ImageFilter.MedianFilter(3)).filter(ImageFilter.MinFilter(3))
    am = am.filter(ImageFilter.GaussianBlur(0.6))
    alpha = np.asarray(am).astype(np.float32) / 255.0

    out = Image.fromarray(np.dstack([np.asarray(im), (alpha * 255).astype(np.uint8)]), "RGBA")
    out = out.resize((HEAD_OUT, HEAD_OUT), Image.LANCZOS)
    # 放大之后柔一档再锐回来，避免锯齿和糊
    out = out.filter(ImageFilter.UnsharpMask(radius=2.0, percent=90, threshold=2))
    p = os.path.join(OUT_ART, "body.png")
    out.save(p)
    print("[人头] %s  %s" % (p, out.size))


# ══════════════════════════════════════════════════════════
#  ② 肘击序列帧
# ══════════════════════════════════════════════════════════
def make_fx():
    ff = ffmpeg_exe()
    raw = os.path.join(TMP, "fx_raw")
    shutil.rmtree(raw, ignore_errors=True)
    os.makedirs(raw, exist_ok=True)
    # 视频 2448×1078，左右有黑边，有效画面 x∈[491,1956]
    subprocess.run([ff, "-hide_banner", "-loglevel", "error", "-y",
                    "-ss", str(FX_T0), "-t", str(FX_T1 - FX_T0 + 0.2),
                    "-i", VIDEO_SRC,
                    "-vf", "crop=1466:1078:491:0,fps=%d" % FX_FPS,
                    os.path.join(raw, "f_%03d.png")], check=True)
    fs = sorted(glob.glob(os.path.join(raw, "f_*.png")))
    n = int(round((FX_T1 - FX_T0) * FX_FPS))
    fs = fs[:n]
    if not fs:
        print("[肘击] 没抽到帧")
        return

    # ① 先把每一帧的整只手臂轮廓抠出来（不裁框，整幅画面都算法）
    masks = []
    prev = None
    for f in fs:
        raw = _arm_mask(_imread(f))
        if prev is not None:
            inter = float(cv2.bitwise_and(raw, prev).sum())
            union = float(cv2.bitwise_or(raw, prev).sum()) or 1.0
            # 相邻两帧轮廓应当几乎一样（手臂是慢慢动的）。IoU 掉下来就说明这一帧
            # 被挥肘残影冲白了、抠不干净 —— 沿用上一帧，别让它突然凹一块
            m = raw if inter / union > 0.93 else prev
        else:
            m = raw
        masks.append(m)
        prev = raw

    # ② 所有帧共用同一个外接框（并集），这样一整段动画的缩放、位置都不抖
    uy0, uy1, ux0, ux1 = 1 << 30, -1, 1 << 30, -1
    for m in masks:
        ys, xs = np.where(m > 0)
        if len(ys) == 0:
            continue
        uy0, uy1 = min(uy0, ys.min()), max(uy1, ys.max())
        ux0, ux1 = min(ux0, xs.min()), max(ux1, xs.max())
    pad = 6
    ux0, uy0 = max(0, ux0 - pad), max(0, uy0 - pad)
    ux1, uy1 = ux1 + pad, uy1 + pad
    bw, bh = ux1 - ux0, uy1 - uy0
    scale = FX_OUT / float(max(bw, bh))          # 长边固定成 FX_OUT，另一条按比例
    ow, oh = max(2, int(round(bw * scale))), max(2, int(round(bh * scale)))
    print("[肘击] 外接框 %dx%d -> 输出 %dx%d" % (bw, bh, ow, oh))

    # ③ 逐帧抠图输出（保留原始长宽比，整只手肘都在画面里）
    for i, f in enumerate(fs):
        bgr = _imread(f)
        alpha = cv2.GaussianBlur(masks[i].astype(np.float32), (0, 0), 1.6)
        # ⚠ 这段素材是「贴脸特写」，手肘本身被画框切掉三条边（左/下/右），
        #   这三条边在贴图上就是三条直线 —— 不处理的话贴到游戏里就像把一张
        #   方形视频糊上去（2026-11-09 用户当场否掉的就是这个）。
        #   只能把这三条被切断的边做成渐隐，让方块感消失；真正的轮廓只有上边那条。
        hh, ww = alpha.shape
        fx, fy = int(ww * EDGE_FADE), int(hh * EDGE_FADE)
        ramp_l = np.clip(np.arange(ww, dtype=np.float32) / max(fx, 1), 0.0, 1.0)[None, :]
        ramp_r = np.clip((ww - 1 - np.arange(ww, dtype=np.float32)) / max(fx, 1), 0.0, 1.0)[None, :]
        ramp_b = np.clip((hh - 1 - np.arange(hh, dtype=np.float32)) / max(fy, 1), 0.0, 1.0)[:, None]
        alpha = alpha * np.minimum(np.minimum(ramp_l, ramp_r), ramp_b)
        crop = bgr[uy0:uy1, ux0:ux1]
        al = alpha[uy0:uy1, ux0:ux1]
        px = np.clip((crop.astype(np.float32) / 255.0 - 0.40) * 1.22 + 0.40, 0.0, 1.0)
        px = cv2.resize(px, (ow, oh), interpolation=cv2.INTER_AREA)
        al = cv2.resize(al, (ow, oh), interpolation=cv2.INTER_AREA)
        rgba = np.dstack([px, al])
        cv2.imencode(".png", (rgba * 255).astype(np.uint8))[1].tofile(
            os.path.join(OUT_ART, "elbow_%02d.png" % (i + 1)))
    # 长宽比写进一个文本，游戏里按它算宽度（不然每帧都得读贴图尺寸）
    with open(os.path.join(OUT_ART, "elbow_ratio.txt"), "w", encoding="utf-8") as fh:
        fh.write("%.4f" % (ow / float(oh)))
    print("[肘击] %d 帧 -> %s  (%d fps, %.2fs, 长宽比 %.3f)"
          % (len(fs), OUT_ART, FX_FPS, len(fs) / FX_FPS, ow / float(oh)))


# ══════════════════════════════════════════════════════════
#  ③ 音效
# ══════════════════════════════════════════════════════════
def make_sfx(from_video=False):
    ff = ffmpeg_exe()
    wav = os.path.join(TMP, "sfx_in.wav")
    src = VIDEO_SRC if from_video else SFX_SRC
    args = [ff, "-hide_banner", "-loglevel", "error", "-y"]
    if from_video:
        args += ["-ss", str(SFX_AT), "-t", str(SFX_LEN + 0.1)]
    args += ["-i", src, "-vn", "-ac", "1", "-ar", "48000", wav]
    subprocess.run(args, check=True)
    with wave.open(wav, "rb") as w:
        sr = w.getframerate()
        a = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768.0
    if from_video:
        seg = a[int(SFX_AT * sr):int((SFX_AT + SFX_LEN) * sr)].copy()
        seg = a[:int(SFX_LEN * sr)].copy()
    else:
        seg = a.copy()
    seg -= seg.mean()                                   # 去直流
    # ── 掐头：手机录的这段前面有一段低电平起手（实测约 10ms），虽然不响，
    #   但会让「炸开」的那一下晚到。用户 2026-11-09：「攻击音效有点滞后，
    #   要在出伤的一瞬间一起出来」。
    #   定位方式：2ms RMS 包络第一次超过「最大 RMS - 14dB」就是真正炸开的位置，
    #   再往前留 3ms 余量，别把起音本身削了（削了就变成「咔」一声）
    w2 = max(1, int(0.002 * sr))
    m2 = len(seg) // w2
    lead_ms = 0.0
    if m2 > 8:
        rms = np.sqrt((seg[:m2 * w2].reshape(m2, w2) ** 2).mean(axis=1))
        rdb = 20.0 * np.log10(np.maximum(rms, 1e-9))
        idx = int(np.argmax(rdb > float(rdb.max()) - 14.0))
        if idx > 0:
            cut = max(0, idx * w2 - int(0.003 * sr))
            if cut > int(0.001 * sr):
                lead_ms = cut / sr * 1000.0
                seg = seg[cut:]
    # ── 掐尾：末尾那点底噪不要
    thr = max(float(np.abs(seg).max()) * 0.02, 1e-4)
    loud = np.where(np.abs(seg) > thr)[0]
    if len(loud):
        seg = seg[:min(len(seg), int(loud[-1]) + int(0.02 * sr))]
    peak = float(np.abs(seg).max()) or 1.0
    seg *= (10 ** (SFX_DB / 20.0)) / peak
    # 掐头去尾，避免点击声
    fi, fo = int(0.0015 * sr), int(0.04 * sr)
    seg[:fi] *= np.linspace(0.0, 1.0, fi)
    seg[-fo:] *= np.linspace(1.0, 0.0, fo)
    out_wav = os.path.join(TMP, "sfx_out.wav")
    with wave.open(out_wav, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes((np.clip(seg, -1, 1) * 32767).astype(np.int16).tobytes())
    # ⚠ 一次性冲击音效用【wav】而不是 ogg：ogg 起播要先解一个 vorbis 包，
    #   有几百个采样的预热；wav 是裸 PCM，第 0 个采样就是第 0 个采样。
    #   这段才 1 秒、48k 单声道，wav 也就 96KB，为了「零延迟」值这个体积
    wav_out = os.path.join(OUT_SFX, "mamba_elbow.wav")
    shutil.copyfile(out_wav, wav_out)
    # ogg 也留一份（网页嵌入 / 以后想换回去都方便，游戏里不用它）
    ogg = os.path.join(OUT_SFX, "mamba_elbow.ogg")
    subprocess.run([ff, "-hide_banner", "-loglevel", "error", "-y", "-i", out_wav,
                    "-c:a", "libvorbis", "-q:a", "5", ogg], check=True)
    print("[音效] %s  (%.3fs, 峰值 %.1f dB, 掐掉起手 %.1f ms)"
          % (wav_out, len(seg) / sr, SFX_DB, lead_ms))


if __name__ == "__main__":
    ensure_dirs()
    if "--sfx-only" in sys.argv:          # 只重做音效，不动已经剪好的图
        make_sfx(from_video="--sfx-video" in sys.argv)
        sys.exit(0)
    make_head()
    make_fx()
    if "--no-sfx" in sys.argv:
        print("[音效] 跳过")
    else:
        make_sfx(from_video="--sfx-video" in sys.argv)
