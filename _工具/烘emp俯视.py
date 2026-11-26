# -*- coding: utf-8 -*-
"""
把 scifi/140_emp-blast 这个【侧面低视角的半球罩】烘成【俯视口径】。

为什么必须烘、不能靠绘制变换凑：
    源图是「站在地上的一顶玻璃罩」——罩子里是一道道【水平】扫描线，
    最底下有一条横贯全宽的亮线，那是罩子和地面相交的【赤道线】。
    纯俯视里根本没有「水平」这个概念。压扁 / 镜像拼球都只是在改轮廓，
    罩子内部的横线照样横着，一眼还是侧面拍的（先试过三版，都翻车）。

真正的俯视口径：
    一顶半球罩从正上方看，看到的是它的【底圆】，罩子上的纬度线会变成
    【同心圆】。所以做法是把罩子按高度切成一圈圈，再一圈圈套进圆盘里：
        半径 t（0=圆心，1=圆边）  ←→  源图的行 v = 96 - 75*t
    于是：
      · 罩子里那些水平扫描线  → 一圈圈同心圆（真·俯视）
      · 罩子顶上的亮帽子      → 最外面那圈冲击波前沿
      · 最底下那条赤道线      → 圆心那个亮点（起爆的核心）
      · 罩子从下往上长        → 圆盘从圆心往外扩（爆炸的动作就保住了）

    另外每一行只取「亮像素的平均值」，不按角度铺源图的横坐标 ——
    这样出来是【完全径向对称】的，不会有接缝、不会有一半亮一半暗。
    爆炸本来就该是径向对称的，横坐标那点细节留着反而破坏俯视感。

用法：
    python 烘emp俯视.py
输出：
    特效/sheets/scifi/140_emp-blast_top.png（97 帧，单帧 192×192，9 列）
"""

import subprocess, struct, math, colorsys

FF = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
SRC = r"D:\我的项目\弹球对战\特效\sheets\scifi\140_emp-blast.png"
DST = r"D:\我的项目\弹球对战\特效\sheets\scifi\140_emp-blast_top.png"

FW, FH, COLS = 152, 116, 9
FRAMES = 97
GROUND_Y = 96.0      # 源图里赤道线在第几行（`量emp爆炸.py` 量的）
DOME_R = 75.0        # 罩子半径（源图像素）；t=1 对应 v = 96-75 = 21
OS = 192             # 输出单帧边长，正好 96 个半径像素 = 96 行可用剖面，1:1

# ── 调色 ────────────────────────────────────────────────────
# 源图罩子内部大面积是灰白色的，按行平均之后整颗就成了一块脏灰（像张唱片）。
# 把低饱和的灰白往电浆蓝拉、把本来就蓝/品红的地方加饱和，才像「能量」而不像「烟」
#   HUE_BLUE: 灰白要拉到的色相（0.55 ≈ 200°，青蓝）
#   SAT_PUSH: 原有彩色的饱和度倍数
#   SAT_FILL: 灰白补偿到的最低饱和度
#   A_PUSH  : 整体透明度倍数（深色场地里太淡会看不见）
HUE_BLUE = 0.55
SAT_PUSH = 1.55
SAT_FILL = 0.45
A_PUSH = 1.30


def grade(r, g, b, a):
    hh, ss, vv = colorsys.rgb_to_hsv(r / 255.0, g / 255.0, b / 255.0)
    # 灰白（饱和度低）→ 色相往蓝、饱和度补到 SAT_FILL；本色越鲜艳越保留原样
    keep = min(1.0, ss / 0.45)
    d = hh - HUE_BLUE
    if d > 0.5:
        d -= 1.0
    elif d < -0.5:
        d += 1.0
    hh = HUE_BLUE + d * keep
    ss = min(1.0, ss * SAT_PUSH)
    ss = max(ss, SAT_FILL * (1.0 - keep))
    vv = min(1.0, vv * 1.06)
    rr, gg, bb = colorsys.hsv_to_rgb(hh % 1.0, ss, vv)
    return (int(rr * 255 + 0.5), int(gg * 255 + 0.5), int(bb * 255 + 0.5),
            min(255, int(a * A_PUSH + 0.5)))


