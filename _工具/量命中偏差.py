# 对齐测量：品红十字（=命中判定点）与爆炸白亮核差多少像素
#   标尺：绿色方块画在屏幕坐标 (100,100) 和 (400,800)，用来确认图像像素 == 绘制坐标
#   用法：python _工具/量命中偏差.py
# ⚠ 本机没有 PIL，走 ffmpeg 导 rawvideo + 手撸字节。
import subprocess

FFMPEG = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
BASE = r"C:\Users\liudianban\AppData\Roaming\Godot\app_userdata\弹球对战"


def load(path):
    p = subprocess.run(
        [FFMPEG, "-v", "error", "-i", path, "-f", "rawvideo", "-pix_fmt", "rgba", "-"],
        capture_output=True)
    d = p.stdout
    with open(path, "rb") as f:
        head = f.read(24)
    return d, int.from_bytes(head[16:20], "big"), int.from_bytes(head[20:24], "big")


def analyze(path):
    d, w, h = load(path)
    mag = []
    green = []
    bright = []
    for y in range(h):
        base = y * w * 4
        for x in range(w):
            i = base + x * 4
            r, g, b = d[i], d[i + 1], d[i + 2]
            lum = (r * 299 + g * 587 + b * 114) // 1000
            if r > 150 and b > 150 and g < r - 60 and g < b - 60:
                mag.append((x, y))
            elif g > 150 and r < 110 and b < 110:
                green.append((x, y))
            elif lum > 215 and max(r, g, b) - min(r, g, b) < 70:
                bright.append((x, y, lum))
    print("=== %s  (%dx%d)  品红 %d / 绿标尺 %d / 亮块 %d" % (
        path.split("\\")[-1], w, h, len(mag), len(green), len(bright)))

    # 标尺：两个绿方块的实际位置
    if green:
        ys = sorted(set(p[1] for p in green))
        groups = []
        cur = [ys[0]]
        for v in ys[1:]:
            if v - cur[-1] > 3:
                groups.append(cur); cur = []
            cur.append(v)
        groups.append(cur)
        for gp in groups:
            sel = [p for p in green if gp[0] <= p[1] <= gp[-1]]
            if len(sel) < 20:
                continue
            print("   绿标尺块：x[%d,%d] y[%d,%d]  中心 (%.1f, %.1f)" % (
                min(p[0] for p in sel), max(p[0] for p in sel),
                min(p[1] for p in sel), max(p[1] for p in sel),
                sum(p[0] for p in sel) / len(sel), sum(p[1] for p in sel) / len(sel)))

    if not mag:
        print("   （这张图没有品红十字）\n")
        return
    mx = sum(p[0] for p in mag) / len(mag)
    my = sum(p[1] for p in mag) / len(mag)
    print("   品红十字中心（=命中判定点） = (%.1f, %.1f)" % (mx, my))
    if not bright:
        print("   附近没有亮块！\n")
        return
    # 最亮的 1 个像素 = 玩家眼睛会盯住的那点
    peak = max(bright, key=lambda p: p[2])
    # 最亮的 30 个像素的质心（抗噪）
    top = sorted(bright, key=lambda p: -p[2])[:30]
    tx = sum(p[0] for p in top) / len(top)
    ty = sum(p[1] for p in top) / len(top)
    print("   白核最亮像素 = (%.0f, %.0f)   相对判定点偏移 (%.1f, %.1f)" % (
        peak[0], peak[1], peak[0] - mx, peak[1] - my))
    print("   白核 top30 质心 = (%.1f, %.1f)  偏移 (%.1f, %.1f)" % (
        tx, ty, tx - mx, ty - my))
    print()


for f in ["hit_A_单发命中.png", "hit_B_命中当帧.png",
          "hit_B_命中后012.png", "hit_B_命中后042.png"]:
    try:
        analyze(BASE + "\\" + f)
    except Exception as e:
        print("!! %s -> %s\n" % (f, e))
