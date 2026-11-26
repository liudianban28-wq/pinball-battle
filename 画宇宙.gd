extends SceneTree

# 宇宙球观感验收：奇点 / 护盾 / EMP 爆炸特效在俯视场地里到底长什么样。
# ⚠ 必须 --windowed（headless 渲染不出东西）。
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画宇宙.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\cosmos_*.png

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画宇宙_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://cosmos_%s.png" % name)
	print("[宇宙] %-10s 图=%s" % [name, str(img.get_size())])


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
	print("[宇宙] state=%s 球数=%d" % [str(main.state), main.balls.size()])

	# 自己摆一组：一颗宇宙球（张着盾）+ 一颗陪练，都别死，光看画面
	var mid: Vector2 = main.ARENA.get_center()
	var cos = _ball("res://balls/cosmos.gd", mid + Vector2(-90, 40))
	var foe = _ball("res://balls/steel_coil.gd", mid + Vector2(260, -60))
	cos.invulnerable = true
	foe.invulnerable = true
	cos.contact_damage = 0.0
	foe.contact_damage = 0.0
	cos.bomb_cd = 9999.0            # 别自己发弹，画面由脚本摆
	cos.charge_t = 0.0
	cos.blast_radius = 190.0
	cos.blast_fx_scale = 1.0
	cos.blast_fx_fps = 30.0
	cos.dot_radius = 130.0
	cos.dot_time = 9999.0
	cos.shield_charges = 5
	cos.shield_max = 5
	main.balls = [cos, foe]

	# ① 只有护盾：看六边形力场和剩余次数
	for _i in 6:
		await process_frame
	await _shot("shield")

	# ② 奇点 + 护盾：看紫色漩涡和持续伤害范围
	cos.dots.append({"p": mid + Vector2(210, 120), "t": 0.4, "tick": 99.0})
	for _i in 4:
		await process_frame
	main.floats.clear()
	await _shot("singular")

	# ②b 拉扯：把陪练丢进奇点范围，看它被拽进来多少
	#   ⚠ 陪练换成剑客（质量 50）——钢卷是 infinite_mass，天生不吃拉扯，用它什么也看不出来
	#   ⚠ 奇点落在宇宙球自己的位置上只是为了让画面好看
	cos.dots.clear()
	cos.dots.append({"p": mid + Vector2(0, 0), "t": 0.4, "tick": 9999.0})
	cos.escape_mass = 80.0
	cos.pull_scale = 1.0
	cos.pull_stop_r = 45.0
	cos.dot_radius = 130.0
	cos.dot_time = 9999.0
	var dummy = _ball("res://balls/assassin.gd", mid + Vector2(125, 0))
	dummy.invulnerable = true
	dummy.contact_damage = 0.0
	main.balls = [cos, foe, dummy]
	await process_frame
	main.floats.clear()
	await _shot("pull_before")
	for _i in 24:
		await process_frame
	main.floats.clear()
	await _shot("pull_after")
	main.balls = [cos, foe]
	cos.dots.clear()
	cos.blast_radius = 190.0

	# ③ 爆炸：一颗炸到底，中途连拍。播放速度设成源速 30，帧号 = 经过的帧数
	cos.blasts.clear()
	cos._explode(mid + Vector2(120, 60))
	var acc := 0
	for step in [2, 3, 5, 8, 12]:
		for _i in step:
			await process_frame
		acc += step
		main.floats.clear()
		await _shot("grow_%02d" % acc)

	# ④ 定帧对比：特效大小 1.0（≈伤害半径）与 0.7（只看一半大够不够）
	for sc in [1.0, 0.7]:
		cos.blasts.clear()
		cos.blast_fx_scale = sc
		cos._explode(mid + Vector2(120, 60))
		for _i in 6:
			await process_frame
		main.floats.clear()
		await _shot("scale_%02d" % int(sc * 100.0))
	cos.blast_fx_scale = 1.0

	quit()
