extends SceneTree

# 魔术球新外观（高筒礼帽）出图
# ⚠ 必须 --windowed，headless 渲染不出东西：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://_工具/画魔术外观.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\magic_*.png
#
# 只看画面，不验机制 —— 机制由 _工具/仿真_魔术.gd 与 仿真_封技冻结.gd 管。

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画魔术_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	# ⚠ 只等一次 frame_post_draw 会抢到上一帧，必须两轮
	main.floats.clear()          # 伤害飘字会糊满画面，出图前清掉
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://magic_%s.png" % name)
	print("[魔术外观] %s -> %s" % [name, str(img.get_size())])


func _ball(at: Vector2, rad: float):
	var b = load("res://balls/magician.gd").new()
	b.world = main
	b.pos = at
	b.vel = Vector2.ZERO
	b.hp = b.max_hp
	b.alive = true
	b.invulnerable = true
	b.contact_damage = 0.0
	b.radius = rad            # 只是画面放大，判定不变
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

	# 三颗同尺寸并排，只差花纹（0 菱格 / 1 缠丝 / 2 星尘）+ 一颗实际尺寸的对照
	var a = _ball(mid + Vector2(-240, -60), 110.0)
	a.pattern_kind = 0
	var b = _ball(mid + Vector2(0, -60), 110.0)
	b.pattern_kind = 1
	var cc = _ball(mid + Vector2(240, -60), 110.0)
	cc.pattern_kind = 2
	var real = _ball(mid + Vector2(0, 210), 43.0)
	real.pattern_kind = 0
	main.balls = [a, b, cc, real]
	main.dbg_mute = 8          # MUTE_TEXT：血量数字和球名会糊住整个球面，出图前关掉

	# ⚠ 出图前一定停物理：双驱动会永远拍到「全亮」那一帧
	main.set_physics_process(false)
	for _i in 4:
		await process_frame

	await _shot("three")
	quit()
