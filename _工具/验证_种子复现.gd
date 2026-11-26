extends SceneTree

# 种子复现性验证：同样的种子重开一局，逐帧状态是否完全一致。
#
#   godot --headless --path <项目> --script "res://_工具/验证_种子复现.gd"
#
# 五组对照：
#   A. seed=12345 正常跑
#   B. seed=12345 再跑一遍                 → 应和 A 逐帧一致（这才是「能复刻」）
#   C. seed=12345，但每帧多消耗 1 次 randf → 模拟「这一帧多绘制了一次」，
#      看结果会不会被带偏（全局随机是两条逻辑共享的同一口井）
#   D. seed=12345，开局前先乱耗 200 次 randf → start_battle 会重设种子，应与 A 一致
#   E. seed=99999                          → 应和 A 不同（说明种子真的在起作用）
#
# ⚠ 只写临时存档 user://_验证_种子_roster.json；跑完把新生成的回放文件删掉。

var main = null
var _replays_before := {}


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_验证_种子_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _snap_replays() -> void:
	var d := DirAccess.open("user://replays")
	if d == null:
		return
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if not d.current_is_dir():
			_replays_before[f] = true
		f = d.get_next()
	d.list_dir_end()


# 跑完删掉本次新写出来的回放，别污染用户的回放列表
func _clean_replays() -> void:
	var d := DirAccess.open("user://replays")
	if d == null:
		return
	var kill: Array = []
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if not d.current_is_dir() and not _replays_before.has(f):
			kill.append(f)
		f = d.get_next()
	d.list_dir_end()
	for ff in kill:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://replays/" + str(ff)))
	if kill.size() > 0:
		print("（清掉本次产生的回放 %d 个）" % kill.size())


func _make_balls() -> Array:
	var paths := [
		"res://balls/donghuang.gd",      # 有绘制随机（压制法阵的锯齿电弧）
		"res://balls/sword.gd",          # 大量 randf（落剑、挥剑残影）
		"res://balls/fire.gd",           # 火路 + 爆炸
		"res://balls/music.gd",          # 音波方向
		"res://balls/queen_of_light.gd", # 光矢随机锁敌 + 大招
	]
	var out: Array = []
	for p in paths:
		var b = load(p).new()
		b.world = main
		b.team = 0            # 全散人 = 5 方混战，随机分支最多
		b.on_spawn()
		out.append(b)
	return out


# 一帧的状态指纹：所有球的血量 / 位置 / 速度 / 生死 + 死亡计数
func _fingerprint() -> String:
	var s := PackedStringArray()
	s.append("%.6f" % float(main.game_time))
	s.append(str(main.death_count))
	for b in main.balls:
		s.append("%s|%.4f|%.6f,%.6f|%.6f,%.6f|%s" % [
			str(b.display_name), float(b.hp),
			b.pos.x, b.pos.y, b.vel.x, b.vel.y,
			"1" if b.alive else "0"])
	return ";".join(s)


func _run_once(seed_val: int, extra_rand: int, pre_rand: int) -> Dictionary:
	for _k in pre_rand:
		randf()
	main.balls = _make_balls()
	main.next_seed = seed_val
	main.start_battle()

	var sig: Array = []
	var guard := 0
	while str(main.state) == "battle" and guard < 7000:
		main._physics_process(1.0 / 60.0)
		for _k in extra_rand:
			randf()                       # 模拟「这一帧多绘制了一次」的随机消耗
		sig.append(_fingerprint())
		guard += 1
	return {
		"sig": sig,
		"frames": guard,
		"winner": str(main.winner_name),
		"time": float(main.game_time),
		"deaths": int(main.death_count),
	}


# 逐帧对比，返回第一处不同的帧号（-1 = 完全一致）
func _first_diff(a: Array, b: Array) -> int:
	var n: int = mini(a.size(), b.size())
	for i in n:
		if a[i] != b[i]:
			return i
	return -1 if a.size() == b.size() else n


func _run() -> void:
	await process_frame
	main._recalc_layout()
	_snap_replays()

	print("\n[1] A 组：seed = 12345")
	var A := _run_once(12345, 0, 0)
	print("    %d 帧 / %.2f 秒 / 胜方=%s / 死亡 %d" % [A["frames"], A["time"], A["winner"], A["deaths"]])

	print("\n[2] B 组：同种子再跑一遍")
	var B := _run_once(12345, 0, 0)
	print("    %d 帧 / %.2f 秒 / 胜方=%s / 死亡 %d" % [B["frames"], B["time"], B["winner"], B["deaths"]])
	var d_ab: int = _first_diff(A["sig"], B["sig"])
	if d_ab < 0:
		print("    ✅ 逐帧完全一致 —— 同种子同配置可以完美复刻")
	else:
		print("    ❌ 第 %d 帧开始不一样：%s" % [d_ab, str(A["sig"][d_ab])])
		print("                       对照：%s" % str(B["sig"][d_ab]))

	print("\n[3] C 组：同种子，但每帧多消耗 1 次 randf（= 多绘制/多一个飘字）")
	var C := _run_once(12345, 1, 0)
	print("    %d 帧 / %.2f 秒 / 胜方=%s / 死亡 %d" % [C["frames"], C["time"], C["winner"], C["deaths"]])
	var d_ac: int = _first_diff(A["sig"], C["sig"])
	if d_ac < 0:
		print("    ✅ 仍然一致 —— 全局随机流的时序不影响对局")
	else:
		print("    ⚠ 第 %d 帧开始分叉" % d_ac)

	print("\n[4] D 组：同种子，但开局前先乱耗 200 次随机")
	var D := _run_once(12345, 0, 200)
	var d_ad: int = _first_diff(A["sig"], D["sig"])
	print("    %s" % ("✅ 和 A 一致 —— start_battle 的重设种子把脏状态洗干净了"
		if d_ad < 0 else "❌ 第 %d 帧开始不一样" % d_ad))

	print("\n[5] E 组：换个种子 99999")
	var E := _run_once(99999, 0, 0)
	print("    %d 帧 / %.2f 秒 / 胜方=%s / 死亡 %d" % [E["frames"], E["time"], E["winner"], E["deaths"]])
	var d_ae: int = _first_diff(A["sig"], E["sig"])
	if d_ae == 0 or d_ae > 0:
		print("    ✅ 和 A 不同（第 %s 帧起），说明种子确实在决定对局" % ("0" if d_ae == 0 else str(d_ae)))
	else:
		print("    ⚠ 换种子结果居然一样，种子可能没生效")

	print("\n———— 结论 ————")
	print("同种子重跑：%s" % ("逐帧一致" if d_ab < 0 else "第 %d 帧起分叉" % d_ab))
	print("多消耗一次随机：%s" % ("不影响" if d_ac < 0 else "第 %d 帧起分叉" % d_ac))
	print("开局前乱耗随机：%s" % ("不影响（种子重设生效）" if d_ad < 0 else "会带偏"))

	_clean_replays()
	quit(0)
