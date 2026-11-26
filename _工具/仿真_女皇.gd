extends SceneTree

# 光之女皇球回归自检：冷却 / 施法 / 光刃伤害判定 / 同组不重复 / 友军免伤 /
# 刃长收口 / 伸出速度可调 / 组间间隔可调。
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_女皇.gd"
#
# ⚠ 只造球、不走 main.start_battle()，不写用户真存档。
# ⚠ 特效节点默认由引擎主循环推时钟，会跟手动推帧双重驱动 → 统一 set_physics_process(false)，
#   改由 _tick 亲手调 fx._physics_process(dt)，出数字才可复现。
#   （2026-11-15：特效的时钟从 _process 挪到 _physics_process 了，因为它的坐标
#     会被 _rainbow_hit 读去做命中判定，真实 delta 会让种子复现失效）

var fails := 0
# 永恒彩虹默认按住不放（⑰ 节才主动开）。不然它会在别的节里自动触发，
# 记一堆发起、还把敌人打死 → 触发死亡结算把整场卡死。
var _rb_allow := false
var total := 0
var main = null
var g = null


func _mark(cond: bool) -> String:
	return "✅" if cond else "❌"


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % [_mark(cond), label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_女皇_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _plain(at: Vector2, team_i: int):
	var b = load("res://ball_base.gd").new()
	b.world = main
	b.pos = at
	b.team = team_i
	b.radius = 50.0
	b.hp = 400.0
	b.max_hp = 400.0
	return b


# 点到一组平行光里【最近那一道】的垂直距离（px）
#   ㉗ 用它验「锁定点到底落在哪道光的正中线上」
func _min_perp(lns: Array, p: Vector2) -> float:
	var best: float = INF
	for ln in lns:
		var a: Vector2 = ln["a"]
		var b: Vector2 = ln["b"]
		var raw: Vector2 = b - a
		if raw.length() < 1.0:
			continue
		var nn := Vector2(-raw.y, raw.x).normalized()
		best = minf(best, absf((p - a).dot(nn)))
	return best


# 单独一道光的垂距；p 的投影跑到线段两端之外就算 INF（这道光压根没扫到那儿）
func _line_perp(ln, p: Vector2) -> float:
	var a: Vector2 = ln["a"]
	var b: Vector2 = ln["b"]
	var ab: Vector2 = b - a
	var L2: float = ab.length_squared()
	if L2 < 1.0:
		return INF
	var u: float = (p - a).dot(ab) / L2
	if u < -0.02 or u > 1.02:
		return INF
	return absf((p - a).dot(Vector2(-ab.y, ab.x).normalized()))


# 把「会跑的靶子」自己推一帧（main 的物理没跑，靶子不会自己动）
#   ⚠ x / y 两个轴分别判边界，别拿 x 的边界去夹 y
func _push_mover(b, dt: float) -> void:
	var p: Vector2 = b.pos + b.vel * dt
	var lo: Vector2 = main.ARENA.position + Vector2(b.radius, b.radius)
	var hi: Vector2 = main.ARENA.end - Vector2(b.radius, b.radius)
	if p.x < lo.x or p.x > hi.x:
		b.vel.x = -b.vel.x
		p.x = b.pos.x + b.vel.x * dt
	if p.y < lo.y or p.y > hi.y:
		b.vel.y = -b.vel.y
		p.y = b.pos.y + b.vel.y * dt
	b.pos = p


# 放一次彩虹、等 4 帧让它飞起来，然后拿一个木桩把这一轮「一次结算」的伤害量出来。
#   ⚠ 一次 `_rainbow_hit()` 会把【所有还在范围内的星弹】都结算掉 —— 刚放出来时
#     13 颗都挤在球心附近，所以一次能打出十几下，不是一下。量「总量」再比倍数才靠谱。
func _rainbow_burst() -> float:
	g.rainbow_cd_t = 0.0
	# ⚠⚠ 起飞前**必须把场上清空**：`g.update()` 每帧都会调 `_rainbow_hit()`，
	#   底下的木桩半径又给了 4000，不清的话 13 颗星在热身那 4 帧里就被打光了。
	main.balls = [g]
	g._fire_rainbow()
	for _i in 4:
		g.rainbow_cd_t = 9999.0
		_tick(1.0 / 60.0)
	if g._rainbow_fx == null or not is_instance_valid(g._rainbow_fx):
		return -1.0
	var foe = _plain(g._rainbow_fx.star_world_pos(0), 2)
	foe.radius = 4000.0                  # 一次把星弹全圈进来，量总数
	foe.hp = 100000.0
	foe.max_hp = 100000.0
	main.balls = [g, foe]
	g._rainbow_hit()
	return foe.max_hp - foe.hp


# 量「两次光矢释放之间隔了几帧」—— ㉖ 用它验攻速翻倍（间隔应该正好减半）。
#   ⚠ 别拿 `skill_cast` 数「放了几次」：`_fire_beams()` 每道线各 +1，但随机方向可能
#     有 1~2 道被裁到场地外，一轮就不是固定 +3。改盯 `beam_cd_t` 被重新填满那一刻。
func _frames_to_next_beam(cap: int) -> int:
	g.ult_energy = 0.0
	g.rainbow_cd_t = 9999.0
	g._beams.clear()
	seed(20261107)
	g.beam_cd_t = 0.0
	# ⚠ 第一发也可能失败（随机方向把三道线全裁出场地了）→ 给几帧机会，
	#   **确认冷却真的被填满**之后才开始数，不然量到的是「重试」不是「冷却」
	var warm: int = 0
	while g.beam_cd_t < g.beam_cd - 0.5 and warm < 120:
		g.ult_energy = 0.0
		g.rainbow_cd_t = 9999.0
		_tick(1.0 / 60.0)
		warm += 1
	if g.beam_cd_t < g.beam_cd - 0.5:
		return -1
	var prev: float = g.beam_cd_t
	for i in cap:
		g.ult_energy = 0.0               # 别攒满开太阳舞
		g.rainbow_cd_t = 9999.0          # 只数光矢
		_tick(1.0 / 60.0)
		if g.beam_cd_t > prev + 0.5:     # 冷却被重新填满 = 又放了一发
			return i + 2
		prev = g.beam_cd_t
	return -1


# 一帧：先推特效的时钟，再推球自己的 update（顺序跟引擎一致）
func _tick(dt: float) -> void:
	if g != null and not _rb_allow:
		g.rainbow_cd_t = 9999.0
	main.game_time += dt
	for b in main.balls:
		b.dmg_bonus = 0.0
		b.buff_src = null
	if g._fx != null and is_instance_valid(g._fx):
		if g._fx.is_physics_processing():
			g._fx.set_physics_process(false)
		g._fx._physics_process(dt)
	# 永恒彩虹的特效节点也要手动推（main 的 physics 没跑，它不会自己走）
	if g._rainbow_fx != null and is_instance_valid(g._rainbow_fx):
		if g._rainbow_fx.is_physics_processing():
			g._rainbow_fx.set_physics_process(false)
		g._rainbow_fx._physics_process(dt)
	g.update(dt)


# 一直推帧直到条件成立，返回用掉的帧数（-1 = 超时没成）
func _tick_until(cond: Callable, cap: int) -> int:
	for i in cap:
		_tick(1.0 / 60.0)
		if cond.call():
			return i + 1
	return -1


# 完整放一轮、数这个敌人一共挨了几下（用来验「挨打间隔」这个旋钮）
func _count_hits(interval: float) -> int:
	g.tick_interval = interval
	g.on_spawn()
	g.alive = true
	g.beam_cd_t = 999.0          # ⚠ 只量太阳舞：光矢会插进来多记命中，必须按住
	g._beams.clear()
	var victim = _plain(Vector2(410 + 200, 410), 2)
	victim.hp = 4000.0
	victim.max_hp = 4000.0
	main.balls = [g, victim]
	g.skill_hit = 0
	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	var f := 0
	while g._fx == null and f < 10:
		_tick(1.0 / 60.0)
		f += 1
	var guard := 0
	var hits := 0
	var php: float = victim.hp
	# ⚠ 不能拿 skill_hit 数挨打次数了 —— 口径改成「一轮最多记 1 次命中」，
	#   这里要看的是【实际挨了几下】，所以直接盯血条掉的帧数
	while g._fx != null and guard < 600:
		_tick(1.0 / 60.0)
		guard += 1
		if victim.hp < php - 0.001:
			hits += 1
			php = victim.hp
	print("   间隔 %.2f 秒 → 演出 %.2f 秒（%d 帧），这个敌人挨了 %d 下"
		% [interval, float(guard) / 60.0, guard, hits])
	return hits


func _run() -> void:
	await process_frame

	main._set_arena(820.0, false)
	main.state = "battle"
	main.trace = false

	# ═══════════ ① 基本属性 ═══════════
	print("\n[①] 基本属性")
	g = load("res://balls/queen_of_light.gd").new()
	g.world = main
	g.team = 1
	g.pos = Vector2(410, 410)
	g.on_spawn()
	_check(g.display_name == "光之女皇球", "名字 = 光之女皇球（实 %s）" % g.display_name)
	_check(is_equal_approx(g.radius, 80.0), "半径 = 80（实 %.1f）" % g.radius)
	var keys: Array = []
	for d in g.param_defs():
		keys.append(d["key"])
	var need := ["blade_damage", "blade_rays", "blade_sets",
		"blade_len_radii", "blade_width", "blade_spin_time", "blade_root_width",
		"blade_edge_soft", "blade_grow_time", "blade_set_delay",
		"tick_interval", "multi_bonus",
		"ult_need", "energy_per_hit",
		"beam_cd", "beam_count", "beam_spread", "beam_width", "beam_damage",
		"beam_travel_time", "beam_life"]
	var miss: Array = []
	for k in need:
		if not keys.has(k):
			miss.append(k)
	_check(miss.is_empty(), "参数页里这些旋钮都在（缺 %s）" % str(miss))
	_check(g.blade_grow_time >= 0.30,
		"伸出速度默认是慢的（一根刃 %.2f 秒）" % g.blade_grow_time)
	_check(is_equal_approx(g.tick_interval, 0.7), "挨打间隔默认 0.7 秒（实 %.2f）" % g.tick_interval)
	# 每个技能参数都必须归进某一个折叠组，页面才不会越铺越长
	#   ⚠ 老的 dance_cd 已经删了：太阳舞不看冷却，改看能量条
	var grp: Array = []
	for d in g.param_defs():
		var pk: String = str(d.get("key", ""))
		if not (pk.begins_with("blade_") or pk.begins_with("beam_")
				or pk in ["tick_interval", "multi_bonus", "golden", "ult_need", "energy_per_hit"]):
			continue
		var want: String = g.SB if pk.begins_with("beam_") else g.SG
		if str(d.get("group", "")) != want:
			grp.append("%s→%s" % [pk, str(d.get("group", ""))])
	_check(grp.is_empty(), "技能参数全归在「%s」/「%s」两个折叠组里（漏了 %s）" % [g.SG, g.SB, str(grp)])

	# ═══════════ ② 刃长 = 自身半径 × 倍数 ═══════════
	print("\n[②] 刃长 / 彩虹半径 = 自身半径 × 倍数")
	main.world_zoom = 1.0
	main.world_off = Vector2.ZERO
	_check(is_equal_approx(g.blade_len_px(), g.radius * g.blade_len_radii),
		"刃长 = %.1f（半径 %.0f × %.2f）" % [g.blade_len_px(), g.radius, g.blade_len_radii])
	# 换个半径就必须跟着缩放 —— 这就是「范围根据自身半径」的全部意义
	var lr_r0: float = g.radius
	var lr_len0: float = g.blade_len_px()
	g.radius = lr_r0 * 0.5
	_check(is_equal_approx(g.blade_len_px(), lr_len0 * 0.5),
		"半径砍一半 → 刃长砍一半（%.1f）" % g.blade_len_px())
	g.radius = lr_r0 * 2.0
	_check(is_equal_approx(g.blade_len_px(), lr_len0 * 2.0),
		"半径翻倍 → 刃长翻倍（%.1f）" % g.blade_len_px())
	g.radius = lr_r0
	_check(is_equal_approx(g.blade_len_px(), lr_len0), "半径还原 → 刃长还原（%.1f）" % g.blade_len_px())
	# ⚠⚠ 后面所有节一律按【真值半径 40】跑（roster.json 里用户调好的就是 40）。
	#   旧公式刃长跟半径无关，恒为 820×0.6 = 492；新公式 40×12.3 = 492 —— 数值一模一样，
	#   所以「靶子放 200px 处够得着」这类老断言继续成立。
	#   用代码默认的 80 会让 root_gap(刃长的 34%) 变成 334px，
	#   把 200px 的靶子整只罩进「根部让位区」→ 伤害断言全假红（2026-11-07 栽过一次）。
	g.radius = 40.0

	# ═══════════ ③ 冷却到点就施法 ═══════════
	print("\n[③] 能量条满才放大招")
	var foe = _plain(Vector2(410 + 200, 410), 2)
	main.balls = [g, foe]
	g.beam_cd_t = 999.0          # 只测太阳舞：光矢会多记命中，先按住
	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	g._fx = null
	g.skill_cast = 0
	g.skill_hit = 0
	var frames := 0
	while g._fx == null and frames < 10:
		_tick(1.0 / 60.0)
		frames += 1
	_check(g._fx != null, "冷却归零 → 造出特效节点（第 %d 帧）" % frames)
	_check(g.skill_cast == 1, "记了一次技能发动（实 %d）" % g.skill_cast)
	_check(g.ult_energy < 0.001, "放完之后能量条清空（%.1f）" % g.ult_energy)
	_check(g._fx.total_duration() > 2.0, "一次演出 %.2f 秒" % g._fx.total_duration())
	_check(absf(g._fx.total_duration() - g.cast_duration()) < 0.001,
		"球自己算的时长跟特效一致（%.2f）" % g.cast_duration())

	# ═══════════ ④ 光刃真的扫到人 ═══════════
	print("\n[④] 光刃伤害判定")
	var hp0: float = foe.hp
	var dealt0: float = g.dmg_dealt        # 基类那个「打出去多少伤害」的账，取一次快照
	var guard := 0
	while g._fx != null and guard < 600:
		_tick(1.0 / 60.0)
		guard += 1
	var lost: float = hp0 - foe.hp
	print("   目标掉血 %.2f，命中记 %d 次，最多同时被 %d 根刃穿过（%.1f 秒）"
		% [lost, g.skill_hit, g.hit_multi_max, float(guard) / 60.0])
	_check(lost > 0.0, "光刃罩住的目标掉了血（%.2f）" % lost)
	var dealt: float = g.dmg_dealt - dealt0
	_check(absf(lost - dealt) < 0.02,
		"掉的每一滴血都对得上伤害账（%.2f vs %.2f）" % [lost, dealt])
	_check(lost >= g.blade_damage - 0.02,
		"至少挨了一下基础伤害（%.2f ≥ %.1f）" % [lost, g.blade_damage])
	_check(g.hit_multi_max >= 2,
		"确实出现过「多根刃同时穿过」（最多 %d 根）→ 加伤会触发" % g.hit_multi_max)
	# 命中率口径：一次施法 = 1 次发起，这一轮横扫也只记 1 次命中 → 不会超过 100%
	_check(g.skill_cast == 1 and g.skill_hit == 1,
		"一轮打了一堆下，命中记账仍然只有 1 次（%d 发起 / %d 命中）" % [g.skill_cast, g.skill_hit])
	_check(g._fx == null, "演出播完 → 特效节点自己交了（没有泄漏）")

	# ═══════════ ⑤ 判定是等宽刀锋，不是随便一个方向都能打 ═══════════
	print("\n[⑤] 判定是等宽刀锋，不是扇形")
	g.on_spawn()
	g.beam_cd_t = 999.0          # 只测太阳舞：光矢会多记命中，先按住
	var near = _plain(Vector2(410 + 200, 410), 2)      # 正右 200
	var far2 = _plain(Vector2(410, 410 - 300), 2)      # 正上 300：角度差 90°
	main.balls = [g, near, far2]
	g.skill_hit = 0
	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	frames = 0
	while g._fx == null and frames < 10:
		_tick(1.0 / 60.0)
		frames += 1
	# ⚠ 别写死「推 N 帧就该命中」——伸出时长 now 可调，帧数跟着变。
	#   一直推到第一下命中为止，然后就在那一帧断言：角度不对的那个一滴都没掉
	var hit_at: int = _tick_until(func() -> bool: return near.hp < near.max_hp, 300)
	_check(hit_at > 0, "光刃长到目标那儿就打到了（第 %d 帧）" % hit_at)
	_check(is_equal_approx(far2.hp, far2.max_hp),
		"同一帧里、夹角 90° 的目标一点没掉（%.1f）" % far2.hp)

	# ═══════════ ⑥ 友军免伤 ═══════════
	print("\n[⑥] 友军不吃")
	g.on_spawn()
	g.beam_cd_t = 999.0          # 只测太阳舞：光矢会多记命中，先按住
	var mate = _plain(Vector2(410 + 200, 410), 1)      # 同队
	main.balls = [g, mate]
	g.skill_hit = 0
	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	frames = 0
	while g._fx == null and frames < 10:
		_tick(1.0 / 60.0)
		frames += 1
	for _i in 300:
		_tick(1.0 / 60.0)
	_check(is_equal_approx(mate.hp, mate.max_hp), "同队的不掉血（%.1f）" % mate.hp)
	_check(g.skill_hit == 0, "也没记成命中（%d）" % g.skill_hit)

	# ═══════════ ⑦ 光矢的冷却走的是动作频率（被减速就慢一拍） ═══════════
	print("\n[⑦] 光矢冷却走的是动作频率")
	g.on_spawn()
	g.ult_energy = 0.0
	g.beam_cd_t = 5.0
	g._beams.clear()
	# ⚠ 冻结只把「速度」打成 0，不动动作频率；要慢就得叠减速层（带 rate）
	g.add_slow(100.0, 2.0, 4, null, 0.5)      # 1 层 × rate 0.5 → 动作频率 50%
	var cd_before: float = g.beam_cd_t
	var dt1 := 1.0 / 60.0
	_tick(dt1)
	var drop: float = cd_before - g.beam_cd_t
	_check(absf(drop - dt1 * 0.5) < 0.002,
		"动作频率砍半 → 光矢冷却只走一半（掉了 %.4f，正常 %.4f）" % [drop, dt1])

	# ═══════════ ⑧ 光冠自转 ═══════════
	print("\n[⑧] 外观（光冠自转相位）")
	var p0: float = g._phase
	for _i in 10:
		_tick(1.0 / 60.0)
	_check(not is_equal_approx(g._phase, p0), "自转相位在动（%.3f → %.3f）" % [p0, g._phase])

	# ═══════════ ⑨ 死了就把特效收掉 ═══════════
	print("\n[⑨] 死亡收尾")
	g.on_spawn()
	g.beam_cd_t = 999.0          # 只测太阳舞：光矢会多记命中，先按住
	main.balls = [g, foe]
	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	frames = 0
	while g._fx == null and frames < 10:
		_tick(1.0 / 60.0)
		frames += 1
	_check(g._fx != null, "先让它放出来")
	g.alive = false
	_tick(1.0 / 60.0)
	_check(g._fx == null, "球一死 → 特效立刻收掉（不留幽灵光刃）")

	# ═══════════ ⑩ 伸出速度真的是个旋钮 ═══════════
	print("\n[⑩] 「一根刃伸出来要几秒」确实改得动光刃的伸长速度")
	g.on_spawn()
	g.beam_cd_t = 999.0          # 只测太阳舞：光矢会多记命中，先按住
	g.alive = true                             # ⚠ ⑨ 把它打死了，这里得复活，不然 update 直接 return
	main.balls = [g, foe]
	# 慢：0.60 秒长满
	g.blade_grow_time = 0.60
	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	g._fx = null
	frames = 0
	while g._fx == null and frames < 10:
		_tick(1.0 / 60.0)
		frames += 1
	_check(g._fx != null, "调慢之后照样放得出来")
	for _i in 18:                              # 0.30 秒 = 刚好一半
		_tick(1.0 / 60.0)
	var slow_len: float = g._fx.current_len(0)
	# 快：0.10 秒长满
	g._drop_fx()
	g.blade_grow_time = 0.10
	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	frames = 0
	while g._fx == null and frames < 10:
		_tick(1.0 / 60.0)
		frames += 1
	for _i in 18:
		_tick(1.0 / 60.0)
	var fast_len: float = g._fx.current_len(0)
	print("   同样 0.30 秒后：慢的那次长到 %.0f%%，快的那次 %.0f%%" % [slow_len * 100.0, fast_len * 100.0])
	_check(slow_len < 0.75, "调慢之后同一时刻还只长到 %.0f%%" % (slow_len * 100.0))
	_check(fast_len > 0.95, "调快之后同一时刻早就长满了（%.0f%%）" % (fast_len * 100.0))
	g.blade_grow_time = 0.42

	# ═══════════ ⑪ 组间间隔也是旋钮 ═══════════
	print("\n[⑪] 「两组之间隔几秒」确实拉得开")
	g.on_spawn()
	g.beam_cd_t = 999.0          # 只测太阳舞：光矢会多记命中，先按住
	g.alive = true
	g._drop_fx()
	g.blade_set_delay = 0.00
	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	frames = 0
	while g._fx == null and frames < 10:
		_tick(1.0 / 60.0)
		frames += 1
	for _i in 30:
		_tick(1.0 / 60.0)
	var gap0: float = g._fx.current_alpha(1)     # 间隔 0 → 第 2 组跟第 1 组一起出来
	g._drop_fx()
	g.blade_set_delay = 0.80
	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	frames = 0
	while g._fx == null and frames < 10:
		_tick(1.0 / 60.0)
		frames += 1
	for _i in 30:
		_tick(1.0 / 60.0)
	var gap8: float = g._fx.current_alpha(1)     # 间隔 0.8 → 这时候第 2 组还没出来
	_check(gap0 > 0.9, "间隔 0 时第 2 组已经出来了（alpha %.2f）" % gap0)
	_check(gap8 < 0.05, "间隔 0.8 时第 2 组还没冒头（alpha %.2f）" % gap8)
	g._drop_fx()
	g.blade_set_delay = 0.26          # ⚠ 还原，不然 ⑬ 的演出时长会跟着变长

	# ═══════════ ⑫ 光矢：锁定 → 铺平行光 → 传导 → 打到人 ═══════════
	print("\n[⑫] 光矢（技能二）")
	g.on_spawn()
	g.alive = true
	g.ult_energy = 0.0
	g.beam_cd_t = 0.0
	var vic = _plain(Vector2(410 + 150, 410), 2)
	main.balls = [g, vic]
	g.skill_cast = 0
	g.skill_hit = 0
	g._beams.clear()
	_tick(1.0 / 60.0)
	_check(g._beams.size() == 1, "冷却归零 → 放出一组光（实 %d）" % g._beams.size())
	var bgrp: Dictionary = g._beams[0] if g._beams.size() > 0 else {}
	if not bgrp.is_empty():
		var lns: Array = bgrp["lines"]
		_check(lns.size() == int(round(g.beam_count)),
			"平行光条数 = %d（实 %d）" % [int(round(g.beam_count)), lns.size()])
		var ln0: Dictionary = lns[0]
		var pa0: Vector2 = ln0["a"]
		var pb0: Vector2 = ln0["b"]
		var len0: float = pa0.distance_to(pb0)
		_check(len0 > 400.0, "一条光铺满场地（长 %.0f px）" % len0)
		# 每条线都该在场地里（端点落在 ARENA 边界上）
		var inside_ok := true
		var ar: Rect2 = main.ARENA
		for ln in lns:
			var pt: Vector2 = ln["a"]
			if pt.x < ar.position.x - 1.0 or pt.x > ar.end.x + 1.0 \
					or pt.y < ar.position.y - 1.0 or pt.y > ar.end.y + 1.0:
				inside_ok = false
			pt = ln["b"]
			if pt.x < ar.position.x - 1.0 or pt.x > ar.end.x + 1.0 \
					or pt.y < ar.position.y - 1.0 or pt.y > ar.end.y + 1.0:
				inside_ok = false
		_check(inside_ok, "所有端点都被裁在场地边界上")
		# 命中率口径跟激光球一致：一道光算一次发起 → 三道就是 3 次
		_check(g.skill_cast == int(round(g.beam_count)),
			"发起数 = 光的道数（%d，实 %d）" % [int(round(g.beam_count)), g.skill_cast])
	# 推完整条演进，看有没有打到人 / 有没有攒到能量
	var guard2 := 0
	while not g._beams.is_empty() and guard2 < 200:
		_tick(1.0 / 60.0)
		guard2 += 1
	print("   这一组光扫了 %.2f 秒，命中 %d 道，能量 %.0f/%.0f"
		% [float(guard2) / 60.0, g.skill_hit, g.ult_energy, g.ult_need])
	_check(vic.hp < vic.max_hp, "被传导扫到的人掉了血（%.1f）" % vic.hp)
	_check(g.skill_hit >= 1, "记了命中（%d 道）" % g.skill_hit)
	_check(g.ult_energy > 0.0, "命中攒到了大招能量（%.1f）" % g.ult_energy)
	# 每道穿过去的线各打一下：能量 = 每次命中攒的数 × 打中次数
	#   ⚠ 不能直接拿 skill_hit 乘（那道线要是同时扫到两个人，hit 只 +1、能量 +2）
	var landed_n: int = int(round(g.ult_energy / maxf(g.energy_per_hit, 0.001)))
	_check(landed_n >= g.skill_hit,
		"能量 = 每命中一次攒的数 × 打中次数（%d 次 ≥ %d 道）" % [landed_n, g.skill_hit])
	var dmg_v: float = vic.max_hp - vic.hp
	_check(dmg_v > g.beam_damage * 0.5 and dmg_v <= g.beam_damage * float(g.beam_count) + 0.01,
		"掉的血落在「一道 %.0f ~ %d 道 %.0f」之间（掉了 %.0f）"
		% [g.beam_damage, int(round(g.beam_count)), g.beam_damage * float(g.beam_count), dmg_v])

	# ═══════════ ⑬ 能量条是太阳舞的唯一开关 ═══════════
	print("\n[⑬] 能量条是太阳舞的开关")
	g.on_spawn()
	g.alive = true
	g.ult_energy = 0.0
	g.beam_cd_t = 999.0            # 别让光矢插进来
	main.balls = [g, _plain(Vector2(410 + 150, 410), 2)]
	var idle := 0
	while g._fx == null and idle < 240:
		_tick(1.0 / 60.0)
		idle += 1
	_check(g._fx == null, "能量没满 → 干等 4 秒也不放大招")
	g.ult_energy = g.ult_need * 0.99
	_tick(1.0 / 60.0)
	_check(g._fx == null, "差一点点（99%）也还是不放")
	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	_tick(1.0 / 60.0)
	_check(g._fx != null, "满了 → 立刻开大")
	_check(g.ult_energy < 0.001, "开完条清空（%.1f）" % g.ult_energy)
	g._drop_fx()

	# ═══════════ ⑭ 多根叠穿的加伤公式 ═══════════
	print("\n[⑭] 同时被多根穿过要加伤")
	g.multi_bonus = 0.5
	g.blade_damage = 4.0
	_check(is_equal_approx(g.hit_damage(1), 4.0), "1 根 = 基础伤害（%.2f）" % g.hit_damage(1))
	_check(is_equal_approx(g.hit_damage(2), 6.0), "2 根 = ×1.5（%.2f）" % g.hit_damage(2))
	_check(is_equal_approx(g.hit_damage(3), 8.0), "3 根 = ×2.0（%.2f）" % g.hit_damage(3))
	_check(is_equal_approx(g.hit_damage(0), 0.0), "0 根 = 0 伤害")
	g.multi_bonus = 1.0
	_check(is_equal_approx(g.hit_damage(2), 8.0), "加伤系数改成 1.0 → 2 根就是双倍（%.2f）" % g.hit_damage(2))
	g.multi_bonus = 0.5

	# ═══════════ ⑬ 挨打间隔真的管着挨打次数 ═══════════
	print("\n[⑮] 挨打间隔（0.7s）")
	g.on_spawn()
	g.alive = true
	var slow_hits: int = _count_hits(0.70)
	var fast_hits: int = _count_hits(0.05)
	print("   间隔 0.70 秒 → 一轮挨 %d 下；间隔 0.05 秒 → 一轮挨 %d 下" % [slow_hits, fast_hits])
	var cap: int = int(g.cast_duration() / 0.70) + 1
	_check(slow_hits >= 1 and slow_hits <= cap,
		"0.7 秒间隔下一轮最多挨 %d 下（实 %d，演出 %.2f 秒）"
		% [cap, slow_hits, g.cast_duration()])
	_check(fast_hits > slow_hits, "把间隔调小就更疼（%d > %d）" % [fast_hits, slow_hits])

	# ═══════════ ⑯ 太阳舞期间：封技 + 自身减速 ═══════════
	#   用户 2026-11-07：「释放太阳舞时不释放其他任何技能，且自身速度骤降至100」
	print("\n[⑯] 太阳舞演出期间封掉别的技能，自身速度降到 ult_speed")
	g.on_spawn()
	g.alive = true
	g.beam_cd = 3.6
	g.beam_cd_t = 0.0
	g.ult_speed = 100.0
	g.ult_energy = 0.0
	g.skill_cast = 0
	g.skill_hit = 0
	main.balls = [g, _plain(Vector2(410 + 150, 410), 2)]
	_tick(1.0 / 60.0)
	var pre_ult_cast: int = g.skill_cast
	_check(pre_ult_cast >= 1, "开大之前光矢照常放（发起 %d 次）" % pre_ult_cast)

	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	_tick(1.0 / 60.0)                              # 这一帧读条满 → 开大
	_check(g.is_ult_casting(), "条满 → 进入太阳舞演出")
	var in_ult_cast: int = g.skill_cast
	_check(in_ult_cast == pre_ult_cast + 1,
		"开大只 +1 次发起，没顺带放光矢（%d → %d）" % [pre_ult_cast, in_ult_cast])

	# 演出期间：冷却每帧都塞成「好了」，逼它去放 —— 一次都不许放
	var guard_cast: int = g.skill_cast
	for _gi in 60:
		g.beam_cd_t = 0.0
		_tick(1.0 / 60.0)
	_check(g.skill_cast == guard_cast,
		"演出 1 秒内一次别的技能都没放（发起 %d → %d）" % [guard_cast, g.skill_cast])

	# 演出期间：速度降到 ult_speed（speed_now 是 main 锁速度的唯一源头）
	_check(is_equal_approx(g.speed_now(), 100.0),
		"演出中 speed_now() = 100（%.1f）" % g.speed_now())
	g.vel = Vector2(1, 0) * g.travel_speed
	main._hold_speed(g)
	_check(absf(g.vel.length() - 100.0) < 0.5,
		"演出中实际速度真被锁到 100（%.1f，原本 %.1f）" % [g.vel.length(), g.travel_speed])

	# 演出结束：速度还回去，技能解锁
	var back_frames: int = _tick_until(func(): return not g.is_ult_casting(), 900)
	_check(back_frames > 0, "演出会自己结束（%d 帧后）" % back_frames)
	_check(is_equal_approx(g.speed_now(), g.travel_speed),
		"演出结束 → 速度恢复成 travel_speed（%.1f）" % g.speed_now())
	var free_cast: int = g.skill_cast
	g.beam_cd_t = 0.0
	_tick(1.0 / 60.0)
	_check(g.skill_cast > free_cast, "演出结束 → 光矢立刻能放（发起 %d → %d）"
		% [free_cast, g.skill_cast])
	g._drop_fx()

	# ═══════════ ⑰ 永恒彩虹（技能三）：单体弹药，碰到人造成伤害就消失 ═══════════
	print("\n[⑰] 永恒彩虹：单体弹药，碰到人造成伤害就消失")
	_rb_allow = true
	g.on_spawn()
	g.alive = true
	g.beam_cd_t = 9999.0            # 别让光矢插进来
	g.rainbow_cd_t = 0.0            # 冷却已到
	g.rainbow_cd = 8.0
	g.rainbow_stars = 13.0
	g.rainbow_damage = 4.0
	g.ult_energy = 0.0
	g.skill_cast = 0
	g.skill_hit = 0
	# ⚠⚠ 临时把大招条拉高：13 颗弹药全命中 = 13×10 = 130 能量 > ult_need(100)，
	#   条一满太阳舞就自动开 → _cast() 自己会记 1 次发起 → 发起数变成 14，
	#   断言「13 颗 = 13 次发起」就废了。这里先按住大招，测完再恢复。
	var rb_ult_need_save: float = g.ult_need
	g.ult_need = 9999.0
	# ⚠⚠ 敌人必须放在【女皇当前所在位置】旁边，不能写死坐标：
	#   女皇在前面十几节里被 vel 带着漂走了（base 的 update 每帧 pos += vel*dt），
	#   写死 (410,410) 会离它几百像素远 → 弹药螺旋甩出去根本够不着 →
	#   「掉血 / 命中 / 攒能量」三条全红，但代码本身没问题（2026-11-07 栽过）。
	#   放在旁边 50px：第一颗弹药刚出发就在这个范围内，一定能碰到。
	var rb_foe = _plain(g.pos + Vector2(50, 0), 2)
	rb_foe.hp = 4000.0
	rb_foe.max_hp = 4000.0
	main.balls = [g, rb_foe]
	# ⚠⚠ 一起出发（用户 2026-11-07：「所有弹药是一起出来的，一起，不是你这样一圈出来的」）：
	#   stagger = 0 → 13 颗同一刻出发 → t_now 全相同 → 半径相同、角度各差 360/13 度
	#   → 是一个【整齐的圆环】一起往外扩。这才是用户要的。
	#   断言：13 颗的半径必须【完全相同】（不同就说明还是错峰在爬）。
	g.rainbow_stagger = 0.0
	g.dmg_dealt = 0.0
	for _fi in 30:
		_tick(1.0 / 60.0)
	_check(g._rainbow_fx != null and g._rainbow_fx.is_casting(),
		"冷却到点 → 自动放一次彩虹")
	# ⚠ 一起出发 → 13 颗的半径完全相同 → 围成一个整齐的圆环
	var rb_r0: float = -1.0
	var rb_same := true
	var rb_live := 0
	for _ri in g._rainbow_fx.star_count:
		if not g._rainbow_fx.star_is_alive(_ri):
			continue
		rb_live += 1
		var rr: float = g._rainbow_fx.star_world_pos(_ri).distance_to(g.pos)
		if rb_r0 < 0.0:
			rb_r0 = rr
		elif absf(rr - rb_r0) > 0.5:
			rb_same = false
	_check(rb_same, "13 颗一起出发 → 半径全相同（围成整齐圆环，实测差 %.2f）"
		% (0.0 if rb_same else 999.0))
	# ⚠ 轨迹半径也改成按【自身半径】算（2026-11-07 用户）：
	#   球把 radius 交给特效的 base_radius，最大半径 = radius × rainbow_radius_radii
	_check(is_equal_approx(g._rainbow_fx.base_radius, g.radius),
		"彩虹基准 = 球的自身半径（%.1f）" % g._rainbow_fx.base_radius)
	_check(is_equal_approx(g._rainbow_fx.radius_world(), g.radius * g.rainbow_radius_radii),
		"彩虹最大半径 = 自身半径 × 倍数（%.1f = %.0f × %.2f）"
		% [g._rainbow_fx.radius_world(), g.radius, g.rainbow_radius_radii])
	_check(g.skill_cast == 13, "每颗弹药记一次发起（13 颗 → %d 次）" % g.skill_cast)
	_check(rb_foe.hp < 4000.0, "弹药碰到人 → 掉血（4000 → %.1f）" % rb_foe.hp)
	_check(g.skill_hit >= 1, "命中记一次（%d 次）" % g.skill_hit)
	_check(g.ult_energy > 0.0, "命中也能攒大招条（%.1f）" % g.ult_energy)
	var rb_dead := 0
	for _ri in g._rainbow_fx.star_count:
		if not g._rainbow_fx.star_is_alive(_ri):
			rb_dead += 1
	_check(rb_dead >= 1, "造成伤害 → 那颗弹药立刻消失（%d 颗没了）" % rb_dead)
	_check(g.rainbow_cd_t > 0.0, "放完进入冷却（%.1f 秒）" % g.rainbow_cd_t)
	# 恢复大招条门槛（后面几节还要测「条满 → 进太阳舞」）
	g.ult_need = rb_ult_need_save

	# ⚠⚠ 2026-11-07 用户改口：永恒彩虹【不影响】光矢 —— 彩虹在演，光矢到点照放
	# ⚠ 前面十几节女皇被 vel 带着漂出场地了 → 光矢按场地裁剪会整组丢掉（0 组）。
	#   这一段只看闸门，把双方一起摆回场地正中（相对位置，不写死绝对坐标）
	g.pos = main.ARENA.get_center()
	rb_foe.pos = g.pos + Vector2(120, 0)
	# ⚠⚠ 必须先把大招按住再测：上一节 13 颗弹药命中攒了 130 能量，
	#   条一到 100 就会自动开太阳舞 → 太阳舞封技，光矢又被挡住，
	#   断言会红成「彩虹期间不放光矢」的假象（2026-11-07 栽过）
	g.ult_need = 9999.0
	g.ult_energy = 0.0
	var rb_casts0: int = g.skill_cast
	for _bi in 30:
		g.beam_cd_t = 0.0
		_tick(1.0 / 60.0)
	_check(g.is_rainbow_casting(), "这 30 帧里彩虹还在演（前提别跑掉）")
	_check(g._beams.size() >= 1, "彩虹演出期间光矢照常放（在飞 %d 组）" % g._beams.size())
	_check(g.skill_cast > rb_casts0, "光矢的发起点数照记（%d → %d）" % [rb_casts0, g.skill_cast])
	# 反过来也一样：光矢在飞的时候，彩虹到 CD 直接放，不等光矢打完
	g._rainbow_fx.stop()
	g.rainbow_cd_t = 0.0
	g.beam_cd_t = 0.0
	_tick(1.0 / 60.0)
	_check(g.is_rainbow_casting() and g._beams.size() >= 1,
		"光矢在飞 + 彩虹到点 → 两个同时在演（光矢 %d 组）" % g._beams.size())

	# 太阳舞期间：新技能也一样不放
	g._rainbow_fx.stop()
	g.rainbow_cd_t = 0.0
	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	_tick(1.0 / 60.0)
	_check(g.is_ult_casting(), "条满 → 进入太阳舞演出")
	g.rainbow_cd_t = 0.0
	for _ri2 in 30:
		g.rainbow_cd_t = 0.0
		_tick(1.0 / 60.0)
	_check(not g.is_rainbow_casting(), "太阳舞期间不放彩虹")

	# 演出结束后彩虹能重新放
	var back2: int = _tick_until(func(): return not g.is_ult_casting(), 900)
	_check(back2 > 0, "太阳舞会自己结束（%d 帧后）" % back2)
	g._rainbow_fx.stop()
	g.rainbow_cd_t = 0.0
	_tick(1.0 / 60.0)
	_check(g._rainbow_fx != null and g._rainbow_fx.is_casting(),
		"演出结束 → 彩虹能重新放")
	g._drop_fx()
	_rb_allow = false

	# ═══════════ ⑱ 开大震屏 + 演出期间整段挨打封顶 ═══════════
	print("\n[⑱] 开大那一下震屏 + 演出期间最多吃 ult_dmg_cap 点伤害")
	g.on_spawn()
	g.alive = true
	g.team = 1
	g.hp = 100.0
	g.max_hp = 100.0
	g.radius = 40.0
	g.beam_cd_t = 9999.0
	g.rainbow_cd_t = 9999.0
	g.ult_need = 100.0
	g.ult_dmg_cap = 10.0
	g.ult_shake = 14.0
	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	g._fx = null
	var uz_foe = _plain(g.pos + Vector2(300, 0), 2)
	uz_foe.hp = 4000.0
	uz_foe.max_hp = 4000.0
	main.balls = [g, uz_foe]
	main.shake_t = 0.0
	main.shake_amp = 0.0
	_tick(1.0 / 60.0)
	_check(g.is_ult_casting(), "条满 → 进入太阳舞演出")
	_check(main.shake_t > 0.0, "开大那一帧触发屏幕震动（剩 %.2f 秒 / 振幅 %.0f）"
		% [main.shake_t, main.shake_amp])
	_check(is_equal_approx(g._ult_dmg_left, 10.0), "挨打额度开局 = 10（%.1f）" % g._ult_dmg_left)
	var uz_hp0: float = g.hp
	for _ui in 3:
		main.damage(g, 4.0, uz_foe)          # 4 + 4 + 4 本该 12 点
	_check(is_equal_approx(uz_hp0 - g.hp, 10.0),
		"连打 3 下（4+4+4）→ 只掉 10 点（实 %.2f）" % (uz_hp0 - g.hp))
	var uz_hp1: float = g.hp
	for _ui2 in 3:
		main.damage(g, 4.0, uz_foe)
	_check(is_equal_approx(g.hp, uz_hp1), "额度用光 → 演出期间再怎么打都不掉血（%.1f）" % g.hp)
	# 演出自己走完 → 额度跟着作废，立刻恢复全额挨打
	var uz_end: int = _tick_until(func(): return not g.is_ult_casting(), 900)
	_check(uz_end > 0, "太阳舞会自己结束（%d 帧后）" % uz_end)
	var uz_hp2: float = g.hp
	main.damage(g, 4.0, uz_foe)
	_check(is_equal_approx(uz_hp2 - g.hp, 4.0), "演出结束 → 恢复全额挨打（掉 %.2f）"
		% (uz_hp2 - g.hp))
	# 震屏要自己收干净、精确复位 —— 不然画面永远歪几像素，出图和回放全跟着偏
	for _ui3 in 40:
		main._tick_shake(1.0 / 60.0)     # ⚠ 不能走 _tick：它不驱动 main 的震动时钟
	_check(main.shake_t <= 0.0 and not main._shake_on,
		"震动收尾精确复位（剩 %.2f 秒 / 还歪着=%s）" % [main.shake_t, str(main._shake_on)])
	main.shake_amp = 0.0

	# ═══════════ ⑲ 附属实体（毛猴）也能打、也能攒能量 ═══════════
	print("\n[⑲] 光女技能能打到毛猴，打到也攒大招条")
	g.on_spawn()
	g.alive = true
	g.team = 1
	g.hp = 100.0
	g.max_hp = 100.0
	g.radius = 40.0
	g.pos = main.ARENA.get_center()
	g.beam_cd_t = 0.0
	g.rainbow_cd_t = 9999.0
	g.ult_need = 9999.0
	g.ult_energy = 0.0
	g.skill_hit = 0
	# ⚠ 用户 2026-11-07：「光女技能打不到毛猴」「打到小猴子不补充能量条」——
	#   根子是光女原来遍历 world.players()（那个集合专门滤掉附属实体）
	var monk = load("res://balls/maohou.gd").new()
	monk.world = main
	monk.team = 2
	monk.is_minion = true
	monk.pos = g.pos + Vector2(120, 0)
	monk.on_spawn()
	main.balls = [g, monk]
	var monk_hp0: float = monk.hp
	for _mi in 20:
		g.beam_cd_t = 0.0
		_tick(1.0 / 60.0)
	_check(monk.hp < monk_hp0, "光矢能打到毛猴（%.1f → %.1f）" % [monk_hp0, monk.hp])
	_check(g.ult_energy > 0.0, "打到毛猴照样攒大招条（%.1f）" % g.ult_energy)
	_check(g.skill_hit > 0, "打到毛猴也算命中（%d 次）" % g.skill_hit)
	g._drop_fx()
	g._beams.clear()

	# ═══════════ ⑳ 低血狂暴：太阳舞更亮 + 变纯光 + 伤害翻倍 ═══════════
	# 用户 2026-11-07：「光女血量低于10点时，释放的太阳舞变的更亮，
	#   彩色光芒变得像太阳一般的纯光芒，伤害翻倍」
	print("\n[⑳] 血量低于 10 点时的太阳舞")
	g.on_spawn()
	g.alive = true
	g.hp = g.max_hp
	g.ult_need = 100.0
	g.ult_energy = 100.0
	g.ult_lowhp = 10.0
	g.ult_lowhp_dmg = 2.0
	g.ult_lowhp_glow = 1.35
	g.multi_bonus = 0.5
	g.blade_damage = 4.0
	g.rainbow_cd_t = 9999.0
	g.beam_cd_t = 9999.0
	main.balls = [g]
	# 满血：普通形态
	g.hp = g.max_hp
	g._cast()
	_check(g._fx != null, "满血也能正常开大")
	_check(not g._ult_low_hp, "满血 → 不算濒死")
	_check(is_equal_approx(g._ult_dmg_mult, 1.0), "满血 → 伤害不翻倍（×%.2f）" % g._ult_dmg_mult)
	_check(not bool(g._fx.enraged), "满血 → 不强制离开彩虹/金配色")
	_check(is_equal_approx(g._fx.pure_mix, 0.0), "满血 → 纯光混合 = 0（保持原样）")
	var normal_int: float = g._fx.intensity
	var normal_dmg: float = g.hit_damage(1)
	_check(is_equal_approx(normal_dmg, 4.0), "满血 1 根刃 = 基础 4.0（实 %.2f）" % normal_dmg)
	g._drop_fx()

	# 濒死（血量 9，低于阈值 10）
	g.hp = 9.0
	g.ult_energy = 100.0
	g._cast()
	_check(g._ult_low_hp, "血量 9 < 10 → 判定为濒死")
	_check(is_equal_approx(g._ult_dmg_mult, 2.0), "濒死 → 伤害倍数 2.0（实 %.2f）" % g._ult_dmg_mult)
	_check(is_equal_approx(g.hit_damage(1), 8.0),
		"濒死 1 根刃 = 8.0（原本 4.0，翻倍）实 %.2f" % g.hit_damage(1))
	_check(is_equal_approx(g.hit_damage(2), 12.0),
		"濒死 2 根刃 = 12.0（原本 6.0，翻倍）实 %.2f" % g.hit_damage(2))
	_check(g._fx.pure_mix > 0.99, "濒死 → 纯光混合 = 1（彩与金全收掉）实 %.2f" % g._fx.pure_mix)
	_check(bool(g._fx.enraged), "濒死 → 强制离开彩虹配色（金/纯光底）")
	_check(g._fx.intensity > normal_int * 1.2,
		"濒死 → 更亮（%.3f > %.3f × 1.2）" % [g._fx.intensity, normal_int])
	_check(is_equal_approx(g._fx.intensity, normal_int * g.ult_lowhp_glow),
		"亮度 = 平常 × ult_lowhp_glow（%.3f）" % g._fx.intensity)
	# 阈值边界：正好 10 点不算，9.99 才算
	g._drop_fx()
	g.hp = 10.0
	g.ult_energy = 100.0
	g._cast()
	_check(not g._ult_low_hp, "正好 10 点 → 不算濒死（严格小于）")
	g._drop_fx()
	g.hp = 9.99
	g.ult_energy = 100.0
	g._cast()
	_check(g._ult_low_hp, "9.99 点 → 算濒死")
	# 演出结束要把倍数收回去，别挂到下一轮
	g._drop_fx()
	_check(is_equal_approx(g._ult_dmg_mult, 1.0), "演出结束 → 伤害倍数收回 1.0（实 %.2f）" % g._ult_dmg_mult)
	_check(is_equal_approx(g.hit_damage(1), 4.0), "演出结束 → 1 根刃回到 4.0（实 %.2f）" % g.hit_damage(1))
	# 阈值做成参数：调 0 就等于关掉这个机制
	g.hp = 5.0
	g.ult_lowhp = 0.0
	g.ult_energy = 100.0
	g._cast()
	_check(not g._ult_low_hp, "阈值调成 0 → 关掉濒死机制")
	g._drop_fx()
	g.ult_lowhp = 10.0

	# ═══════════ ㉑ 濒死 buff 也管另外两个技能 + 屏幕震动 ═══════════
	# 用户 2026-11-07：「把这个 buff 作用于另外两个技能，只要血量低于这个值，
	#   特效就和太阳舞一样；血量低于阈值屏幕震动」
	print("\n[㉑] 濒死：光矢 / 永恒彩虹也变纯光 + 屏幕震动")
	g.on_spawn()
	g.alive = true
	g.ult_need = 9999.0
	g.ult_energy = 0.0
	g.rainbow_cd_t = 9999.0
	g.beam_cd_t = 0.0
	g.beam_intensity = 1.0
	g.ult_lowhp = 10.0
	g.ult_lowhp_glow = 1.35
	g.ult_lowhp_shake = 4.0
	# ⚠ 光矢要有个敌人才打得出来（`_fire_beams()` 没目标直接 return false）
	# ⚠ 彩虹那条冷却每帧会被 `_tick` 强制推成 9999，这段必须开 _rb_allow 闸门
	var low_foe = _plain(g.pos + Vector2(150, 0), 2)
	low_foe.hp = 9999.0
	low_foe.max_hp = 9999.0
	main.balls = [g, low_foe]
	_rb_allow = true

	# ── 满血：光矢保持原色、不震屏
	g.hp = g.max_hp
	g.on_spawn()
	g.alive = true
	g.hp = g.max_hp
	g.ult_need = 9999.0
	main.shake_t = 0.0
	g.rainbow_cd_t = 9999.0
	g.beam_cd_t = 0.0
	for _i in 6:
		g.beam_cd_t = 0.0
		_tick(1.0 / 60.0)
	_check(not g.is_enraged_low(), "满血 → 不是濒死")
	_check(g._arrow_fx != null and is_instance_valid(g._arrow_fx),
		"光矢载体已经建起来了（后面才好查 uniform）")
	var full_pure: float = float(g._arrow_fx._mat.get_shader_parameter("pure_mix"))
	var full_int: float = float(g._arrow_fx._mat.get_shader_parameter("intensity"))
	_check(is_equal_approx(full_pure, 0.0), "满血 → 光矢纯光混合 = 0（保持原来的彩色）实 %.2f" % full_pure)
	_check(is_equal_approx(full_int, g.beam_intensity),
		"满血 → 光矢亮度 = beam_intensity（%.2f）" % full_int)
	_check(is_equal_approx(float(main.shake_t), 0.0), "满血 → 屏幕不震（剩 %.2f 秒）" % main.shake_t)

	# ── 掉到 9 点的那【一帧】震一下（边沿触发，2026-11-07 用户改口：
	#    「只要低于阈值震一下，不要一直震」）
	g.hp = 9.0
	g._low_was = false
	main.shake_t = 0.0
	main.shake_amp = 0.0
	for _i in 6:
		g.beam_cd_t = 0.0
		_tick(1.0 / 60.0)
	_check(g.is_enraged_low(), "血量 9 → 濒死状态")
	var low_pure: float = float(g._arrow_fx._mat.get_shader_parameter("pure_mix"))
	var low_int: float = float(g._arrow_fx._mat.get_shader_parameter("intensity"))
	_check(is_equal_approx(low_pure, 1.0), "濒死 → 光矢纯光混合 = 1（彩与金全收掉）实 %.2f" % low_pure)
	_check(low_int > full_int * 1.2, "濒死 → 光矢更亮（%.2f > %.2f × 1.2）" % [low_int, full_int])
	_check(is_equal_approx(low_int, g.beam_intensity * g.ult_lowhp_glow),
		"光矢亮度 = beam_intensity × ult_lowhp_glow（%.2f）" % low_int)
	_check(float(main.shake_t) > 0.0, "刚跌破阈值 → 震了一下（剩 %.2f 秒）" % main.shake_t)
	_check(is_equal_approx(float(main.shake_amp), g.ult_lowhp_shake),
		"震动幅度 = ult_lowhp_shake（%.1f）" % main.shake_amp)

	# ── 一直在阈值下面 → 不再重复震（「不要一直震」）
	main.shake_t = 0.0
	main.shake_amp = 0.0
	for _i2 in 90:                        # 1.5 秒，远长于一次震动（0.26 秒）
		g.beam_cd_t = 0.0
		_tick(1.0 / 60.0)
	_check(g.is_enraged_low(), "1.5 秒后仍然是濒死状态（别是回血了自己跑掉）")
	_check(is_equal_approx(float(main.shake_t), 0.0),
		"一直濒死 → 不会重复震（剩 %.2f 秒）" % main.shake_t)

	# ── 永恒彩虹：濒死时同样变纯光
	g.rainbow_cd_t = 0.0
	g.rainbow_damage = 0.0
	for _i3 in 4:
		_tick(1.0 / 60.0)
	if g._rainbow_fx != null and is_instance_valid(g._rainbow_fx):
		_check(g.is_rainbow_casting(), "濒死时彩虹照样能放（闸门没被误伤）")
		_check(is_equal_approx(g._rainbow_fx.pure_mix, 1.0),
			"濒死 → 彩虹也是纯光（pure_mix = %.2f）" % g._rainbow_fx.pure_mix)
		_check(is_equal_approx(float(g._rainbow_fx._mat.get_shader_parameter("pure_mix")), 1.0),
			"纯光已经喂进彩虹 shader 了")
		# 回血之后要自己变回彩色
		g.hp = g.max_hp
		_tick(1.0 / 60.0)
		_check(is_equal_approx(g._rainbow_fx.pure_mix, 0.0),
			"回血到满 → 彩虹自己变回彩色（pure_mix = %.2f）" % g._rainbow_fx.pure_mix)
		g._rainbow_fx.stop()

	# ── 回血出去、再掉回阈值 → 又震一次（边沿状态要能重置）
	main.shake_t = 0.0
	g.hp = 9.0
	_tick(1.0 / 60.0)
	_check(float(main.shake_t) > 0.0, "掉出去再掉回来 → 又震一下（剩 %.2f 秒）" % main.shake_t)

	# ── 震动幅度调 0 → 不震（给用户一个关掉的开关）
	g.hp = g.max_hp
	g._low_was = false
	g.ult_lowhp_shake = 0.0
	main.shake_t = 0.0
	g.hp = 9.0
	_tick(1.0 / 60.0)
	_check(is_equal_approx(float(main.shake_t), 0.0),
		"ult_lowhp_shake = 0 → 跌破阈值也不震（剩 %.2f 秒）" % main.shake_t)
	g.ult_lowhp_shake = 4.0

	# ── 死掉的球不再震（别留幽灵震动）
	g.alive = false
	main.shake_t = 0.0
	g.hp = 1.0
	_tick(1.0 / 60.0)
	_check(is_equal_approx(float(main.shake_t), 0.0), "球死了 → 不再震")
	g.alive = true

	# ── 濒死时放太阳舞：走的是 ult_shake（14），不是 ult_lowhp_shake（4）
	#    「震动只有两种情况：低于阈值的一瞬间，以及释放太阳舞」
	g.hp = 100.0
	g.max_hp = 100.0
	g.hp = 9.0                          # 先跌破阈值把边沿用掉
	g._low_was = true
	g._beams.clear()
	g._fx = null
	g.ult_need = 100.0
	g.ult_energy = 100.0
	g.ult_shake = 14.0
	main.shake_t = 0.0
	main.shake_amp = 0.0
	_tick(1.0 / 60.0)
	_check(g.is_ult_casting(), "濒死时太阳舞照样能放")
	_check(is_equal_approx(float(main.shake_amp), g.ult_shake),
		"濒死放太阳舞 → 振幅取 ult_shake（%.1f）而不是 ult_lowhp_shake" % main.shake_amp)
	g._drop_fx()
	main.shake_t = 0.0
	main.shake_amp = 0.0
	_rb_allow = false
	g._drop_fx()
	g._beams.clear()

	# ═══════════ ㉒ 白光放太阳舞期间打不死（血量下限 0.1） ═══════════
	# 用户 2026-11-07：「白光状态下释放太阳舞期间不会死亡，血量最低降至 0.1」
	print("\n[㉒] 白光状态放太阳舞：整段打不死，血量最低 0.1")
	g.alive = true
	g.pending_death = false
	g.death_order = 0
	g.on_spawn()
	g.alive = true
	g.hp = 100.0
	g.max_hp = 100.0
	g.ult_need = 100.0
	g.ult_energy = 0.0
	g.ult_lowhp = 10.0
	g.ult_lowhp_floor = 0.1
	g.ult_dmg_cap = 100.0                 # 先把「整段最多吃 10 点」这个闸门让开，
	g.beam_cd_t = 9999.0                  # 单独验血量下限
	g.rainbow_cd_t = 9999.0
	g._fx = null
	g.hp = 5.0                            # 白光状态（5 < 10）
	g._low_was = true
	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	main.shake_t = 0.0
	var floor_foe = _plain(g.pos + Vector2(300, 0), 2)
	floor_foe.hp = 9999.0
	floor_foe.max_hp = 9999.0
	main.balls = [g, floor_foe]
	_tick(1.0 / 60.0)
	_check(g.is_ult_casting(), "白光状态下太阳舞能放起来")
	_check(is_equal_approx(g.hp_floor(), 0.1), "演出期间血量下限 = 0.1（实 %.2f）" % g.hp_floor())
	for _fi in 20:                        # 5 血扛 20 下 × 5 点 = 100 点
		main.damage(g, 5.0, floor_foe)
	_check(g.alive and g.hp > 0.0, "连打 20 下（100 点）→ 还活着（血 %.2f）" % g.hp)
	_check(is_equal_approx(g.hp, 0.1), "血量正好卡在下限 0.1（实 %.2f）" % g.hp)
	_check(g.is_enraged_low(), "打完还是白光状态（没掉了变脸）")

	# 演出结束 → 恢复成打得死（血量停在 0.1，下一发就没了）
	var f_end: int = _tick_until(func(): return not g.is_ult_casting(), 900)
	_check(f_end > 0, "太阳舞会自己结束（%d 帧后）" % f_end)
	_check(is_equal_approx(g.hp_floor(), 0.0), "演出结束 → 血量下限撤销（实 %.2f）" % g.hp_floor())
	main.damage(g, 5.0, floor_foe)
	_check(not g.alive, "演出结束后同一发就能打死（血 %.2f / alive=%s）"
		% [g.hp, str(g.alive)])

	# 白光但【没在演太阳舞】→ 没有兜底
	g.alive = true
	g.pending_death = false
	g.death_order = 0
	g._fx = null
	g._ult_low_hp = false
	g.hp = 5.0
	_tick(1.0 / 60.0)
	_check(is_equal_approx(g.hp_floor(), 0.0), "白光但没放太阳舞 → 没有血量下限")
	main.damage(g, 5.0, floor_foe)
	_check(not g.alive, "白光但没放太阳舞 → 照常会被打死")

	# 不是白光（20 血，高于阈值）放太阳舞 → 按普通规则会被打死
	g.alive = true
	g.pending_death = false
	g.death_order = 0
	g.hp = 20.0
	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	g._fx = null
	_tick(1.0 / 60.0)
	_check(g.is_ult_casting(), "非白光也能放太阳舞")
	_check(is_equal_approx(g.hp_floor(), 0.0), "非白光放太阳舞 → 没有血量下限（实 %.2f）" % g.hp_floor())
	for _fi2 in 8:                        # 20 血扛 8 下 × 5 点
		main.damage(g, 5.0, floor_foe)
	_check(not g.alive, "非白光放太阳舞 → 打得死（血 %.2f / alive=%s）"
		% [g.hp, str(g.alive)])

	# 下限参数调 0 → 白光放太阳舞也会被打死（给自己留的开关）
	g.alive = true
	g.pending_death = false
	g.death_order = 0
	g.hp = 5.0
	g.ult_lowhp_floor = 0.0
	g.ult_cd_t = 0.0                 # 测的是别的旋钮，先把内置冷却让开（㉔ 才测它）
	g.ult_energy = g.ult_need
	g._fx = null
	g._low_was = true
	_tick(1.0 / 60.0)
	_check(g.is_ult_casting(), "下限调 0 时太阳舞照样能放")
	_check(is_equal_approx(g.hp_floor(), 0.0), "ult_lowhp_floor = 0 → 没有下限")
	for _fi3 in 4:
		main.damage(g, 5.0, floor_foe)
	_check(not g.alive, "ult_lowhp_floor = 0 → 白光下也会被打死（给用户的开关）")
	g.ult_lowhp_floor = 0.1
	g.alive = false

	# ═══════════ ㉓ 濒死翻倍也要管另外两个技能 ═══════════
	# 用户 2026-11-07：「白光伤害翻倍怎么没在其他两个技能上体现」
	print("\n[㉓] 濒死伤害翻倍：光矢 / 永恒彩虹 也乘 ult_lowhp_dmg")
	g.alive = true
	g.pending_death = false
	g.death_order = 0
	g.on_spawn()
	g.alive = true
	g.ult_need = 9999.0
	g.ult_energy = 0.0
	g.beam_cd_t = 9999.0                 # 都手动调，别让 update() 自己放
	g.rainbow_cd_t = 9999.0
	g.beam_damage = 3.0
	g.rainbow_damage = 4.0
	g.ult_lowhp = 10.0
	g.ult_lowhp_dmg = 2.0
	g.hp = g.max_hp
	g._drop_fx()

	# 造一条水平穿过球心的光，直接喂给结算函数（躲开 _fire_beams 的随机方向）
	var dfoe = _plain(g.pos + Vector2(160, 0), 2)
	dfoe.hp = 1000.0
	dfoe.max_hp = 1000.0
	main.balls = [g, dfoe]
	var mk_line := func() -> Dictionary:
		return {"a": g.pos + Vector2(-200, 0), "b": g.pos + Vector2(400, 0),
			"hit": {}, "landed": false}

	# ── 光矢：满血不翻倍 / 濒死翻倍
	g.hp = g.max_hp
	var d0: float = dfoe.hp
	g._beam_line_hit({}, mk_line.call(), 1.0)
	_check(is_equal_approx(d0 - dfoe.hp, g.beam_damage),
		"满血光矢 → 掉 beam_damage（%.2f）" % (d0 - dfoe.hp))
	dfoe.hp = 1000.0
	g.hp = 5.0
	var d1: float = dfoe.hp
	g._beam_line_hit({}, mk_line.call(), 1.0)
	_check(is_equal_approx(d1 - dfoe.hp, g.beam_damage * g.ult_lowhp_dmg),
		"濒死光矢 → ×%.1f（掉了 %.2f）" % [g.ult_lowhp_dmg, d1 - dfoe.hp])
	_check(is_equal_approx(g.lowhp_dmg_mult(), 2.0),
		"lowhp_dmg_mult() = %.2f（另外两个技能共用这一个口径）" % g.lowhp_dmg_mult())

	# ── 永恒彩虹：满血不翻倍 / 濒死正好 ×2
	#   （一次结算会把范围内所有星弹都打出去，所以量「这一轮总量」再比倍数）
	_rb_allow = true
	g.beam_cd_t = 9999.0
	g.hp = g.max_hp
	var rb_full: float = _rainbow_burst()
	_check(rb_full >= g.rainbow_damage - 0.01,
		"满血彩虹 → 一轮打掉 %.2f（单颗 %.1f，吃了 %.0f 颗）"
		% [rb_full, g.rainbow_damage, rb_full / maxf(g.rainbow_damage, 0.001)])
	g.hp = 5.0
	var rb_low: float = _rainbow_burst()
	_check(is_equal_approx(rb_low, rb_full * g.ult_lowhp_dmg),
		"濒死彩虹 → 正好 ×%.1f（%.2f → %.2f）" % [g.ult_lowhp_dmg, rb_full, rb_low])

	# ── 倍数参数调回 1 → 谁都不翻倍
	g.ult_lowhp_dmg = 1.0
	g.hp = 5.0
	_check(is_equal_approx(g.lowhp_dmg_mult(), 1.0),
		"ult_lowhp_dmg = 1 → 濒死也不翻倍（实 %.2f）" % g.lowhp_dmg_mult())
	var dfoe2 = _plain(g.pos + Vector2(160, 0), 2)
	dfoe2.hp = 1000.0
	dfoe2.max_hp = 1000.0
	main.balls = [g, dfoe2]
	g._beams.clear()
	_rb_allow = false
	g._rainbow_fx.stop()
	var d2: float = dfoe2.hp
	g._beam_line_hit({}, mk_line.call(), 1.0)
	_check(is_equal_approx(d2 - dfoe2.hp, g.beam_damage),
		"倍数 = 1 时濒死光矢仍是原伤害（掉了 %.2f）" % (d2 - dfoe2.hp))
	g.ult_lowhp_dmg = 2.0
	g.hp = g.max_hp

	# ═══════════ ㉔ 太阳舞内置冷却（演出结束之后再等 5 秒） ═══════════
	# 用户 2026-11-07：「太阳舞内置cd，至少5秒才能释放一次，如果5秒内充能完毕则憋着」
	# 第二次拍板：「是释放完之后才开始计时5秒」—— 从释放起算的话 3 秒演出吃掉大半冷却，
	#   实际只等 1.9 秒，等于没做。
	print("\n[㉔] 太阳舞内置冷却：演出结束才开始计时，条满也憋着")
	g.alive = true
	g.pending_death = false
	g.death_order = 0
	g.on_spawn()
	g.alive = true
	g.hp = g.max_hp
	g.max_hp = 100.0
	g.beam_cd_t = 9999.0
	g.rainbow_cd_t = 9999.0
	g.ult_need = 100.0
	g.ult_cd = 5.0
	g.ult_cd_t = 0.0
	g.ult_energy = g.ult_need
	g._fx = null
	var cd_foe = _plain(g.pos + Vector2(300, 0), 2)
	cd_foe.hp = 9999.0
	cd_foe.max_hp = 9999.0
	main.balls = [g, cd_foe]
	_tick(1.0 / 60.0)
	_check(g.is_ult_casting(), "第一发：开局没有冷却，条满就放")
	_check(g.ult_cd_t <= 0.0,
		"演出期间冷却还没开始走（剩 %.2f 秒）" % g.ult_cd_t)

	# 演出自己走完（约 3 秒）→ 这一帧冷却才刚满上
	var cd_end: int = _tick_until(func(): return not g.is_ult_casting(), 900)
	_check(cd_end > 0, "太阳舞会自己结束（%d 帧后）" % cd_end)
	var end_t: float = main.game_time
	_check(g.ult_cd_t > g.ult_cd - 0.1,
		"演出结束那一帧冷却才满上（剩 %.2f 秒）—— 起点是「放完」不是「放」" % g.ult_cd_t)

	# 条满了但冷却没好 → 憋着，不硬放，也不丢能量
	g.ult_energy = g.ult_need
	var hold := 0
	while g.ult_cd_t > 0.35 and hold < 600:      # 留 0.35 秒余量，别在临界帧上抖
		_tick(1.0 / 60.0)
		hold += 1
	_check(g._fx == null, "条满但冷却没好 → 憋着不放")
	_check(is_equal_approx(g.ult_energy, g.ult_need),
		"憋着期间能量不溢出、不丢（%.1f / %.1f）" % [g.ult_energy, g.ult_need])

	# 熬到冷却到点 → 自己放出去；量「演出结束 → 下一次释放」的真实间隔
	var cd_wait: int = _tick_until(func(): return g._fx != null, 240)
	_check(cd_wait > 0, "冷却到点 → 自动放出去（又等了 %d 帧）" % cd_wait)
	var gap: float = main.game_time - end_t
	_check(absf(gap - g.ult_cd) < 0.05,
		"演出结束到下一次释放实际等了 %.2f 秒（应 = ult_cd %.1f）" % [gap, g.ult_cd])
	_check(gap > 4.5,
		"这 5 秒是【净等】（%.2f 秒），没被演出时长吃掉" % gap)

	# 冷却调 0 → 条满立刻能放（这个旋钮能整个关掉）
	g._drop_fx()
	g.ult_cd = 0.0
	g.ult_cd_t = 0.0
	g.ult_energy = g.ult_need
	g._fx = null
	_tick(1.0 / 60.0)
	_check(g.is_ult_casting(), "ult_cd = 0 → 条满立刻放（冷却这个旋钮能关掉）")
	g._drop_fx()
	g.ult_cd = 5.0
	g.ult_cd_t = 0.0
	main.shake_t = 0.0
	main.shake_amp = 0.0

	# ═══════════ ㉕ 演出途中掉到阈值以下 → 立刻切白光 ═══════════
	# 用户 2026-11-07：「大于10血释放技能或者太阳舞，结果在释放途中降到了10一下
	#   就立马切换白光，哪怕已经释放或者正在释放」
	print("\n[㉕] 演出途中掉进阈值 → 当场变白光（不用等下一发）")
	g.alive = true
	g.pending_death = false
	g.death_order = 0
	g.on_spawn()
	g.alive = true
	g.hp = 100.0
	g.max_hp = 100.0
	g.beam_cd_t = 9999.0
	g.rainbow_cd_t = 9999.0
	g.ult_need = 100.0
	g.ult_cd = 0.0
	g.ult_cd_t = 0.0
	g.ult_lowhp = 10.0
	g.ult_lowhp_dmg = 2.0
	g.ult_lowhp_glow = 1.35
	g.ult_energy = g.ult_need
	g._fx = null
	var mid_foe = _plain(g.pos + Vector2(300, 0), 2)
	mid_foe.hp = 9999.0
	mid_foe.max_hp = 9999.0
	main.balls = [g, mid_foe]
	_tick(1.0 / 60.0)
	_check(g.is_ult_casting(), "满血放太阳舞（先按非白光开演）")
	_check(is_equal_approx(float(g._fx.pure_mix), 0.0), "开演时是彩色（pure_mix = 0.00）")
	_check(is_equal_approx(float(g._fx.intensity), 0.72), "开演时基准亮度（%.2f）" % g._fx.intensity)
	_check(is_equal_approx(g._ult_dmg_mult, 1.0), "开演时不翻倍（×%.1f）" % g._ult_dmg_mult)

	# 演出【中途】掉到 5 血 → 同一帧就该变白光
	main.shake_t = 0.0
	g.hp = 5.0
	_tick(1.0 / 60.0)
	_check(g.is_ult_casting(), "演出没被打断（刃照样转）")
	_check(is_equal_approx(float(g._fx.pure_mix), 1.0),
		"中途掉血 → 当场变纯光（pure_mix = %.2f）" % g._fx.pure_mix)
	_check(is_equal_approx(float(g._fx.intensity), 0.72 * g.ult_lowhp_glow),
		"当场提亮（%.3f = 0.72 × %.2f）" % [g._fx.intensity, g.ult_lowhp_glow])
	_check(is_equal_approx(g._ult_dmg_mult, g.ult_lowhp_dmg),
		"这一发剩下的伤害也当场翻倍（×%.1f）" % g._ult_dmg_mult)
	_check(is_equal_approx(g.hit_damage(1), g.blade_damage * g.ult_lowhp_dmg),
		"接下来每一刀都是 %.1f（基础 %.1f × %.1f）"
		% [g.hit_damage(1), g.blade_damage, g.ult_lowhp_dmg])
	_check(g._ult_low_hp and is_equal_approx(g.hp_floor(), g.ult_lowhp_floor),
		"打不死的下限也当场生效（%.1f）" % g.hp_floor())
	_check(float(main.shake_t) > 0.0, "掉进阈值那一下照样震（剩 %.2f 秒）" % main.shake_t)

	# 又回血出去 → 当场变回彩色，不用等下一发
	main.shake_t = 0.0
	g.hp = 100.0
	_tick(1.0 / 60.0)
	_check(is_equal_approx(float(g._fx.pure_mix), 0.0),
		"回血出去 → 当场变回彩色（pure_mix = %.2f）" % g._fx.pure_mix)
	_check(is_equal_approx(g._ult_dmg_mult, 1.0), "倍数也收回 1.0（×%.1f）" % g._ult_dmg_mult)
	_check(is_equal_approx(g.hp_floor(), 0.0), "打不死的下限跟着撤销")

	# 光矢 / 彩虹本来就在命中那一刻现算，这里锁一下「发出去时满血、命中时低血」
	g._drop_fx()
	g.hp = 100.0
	var mfoe = _plain(g.pos + Vector2(160, 0), 2)
	mfoe.hp = 1000.0
	mfoe.max_hp = 1000.0
	main.balls = [g, mfoe]
	g._beams.clear()
	g.hp = 5.0                                    # 光「飞在半路」时掉的血
	var m0: float = mfoe.hp
	g._beam_line_hit({}, {"a": g.pos + Vector2(-200, 0), "b": g.pos + Vector2(400, 0),
		"hit": {}, "landed": false}, 1.0)
	_check(is_equal_approx(m0 - mfoe.hp, g.beam_damage * g.ult_lowhp_dmg),
		"光矢：满血发出、低血命中 → 按命中那一刻翻倍（掉了 %.2f）" % (m0 - mfoe.hp))
	g._drop_fx()
	g.beam_cd_t = 9999.0
	g._beams.clear()
	main.shake_t = 0.0
	main.shake_amp = 0.0

	# ═══════════ ㉖ 白光状态下攻速翻倍 ═══════════
	# 用户 2026-11-07：「加强：白光状态下攻速翻倍」
	#   攻速 = 技能冷却走得快慢（光矢 / 永恒彩虹），**不含**太阳舞的 5 秒内置冷却。
	print("\n[㉖] 白光状态攻击速度：技能冷却走 2 倍快")
	g.alive = true
	g.pending_death = false
	g.death_order = 0
	g.on_spawn()
	g.alive = true
	g.hp = 100.0
	g.max_hp = 100.0
	g.ult_need = 9999.0                  # 别让太阳舞插进来
	g.ult_energy = 0.0
	g.ult_lowhp = 10.0
	# ⚠ `_tick()` 每帧会把彩虹冷却强推成 9999（量冷却的假红踩过），这段开闸门
	_rb_allow = true
	g.ult_lowhp_rate = 2.0
	g.beam_cd = 3.6
	g.rainbow_cd = 3.6
	main.balls = [g]                     # 场上没人 → 光矢不会真放，好量冷却

	# ── 满血：冷却按 1 倍走
	g.hp = g.max_hp
	g.beam_cd_t = 3.0
	g.rainbow_cd_t = 3.0
	_check(is_equal_approx(g.atk_rate_mult(), 1.0),
		"满血 → 攻速 1.0（实 %.2f）" % g.atk_rate_mult())
	var bfs: float = g.beam_cd_t
	var rfs: float = g.rainbow_cd_t
	_tick(1.0 / 60.0)
	_check(absf((bfs - g.beam_cd_t) - 1.0 / 60.0) < 0.001,
		"满血光矢冷却一帧走 1×dt（%.4f）" % (bfs - g.beam_cd_t))
	_check(absf((rfs - g.rainbow_cd_t) - 1.0 / 60.0) < 0.001,
		"满血彩虹冷却一帧走 1×dt（%.4f）" % (rfs - g.rainbow_cd_t))

	# ── 白光：冷却按 2 倍走
	g.hp = 5.0
	g.beam_cd_t = 3.0
	g.rainbow_cd_t = 3.0
	_check(is_equal_approx(g.atk_rate_mult(), 2.0),
		"白光 → 攻速 2.0（实 %.2f）" % g.atk_rate_mult())
	var bls: float = g.beam_cd_t
	var rls: float = g.rainbow_cd_t
	_tick(1.0 / 60.0)
	_check(absf((bls - g.beam_cd_t) - 2.0 / 60.0) < 0.001,
		"白光光矢冷却一帧走 2×dt（%.4f）" % (bls - g.beam_cd_t))
	_check(absf((rls - g.rainbow_cd_t) - 2.0 / 60.0) < 0.001,
		"白光彩虹冷却一帧走 2×dt（%.4f）" % (rls - g.rainbow_cd_t))

	# ── 太阳舞的 5 秒内置冷却【不吃】攻速（那是对玩家的承诺）
	g.hp = 5.0
	g.ult_cd = 5.0
	g.ult_cd_t = 5.0
	_tick(1.0 / 60.0)
	_check(absf((5.0 - g.ult_cd_t) - 1.0 / 60.0) < 0.01,
		"太阳舞内置冷却照旧 1×dt（掉了 %.4f）" % (5.0 - g.ult_cd_t))

	# ── 倍数调 1 → 回到原速（开关）
	g.ult_lowhp_rate = 1.0
	_check(is_equal_approx(g.atk_rate_mult(), 1.0),
		"ult_lowhp_rate = 1 → 白光也不再加速（实 %.2f）" % g.atk_rate_mult())
	g.ult_lowhp_rate = 2.0

	# ── 实战口径：两次光矢之间的间隔，白光应该正好减半
	g.ult_cd_t = 0.0
	g.rainbow_cd_t = 9999.0              # 只数光矢
	var rate_foe = _plain(g.pos + Vector2(120, 0), 2)
	rate_foe.hp = 999999.0
	rate_foe.max_hp = 999999.0
	main.balls = [g, rate_foe]
	g.hp = g.max_hp
	var f_full: int = _frames_to_next_beam(400)
	g.hp = 5.0
	var f_low: int = _frames_to_next_beam(400)
	print("   相邻两发光矢：满血 %d 帧 / 白光 %d 帧" % [f_full, f_low])
	_check(f_full > 0 and f_low > 0, "两次释放都被等到了（%d / %d 帧）" % [f_full, f_low])
	_check(f_full > 0 and absf(float(f_full) / float(f_low) - 2.0) < 0.15,
		"白光释放间隔正好减半（%.2f 倍速）" % (float(f_full) / float(maxf(float(f_low), 1.0))))

	g.hp = g.max_hp
	g.beam_cd_t = 9999.0
	g.rainbow_cd_t = 9999.0
	g._beams.clear()
	g._drop_fx()
	_rb_allow = false
	main.shake_t = 0.0
	main.shake_amp = 0.0

	# ═══════════ ㉗ 光矢索敌：带预判 ═══════════
	#   老版本拿敌人【此刻的位置】当锁定点，可光要 0.12 秒起手 + 最长 0.38 秒传导
	#   才扫到人身上，这段时间它已经跑开了 —— 等于永远打它站过的地方。
	print("\n[㉗] 光矢索敌带预判（打会跑的目标）")
	# ⚠ 这一节到 ⑤ 全部测「锁定点几何」，先把 2026-11-13 新加的随机偏移关掉，
	#   否则锁定点永远不压在球心上，垂距不可能是 0
	g.beam_aim_jitter = 0.0
	g.on_spawn()
	g.beam_aim_jitter = 0.0
	print("   （本节先把索敌随机偏移关掉：beam_aim_jitter = %.2f）" % g.beam_aim_jitter)
	g.alive = true
	g.ult_need = 1000000.0        # 别让太阳舞满条插进来封技
	g.ult_energy = 0.0
	g.rainbow_cd_t = 9999.0
	g._beams.clear()

	var mover = _plain(Vector2(200, 410), 2)
	mover.vel = Vector2(600, 0)   # 对局里飞得快的球就是这个量级
	main.balls = [g, mover]

	# ① 几何：锁定点要挪到「光扫到它那一刻」它会在的地方
	#   ⚠ 光的方向是随机的，挑一组「速度明显垂直于光的朝向」的才有说服力
	#     （速度跟光平行时预判本来就该几乎不动它）
	g.beam_lead = 1.0
	var tried := 0
	while tried < 80:
		g._fire_beams()
		if g._beams.is_empty():
			break
		var nn0: Vector2 = g._beams[g._beams.size() - 1]["nrm"]
		if absf(mover.vel.dot(nn0)) > 350.0:
			break
		g._beams.pop_back()
		tried += 1
	_check(not g._beams.is_empty(), "预判这一发照样铺得出光")
	var lns: Array = []
	if not g._beams.is_empty():
		lns = g._beams[g._beams.size() - 1]["lines"]
	if lns.size() > 0:
		var t_used: float = g._beam_arrival(lns, mover.pos)
		_check(t_used >= 0.115 and t_used <= g.beam_travel_time + 0.13,
			"「光扫到它」的时刻算成 %.3f 秒（起手 0.12 + 传导 ≤ %.2f）"
			% [t_used, g.beam_travel_time])
		var ahead: Vector2 = mover.pos + mover.vel * t_used
		var perp_ahead: float = _min_perp(lns, ahead)
		var perp_now: float = _min_perp(lns, mover.pos)
		# 容差：锁定点沿着光的方向挪动时，这道光被场地裁出来的长度会变一点点，
		# 到达时刻跟着抖一下 —— 二阶误差。原来给 0.35 个半宽（4.5px），实测在
		# 「光的一端正好贴着场边」的那种方向上能到 12px（2026-11-13 加随机偏移后
		# 随机序列变了，挑到这类方向才暴露出来）。放宽到 1.6 个半宽，
		# 仍然远小于下面那条「当前位置已经偏出 100+px」，断言的区分力还在
		_check(perp_ahead < g.beam_width * 1.6,
			"光正好压在预判点上（垂距 %.2f px）" % perp_ahead)
		_check(perp_now > g.beam_width + mover.radius,
			"它此刻站的地方已经不在光上了（偏 %.0f px，一道光才 %.0f 宽）"
			% [perp_now, g.beam_width])

	# ② 不预判时（beam_lead = 0）退化成老行为：锁定点就是当前位置
	# ⚠ ②③⑤ 测的是「锁定点几何」，必须先把 2026-11-13 新加的随机偏移关掉，
	#   不然锁定点永远不压在球心上，垂距不可能是 0
	g.beam_aim_jitter = 0.0
	g._beams.clear()
	g.beam_lead = 0.0
	g._fire_beams()
	var lns0: Array = []
	if not g._beams.is_empty():
		lns0 = g._beams[g._beams.size() - 1]["lines"]
	if lns0.size() > 0:
		_check(_min_perp(lns0, mover.pos) < 1.0,
			"beam_lead = 0 → 锁在当前位置（垂距 %.2f px）" % _min_perp(lns0, mover.pos))

	# ③ 静止的靶子不会被瞎带跑
	g._beams.clear()
	g.beam_lead = 1.0
	mover.vel = Vector2.ZERO
	g._fire_beams()
	var lns_still: Array = []
	if not g._beams.is_empty():
		lns_still = g._beams[g._beams.size() - 1]["lines"]
	if lns_still.size() > 0:
		_check(_min_perp(lns_still, mover.pos) < 1.0, "站着不动的目标锁在它身上（不瞎飘）")

	# ④ 预判点撞墙会折回场地里，绝不会瞄到场外去
	var folded: Vector2 = g._bounce_inside(Vector2(5000, -3000), 50.0)
	_check(folded.x <= main.ARENA.end.x - 49.0 and folded.x >= main.ARENA.position.x + 49.0
		and folded.y <= main.ARENA.end.y - 49.0 and folded.y >= main.ARENA.position.y + 49.0,
		"外推到场外的点被折回场内（%.0f, %.0f）" % [folded.x, folded.y])

	# ⑤ 真打：同一个会跑的目标，预判开 / 关各打 12 发，比总伤害
	var dmg_lead: float = 0.0
	var dmg_off: float = 0.0
	for pass_i in 2:
		g.beam_lead = 1.0 if pass_i == 0 else 0.0
		var tot: float = 0.0
		for _k in 12:
			mover.pos = Vector2(200, 410)
			mover.vel = Vector2(600, 0)
			mover.hp = mover.max_hp
			g._beams.clear()
			g.beam_cd_t = 0.0
			_tick(1.0 / 60.0)          # 这一帧把光放出去
			for _j in 40:              # 让靶子飞 0.67 秒（伤害只在起手+传导那段）
				_push_mover(mover, 1.0 / 60.0)
				_tick(1.0 / 60.0)
			tot += mover.max_hp - mover.hp
		if pass_i == 0:
			dmg_lead = tot
		else:
			dmg_off = tot
	print("   12 发总伤害：预判开 %.0f / 预判关 %.0f" % [dmg_lead, dmg_off])
	_check(dmg_lead > 0.0, "预判开着的时候确实打得到会跑的目标（%.0f）" % dmg_lead)
	_check(dmg_lead > dmg_off * 1.2,
		"预判后命中明显更多（%.0f > %.0f × 1.2）" % [dmg_lead, dmg_off])

	g.beam_lead = 1.0
	g.ult_need = 25.0
	mover.vel = Vector2.ZERO

	# ⑥ 索敌随机偏移（用户 2026-11-13：「索敌太强了……在至少保证大概率命中人的
	#    基础上，让她三道光矢同时命中的概率下降一点」）
	#    口径：跑 1000 轮，看几何上有几道光扫得到这个球（垂距 ≤ 球半径 + 光半宽）
	print("\n[⑥] 索敌随机偏移：三发全中降下来，但至少一发仍然常中")
	mover.pos = Vector2(500, 540)
	mover.vel = Vector2.ZERO
	mover.radius = 50.0
	var N := 1000
	# 扫几档，方便挑默认值（球半径 50 / 光间距 52 / 光半宽 13 的几何）
	var scan := [0.3, 0.5, 0.65, 0.85, 1.0]
	var stat := {}
	for kk in scan:
		g.beam_aim_jitter = float(kk)
		var c3 := 0
		var c2 := 0
		var c1 := 0
		var c0 := 0
		for _k in N:
			g._beams.clear()
			if not g._fire_beams():
				c0 += 1
				continue
			var blns: Array = g._beams[g._beams.size() - 1]["lines"]
			var n_hit := 0
			for ln in blns:
				if _line_perp(ln, mover.pos) <= mover.radius + g.beam_width:
					n_hit += 1
			if n_hit >= 3:
				c3 += 1
			elif n_hit == 2:
				c2 += 1
			elif n_hit == 1:
				c1 += 1
			else:
				c0 += 1
		stat[float(kk)] = [c3, c2, c1, c0]
		print("   偏移 %.2f：全中 %5.1f%% / 中两道 %5.1f%% / 中一道 %5.1f%% / 全空 %4.1f%%"
			% [float(kk), 100.0 * c3 / N, 100.0 * c2 / N, 100.0 * c1 / N, 100.0 * c0 / N])

	g.beam_aim_jitter = 0.65
	var dflt: Array = stat[0.65]
	var p3: float = 100.0 * float(dflt[0]) / float(N)
	var p_any: float = 100.0 * float(N - dflt[3]) / float(N)
	_check(absf(g.beam_aim_jitter - 0.65) < 0.001, "默认偏移 0.65 个光间距")
	_check(p3 < 60.0, "三发全中的比例明显下降（%.1f%%，老版本是稳定 100%%）" % p3)
	_check(p3 > 10.0, "三发全中没被削没（%.1f%%）" % p3)
	_check(p_any > 95.0, "至少命中一发的概率仍然很高（%.1f%%）" % p_any)

	print("")
	if fails == 0:
		print("✅ 光之女皇球自检全绿：%d/%d" % [total - fails, total])
	else:
		print("❌ 光之女皇球自检失败 %d 条（共 %d 条）" % [fails, total])
	quit(0 if fails == 0 else 1)
