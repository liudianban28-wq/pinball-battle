extends SceneTree

# ═══════════════════════════════════════════════════════════════
#  肉鸽第二步：可控移动 + 从关卡开战 + 数据隔离
#     "...godot.exe" --headless --path "D:\我的项目\弹球对战" \
#         --script "res://_工具/仿真_肉鸽战斗.gd"
#
#  ⚠ 全程用【沙盘存档】：把 user://roster.json 复制成
#    user://_仿真_肉鸽战斗_roster.json，main.save_path 指向沙盘。
#    真名单一个字节都不碰。
# ═══════════════════════════════════════════════════════════════

const RD := preload("res://rogue_data.gd")
const AD := preload("res://默认数值.gd")

const SANDBOX := "user://_仿真_肉鸽战斗_roster.json"

var main = null
var ok_n := 0
var bad_n := 0


func _ok(cond: bool, msg: String) -> void:
	if cond:
		ok_n += 1
		print("  ✅ ", msg)
	else:
		bad_n += 1
		print("  ❌ ", msg)


func _md5(p: String) -> String:
	if not FileAccess.file_exists(p):
		return "(没有文件)"
	return FileAccess.get_md5(p)


func _prepare_sandbox() -> void:
	var dst := ProjectSettings.globalize_path(SANDBOX)
	if FileAccess.file_exists(SANDBOX):
		DirAccess.remove_absolute(dst)
	var src := ProjectSettings.globalize_path("user://roster.json")
	if FileAccess.file_exists("user://roster.json"):
		DirAccess.copy_absolute(src, dst)


