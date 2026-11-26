extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  音速球
#  · 平时慢悠悠地飘，每 dash_interval 秒锁一个方向，然后直线冲出去，冲出去就不再改向
#  · 冲刺速度飞快、拖着一条跟着移动方向走的尾巴，挨打只吃一半（免伤 50%）
#  · 冲刺时本体撞到谁就吃「冲刺伤害」
#  · 冲满 dash_time 秒就原地停 rest_time 秒喘气，喘完再重新蓄力
#  · 撞墙照常反弹，不影响冲刺状态（不会被墙打断）
#  · 质量只有 1：撞谁基本都推不动对方，反而自己被打飞
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

const PH_CHARGE := 0    # 慢慢飘，攒冲刺
const PH_DASH := 1      # 直线冲刺，冲满 dash_time 秒
const PH_REST := 2      # 冲完了：原地停住喘气

const TRAIL_LIFE := 0.38    # 一截尾巴从出现到消失几秒（越长尾巴拖得越远）
const TRAIL_MAX := 48       # 尾巴最多留多少截，防止长冲刺堆太多点

# ── 可调参数
var dash_interval := 5.0     # 第一次冲刺前要等多久
var dash_interval_step := 0.4  # 之后每冲一次再缩短多少秒
var dash_interval_min := 2.0   # 最短缩到多少秒就不再往下掉
var dash_speed := 2000.0     # 冲刺速度
var dash_damage := 3.0       # 冲刺时撞到别人的伤害
var dash_time := 4.0         # 一次冲刺持续多少秒
var rest_time := 1.5         # 停下来喘多久
var dash_dr := 0.6           # 冲刺时的免伤（0.5 = 挨打只吃一半）

# ── 运行时状态
var phase := PH_CHARGE
var phase_t := 0.0
var dash_dir := Vector2.RIGHT   # 这一次冲刺锁死的方向
var dash_count := 0             # 本局冲过几次
var trail: Array = []           # 拖尾：每截 {p 位置, a 剩余亮度}


func _init() -> void:
	display_name = "音速球"
	color = Color("#35d0e8")
	radius = 46.0
	hp = 85.0
	max_hp = 85.0
	mass = 1.0
	travel_speed = 600.0
	contact_damage = 1.0


func on_spawn() -> void:
	phase = PH_CHARGE
	phase_t = 0.0
	dash_count = 0
	trail.clear()


