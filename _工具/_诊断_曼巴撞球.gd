extends SceneTree

# 临时诊断：被肘飞中的球，被另一颗【自己会跑】的球迎头撞上时，两边各自的反应。
#   看两件事：撞人的那颗球有没有被「弹回去」、被肘的那颗有没有被「整块顶停」。
#   跑两遍对比：新版 _is_anchor（被肘飞的不算锚点） vs 旧版（算锚点）
var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_诊断_曼巴_roster.json"
	root.add_child(main)
	_run.call_deferred()


func _plain(at: Vector2, team_i: int, m: float, r := 50.0):
	var b = load("res://ball_base.gd").new()
	b.world = main
	b.pos = at
	b.team = team_i
	b.radius = r
	b.hp = 4000.0
	b.max_hp = 4000.0
	b.mass = m
	b.travel_speed = 0.0
	b.contact_damage = 0.0
	return b


func _case(mc: float) -> void:
	var mm = load("res://balls/mamba.gd").new()
	mm.world = main
	mm.team = 1
	mm.travel_speed = 0.0
	mm.on_spawn()
	mm.alive = true
	mm.hp = mm.max_hp

	var tg = _plain(Vector2(414, 400), 2, 100.0)
	tg.on_spawn()
	var c = _plain(Vector2(560, 400), 3, mc)
	c.on_spawn()

	main.balls = [mm, tg, c]
	main.next_seed = 7
	main.start_battle()

	mm.pos = Vector2(300, 400)
	mm.vel = Vector2.ZERO
	mm.travel_speed = 0.0
	mm._charges = 1
	mm._charge_t = 0.0
	mm._hit = null
	mm._hit_left = 0.0
	mm.push_base = 500.0
	mm.push_extra = 0.0
	mm.push_speed = 600.0
	tg.pos = Vector2(414, 400)
	tg.vel = Vector2.ZERO
	tg.hp = tg.max_hp
	c.pos = Vector2(560, 400)
	c.vel = Vector2(-900, 0)      # 迎头撞上来
	c.travel_speed = 900.0
	c.hp = c.max_hp

	print("── 挡路球质量 %.0f ──" % mc)
	for i in 12:
		main._physics_process(1.0 / 60.0)
		print("   帧%2d  被肘球 x=%6.1f  挡路球 x=%6.1f v.x=%7.1f"
			% [i, tg.pos.x, c.pos.x, c.vel.x])


func _run() -> void:
	await process_frame
	main._recalc_layout()
	_case(50.0)
	_case(200.0)
	quit(0)
