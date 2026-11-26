# 量图：比较「火球贴图」与「爆炸帧」的可见尺寸
#   目的：命中瞬间从火球（小）切到爆炸（大）会有个尺寸突变，
#         这里量出两者的实际像素尺寸，好给爆炸定一个「起始缩放」，
#         让它从火球那个大小开始长开。
# 用法：python _工具/量爆炸.py
import subprocess

FFMPEG = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
PNG = r"D:\我的项目\弹球对战\特效\sheets\arcane\002_arcane-missiles_fire.png"

W, H = 1440, 1044
FW, FH = 240, 116
COLS = 6


def load():
    out = subprocess.run(
        [FFMPEG, "-v", "error", "-i", PNG, "-f", "rawvideo", "-pix_fmt", "rgba", "-"],
        capture_output=True)
    d = out.stdout
    if len(d) < W * H * 4:
        raise SystemExit("rawvideo 长度不对：%d" % len(d))
    return d


DATA = load()


def bbox(x0, y0, w, h, min_a=20, min_lum=-1):
    """返回 (bx0,by0,bx1,by1,w,h) —— 满足条件的像素包围盒（bx1/by1 为开区间）"""
    bx0, by0, bx1, by1 = 10 ** 9, 10 ** 9, -1, -1
    for y in range(y0, y0 + h):
        for x in range(x0, x0 + w):
            i = (y * W + x) * 4
            a = DATA[i + 3]
            if a < min_a:
                continue
            if min_lum >= 0:
                lum = (DATA[i] * 299 + DATA[i + 1] * 587 + DATA[i + 2] * 114) // 1000
                if lum < min_lum:
                    continue
            if x < bx0:
                bx0 = x
            if y < by0:
                by0 = y
            if x + 1 > bx1:
                bx1 = x + 1
            if y + 1 > by1:
                by1 = y + 1
    if bx1 < 0:
        return None
    return (bx0, by0, bx1, by1, bx1 - bx0, by1 - by0)


def frame_box(fi, min_a=20, min_lum=-1):
    cx = (fi % COLS) * FW
    cy = (fi // COLS) * FH
    return bbox(cx, cy, FW, FH, min_a, min_lum)


def show(tag, box):
    if box is None:
        print("%-34s 空" % tag)
        return
    print("%-34s x[%d,%d) y[%d,%d)  %dx%d" % (tag, box[0], box[2], box[1], box[3], box[4], box[5]))


print("=== 火球贴图（裁剪区 1236,362 44x40）===")
mb = bbox(1236, 362, 44, 40, 20)
show("全部可见 (alpha>20)", mb)
mb_hard = bbox(1236, 362, 44, 40, 160)
show("实心部分 (alpha>160)", mb_hard)

print()
print("=== 爆炸帧 ===")
for fi in [24, 25, 26, 27, 28, 30, 33, 36, 38]:
    show("帧%02d 全部可见" % fi, frame_box(fi, 20))
    show("帧%02d 实心" % fi, frame_box(fi, 160))

print()
print("=== 换算 ===")
if mb and mb_hard:
    fw_vis = mb[4]
    fw_core = mb_hard[4]
    print("火球可见宽 %d px，实心宽 %d px" % (fw_vis, fw_core))
    print("火球 MSL_SCALE=1.6 → 屏上可见宽 %.1f px，实心宽 %.1f px" % (fw_vis * 1.6, fw_core * 1.6))
    b24 = frame_box(24, 160)
    if b24:
        print("帧24 实心宽 %d px（BOOM_SCALE=1.0）" % b24[4])
        for s in [0.2, 0.25, 0.3, 0.35, 0.4, 0.45, 0.5]:
            print("   BOOM_SCALE=%.2f → 帧24 实心宽 %.1f px" % (s, b24[4] * s))
