extends SceneTree

# 命中半径的专项检查（临时工具）
#   复现并锁住 2026-12-11 用户报的 bug：龙卷强化时身体缩一半，
#   但精灵的箭还按整个 radius 判定。
#   godot --headless --path <项目> --script "res://_工具/仿真_命中半径.gd"

const ELF := preload("res://balls/elf.gd")
const TORNADO := preload("res://balls/tornado.gd")
const STONE := preload("res://balls/stone.gd")

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_验命中半径_roster.json"    # ⚠ add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _ok(cond: bool, msg: String) -> void:
	print(("  ✅ " if cond else "  ❌ ") + msg)


func _run() -> void:
	await process_frame

	var e = ELF.new()
	e.team = 1
	var t = TORNADO.new()
	t.team = 2
	t.max_hp = 9999.0
	t.hp = 9999.0
	t.travel_speed = 0.0
	var s = STONE.new()
	s.team = 2
	s.max_hp = 9999.0
	s.hp = 9999.0
	s.travel_speed = 0.0
	main.balls = [e, t, s]
	main.start_battle()
	await process_frame

	var side: float = main.ARENA.size.x
	e.pos = Vector2(side * 0.20, side * 0.20)
	e.travel_speed = 0.0
	t.pos = Vector2(side * 0.60, side * 0.60)
	s.pos = Vector2(side * 0.85, side * 0.85)

	# ① 平时：命中圈就是 radius
	_ok(absf(t.hit_radius() - t.radius) < 0.001,
		"平时命中圈 = radius（%.1f）" % t.hit_radius())

	# ② 强化：命中圈缩到一半，跟画出来的一致
	t.phase = TORNADO.Phase.VORTEX
	t.phase_t = 0.0
	_ok(absf(t.hit_radius() - t.radius * 0.5) < 0.001,
		"强化期命中圈缩一半：%.1f → %.1f" % [t.radius, t.hit_radius()])

	# ③ 精灵的箭：从旧半径以内、新半径以外飞过 → 必须打不到
	#    取 0.75 × radius（旧判定范围内、新判定范围外）
	var mid: float = t.radius * 0.75
	var at: Vector2 = t.pos + Vector2(mid, 0.0)
	var hit = e._hit_at(at, e.bolt_radius)
	_ok(hit != t, "箭擦过「缩小后」的空壳（距球心 %.1f）打不到它：%s" % [mid, "没打到" if hit != t else "打到了"])

	# ④ 缩进新半径以内 → 照样打得到
	var inner: Vector2 = t.pos + Vector2(t.radius * 0.35, 0.0)
	var hit2 = e._hit_at(inner, e.bolt_radius)
	_ok(hit2 == t, "箭打进真正的身体（距球心 %.1f）打得中" % (t.radius * 0.35))

	# ⑤ 退出强化 → 判定恢复
	t.phase = TORNADO.Phase.NORMAL
	var at3: Vector2 = t.pos + Vector2(t.radius * 0.75, 0.0)
	_ok(e._hit_at(at3, e.bolt_radius) == t, "退出强化后同一个位置又能打中（判定复原）")

	# ⑥ 别的球也一样：石头球的巨石判定也走 hit_radius
	#   ⚠ 边界要按【石半径 + 目标命中圈】算，别拿裸 0.75r 试 —— 巨石自己也有半径
	t.phase = TORNADO.Phase.VORTEX
	var st = STONE.new()
	st.team = 1
	st.world = main
	var rr: float = st.rock_radius()
	var miss_at: Vector2 = t.pos + Vector2(rr + t.hit_radius() + 6.0, 0.0)
	var hit_at: Vector2 = t.pos + Vector2(rr + t.hit_radius() - 4.0, 0.0)
	_ok(st._rock_hit(miss_at) != t, "巨石擦过缩小后的外圈（距球心 %.1f）打不到" % miss_at.distance_to(t.pos))
	_ok(st._rock_hit(hit_at) == t, "巨石压进缩小后的身体（距球心 %.1f）打得中" % hit_at.distance_to(t.pos))

	print("[命中半径] 结束")
	quit()
