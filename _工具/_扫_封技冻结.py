# 扫一遍各球 update()：封技 return 的位置 vs 冷却递减的位置
# 目的：确认「沉默期间 cd 是否还在偷偷往下读」
import re, os, glob

ROOT = r"D:\我的项目\弹球对战"

DECAY = re.compile(r"([A-Za-z_][A-Za-z0-9_\.]*)\s*=\s*maxf\(\s*\1\s*-\s*dt|([A-Za-z_][A-Za-z0-9_]*)\s*-\=\s*dt")

for path in sorted(glob.glob(os.path.join(ROOT, "balls", "*.gd"))):
    src = open(path, encoding="utf-8").read()
    lines = src.splitlines()
    # 找所有 func update( 的区间
    funcs = []
    for i, ln in enumerate(lines):
        m = re.match(r"func\s+(\w+)\(", ln)
        if m:
            funcs.append((i, m.group(1)))
    funcs.append((len(lines), "__end__"))
    for k in range(len(funcs) - 1):
        start, name = funcs[k]
        end = funcs[k + 1][0]
        if name != "update":
            continue
        block = lines[start:end]
        block_line = None
        for j, ln in enumerate(block):
            if "skill_blocked()" in ln and "func" not in ln:
                block_line = j
                break
        decays = []
        for j, ln in enumerate(block):
            if DECAY.search(ln) and "rate_mult" not in ln.split("=")[0]:
                decays.append((j, ln.strip()))
        # 只看 return 之前的递减（那才是"沉默期间还在读"）
        early = [(j, t) for j, t in decays if block_line is not None and j < block_line]
        if block_line is None:
            if decays:
                print(f"[无封技判断] {os.path.basename(path)}  递减 {len(decays)} 处")
        elif early:
            print(f"[封技前有递减] {os.path.basename(path)}  skill_blocked 在第 {block_line} 行")
            for j, t in early:
                print(f"    +{j}: {t}")