func on_battle_reset() -> void:
	on_spawn()


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "dash_interval", "label": "蓄力 · 首次间隔（秒）", "type": "num", "min": 0.2, "max": 30.0, "step": 0.1},
		{"key": "dash_interval_step", "label": "蓄力 · 每次缩短（秒）", "type": "num", "min": 0.0, "max": 10.0, "step": 0.05},
		{"key": "dash_interval_min", "label": "蓄力 · 最短间隔（秒）", "type": "num", "min": 0.05, "max": 30.0, "step": 0.1},
		{"key": "dash_speed", "label": "冲刺 · 速度", "type": "num", "min": 100.0, "max": 4000.0, "step": 20.0},
		{"key": "dash_damage", "label": "冲刺 · 撞人伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1},
		{"key": "dash_time", "label": "冲刺 · 持续时长（秒）", "type": "num", "min": 0.1, "max": 20.0, "step": 0.1},
		{"key": "rest_time", "label": "停顿 · 时长（秒）", "type": "num", "min": 0.0, "max": 10.0, "step": 0.1},
		{"key": "dash_dr", "label": "冲刺 · 免伤（0.5=50%）", "type": "num", "min": 0.0, "max": 0.95, "step": 0.05},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		trail.clear()
		return

	# 被压制：阶段机停住（冲刺已经被 interrupt_skill 拉回蓄力了），尾巴照常淡出
	if skill_blocked():
		_fade_trail(dt)
		return

	# 蓄力这一段会被冰霜拖慢（rate_mult<1 = 等更久才冲）；
	# 冲刺时长和停顿时长不动，冲出去就该冲满
	phase_t += dt * (rate_mult() if phase == PH_CHARGE else 1.0)

	match phase:
		PH_CHARGE:
			if phase_t >= cur_interval():
				_begin_dash()
		PH_DASH:
			if phase_t >= maxf(dash_time, 0.05):
				_begin_rest()
		PH_REST:
			if phase_t >= maxf(rest_time, 0.0):
				_end_rest()

	# 尾巴只在冲刺时往里加，但任何阶段都在淡出——
	# 所以冲完停下来的时候尾巴会自己慢慢散掉，不会硬切
	if phase == PH_DASH:
		_push_trail()
	_fade_trail(dt)


# 这一次要等多久才冲：初始间隔一路减去「已冲次数 × 步长」，减到下限就钉住
func cur_interval() -> float:
	return maxf(maxf(dash_interval_min, 0.05),
		maxf(dash_interval, 0.05) - maxf(dash_interval_step, 0.0) * float(dash_count))


# 被压制时收招：冲刺当场断（phase 拉回蓄力，动量由 main 的 stays_still 处理），
# 蓄力从头算 —— 冲刺是这套技能里唯一有伤害的一段，断半截还接着冲就没意义了
func interrupt_skill() -> void:
	phase = PH_CHARGE
	phase_t = 0.0
	dash_dir = Vector2.ZERO


# 冲刺时速度换成冲刺速度；被冰霜叠层之后冲刺也变慢（rate_mult<1）
func speed_now() -> float:
	if phase == PH_DASH:
		return maxf(dash_speed * rate_mult(), 1.0)
	return travel_speed


func stays_still() -> bool:
	return phase == PH_REST or super.stays_still()


# 冲刺期挨打只吃一半
func damage_mult() -> float:
	if phase == PH_DASH:
		return clampf(1.0 - clampf(dash_dr, 0.0, 0.95), 0.05, 1.0)
	return super.damage_mult()


# 只有冲刺状态撞人才算数；平时贴上去不掉血
#
# 命中率口径（用户拍板）：**只在高速冲刺状态里统计**
#   分母 = 撞墙次数 + 打到人次数
#   分子 = 打到人次数
# 也就是说冲刺一次没打中人只是蹭了墙，这一趟就拉低命中率
func on_contact(other) -> void:
	if phase == PH_DASH and dash_damage > 0.0 and world != null:
		if world.damage(other, dash_damage, self):
			note_skill_cast()
			note_skill_hit()
		return
	super.on_contact(other)


# 冲刺中撞墙：分母 +1，分子不加
func on_wall_hit(axis: Vector2) -> void:
	super.on_wall_hit(axis)
	if phase == PH_DASH:
		note_skill_cast()


func _begin_dash() -> void:
	dash_count += 1

	# 锁定方向：冲着最近的球去，场上没别人就随便挑一个方向
	var t = _nearest()
	var dir := Vector2.RIGHT.rotated(randf() * TAU)
	if t != null:
		var d: Vector2 = t.pos - pos
		if d.length() > 0.001:
			dir = d.normalized()
	dash_dir = dir

	phase = PH_DASH
	phase_t = 0.0
	vel = dash_dir * speed_now()
	log_skill_dir(dash_dir.angle(), "音速冲刺")

	if world != null and world.trace:
		print("[sonic] 冲刺 第%d次 方向=%.1f° 速度=%.0f 目标=%s" %
			[dash_count, rad_to_deg(dash_dir.angle()), speed_now(),
			 str(t.display_name) if t != null else "(无)"])


func _begin_rest() -> void:
	if phase == PH_REST:
		return
	phase = PH_REST
	phase_t = 0.0
	vel = Vector2.ZERO
	if world != null and world.trace:
		print("[sonic] 冲满 %.1fs → 原地停 %.1fs" % [dash_time, rest_time])


func _end_rest() -> void:
	phase = PH_CHARGE
	phase_t = 0.0
	# 喘完得重新跑起来，速度停在 0 的话就再也动不了了
	dash_dir = _away_dir()
	vel = dash_dir * travel_speed


# ── 拖尾

# 按距离采样：跑得快就隔得开、跑得慢也不会堆成一坨
func _push_trail() -> void:
	if not trail.is_empty():
		var lastp: Vector2 = trail[trail.size() - 1]["p"]
		if pos.distance_to(lastp) < maxf(radius * 0.10, 2.0):
			return
	trail.append({"p": pos, "a": 1.0})
	if trail.size() > TRAIL_MAX:
		trail.remove_at(0)


func _fade_trail(dt: float) -> void:
	if trail.is_empty():
		return
	var keep: Array = []
	for t in trail:
		t["a"] = float(t["a"]) - dt / TRAIL_LIFE
		if float(t["a"]) > 0.0:
			keep.append(t)
	trail = keep


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

# 现在实际在往哪个方向跑。撞墙反弹之后尾巴跟着转，不再一直指着出发方向
func _move_dir() -> Vector2:
	if vel.length() > 0.001:
		return vel.normalized()
	return dash_dir


func draw_extra(ci, _font) -> void:
	var r := radius

	# ── 拖尾：跟着走过的路线，越老越细越淡；冲完停住时自己散掉
	if not trail.is_empty():
		for i in range(1, trail.size()):
			var a: float = clampf(float(trail[i]["a"]), 0.0, 1.0)
			var p0: Vector2 = trail[i - 1]["p"]
			var p1: Vector2 = trail[i]["p"]
			ci.draw_line(p0, p1, Color(0.45, 0.92, 1.0, 0.40 * a), maxf(1.0, r * 0.52 * a))
		# 尾巴末尾和球之间那一小截补上，别断开
		var head: Vector2 = trail[trail.size() - 1]["p"]
		ci.draw_line(head, pos, Color(0.80, 1.0, 1.0, 0.45), maxf(2.0, r * 0.26))

	match phase:
		PH_DASH:
			# 几道顺着移动方向的速度线，撞墙拐了也跟着转
			var dirv := _move_dir()
			var back := -dirv
			var perp := Vector2(-dirv.y, dirv.x)
			for i in 3:
				var off: float = (float(i) - 1.0) * r * 0.55
				var a2: float = 0.32 - 0.08 * float(i)
				ci.draw_line(pos + back * (r * 1.0) + perp * off,
					pos + back * (r * 3.1) + perp * off,
					Color(0.70, 0.98, 1.0, a2), maxf(2.0, r * 0.12))
			# 身前一小截亮尖
			ci.draw_line(pos + dirv * (r * 1.05), pos + dirv * (r * 2.3),
				Color(0.90, 1.0, 1.0, 0.60), 3.0)
			# 免伤状态：套一圈亮青
			ci.draw_arc(pos, r + 6.0, 0.0, TAU, 40, Color(0.60, 0.98, 1.0, 0.70), 4.0)

		PH_REST:
			# 停住：外圈慢慢收回来，读得出现在是在喘气
			var t: float = clampf(phase_t / maxf(rest_time, 0.01), 0.0, 1.0)
			ci.draw_arc(pos, r + 10.0 + r * 0.40 * t, 0.0, TAU, 48,
				Color(1.0, 1.0, 1.0, 0.28 * (1.0 - t)), 5.0)
			ci.draw_arc(pos, r + 8.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - t), 48,
				Color(0.55, 0.90, 1.0, 0.85), 5.0)

		_:
			# 蓄力进度环
			var t2: float = clampf(phase_t / cur_interval(), 0.0, 1.0)
			ci.draw_arc(pos, r + 12.0, 0.0, TAU, 48, Color(1, 1, 1, 0.09), 6.0)
			ci.draw_arc(pos, r + 12.0, -PI * 0.5, -PI * 0.5 + TAU * t2, 48,
				Color(0.35, 0.88, 1.0, 0.95), 6.0)
			# 快冲了就冒光
			if t2 > 0.8:
				ci.draw_circle(pos, r * 1.12, Color(0.55, 0.95, 1.0, (t2 - 0.8) * 0.6))


