import io, os, re, sys

root = r"D:\我的项目\弹球对战"
files = []
for d in ["", "balls"]:
    p = os.path.join(root, d) if d else root
    for f in sorted(os.listdir(p)):
        if f.endswith(".gd"):
            files.append(os.path.join(p, f))

pat_rand = re.compile(r"\b(randf|randi|randf_range|randi_range|randomize)\s*\(")
pat_func = re.compile(r"^func\s+([A-Za-z0-9_]+)")

draw_calls = []
other = {}
for fp in files:
    cur = "<top>"
    for i, line in enumerate(io.open(fp, encoding="utf-8"), 1):
        m = pat_func.match(line)
        if m:
            cur = m.group(1)
        if pat_rand.search(line) and not line.strip().startswith("#"):
            key = os.path.basename(fp)
            tag = "DRAW" if ("draw" in cur or cur in ("_draw",)) else "logic"
            other.setdefault((key, cur, tag), []).append(i)
            if tag == "DRAW":
                draw_calls.append((key, cur, i, line.strip()))

print("=== 绘制函数里的随机调用（会污染全局随机流） ===")
if not draw_calls:
    print("（无）")
for k, f, ln, txt in draw_calls:
    print("  %-16s %-24s :%-5d %s" % (k, f, ln, txt[:90]))

print("\n=== 各文件随机调用分布（func -> 次数） ===")
for (k, f, tag), lines in sorted(other.items()):
    print("  %-16s %-26s [%s] %d 处 行 %s" % (k, f, tag, len(lines), lines[:8]))