func _initialize() -> void:
	_prepare_sandbox()
	main = load("res://main.tscn").instantiate()
	main.save_path = SANDBOX          # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	await process_frame

	# ── 先把沙盘里铺一份名单出来，否则后面 MD5 比的是「两个都没有」
	main.balls = main.build_match()
	main._save_roster()
	var md5_before := _md5(SANDBOX)
	print("── ① 造一关 ──")
	main._open_rogue()
	await process_frame
	var page = main.rogue_page
	var rd = page.data
	rd.levels = []
	rd.player_path = "res://balls/sword.gd"
	rd.add_level()
	rd.levels[0]["arena"] = 700.0
	# ⚠ add_level() 自带 1 颗默认敌人，先清空再加，不然断言会多算一颗
	rd.levels[0]["enemies"] = []
	rd.add_enemy(0, "res://balls/fire.gd")
	rd.add_enemy(0, "res://balls/stone.gd")
	_ok(rd.levels.size() == 1, "造出 1 关")
	_ok(Array(rd.levels[0].get("enemies", [])).size() == 2, "这一关 2 颗敌人")

	print("── ② 从关卡开战 ──")
	main.start_rogue_battle(0)
	await process_frame
	_ok(main.rogue_mode == true, "rogue_mode 打开了")
	_ok(main.balls.size() == 3, "场上 3 颗球（1 玩家 + 2 敌人），实为 %d" % main.balls.size())
	_ok(main.players().size() == 3, "players() 也是 3（没有毛猴这类附属实体）")
	var pb = main.rogue_player
	_ok(pb != null, "记下了玩家操控的那颗")
	_ok(main.balls[0] == pb, "玩家球排在 0 号位")
	_ok(int(pb.team) == 1, "玩家 1 队（实为 %d）" % int(pb.team))
	var et: Array = []
	for i in range(1, main.balls.size()):
		et.append(int(main.balls[i].team))
	_ok(et == [2, 2], "两颗敌人都是 2 队（实为 %s）" % str(et))
	_ok(absf(main.ARENA.size.x - 700.0) < 0.01, "场地按关卡边长 700（实为 %.0f）" % main.ARENA.size.x)

	print("── ②b 数值必须等于作者调好的那一套 ──")
	var p_path: String = str(main.rogue_page.data.player_path)
	var want_hp: float = float((AD.TEMPLATES.get(p_path, {}) as Dictionary).get("hp", -1.0))
	_ok(want_hp > 0.0, "作者表里有这颗出战球（%s）" % p_path.get_file())
	_ok(absf(pb.max_hp - want_hp) < 0.001, "出战球 hp = 作者值（%.1f vs %.1f）" % [pb.max_hp, want_hp])
	# 敌人也要；顺带确认「作者值 ≠ 球脚本写死的旧初始值」这种情况真的被换掉了
	for i in range(1, main.balls.size()):
		var e = main.balls[i]
		var ep := ""
		var sc: Script = e.get_script()
		if sc != null:
			ep = String(sc.resource_path)
		if AD.TEMPLATES.has(ep):
			var whp: float = float((AD.TEMPLATES[ep] as Dictionary).get("hp", -1.0))
			_ok(absf(e.max_hp - whp) < 0.001,
					"敌人 %s 的 hp = 作者值（%.1f vs %.1f）" % [ep.get_file(), e.max_hp, whp])

	print("── ③ 可控移动：WASD 只改方向，不改速度 ──")
	var spd_before: float = pb.travel_speed
	var want: float = pb.speed_now() - pb.speed_cut()

	# ① 按 D（右）：假装刚被墙弹向上，方向应该被掰成 +X
	pb.vel = Vector2(0.0, -1.0) * pb.travel_speed
	main._apply_steer(pb, Vector2.RIGHT)
	_ok(pb.vel.normalized().x > 0.99, "喂 D → 朝右（x 分量 %.3f）" % pb.vel.normalized().x)
	_ok(absf(pb.vel.length() - want) < 0.5, "速度仍是 speed_now-削减（%.1f vs %.1f）" % [pb.vel.length(), want])
	_ok(absf(pb.travel_speed - spd_before) < 0.001, "⚠ travel_speed 一个数都没动（%.1f）" % pb.travel_speed)

	# ② 斜着按（W+D）：必须归一化，不许比直着走快
	main._apply_steer(pb, Vector2(1.0, -1.0))
	_ok(absf(pb.vel.length() - want) < 0.5, "斜着走速度不变（%.1f）" % pb.vel.length())
	var nd: Vector2 = pb.vel.normalized()
	_ok(nd.x > 0.6 and nd.y < -0.6, "斜着走是右上（%.2f, %.2f）" % [nd.x, nd.y])

	# ③ 按 A（左）
	main._apply_steer(pb, Vector2.LEFT)
	_ok(pb.vel.normalized().x < -0.99, "喂 A → 朝左（x 分量 %.3f）" % pb.vel.normalized().x)

	# ④ 一个键都没按：_wasd_dir 必须是 ZERO，_steer_player 原样保留方向
	_ok(main._wasd_dir() == Vector2.ZERO, "仿真里没按键，_wasd_dir() 返回 ZERO")
	var keep: Vector2 = pb.vel
	main._steer_player(pb)
	_ok(pb.vel == keep, "没按键时保持原方向，绝不停（速度 %.1f）" % pb.vel.length())

	# ⑤ 方向喂零：不许把球停下
	main._apply_steer(pb, Vector2.ZERO)
	_ok(pb.vel == keep, "喂零方向被挡住，速度没被清零")

	print("── ④ 数据隔离：肉鸽战斗里写盘是被拦住的 ──")
	main._save_roster()
	var md5_after := _md5(SANDBOX)
	_ok(md5_before == md5_after, "沙盘名单一个字节都没动（%s）" % md5_after)
	_ok(md5_before != "(没有文件)", "沙盘确实有文件可比（不是两个都没有）")

	print("── ⑤ 退出战斗：名单要回来 ──")
	var rogue_ball = pb
	main._open_setup()
	await process_frame
	_ok(main.rogue_mode == false, "rogue_mode 关掉了")
	_ok(not main.balls.has(rogue_ball), "临时造的那颗球不在名单里了")
	_ok(main.balls.size() > 0, "名单从存档读回来了（%d 颗）" % main.balls.size())

	print("")
	print("—— 共 %d 项，失败 %d 项 ——" % [ok_n + bad_n, bad_n])
	if bad_n == 0:
		print("✅ 全过")
	else:
		print("❌ 有失败")
	quit()
