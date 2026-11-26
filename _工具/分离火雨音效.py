"""从新录屏里分离出两段音效：
   ① 火雨呼啸（持续底噪，爆炸瞬态用压缩器压平）
   ② 命中爆炸（截一个干净的冲击瞬态）
用法：python _工具/分离火雨音效.py
"""
import wave

import numpy as np

SRC = r"_工具\_tmp\a2.wav"
OUT_FIRE = r"_工具\素材\火雨\fire_rain.wav"
OUT_HIT = r"_工具\素材\火雨\fire_hit.wav"
SR = 48000


def read_wav(p):
    w = wave.open(p)
    sr = w.getframerate()
    x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768.0
    w.close()
    if w.getnchannels() > 1:
        x = x.reshape(-1, w.getnchannels()).mean(1)
    return x, sr


def write_wav(p, x, sr=SR):
    d = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    w = wave.open(p, "w")
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(sr)
    w.writeframes(d.tobytes())
    w.close()


def biquad(x, b, a):
    y = np.zeros_like(x)
    x1 = x2 = y1 = y2 = 0.0
    for i in range(len(x)):
        xi = x[i]
        yi = b[0] * xi + b[1] * x1 + b[2] * x2 - a[1] * y1 - a[2] * y2
        x2, x1 = x1, xi
        y2, y1 = y1, yi
        y[i] = yi
    return y


def hp(x, fc, sr, q=0.707):
    w0 = 2 * np.pi * fc / sr
    al = np.sin(w0) / (2 * q)
    c = np.cos(w0)
    b = [(1 + c) / 2, -(1 + c), (1 + c) / 2]
    a = [1 + al, -2 * c, 1 - al]
    return biquad(x, [v / a[0] for v in b], [1.0, a[1] / a[0], a[2] / a[0]])


def lp(x, fc, sr, q=0.707):
    w0 = 2 * np.pi * fc / sr
    al = np.sin(w0) / (2 * q)
    c = np.cos(w0)
    b = [(1 - c) / 2, 1 - c, (1 - c) / 2]
    a = [1 + al, -2 * c, 1 - al]
    return biquad(x, [v / a[0] for v in b], [1.0, a[1] / a[0], a[2] / a[0]])


def envelope(x, sr, ms=12.0):
    """平滑包络（峰值跟随 + 慢释放）"""
    n = max(1, int(sr * ms / 1000.0))
    k = np.ones(n, np.float32) / float(n)
    rect = np.abs(x)
    return np.convolve(rect, k, mode="same")


def squash(x, sr, thresh_ratio=0.55, ratio=6.0, ms=12.0):
    """把超过阈值的瞬态压下去（只压不放大），保底噪不被抬起来"""
    env = envelope(x, sr, ms)
    peak = float(np.percentile(env, 92))
    thr = max(peak * thresh_ratio, 1e-5)
    gain = np.ones_like(env)
    over = env > thr
    # 强压缩：超出部分按 1/ratio 计算增益
    want = thr + (env[over] - thr) / ratio
    gain[over] = want / np.maximum(env[over], 1e-6)
    # 增益本身再平滑一下，避免抽气声
    n = max(1, int(sr * 0.004))
    k = np.ones(n, np.float32) / float(n)
    gain = np.convolve(gain, k, mode="same")
    gain = np.clip(gain, 0.0, 1.0)
    return x * gain


def agc(x, sr, ms=380.0, lo=0.62, hi=1.55):
    """轻度自动增益：把明显偏弱的段落抬起来、偏强的压下去。
       增益限制在 lo~hi 之间，不追求完全平（全平就没有火了）"""
    env = envelope(x, sr, ms)
    target = float(np.median(env))
    gain = np.clip(target / np.maximum(env, 1e-6), lo, hi)
    n = max(1, int(sr * 0.05))
    k = np.ones(n, np.float32) / float(n)
    gain = np.convolve(gain, k, mode="same")
    return x * gain


def fade_loop(x, sr, sec=0.28):
    """把尾巴交叉淡入到开头，循环点听不出接缝"""
    n = int(sec * sr)
    head = x[:n].copy()
    tail = x[-n:].copy()
    f = np.linspace(0.0, 1.0, n, dtype=np.float32)
    return np.concatenate([tail * (1 - f) + head * f, x[n:-n]])


def norm(x, target=0.72):
    p = float(np.abs(x).max())
    return x / max(p, 1e-6) * target


def xfade_join(a, b, sr, sec=0.6):
    """把 b 接到 a 后面，接缝处交叉淡化 —— 听不出拼接点"""
    n = int(sec * sr)
    n = min(n, len(a) // 3, len(b) // 3)
    if n <= 0:
        return np.concatenate([a, b])
    f = np.linspace(0.0, 1.0, n, dtype=np.float32)
    return np.concatenate([a[:-n], a[-n:] * (1 - f) + b[:n] * f, b[n:]])


def main():
    x, sr = read_wav(SRC)
    print("源 %.2fs %dHz 峰值 %.3f" % (len(x) / sr, sr, np.abs(x).max()))

    # ── ① 火雨：这一发大招持续 19 秒左右，音效必须跟原素材一样长、中间不能断
    #   做法：用【整段】19.39 秒，把里面的爆炸瞬态压平（爆炸单独做成命中音效），
    #   首尾再接成环 —— 播一遍就是完整的大招，循环点也听不出接缝
    fire = x.copy()
    fire = fire - fire.mean()
    # 强压缩削掉爆炸峰：只压不放大，底噪原样保留
    fire = squash(fire, sr, thresh_ratio=0.52, ratio=7.0, ms=20.0)
    fire = squash(fire, sr, thresh_ratio=0.78, ratio=3.0, ms=26.0)
    # 轻度 AGC：把偏弱的段落抬回来，别出现「突然变小声」
    fire = agc(fire, sr, ms=420.0, lo=0.70, hi=1.45)
    fire = hp(fire, 36.0, sr)
    fire = lp(fire, 12000.0, sr)
    # 首尾接环（交叉 0.8 秒）
    fire = xfade_join(fire, fire[:int(0.8 * sr)], sr, 0.8)
    fire = norm(fire, 0.72)
    write_wav(OUT_FIRE, fire)
    print("① 火雨 %.2fs 峰值 %.2f -> %s" % (len(fire) / sr, np.abs(fire).max(), OUT_FIRE))

    # ── ② 命中爆炸：2.48 秒那一下
    #   实测四个候选点的时间结构，只有这个是真的「一下爆发再衰减」
    #   （10.66 那段前后能量一直 0.3 平着，是连着好几颗一起炸，当单次命中太吵）
    h0 = int(2.43 * sr)
    hit = x[h0:int(2.43 * sr) + int(0.45 * sr)].copy()
    hit = hit - hit.mean()
    hit = hp(hit, 30.0, sr)
    hit = lp(hit, 14000.0, sr)
    # 起点 3ms 淡入（去掉咔哒），尾巴自然衰减 + 末端 60ms 淡出
    fi = int(0.003 * sr)
    hit[:fi] *= np.linspace(0.0, 1.0, fi, dtype=np.float32)
    fo = int(0.06 * sr)
    hit[-fo:] *= np.linspace(1.0, 0.0, fo, dtype=np.float32)
    hit = norm(hit, 0.92)
    write_wav(OUT_HIT, hit)
    print("② 爆炸 %.2fs 峰值 %.2f -> %s" % (len(hit) / sr, np.abs(hit).max(), OUT_HIT))


if __name__ == "__main__":
    main()
