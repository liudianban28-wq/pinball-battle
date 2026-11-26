extends SceneTree
# 水弹侍索敌自检（用户 2026-11-15：「优化芙芙球水弹的索敌现在的太差了」）
#
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_水弹索敌.gd"
#
# 验六件事：
#   ① 会跑的目标：带预判的命中数明显高于不带预判（这是本次改动的主诉求）
#   ② 够不着就不开火，不白喷 5 发；一进射程下一帧就起一轮
#   ③ 一轮连发锁定同一个人，不因为别人更近就换
#   ④ 锁定目标死了会立刻改打别人
#   ⑤ 拦截方程数值对（手算 113.89），追不上时返回空
#   ⑥ shot_lead = 0 就是死瞄当前位置（关掉预判的语义要干净）
#
# ⚠ 只写 user://_仿真_水弹索敌_roster.json，不碰玩家真存档。
# ⚠ 这里【只手动推召唤物自己的 update】，不让 main 跑物理帧：
#   位置要钉死才可比，放 main 跑的话漂移轨道每帧都在动，命中率就没法比了。

const FUFU := preload("res://balls/fufu.gd")
const BB := preload("res://ball_base.gd")

const DT := 1.0 / 60.0
const SERVANT_AT := Vector2(700.0, 478.0)   # 水弹侍钉在这个位置
const TANK_Y := 478.0
const TANK_X := 960.0
# ⚠ 测试场地故意放大：默认 820 的场子会让 400 远的随机目标顶到墙，
#   预判点被 _bounce_inside 折回来，命中率里就混进了第二种误差。
#   折回自己单独在 [⑦] 里用 820 的场子验。
const BIG_ARENA := Rect2(Vector2(-3000.0, -3000.0), Vector2(8000.0, 8000.0))

var main = null
var fufu = null
var shot = null
var tank = null
var tank2 = null
var fails := 0
var total := 0


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_水弹索敌_roster.json"   # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _mk_tank(at: Vector2):
	var t = BB.new()
	t.display_name = "靶"
	t.world = main
	t.team = 2
	t.pos = at
	t.radius = 44.0
	t.travel_speed = 0.0
	t.contact_damage = 0.0
	t.alive = true
	t.on_spawn()
	# ⚠ on_spawn 会把 hp 拉回 max_hp，所以血量要放在它【之后】设
	t.max_hp = 1.0e6
	t.hp = 1.0e6
	return t


# 场上只留：芙芙 + 她的召唤物 + 指定的那些靶
func _field(tanks: Array) -> void:
	var keep: Array = [fufu]
	for b in main.balls:
		if b.is_minion:
			keep.append(b)
	keep.append_array(tanks)
	main.balls = keep


func _build() -> void:
	main.balls = []
	main.state = "battle"
	fufu = FUFU.new()
	fufu.world = main
	fufu.team = 1
	fufu.pos = Vector2(700.0, 700.0)
	fufu.travel_speed = 0.0
	# 只要一只水弹侍：链水侍会顶人、疗水侍会放水波，都会混进伤害统计里
	fufu.servant_count = 1
	fufu.alive = true
	main.balls = [fufu]
	fufu.on_spawn()
	fufu.hp = fufu.max_hp

	shot = null
	for b in main.balls:
		if b.is_minion and int(b.kind) == 0:
			shot = b
	if shot == null:
		print("❌ 造不出水弹侍，后面的测试都跑不了")
		quit(1)
		return
	shot.on_spawn()

	tank = _mk_tank(Vector2(TANK_X, TANK_Y))
	tank2 = _mk_tank(Vector2(TANK_X + 400.0, TANK_Y))
	_field([tank])
	_pin()


# 把水弹侍钉住（漂移只会改速度，不改位置，但每帧覆盖一次更保险）
func _pin() -> void:
	shot.pos = SERVANT_AT
	shot.vel = Vector2.ZERO


