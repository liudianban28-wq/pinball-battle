# 按作者当前存档生成 默认数值.gd（别人首次启动就套这一套）
#
# ⚠⚠ 每次发版前必须跑一次。用户 2026-12-03 立规：
#     不管更新成什么样，别人下载打开后用到的数值必须是作者调过的那一套。
#   · 数据源：%APPDATA%\Godot\app_userdata\弹球对战\roster.json（作者最新存档）
#   · 产物：项目根目录 默认数值.gd（main.gd 里 const AUTHOR_DEFAULTS 会 preload 它）
#   · 跑完必须验证：godot --headless --script res://_工具/诊断_作者默认值.gd
#     报告应为「一致 24 个 / 不一致 0 个」
import io, json, os, time

APP = os.path.expandvars(r"%APPDATA%/Godot/app_userdata/弹球对战/roster.json")
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(os.path.dirname(HERE), "默认数值.gd")

d = json.load(io.open(APP, encoding="utf-8"))
tpl = d.get("templates", {})
ar = d.get("arena", {}) or {}
stamp = time.strftime("%Y-%m-%d %H:%M", time.localtime(os.path.getmtime(APP)))

def val(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, float):
        return repr(v)
    if isinstance(v, int):
        return str(v)
    if isinstance(v, str):
        return '"' + v.replace("\\", "\\\\").replace('"', '\\"') + '"'
    if v is None:
        return "null"
    raise TypeError("不支持的参数类型 %r" % (v,))

L = []
L.append("extends RefCounted")
L.append("")
L.append("# ⚠ 本文件由作者存档 roster.json 自动生成，不要手改。")
L.append("#   生成器：_工具/生成默认数值.py（每次发版前跑一次）")
L.append("#")
L.append("#   用途：首次运行时（用户目录还没有 roster.json）把作者调好的这一套")
L.append("#   灌进默认阵容，让别人开箱就是作者的手感，而不是代码里写死的初始值。")
L.append("#   数据源：作者 %s 的存档快照（%d 套模板全量）。" % (stamp, len(tpl)))
L.append("")
L.append("const TIME_LIMIT := %s" % val(float(d.get("time_limit", 0.0))))
L.append("const ARENA_SIDE := %s" % val(float(ar.get("side", 820.0))))
L.append("const ARENA_CUSTOM := %s" % ("true" if ar.get("custom") else "false"))
L.append("")
L.append("const TEMPLATES := {")
for path in sorted(tpl.keys()):
    ps = tpl[path]
    L.append('\t"%s": {' % path)
    for k in sorted(ps.keys()):
        L.append('\t\t"%s": %s,' % (k, val(ps[k])))
    L.append("\t},")
L.append("}")
L.append("")

txt = "\n".join(L)
io.open(OUT, "w", encoding="utf-8", newline="\n").write(txt)
print("✅ 已生成", OUT)
print("   模板 %d 套 | %d 字节 | 数据源时间 %s" % (len(tpl), len(txt.encode()), stamp))
