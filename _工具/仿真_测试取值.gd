extends SceneTree

# 「测试取值」守门自检。
#
# 玩家 2026-11-13 亲自下的规矩：**测试用的数值，一律直接调用他调好的数值。**
# 这条自检就是防我自己再犯，两件事：
#   ① 证明 _工具/测试取值.gd 真的读到了玩家存档，且取出来的数和存档里逐个一致；
#   ② 源码级兜底：以后新写的「量数字 / 拍真实外观」脚本，只要直接 scr.new() 造球
#      却没接测试取值，这里就红。
#
# 用法：
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_测试取值.gd"
#
# ⚠ 只读 user://roster.json，一个字都不写。

const T := preload("res://_工具/测试取值.gd")
const SAVE := "user://roster.json"
const SCAN_DIRS := ["res://_工具/_tmp/"]
# 这两类脚本必须走玩家参数：量出来/拍出来的东西要能代表玩家实际在打的那一场
const SCAN_PREFIX := ["基准_", "拍"]

var fails := 0
var total := 0
var main = null


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	# ⚠ 必须在 add_child 之前。这个自检要调 main._apply_saved 对账，main 退出会存档。
	main.save_path = "user://_仿真_测试取值_roster.json"
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("\n════════ 测试取值 ════════")

	# ═══════ ① 真的读到了玩家存档 ═══════
	var info := T.info()
	print("  %s" % info)
	_check(info.begins_with("玩家存档"), "读到玩家存档（%s）" % info)

	var raw = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	_check(typeof(raw) == TYPE_DICTIONARY, "存档能被解析")
	if typeof(raw) != TYPE_DICTIONARY:
		_finish()
		return
	var tpl: Dictionary = raw.get("templates", {})
	_check(tpl.size() > 0, "存档里有 %d 种球的模板" % tpl.size())

	# ═══════ ② 每种球取出来的数，跟存档逐个对得上 ═══════
	var bad: Array = []
	var n := 0
	for path in tpl.keys():
		var ps: Dictionary = tpl[path]
		var got := T.params_of(str(path))
		if got.is_empty():
			bad.append("%s 取不到" % str(path).get_file())
			continue
		n += 1
		# 逐个键比，存档里有的都必须原样取出来（不做取整、不做步长吸附）
		for k in ps.keys():
			if not got.has(k):
				bad.append("%s.%s 丢了" % [str(path).get_file(), k])
			elif str(got[k]) != str(ps[k]):
				bad.append("%s.%s 存档 %s → 取到 %s" % [str(path).get_file(), k, ps[k], got[k]])
	_check(bad.is_empty(), "%d 种球的参数与存档逐字段一致%s" % [
		n, "" if bad.is_empty() else "（%s）" % ", ".join(bad.slice(0, 5))])

	# ═══════ ③ spawn() 造出来的球，真的是玩家那套 ═══════
	# 抽三颗不同血量的球，比较 max_hp 与 radius
	var probe := ["res://balls/talulah.gd", "res://balls/fire.gd", "res://balls/stone.gd"]
	for p in probe:
		if not tpl.has(p):
			continue
		var ps2: Dictionary = tpl[p]
		var b = T.spawn(p)
		var ok := true
		if ps2.has("hp"):
			ok = ok and absf(b.max_hp - float(ps2["hp"])) < 0.001
		if ps2.has("radius"):
			ok = ok and absf(b.radius - float(ps2["radius"])) < 0.001
		_check(ok, "%s 造出来 hp=%.0f radius=%.0f（存档 hp=%s radius=%s）" % [
			str(p).get_file(), b.max_hp, b.radius, ps2.get("hp", "-"), ps2.get("radius", "-")])

	# ═══════ ④ 测试取值.spawn 与游戏读档走的是同一段代码 ═══════
	# main._apply_saved 现在委托 ball_base.apply_saved_params()，两边结果必须一致，
	# 否则「测试量的是玩家配置」这句话就不成立了。
	var path0 := "res://balls/fire.gd"
	if tpl.has(path0):
		var ps3: Dictionary = tpl[path0]
		var a = T.spawn(path0)                 # 走 ball_base.apply_saved_params
		var b2 = load(path0).new()             # 走 main._apply_saved（委托后同一段）
		b2.world = main
		main._apply_saved(b2, ps3)
		var same := absf(a.radius - b2.radius) < 0.001 and absf(a.max_hp - b2.max_hp) < 0.001
		for k in ps3.keys():
			if typeof(a.get(k)) == TYPE_FLOAT or typeof(a.get(k)) == TYPE_INT:
				if absf(float(a.get(k)) - float(b2.get(k))) > 0.001:
					same = false
		_check(same, "两条灌参数的路结果一致（测试取值.spawn ≡ main._apply_saved）")

	# ═══════ ⑤ 存档里没有的球：回空，不能瞎编 ═══════
	_check(T.params_of("res://balls/__不存在__.gd").is_empty(), "不存在的球返回空字典，不瞎编")
	_check(not T.has_user_params("res://balls/__不存在__.gd"), "has_user_params 对未知球为 false")

	# ═══════ ⑥ 源码兜底：量数字 / 拍照的脚本不许自己造默认球 ═══════
	var dir := DirAccess.open(SCAN_DIRS[0])
	var offenders: Array = []
	var scanned := 0
	if dir != null:
		for fn in dir.get_files():
			if not fn.ends_with(".gd"):
				continue
			var hit := false
			for pre in SCAN_PREFIX:
				if fn.begins_with(pre):
					hit = true
					break
			if not hit:
				continue
			scanned += 1
			var src := FileAccess.get_file_as_string(SCAN_DIRS[0] + fn)
			# 只要出现「res://balls/xxx.gd").new()」就是自己造了默认球
			var direct := src.find("balls/") >= 0 and src.find(".gd\").new()") >= 0
			var uses_t := src.find("测试取值") >= 0 or src.find("const T :=") >= 0
			if direct and not uses_t:
				offenders.append(fn)
	_check(offenders.is_empty(), "%d 个测量/出图脚本都没用默认球造球%s" % [
		scanned, "" if offenders.is_empty() else "（违规：%s）" % ", ".join(offenders)])

	_finish()


func _finish() -> void:
	print("──────────────────────────")
	if fails == 0:
		print("  全部 %d 项通过\n" % total)
	else:
		print("  %d / %d 项失败\n" % [fails, total])
	quit(1 if fails > 0 else 0)
