extends SceneTree
# 飘字字号自检：确认所有飘字（掉血 / 三个球的回血）都只从 main.FLOAT_SIZES 里取字号。
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_飘字.gd"
#
# 为什么要这条：
#   2026-11-13 混战掉帧的真凶是【动态字体的字号种类太多】—— 微软雅黑这类 SystemFont
#   是现场光栅化字形的，每多一种字号，字体图集就要多一份字形，撑大之后整张重传，
#   表现出来就是一帧忽然多花十几毫秒（实测：同一场面飘字字号 21 种 → 12.3ms/帧，
#   收敛成 1 种 → 2.7ms/帧，而 GPU 始终只有 0.2ms）。
#   当时把 main 的掉血飘字、芭尼/东皇/塔露拉的回血飘字全收进了 FLOAT_SIZES。
#   以后谁再在球脚本里写 int(randf_range(30, 46)) 这种，这条会红。
const MAIN := preload("res://main.tscn")
const BANI := preload("res://balls/bani.gd")
const DONGHUANG := preload("res://balls/donghuang.gd")
const TALULAH := preload("res://balls/talulah.gd")

var _ok := 0
var _bad := 0
var _main = null


func _initialize() -> void:
	_run.call_deferred()


func _chk(name: String, cond: bool, extra: String = "") -> void:
	if cond:
		_ok += 1
		print("  ✓ %s" % name)
	else:
		_bad += 1
		print("  ✗ %s   %s" % [name, extra])


func _in_set(sz: int) -> bool:
	for v in _main.FLOAT_SIZES:
		if int(v) == sz:
			return true
	return false


func _run() -> void:
	_main = MAIN.instantiate()
	# ⚠⚠ 绝对不能省这一行。main 一进场景就会在退出时把「场上的球」写回存档，
	#   这个自检把 _main.balls 换成一颗测试球，不指定 save_path 就等于
	#   用一颗默认参数的球覆盖掉玩家的整份名单（2026-11-13 真出过，
	#   塔露拉的那一条被冲成了脚本默认值）。
	_main.save_path = "user://_仿真_飘字_roster.json"
	root.add_child(_main)
	await process_frame

	print("\n════ 飘字字号 ════")

	# 档位本身：少而稳，别又膨胀回几十种
	var n: int = _main.FLOAT_SIZES.size()
	_chk("档位数 %d ∈ [3, 8]" % n, n >= 3 and n <= 8)
	var mono := true
	for i in range(1, n):
		if int(_main.FLOAT_SIZES[i]) <= int(_main.FLOAT_SIZES[i - 1]):
			mono = false
	_chk("档位严格递增", mono)
	_chk("最小档 ≥ 24（再小就看不清）", int(_main.FLOAT_SIZES[0]) >= 24)
	_chk("最大档 ≤ 56（再大字会糊成一坨）", int(_main.FLOAT_SIZES[n - 1]) <= 56)

	# float_size() 只会吐出档位里的值
	var all_in := true
	var out := {}
	for i in 400:
		var s: int = _main.float_size()
		out[s] = true
		if not _in_set(s):
			all_in = false
	_chk("float_size() 400 次全在档位内", all_in, str(out.keys()))
	_chk("float_size() 覆盖到全部 %d 档（不是永远一个值）" % n, out.size() == n, str(out.keys()))

	# 回血档位要比掉血档位靠前（小一点），别把回血字画得比掉血还大
	var lo_ok := true
	for i in 200:
		var s: int = _main.float_size(0, 2)
		if s > int(_main.FLOAT_SIZES[2]):
			lo_ok = false
	_chk("float_size(0, 2) 不出前三档", lo_ok)

	# 掉血飘字：真的走 float_size()
	_main.floats.clear()
	var dummy = BANI.new()
	dummy.team = 1
	dummy.on_spawn()
	dummy.world = _main
	_main.balls = [dummy]
	dummy.hp = 100.0
	_main.damage(dummy, 12.0, null)
	_chk("掉血飘字产生了 1 条", _main.floats.size() == 1, str(_main.floats.size()))
	if _main.floats.size() > 0:
		var f: Dictionary = _main.floats[0]
		_chk("掉血飘字字号在档位内（%d）" % int(f.get("size", -1)), _in_set(int(f.get("size", -1))))

	# 三个球的回血飘字：能跑通、字号在档位内
	for spec in [["芭尼", BANI, 0, 2], ["东皇", DONGHUANG, 0, 2], ["塔露拉", TALULAH, 1, 3]]:
		var nm: String = spec[0]
		var scr = spec[1]
		var b = scr.new()
		b.team = 1
		b.on_spawn()
		b.world = _main
		_main.balls = [b]
		_main.floats.clear()
		b.hp = 30.0
		var called := false
		if nm == "芭尼":
			b._float_heal(b, 7.0)
			called = true
		elif nm == "东皇":
			b._float_heal(7.0)
			called = true
		else:
			b._gain_back(7.0)
			called = true
		_chk("%s 回血飘字产生了 1 条" % nm, called and _main.floats.size() == 1,
			str(_main.floats.size()))
		if _main.floats.size() > 0:
			var sz: int = int(_main.floats[0].get("size", -1))
			_chk("%s 回血字号 %d 在档位内" % [nm, sz], _in_set(sz))

	# 源码层面再兜一道：球脚本里不许再出现 randf_range 造字号
	var files := ["res://balls/bani.gd", "res://balls/donghuang.gd", "res://balls/talulah.gd",
		"res://balls/fire.gd", "res://main.gd"]
	for p in files:
		var src: String = FileAccess.get_file_as_string(p)
		var lines: PackedStringArray = src.split("\n")
		var hit := ""
		for ln in lines:
			if not ("\"size\"" in ln):
				continue
			if "randf_range" in ln or "randi_range" in ln:
				if "FLOAT_SIZES" in ln or "float_size" in ln:
					continue
				hit = ln.strip_edges()
		_chk("%s 没有自己造飘字字号" % p.get_file(), hit == "", hit)

	print("\n—— 共 %d 条，失败 %d 条 ——" % [_ok + _bad, _bad])
	if _bad == 0:
		print("全部通过")
	quit(1 if _bad > 0 else 0)
