extends SceneTree

# 东皇球观感验收：三颗小球的轨道 / 蓄能环 / 就绪金环 / 压制锁链在真场地里的样子。
# ⚠ 必须 --windowed。
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画东皇.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\dh_*.png

var main = null
var g = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画东皇_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	main.floats.clear()
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://dh_%s.png" % name)
	print("[东皇] %-14s state=%s 压制=%s 蓄能=%.1f 就绪=%s"
		% [name, str(main.state), str(g.is_pinning()), g._heal_charge, str(g._ult_armed)])


func _adv(sec: float) -> void:
	var dt := 1.0 / 60.0
	var n: int = int(round(sec / dt))
	for _i in n:
		g.update(dt)


func _run() -> void:
	await process_frame
	root.size = Vector2i(1080, 1920)
	for _i in 6:
		await process_frame

	main._set_arena(820.0, false)
	main.start_battle.call_deferred()
	for _i in 120:
		await process_frame
		if main.state == "battle" and main.game_time > 0.2:
			break

	var mid: Vector2 = main.ARENA.get_center()
	# ⚠ 掐掉主循环：main._physics_process 每帧也会调球自己的 update，
	#   跟脚本手动推帧叠在一起，转速会瞬间飞掉
	main.set_physics_process(false)

	g = load("res://balls/donghuang.gd").new()
	g.world = main
	g.team = 1
	g.pos = mid
	g.alive = true
	g.hp = g.max_hp
	g.on_spawn()

	var foe = load("res://balls/assassin.gd").new()
	foe.world = main
	foe.team = 2
	foe.pos = mid + Vector2(250, -150)
	foe.alive = true
	foe.hp = foe.max_hp
	foe.on_spawn()

	main.balls = [g, foe]

	# ① 只有本体 + 三颗小球
	_adv(0.35)
	await _shot("01_球体与小球")

	# ② 转到一个「小球正对外侧」的位置，看拖影
	_adv(0.22)
	await _shot("02_转到一侧")

	# ③ 蓄能到一半（环走到一半）
	g._heal_charge = g.ult_heal_need * 0.5
	await _shot("03_蓄能一半")

	# ④ 就绪：整圈金环 + 呼吸外环
	g._heal_charge = 0.0
	g._ult_armed = true
	g._arm_flash = 1.0
	_adv(0.05)
	await _shot("04_就绪金环")

	# ⑤ 压制：把小偷挪到贴身位置，直接走 _begin_pin
	foe.pos = g.pos + Vector2(g.radius + foe.radius - 4.0, 0)
	g._begin_pin(foe)
	_adv(0.5)
	await _shot("05_压制锁链")

	# ⑥ 压制中段（锁链上的脉冲点走过去）
	_adv(0.7)
	await _shot("06_压制中段")

	# ⑥b 两阵分开验图：只为看清两座法阵各自的形状（把敌人挪远，但仍处于压制）
	foe.pos = g.pos + Vector2(320, 40)
	g._pin_t = 3.0
	_adv(0.55)
	await _shot("06b_两阵分开")

	# ⑦ 贴着敌人转：小球穿过去的那一帧
	g._end_pin()
	foe.pos = g.pos + Vector2(g.orbit_radius(), 0)
	foe.stun_t = 0.0
	g._phase = 0.0
	g._orb_cd.clear()
	_adv(0.02)
	await _shot("07_小球穿人")

	print("done")
	quit(0)
