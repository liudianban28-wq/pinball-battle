extends SceneTree

# ═══════════════════════════════════════════════════════════════
#  圣剑球 · 二阶段剑招自检
#    用户 2026-12-12：「进入第二阶段，可以用剑刺或者挥砍，比第一阶段的弱一些，
#                      额外弄个参数组让我调；再圣剑下砸的时间里不可用剑挥砍或者刺」
#
#    godot --headless --path <项目> --script "res://_工具/仿真_圣剑二阶段.gd"
#  ⚠ 沙盘存档，真名单不碰
# ═══════════════════════════════════════════════════════════════

const SWORD := preload("res://balls/sword.gd")
const SANDBOX := "user://_仿真_圣剑_roster.json"

var main = null
var sw = null
var tg = null          # 正前方最近的靶子
var side = null        # 侧边的靶子（不该被直线刺到）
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


func _plain(at: Vector2, team_i: int):
	var b = load("res://ball_base.gd").new()
	b.world = main
	b.pos = at
	b.team = team_i
	b.radius = 50.0
	b.mass = 50.0
	b.hp = 9000.0
	b.max_hp = 9000.0
	b.travel_speed = 0.0
	b.contact_damage = 0.0
	b.alive = true
	return b


func _reset_state() -> void:
	sw.pos = Vector2(300.0, 400.0)
	sw.vel = Vector2.ZERO
	sw.travel_speed = 0.0
	sw.slashes.clear()
	sw.thrusts.clear()
	sw.sky_pending = false
	sw.sky_drop = -1.0
	sw.sky_hit_done = false
	sw.swing_count = 0
	tg.pos = Vector2(400.0, 400.0)
	tg.hp = tg.max_hp
	side.pos = Vector2(300.0, 560.0)      # 正侧方：跟剑的方向垂直
	side.hp = side.max_hp


