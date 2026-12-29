extends SceneTree

# 数值方案（一个球多套强度，一键切）验收（2026-12-14 用户提）
#   godot --headless --path <项目> --script "res://_工具/仿真_方案.gd"
#
# ① 参数口径：_params_of 存名字/半径/配置血量，【不】存队伍
# ② 存方案 → presets 结构 + 落盘（roster.json 里有 presets 键）
# ③ 切方案 → 整组参数换过去（含球名、半径、血量、速度）
# ④ 切方案不动队伍
# ⑤ 同名 = 覆盖，不新增
# ⑥ 改名 → active 跟着改
# ⑦ 删除 → 条目少一条、active 清空
# ⑧ 上限 12 套
# ⑨ 重新读档 presets 还在
# ⑩ 存档里的 params 仍是老口径（跟 _params_of 一致，没被方案改坏）

var main = null
var ok := 0
var bad := 0
const PATH := "res://balls/sonic.gd"


func _ck(name: String, cond: bool, extra: String = "") -> void:
	if cond:
		ok += 1
		print("  ✅ %s %s" % [name, extra])
	else:
		bad += 1
		print("  ❌ %s %s" % [name, extra])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_方案_roster.json"     # ⚠ 必须在 add_child 之前
	# ⚠ 这份临时存档会留着上次跑出来的方案表，不删掉就测不出「第一次存」
	if FileAccess.file_exists(main.save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(main.save_path))
	root.add_child(main)
	_run.call_deferred()


func _items() -> Array:
	return main._preset_items(PATH)


func _names() -> Array:
	var out: Array = []
	for it in _items():
		out.append(str((it as Dictionary).get("name", "")))
	return out


