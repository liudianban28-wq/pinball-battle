# 验收：火球「飞行时」的白核 与 爆炸「刚出现那一帧」的白核，像素上是不是一样大
#   用法：python _工具/验收火球爆炸大小.py
#   ⚠ 视口 1080x1920，get_image() 出 540x960（缩一半）→ 全部按图像像素比，不换算。
#   ⚠⚠ 阈值必须用【相对最亮】，不能用绝对亮度：
#      爆炸贴图烘焙成橙色后整体亮度比火球的纯白低，用同一个绝对阈值会把爆炸白核砍掉大半，
#      量出来就是「爆炸只有火的 1/3」这种假结论（上一次就被这个骗了一轮）。
import subprocess

FFMPEG = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
BASE = r"C:\Users\liudianban\AppData\Roaming\Godot\app_userdata\弹球对战"


def load_raw(path):
    raw = path + ".raw"
    subprocess.run([FFMPEG, "-y", "-v", "error", "-i", path,
                    "-f", "rawvideo", "-pix_fmt", "rgba", raw], capture_output=True)
    with open(raw, "rb") as f:
        d = f.read()
    with open(path, "rb") as f:
        head = f.read(24)
    return d, int.from_bytes(head[16:20], "big"), int.from_bytes(head[20:24], "big")


def blob(path, tag, keep_gold=False):
    d, w, h = load_raw(path)
    pix = []
    lmax = 0
    for y in range(h):
        base = y * w * 4
        for x in range(w):
            i = base + x * 4
            r, g, b = d[i], d[i + 1], d[i + 2]
            lum = (r * 299 + g * 587 + b * 114) // 1000
            # 白/橙白：不许偏色太厉害（金球 r>>b 会被排除），也不许是纯红标记
            if lum < 120 or max(r, g, b) - min(r, g, b) > 90:
                continue
            pix.append((x, y, lum))
            lmax = max(lmax, lum)
    # 相对阈值：只留最亮那一档，两边口径一致
    cut = lmax - 20
    px = [(x, y, l) for (x, y, l) in pix if l >= cut]
    if not px:
        print("%s：没找到白核" % tag)
        return None
    ps = set((p[0], p[1]) for p in px)
    seen = set()
    best = None
    for k in ps:
        if k in seen:
            continue
        stack = [k]
        seen.add(k)
        comp = []
        while stack:
            a0, b0 = stack.pop()
            comp.append((a0, b0))
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    k2 = (a0 + dx, b0 + dy)
                    if k2 in ps and k2 not in seen:
                        seen.add(k2)
                        stack.append(k2)
        if best is None or len(comp) > len(best):
            best = comp
    x0 = min(p[0] for p in best); x1 = max(p[0] for p in best)
    y0 = min(p[1] for p in best); y1 = max(p[1] for p in best)
    print("%s：最亮 %d → 阈值 %d   主白核 %d px   包围盒 %dx%d" % (
        tag, lmax, cut, len(best), x1 - x0 + 1, y1 - y0 + 1))
    return {"n": len(best), "w": x1 - x0 + 1, "h": y1 - y0 + 1}


print("=== 火球飞行中（还在路上，没炸）===")
a = blob(BASE + "\\hit_C_飞行中.png", "  飞行")
print()
print("=== 刚刚命中、爆炸第 24 帧 ===")
b = blob(BASE + "\\hit_C_爆炸起始.png", "  起始")
print()
if a and b:
    print("=== 对比（1.00 = 完全一样大）===")
    print("  面积比 = %.2f" % (b["n"] / float(a["n"])))
    print("  宽比   = %.2f   (火 %d → 爆 %d)" % (b["w"] / float(a["w"]), a["w"], b["w"]))
    print("  高比   = %.2f   (火 %d → 爆 %d)" % (b["h"] / float(a["h"]), a["h"], b["h"]))
