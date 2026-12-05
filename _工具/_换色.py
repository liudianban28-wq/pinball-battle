import io, os, sys

ROOT = r"D:\我的项目\弹球对战"
FILES = ["main.gd", "codex.gd", "rogue.gd"]

# 旧 hex -> 新令牌值（视觉规范 §4）
MAP = {
    "#0c0f11": "#0b1014",   # 背景
    "#161b1e": "#172028",   # 面板 / 卡片
    "#1c2225": "#1e2831",   # 面板2
    "#20262a": "#1e2831",   # hover
    "#222a2e": "#1e2831",   # 输入框 focus
    "#2c3538": "#243038",   # 分割线 / pressed
    "#f3f6f1": "#f4f8f7",   # 主文字
    "#c9d0cf": "#c2cdd0",   # 次文字
    "#8e999b": "#8b99a0",   # 标签
    "#7b8689": "#8b99a0",   # 说明
    "#6b6b76": "#5a666d",   # 暗文字
    "#b9b9c4": "#c2cdd0",   # 球名
    "#e6ff5c": "#f2ffc4",   # 荧光 hover
    "#b8cc3a": "#93a52f",   # 荧光 pressed
}

total = 0
for name in FILES:
    p = os.path.join(ROOT, name)
    if not os.path.exists(p):
        print("MISS", p)
        continue
    with io.open(p, "r", encoding="utf-8") as f:
        s = f.read()
    n = 0
    for a, b in MAP.items():
        c = s.count(a)
        if c:
            s = s.replace(a, b)
            n += c
    if n:
        with io.open(p, "w", encoding="utf-8", newline="\n") as f:
            f.write(s)
    print("%-10s %4d 处" % (name, n))
    total += n
print("合计", total)
