"""
消除强尼帽子贴图在实战尺寸(155px)下的摩尔纹。

原理：原图 640px 的斜向布纹周期约 12~18px，缩到 155px 时纹理周期只剩 3~4px，
     且 640/155 = 4.13 为非整数倍 —— GPU 无 mip 双线性采样会跳过大量像素，
     把布纹采样成一圈假网格（摩尔纹）。

做法：预乘 alpha 空间里做高斯模糊(σ=1.8)把布纹压到不存在的频段，
      再 LANCZOS 降到 320px（面积平均，无混叠），最后轻微 unsharp 找回形体清晰度。
      unsharp 只做在 RGB 上，alpha 单独降采样，避免边缘发白。

用法：python _工具/做帽子.py                # 用默认参数生成正式贴图
      python _工具/做帽子.py <sigma> <输出路径>  # 试参数
"""
import sys

import numpy as np
from PIL import Image, ImageFilter

SRC = "_工具/素材/hat_640.png"        # 未处理的 640px 原图（抠图 + 调色已完成）
DST = "balls/art/johnny/hat.png"      # 成品：游戏里读这张

SIGMA = 1.3        # 预滤波强度（实测 σ<1.0 残留假网格，σ>1.8 就糊成橡皮了）
OUT_SIZE = 320     # 实战 155px，320 刚好落在 mip 链 320→160 的第二级附近
UNSHARP_RADIUS = 2.2
UNSHARP_PERCENT = 55


def main() -> None:
    global SIGMA, DST
    if len(sys.argv) >= 3:
        SIGMA = float(sys.argv[1])
        DST = sys.argv[2]

    src = Image.open(SRC).convert("RGBA")
    if src.width != 640:
        print(f"⚠ 源图不是 640（{src.width}），按现有尺寸继续")

    a = np.asarray(src).astype(np.float32) / 255.0
    rgb, al = a[..., :3], a[..., 3:4]

    # ① 预乘空间高斯 —— 透明区的黑色不会渗进边缘
    pm = rgb * al
    pm_img = Image.fromarray((np.clip(pm, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB")
    al_img = Image.fromarray((np.clip(al[..., 0], 0, 1) * 255 + 0.5).astype(np.uint8), "L")
    pm_img = pm_img.filter(ImageFilter.GaussianBlur(SIGMA))
    al_img = al_img.filter(ImageFilter.GaussianBlur(SIGMA))

    pm = np.asarray(pm_img).astype(np.float32) / 255.0
    al = np.asarray(al_img).astype(np.float32)[..., None] / 255.0

    # ② 反预乘回直通色彩，准备降采样
    rgb = np.clip(pm / np.maximum(al, 1e-4), 0, 1)

    # ③ 降采样：RGB 用 LANCZOS（面积平均，无混叠），alpha 用 LANCZOS 保证边缘平滑
    rgb_img = Image.fromarray((rgb * 255 + 0.5).astype(np.uint8), "RGB")
    al_img = Image.fromarray((al[..., 0] * 255 + 0.5).astype(np.uint8), "L")
    rgb_img = rgb_img.resize((OUT_SIZE, OUT_SIZE), Image.LANCZOS)
    al_img = al_img.resize((OUT_SIZE, OUT_SIZE), Image.LANCZOS)

    # ④ 轻微 unsharp 找回形体（帽冠折痕、帽檐边缘），只做 RGB，不碰 alpha
    rgb_img = rgb_img.filter(
        ImageFilter.UnsharpMask(radius=UNSHARP_RADIUS, percent=UNSHARP_PERCENT, threshold=0))

    out = Image.merge("RGBA", (*rgb_img.split(), al_img))
    out.save(DST, optimize=True)

    # 自检：算一下成品的高频能量，跟原图对比
    def hf(im: Image.Image) -> float:
        x = np.asarray(im.convert("RGBA")).astype(np.float32) / 255.0
        g = (x[..., :3] * x[..., 3:4]).sum(-1)
        lap = g[1:-1, 1:-1] * 4 - g[:-2, 1:-1] - g[2:, 1:-1] - g[1:-1, :-2] - g[1:-1, 2:]
        return float(lap.var())

    small = out.resize((155, 155), Image.BILINEAR)
    print(f"源图 640 高频 = {hf(src):.3f}")
    print(f"成品 {OUT_SIZE} 高频 = {hf(out):.3f}")
    print(f"缩到 155 后高频 = {hf(small):.3f}   （原方案约 1.10，越低越没有摩尔纹）")
    print(f"已写入 {DST}")


if __name__ == "__main__":
    main()
