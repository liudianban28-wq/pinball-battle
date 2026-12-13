extends SceneTree

# 笼壁挡弹体专项检查（临时工具）
#   复现 2026-12-11 用户报的 bug：笼壁视为墙壁，但精灵的箭直接穿过去。
#   godot --headless --path <项目> --script "res://_工具/仿真_笼壁挡弹.gd"

const ELF := preload("res://balls/elf.gd")
const CAGE := preload("res://balls/cage.gd")
const STONE := preload("res://balls/stone.gd")

var main = null
var e = null
var f = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_验笼壁挡弹_roster.json"    # ⚠ add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _ok(cond: bool, msg: String) -> void:
	print(("  ✅ " if cond else "  ❌ ") + msg)


func _run() -> void:
	await process_frame

	e = ELF.new()
	e.team = 1
	var cg = CAGE.new()
	cg.team = 2
	cg.cage_count = 0.0            # 自己不要砸新笼子，画面里只留手动摆的
	cg.max_hp = 9999.0
	cg.hp = 9999.0
	var s = STONE.new()
	s.team = 2
	s.max_hp = 9999.0
	s.hp = 9999.0
	main.balls = [e, cg, s]
	main.start_battle()
	await process_frame

	f = cg.field_ref.get_ref()
	f.cages.clear()
	var side: float = main.ARENA.size.x
	var center: Vector2 = Vector2(side * 0.5, side * 0.5)
	var CR: float = 200.0
	# slam = 0 → 立刻处于「已砸落」状态，外壁开始挡
	f.add_cage(center, CR, 0.0, 60.0, main)
	e.pos = Vector2(side * 0.2, side * 0.2)
	s.pos = Vector2(side * 0.85, side * 0.85)
	await process_frame

	var pad: float = maxf(e.bolt_radius, 1.0)

	# ① 从外面怼进墙带：必须被弹开
	var b1 = {"pos": center + Vector2(CR + 4.0, 0.0), "vel": Vector2(-600.0, 0.0),
		"bounce": 0, "life": 3.0, "ignore": 0.0, "trail": [], "rot": 0.0}
	var bounced: bool = e._bounce_wall(b1)
	var dist1: float = Vector2(b1["pos"]).distance_to(center)
	_ok(bounced, "怼到笼壁的一帧被判定为撞墙")
	_ok(float(b1["vel"].x) > 0.0, "速度被镜面反射（x 由负转正：%.0f）" % float(b1["vel"].x))
	_ok(dist1 >= CR - 0.5, "被推到笼壁外，没留在里面（距球心 %.1f ≥ %.1f）" % [dist1, CR])

	# ①b 一帧跨过整条墙带（箭 11px/帧，快的时候会直接跳到笼子内部）——
	#    这才是用户看到的「穿过去了」，必须按外壁处理
	var cross = {"pos": center + Vector2(CR - 60.0, 0.0), "vel": Vector2(-600.0, 0.0),
		"bounce": 0, "life": 3.0, "ignore": 0.0, "trail": [], "rot": 0.0}
	var cross_hit: bool = e._bounce_wall(cross)
	var cross_dist: float = Vector2(cross["pos"]).distance_to(center)
	_ok(cross_hit, "一帧跨进笼子内部也算撞墙（不许穿过去）")
	_ok(cross_dist >= CR, "跨进去的被顶回墙外（距球心 %.1f）" % cross_dist)

	# ② 没碰到笼子的飞行不该被判撞墙
	var b2 = {"pos": center + Vector2(CR + 120.0, 0.0), "vel": Vector2(-600.0, 0.0),
		"bounce": 0, "life": 3.0, "ignore": 0.0, "trail": [], "rot": 0.0}
	var far_bounce: bool = e._bounce_wall(b2)
	_ok(not far_bounce, "离笼壁还很远时不算撞墙")

	# ③ 从笼子里面往外飞：贴到内壁要被弹回来
	var b3 = {"pos": center + Vector2(CR - pad + 2.0, 0.0), "vel": Vector2(600.0, 0.0),
		"bounce": 0, "life": 3.0, "ignore": 0.0, "trail": [], "rot": 0.0}
	var inner_bounce: bool = e._bounce_wall(b3)
	_ok(inner_bounce, "笼子里的箭往外飞，被内壁挡住")
	_ok(float(b3["vel"].x) < 0.0, "内壁同样是镜面反射（x 由正转负：%.0f）" % float(b3["vel"].x))

	# ④ 关掉反弹时：撞笼壁等于箭碎（跟撞场地墙一个口径）
	e.bounce_on = false
	var b4 = {"pos": center + Vector2(CR + 4.0, 0.0), "vel": Vector2(-600.0, 0.0),
		"bounce": 0, "life": 3.0, "ignore": 0.0, "trail": [], "rot": 0.0}
	e._bounce_wall(b4)
	_ok(int(b4["bounce"]) > int(round(e.bounce_max)),
		"关掉反弹时直接按「超限」处理（bounce=%d）" % int(b4["bounce"]))
	e.bounce_on = true

	# ⑤ 砸落动画期间（还没落地）外壁不挡，跟球的口径一致
	f.cages.clear()
	f.add_cage(center, CR, 0.30, 60.0, main)
	var b5 = {"pos": center + Vector2(CR + 4.0, 0.0), "vel": Vector2(-600.0, 0.0),
		"bounce": 0, "life": 3.0, "ignore": 0.0, "trail": [], "rot": 0.0}
	var during: bool = e._bounce_wall(b5)
	_ok(not during, "砸落动画期间外壁不挡弹（和「球能滚进去」一致）")

	# ⑥ 通用那条路：main.barrier_block()（全场所有弹体/射线都走它去问法战屏障）
	#    ⚠ 笼壁只要在这条路上回一句，班尼火球 / 强尼炮弹 / 霰弹 / 巨石 / 塔露拉火球 /
	#      芙芙水弹 / 宇宙炸弹 / 女皇光矢 / 大圣棒子 / 火炮视线【全部】当场认它当墙。
	print("\n── ⑥ 通用 barrier_block（全场弹体共用这条路）──")
	f.cages.clear()
	f.add_cage(center, CR, 0.0, 60.0, main)
	var L: Vector2 = Vector2(center.x - CR - 120.0, center.y)
	var into_wall: Vector2 = Vector2(center.x - CR + 40.0, center.y)
	_ok(main.barrier_block(L, into_wall) != null, "从外面穿进来：被笼壁挡住")
	_ok(main.barrier_block(Vector2(center.x - 20.0, center.y), Vector2(center.x + 20.0, center.y)) == null,
		"全程都在笼子里飞（没穿环）：不挡")
	_ok(main.barrier_block(Vector2(center.x - CR - 200.0, center.y), Vector2(center.x - CR - 100.0, center.y)) == null,
		"离笼壁还很远：不挡")
	_ok(main.barrier_block(Vector2(center.x + CR - 20.0, center.y), Vector2(center.x + CR + 60.0, center.y)) != null,
		"从笼子里往外穿内壁：挡住（关在笼里的球打不出去）")
	f.cages.clear()
	f.add_cage(center, CR, 0.30, 60.0, main)
	_ok(main.barrier_block(L, into_wall) == null, "砸落动画期间不挡（跟上面同一个口径）")

	# ⑦ 冰壶球的小壶（不是球、也不是谁的弹药数组 —— 它是 contact_prop，
	#    2026-12-12 用户：「为什么冰壶球的小球会无视囚笼」）
	print("\n── ⑦ 冰壶小壶 ──")
	f.cages.clear()
	f.add_cage(center, CR, 0.0, 60.0, main)
	var cur = load("res://balls/curling.gd").new()
	cur.world = main
	cur.team = 1
	cur.alive = true
	cur.pos = Vector2(center.x, center.y)     # 球主摆笼心也行，小壶单独摆
	cur.vel = Vector2.ZERO
	cur.travel_speed = 0.0
	var st = cur.make_contact_prop(main.ARENA)
	var pad_c: float = st.radius
	# 从笼子外朝笼心冲，一帧一帧走真实 step()
	st.pos = center + Vector2(CR + 200.0, 0.0)
	st.vel = Vector2(-800.0, 0.0)
	main.balls = [e, cg, s]
	var min_d := 9999.0
	var turned := false
	for _i in 40:
		st.step(main, 1.0 / 60.0, {})
		min_d = minf(min_d, st.pos.distance_to(center))
		if float(st.vel.x) > 0.0:
			turned = true
	_ok(min_d >= CR - 0.5, "小壶没钻进笼壁（最近球心距 %.1f ≥ %.0f）" % [min_d, CR])
	_ok(turned, "撞笼壁后速度反射了（vel.x=%.0f）" % st.vel.x)
	_ok(st.pos.distance_to(center) >= CR, "被顶回笼壁外（距球心 %.1f）" % st.pos.distance_to(center))

	# 一帧跨进笼子内部（小壶最快 1000px/s ≈ 17px/帧，慢速下也会跨）
	st.pos = center + Vector2(CR - 40.0, 0.0)
	st.vel = Vector2(-600.0, 0.0)
	st.step(main, 1.0 / 60.0, {})
	_ok(st.pos.distance_to(center) >= CR - 0.5,
		"跨进笼内的那一帧被弹回墙外（距球心 %.1f）" % st.pos.distance_to(center))

	# ⑧ 魔术师的线（一帧瞬移一段，撞了应该断）
	print("\n── ⑧ 魔术线 ──")
	var mag = load("res://balls/magician.gd").new()
	mag.world = main
	mag.team = 1
	mag.alive = true
	mag.pos = Vector2(center.x, center.y)
	main.balls = [e, cg, s]
	mag._threads.clear()
	var from_i: Vector2 = Vector2(center.x - CR - 100.0, center.y)
	mag._threads.append({"pos": from_i, "dir": Vector2.RIGHT, "left": 900.0})
	var broke := false
	for _i in 40:
		mag._tick_threads(1.0 / 60.0, mag)
		if mag._threads.is_empty():
			broke = true
			break
	_ok(broke, "线飞到笼壁就断了（40 帧内断：%s，剩 %d 根）" % [broke, mag._threads.size()])
	mag._threads.clear()
	mag._threads.append({"pos": Vector2(center.x + CR + 150.0, center.y - 300.0),
		"dir": Vector2.RIGHT, "left": 900.0})
	mag._tick_threads(1.0 / 60.0, mag)
	_ok(mag._threads.size() == 1, "没碰笼壁的线照常飞（剩 %d 根）" % mag._threads.size())

	print("[笼壁挡弹] 结束")
	quit()
