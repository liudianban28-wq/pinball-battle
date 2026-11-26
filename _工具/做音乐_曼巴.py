#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
曼巴球的音乐素材管线（可重跑）：
  · 从用户给的视频里抽出音轨
  · 自动探测首尾的静音区并裁掉（留一点点余量，别把起音削掉）
  · 峰值归一化到 -1.5 dBFS（和 mamba_elbow.ogg 一个口径）
  · 首尾各加 30ms / 120ms 淡入淡出，避免「咔」的爆音
  · 出 ogg（游戏里用，和现有音效格式一致）+ mp3（给用户留的原件）

  python _工具/做音乐_曼巴.py
"""
import os
import re
import subprocess
import sys

import imageio_ffmpeg

FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()

PROJ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# 名称 → (源视频, 游戏内文件名的前缀)
JOBS = [
    ("mamba_death", r"C:\Users\liudianban\Downloads\SVID_20261109_182635_1.mp4", True),
    ("mamba_win", r"C:\Users\liudianban\Desktop\比赛\202611091830.mp4", False),
]

OUT_OGG = os.path.join(PROJ, "audio", "music")
OUT_MP3 = os.path.join(PROJ, "_素材临时", "音乐导出")

TARGET_LUFS = -14.0    # 整体响度目标（-14 LUFS 是游戏音乐的常用口径）
TARGET_TP = -1.5       # 真峰值上限（dBTP），留 1.5dB 余量，转码不会削顶
PAD_HEAD = 0.06        # 起音前留多少秒（负向留白被 clamp 到 0）
PAD_TAIL = 0.10        # 尾音后留多少秒
FADE_IN = 0.03
FADE_OUT = 0.12


def run(args):
    p = subprocess.run([FFMPEG, "-hide_banner", "-nostats"] + args,
                       capture_output=True, text=True, encoding="utf-8",
                       errors="replace")
    return p.returncode, (p.stderr or "") + (p.stdout or "")


def duration_of(src):
    _, log = run(["-i", src])
    m = re.search(r"Duration: (\d+):(\d+):(\d+\.\d+)", log)
    if not m:
        raise RuntimeError("读不到时长：%s" % src)
    return int(m.group(1)) * 3600 + int(m.group(2)) * 60 + float(m.group(3))


def silence_edges(src, total):
    """返回 (开头静音结束时刻 or 0, 结尾静音开始时刻 or total)"""
    _, log = run(["-i", src, "-af", "silencedetect=noise=-40dB:d=0.15", "-f", "null", "-"])
    starts = [float(x) for x in re.findall(r"silence_start: (-?\d+\.?\d*)", log)]
    ends = [float(x) for x in re.findall(r"silence_end: (\d+\.?\d*)", log)]
    head = 0.0
    if starts and starts[0] <= 0.02 and ends:
        head = ends[0]
    tail = total
    if starts and starts[-1] > head and starts[-1] < total - 0.02:
        tail = starts[-1]
    return head, tail


def peak_db(src, ss, to):
    _, log = run(["-ss", "%.3f" % ss, "-to", "%.3f" % to, "-i", src,
                  "-vn", "-af", "volumedetect", "-f", "null", "-"])
    m = re.search(r"max_volume: (-?\d+\.?\d*) dB", log)
    if not m:
        raise RuntimeError("量不到峰值：%s" % src)
    return float(m.group(1))


def loudness(path_or_src, ss=None, to=None):
    """返回 (integrated LUFS, true peak dBTP)。给源文件就先裁一刀再量"""
    pre = []
    if ss is not None:
        pre = ["-ss", "%.3f" % ss, "-to", "%.3f" % to]
    _, log = run(pre + ["-i", path_or_src, "-vn",
                        "-af", "loudnorm=print_format=json", "-f", "null", "-"])
    i = re.search(r'"input_i"\s*:\s*"(-?\d+\.?\d*)"', log)
    tp = re.search(r'"input_tp"\s*:\s*"(-?\d+\.?\d*)"', log)
    if not i:
        raise RuntimeError("量不到响度：%s" % path_or_src)
    return float(i.group(1)), (float(tp.group(1)) if tp else 0.0)


def build(name, src, mono):
    if not os.path.exists(src):
        print("!! 源文件不存在：%s" % src)
        return False
    total = duration_of(src)
    head, tail = silence_edges(src, total)
    ss = max(0.0, head - PAD_HEAD)
    to = min(total, tail + PAD_TAIL)
    dur = to - ss
    lufs_in, tp_in = loudness(src, ss, to)
    fade_out_at = max(0.0, dur - FADE_OUT)

    # 响度统一走 loudnorm：轻的那首（阵亡曲原始只有 -18 LUFS）会被抬上来，
    # 两首在游戏里听着差不多响。⚠ 单靠峰值归一化不行：两首的峰值差不多，
    # 响度却差了 8dB，阵亡曲会显得像没放
    chain = ("afade=t=in:st=0:d=%.3f,"
             "loudnorm=I=%.1f:TP=%.1f:LRA=11,"
             "afade=t=out:st=%.3f:d=%.3f"
             % (FADE_IN, TARGET_LUFS, TARGET_TP, fade_out_at, FADE_OUT))

    print("── %s ──" % name)
    print("   源 %s  时长 %.2fs" % (os.path.basename(src), total))
    print("   静音区 头 %.2fs / 尾 %.2fs → 裁成 %.2fs（%0.2f ~ %0.2f）"
          % (head, total - tail, dur, ss, to))
    print("   原响度 %.1f LUFS / 峰值 %.1f dBTP → 目标 %.1f LUFS"
          % (lufs_in, tp_in, TARGET_LUFS))

    ac = "1" if mono else "2"
    os.makedirs(OUT_OGG, exist_ok=True)
    os.makedirs(OUT_MP3, exist_ok=True)

    ogg = os.path.join(OUT_OGG, name + ".ogg")
    rc, log = run(["-y", "-ss", "%.3f" % ss, "-to", "%.3f" % to, "-i", src, "-vn",
                   "-af", chain, "-ac", ac, "-ar", "44100", "-c:a", "libvorbis",
                   "-q:a", "5", ogg])
    if rc != 0:
        print("!! ogg 失败：%s" % log[-600:])
        return False

    mp3 = os.path.join(OUT_MP3, name + ".mp3")
    rc, log = run(["-y", "-ss", "%.3f" % ss, "-to", "%.3f" % to, "-i", src, "-vn",
                   "-af", chain, "-ac", ac, "-ar", "44100", "-c:a", "libmp3lame",
                   "-b:a", "192k", mp3])
    if rc != 0:
        print("!! mp3 失败：%s" % log[-600:])
        return False

    lufs_out, tp_out = loudness(ogg)
    print("   成响度 %.1f LUFS / 峰值 %.1f dBTP" % (lufs_out, tp_out))
    for p in (ogg, mp3):
        print("   出 %-58s %6.1f KB" % (p, os.path.getsize(p) / 1024.0))
    return True


def main():
    ok = True
    for name, src, mono in JOBS:
        ok = build(name, src, mono) and ok
    print("")
    print("✅ 全部完成" if ok else "❌ 有失败，见上面")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
