# 量爆炸帧的「核心位置」：多种口径的质心 + 实心包围盒中心
#   目的：确认爆炸该锚在哪一点（命中点要盖在核心上，锚偏了就像旁边冒出一坨）
#   ⚠ 口径不同结果差不少，实心框中心 / 亮度加权质心 / 纯白核心质心 三个都要看，
#     最后按「玩家眼睛会盯着哪里」选一个。
import subprocess

FFMPEG = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
PNG = r"D:\我的项目\弹球对战\特效\sheets\arcane\002_arcane-missiles_fire.png"

W, H = 1440, 1044
FW, FH = 240, 116
COLS = 6

DATA = subprocess.run(
    [FFMPEG, "-v", "error", "-i", PNG, "-f", "rawvideo", "-pix_fmt", "rgba", "-"],
    capture_output=True).stdout


def analyze(fi):
    cx = (fi % COLS) * FW
    cy = (fi // COLS) * FH
    out = {"box": None}
    for lthr, key in ((170, "c170"), (200, "c200"), (235, "c235")):
        sw = sx = sy = 0.0
        bx0, by0, bx1, by1 = 10 ** 9, 10 ** 9, -1, -1
        for y in range(cy, cy + FH):
            for x in range(cx, cx + FW):
                i = (y * W + x) * 4
                a = DATA[i + 3]
                if a < 160:
                    continue
                lum = (DATA[i] * 299 + DATA[i + 1] * 587 + DATA[i + 2] * 114) // 1000
                if lum < lthr:
                    continue
                wgt = lum * a / 255.0
                sw += wgt
                sx += wgt * (x - cx)
                sy += wgt * (y - cy)
                bx0 = min(bx0, x - cx); by0 = min(by0, y - cy)
                bx1 = max(bx1, x - cx); by1 = max(by1, y - cy)
        if sw > 0:
            out[key] = {
                "cen": (sx / sw, sy / sw),
                "box": (bx0, by0, bx1 + 1, by1 + 1),
                "w": bx1 + 1 - bx0, "h": by1 + 1 - by0,
            }
    # 整帧（alpha>=160）的亮度加权质心 + 包围盒
    sw = sx = sy = 0.0
    bx0, by0, bx1, by1 = 10 ** 9, 10 ** 9, -1, -1
    for y in range(cy, cy + FH):
        for x in range(cx, cx + FW):
            i = (y * W + x) * 4
            a = DATA[i + 3]
            if a < 160:
                continue
            bx0 = min(bx0, x - cx); by0 = min(by0, y - cy)
            bx1 = max(bx1, x - cx); by1 = max(by1, y - cy)
            lum = (DATA[i] * 299 + DATA[i + 1] * 587 + DATA[i + 2] * 114) // 1000
            wgt = lum * a / 255.0
            sw += wgt
            sx += wgt * (x - cx)
            sy += wgt * (y - cy)
    out["all"] = {
        "cen": (sx / sw, sy / sw) if sw > 0 else None,
        "box": (bx0, by0, bx1 + 1, by1 + 1),
        "w": bx1 + 1 - bx0, "h": by1 + 1 - by0,
    }
    return out


print("帧  |整帧包围盒      |  整帧亮度质心 | lum>170 质心    | lum>200 质心    | lum>235 质心（纯白核）")
for fi in range(24, 39):
    a = analyze(fi)
    b = a["all"]
    parts = []
    for k in ("c170", "c200", "c235"):
        c = a.get(k)
        if c:
            parts.append("(%.1f,%.1f) %dx%d" % (c["cen"][0], c["cen"][1], c["w"], c["h"]))
        else:
            parts.append("-")
    print("%02d  | x[%3d,%3d) y[%3d,%3d) %3dx%-3d | (%.1f,%.1f) | %s" % (
        fi, b["box"][0], b["box"][2], b["box"][1], b["box"][3], b["w"], b["h"],
        b["cen"][0], b["cen"][1], " | ".join(parts)))
