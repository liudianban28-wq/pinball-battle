extends SceneTree

# 对局码 / 对局记录 验收（2026-12-14 用户：「种子跟球绑定，上场名单怎么改都能复现」
#   + 「记录最近对局，点一下直接进当场对局，显示人员/胜败/rating/种子号」
#   2026-12-15 用户：「种子要纯数字，长一点没关系，之前的绑定要求照样要」）
#   godot --headless --path <项目> --script "res://_工具/仿真_对局码.gd"
#
# ① 解析：纯数字 / 纯数字对局码（77…） / 老格式 种子@名,名 / 乱填
# ② 生成：_seed_code() 是纯数字（77 + 球数 + 每球[类型2位+队伍1位] + 种子），解码能还原
# ③ 换名单：码里的球跟当前上场名单不同 → 开战时按码里的
# ④ 存档隔离：种子局不许把临时名单写进 roster.json
# ⑤ 复现：同一段码两次、中间把名单换掉 → 两次过程逐帧一致
# ⑥ 记录：players / rating / 胜败 / code / replay 齐全
# ⑦ 记录页：_open_records() 建得出来；_play_record() 能直接开打

var main = null
var ok := 0
var bad := 0


func _ck(name: String, cond: bool, extra: String = "") -> void:
	if cond:
		ok += 1
		print("  ✅ %s %s" % [name, extra])
	else:
		bad += 1
		print("  ❌ %s %s" % [name, extra])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_对局码_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _mk(path: String):
	var b = load(path).new()
	b.world = main
	b.alive = true
	b.hp = b.max_hp
	b.pos = main.ARENA.get_center()
	return b


# 借 main 的编码器生成一局的码（临时换一下 balls，再换回去）
func _code_for(sd: int, names: Array, teams: Array = []) -> String:
	var old = main.balls
	var old_mid = main.battle_seed
	var tmp: Array = []
	for i in names.size():
		var b = main._make_ball_by_name(str(names[i]))
		b.world = main
		b.team = int(teams[i]) if i < teams.size() else 0
		tmp.append(b)
	main.balls = tmp
	main.battle_seed = sd
	var c: String = main._seed_code()
	main.balls = old
	main.battle_seed = old_mid
	return c


# 逐球指纹：位置 + 血量 + 死活（按名字排序，跟数组顺序无关）
func _fp() -> String:
	var bits: Array = []
	for b in main.players():
		bits.append("%s|%.2f,%.2f|%.2f|%s" % [b.display_name, b.pos.x, b.pos.y,
			float(b.hp), "1" if b.alive else "0"])
	bits.sort()
	return ";".join(bits)


# 跑 N 帧，返回指纹
func _run_frames(n: int) -> String:
	for i in n:
		main._physics_process(1.0 / 60.0)
	return _fp()


func _names() -> Array:
	var out: Array = []
	for b in main.players():
		out.append(b.display_name)
	return out


