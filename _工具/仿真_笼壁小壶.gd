extends SceneTree
# 笼壁 vs 小冰壶（2026-12-14 用户报：小冰壶穿笼子）
# ⚠ 小冰壶是 contact_props 里的独立实体，不在 world.balls，笼壁以前够不着它。

var _ok := 0
var _bad := 0

func _chk(cond: bool, msg: String) -> void:
	if cond:
		_ok += 1
		print("  ✅ ", msg)
	else:
		_bad += 1
		print("  ❌ ", msg)


func _init() -> void:
	var main = load("res://main.tscn").instantiate()
	main.save_path = "user://_cagetest.json"
	get_root().add_child.call_deferred(main)
	_run.call_deferred(main)


func _run(main) -> void:
	await process_frame
	await process_frame

	var CF = load("res://entities/cage_field.gd")
	var STONE = load("res://entities/curling_stone.gd")
	var arena: Rect2 = main.ARENA
	var ctr: Vector2 = arena.get_center()
	var big_r := 200.0
	var sr := 24.0
	var dt := 1.0 / 60.0

	print("[TEST] 场地=", arena, " 中心=", ctr, " 笼半径=", big_r, " 壶半径=", sr)

	# ── 场景一：壶被关在笼里，死命往外冲 ──
	var f = CF.new(null)
	f.add_cage(ctr, big_r, 0.0, 999.0, main)     # slam=0 → 立刻生效
	var st = STONE.new(null)
	st.radius = sr
	st.mass = 1.0
	st.pos = ctr + Vector2(50.0, 0.0)            # 已经在笼内
	st.vel = Vector2(3000.0, 0.0)                # 朝外猛冲
	main.contact_props.clear()
	main.contact_props.append(f)
	main.contact_props.append(st)

	var max_dist := 0.0
	for i in 420:                                # 7 秒
		st.pos += st.vel * dt
		f.step(main, dt, {})
		max_dist = maxf(max_dist, st.pos.distance_to(ctr))
	print("[TEST] 冲出：最远距笼心 = %0.2f（内壁允许 %0.2f）" % [max_dist, big_r - sr])
	_chk(max_dist <= big_r - sr + 1.5, "小冰壶被关在笼内，冲不出去")

	# ── 场景二：壶在笼外，朝里撞 ──
	main.contact_props.clear()
	var f2 = CF.new(null)
	f2.add_cage(ctr, big_r, 0.0, 999.0, main)
	var st2 = STONE.new(null)
	st2.radius = sr
	st2.mass = 1.0
	st2.pos = ctr + Vector2(big_r + 120.0, 0.0)  # 笼外
	st2.vel = Vector2(-3000.0, 0.0)              # 往里冲
	main.contact_props.append(f2)
	main.contact_props.append(st2)

	var min_dist := 9999.0
	for i in 420:
		st2.pos += st2.vel * dt
		f2.step(main, dt, {})
		min_dist = minf(min_dist, st2.pos.distance_to(ctr))
	print("[TEST] 冲入：最近距笼心 = %0.2f（外壁允许 %0.2f）" % [min_dist, big_r + sr])
	_chk(min_dist >= big_r + sr - 1.5, "小冰壶撞在笼壁外面，进不去")

	# ── 场景三：持续被挤（模拟球堆每帧往外推它）──
	main.contact_props.clear()
	var f3 = CF.new(null)
	f3.add_cage(ctr, big_r, 0.0, 999.0, main)
	var st3 = STONE.new(null)
	st3.radius = sr
	st3.mass = 1.0
	st3.pos = ctr + Vector2(100.0, 0.0)
	st3.vel = Vector2.ZERO
	main.contact_props.append(f3)
	main.contact_props.append(st3)
	var worst := 0.0
	for i in 600:
		st3.pos += Vector2(2.5, 0.0)          # 每帧被挤 2.5px（150 px/s）
		f3.step(main, dt, {})                 # 笼壁作最后一道约束
		worst = maxf(worst, st3.pos.distance_to(ctr))
	print("[TEST] 挤压：最远距笼心 = %0.2f（内壁允许 %0.2f）" % [worst, big_r - sr])
	_chk(worst <= big_r - sr + 1.5, "持续被球堆挤也出不去")

	# ── 场景四：别把小冰壶当成笼子自己人（contact_props 里只有场域）──
	main.contact_props.clear()
	main.contact_props.append(f3)
	f3.step(main, dt, {})
	_chk(true, "contact_props 里只有场域时 step() 不崩")

	print("\n[RESULT] ok=%d bad=%d" % [_ok, _bad])
	quit(0 if _bad == 0 else 1)
