extends SceneTree

# 曼巴球「击退途中撞到别的球」的观感验收：同屏三行，挡路的球分别是 25 / 100 / 400 质量。
# 一个时刻截图 —— 轻球被弹飞、中球一起被带走、重球基本不动、被肘的那位被顶回来。
# ⚠ 必须带 --windowed
#   "...godot..." --windowed --path "D:\我的项目\弹球对战" --script "res://画曼巴撞球.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\mb2_*.png

var main = null
var rows: Array = []


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画曼巴撞球_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	main.floats.clear()
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("user://mb2_%s.png" % name)
	for r in rows:
		print("[撞球] %-8s 质量%4.0f  被肘者 x=%6.1f  挡路球 x=%6.1f"
			% [name, float(r["ob"].mass), r["tg"].pos.x, r["ob"].pos.x])


func _adv(n: int) -> void:
	for _i in n:
		main._physics_process(1.0 / 60.0)


func _dummy(at: Vector2, team_i: int, m: float):
	var b = load("res://ball_base.gd").new()
	b.world = main
	b.team = team_i
	b.pos = at
	b.radius = 50.0
	b.hp = 4000.0
	b.max_hp = 4000.0
	b.mass = m
	b.travel_speed = 0.0
	b.contact_damage = 0.0
	b.on_spawn()
	b.alive = true
	return b


func _run() -> void:
	await process_frame
	root.size = Vector2i(1080, 1080)
	for _i in 8:
		await process_frame

	var side: float = main.ARENA.size.x
	var ys := [side * 0.22, side * 0.50, side * 0.78]
	var masses := [25.0, 100.0, 400.0]

	var all: Array = []
	for i in 3:
		var mm = load("res://balls/mamba.gd").new()
		mm.world = main
		mm.team = 1
		mm.travel_speed = 0.0
		mm.on_spawn()
		mm.alive = true
		mm.hp = mm.max_hp
		rows.append({"mm": mm, "tg": _dummy(Vector2.ZERO, 2, 100.0),
			"ob": _dummy(Vector2.ZERO, 3, masses[i]), "y": ys[i]})
		rows[-1]["tg"].display_name = "被肘 100"
		rows[-1]["ob"].display_name = "挡路 %d" % int(masses[i])
		all.append_array([mm, rows[-1]["tg"], rows[-1]["ob"]])

	main.balls = all
	main.next_seed = 3
	main.start_battle()
	# ⚠ 掐掉引擎驱动：出图时手动推帧，两边一起推会把动画推飞
	main.set_physics_process(false)

	for r in rows:
		var mm = r["mm"]
		var y: float = r["y"]
		mm.pos = Vector2(side * 0.08, y)
		mm.vel = Vector2.ZERO
		mm.travel_speed = 0.0
		mm._charges = 1
		mm._charge_t = 0.0
		mm._hit = null
		mm._hit_left = 0.0
		mm._bounce_cd = 0.0
		mm.push_base = 460.0
		mm.push_extra = 0.0
		mm.push_speed = 900.0
		var tg = r["tg"]
		tg.pos = Vector2(side * 0.08 + mm.radius + tg.radius + 10.0, y)
		tg.vel = Vector2.ZERO
		tg.travel_speed = 0.0
		tg.hp = tg.max_hp
		var ob = r["ob"]
		ob.pos = Vector2(side * 0.64, y)
		ob.vel = Vector2.ZERO
		ob.travel_speed = 0.0
		ob.hp = ob.max_hp

	_adv(17)                       # 900px/s、约 210 的距离：第 15 帧前后撞上
	await _shot("01_撞上瞬间")
	_adv(11)
	await _shot("02_撞完")

	quit()
