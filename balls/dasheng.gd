extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  大圣球（纯色球 + 金箍）
#
#  · 外观：图鉴上那颗纯色球，球面上套一圈有金属光泽的金箍。
#    棒子用的是素材 `特效/staff_golden.png`（用户提供的金箍棒）。
#  · 蓄力：棒子【侧着】从身体左侧挥到右侧（不是俯视绕球心横转）。
#  · 蓄满 / 扔出 / 落地：棒子【高速旋转】，带残影和旋风。
#  · 棒子砸到人之后留在原地转圈，这段时间里范围内的敌人持续掉血、还被减速。
#    **转圈的影响范围 = 棒子实际转动的半径（按场地边长缩放）**，不是另外拍脑袋定的数。
#  · 扔出去的【同时】立刻开始下一轮蓄力 —— 所以场上可能同时有好几根棒子。
#  · 亡语：受到致命攻击的当下变出 6 只毛猴从身上弹射而出，毛猴各有 5 滴血；
#    【所有毛猴死光之后】大圣才算真正阵亡（本体当场 0 血但不结算）。
#
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

const PH_FLY := 1      # 棒子飞着
const PH_SPIN := 2     # 棒子落地原地转圈

const MAOHOU := preload("res://balls/maohou.gd")
# ⚠ 贴图必须 preload：在 _draw() 里 load() 会同帧采样返回纯白（整块变白矩形）
const STAFF_TEX := preload("res://特效/staff_golden.png")

# ── 可调参数
var charge_time := 2.2       # 蓄力多久扔一次
var throw_speed := 980.0     # 扔出去的速度
var staff_len := 150.0       # 手持、蓄力时的棒长
var staff_thick := 18.0      # 棒子画出来多粗（素材本身很细长，得单独撑粗才看得清）
var staff_r := 26.0          # 棒子的判定半径（飞行中碰到人就砸上）
var staff_spin := 26.0       # 高速旋转：每秒转多少弧度
var fly_max_time := 9.0      # 棒子最多飞多久（没人接就自己散了）
var impact_damage := 6.0     # 砸到人的那一下伤害
var spin_arena_ratio := 0.10 # 棒子转圈半径 / 场地边长
var spin_time := 2.6         # 落地后原地转圈持续多久
var spin_dps := 16.0         # 转圈时每秒伤害
var spin_tick := 0.25        # 转圈伤害一跳的间隔
var spin_slow_cut := 0.35    # 转圈减速：削掉多少速度
var spin_slow_dur := 0.9     # 转圈减速：持续多久
var spin_slow_max := 2.0     # 转圈减速：层数上限
var spin_slow_rate := 0.15   # 转圈减速：每层拖慢多少动作
var minion_count := 6.0      # 亡语变出几只毛猴
var minion_contact := 1.0    # 毛猴的碰撞伤害（用户 2026-11-01：毛猴也要能撞人）
var minion_hp := 5.0         # 毛猴几滴血
var minion_radius := 22.0    # 毛猴半径
var minion_speed := 560.0    # 毛猴弹射出去的速度

# ── 运行时状态
var charge_t := 0.0          # 蓄力进度
var staffs: Array = []       # 在外的棒子，每根一份状态
var minions_left := 0        # 还剩几只毛猴没死
var husk := 0.0              # 本体亡语后的「残躯」淡出进度

# 蓄力到多少就开始高速旋转（出手前那一下的爆发感）
const CHARGE_LEFT_END := 0.40   # 蓄力前 40% 在左侧侧着转棍
const CHARGE_SWAP_END := 0.52   # 到这儿已经甩到右侧（这段是过渡）


func _init() -> void:
	display_name = "大圣球"
	color = Color("#b5553a")
	radius = 54.0
	hp = 130.0
	max_hp = 130.0
	mass = 14.0
	travel_speed = 330.0
	contact_damage = 0.0


func on_spawn() -> void:
	charge_t = 0.0
	staffs.clear()
	minions_left = 0
	husk = 0.0


