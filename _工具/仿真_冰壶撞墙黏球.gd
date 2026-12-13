extends SceneTree

# ═══════════════════════════════════════════════════════════════
#  冰壶小壶：撞笼壁的【减速口径】+ 和球重叠时会不会黏住
#    godot --headless --path <项目> --script "res://_工具/仿真_冰壶撞墙黏球.gd"
#
#  用户 2026-12-12：「为什么冰壶球碰到囚笼不减速？为什么还是和真正的墙壁不一样？
#                    而且我时不时会发现小冰壶和其他球黏在一起的情况」
# ═══════════════════════════════════════════════════════════════

const CURLING := preload("res://balls/curling.gd")
const CAGE := preload("res://balls/cage.gd")
const SANDBOX := "user://_仿真_冰壶黏球_roster.json"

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


func _initialize() -> void:
	var dst := ProjectSettings.globalize_path(SANDBOX)
	if FileAccess.file_exists(SANDBOX):
		DirAccess.remove_absolute(dst)
	var src := ProjectSettings.globalize_path("user://roster.json")
	if FileAccess.file_exists("user://roster.json"):
		DirAccess.copy_absolute(src, dst)
	main = load("res://main.tscn").instantiate()
	main.save_path = SANDBOX          # ⚠ add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _plain(at: Vector2, team_i: int, mass_val := 50.0, h := 4000.0):
	var b = load("res://ball_base.gd").new()
	b.world = main
	b.pos = at
	b.team = team_i
	b.radius = 50.0
	b.mass = mass_val
	b.hp = h
	b.max_hp = h
	b.travel_speed = 0.0
	b.contact_damage = 0.0
	b.alive = true
	return b


