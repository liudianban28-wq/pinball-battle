extends SceneTree

# 大圣球外观验收（2026-11-01：纯色球+金箍 / 素材金箍棒 / 侧挥 / 高速旋转残影）
# ⚠ 必须 --windowed（headless 渲染不出东西）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画大圣.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\sheng_*.png
#
# 只看画面，不验机制 —— 机制由 _工具/仿真_大圣.gd 管。

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画大圣_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://sheng_%s.png" % name)
	print("[大圣] %-12s 图=%s" % [name, str(img.get_size())])


func _ball(path: String, at: Vector2):
	var b = load(path).new()
	b.world = main
	b.pos = at
	b.vel = Vector2.ZERO
	b.hp = b.max_hp
	b.alive = true
	b.on_spawn()
	return b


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

	var d = _ball("res://balls/dasheng.gd", mid + Vector2(-150, 40))
	d.invulnerable = true
	d.contact_damage = 0.0
	d.charge_time = 2.2
	var foe = _ball("res://balls/steel_coil.gd", mid + Vector2(210, 40))
	foe.invulnerable = true
	foe.contact_damage = 0.0
	main.balls = [d, foe]
	for b in main.balls:
		b.world = main

	# ⚠ 球是 RefCounted，不是 Node，没有 set_physics_process —— 由 main 主循环推进
	#   所以下面设的 charge_t 会被每帧 update() 往前带一点，只看画面不看精确角度

	# ① 蓄力：侧着在左边转 —— 转一整圈连拍 8 帧，看的是「端点走的是不是椭圆」
	var lr_f: Array = [0.025, 0.061, 0.096, 0.132, 0.168, 0.204, 0.239, 0.275]
	for lr_i in range(lr_f.size()):
		d.charge_t = float(lr_f[lr_i])
		await _shot("orbit%d" % lr_i)
	d.charge_t = 0.77
	await _shot("charge")

	# ①b 换边那一瞬（抡过去，不是平移）
	d.charge_t = 1.01
	await _shot("swap")

	# ② 蓄满前：高速旋转（残影 + 旋风）
	d.charge_t = 2.0
	await _shot("windup")

	# ③ 棒子飞行 + 落地转圈
	d.charge_t = 0.0
	d.staffs.clear()
	d.staffs.append({
		"pos": mid + Vector2(60, -170), "vel": Vector2.ZERO,
		"ang": 0.6, "spin": 26.0, "state": 1, "t": 0.0, "tick": 0.0,
	})
	d.staffs.append({
		"pos": mid + Vector2(40, 220), "vel": Vector2.ZERO,
		"ang": 0.2, "spin": 26.0, "state": 2, "t": 2.0, "tick": 0.0,
	})
	await _shot("staff")

	# ④ 亡语：残躯 + 毛猴
	d.staffs.clear()
	main.damage(d, 9999.0, foe)
	for _i in 10:
		await process_frame
	await _shot("minions")

	# ⑤ 特写：单看金箍的细节
	d.staffs.clear()
	d.charge_t = 0.0
	d.pending_death = false
	d.husk = 0.0
	d.alive = true
	d.radius = 190.0
	d.pos = mid
	for _i in 3:
		await process_frame
	await _shot("closeup")

	print("[大圣] 出图完成")
	quit(0)