func on_battle_reset() -> void:
	on_spawn()


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "charge_time", "label": "蓄力 · 时长（秒）", "type": "num", "min": 0.2, "max": 10.0, "step": 0.1},
		{"key": "throw_speed", "label": "扔出 · 速度", "type": "num", "min": 100.0, "max": 3000.0, "step": 20.0},
		{"key": "staff_len", "label": "棒子 · 手持长度", "type": "num", "min": 20.0, "max": 400.0, "step": 2.0},
		{"key": "staff_thick", "label": "棒子 · 画的粗细", "type": "num", "min": 2.0, "max": 120.0, "step": 1.0},
		{"key": "staff_r", "label": "棒子 · 判定半径", "type": "num", "min": 4.0, "max": 120.0, "step": 1.0},
		{"key": "staff_spin", "label": "棒子 · 高速旋转速度", "type": "num", "min": 0.0, "max": 90.0, "step": 0.5},
		{"key": "fly_max_time", "label": "棒子 · 最长飞行（秒）", "type": "num", "min": 0.5, "max": 60.0, "step": 0.5},
		{"key": "impact_damage", "label": "砸中 · 伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.5},
		{"key": "spin_arena_ratio", "label": "转圈 · 半径占场地边长（0.1 = 10%）", "type": "num", "min": 0.001, "max": 1.0, "step": 0.01},
		{"key": "spin_time", "label": "转圈 · 持续（秒）", "type": "num", "min": 0.1, "max": 20.0, "step": 0.1},
		{"key": "spin_dps", "label": "转圈 · 每秒伤害", "type": "num", "min": 0.0, "max": 200.0, "step": 0.5},
		{"key": "spin_tick", "label": "转圈 · 跳伤间隔（秒）", "type": "num", "min": 0.05, "max": 2.0, "step": 0.05},
		{"key": "spin_slow_cut", "label": "转圈 · 减速量", "type": "num", "min": 0.0, "max": 1.0, "step": 0.05},
		{"key": "spin_slow_dur", "label": "转圈 · 减速时长（秒）", "type": "num", "min": 0.1, "max": 10.0, "step": 0.1},
		{"key": "spin_slow_max", "label": "转圈 · 减速层数上限", "type": "num", "min": 1.0, "max": 20.0, "step": 1.0},
		{"key": "spin_slow_rate", "label": "转圈 · 每层拖慢动作", "type": "num", "min": 0.0, "max": 0.9, "step": 0.05},
		{"key": "minion_count", "label": "亡语 · 毛猴数量", "type": "num", "min": 1.0, "max": 24.0, "step": 1.0},
		{"key": "minion_contact", "label": "亡语 · 毛猴碰撞伤害", "type": "num", "min": 0.0, "max": 50.0, "step": 0.5},
		{"key": "minion_hp", "label": "亡语 · 毛猴血量", "type": "num", "min": 1.0, "max": 200.0, "step": 0.5},
		{"key": "minion_radius", "label": "亡语 · 毛猴半径", "type": "num", "min": 6.0, "max": 100.0, "step": 1.0},
		{"key": "minion_speed", "label": "亡语 · 毛猴弹射速度", "type": "num", "min": 50.0, "max": 2000.0, "step": 20.0},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

# 被压制时收招：蓄力归零，手里/空中/地上转圈的棒子一起收 ——
# 它们都属于「这一棍」的延续，人钉住了棒子还在磨人就不算打断
func interrupt_skill() -> void:
	charge_t = 0.0
	staffs.clear()


func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		return

	# ⚠ 减速分两半：动作频率乘 rt，物理位移不乘。
	#   蓄力进度属于「动作频率」—— 冻住了就蓄得更慢。
	#   棒子飞行属于「弹体飞行」—— 用真实 dt，不乘 rt。
	var rt := rate_mult()

	# 被压制：蓄力停、棒子不再推进。棒子已经被 interrupt_skill 收干净了，
	# 这一句只是保证压制期间不再起新的一棍
	if skill_blocked():
		return
	if captured_by != null:
		# 被卷：扔出去的棒子照常走完；自己不再蓄新棍
		_update_staffs(dt)
		if pending_death:
			husk = minf(1.0, husk + dt * 0.8)
		return

	if not pending_death:
		charge_t += dt * rt
		if charge_t >= maxf(charge_time, 0.2):
			_throw()

	_update_staffs(dt)

	if pending_death:
		husk = minf(1.0, husk + dt * 0.8)


# 亡语接管：本体 0 血但不结算，改成变出毛猴，等毛猴全灭了再正式结算
func on_lethal() -> bool:
	if pending_death:
		return true
	pending_death = true
	husk = 0.0
	_spawn_minions()
	return true


# 一只毛猴死了
func on_minion_died(_m, killer) -> void:
	minions_left = maxi(0, minions_left - 1)
	if minions_left <= 0 and pending_death:
		pending_death = false
		if world != null:
			world._finish_death(self, killer)


# 本体已经亡语了，别再拿本体碰撞去伤人
func on_contact(other) -> void:
	if pending_death:
		return
	super.on_contact(other)


# ── 扔棒子 ────────────────────────────────────────────────────

func _throw() -> void:
	charge_t = 0.0
	var dir := _throw_dir()
	var spin_dir: float = 1.0 if randf() < 0.5 else -1.0
	staffs.append({
		"pos": pos + dir * (radius * 0.95),
		"vel": dir * maxf(throw_speed, 50.0),
		"ang": randf() * TAU,
		"spin": maxf(staff_spin, 0.0) * spin_dir,
		"state": PH_FLY,
		"t": 0.0,
		"tick": 0.0,
	})
	# 扔出去 = 发动一次技能（分子分母的分母 +1）
	note_skill_cast()
	log_skill_dir(dir.angle(), "扔棒子")
	if world != null and world.trace:
		print("[dasheng] 扔棒子 方向=%.1f° 速度=%.0f" %
			[rad_to_deg(dir.angle()), maxf(throw_speed, 50.0)])


# 往哪儿扔：优先最近的敌人，没有就顺着自己跑的方向
func _throw_dir() -> Vector2:
	var t = _nearest_foe()
	if t != null:
		var d: Vector2 = t.pos - pos
		if d.length() > 0.001:
			return d.normalized()
	if vel.length() > 0.001:
		return vel.normalized()
	return Vector2.RIGHT.rotated(randf() * TAU)


# ── 棒子 ──────────────────────────────────────────────────────

# 转圈的影响范围 = 棒子实际转动的半径（按场地边长缩放）。
# 用户 2026-11-01 拍板：范围跟棍子转动的范围一样，不另设一个数。
func spin_radius() -> float:
	var arena: Rect2 = world.ARENA if world != null else Rect2(0, 0, 820, 820)
	return minf(arena.size.x, arena.size.y) * maxf(spin_arena_ratio, 0.001)


# 亡语残躯没有碰撞体积（用户 2026-11-01 拍板）：
# 本体在亡语中 alive 仍是 true，不走 _collide 的 alive 拦截，
# 所以在这里把物理半径归零 —— 别的球直接从残躯上穿过去。
# （挨打本来就有 main.damage() 的 pending_death 守卫，不受影响。）
func collision_radius() -> float:
	if pending_death:
		return 0.0
	return super()


func _update_staffs(dt: float) -> void:
	if staffs.is_empty():
		return
	var keep: Array = []
	for s in staffs:
		var st: int = int(s["state"])
		if st == PH_FLY:
			var from: Vector2 = s["pos"]
			var to: Vector2 = from + Vector2(s["vel"]) * dt
			# 屏障拦截：法战张着屏障把它挡下来 → 这根棒子当场消失（用户 2026-11-06 拍板）
			if world != null and world.barrier_block(from, to) != null:
				continue
			s["pos"] = to
			s["ang"] = float(s["ang"]) + float(s["spin"]) * dt
			s["t"] = float(s["t"]) + dt
			_bounce_staff(s)
			var hit = _staff_hit(s)
			if hit != null:
				_staff_land(s, hit)
			elif float(s["t"]) > maxf(fly_max_time, 0.5):
				continue        # 飞太久没人接，棒子自己散了
		elif st == PH_SPIN:
			s["ang"] = float(s["ang"]) + float(s["spin"]) * dt
			s["tick"] = float(s["tick"]) + dt
			# ⚠ 跳伤节奏是「动作频率」：被冻住就跳得慢（每跳的伤害按真实时间算，
			#   所以总伤害不变，只是变成一大跳一小跳）。
			#   持续时长不乘 rt —— 冻住反而更强是绝对不行的。
			var itv: float = maxf(spin_tick, 0.05) / maxf(rate_mult(), 0.20)
			if float(s["tick"]) >= itv:
				var el: float = float(s["tick"])
				s["tick"] = 0.0
				_spin_damage(s, el)
			s["t"] = float(s["t"]) - dt
			if float(s["t"]) <= 0.0:
				continue        # 转圈时间到，棒子收了
		keep.append(s)
	staffs = keep


# 给法战球的格挡判定用：还在【飞】的棒子才算可阻挡物
# （落地转圈的 PH_SPIN 不算 —— 那是留在地上转的，不是飞过来的东西，用户 2026-11-06 拍板）
func flying_staffs() -> Array:
	var out: Array = []
	for s in staffs:
		if int(s["state"]) == PH_FLY:
			out.append({"pos": Vector2(s["pos"]), "vel": Vector2(s["vel"])})
	return out


# 弹药类：只有【还在飞】的棒子算，落地转圈的不算（那不是飞行物）
func ammo_list() -> Array:
	var out: Array = []
	for i in staffs.size():
		var s = staffs[i]
		if int(s["state"]) != PH_FLY:
			continue
		out.append({"pos": Vector2(s["pos"]), "vel": Vector2(s["vel"]),
			"kind": "金箍棒", "id": i})
	return out


# 棒子撞墙反弹
func _bounce_staff(s) -> void:
	if world == null:
		return
	var ar: Rect2 = world.ARENA
	var r: float = maxf(staff_r, 1.0)
	var p: Vector2 = s["pos"]
	var v: Vector2 = s["vel"]
	if p.x < ar.position.x + r:
		p.x = ar.position.x + r
		v.x = absf(v.x)
	elif p.x > ar.end.x - r:
		p.x = ar.end.x - r
		v.x = -absf(v.x)
	if p.y < ar.position.y + r:
		p.y = ar.position.y + r
		v.y = absf(v.y)
	elif p.y > ar.end.y - r:
		p.y = ar.end.y - r
		v.y = -absf(v.y)
	s["pos"] = p
	s["vel"] = v


# 棒子砸到谁了
func _staff_hit(s):
	if world == null:
		return null
	var p: Vector2 = s["pos"]
	for o in foe_pool():
		if o == self or o.is_gone():
			continue
		if not _is_foe(o):
			continue
		if p.distance_to(o.pos) <= maxf(staff_r, 1.0) + o.hit_radius():
			return o
	return null


# 砸中了：棒子留在原地开始转圈
func _staff_land(s, target) -> void:
	s["state"] = PH_SPIN
	s["t"] = maxf(spin_time, 0.1)
	s["tick"] = 0.0
	s["vel"] = Vector2.ZERO
	if world == null:
		return
	if impact_damage > 0.0 and world.damage(target, impact_damage, self):
		note_skill_hit()
	if spin_slow_cut > 0.0:
		target.add_slow(spin_slow_cut, spin_slow_dur, maxi(1, int(round(spin_slow_max))), self, spin_slow_rate)
	if world.trace:
		print("[dasheng] 棒子砸中 %s → 原地转圈 %.1fs" %
			[str(target.display_name), maxf(spin_time, 0.1)])


# 转圈：范围内所有敌人持续掉血 + 被减速
func _spin_damage(s, elapsed: float) -> void:
	if world == null:
		return
	var p: Vector2 = s["pos"]
	var dmg: float = spin_dps * maxf(elapsed, 0.0)
	var sr: float = spin_radius()
	for o in foe_pool():
		if o == self or o.is_gone():
			continue
		if not _is_foe(o):
			continue
		if p.distance_to(o.pos) > sr + o.hit_radius():
			continue
		# ⚠ 这一下【不算命中率】：「原地转圈」是持续效果，不是「砸中」，
		#   分子只给真正的砸人那一下。
		if dmg > 0.0:
			world.damage(o, dmg, self)
		if spin_slow_cut > 0.0:
			o.add_slow(spin_slow_cut, spin_slow_dur, maxi(1, int(round(spin_slow_max))), self, spin_slow_rate)


# 是不是敌人。同队的不打；散人（队 0）之间照样互相打。
# ⚠ 自己家的毛猴也不打 —— 它是本体的分身，不是敌人。
func _is_foe(o) -> bool:
	if o == null or o == self:
		return false
	if o.is_minion and o.minion_master == self:
		return false
	return not is_ally(o)


# 场上离自己最近的敌人
func _nearest_foe():
	if world == null:
		return null
	# 被海皇的戟钉住时：第一目标就是那把戟（优先索敌，见 ball_base.pin_foe）
	var pf = pin_foe()
	if pf != null:
		return pf
	var best = null
	var best_d := INF
	for o in foe_pool():
		if o == self or o.is_gone():
			continue
		if not _is_foe(o):
			continue
		var d: float = pos.distance_to(o.pos)
		if d < best_d:
			best_d = d
			best = o
	return best


# ── 亡语：变出毛猴 ────────────────────────────────────────────

func _spawn_minions() -> void:
	if world == null:
		return
	var n: int = clampi(int(minion_count), 1, 24)
	minions_left = n
	var base: float = randf() * TAU
	for i in n:
		var a: float = base + TAU * float(i) / float(n) + randf_range(-0.10, 0.10)
		var m = MAOHOU.new()
		m.is_minion = true
		m.minion_master = self
		m.team = team
		m.hp = maxf(minion_hp, 1.0)
		m.max_hp = m.hp
		m.radius = maxf(minion_radius, 6.0)
		m.travel_speed = maxf(minion_speed, 50.0)
		m.contact_damage = maxf(minion_contact, 0.0)
		var dir := Vector2(cos(a), sin(a))
		m.pos = pos + dir * (radius + m.radius * 0.8)
		m.vel = dir * m.travel_speed
		world.spawn_minion(m)
	if world != null and world.trace:
		print("[dasheng] 亡语！变出 %d 只毛猴（各 %.0f 血）" % [n, maxf(minion_hp, 1.0)])


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

func has_custom_body() -> bool:
	return true


func draw_extra(ci, _font) -> void:
	# ⚠ 亡语期间本体【不再保留残躯】（用户 2026-11-07：「大圣死后不再保留假死球体，
	#   但不算淘汰，只有毛猴全死才算淘汰」）—— 身体和手里的棒子都不画，
	#   场上只剩 6 只毛猴；已经在飞 / 落地转的棒子照画，那是「已经扔出去的东西」
	if not pending_death:
		_draw_body(ci)
		_draw_hand_staff(ci)
	for s in staffs:
		var st: int = int(s["state"])
		var p: Vector2 = s["pos"]
		var ang: float = float(s["ang"])
		if st == PH_SPIN:
			# 落地：先画一圈「棒子转动的范围」，再画高速旋转的棒子
			var sr: float = spin_radius()
			var pulse: float = 0.5 + 0.5 * sin(float(s["t"]) * 9.0)
			ci.draw_circle(p, sr, Color(1.0, 0.72, 0.25, 0.05))
			ci.draw_arc(p, sr, 0.0, TAU, 64, Color(1.0, 0.74, 0.28, 0.22 + 0.10 * pulse), 3.0)
			_draw_staff_spin(ci, p, ang)
		else:
			_draw_staff_spin(ci, p, ang)


# 本体：纯色球 + 金属金箍（不画猴脸）
func _draw_body(ci) -> void:
	var r: float = radius
	var a: float = 1.0 - husk * 0.55
	var body := Color(color.r, color.g, color.b, a)

	ci.draw_circle(pos, r, body)
	ci.draw_arc(pos, r - 1.4, 0.0, TAU, 40, Color(0, 0, 0, 0.26 * a), 3.0)
	ci.draw_circle(pos + Vector2(-r * 0.32, -r * 0.34), r * 0.30, Color(1, 1, 1, 0.10 * a))

	# ── 金箍：按用户手绘草图 —— 一条横跨球顶的金属带，
	#    中间高拱成尖，两头向内卷成云头。
	#    金属感靠四层叠出来：暗金底 → 主金 → 上缘亮高光 → 下缘暗部。
	_draw_band(ci, r, a)

	# 亡语之后：本体裂开、慢慢淡掉
	if husk > 0.0:
		ci.draw_arc(pos, r * (0.30 + 0.62 * husk), 0.0, TAU, 32,
			Color(0.9, 0.35, 0.25, 0.5 * husk), 3.0)
		ci.draw_line(pos + Vector2(-r * 0.5, -r * 0.5), pos + Vector2(r * 0.5, r * 0.5),
			Color(0.1, 0.06, 0.04, 0.5 * husk), maxf(2.0, r * 0.07))

	if flash > 0.02:
		ci.draw_circle(pos, r, Color(1, 1, 1, flash * 0.3))


# 金箍：横带 + 两端卷云头
# 局部坐标以球心为原点，y 向上为负（屏幕坐标），全部按半径的比例算，
# 所以球放大缩小金箍跟着走。
func _draw_band(ci, r: float, a: float) -> void:
	# 真正的金箍【就是一个金属圆环】，套在头上（俯视就是同心的一圈）。
	# 环上再加三处纹样，呼应用户草图：正上方一个如意尖顶，左右各一个卷云头。
	var R: float = r * 0.74
	var w: float = maxf(r * 0.095, 3.0)

	# ── 环体：暗金底 → 主金
	ci.draw_arc(pos, R, 0.0, TAU, 72, Color(0.36, 0.23, 0.05, a), w + maxf(2.0, w * 0.34))
	ci.draw_arc(pos, R, 0.0, TAU, 72, Color(0.94, 0.76, 0.30, a), w)
	# 上半圈的外缘迎着光 → 一道亮金；下半圈的内缘背着光 → 一道暗金。
	# 这一亮一暗是「金属圆环」立起来的关键，只画一根等宽的线会像贴纸。
	ci.draw_arc(pos, R + w * 0.22, -PI, 0.0, 44, Color(1.0, 0.96, 0.78, a * 0.85), maxf(1.0, w * 0.17))
	ci.draw_arc(pos, R - w * 0.24, 0.0, PI, 44, Color(0.52, 0.34, 0.07, a * 0.8), maxf(1.0, w * 0.19))

	# ── 正上方的如意尖顶
	_gold_tip(ci, pos + Vector2(0.0, -1.0) * R, r, w, a)
	# ── 左右两侧的卷云头（10 点 / 2 点）
	for sgn in [-1.0, 1.0]:
		var ang: float = -PI * 0.5 + sgn * PI * 0.33
		_gold_scroll(ci, pos + Vector2(cos(ang), sin(ang)) * R, r * 0.105, w * 0.62, a, sgn)


# 环上正上方那个如意尖顶（草图里中间拱起的那个尖）
func _gold_tip(ci, c: Vector2, r: float, w: float, a: float) -> void:
	var s: float = r * 0.095
	var pts := PackedVector2Array([
		c + Vector2(-s, s * 0.50),
		c + Vector2(-s * 0.32, -s * 0.42),
		c + Vector2(0.0, -s * 1.00),
		c + Vector2(s * 0.32, -s * 0.42),
		c + Vector2(s, s * 0.50),
	])
	ci.draw_polyline(pts, Color(0.36, 0.23, 0.05, a), w * 0.78 + maxf(1.6, w * 0.24))
	ci.draw_polyline(pts, Color(0.94, 0.76, 0.30, a), w * 0.78)
	ci.draw_circle(c + Vector2(0.0, -s * 0.30), maxf(1.0, w * 0.16), Color(1.0, 0.96, 0.78, a * 0.9))


# 环上的卷云头：一圈 + 里面偏心的一个小勾
func _gold_scroll(ci, c: Vector2, rr: float, lw: float, a: float, sgn: float) -> void:
	ci.draw_arc(c, rr, deg_to_rad(200.0), deg_to_rad(-40.0), 24,
		Color(0.36, 0.23, 0.05, a), lw + maxf(1.6, lw * 0.30))
	ci.draw_arc(c, rr, deg_to_rad(200.0), deg_to_rad(-40.0), 24,
		Color(0.94, 0.76, 0.30, a), lw)
	var ic := c + Vector2(-sgn * rr * 0.30, -rr * 0.26)
	ci.draw_arc(ic, rr * 0.42, deg_to_rad(-40.0), deg_to_rad(230.0), 20,
		Color(0.94, 0.76, 0.30, a), lw * 0.85)
	ci.draw_arc(ic, rr * 0.42, deg_to_rad(-40.0), deg_to_rad(230.0), 20,
		Color(1.0, 0.96, 0.78, a * 0.75), lw * 0.30)


# 一条金属线：暗金底 → 主金 → 上缘高光 → 下缘暗部
func _gold_line(ci, pts: PackedVector2Array, w: float, a: float) -> void:
	ci.draw_polyline(pts, Color(0.38, 0.25, 0.05, a), w + maxf(2.0, w * 0.30))
	ci.draw_polyline(pts, Color(0.93, 0.74, 0.28, a), w)
	var hi := PackedVector2Array()
	var lo := PackedVector2Array()
	for p in pts:
		hi.append(p + Vector2(0.0, -w * 0.26))
		lo.append(p + Vector2(0.0, w * 0.30))
	ci.draw_polyline(hi, Color(1.0, 0.95, 0.74, a * 0.85), maxf(1.0, w * 0.26))
	ci.draw_polyline(lo, Color(0.52, 0.34, 0.07, a * 0.8), maxf(1.0, w * 0.24))


# 手里那根：蓄力时【侧着左右挥】；快满了进入高速旋转
func _draw_hand_staff(ci) -> void:
	if pending_death:
		return
	var ct: float = maxf(charge_time, 0.2)
	var ph: float = clampf(charge_t / ct, 0.0, 1.0)

	# ── 蓄力分三段（用户 2026-11-07：
	#   「左面侧着转棍子，然后到右边侧着转棍子，然后才是扔出去」）：
	#   ① 0~40%   在【左侧】侧着转棍
	#   ② 40~52%  甩到右侧（这一段是过渡，不是瞬移 —— 以前是左右正反摇摆，被退回了）
	#   ③ 52~100% 在【右侧】越转越快，蓄满才扔
	var side_x := -1.0
	var lift := 0.0
	if ph >= CHARGE_SWAP_END:
		side_x = 1.0
	elif ph > CHARGE_LEFT_END:
		var k: float = (ph - CHARGE_LEFT_END) / maxf(CHARGE_SWAP_END - CHARGE_LEFT_END, 0.001)
		side_x = lerpf(-1.0, 1.0, ease(k, 0.45))
		lift = -sin(k * PI) * 0.55     # 换边时抬高一点：是「抡过去」不是「平移过去」
	# 椭圆的圆心落在球的身侧
	var c := pos + Vector2(side_x * radius * 1.30, radius * (0.02 + lift))
	# 越到后面转得越快，看起来是在攒劲
	var spin_rate: float = 22.0 + 18.0 * clampf((ph - CHARGE_SWAP_END) / 0.35, 0.0, 1.0)
	# 左边那个椭圆往右斜 25°、右边那个往左斜 25°（都朝球心倒）
	var tilt: float = -side_x * ORBIT_TILT
	_draw_staff_orbit(ci, c, charge_t * spin_rate + side_x * 0.55, tilt)

	# 蓄力进度环：快满了就发亮
	ci.draw_arc(pos, radius + 13.0, 0.0, TAU, 48, Color(1, 1, 1, 0.08), 6.0)
	ci.draw_arc(pos, radius + 13.0, -PI * 0.5, -PI * 0.5 + TAU * ph, 48,
		Color(1.0, 0.80, 0.32, 0.95), 6.0)
	if ph > 0.75:
		ci.draw_circle(pos, radius * 1.10, Color(1.0, 0.72, 0.25, (ph - 0.75) * 0.8))


# ── 变换：draw_set_transform 是【替换】不是【相乘】，必须叠回世界变换
func _xform(ci, center: Vector2, ang: float, sc: Vector2) -> void:
	var zoom := 1.0
	var off := Vector2.ZERO
	if world != null:
		zoom = float(world.world_zoom)
		off = world.world_off
	ci.draw_set_transform(off + center * zoom, ang, sc * zoom)


func _reset_xform(ci) -> void:
	var zoom := 1.0
	var off := Vector2.ZERO
	if world != null:
		zoom = float(world.world_zoom)
		off = world.world_off
	ci.draw_set_transform(off, 0.0, Vector2(zoom, zoom))


# 画一根棒子（用素材）。center 是世界坐标，ang 是旋转角
# len_k：透视缩短系数（只缩长度，不缩粗细 —— 棒子指向屏幕深处时是这样）
func _draw_staff_tex(ci, center: Vector2, ang: float, alpha: float, len_k: float = 1.0, length_override: float = 0.0) -> void:
	if STAFF_TEX == null:
		return
	var ts: Vector2 = STAFF_TEX.get_size()
	if ts.x <= 0.0:
		return
	# 缩放只下在 transform 这一处；rect 给原始纹理尺寸。
	# 长度和粗细分开算：素材本身是 21:1 的细长条，等比缩到 150 长只剩 7 像素粗，
	# 残影一淡就彻底看不见了，所以粗细单独给一个世界单位下的值。
	var stick_length := length_override if length_override > 0.0 else maxf(staff_len, 4.0)
	var sx: float = stick_length / ts.x * maxf(len_k, 0.05)
	var sy: float = maxf(staff_thick, 1.0) / ts.y
	_xform(ci, center, ang, Vector2(sx, sy))
	ci.draw_texture_rect(STAFF_TEX, Rect2(-ts * 0.5, ts), false,
		Color(1, 1, 1, clampf(alpha, 0.0, 1.0)))
	_reset_xform(ci)


# ── 蓄力时手上的棒子：在球的两侧各绕一个【竖直的窄椭圆】转 ──────────────
# 用户 2026-11-07 手绘草图：橙色大圆是球，黑色窄长椭圆竖立在球的左边和右边，
# 棍子在这两个窄椭圆里转 —— 也就是「侧着」= 转盘是竖着立起来的，
# 玩家从正面看，那个竖直圆盘被压成一条窄长的竖直椭圆（宽 = 高的 ~1/3）。
#   投影：屏幕坐标 = (K·cosθ, sinθ)，K 是横向压扁系数；
#   棍子沿椭圆径向 → θ=90°/270° 时棍子竖直、全长；θ=0°/180° 时棍子被压短到 K 倍。
const ORBIT_K := 0.33        # 横向压扁系数：竖盘从正面看有多窄（0.33 ≈ 高的 1/3）
const ORBIT_TILT := 0.44     # 椭圆整体倾斜 25°：左边那个往右斜、右边那个往左斜（都朝球心倒）


func _draw_staff_orbit(ci, center: Vector2, th: float, tilt: float = 0.0) -> void:
	var A: float = maxf(staff_len * 0.5, radius * 0.85)   # 椭圆半高 = 棒长一半（棒子两端正好画这个圈）
	var B: float = A * ORBIT_K                            # 椭圆半宽（窄）
	# 轨迹：竖直的窄椭圆（整体倾斜 tilt），淡一点，一眼看出「棍子绕的是这个圈」
	_ellipse_ring(ci, center, A, B, tilt, Color(1.0, 0.82, 0.45, 0.13), 2.0)
	# 扫过的那一段弧提亮
	var arc := PackedVector2Array()
	for i in range(0, 13):
		var t2: float = th - 1.7 + 1.7 * float(i) / 12.0
		arc.append(center + _orbit_vec(t2, A, B, tilt))
	ci.draw_polyline(arc, Color(1.0, 0.92, 0.62, 0.30), 3.0)
	# 残影：角度往回拖，越旧越淡
	for k in range(6, 0, -1):
		_draw_tilted_staff(ci, center, th - float(k) * 0.32, 0.05 + 0.040 * float(6 - k), A, B, tilt)
	# 主棒
	_draw_tilted_staff(ci, center, th, 1.0, A, B, tilt)


# 竖盘里角度 th 处的那个点，压扁 + 整体倾斜之后的位置（相对 center）
func _orbit_vec(th: float, A: float, B: float, tilt: float) -> Vector2:
	var p := Vector2(cos(th) * B, sin(th) * A)
	var cs: float = cos(tilt)
	var sn: float = sin(tilt)
	return Vector2(p.x * cs - p.y * sn, p.x * sn + p.y * cs)


# 竖盘里角度 th 处的那根棒子：沿椭圆径向（所以会跟着竖起来/倒下去），
# 指向盘面左右两端时被压短 —— 这就是侧着转的透视
func _draw_tilted_staff(ci, center: Vector2, th: float, alpha: float,
		A: float, B: float, tilt: float) -> void:
	var p: Vector2 = _orbit_vec(th, A, B, tilt)
	if p.length_squared() < 0.000001:
		p = Vector2(0.0, A)
	# 投影缩短：θ=90° 时全长，θ=0° 时只剩压扁比那么多
	var len_k: float = clampf(p.length() / maxf(A, 0.001), 0.20, 1.0)
	# sin(th) > 0 是靠近观众的一侧（画面下方）→ 亮一点
	var depth: float = sin(th) * 0.5 + 0.5
	_draw_staff_tex(ci, center, p.angle(), alpha * (0.66 + 0.34 * depth), len_k)


func _ellipse_ring(ci, center: Vector2, A: float, B: float, tilt: float, col: Color, w: float) -> void:
	var pts := PackedVector2Array()
	for i in range(0, 49):
		var t: float = TAU * float(i) / 48.0
		pts.append(center + _orbit_vec(t, A, B, tilt))
	ci.draw_polyline(pts, col, w)


# 高速旋转的棒子：几份残影 + 旋风
func _draw_staff_spin(ci, center: Vector2, ang: float) -> void:
	var R: float = spin_radius()
	# 残影：沿圆周拖几道，越老越淡
	for k in range(6, 0, -1):
		_draw_staff_tex(ci, center, ang - float(k) * 0.30, 0.06 + 0.04 * float(6 - k), 1.0, R * 2.0)
	_draw_staff_tex(ci, center, ang, 1.0, 1.0, R * 2.0)
	# 旋风：淡淡的轨迹圈 + 两道扫过去的亮弧
	ci.draw_arc(center, R, 0.0, TAU, 48, Color(1.0, 0.86, 0.52, 0.12), 2.0)
	ci.draw_arc(center, R, ang, ang + 2.3, 26, Color(1.0, 0.90, 0.62, 0.40), 5.0)
	ci.draw_arc(center, R * 0.84, ang + PI, ang + PI + 2.0, 26, Color(1.0, 0.95, 0.78, 0.30), 4.0)


# 给侧边数据卡用的一句话状态
func phase_text() -> String:
	if pending_death:
		return "亡语中 · 毛猴剩 %d 只" % minions_left
	return "蓄力 %.1fs（第%d根）" % [maxf(0.0, charge_time - charge_t), staffs.size() + 1]


func codex_intro() -> String:
	return "一颗套着金箍的球。手里的金箍棒先绕身侧转椭圆，从左抡到右，蓄满了甩出去 —— 飞出去高速旋转，撞墙会弹，直到砸到人。砸中之后棒子留在地上高速转圈，把周围的人磨得掉血又走不动。"


func codex_points() -> Array:
	return [
		"蓄力：棒子先在左侧绕椭圆转，抡到右侧再绕椭圆转，蓄满才扔",
		"蓄满 / 飞行 / 落地：棒子高速旋转，带残影和旋风",
		"扔出去的瞬间立刻开始下一轮蓄力，场上可能同时有好几根棒子",
		"棒子飞行中撞墙会弹，直到砸到人为止",
		"砸到人 → 棒子留在原地转圈一段时间",
		"转圈范围 = 棒子实际转动的半径（按场地边长缩放），范围内敌人持续掉血并被减速",
		"亡语：受到致命攻击的当下变出 6 只毛猴，从身上向四周弹射而出",
		"毛猴各有 5 滴血；所有毛猴死光之后，大圣才算真正阵亡",
	]
