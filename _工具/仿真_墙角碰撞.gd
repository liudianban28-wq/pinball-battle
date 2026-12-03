extends SceneTree

const BASE := preload("res://ball_base.gd")
const T := preload("res://_工具/测试取值.gd")
const STEEL := preload("res://balls/steel_coil.gd")
const SONIC := preload("res://balls/sonic.gd")
const MAMBA := preload("res://balls/mamba.gd")
const DT := 1.0 / 60.0
const EPS := 0.015

var main = null
var total := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	total += 1
	failed += int(not ok)
	print("%s %s" % ["PASS" if ok else "FAIL", label])


func _ball(at: Vector2, v: Vector2, m: float):
	var b = BASE.new()
	b.pos = at
	b.vel = v
	b.travel_speed = v.length()
	b.radius = 35.0
	b.mass = m
	b.contact_damage = 0.0
	return b


func _inside(b) -> bool:
	var pad := Vector2.ONE * float(b.radius)
	var lo: Vector2 = main.ARENA.position + pad - Vector2.ONE * EPS
	var hi: Vector2 = main.ARENA.end - pad + Vector2.ONE * EPS
	return b.pos.x >= lo.x and b.pos.y >= lo.y and b.pos.x <= hi.x and b.pos.y <= hi.y


func _mass_case() -> void:
	var a = _ball(Vector2(350, 400), Vector2(180, 0), 100.0)
	var b = _ball(Vector2(415, 400), Vector2(-120, 60), 10.0)
	var speed_a: float = a.vel.length()
	var speed_b: float = b.vel.length()
	var old_a: Vector2 = a.pos
	var old_b: Vector2 = b.pos
	main.balls = [a, b]
	main._solve_ball_contacts()
	# 独立计算法向结果：接近速度 300，质量比 10:1。
	var expected_b := Vector2(-120.0 + 2.0 * 300.0 * 100.0 / 110.0, 60.0).normalized()
	_check(a.vel.x > 0.0 and b.vel.normalized().dot(expected_b) > 0.9999, "重球延续去向，轻球按质量改变方向")
	_check(absf(b.pos.distance_to(old_b) / a.pos.distance_to(old_a) - 10.0) < 0.01, "无墙时仍按质量反比分摊位移")
	_check(absf(a.vel.length() - speed_a) < EPS and absf(b.vel.length() - speed_b) < EPS, "碰撞当帧恢复两球各自固定速度，保留求出的方向")
	var next_pos: Vector2 = b.pos + b.vel * DT
	main._physics_process(DT)
	_check(b.pos.distance_to(next_pos) < EPS, "下一帧用固定速度积分，不偷偷走一帧变速")
	var c = _ball(Vector2(350, 400), Vector2(180, 0), 50.0)
	var d = _ball(Vector2(415, 400), Vector2.ZERO, 50.0)
	main.balls = [c, d]
	main._solve_ball_contacts()
	_check(c.vel.distance_to(Vector2(-180, 0)) < EPS, "弹性解为零向量时，移动球按固定速度规则离开接触面")
	for body in [a, b, c, d]:
		body.contacts_now.clear()
		body.contacts_prev.clear()


