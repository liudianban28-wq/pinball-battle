extends SceneTree

# ═══════════════════════════════════════════════════════════════
#  两只小冰壶撞不撞得到彼此
#    用户 2026-12-12：「当场上出现两个冰壶球的时候，小冰壶之间为什么会互相穿过去？」
#  根因：小壶是 contact_prop，不在 main.balls 里；球对球解算看不见它，
#        扫掠里也只遍历 world.balls —— 两只壶互相不认识。
#
#    godot --headless --path <项目> --script "res://_工具/仿真_双冰壶.gd"
# ═══════════════════════════════════════════════════════════════

const CURLING := preload("res://balls/curling.gd")
const SANDBOX := "user://_仿真_双冰壶_roster.json"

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


func _mk(team_i: int):
	var c = CURLING.new()
	c.world = main
	c.team = team_i
	c.alive = true
	c.travel_speed = 0.0
	c.small_initial_speed = 0.0
	return c


func _run() -> void:
	await process_frame
	main._recalc_layout()

	var c1 = _mk(1)
	var c2 = _mk(2)
	main.balls = [c1, c2]
	main.next_seed = 7
	main.start_battle()
	await process_frame

	var s1 = c1.stone_ref.get_ref() if c1.stone_ref != null else null
	var s2 = c2.stone_ref.get_ref() if c2.stone_ref != null else null
	_ok(s1 != null and s2 != null, "两个冰壶球各有一只小壶（%s / %s）" % [s1, s2])
	if s1 == null or s2 == null:
		print("──── %d ✅ / %d ❌ ────" % [ok_n, bad_n])
		quit(1)
		return
	_ok(s1 != s2, "两只小壶不是同一个对象")
	_ok(main.contact_props.size() >= 2, "两只壶都挂进了 contact_props（%d）" % main.contact_props.size())

	# 把两颗大壶挪开，别掺和
	c1.pos = Vector2(60.0, 60.0)
	c1.vel = Vector2.ZERO
	c2.pos = Vector2(760.0, 760.0)
	c2.vel = Vector2.ZERO

	var need: float = s1.radius + s2.radius
	var mid := Vector2(410.0, 410.0)

	# ═══════════ ① 相向对撞：不许穿过去 ═══════════
	print("\n[①] 两只小壶相向对撞")
	s1.pos = mid + Vector2(-100.0, 0.0)
	s1.vel = Vector2(600.0, 0.0)
	s2.pos = mid + Vector2(100.0, 0.0)
	s2.vel = Vector2(-600.0, 0.0)
	var min_d := 9999.0
	var crossed := false
	for _i in 40:
		main._physics_process(1.0 / 60.0)
		if s1.pos.x > s2.pos.x:
			crossed = true
		min_d = minf(min_d, s1.pos.distance_to(s2.pos))
	_ok(not crossed, "没有互相穿过去（一直保持前后次序）")
	_ok(min_d >= need - 2.0, "最近距离 %.1f ≥ %.1f（两只壶心贴着就停）" % [min_d, need])
	_ok(s1.vel.x < 0.0 and s2.vel.x > 0.0,
		"撞完各自弹回（v1=%+.0f / v2=%+.0f）" % [s1.vel.x, s2.vel.x])
	_ok(absf(s1.vel.length() - 600.0) < 30.0 and absf(s2.vel.length() - 600.0) < 30.0,
		"等质量弹性：速率保持（%.0f / %.0f）" % [s1.vel.length(), s2.vel.length()])
	_ok(s1.pos.distance_to(s2.pos) >= need - 1.0, "撞完没有黏在一起（距 %.1f）" % s1.pos.distance_to(s2.pos))

	# ═══════════ ② 一快一慢同向追尾 ═══════════
	print("\n[②] 快壶追尾慢壶")
	s1.pos = mid + Vector2(-120.0, 60.0)
	s1.vel = Vector2(900.0, 0.0)
	s2.pos = mid + Vector2(0.0, 60.0)
	s2.vel = Vector2(100.0, 0.0)
	var min_d2 := 9999.0
	for _i in 15:
		main._physics_process(1.0 / 60.0)
		min_d2 = minf(min_d2, s1.pos.distance_to(s2.pos))
	_ok(min_d2 >= need - 2.0, "追尾也不许叠进去（最近 %.1f）" % min_d2)
	_ok(s2.vel.x > s1.vel.x, "前面的被撞快了（v1=%.0f / v2=%.0f）" % [s1.vel.x, s2.vel.x])
	_ok(absf(s1.vel.x - 100.0) < 80.0 and absf(s2.vel.x - 900.0) < 80.0,
		"等质量交换：900/100 → 100/900（实 %.0f / %.0f）" % [s1.vel.x, s2.vel.x])

	# ═══════════ ③ 开局就重叠：要分开 ═══════════
	print("\n[③] 两只壶出生就叠在一起")
	s1.pos = mid
	s1.vel = Vector2.ZERO
	s2.pos = mid + Vector2(10.0, 0.0)
	s2.vel = Vector2.ZERO
	for _i in 30:
		main._physics_process(1.0 / 60.0)
	_ok(s1.pos.distance_to(s2.pos) >= need - 1.0,
		"叠在一起会被拆开（距 %.1f）" % s1.pos.distance_to(s2.pos))

	# ═══════════ ④ 撞到墙角也要分开，不许被推进墙里 ═══════════
	print("\n[④] 贴角重叠")
	var pad: float = s1.radius
	s1.pos = Vector2(pad, pad)
	s1.vel = Vector2.ZERO
	s2.pos = Vector2(pad + 8.0, pad + 2.0)
	s2.vel = Vector2.ZERO
	for _i in 30:
		main._physics_process(1.0 / 60.0)
	_ok(s1.pos.x >= pad - 0.5 and s1.pos.y >= pad - 0.5 and s2.pos.x >= pad - 0.5 and s2.pos.y >= pad - 0.5,
		"两只壶都没被推进墙外（%.1f,%.1f / %.1f,%.1f）" % [s1.pos.x, s1.pos.y, s2.pos.x, s2.pos.y])
	_ok(s1.pos.distance_to(s2.pos) >= need - 1.0, "贴角也拆开了（距 %.1f）" % s1.pos.distance_to(s2.pos))

	print("\n──────── %d ✅ / %d ❌ ────────" % [ok_n, bad_n])
	quit(1 if bad_n > 0 else 0)
