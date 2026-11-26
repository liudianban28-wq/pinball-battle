extends SceneTree

# 曼巴球观感验收（占位外观）：满能量颤抖 / 肘击瞬间 / 被推飞 / 撞墙。
# ⚠ 必须 --windowed。
#   "...godot..." --windowed --path "D:\我的项目\弹球对战" --script "res://画曼巴.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\mb_*.png

var main = null
var mm = null
var tg = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画曼巴_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	main.floats.clear()
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://mb_%s.png" % name)
	print("[曼巴] %-12s 蓄力=%d/%d 击退中=%s 剩 %.0f"
		% [name, mm.charges_i(), mm.charges_max_i(),
			str(mm._hit != null), mm._hit_left])


func _adv(n: int) -> void:
	for _i in n:
		main._physics_process(1.0 / 60.0)


func _dummy(at: Vector2, team_i: int):
	var b = load("res://ball_base.gd").new()
	b.world = main
	b.team = team_i
	b.pos = at
	b.radius = 50.0
	b.hp = 4000.0
	b.max_hp = 4000.0
	b.mass = 50.0
	b.travel_speed = 0.0
	b.contact_damage = 0.0
	b.on_spawn()
	b.alive = true
	return b


func _run() -> void:
	await process_frame
	root.size = Vector2i(1080, 1920)
	for _i in 6:
		await process_frame

	var mid: Vector2 = main.ARENA.get_center()

	mm = load("res://balls/mamba.gd").new()
	mm.world = main
	mm.team = 1
	mm.travel_speed = 0.0
	mm.on_spawn()
	mm.alive = true
	mm.hp = mm.max_hp
	mm.pos = mid

	tg = _dummy(mid + Vector2(260, 0), 2)

	main.balls = [mm, tg]
	main.next_seed = 3
	main.start_battle()
	# ⚠ 掐掉引擎驱动：出图时手动推帧，两边一起推会把动画推飞
	main.set_physics_process(false)
	mm.pos = mid
	mm.vel = Vector2.ZERO
	mm.travel_speed = 0.0
	mm._charges = 2
	mm._charge_t = 0.0
	tg.pos = mid + Vector2(260, 0)
	tg.vel = Vector2.ZERO
	tg.travel_speed = 0.0
	tg.hp = tg.max_hp

	# ① 满能量：外侧蓄力槽两格全亮 + 外圈颤抖
	_adv(18)
	await _shot("01_满能量")

	# ② 肘击瞬间：把目标挪到球面外 10 像素
	tg.pos = mid + Vector2(mm.radius + tg.radius + 10.0, 0)
	tg.vel = Vector2.ZERO
	_adv(1)
	await _shot("02_肘击瞬间")

	# ③ 被推飞中段
	_adv(14)
	await _shot("03_击退中")

	# ④ 撞墙：离右墙 130 处，往右推
	var wall_x: float = main.ARENA.position.x + main.ARENA.size.x - mm.radius
	mm.pos = Vector2(wall_x - 130.0 - mm.radius - tg.radius - 10.0, mid.y)
	mm.vel = Vector2.ZERO
	tg.pos = Vector2(mm.pos.x + mm.radius + tg.radius + 10.0, mid.y)
	tg.vel = Vector2.ZERO
	mm._charges = 1
	mm._hit = null
	mm.push_base = 300.0
	mm.push_extra = 0.0
	mm.push_speed = 900.0
	_adv(1)
	await _shot("04_肘向墙面")
	_adv(11)                       # 900px/s、130 的距离：约第 9 帧撞上墙
	await _shot("05_撞墙反弹")
	_adv(12)                       # 撞完往回飞
	await _shot("06_弹回")

	quit()
