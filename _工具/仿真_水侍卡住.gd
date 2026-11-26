extends SceneTree
# 水侍防卡死自检（用户 2026-11-16：「三个球老是时不时就被互相卡住」
#   「不要让这三个召唤物时不时的卡在一起抖来抖去」）
#
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_水侍卡住.gd"
#
# 做法：同一套场景跑两遍，只切「防卡死」那两套机制的开关 ——
#   A（关）= lane_step = 0（三只挤同一条车道）、stuck_limit 极大（不反绕、不换道）
#   B（开）= 现在：车道分离 + 贴墙借力反绕 + 换道
#
# ⚠ 「轨道被墙削到时按角度收半径」（贴墙那一段变椭圆）是**两家都有**的，
#   它已经不是开关项 —— 它治的是「把轨道点钳到墙角 → 目标点定死 → 球被钉在
#   那儿逐帧翻符号」那个病根，A/B 里去掉它就没法比了（两家一起烂）。
#   这个病根改之前的原始数据（同一脚本、同一场景）：① 最慢那只静止 170/480 帧、
#   抖动反转 167 次；改之后 0 帧 / 13 次。
#
# 每组的三个指标：
#   slow     每只「速度 < 30」的帧数 —— 卡死/原地抖的时候速度上不去
#   overlap  任意两只「圆心距 < 半径和 - 1」的帧数 —— 挤在一起了
#   flip     每只速度方向在一帧里反转超过 120° 的次数 —— 抖来抖去的直接证据
#
# ⚠ 只写 user://_仿真_水侍卡住_roster.json，不碰玩家真存档。

const FUFU := preload("res://balls/fufu.gd")
const BB := preload("res://ball_base.gd")
const SAVE := "user://_仿真_水侍卡住_roster.json"

const SLOW_SPEED := 30.0
const RUN_SECS := 8.0

var main = null
var fufu = null
var fails := 0
var total := 0


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = SAVE                    # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _servants() -> Array:
	var out: Array = []
	for b in main.balls:
		if b.is_minion and b.minion_master == fufu and b.alive:
			out.append(b)
	return out


# 清场重造。fufu_at 是芙芙的位置，heavy_at 非空时在那儿放一颗超重的球
func _build(fufu_at: Vector2, heavy_at = null) -> void:
	for b in main.balls:
		b.alive = false
	main.balls = []
	main.state = "battle"
	# ⚠ game_time 是整局累加的，不归零的话跑到第 7 个场景就超过 90 秒上限，
	#   主循环直接判「超时结算」→ 清掉召唤物、state 变 over，后面全是空的
	main.game_time = 0.0
	main.time_limit = 0.0
	main.over_time = 0.0

	fufu = FUFU.new()
	fufu.world = main
	fufu.team = 1
	fufu.pos = fufu_at
	fufu.travel_speed = 0.0                  # 钉住，场景才是可复现的
	fufu.servant_count = 3
	fufu.alive = true
	main.balls = [fufu]
	fufu.on_spawn()
	fufu.hp = fufu.max_hp

	if heavy_at != null:
		var h = BB.new()
		h.display_name = "巨石"
		h.world = main
		h.team = 2
		h.pos = heavy_at
		h.radius = 70.0
		h.travel_speed = 0.0
		h.mass = 4000.0
		h.contact_damage = 0.0
		h.infinite_mass = true               # 推不动，最考验「被顶住」
		h.alive = true
		h.on_spawn()
		h.hp = h.max_hp
		main.balls.append(h)

	# 起手位置摆好（on_spawn 已经把三只造出来了）
	for m in _servants():
		m.vel = Vector2.ZERO


# 把防卡死机制开/关
func _set_anti(on: bool) -> void:
	for m in _servants():
		m.lane_step = 34.0 if on else 0.0
		m.stuck_limit = 0.25 if on else 99999.0
		m._lane = (m.slot % 3) - 1
		m._lane_cur = float(m._lane) if on else 0.0


# 跑 secs 秒，边跑边采指标
func _probe(secs: float) -> Dictionary:
	var ms: Array = _servants()
	var n: int = int(secs * 60.0)
	var slow := {}
	var flips := {}
	var prev := {}
	for m in ms:
		slow[m] = 0
		flips[m] = 0
		prev[m] = Vector2.RIGHT
	var overlap := 0
	var min_d := 1.0e9
	for _i in n:
		await physics_frame
		for m in ms:
			if not is_instance_valid(m) or not m.alive:
				continue
			var sp: float = m.vel.length()
			if sp < SLOW_SPEED:
				slow[m] = int(slow[m]) + 1
			if sp > 5.0:
				var d: Vector2 = m.vel / sp
				if Vector2(prev[m]).dot(d) < -0.5:
					flips[m] = int(flips[m]) + 1
				prev[m] = d
		for i in ms.size():
			for j in range(i + 1, ms.size()):
				var a = ms[i]
				var b = ms[j]
				if not is_instance_valid(a) or not is_instance_valid(b):
					continue
				if not a.alive or not b.alive:
					continue
				var dd: float = a.pos.distance_to(b.pos)
				min_d = minf(min_d, dd)
				if dd < a.radius + b.radius - 1.0:
					overlap += 1
	return {"slow": slow, "flips": flips, "overlap": overlap,
		"min_d": min_d, "frames": n, "n": ms.size()}


