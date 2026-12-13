extends SceneTree

# ═══════════════════════════════════════════════════════════════
#  曼巴肘击 · 撞囚笼壁自检（2026-12-11 用户报「粘在笼壁上而不是反弹」）
#
#    godot --headless --path <项目> --script "res://_工具/仿真_曼巴撞笼.gd"
#
#  背景：曼巴的击退【不是物理】—— 每帧自己算 want = tgt.pos + _hit_dir*step
#        然后直接 tgt.pos = want，球身上的 vel 没人看。所以笼壁那套「反弹 b.vel」
#        对它完全无效，下一帧 _hit_dir 又把它拱回墙里 → 看着就是粘住。
#        修法：cage_field.block_shove(from, want, pad, dir) 把位移和方向一起修。
#
#  ⚠ 用沙盘存档，真名单一个字节都不碰；跑完删掉本次产生的回放。
# ═══════════════════════════════════════════════════════════════

const FIELD := preload("res://entities/cage_field.gd")
const CAGE := preload("res://balls/cage.gd")
const SANDBOX := "user://_仿真_曼巴撞笼_roster.json"

var main = null
var mm = null            # 曼巴（team 1，负责肘）
var tg = null            # 木桩（team 2，被肘）
var cage_owner = null    # 笼子球主（只借它的参数，不进场）
var fld = null           # 笼子阵地

var ok_n := 0
var bad_n := 0
var _replays_before := {}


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
	main.save_path = SANDBOX          # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _snap_replays() -> void:
	var d := DirAccess.open("user://replays")
	if d == null:
		return
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if not d.current_is_dir():
			_replays_before[f] = true
		f = d.get_next()
	d.list_dir_end()


func _clean_replays() -> void:
	var d := DirAccess.open("user://replays")
	if d == null:
		return
	var kill: Array = []
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if not d.current_is_dir() and not _replays_before.has(f):
			kill.append(f)
		f = d.get_next()
	d.list_dir_end()
	for ff in kill:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://replays/" + str(ff)))


func _plain(at: Vector2, team_i: int, h := 4000.0):
	var b = load("res://ball_base.gd").new()
	b.world = main
	b.pos = at
	b.team = team_i
	b.radius = 50.0
	b.hp = h
	b.max_hp = h
	b.mass = 50.0
	b.travel_speed = 0.0
	b.contact_damage = 0.0
	b.alive = true
	return b


# 摆一场：曼巴在左，木桩在指定位置；笼子由 _add_cage() 另加
func _setup(tg_at: Vector2, mm_at: Vector2) -> void:
	mm = load("res://balls/mamba.gd").new()
	mm.world = main
	mm.team = 1
	mm.travel_speed = 0.0
	mm.on_spawn()
	mm.alive = true
	mm.hp = mm.max_hp

	tg = _plain(tg_at, 2)
	tg.on_spawn()

	main.balls = [mm, tg]
	main.next_seed = 7
	main.start_battle()

	# start_battle 会重新摆位，上面这套得再盖一次
	mm.pos = mm_at
	mm.vel = Vector2.ZERO
	mm.travel_speed = 0.0
	mm._charges = 0
	mm._charge_t = 0.0
	mm._hit = null
	mm._hit_left = 0.0
	mm.silence_t = 0.0
	mm.elbow_damage = 0.0        # 只留「撞笼壁」的伤害，断言才干净
	mm.ball_damage = 0.0
	mm.wall_damage = 6.0

	tg.pos = tg_at
	tg.vel = Vector2.ZERO
	tg.travel_speed = 0.0
	tg.hp = tg.max_hp

	# 笼子阵地：球主不进场（它没有 field_ref 需求，只提供参数）
	cage_owner = CAGE.new()
	cage_owner.world = main
	cage_owner.team = 1
	cage_owner.travel_speed = 0.0
	cage_owner.alive = true
	fld = FIELD.new(cage_owner)
	main.contact_props.clear()
	main.contact_props.append(fld)


func _add_cage(at: Vector2, r: float) -> void:
	fld.cages.clear()
	fld.add_cage(at, r, 0.0, 999.0, main)
	# 砸落动画时长写成 0，但 age 得先跨过 slam 才算「墙已经立住」
	for cg in fld.cages:
		cg["age"] = 1.0


func _elbow() -> void:
	mm._elbow(tg)


func _tick(n: int) -> void:
	for _i in n:
		main._physics_process(1.0 / 60.0)


