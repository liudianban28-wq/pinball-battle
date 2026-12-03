extends SceneTree

const BASE := preload("res://ball_base.gd")
const STEEL := preload("res://balls/steel_coil.gd")
const DT := 1.0 / 60.0
var main
var total := 0
var failed := 0


class Probe extends "res://ball_base.gd":
	var callbacks := 0
	func on_contact(other) -> void:
		callbacks += 1
		super.on_contact(other)


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	total += 1
	failed += int(not ok)
	print("%s %s" % ["PASS" if ok else "FAIL", label])


func _place(b, x: float, vx: float) -> void:
	b.world = main
	b.radius = 30.0
	b.pos = Vector2(x, 400)
	b.vel = Vector2(vx, 0)
	b.travel_speed = absf(vx)
	b.contacts_now.clear()
	b.contacts_prev.clear()


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	main.state = "battle"
	main.ARENA = Rect2(0, 0, 2000, 820)
	main.time_limit = 0.0
	main.rec_on = false
	var fast := Probe.new()
	var slow := Probe.new()
	var third := Probe.new()
	fast.mass = 100.0
	fast.contact_damage = 3.0
	fast.contact_decay_immune = true  # 以最容易刷伤害的口径检验。
	slow.contact_damage = 2.0
	third.contact_damage = 0.0
	_place(fast, 300.0, 450.0)
	_place(slow, 360.0, 250.0)
	_place(third, 1200.0, 250.0)
	main.balls = [fast, slow, third]
	for _i in range(55):
		main._physics_process(DT)
	_check(fast.callbacks > 4 and slow.callbacks == fast.callbacks, "真实物理帧中反复接触，技能回调没有被追尾锁拦下")
	_check(is_equal_approx(slow.hp, slow.max_hp - 3.0) and is_equal_approx(fast.hp, fast.max_hp - 2.0), "同一轮重复追尾只结算一次双向本体伤害，免衰减也不能刷")
	_check(fast.vel.is_equal_approx(Vector2(450, 0)) and slow.vel.is_equal_approx(Vector2(250, 0)), "追尾限制不改变运动方向或速率")
	_place(fast, 400.0, 450.0)
	_place(slow, 460.0, 250.0)
	_place(third, 401.0, -250.0)
	main._collide(fast, third)
	_check(third.hp < third.max_hp, "同一时刻撞第三颗球仍然计伤")
	_place(third, 1500.0, 250.0)
	_place(fast, 300.0, 450.0)
	_place(slow, 389.0, 250.0)
	main._solve_ball_contacts()
	_place(slow, 359.0, 250.0)
	var hp0: float = slow.hp
	main._collide(fast, slow)
	_check(slow.hp < hp0, "球面实际拉开超过阈值后，从同侧再追上可以重新计伤")
	_place(fast, 418.0, -450.0)
	_place(slow, 359.0, 250.0)
	hp0 = slow.hp
	main._collide(fast, slow)
	_check(slow.hp < hp0, "从另一侧迎面撞仍然计伤")
	var steel = STEEL.new()
	var target = BASE.new()
	_place(steel, 300.0, 450.0)
	_place(target, 359.0, 250.0)
	hp0 = target.hp
	main._collide(steel, target)
	_place(steel, 300.0, 450.0)
	_place(target, 359.0, 250.0)
	main._collide(steel, target)
	_check(is_equal_approx(target.hp, hp0 - steel.contact_damage), "钢卷免伤害衰减也不能重复结算同一轮追尾")
	for b in [fast, slow, third, steel, target]:
		b.contacts_now.clear()
		b.contacts_prev.clear()
	main.balls.clear()
	main.free()
	print("RESULT %d/%d passed" % [total - failed, total])
	quit(1 if failed else 0)