# ── 1. 读源图 ────────────────────────────────────────────────
with open(SRC, "rb") as f:
    head = f.read(33)
W, H = struct.unpack(">II", head[16:24])
raw = subprocess.run([FF, "-v", "error", "-i", SRC, "-f", "rawvideo",
                      "-pix_fmt", "rgba", "-"], capture_output=True).stdout
assert len(raw) == W * H * 4, (len(raw), W * H * 4)
print("源图 {}x{}  帧 {} 张".format(W, H, FRAMES))

# ── 2. 逐帧做径向亮度剖面 ────────────────────────────────────
# prof[i][y] = (r, g, b, a)  该行「亮像素」的平均颜色与平均 alpha
prof = []
for i in range(FRAMES):
    fx = (i % COLS) * FW
    fy = (i // COLS) * FH
    rows = []
    for y in range(FH):
        base = ((fy + y) * W + fx) * 4
        sr = sg = sb = sa = 0
        n = 0
        for x in range(FW):
            p = base + x * 4
            a = raw[p + 3]
            if a == 0:
                continue
            sr += raw[p] * a
            sg += raw[p + 1] * a
            sb += raw[p + 2] * a
            sa += a
            n += 1
        if n == 0:
            rows.append((0, 0, 0, 0))
        else:
            rows.append(grade(sr // sa, sg // sa, sb // sa, sa // n))
    prof.append(rows)

# ── 3. 预计算每个输出像素该采哪一行 ──────────────────────────
# (帧内像素序号, 行0, 行1, 行1权重, alpha 系数)；行 = -1 表示圆外
R = OS // 2.0
plan = []
for j in range(OS):
    dy = j - R + 0.5
    for i2 in range(OS):
        dx = i2 - R + 0.5
        rho = math.hypot(dx, dy)
        t = rho / R
        idx = j * OS + i2
        if t >= 1.0:
            plan.append((idx, -1, -1, 0.0, 0.0))
            continue
        v = GROUND_Y - DOME_R * t
        if v < 0.0:
            v = 0.0
        v0 = int(v)
        v1 = min(FH - 1, v0 + 1)
        fr = v - v0
        # 圆边 2px 内做抗锯齿，别再宽了 —— 太宽会把最外面那圈亮帽子削掉
        aa = min(1.0, (1.0 - t) * 48.0)
        plan.append((idx, v0, v1, fr, aa))

# ── 4. 逐帧上色 ──────────────────────────────────────────────
ROWS_GRID = (FRAMES + COLS - 1) // COLS
OW, OH = OS * COLS, OS * ROWS_GRID
out = bytearray(OW * OH * 4)
print("输出 {}x{}（{} 帧 / {} 列 × {} 行）".format(OW, OH, FRAMES, COLS, ROWS_GRID))

for i in range(FRAMES):
    px = (i % COLS) * OS
    py = (i // COLS) * OS
    rows = prof[i]
    for (idx, v0, v1, fr, aa) in plan:
        if v0 < 0:
            continue
        c0 = rows[v0]
        if fr < 0.004 or v0 == v1:
            r, g, b, a = c0
        else:
            c1 = rows[v1]
            r = int(c0[0] + (c1[0] - c0[0]) * fr)
            g = int(c0[1] + (c1[1] - c0[1]) * fr)
            b = int(c0[2] + (c1[2] - c0[2]) * fr)
            a = int(c0[3] + (c1[3] - c0[3]) * fr)
        if a == 0:
            continue
        a = int(a * aa)
        if a == 0:
            continue
        o = ((py + idx // OS) * OW + px + idx % OS) * 4
        out[o] = r
        out[o + 1] = g
        out[o + 2] = b
        out[o + 3] = a

p = subprocess.run([FF, "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgba",
                    "-s", "{}x{}".format(OW, OH), "-i", "-", "-y", DST],
                   input=bytes(out), capture_output=True)
print("rc", p.returncode, p.stderr.decode()[:400])
print("写好 ->", DST)