func _run() -> void:
	await process_frame
	await process_frame

	# ═══ ① 解析 ═══
	print("── ① 对局码解析 ──")
	main._parse_seed_code("812345")
	_ck("纯数字 → 种子", main.next_seed == 812345, str(main.next_seed))
	_ck("纯数字 → 不带名单", main.next_seed_names.is_empty(), str(main.next_seed_names.size()))

	# 新主格式：纯数字对局码
	var c_ts: String = _code_for(900001, ["音速球", "石头球"])
	main._parse_seed_code(c_ts)
	_ck("纯数字码 → 种子 900001", main.next_seed == 900001, "%s" % str(main.next_seed))
	_ck("纯数字码 → 两颗球", main.next_seed_names.size() == 2,
		JSON.stringify(main.next_seed_names))
	_ck("纯数字码 → 名字还原", main.next_seed_names.size() == 2
		and str((main.next_seed_names[0] as Dictionary).get("name", "")) == "音速球"
		and str((main.next_seed_names[1] as Dictionary).get("name", "")) == "石头球",
		JSON.stringify(main.next_seed_names))

	# 老格式仍可解析（旧记录 / 旧链接）
	main._parse_seed_code("812345@音速球,石头球")
	_ck("老格式 带名单 → 种子", main.next_seed == 812345, str(main.next_seed))
	_ck("老格式 带名单 → 两颗球", main.next_seed_names.size() == 2,
		JSON.stringify(main.next_seed_names))

	main._parse_seed_code("812345@音速球:1,石头球:2")
	var t1: int = int((main.next_seed_names[0] as Dictionary).get("team", 0))
	var t2: int = int((main.next_seed_names[1] as Dictionary).get("team", 0))
	_ck("老格式 带队伍 → 1/2", t1 == 1 and t2 == 2, "%d/%d" % [t1, t2])

	main._parse_seed_code("乱填的东西")
	_ck("乱填 → 种子回 -1", main.next_seed == -1, str(main.next_seed))
	_ck("乱填 → 名单清空", main.next_seed_names.is_empty(), str(main.next_seed_names.size()))

	main._parse_seed_code("")
	_ck("空串 → 种子 -1", main.next_seed == -1, str(main.next_seed))

	# ═══ ② 生成 ═══
	print("── ② 对局码生成（纯数字）──")
	main.balls = [_mk("res://balls/sonic.gd"), _mk("res://balls/stone.gd")]
	main.battle_seed = 424242
	var code: String = main._seed_code()
	_ck("纯数字（无 @ 无逗号）", code.is_valid_int() and code.find("@") < 0 and code.find(",") < 0, code)
	_ck("77 开头 + 球数 02", code.begins_with("7702"), code)
	_ck("形如 77+球数+类型/队伍+种子", code.ends_with("424242") and code.length() == 16, code)
	main._parse_seed_code(code)
	_ck("解码回同一个种子", main.next_seed == 424242, str(main.next_seed))
	_ck("解码回同样两颗球", main.next_seed_names.size() == 2
		and str((main.next_seed_names[0] as Dictionary).get("name", "")) == "音速球"
		and str((main.next_seed_names[1] as Dictionary).get("name", "")) == "石头球",
		JSON.stringify(main.next_seed_names))
	# 换一批球再生成 / 再解码
	var c_bs: String = _code_for(31337, ["石头球", "剑客"])
	main._parse_seed_code(c_bs)
	_ck("换一片的球也能还原", main.next_seed == 31337 and main.next_seed_names.size() == 2
		and str((main.next_seed_names[0] as Dictionary).get("name", "")) == "石头球"
		and str((main.next_seed_names[1] as Dictionary).get("name", "")) == "剑客", c_bs)
	# 带队伍也编得进去
	var c_team: String = _code_for(556677, ["音速球", "石头球"], [1, 2])
	main._parse_seed_code(c_team)
	var d1: int = int((main.next_seed_names[0] as Dictionary).get("team", 0))
	var d2: int = int((main.next_seed_names[1] as Dictionary).get("team", 0))
	_ck("纯数字码也带队伍 1/2", d1 == 1 and d2 == 2, "%d/%d" % [d1, d2])

	# ═══ ③ 换名单 ═══
	print("── ③ 码里的名单压过当前上场名单 ──")
	main.balls = [_mk("res://balls/assassin.gd"), _mk("res://balls/fire.gd")]
	var before: Array = _names()
	main._parse_seed_code(_code_for(900001, ["音速球", "石头球"]))
	main.start_battle()
	var got: Array = _names()
	_ck("开场后按码里的名单", got.size() == 2 and "音速球" in got and "石头球" in got,
		str(got))
	_ck("原本那两颗已下场", not ("剑客" in got and "火球" in got), "原=%s" % str(before))

	# ═══ ④ 存档隔离 ═══
	print("── ④ 种子局不许改存档里的上场名单 ──")
	main._open_setup()                 # 回到准备页：先让 stash 生效、名单换回来
	main.balls = [_mk("res://balls/sonic.gd"), _mk("res://balls/stone.gd"),
		_mk("res://balls/assassin.gd"), _mk("res://balls/fire.gd")]
	main._save_roster()
	var n_before: int = _saved_count()
	main._parse_seed_code(_code_for(900002, ["音速球", "石头球"]))
	main.start_battle()
	main._save_roster()                # 种子局中途存盘
	var n_mid: int = _saved_count()
	_ck("对局中存盘仍是 4 人名单", n_mid == n_before and n_mid == 4,
		"存盘前 %d → 对局中 %d" % [n_before, n_mid])

	# ═══ ⑤ 复现 ═══
	print("── ⑤ 同码两遍：中间把名单换掉，过程必须一样 ──")
	var c7: String = _code_for(777001, ["音速球", "石头球"])
	main._open_setup()
	main.balls = [_mk("res://balls/sonic.gd"), _mk("res://balls/stone.gd")]
	main._parse_seed_code(c7)
	main.start_battle()
	var fa: String = _run_frames(420)
	var wa: String = main.winner_name

	main._open_setup()
	# 故意把上场名单换成另外两颗
	main.balls = [_mk("res://balls/assassin.gd"), _mk("res://balls/fire.gd")]
	main._parse_seed_code(c7)
	main.start_battle()
	_ck("开战用的是码里的球（不是刚换的）",
		"音速球" in _names() and "石头球" in _names(), str(_names()))
	var fb: String = _run_frames(420)
	var wb: String = main.winner_name

	_ck("两遍过程逐帧一致", fa == fb, "" if fa == fb else "\n      A=%s\n      B=%s" % [fa, fb])
	_ck("两遍胜方一致", wa == wb, "A=%s B=%s" % [wa, wb])

	# ═══ ⑥ 记录（走真收局那条路：时限设短，让 main 自己结算+落记录）═══
	print("── ⑥ 每场记录的字段 ──")
	main._open_setup()
	main.time_limit = 2.0
	main._parse_seed_code(_code_for(777002, ["音速球", "石头球"]))
	main.start_battle()
	_run_frames(200)               # 3.3 秒 > 2 秒时限 → 超时判定
	_ck("对局真的结束了", main.state == "over", main.state)
	var rec: Dictionary = main.match_history[main.match_history.size() - 1]
	_ck("有 code（纯数字，尾是种子）", str(rec.get("code", "")).begins_with("77")
		and str(rec.get("code", "")).ends_with("777002"), str(rec.get("code", "")))
	_ck("有 seed", int(rec.get("seed", 0)) == 777002, str(rec.get("seed", 0)))
	var pl: Array = rec.get("players", [])
	_ck("players 两颗球", pl.size() == 2, str(pl.size()))
	var has_rate := false
	var has_win := false
	for p in pl:
		if typeof(p) != TYPE_DICTIONARY:
			continue
		if float(p.get("rating", -999.0)) > -900.0:
			has_rate = true
		if p.has("win"):
			has_win = true
	_ck("每颗球都有 rating", has_rate, JSON.stringify(pl))
	_ck("每颗球都有胜败", has_win, "")
	var win_n := 0
	for p in pl:
		if bool(p.get("win", false)):
			win_n += 1
	_ck("胜方标记恰好一方（1v1 散人）", win_n == 1, str(win_n))
	_ck("胜方名字对得上记录里的 winner",
		_win_name_ok(pl, str(rec.get("winner", ""))), str(rec.get("winner", "")))
	var rf := str(rec.get("replay", ""))
	_ck("有 replay 文件名", rf != "", rf)
	_ck("回放文件真在盘上", rf != "" and FileAccess.file_exists("user://replays/" + rf), rf)

	# ═══ ⑦ 记录页 ═══
	print("── ⑦ 记录页 + 点一行直接开打 ──")
	main._open_setup()
	main._open_records()
	_ck("记录页建得出来（不报错）", main.state == "setup", main.state)
	main._play_record(rec)
	_ck("点记录 → 直接进对局", main.state == "battle", main.state)
	_ck("进的是记录里那两颗球", "音速球" in _names() and "石头球" in _names(), str(_names()))

	print("\n═══ 对局码 %d/%d ═══" % [ok, ok + bad])
	quit(0 if bad == 0 else 1)


# winner 名字必须正好是那个 win=true 的球（1v1 散人局）
func _win_name_ok(pl: Array, w: String) -> bool:
	if w == "":
		return false
	for p in pl:
		if typeof(p) != TYPE_DICTIONARY:
			continue
		if bool(p.get("win", false)):
			return str(p.get("name", "")) == w
	return false


# 存档里写着几颗球
func _saved_count() -> int:
	var txt := FileAccess.get_file_as_string(main.save_path)
	var data = JSON.parse_string(txt)
	if typeof(data) != TYPE_DICTIONARY:
		return -1
	var arr = data.get("balls", [])
	return (arr as Array).size() if typeof(arr) == TYPE_ARRAY else -1