func _steel_case() -> void:
	print(T.info())
	for script in [SONIC, MAMBA]:
		for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
			var steel = T.spawn(STEEL)
			var b = T.spawn(script)
			steel.world = main
			b.world = main
			steel.on_spawn()
			b.on_spawn()
			# 钢卷用玩家半径及成长倍率，并摆在快长满、朝角落继续移动的阶段。
			steel.grow_t = steel.grow_time * 0.9
			steel.update(0.0)
			var edge: Vector2 = main.ARENA.get_center() + main.ARENA.size * corner * 0.5
			b.pos = edge - corner * float(b.radius)
			steel.pos = edge - corner * (maxf(float(steel.radius), float(b.radius)) + 1.0)
			steel.vel = corner.normalized() * float(steel.travel_speed)
			b.vel = Vector2.ZERO
			var steel_pos: Vector2 = steel.pos
			var target_pos: Vector2 = b.pos
			var steel_vel: Vector2 = steel.vel
			main.balls = [steel, b] if corner.x == corner.y else [b, steel]
			main._solve_ball_contacts()
			var tag := "%s %s" % [str(b.display_name), str(corner)]
			_check(_inside(steel) and _inside(b), tag + " 两球留在墙内")
			_check(steel.pos == steel_pos and b.pos == target_pos, tag + " 碰撞求解没有瞬移任何一方")
			_check(steel.vel.dot(corner) < 0.0 and absf(steel.vel.length() - steel_vel.length()) < EPS, tag + " 钢卷向场内改道，固定速度不变")
			b.hp = 10000.0
			steel.hp = 10000.0
			main._physics_process(DT)
			_check(b.pos.distance_to(target_pos) <= b.speed_now() * DT + EPS and steel.pos.distance_to(steel_pos) <= steel_vel.length() * DT + EPS, tag + " 反弹下一帧没有异常位移")
			var contained := true
			for _frame in range(89):
				main._physics_process(DT)
				if not _inside(steel) or not _inside(b):
					contained = false
					break
			_check(contained, tag + " 后续无出界")
			steel.world = null
			b.world = null
			steel.contacts_now.clear()
			steel.contacts_prev.clear()
			b.contacts_now.clear()
			b.contacts_prev.clear()
			main.balls.clear()


func _wall_case() -> void:
	var a = _ball(Vector2(103, 400), Vector2(-180, 60), 300.0)
	var b = _ball(Vector2(35, 400), Vector2.ZERO, 30.0)
	main.balls = [a, b]
	var p: Vector2 = a.pos
	main._solve_ball_contacts()
	_check(a.pos == p and b.pos == Vector2(35, 400), "普通重球推不动贴墙球时也不移动任一方")
	_check(a.vel.distance_to(Vector2(180, 60)) < EPS and b.vel == Vector2.ZERO, "贴墙反推只翻转施压球的法向速度")
	# 从尚未碰上的位置走进来，验证真实帧里的反向时机和最大位移。
	a.pos = Vector2(107, 400)
	a.vel = Vector2(-180, 60)
	a.contacts_prev.clear()
	b.contacts_prev.clear()
	var before: Vector2 = a.pos
	main._physics_process(DT)
	_check(a.vel.x > 0.0 and a.pos.distance_to(before) <= a.travel_speed * DT + EPS and b.pos == Vector2(35, 400), "真实物理帧：一撞到贴墙球就掉头，双方不跳位置")
	a.infinite_mass = true
	a.pos = Vector2(400, 400)
	a.vel = Vector2(180, 60)
	b.pos = Vector2(468, 400)
	main._solve_ball_contacts()
	_check(a.pos == Vector2(400, 400) and a.vel == Vector2(180, 60), "空旷处无限质量仍然不让路")
	for body in [a, b]:
		body.contacts_now.clear()
		body.contacts_prev.clear()


func _packed_case() -> void:
	main.ARENA = Rect2(40, 80, 400, 400)
	var a = _ball(Vector2(240, 280), Vector2.ZERO, 300.0)
	var b = _ball(Vector2(240, 280), Vector2.ZERO, 10.0)
	a.radius = 198.0
	b.radius = 198.0
	main.balls = [a, b]
	main._solve_ball_contacts()
	_check(_inside(a) and _inside(b), "场地根本放不下两个球时宁可重叠，也不强行推出边框")
	_check(a.pos.is_finite() and b.pos.is_finite(), "球心完全重合时求解不产生 NaN")
	main.ARENA = Rect2(0, 0, 820, 820)
	a.radius = 410.0
	a.vel = Vector2(300, 0)
	a.pos = Vector2(417, 410)
	main._bounce_walls(a)
	_check(a.pos.is_equal_approx(Vector2(410, 410)) and a.vel.is_equal_approx(Vector2(300, 0)), "恰好塞满场地时居中，不制造重复反弹")


func _run() -> void:
	# 只实例化，不进入场景树，不触发读写阵容或创建 UI。
	main = load("res://main.tscn").instantiate()
	main.state = "battle"
	main.time_limit = 0.0
	main.wall_jitter = 0.0
	main.rec_on = false
	_mass_case()
	_steel_case()
	_wall_case()
	_packed_case()
	main.balls.clear()
	main.free()
	print("RESULT %d/%d passed" % [total - failed, total])
	quit(1 if failed else 0)