# 给侧边数据卡用的一句话状态
func phase_text() -> String:
	match phase:
		PH_DASH:
			return "冲刺 %.1fs" % maxf(0.0, dash_time - phase_t)
		PH_REST:
			return "停顿 %.1fs" % maxf(0.0, rest_time - phase_t)
		_:
			return "蓄力 %.1fs（第%d次）" % [maxf(0.0, cur_interval() - phase_t), dash_count + 1]


# 场上离自己最近的活球（队友不算：同队互相不掉血，没必要躲着走）
func _nearest():
	if world == null:
		return null
	# 被海皇的戟钉住时：第一目标就是那把戟（优先索敌，见 ball_base.pin_foe）
	var pf = pin_foe()
	if pf != null:
		return pf
	var best = null
	var best_d := INF
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		var d: float = pos.distance_to(b.pos)
		if d < best_d:
			best_d = d
			best = b
	return best


# 从最近那个球指向自己，就是「远离」的方向
func _away_dir() -> Vector2:
	var n = _nearest()
	if n == null:
		return Vector2.RIGHT.rotated(randf() * TAU)
	var dir: Vector2 = pos - n.pos
	if dir.length() < 0.001:
		return Vector2.RIGHT.rotated(randf() * TAU)
	return dir.normalized()


func codex_intro() -> String:
	return "个头最小、跑得最快的一个。出发前先死死瞄住一个方向，然后拖着一条长尾巴直扎出去，撞墙都不带拐弯的。"


func codex_points() -> Array:
	return [
		"锁一次方向（朝最近的球），锁完就不再改向，直冲到底",
		"蓄力间隔一次比一次短，压到最短 2 秒之后就一直那么快",
		"冲刺时速度极快，身后拖一条跟着移动方向走的长尾，冲完自己散掉",
		"冲刺时本体撞到谁就吃 3 点伤害，平时撞人不掉血",
		"冲刺全程免伤 50%，硬碰硬也不亏",
		"冲满 4 秒就原地停 2 秒喘气，喘完才重新攒下一次冲刺",
		"质量只有 1：撞谁都推不动对方，反而自己容易被弹飞",
	]