# 纯几何判一发：目标从 tpos 以 tvel 匀速直线跑，弹从 from 沿「锁定方向」直飞，
# 每推进 step 判一次圆碰撞，飞出射程就算没中。
#   ⚠ 别拿「靶子高速往返」去实战统计命中率：弹飞 0.5 秒的过程中目标已经掉头，
#     预判必然落空，测出来会反过来（第一版就踩了，60 : 85）
func _geom_hit(lead: float, tpos: Vector2, tvel: Vector2, from: Vector2,
		spd: float, rng_max: float, tr: float, br: float) -> bool:
	tank.pos = tpos
	tank.vel = tvel
	shot.shot_lead = lead
	var pt = shot._lead_point(tank, from)
	var aim: Vector2 = tpos if pt == null else pt
	var dir: Vector2 = (aim - from)
	if dir.length() < 0.001:
		return false
	dir = dir.normalized()
	var p: Vector2 = from
	var tp: Vector2 = tpos
	var trav := 0.0
	var step := 8.0
	while trav < rng_max:
		p += dir * step
		tp += tvel * (step / spd)
		trav += step
		if p.distance_to(tp) <= tr + br:
			return true
	return false


func _run() -> void:
	await process_frame
	print("\n════════ 水弹侍索敌 ════════")
	_build()
	if shot == null:
		return

	# ── ① 预判到底有没有用：随机 300 个场景，只改 shot_lead
	main.ARENA = BIG_ARENA
	print("\n[①] 预判有效性（随机场景，目标匀速直线，弹速 820 / 射程 420）")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261115
	var trials := 300
	var hit_lead := 0
	var hit_none := 0
	for _i in trials:
		var dist: float = rng.randf_range(150.0, 400.0)
		var ang: float = rng.randf() * TAU
		var tpos: Vector2 = SERVANT_AT + Vector2(cos(ang), sin(ang)) * dist
		var move_a: float = rng.randf() * TAU
		var spd: float = rng.randf_range(120.0, 360.0)
		var tvel: Vector2 = Vector2(cos(move_a), sin(move_a)) * spd
		if _geom_hit(1.0, tpos, tvel, SERVANT_AT, 820.0, 420.0, 44.0, 7.0):
			hit_lead += 1
		if _geom_hit(0.0, tpos, tvel, SERVANT_AT, 820.0, 420.0, 44.0, 7.0):
			hit_none += 1
	var rl: float = float(hit_lead) / float(trials) * 100.0
	var rn: float = float(hit_none) / float(trials) * 100.0
	print("   %d 个场景：带预判命中 %d 发（%.0f%%）/ 死瞄当前位置 %d 发（%.0f%%）"
		% [trials, hit_lead, rl, hit_none, rn])
	_check(hit_lead > hit_none, "带预判命中更多（%d > %d）" % [hit_lead, hit_none])
	_check(rl > rn + 15.0, "带预判明显更准（高 %.0f 个百分点）" % (rl - rn))
	_check(rl > 70.0, "带预判对会跑的目标也有 %.0f%% 命中（老版本靠猜）" % rl)

	# ── ② 够不着就不开火
	print("\n[②] 射程之外的敌人")
	_pin()
	tank.pos = SERVANT_AT + Vector2(1200.0, 0.0)
	tank.vel = Vector2.ZERO
	shot.shot_lead = 1.0
	shot.cool_t = 0.0
	shot.burst_left = 0
	shot.bolts.clear()
	shot._lock = null
	for _i in 120:
		_pin()
		tank.pos = SERVANT_AT + Vector2(1200.0, 0.0)
		shot.update(DT)
	_check(shot.bolts.is_empty(), "够不着时一颗弹都不打（实 %d 颗）" % shot.bolts.size())
	_check(shot.burst_left == 0, "不进入连发（burst_left = %d）" % shot.burst_left)
	_check(shot.cool_t <= 0.0, "冷却停在 0、随时待命（实 %.2f）" % shot.cool_t)
	# 走进射程
	tank.pos = SERVANT_AT + Vector2(300.0, 0.0)
	_pin()
	shot.update(DT)
	_check(shot.burst_left == shot.shot_count,
		"一进射程下一帧就起一轮（burst_left = %d）" % shot.burst_left)

	# ── ③ 一轮锁定同一个人
	print("\n[③] 一轮连发锁定同一目标")
	_field([tank, tank2])
	shot.shot_lock = true
	shot._lock = tank
	tank.alive = true
	tank.hp = tank.max_hp
	tank.pos = SERVANT_AT + Vector2(300.0, 0.0)
	tank.vel = Vector2.ZERO
	tank2.alive = true
	tank2.hp = tank2.max_hp
	tank2.pos = SERVANT_AT + Vector2(200.0, 0.0)     # 比锁定的那个更近
	tank2.vel = Vector2.ZERO
	_check(shot._aim_target() == tank, "锁定之后别人更近也不换人")

	# 5 颗打出来方向要几乎一致（都朝锁定目标）
	shot.bolts.clear()
	shot.burst_left = 5
	for _i in 5:
		shot._fire_bolt()
	var same := true
	var base_a: float = 0.0
	for i in shot.bolts.size():
		var a: float = Vector2(shot.bolts[i]["dir"]).angle()
		if i == 0:
			base_a = a
		elif absf(a - base_a) > 0.02:
			same = false
	_check(shot.bolts.size() == 5, "连发 5 颗都打出来了（实 %d）" % shot.bolts.size())
	_check(same, "5 颗方向一致（同一目标集火）")

	# ── ④ 锁定目标死了 → 换人
	tank.alive = false
	tank.hp = 0.0
	_check(shot._aim_target() == tank2, "锁定目标死了立刻改打另一个")

	# ── ⑤ 拦截方程
	print("\n[⑤] 拦截方程")
	shot.shot_lead = 1.0
	shot.shot_speed = 820.0
	var from := Vector2.ZERO
	tank.alive = true
	tank.hp = tank.max_hp
	tank.pos = Vector2(100.0, 0.0)
	tank.vel = Vector2(100.0, 0.0)
	var pt = shot._lead_point(tank, from)
	# 手算：|(100+100t, 0)| = 820t → t = 100/720 = 0.13889 → x = 113.889
	_check(pt != null, "解得出来拦截点")
	if pt != null:
		_check(absf(pt.x - 113.889) < 0.6 and absf(pt.y) < 0.01,
			"拦截点 = (%.2f, %.2f)，手算 113.89" % [pt.x, pt.y])
		_check(pt.x > tank.pos.x, "打在目标【前方】（%.1f > %.1f）" % [pt.x, tank.pos.x])

	tank.pos = Vector2(100.0, 0.0)
	tank.vel = Vector2(2000.0, 0.0)          # 比弹还快，还在跑远
	_check(shot._lead_point(tank, from) == null, "追不上（目标比弹快且远离）→ 返回空")

	# ── ⑥ shot_lead = 0
	tank.pos = Vector2(300.0, 40.0)
	tank.vel = Vector2(500.0, 0.0)
	shot.shot_lead = 0.0
	var p0 = shot._lead_point(tank, from)
	_check(p0 != null and p0 == tank.pos, "shot_lead = 0 → 就瞄当前位置，不做提前量")

	# ── 全场都够不着时 _best_foe 必须给空
	shot.shot_lead = 1.0
	tank.vel = Vector2.ZERO
	tank.pos = SERVANT_AT + Vector2(1000.0, 0.0)
	tank2.vel = Vector2.ZERO
	tank2.pos = SERVANT_AT + Vector2(-1100.0, 0.0)
	_field([tank, tank2])
	_check(shot._best_foe(SERVANT_AT) == null, "全场都够不着 → _best_foe 返回空（不开火）")

	# ── ⑦ 预判点跑到场外 → 折回场内
	print("\n[⑦] 预判点顶到墙")
	main.ARENA = Rect2(Vector2.ZERO, Vector2(820.0, 820.0))
	shot.shot_lead = 1.0
	shot.shot_speed = 820.0
	tank.pos = Vector2(300.0, 740.0)          # 贴着下墙
	tank.vel = Vector2(300.0, 300.0)          # 斜着往墙里撞
	var pw = shot._lead_point(tank, Vector2(100.0, 300.0))
	_check(pw != null, "解得出来拦截点")
	if pw != null:
		# 不折的话 y 会到 1094（墙外），折回来必须还留在场地里（留 44 的边）
		_check(pw.y <= 776.0 and pw.y >= 44.0,
			"预判点被折回场内（y = %.1f，本该到 1094）" % pw.y)
		_check(pw.x >= 44.0 and pw.x <= 776.0, "x 也在场内（%.1f）" % pw.x)

	# ═══════════════════════════════════════════════════════
	print("\n" + ("✅ 水弹侍索敌自检全绿：%d/%d" % [total, total] if fails == 0
		else "❌ 有 %d 项没过（共 %d 项）" % [fails, total]))
	quit(0 if fails == 0 else 1)
