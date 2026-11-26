# -*- coding: utf-8 -*-
# 把 arcane/007_mana-burst（紫色单体爆炸）烘成火焰橙，给班尼火球当命中爆炸用。
# 为什么换这个：002_arcane-missiles_fire 的「爆炸」段每一帧左边都挂着火球拖尾
#   （帧24 左边 2~3 条、帧30 左边 1 条，一直伸到爆心旁边），
#   用整帧当爆炸 = 把火球残影一起放进去，用户一眼就看出来「混剪」。
#   007 是同系列的单体爆炸，每格都独立居中、完全圆形、零污染。
# 色相旋转参数照抄 `烘火焰色.py`（紫 275° → 橙 25°，SHIFT = 110°）。
import struct, subprocess, colorsys

BASE = r"D:\我的项目\弹球对战\特效\sheets\arcane"
SRC = BASE + r"\007_mana-burst.png"
DST = BASE + r"\007_mana-burst_fire.png"
FF = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"

with open(SRC, "rb") as f:
    d = f.read(33)
W, H = struct.unpack(">II", d[16:24])
raw = subprocess.run([FF, "-v", "error", "-i", SRC, "-f", "rawvideo",
                      "-pix_fmt", "rgba", "-"], capture_output=True).stdout
print("size", W, H, len(raw), "expect", W * H * 4)
assert len(raw) == W * H * 4

SHIFT = 110.0 / 360.0
out = bytearray(len(raw))
changed = 0
for i in range(0, len(raw), 4):
    r, g, b, a = raw[i], raw[i + 1], raw[i + 2], raw[i + 3]
    if a == 0:
        continue
    hh, ss, vv = colorsys.rgb_to_hsv(r / 255.0, g / 255.0, b / 255.0)
    if ss < 0.02:
        out[i:i + 4] = bytes((r, g, b, a))
        continue
    changed += 1
    hh = (hh + SHIFT) % 1.0
    # 低饱和的「灰紫柔光」也要染暖，否则留在画面上像一块脏灰
    t = max(0.0, 0.35 - ss) / 0.35
    ss = min(1.0, ss * (1.18 + 2.20 * t))
    vv = min(1.0, vv * (1.06 + 0.10 * t))
    rr, gg, bb = colorsys.hsv_to_rgb(hh, ss, vv)
    out[i:i + 4] = bytes((int(rr * 255 + .5), int(gg * 255 + .5), int(bb * 255 + .5), a))
print("染色像素", changed, "/", W * H)

p = subprocess.run([FF, "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgba",
                    "-s", f"{W}x{H}", "-i", "-", "-y", DST],
                   input=bytes(out), capture_output=True)
print("recolor rc", p.returncode, p.stderr.decode()[:300])
print("→", DST)
