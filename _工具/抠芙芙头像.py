# -*- coding: utf-8 -*-
"""
从截图里把 Q 版芙芙抠出来，做成球用的头像贴图。

用法：
    python _工具/抠芙芙头像.py

输入：C:\\Users\\liudianban\\Pictures\\Screenshots\\屏幕截图 2026-11-14 004405.png
输出：balls/art/fufu/head.png（512×512，带透明通道）
      _工具/_tmp/fufu_preview.png（深底预览，用来肉眼验抠图）

做法（不手画任何线条，全部来自原图）：
  1. 棋盘格背景 = 「颜色接近纯白/浅蓝」且「3×3 邻域几乎是平的」的像素；
  2. 沿行/列把 ≤GAP 的窄缝补平（棋盘格之间的接缝），再外扩 1 像素；
  3. 连通块判定：**只把连到画面边缘的块当背景**
     （⚠ 不能按面积筛：头发最亮处是纯白+平整，跟棋盘格同色，按面积筛会把整片头发挖空）；
  4. 前景碎屑清理：小块 + 细长条（棋盘格接缝残留）扔掉；
  5. 通栏细线清理（截图顶部黑边、接缝留下的整行/整列）；
  6. 裁掉截图的边框和底部字幕，把人物放进正方形并居中；
  7. alpha 边缘轻微羽化，避免锯齿。
"""

import os
from collections import deque

import numpy as np
from PIL import Image, ImageFilter

SRC = r"C:\Users\liudianban\Pictures\Screenshots\屏幕截图 2026-11-14 004405.png"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "balls", "art", "fufu", "head.png")
PREVIEW = os.path.join(ROOT, "_工具", "_tmp", "fufu_preview.png")

WHITE = (255, 255, 255)
BLUE = (102, 170, 197)
FLAT_TOL = 8          # 3×3 邻域极差阈值
NEAR_WHITE = 45
NEAR_BLUE = 60
GAP = 7               # 棋盘格接缝宽度上限，≤ 这个就补平
DILATE = 1            # 背景外扩像素
MIN_BG_AREA = 1200    # 小于这个面积的「背景块」当成人物身上的高光
MIN_FG_AREA = 2000    # 小于这个面积的前景碎屑扔掉
THIN_SIDE = 8         # 前后景连通块的最短边 ≤ 这个 → 当接缝残留扔掉
FRAME = 6             # 截图四周的边框，先扔掉
FRAME_TOP = 13        # 顶部那几行黑边（实测 12 行纯黑）
CUT_BOTTOM = 572      # 底部的「巡演 出发！」字幕行，裁掉
SIZE = 512

NB = ((1, 0), (-1, 0), (0, 1), (0, -1))


def dist(a: np.ndarray, c) -> np.ndarray:
    return np.abs(a - np.array(c, dtype=np.int16)).sum(axis=2)


def fill_gaps(m: np.ndarray, gap: int) -> np.ndarray:
    """沿行、沿列把夹在 True 之间、长度 ≤ gap 的 False 段填成 True。

    棋盘格相邻两格之间的接缝只有几像素宽，颜色是抗锯齿轮廓。
    不补掉的话，抠完之后人物边上会挂一圈细线。
    """
    out = m.copy()
    h, w = m.shape
    for y in range(h):
        row = m[y]
        x = 0
        while x < w:
            if row[x]:
                x += 1
                continue
            x2 = x
            while x2 < w and not row[x2]:
                x2 += 1
            if x > 0 and x2 < w and (x2 - x) <= gap:
                out[y, x:x2] = True
            x = x2
    for x in range(w):
        col = m[:, x]
        y = 0
        while y < h:
            if col[y]:
                y += 1
                continue
            y2 = y
            while y2 < h and not col[y2]:
                y2 += 1
            if y > 0 and y2 < h and (y2 - y) <= gap:
                out[y:y2, x] = True
            y = y2
    return out