func _run() -> void:
	await process_frame
	main._recalc_layout()
	_snap_replays()

	# 场地 820×820；球半径：曼巴 54 / 木桩 50；笼子 pad 用 collision_radius() = 50
	var c := Vector2(500.0, 410.0)
	var R := 160.0
	var outer: float = R + 50.0          # 从外面撞：球心最近到 210
	var inner: float = R - 50.0          # 从里面撞：球心最远到 110

	# ═══════════ ① 从笼外被肘进去：要撞墙反弹，不许粘 ═══════════
	print("\n[①] 笼外的球被肘向笼壁 → 反弹，不粘住")
	_setup(Vector2(200.0, 410.0), Vector2(120.0, 410.0))
	_add_cage(c, R)
	_elbow()
	_tick(2)
	_ok(tg.pos.x > 200.5, "肘出去往笼子方向飞了（x=%.1f）" % tg.pos.x)

	# 逐帧记录：撞墙前 x 必须 ≤ 290（球心），撞完方向得翻过来
	var max_x: float = tg.pos.x
	var stuck_frames := 0
	var dir_flipped := false
	var prev_x: float = tg.pos.x
	var went_left_of_250 := false
	for i in 120:
		_tick(1)
		max_x = maxf(max_x, tg.pos.x)
		# 方向翻转：从「往右走」变成「往左走」
		if prev_x > 250.0 and tg.pos.x < prev_x - 0.5 and mm._hit_dir.x < -0.01:
			dir_flipped = true
		if tg.pos.x < 250.0:
			went_left_of_250 = true
		# 「粘住」的判据：贴着墙（x ≥ 289）而且几乎不位移
		if tg.pos.x >= 288.0 and absf(tg.pos.x - prev_x) < 0.02:
			stuck_frames += 1
		prev_x = tg.pos.x

	_ok(max_x <= 290.6, "从没穿过笼壁：球心最远 x=%.1f（上限 290.6）" % max_x)
	_ok(max_x >= 289.5, "确实贴到过笼壁（球心最远 x=%.1f，笼壁在 290.0）" % max_x)
	_ok(mm._hit_dir.x < -0.01 or dir_flipped, "撞完方向翻过来了（_hit_dir.x=%.2f）" % mm._hit_dir.x)
	_ok(dir_flipped, "撞完真的往回走了（不是原地不动）")
	_ok(went_left_of_250, "退开了至少 40px（「粘住」就不会有这个）")
	_ok(stuck_frames == 0, "贴着墙时每帧都在动（粘住帧 %d）" % stuck_frames)
	_ok(tg.hp < tg.max_hp, "撞笼壁扣了血（掉 %.1f）" % (tg.max_hp - tg.hp))

	# ═══════════ ② 被关在笼里的球：内壁挡它，不许推出去 ═══════════
	print("\n[②] 笼里的球被往外肘 → 撞内壁弹回来，出不去")
	_setup(Vector2(c.x + 40.0, 410.0), Vector2(140.0, 410.0))
	_add_cage(c, R)
	_ok(tg.pos.distance_to(c) < R, "开局目标就在笼子里（d=%.1f < %.0f）" % [tg.pos.distance_to(c), R])
	_elbow()
	var max_d := 0.0
	for i in 150:
		_tick(1)
		max_d = maxf(max_d, tg.pos.distance_to(c))
	_ok(max_d <= inner + 0.6, "离心最远 %.1f，没被推穿内壁（上限 %.1f）" % [max_d, inner])
	_ok(max_d >= inner - 2.0, "确实顶到了内壁（%.1f）" % max_d)

	# ═══════════ ③ 对照组：没有笼子就该飞过去 ═══════════
	print("\n[③] 对照组：把笼子撤了，同样一肘必须飞过 x=290")
	_setup(Vector2(200.0, 410.0), Vector2(120.0, 410.0))
	fld.cages.clear()
	_elbow()
	_tick(25)
	_ok(tg.pos.x > 400.0, "没笼子时飞过去了（x=%.1f）" % tg.pos.x)

	# ═══════════ ④ 直接量接口本身 ═══════════
	print("\n[④] block_shove 几何")
	var f2: Dictionary = fld.block_shove(Vector2(100.0, 410.0), Vector2(295.0, 410.0), 50.0, Vector2.RIGHT)
	_ok(not bool(f2["hit"]), "笼子已经清空 → 什么都不挡")
	_add_cage(c, R)
	var f3: Dictionary = fld.block_shove(Vector2(200.0, 410.0), Vector2(295.0, 410.0), 50.0, Vector2.RIGHT)
	_ok(bool(f3["hit"]), "外面撞：拦住了")
	_ok(absf(Vector2(f3["pos"]).distance_to(c) - outer) < 0.6, "停在 R+pad（d=%.1f，要 %.0f）" % [Vector2(f3["pos"]).distance_to(c), outer])
	_ok(Vector2(f3["dir"]).x < -0.5, "方向被反射（dir.x=%.2f）" % Vector2(f3["dir"]).x)
	var f4: Dictionary = fld.block_shove(Vector2(c.x + 40.0, 410.0), Vector2(c.x + 300.0, 410.0), 50.0, Vector2.RIGHT)
	_ok(bool(f4["hit"]), "里面撞内壁：拦住了")
	_ok(absf(Vector2(f4["pos"]).distance_to(c) - inner) < 0.6, "停在 R-pad（d=%.1f，要 %.0f）" % [Vector2(f4["pos"]).distance_to(c), inner])
	var f5: Dictionary = fld.block_shove(Vector2(200.0, 410.0), Vector2(250.0, 410.0), 50.0, Vector2.RIGHT)
	_ok(not bool(f5["hit"]), "离墙还远 → 不拦（不乱改位置）")

	print("\n──────── %d ✅ / %d ❌ ────────" % [ok_n, bad_n])
	_clean_replays()
	quit(1 if bad_n > 0 else 0)