func _report(tag: String, r: Dictionary) -> void:
	var sl := 0
	var fl := 0
	for k in r["slow"].keys():
		sl = maxi(sl, int(r["slow"][k]))
	for k in r["flips"].keys():
		fl = maxi(fl, int(r["flips"][k]))
	print("   %s：最慢那只静止 %d/%d 帧，抖动反转 %d 次，重叠 %d 帧，最近圆心距 %.1f"
		% [tag, sl, int(r["frames"]), fl, int(r["overlap"]), float(r["min_d"])])


func _worst_slow(r: Dictionary) -> int:
	var sl := 0
	for k in r["slow"].keys():
		sl = maxi(sl, int(r["slow"][k]))
	return sl


func _worst_flip(r: Dictionary) -> int:
	var fl := 0
	for k in r["flips"].keys():
		fl = maxi(fl, int(r["flips"][k]))
	return fl


func _run_case(name: String, fufu_at: Vector2, heavy_at = null) -> void:
	print("\n[%s]" % name)
	_build(fufu_at, heavy_at)
	_set_anti(false)
	var a: Dictionary = await _probe(RUN_SECS)
	_report("关掉防卡死", a)

	_build(fufu_at, heavy_at)
	_set_anti(true)
	var b: Dictionary = await _probe(RUN_SECS)
	_report("开着防卡死", b)

	_check(int(b["overlap"]) <= int(a["overlap"]),
		"挤在一起的时间没有变多（%d → %d 帧）" % [int(a["overlap"]), int(b["overlap"])])
	# 判据是「不许比不开时更僵」，留 1/12 的余量给车道换道时的起动/制动
	_check(_worst_slow(b) <= _worst_slow(a) + int(b["frames"]) / 12,
		"没有长时间僵住（最慢那只 %d 帧速度起不来，不开时 %d 帧）"
		% [_worst_slow(b), _worst_slow(a)])
	_check(_worst_flip(b) < _worst_flip(a) or _worst_flip(b) < 40,
		"原地抖没有变重（反转 %d 次，旧行为 %d 次）" % [_worst_flip(b), _worst_flip(a)])


func _run() -> void:
	await process_frame
	print("\n════════ 水侍防卡死 ════════")
	print("  场地 %.0f²，芙芙不动，三只水侍跑 %.0f 秒" % [main.arena_side, RUN_SECS])

	# ① 芙芙被挤在墙角 —— 最容易「卡死在墙边」的位置
	await _run_case("① 芙芙在左下角", Vector2(90.0, 90.0))
	# ② 芙芙贴左边墙中间
	await _run_case("② 芙芙贴左墙", Vector2(90.0, 410.0))
	# ③ 场地正中，但轨道上压着一颗推不动的巨石
	await _run_case("③ 轨道上压着巨石", Vector2(410.0, 410.0), Vector2(560.0, 410.0))
	# ④ 正中空场（基线：本来就不该卡）
	await _run_case("④ 空场基线", Vector2(410.0, 410.0))
	# ⑤ 墙角 + 轨道上还压着巨石（两种卡法叠一起）
	await _run_case("⑤ 墙角且压着巨石", Vector2(90.0, 90.0), Vector2(150.0, 210.0))
	# ⑥ 芙芙被挤到最深的墙角（半径 40 → 最靠里只能到 40）。轨道会被压得比
	#    「两个半径和」还小，专门盯「压出来的半径撞上内圈硬约束」那种抖
	await _run_case("⑥ 芙芙塞在墙角最深处", Vector2(41.0, 41.0))

	print("\n[⑦] 反向绕行确实会发生")
	_build(Vector2(90.0, 90.0))
	_set_anti(true)
	var chain = null
	for m in _servants():
		if int(m.kind) == 1:
			chain = m
	_check(chain != null, "链水侍在场")
	if chain != null:
		# ⚠ 不能只看「8 秒后方向变了没有」：反一次是变、反两次又变回去，
		#   判据会假红。数「一共反了几次」
		var d_prev: float = float(chain.orbit_dir)
		var revs := 0
		for _i in int(RUN_SECS * 60.0):
			await physics_frame
			var d_now: float = float(chain.orbit_dir)
			if d_now != d_prev:
				revs += 1
				d_prev = d_now
		_check(revs >= 1, "被墙角顶住之后反了向（8 秒里反了 %d 次）" % revs)

	# ═══════════════════════════════════════════════════════
	print("\n" + ("✅ 水侍防卡死自检全绿：%d/%d" % [total, total] if fails == 0
		else "❌ 有 %d 项没过（共 %d 项）" % [fails, total]))
	quit(0 if fails == 0 else 1)
