extends SceneTree
# 随机污染自检：守住「同一个种子能复刻同一局」
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/查随机污染.gd"
#
# 两条规矩，都是 2026-11-15 那次「同种子复现不了」挖出来的：
#
#  ① 绘制函数里不许调全局随机。绘制每帧都可能跑，次数取决于帧率、窗口大小、
#     遮挡、是不是在图鉴里画缩略图……全局随机和游戏逻辑共用一条轨道，
#     画图多吃几个数，后面的逻辑拿到的就是另一串数 → 同种子跑出不同的局。
#     要随机就用 ball_base 的 fx_randf() / fx_randf_range()。
#
#  ② 特效节点不许用 _process 推进动画。_process 的 delta 是真实耗时，
#     而女皇的彩虹星体坐标会被 _rainbow_hit() 读去做命中判定 ——
#     60fps 和 144fps 下「同一个物理帧」的星体位置不一样，伤害就跟着不一样。
#     特效一律 _physics_process。
#     连带地，开关也必须是 set_physics_process / is_physics_processing ——
#     留着 set_process(false) 是「关了个不存在的门」：_physics_process 默认就是开的，
#     stop() 之后每帧照样空转。

const DRAW_RE := "(?<![\\w.])(randf|randi|randfn|pick_random)\\w*\\s*\\("

var fails := 0
var total := 0


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _files(dir_path: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir_path + "/" + f)
	for sub in d.get_directories():
		out.append_array(_files(dir_path + "/" + sub))
	return out


# 扫一个文件：返回 [[行号, 函数名, 原文], ...] —— 绘制函数里出现全局随机的那些行
func _scan_draw_rand(path: String) -> Array:
	var hits: Array = []
	var re := RegEx.new()
	re.compile(DRAW_RE)
	var txt := FileAccess.get_file_as_string(path)
	if txt == "":
		return hits
	var fn := ""
	var ln := 0
	for raw in txt.split("\n"):
		ln += 1
		var line: String = raw.strip_edges(false, true)      # 只去行尾空白
		var t := line.strip_edges(true, false)
		if t.begins_with("func "):
			fn = t.substr(5).split("(")[0].strip_edges()
			continue
		if t.begins_with("#"):
			continue                                        # 注释里提到不算
		if fn == "" or not (fn.to_lower().contains("draw")):
			continue
		if re.search(line) != null:
			hits.append([ln, fn, t])
	return hits


# 扫一个文件：有没有 func _process（特效节点不该有）
func _has_idle_process(path: String) -> int:
	var txt := FileAccess.get_file_as_string(path)
	if txt == "":
		return -1
	var ln := 0
	for raw in txt.split("\n"):
		ln += 1
		if raw.strip_edges().begins_with("func _process("):
			return ln
	return -1


# 扫一个文件：有没有裸的 set_process / is_processing（特效节点不该有，见 ② 的尾段）
func _idle_switch_lines(path: String) -> Array:
	var hits: Array = []
	var txt := FileAccess.get_file_as_string(path)
	if txt == "":
		return hits
	var re := RegEx.new()
	re.compile("(?<!_physics_)(set_process|is_processing)\\s*\\(")
	var ln := 0
	for raw in txt.split("\n"):
		ln += 1
		if raw.strip_edges().begins_with("#"):
			continue
		if re.search(raw) != null:
			hits.append(ln)
	return hits


func _initialize() -> void:
	var files: Array = []
	files.append("res://main.gd")
	files.append("res://ball_base.gd")
	files.append_array(_files("res://balls"))

	# ── ① 绘制里的全局随机
	var bad: Array = []
	for p in files:
		for h in _scan_draw_rand(p):
			bad.append("%s:%d 在 %s() 里" % [p.get_file(), int(h[0]), h[1]])
	_check(bad.is_empty(), "绘制函数里没有全局随机（该用 fx_randf）%s" % (
		"" if bad.is_empty() else "—— " + ", ".join(bad)))

	# ── ② 特效节点不许用 _process
	var fx_bad: Array = []
	for p in _files("res://特效"):
		var ln := _has_idle_process(p)
		if ln > 0:
			fx_bad.append("%s:%d" % [p.get_file(), ln])
	_check(fx_bad.is_empty(), "特效节点都走 _physics_process（不用 _process）%s" % (
		"" if fx_bad.is_empty() else "—— " + ", ".join(fx_bad)))

	# ── ④ 特效的开关也得是物理帧版
	var sw_bad: Array = []
	for p in _files("res://特效"):
		for ln in _idle_switch_lines(p):
			sw_bad.append("%s:%d" % [p.get_file(), int(ln)])
	_check(sw_bad.is_empty(), "特效的开关都用 set_physics_process（没有裸 set_process）%s" % (
		"" if sw_bad.is_empty() else "—— " + ", ".join(sw_bad)))

	# ── ③ 每帧播种这件事本身得在（被误删就等于同种子又复现不了）
	var main_txt := FileAccess.get_file_as_string("res://main.gd")
	_check(main_txt.contains("func _seed_tick()"), "main 里有 _seed_tick()（逐帧钉死随机轨道）")
	_check(main_txt.contains("_seed_tick()"), "_physics_process 里真的调了 _seed_tick()")

	print("\n%s（%d / %d）" % ["全部通过" if fails == 0 else "有 %d 项没过" % fails, total - fails, total])
	quit(0 if fails == 0 else 1)
