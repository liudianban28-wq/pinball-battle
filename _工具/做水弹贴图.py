# 生成「水弹」的 8 帧序列图（动态贴图）
#   python _工具/做水弹贴图.py
# 出：balls/art/fufu/water_drop.png —— 横向 8 帧，每帧 64×64
#
# 用户 2026-11-14：「水弹特效太简单，建议找网络素材、找动态贴图」。
# 网上的素材版权和风格都不可控，这里自己做一张：水珠本体 + 亮水线 + 内部
# 旋转的涡泡 + 一点高光。8 帧循环，用起来就是动态贴图。
from PIL import Image
import math
import os

N = 8            # 帧数
S = 64           # 单帧边长
DST = os.path.join(os.path.dirname(__file__), "..", "balls", "art", "fufu", "water_drop.png")
DST = os.path.abspath(DST)

sheet = Image.new("RGBA", (N * S, S), (0, 0, 0, 0))

for f in range(N):
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    px = im.load()
    c = S * 0.5
    phase = math.pi * 2.0
    ph = phase * f / N
    # 三个涡泡，各自绕中心转，转一圈正好是 N 帧
    blobs = []
    for k in range(3):
        a = ph + k * (math.pi * 2.0 / 3.0)
        blobs.append((math.cos(a) * 0.34, math.sin(a) * 0.34, 0.10 + 0.02 * math.sin(ph + k)))

    for y in range(S):
        for x in range(S):
            dx = (x + 0.5 - c) / (S * 0.5)
            dy = (y + 0.5 - c) / (S * 0.5)
            d = math.hypot(dx, dy)
            if d > 1.06:
                continue

            # 外圈柔光
            halo = max(0.0, 1.0 - d) ** 2.2
            # 本体（到 0.66 为止是实的，边缘略透，像水滴）
            body = 0.0
            if d <= 0.70:
                body = 0.78 + 0.22 * (1.0 - d / 0.70)
            # 亮水线：一圈窄的高光
            rim = max(0.0, 1.0 - abs(d - 0.80) / 0.13)
            # 内部涡泡
            swirl = 0.0
            for bx, by, br in blobs:
                swirl = max(swirl, max(0.0, 1.0 - math.hypot(dx - bx, dy - by) / br))
            # 左上高光
            spec = max(0.0, 1.0 - math.hypot(dx + 0.30, dy + 0.34) / 0.20)

            a = min(1.0, 0.30 * halo + 0.72 * body + 0.80 * rim + 0.55 * swirl + 0.85 * spec)
            if a <= 0.004:
                continue

            # 颜色：芯浅青白，边缘亮青，涡泡偏白
            r = 92 + 120 * swirl + 130 * spec + 40 * rim
            g = 205 + 40 * swirl + 40 * spec + 20 * rim
            b = 238 + 16 * swirl + 10 * spec
            px[x, y] = (int(min(255, r)), int(min(255, g)), int(min(255, b)), int(min(255, a * 255)))

    sheet.paste(im, (f * S, 0))

sheet.save(DST)
print(DST, sheet.size)