func _run() -> void:
	await process_frame
	await process_frame

	var b = load(PATH).new()
	b.world = main
	b.alive = true
	b.display_name = "音速球"
	b.radius = 80.0
	b.max_hp = 500.0
	b.hp = 500.0
	b.dash_speed = 900.0
	b.team = 3
	main.balls = [b]

	# ═══ ① 参数口径 ═══
	print("── ① _params_of 口径 ──")
	var ps: Dictionary = main._params_of(b, false)
	_ck("有名字", ps.has("display_name") and str(ps["display_name"]) == "音速球",
		str(ps.get("display_name", "")))
	_ck("半径是配置值", is_equal_approx(float(ps.get("radius", 0.0)), 80.0),
		str(ps.get("radius", 0.0)))
	_ck("血量是 max_hp", is_equal_approx(float(ps.get("hp", 0.0)), 500.0),
		str(ps.get("hp", 0.0)))
	_ck("不含队伍", not ps.has("team"), "")
	_ck("含技能参数", ps.has("dash_speed"), str(ps.get("dash_speed", 0.0)))
	var ps_all: Dictionary = main._params_of(b)
	_ck("with_team=true 时带队伍", ps_all.has("team") and int(ps_all["team"]) == 3,
		str(ps_all.get("team", -1)))

	# ═══ ② 存两套 ═══
	print("── ② 存为方案 ──")
	main._preset_save(b, 0, PATH, "标准")
	_ck("存了一套", _names() == ["标准"], str(_names()))
	_ck("active = 标准", main._preset_active(PATH) == "标准", main._preset_active(PATH))

	b.display_name = "音速球·狂暴"
	b.radius = 110.0
	b.max_hp = 1200.0
	b.hp = 1200.0
	b.dash_speed = 1800.0
	main._preset_save(b, 0, PATH, "狂暴")
	_ck("第二套进去了", _names() == ["标准", "狂暴"], str(_names()))

	var raw := _saved()
	_ck("roster.json 里有 presets", typeof(raw.get("presets", null)) == TYPE_DICTIONARY, "")
	var saved_items = (raw.get("presets", {}) as Dictionary).get(PATH, {})
	_ck("落盘的那条有 items", typeof(saved_items) == TYPE_DICTIONARY,
		str(typeof(saved_items)))
	_ck("落盘参数里没有队伍",
		not str(JSON.stringify(saved_items)).contains("\"team\""), "")

	# ═══ ③ 切方案 ═══
	print("── ③ 一键切换 ──")
	b.display_name = "临时乱改"
	b.radius = 50.0
	b.max_hp = 200.0
	b.hp = 200.0
	b.dash_speed = 500.0
	main._preset_apply(b, 0, PATH, 0)
	_ck("切「标准」→ 名字回来", b.display_name == "音速球", b.display_name)
	_ck("切「标准」→ 半径 80", is_equal_approx(b.radius, 80.0), str(b.radius))
	_ck("切「标准」→ 血量 500", is_equal_approx(b.max_hp, 500.0), str(b.max_hp))
	_ck("切「标准」→ 速度 900", is_equal_approx(b.dash_speed, 900.0), str(b.dash_speed))

	main._preset_apply(b, 0, PATH, 1)
	_ck("切「狂暴」→ 名字带后缀", b.display_name == "音速球·狂暴", b.display_name)
	_ck("切「狂暴」→ 半径 110", is_equal_approx(b.radius, 110.0), str(b.radius))
	_ck("切「狂暴」→ 血量 1200", is_equal_approx(b.max_hp, 1200.0), str(b.max_hp))

	# ═══ ④ 队伍不许被方案改 ═══
	print("── ④ 切方案不动配队 ──")
	_ck("队伍仍是 3", int(b.team) == 3, str(b.team))

	# ═══ ⑤ 同名覆盖 ═══
	print("── ⑤ 同名 = 覆盖 ──")
	var n_before := _items().size()
	main._preset_save(b, 0, PATH, "狂暴")
	_ck("套数没变", _items().size() == n_before, "%d → %d" % [n_before, _items().size()])

	# ═══ ⑥ 改名 ═══
	print("── ⑥ 改名 ──")
	main._preset_rename(0, PATH, "狂暴", "爆发")
	_ck("名字改成爆发", _names() == ["标准", "爆发"], str(_names()))
	_ck("active 跟着改", main._preset_active(PATH) == "爆发", main._preset_active(PATH))

	# ═══ ⑦ 删除 ═══
	print("── ⑦ 删除 ──")
	main._preset_delete(0, PATH, "爆发")
	_ck("少了一套", _names() == ["标准"], str(_names()))
	_ck("active 清空", main._preset_active(PATH) == "", main._preset_active(PATH))

	# ═══ ⑧ 上限 ═══
	print("── ⑧ 上限 %d 套 ──" % main.PRESET_MAX)
	var full: Array = []
	for i in main.PRESET_MAX:
		full.append({"name": "P%d" % i, "params": {}})
	main.presets[PATH] = {"active": "", "items": full}
	main._preset_save(b, 0, PATH, "新来的")
	_ck("套数压在 %d" % main.PRESET_MAX, _items().size() == main.PRESET_MAX,
		str(_items().size()))
	_ck("新来的留在表里", _names().has("新来的"), str(_names()))

	# ═══ ⑨ 重新读档 ═══
	print("── ⑨ 读档后方案还在 ──")
	var before_names := _names()
	main.presets = {}
	main._try_load(main.save_path)
	_ck("读档后 presets 回来了", _names() == before_names,
		"%s vs %s" % [str(before_names), str(_names())])

	# ═══ ⑩ 存档参数口径没变 ═══
	print("── ⑩ 存档里 params 仍是老口径 ──")
	var raw2 := _saved()
	var arr2 = raw2.get("balls", [])
	var ball0: Dictionary = (arr2 as Array)[0] if (arr2 as Array).size() > 0 else {}
	var psaved: Dictionary = ball0.get("params", {})
	_ck("存档 params 里有队伍", psaved.has("team"), "")
	_ck("存档 params 键数 = _params_of", psaved.size() == main._params_of(main.balls[0]).size(),
		"%d vs %d" % [psaved.size(), main._params_of(main.balls[0]).size()])

	print("\n═══ 数值方案 %d/%d ═══" % [ok, ok + bad])
	quit(0 if bad == 0 else 1)


func _saved() -> Dictionary:
	var txt := FileAccess.get_file_as_string(main.save_path)
	var data = JSON.parse_string(txt)
	return data if typeof(data) == TYPE_DICTIONARY else {}