def components(m: np.ndarray):
    """连通块，返回 [(像素列表, 是否碰到画面边缘, 外接框)]。"""
    h, w = m.shape
    seen = np.zeros_like(m, dtype=bool)
    out = []
    for sy in range(h):
        for sx in range(w):
            if not m[sy, sx] or seen[sy, sx]:
                continue
            dq = deque([(sx, sy)])
            seen[sy, sx] = True
            px = []
            touch = False
            x0 = x1 = sx
            y0 = y1 = sy
            while dq:
                x, y = dq.popleft()
                px.append((x, y))
                if x <= 1 or y <= 1 or x >= w - 2 or y >= h - 2:
                    touch = True
                x0 = min(x0, x)
                x1 = max(x1, x)
                y0 = min(y0, y)
                y1 = max(y1, y)
                for ddx, ddy in NB:
                    nx, ny = x + ddx, y + ddy
                    if 0 <= nx < w and 0 <= ny < h and m[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        dq.append((nx, ny))
            out.append((px, touch, (x0, y0, x1, y1)))
    return out


def remove_bg(a: np.ndarray) -> np.ndarray:
    h, w, _ = a.shape
    near = (dist(a, WHITE) <= NEAR_WHITE) | (dist(a, BLUE) <= NEAR_BLUE)

    # 3×3 邻域极差：棋盘格内部是纯色，人物身上全是渐变和线稿
    pad = np.pad(a, ((1, 1), (1, 1), (0, 0)), mode="edge")
    mx = np.full((h, w, 3), -1, np.int16)
    mn = np.full((h, w, 3), 999, np.int16)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            s = pad[1 + dy:1 + dy + h, 1 + dx:1 + dx + w]
            mx = np.maximum(mx, s)
            mn = np.minimum(mn, s)
    flat = (mx - mn).max(axis=2) <= FLAT_TOL

    bg = near & flat
    bg = fill_gaps(bg, GAP)
    for _ in range(DILATE):
        for ax in (0, 1):
            for sh in (1, -1):
                bg |= np.roll(bg, sh, axis=ax)

    # 只把「连到画面边缘」的块当背景
    keep = np.zeros_like(bg, dtype=bool)
    for px, touch, _box in components(bg):
        if touch and len(px) >= MIN_BG_AREA:
            for x, y in px:
                keep[y, x] = True
    fg = ~keep

    # ── 前景碎屑：小块 + 细长条（棋盘格接缝的残渣）
    clean = np.zeros_like(fg, dtype=bool)
    for px, _touch, box in components(fg):
        bw = box[2] - box[0] + 1
        bh = box[3] - box[1] + 1
        if len(px) < MIN_FG_AREA:
            continue
        if min(bw, bh) <= THIN_SIDE:
            continue
        for x, y in px:
            clean[y, x] = True
    fg = clean

    # ── 通栏细线：一行/一列几乎全被前景占着、上下（左右）却是空的
    cov_r = fg.sum(axis=1) / float(w)
    cov_c = fg.sum(axis=0) / float(h)
    for y in range(1, h - 1):
        if cov_r[y] > 0.5 and cov_r[y - 1] < 0.15 and cov_r[y + 1] < 0.15:
            fg[y, :] = False
    for x in range(1, w - 1):
        if cov_c[x] > 0.5 and cov_c[x - 1] < 0.15 and cov_c[x + 1] < 0.15:
            fg[:, x] = False
    return fg


def main() -> None:
    a = np.array(Image.open(SRC).convert("RGB"))
    fg = remove_bg(a)
    h, w = fg.shape
    fg[:FRAME_TOP, :] = False
    fg[:, :FRAME] = False
    fg[:, w - FRAME:] = False
    fg[CUT_BOTTOM:, :] = False          # 连字幕一起裁掉

    ys, xs = np.where(fg)
    x0, x1 = xs.min(), xs.max()
    y0, y1 = ys.min(), ys.max()
    side = max(x1 - x0, y1 - y0) + 20
    cx = (x0 + x1) // 2
    # 竖着让脸偏下一点：帽子和呆毛占的地方比下巴多
    cy = (y0 + y1) // 2 - 10
    left = cx - side // 2
    top = cy - side // 2

    rgba = np.zeros((side, side, 4), np.uint8)
    sy0 = max(0, top)
    sy1 = min(h, top + side)
    sx0 = max(0, left)
    sx1 = min(w, left + side)
    dy0, dy1 = sy0 - top, sy1 - top
    dx0, dx1 = sx0 - left, sx1 - left
    sub_fg = fg[sy0:sy1, sx0:sx1]
    rgba[dy0:dy1, dx0:dx1, :3] = np.where(sub_fg[..., None], a[sy0:sy1, sx0:sx1], 0)
    rgba[dy0:dy1, dx0:dx1, 3] = np.where(sub_fg, 255, 0)

    img = Image.fromarray(rgba, "RGBA").resize((SIZE, SIZE), Image.LANCZOS)
    # alpha 边缘羽化 0.8 像素，抗锯齿
    alpha = img.getchannel("A").filter(ImageFilter.GaussianBlur(0.8))
    img.putalpha(alpha)

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    img.save(OUT)
    print("已保存 %s（%d×%d）" % (OUT, SIZE, SIZE))

    # 深底预览，方便肉眼验
    bg = Image.new("RGBA", (SIZE, SIZE), (24, 28, 34, 255))
    bg.alpha_composite(img)
    os.makedirs(os.path.dirname(PREVIEW), exist_ok=True)
    bg.save(PREVIEW)
    print("预览    %s" % PREVIEW)


if __name__ == "__main__":
    main()
