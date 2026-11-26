# 把「火球裁剪区」和「爆炸起始帧」放大导成 PNG，用眼睛看
#   目的：核实火球到底是一颗还是一撮，以及爆炸核心长什么样
# 用法：python _工具/导出放大图.py
import subprocess
import struct
import zlib

FFMPEG = r"C:\Users\liudianban\AppData\Roaming\bilibili\ffmpeg\ffmpeg.exe"
PNG = r"D:\我的项目\弹球对战\特效\sheets\arcane\002_arcane-missiles_fire.png"
OUT = r"D:\我的项目\弹球对战\_工具\放大图"

W, H = 1440, 1044
FW, FH = 240, 116
COLS = 6

DATA = subprocess.run(
    [FFMPEG, "-v", "error", "-i", PNG, "-f", "rawvideo", "-pix_fmt", "rgba", "-"],
    capture_output=True).stdout


def px(x, y):
    i = (y * W + x) * 4
    return DATA[i], DATA[i + 1], DATA[i + 2], DATA[i + 3]


def write_png(path, w, h, get):
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            raw += bytes(get(x, y))
    def chunk(tag, data):
        c = tag + data
        return struct.pack(">I", len(data)) + c + struct.pack(">I", zlib.crc32(c) & 0xffffffff)
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def crop_scaled(sx, sy, sw, sh, k, path, checker=True):
    ow, oh = sw * k, sh * k

    def get(x, y):
        ax, ay = sx + x // k, sy + y // k
        if ax >= sx + sw or ay >= sy + sh:
            return (0, 0, 0, 0)
        r, g, b, a = px(ax, ay)
        if checker and a < 255:
            # 棋盘底，方便看清透明区域
            c = 40 if ((x // 8) + (y // 8)) % 2 == 0 else 70
            r = (r * a + c * (255 - a)) // 255
            g = (g * a + c * (255 - a)) // 255
            b = (b * a + c * (255 - a)) // 255
            return (r, g, b, 255)
        return (r, g, b, a)

    write_png(path, ow, oh, get)
    print("写出", path, ow, "x", oh)


# 1) 火球裁剪区（放大 6 倍）
crop_scaled(1236, 362, 44, 40, 6, OUT + "_火球裁剪x6.png")
# 1b) 新裁剪区候选：去掉左下角那几颗孤立碎屑，只留主体光晕 + 亮核
crop_scaled(1251, 366, 25, 27, 9, OUT + "_火球裁剪新x9.png")
# 2) 火球裁剪区所在的整帧（放大 2 倍），看它在簇里的位置
crop_scaled(1200, 348, 240, 116, 2, OUT + "_第23帧x2.png")
# 3) 爆炸起始帧（放大 2 倍）
crop_scaled(0, 464, 240, 116, 2, OUT + "_爆炸帧24x2.png")