func _run() -> void:
	await process_frame
	main._recalc_layout()

	sw = SWORD.new()
	sw.world = main
	sw.team = 1
	sw.alive = true
	tg = _plain(Vector2(500.0, 400.0), 2)
	side = _plain(Vector2(300.0, 560.0), 2)
	main.balls = [sw, tg, side]
	main.next_seed = 3
	main.start_battle()
	await process_frame

	sw.sky_every = 0.0          # 先不插天降，单测剑招
	sw.sky_root_time = 0.0
	sw._enter_phase2()

	# ═══════════ ① 参数组 ═══════════
	print("\n[①] 参数组「二阶段剑招」")
	var keys := {}
	for d in sw.param_defs():
		if String(d.get("group", "")) == "二阶段剑招":
			keys[String(d["key"])] = true
	var want := ["p2_swing_range", "p2_swing_damage", "p2_swing_deg",
		"poke_chance", "poke_damage", "poke_range", "poke_width", "poke_time"]
	var miss: Array = []
	for k in want:
		if not keys.has(k):
			miss.append(k)
	_ok(miss.is_empty(), "组里有全部 8 项（缺：%s）" % str(miss))

	# ═══════════ ② 剑刺 ═══════════
	print("\n[②] poke_chance = 1 → 出手都是刺")
	_reset_state()
	sw.poke_chance = 1.0
	sw.poke_damage = 2.2
	sw.poke_range = 260.0
	sw.poke_width = 24.0
	sw._fire()
	_ok(sw.thrusts.size() == 1 and sw.slashes.is_empty(), "出的是刺，不是挥砍")
	_ok(absf((tg.max_hp - tg.hp) - 2.2) < 0.01, "正前方打死 %.2f 血（该 2.20）" % (tg.max_hp - tg.hp))
	_ok(absf(side.hp - side.max_hp) < 0.01, "侧边那颗一滴血都不掉（直线判定，不是扇形）")
	_ok(sw.thrusts.size() == 1 and absf(float(sw.thrusts[0]["len"]) - 260.0) < 0.01,
		"残影长度 = poke_range（%.0f）" % float(sw.thrusts[0]["len"]))

	# 刺多深：超出范围就打不到
	_reset_state()
	tg.pos = Vector2(300.0 + 400.0, 400.0)      # 400 > poke_range 260 + 半径 50
	side.pos = Vector2(60.0, 60.0)              # 侧靶也挪远，别让它替 tg 挨这一下
	sw._fire()
	_ok(absf(tg.hp - tg.max_hp) < 0.01, "400px 外刺不到（够不到就是够不到）")
	_reset_state()
	sw.poke_chance = 1.0
	tg.pos = Vector2(300.0 + 300.0, 400.0)      # 300 < 260 + 50
	side.pos = Vector2(60.0, 60.0)
	sw._fire()
	_ok(absf((tg.max_hp - tg.hp) - sw.poke_damage) < 0.01,
		"300px 处刺得到（掉 %.2f）" % (tg.max_hp - tg.hp))

	# ═══════════ ③ 二阶段挥砍（弱化）═══════════
	print("\n[③] poke_chance = 0 → 挥砍，且比一阶段弱")
	_reset_state()
	sw.poke_chance = 0.0
	sw.p2_swing_damage = 1.8
	sw.p2_swing_range = 210.0
	sw.p2_swing_deg = 110.0
	sw._fire()
	_ok(sw.slashes.size() == 1 and sw.thrusts.is_empty(), "出的是挥砍，不是刺")
	_ok(absf((tg.max_hp - tg.hp) - 1.8) < 0.01, "正前方掉 %.2f 血（该 1.80）" % (tg.max_hp - tg.hp))
	_ok(sw.p2_swing_damage < sw.swing_damage, "二阶段挥砍 (%0.1f) 比一阶段 (%0.1f) 弱" % [sw.p2_swing_damage, sw.swing_damage])
	var sl: Dictionary = sw.slashes[0]
	_ok(absf(float(sl["range"]) - 210.0) < 0.01 and absf(float(sl["deg"]) - 110.0) < 0.01,
		"残影用的是二阶段自己的范围/张角（%.0f / %.0f）" % [float(sl["range"]), float(sl["deg"])])

	# 一阶段还是原来的强度
	print("\n[④] 一阶段不受影响")
	_reset_state()
	sw.phase = sw.Phase.SWING
	sw._swing()
	_ok(absf((tg.max_hp - tg.hp) - sw.swing_damage) < 0.01,
		"一阶段挥剑伤害还是 %.1f（实 %.2f）" % [sw.swing_damage, tg.max_hp - tg.hp])
	_ok(absf(float(sw.slashes[0]["range"]) - sw.swing_range) < 0.01, "一阶段残影范围还是 swing_range")

	# ═══════════ ⑤ 下砸期间封招 ═══════════
	print("\n[⑤] 巨剑蓄力 / 下落期间不许挥砍也不许刺")
	sw._enter_phase2()
	sw.sky_every = 1.0
	sw.poke_chance = 1.0
	# ⑤-1 蓄力中
	_reset_state()
	sw.sky_every = 1.0
	sw.sky_pending = true
	sw.sky_t = 0.0
	sw.swing_count = 0
	sw._fire()
	_ok(sw.slashes.is_empty() and sw.thrusts.is_empty(),
		"蓄力中出手被作废（挥砍 %d / 刺 %d）" % [sw.slashes.size(), sw.thrusts.size()])
	# ⑤-2 下落中
	_reset_state()
	sw.sky_every = 1.0
	sw.sky_drop = 0.4
	sw.swing_count = 0
	sw._fire()
	_ok(sw.slashes.is_empty() and sw.thrusts.is_empty(),
		"下落中出手也被作废（挥砍 %d / 刺 %d）" % [sw.slashes.size(), sw.thrusts.size()])

	# ═══════════ ⑥ 不砸的时候（sky_every = 0）能正常出招 ═══════════
	print("\n[⑥] sky_every = 0 时二阶段照样能挥砍/刺")
	_reset_state()
	sw.sky_every = 0.0
	sw.poke_chance = 0.0
	sw._fire()
	_ok(sw.slashes.size() == 1, "没被误封（挥砍 %d）" % sw.slashes.size())

	# ═══════════ ⑦ poke_chance = 0.5 真的两种都出 ═══════════
	print("\n[⑦] 50% 混合：够多次出手里两种都出现")
	_reset_state()
	sw.poke_chance = 0.5
	var has_poke := false
	var has_slash := false
	for _i in 40:
		sw.thrusts.clear()
		sw.slashes.clear()
		sw.swing_count = 0
		sw.sky_every = 0.0
		sw._fire()
		if not sw.thrusts.is_empty():
			has_poke = true
		if not sw.slashes.is_empty():
			has_slash = true
		_reset_state()
		sw.poke_chance = 0.5
	_ok(has_poke and has_slash, "40 次里挥砍和刺都出现过（刺 %s / 砍 %s）" % [has_poke, has_slash])

	# ═══════════ ⑧ 近战有目标 → 剑法；够不着 → 砸地 ═══════════
	#   用户 2026-12-12：「二阶段只会下砸，判定改为近战没有目标才蓄力下砸，有目标则二阶段剑法」
	print("\n[⑧] 身边有人出剑法，身边没人砸地")
	sw._enter_phase2()

	# ⑧-1 有人（100px 贴脸）→ 出刺，不砸地
	_reset_state()
	sw.sky_every = 1.0
	sw.poke_chance = 1.0
	sw._fire()
	_ok(sw.thrusts.size() == 1 and not sw.sky_pending,
		"贴脸有人 → 出剑刺（刺 %d / 举剑 %s）" % [sw.thrusts.size(), str(sw.sky_pending)])

	# ⑧-2 没人（700px 外）→ 举剑砸地，不出剑法
	_reset_state()
	sw.sky_every = 1.0
	sw.poke_chance = 1.0
	tg.pos = Vector2(1000.0, 400.0)       # 700px
	side.pos = Vector2(300.0, 800.0)      # 400px，也够不着
	sw._fire()
	_ok(sw.sky_pending and sw.slashes.is_empty() and sw.thrusts.is_empty(),
		"全都够不着 → 举剑砸地（举剑 %s / 挥 %d / 刺 %d）"
			% [str(sw.sky_pending), sw.slashes.size(), sw.thrusts.size()])
	_ok(sw.sky_target.distance_to(tg.pos) < 1.0, "砸的落点锁的是那颗远靶")

	# ⑧-3 没人 + 关掉砸地 → 这一手彻底空着（不空挥、不记发起）
	_reset_state()
	sw.sky_every = 0.0
	tg.pos = Vector2(1000.0, 400.0)
	side.pos = Vector2(300.0, 800.0)
	sw._fire()
	_ok(not sw.sky_pending and sw.slashes.is_empty() and sw.thrusts.is_empty(),
		"够不着又关了砸地 → 什么都不出（举剑 %s）" % str(sw.sky_pending))

	# ⑧-4 边界：300px。开着剑刺算「够得着」，关掉剑刺就该举剑
	_reset_state()
	sw.sky_every = 1.0
	sw.poke_chance = 1.0
	tg.pos = Vector2(600.0, 400.0)        # 300px（刺 260 + 半径 50 够得着）
	side.pos = Vector2(300.0, 800.0)
	sw._fire()
	_ok(sw.thrusts.size() == 1 and not sw.sky_pending,
		"300px + 有剑刺 → 判为有目标，先刺（刺 %d）" % sw.thrusts.size())
	_reset_state()
	sw.sky_every = 1.0
	sw.poke_chance = 0.0                  # 没有剑刺了，够到距离退回挥砍的 210
	tg.pos = Vector2(600.0, 400.0)
	side.pos = Vector2(300.0, 800.0)
	sw._fire()
	_ok(sw.sky_pending and sw.slashes.is_empty(),
		"300px + 没有剑刺 → 判为够不着，举剑（举剑 %s）" % str(sw.sky_pending))

	# ⑧-5 一阶段始终不出天降
	_reset_state()
	sw.phase = sw.Phase.SWING
	sw.sky_every = 1.0
	tg.pos = Vector2(1000.0, 400.0)
	side.pos = Vector2(300.0, 800.0)
	sw._fire()
	_ok(not sw.sky_pending and sw.slashes.size() == 1,
		"一阶段就算全场够不着也只会挥剑（挥 %d / 举剑 %s）"
			% [sw.slashes.size(), str(sw.sky_pending)])

	# ═══════════ ⑨ 挥砍 / 剑刺 各自的攻速 ═══════════
	#   用户 2026-12-13：「二阶段挥砍和刺的攻速要能单独设置」
	print("\n[⑨] 两种剑招的间隔能分开设")
	sw._enter_phase2()
	sw.sky_every = 0.0

	# ⑨-1 都不设 → 跟加速曲线
	_reset_state()
	sw.p2_swing_interval = 0.0
	sw.poke_interval = 0.0
	sw.poke_chance = 0.0
	sw._fire()
	var curve: float = sw._interval_now(maxf(sw.phase2_interval_base, 0.05),
		maxf(sw.phase2_interval_min, 0.02), sw.phase2_accel)
	_ok(absf(sw._current_interval() - curve) < 0.001,
		"两个都填 0 → 还是走加速曲线（%.2f）" % sw._current_interval())

	# ⑨-2 挥砍设 2.5 → 出完挥砍就等 2.5
	_reset_state()
	sw.p2_swing_interval = 2.5
	sw.poke_interval = 0.0
	sw.poke_chance = 0.0
	sw._fire()
	_ok(sw.slashes.size() == 1 and absf(sw._current_interval() - 2.5) < 0.001,
		"挥砍填 2.5 → 下一手等 %.2f 秒" % sw._current_interval())

	# ⑨-3 剑刺设 1.1 → 出完刺就等 1.1，不被挥砍那个 2.5 干扰
	_reset_state()
	sw.p2_swing_interval = 2.5
	sw.poke_interval = 1.1
	sw.poke_chance = 1.0
	sw._fire()
	_ok(sw.thrusts.size() == 1 and absf(sw._current_interval() - 1.1) < 0.001,
		"剑刺填 1.1 → 下一手等 %.2f 秒（没被挥砍的 2.5 串味）" % sw._current_interval())

	# ⑨-4 参数页里确实有这两项
	var keys9 := {}
	for d9 in sw.param_defs():
		keys9[String(d9["key"])] = true
	_ok(keys9.has("p2_swing_interval") and keys9.has("poke_interval"),
		"参数页有「挥砍间隔」「剑刺间隔」两项")

	# ⑨-5 冗余清理：整体缩放已经删了，界面不该再留空滑条
	_ok(not keys9.has("blade_scale"), "「身上剑 · 整体缩放」已从参数页消失")

	print("\n──────── %d ✅ / %d ❌ ────────" % [ok_n, bad_n])
	quit(1 if bad_n > 0 else 0)
