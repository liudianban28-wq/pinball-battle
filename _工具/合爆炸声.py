"""合一个爆炸声当占位（用户还没给素材）

手炮爆炸 0.6 秒：
  · 起音：一小段高通白噪（"啪"）
  · 主体：低频正弦从 130Hz 扫到 42Hz，指数衰减（"轰"）
  · 尾巴：低通噪声慢慢散掉（"呼"）
48kHz 单声道 16bit，归一化到 0.88。
"""
import wave
import numpy as np

OUT = "audio/sfx/johnny_boom.wav"
SR = 48000
DUR = 0.60
rng = np.random.default_rng(7)
n = int(SR * DUR)
t = np.arange(n) / SR

# ① 起音：高通白噪（差分就是最简单的高通），25ms 内掉完
crack = rng.normal(0.0, 1.0, n)
crack = np.diff(crack, prepend=0.0)
crack *= np.exp(-t / 0.012)

# ② 主体：低频扫频
f = 130.0 * np.exp(-t / 0.09) + 42.0
phase = 2.0 * np.pi * np.cumsum(f) / SR
boom = np.sin(phase) * np.exp(-t / 0.16)
boom += 0.45 * np.sin(phase * 0.5) * np.exp(-t / 0.22)

# ③ 尾巴：低通噪声（一阶 IIR），电平衰减
noise = rng.normal(0.0, 1.0, n)
lp = np.zeros(n)
a = 0.045                       # 越小越闷
prev = 0.0
for i in range(n):
    prev = prev + a * (noise[i] - prev)
    lp[i] = prev
lp *= np.exp(-t / 0.13)

mix = 0.55 * crack + 0.95 * boom + 2.6 * lp

# 软限幅：把尖顶压圆一点，别爆
mix = np.tanh(mix * 1.25) / 1.25

# 首尾防爆音
fi = int(0.002 * SR)
mix[:fi] *= np.linspace(0.0, 1.0, fi)
fo = int(0.05 * SR)
mix[-fo:] *= np.linspace(1.0, 0.0, fo)

mix *= 0.88 / max(abs(mix).max(), 1e-6)
pcm = np.clip(mix * 32767.0, -32768, 32767).astype(np.int16)
w = wave.open(OUT, "wb")
w.setnchannels(1)
w.setsampwidth(2)
w.setframerate(SR)
w.writeframes(pcm.tobytes())
w.close()
print("写出 %s：%.2fs %d 字节" % (OUT, n / SR, n * 2))