func _run() -> void:
	await process_frame
	main._recalc_layout()
	var side: float = main.ARENA.size.x
	var center: Vector2 = Vector2(side * 0.5, side * 0.5)
	var CR := 200.0

	# ── 造球：冰壶 + 囚笼（笼子阵地挂在囚笼球身上）──
	var cur = CURLING.new()
	cur.world = main
	cur.team = 1
	cur.alive = true
	cur.travel_speed = 0.0
	cur.pos = Vector2(center.x, center.y)
	cur.vel = Vector2.ZERO
	var cg = CAGE.new()
	cg.team = 2
	cg.cage_count = 0.0
	cg.max_hp = 9999.0
	cg.hp = 9999.0
	cg.travel_speed = 0.0
	main.balls = [cur, cg]
	main.start_battle()
	await process_frame
	# ⚠ 两颗球都得挪到角落：小壶撞上来会先撞到球本体（那也会转向但不减速），
	#   测出来的「没减速」其实是撞球，不是撞墙。
	cur.pos = Vector2(760.0, 60.0)
	cur.vel = Vector2.ZERO
	cg.pos = Vector2(760.0, 760.0)
	cg.vel = Vector2.ZERO
	var f = cg.field_ref.get_ref()
	f.cages.clear()
	f.add_cage(center, CR, 0.0, 600.0, main)
	for gg in f.cages:
		gg["age"] = 1.0

	var st = cur.make_contact_prop(main.ARENA)
	var pad: float = st.radius

	# ═══════════ ① 撞笼壁要按 wall_speed_ratio 减速 ═══════════
	print("\n[①] 撞笼壁减速 = 撞场地墙减速（wall_speed_ratio）")
	cur.wall_speed_ratio = 0.5
	var wall_x: float = center.x - CR - pad
	st.pos = Vector2(wall_x - 200.0, center.y)
	st.vel = Vector2(800.0, 0.0)
	var speed_after := 9999.0
	var bounce_seen := false
	for _i in 60:
		st.step(main, 1.0 / 60.0, {})
		if _i < 8:
			print("    [dbg] f%d pos=(%.1f,%.1f) vel=(%.1f,%.1f) ratio=%.2f" % [
				_i, st.pos.x, st.pos.y, st.vel.x, st.vel.y, float(cur.wall_speed_ratio)])
		if float(st.vel.x) < 0.0:
			bounce_seen = true
			speed_after = Vector2(st.vel).length()
			break
	_ok(bounce_seen, "小壶撞到笼壁并被弹回")
	_ok(speed_after < 9999.0 and absf(speed_after - 400.0) < 20.0,
		"撞笼壁后速率 800 → %.0f（= 800×0.5，跟场地墙同口径）" % speed_after)

	# 对照：同一颗壶撞场地左墙，速率也得是 400
	st.pos = Vector2(main.ARENA.position.x + pad + 120.0, center.y)
	st.vel = Vector2(-800.0, 0.0)
	var wall_speed := 9999.0
	for _i in 60:
		st.step(main, 1.0 / 60.0, {})
		if float(st.vel.x) > 0.0:
			wall_speed = Vector2(st.vel).length()
			break
	_ok(wall_speed < 9999.0 and absf(wall_speed - speed_after) < 20.0,
		"场地墙后速率 %.0f，跟笼壁 %.0f 一致" % [wall_speed, speed_after])

	# wall_speed_ratio = 1 时两边都不减
	cur.wall_speed_ratio = 1.0
	st.pos = Vector2(wall_x - 200.0, center.y)
	st.vel = Vector2(800.0, 0.0)
	var full_speed := 0.0
	for _i in 60:
		st.step(main, 1.0 / 60.0, {})
		if float(st.vel.x) < 0.0:
			full_speed = Vector2(st.vel).length()
			break
	_ok(absf(full_speed - 800.0) < 20.0, "比例 1.0 时撞笼壁不减速（%.0f）" % full_speed)

	# ═══════════ ② 和球重叠时会不会黏住 ═══════════
	print("\n[②] 小壶和球【已经重叠】时能不能分开")
	f.cages.clear()
	# ⚠ 必须用【开局注册进 contact_props 的那一颗】，自己在外面 new 的石头不会被 main 推进，
	#   测出来「纹丝不动」是测试的问题，不是道具的问题。
	var st2 = null
	for pr in main.contact_props:
		if pr.has_method("get_owner_ball") and pr.get_owner_ball() == cur:
			st2 = pr
	_ok(st2 != null, "场上找得到冰壶球注册的那颗小壶")
	var b = _plain(Vector2(center.x, center.y), 2)
	main.balls = [cur, cg, b]
	cur.pos = Vector2(40.0, 40.0)
	cur.vel = Vector2.ZERO
	cg.pos = Vector2(780.0, 780.0)
	cg.vel = Vector2.ZERO
	st2.pos = b.pos + Vector2(8.0, 0.0)          # 圆心距 8，远小于 24+50
	st2.vel = Vector2(600.0, 0.0)                # 朝外飞，应该立刻分开
	var gap0: float = st2.pos.distance_to(b.pos)
	for _i in 60:
		main._physics_process(1.0 / 60.0)
	var gap_end: float = st2.pos.distance_to(b.pos)
	var need: float = st2.radius + b.collision_radius()
	_ok(gap_end >= need - 1.0,
		"重叠开局时被分开（%.1f → %.1f，需要 ≥ %.1f）" % [gap0, gap_end, need])

	# 小壶【静止】被球压住：双方都不能一直叠着
	b.pos = Vector2(center.x, center.y)
	b.vel = Vector2.ZERO
	cur.pos = Vector2(40.0, 760.0)
	cur.vel = Vector2.ZERO
	st2.pos = b.pos + Vector2(6.0, 0.0)
	st2.vel = Vector2.ZERO
	var overlap_frames := 0
	var worst := 0.0
	for _i in 90:
		main._physics_process(1.0 / 60.0)
		var dd: float = st2.pos.distance_to(b.pos)
		worst = maxf(worst, need - dd)
		if dd < need - 2.0:
			overlap_frames += 1
	# ⚠ 允许 JAM_GRACE（0.12s ≈ 8 帧）之内的短暂重叠 —— 那是正常碰撞交接。
	#   要的是「叠不死」：起步就 6px 重叠也必须在一瞬间被解开。
	_ok(overlap_frames <= 10 and st2.pos.distance_to(b.pos) >= need - 1.0,
		"静止小壶被球压着时不会一直重叠（重叠帧 %d/90，最深 %.1f，末距 %.1f）" % [
			overlap_frames, worst, st2.pos.distance_to(b.pos)])

	print("\n──────── %d ✅ / %d ❌ ────────" % [ok_n, bad_n])
	quit(1 if bad_n > 0 else 0)
