extends "res://ball_base.gd"

#  ═══════════════════════════════════════════════════════════════
#  霰弹球
#  · 每隔 fire_interval 秒开一轮，一轮朝最近的球喷出一把子弹
#  · 每喷 pellet_count 颗，呈扇形散开，每颗扣 pellet_damage 点血
#  · 连喷成长：第 1、2 轮各 1 喷 → 第 3、4 轮 2 连喷 → 第 5、6 轮 3 连喷 ……
#    每射两次加一喷，封顶 max_burst，不会无限涨
#  · 每颗子弹只有一段射程（默认 = 自己半径 × 2），飞完就散，所以得贴脸才打得中
#  · 子弹命中只扣血、不给冲量，不影响对方走位
#  · 弹药图是两截短管 + 枪口闪，冷却期间球体外圈有进度环
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

const MUZZLE_LIFE := 0.18   # 枪口爆闪持续多久（纯视觉，不影响逻辑）

# ── 可调参数
var fire_interval := 3.0       # 隔多久开一轮
var pellet_count := 6          # 每喷几颗
var pellet_damage := 0.6       # 每颗子弹的伤害
var pellet_range_mult := 5.0   # 射程 = 自己半径 × 这个
var pellet_speed := 2000.0      # 子弹飞行速度（px/s）
var pellet_radius := 8.0       # 子弹半径（同时决定命中判定粗细）
var spread_deg := 46.0         # 扇形总张角
var burst_delay := 0.1        # 连喷之间隔多久
var max_burst := 9             # 连喷上限

# ── 运行时状态
var cool_t := 0.0              # 距离下一轮开火还有多久
var volley_count := 0          # 本局已经开过几轮
var burst_left := 0            # 本轮还剩几喷没打
var shot_t := 0.0              # 距离下一喷还有多久
var muzzle := 0.0              # 枪口闪光剩余时间
var aim_dir := Vector2.RIGHT   # 枪口朝向（只影响画出来的管子）
var pellets: Array = []        # 飞在空中的子弹

# ── 命中率统计（用户拍板的口径）
#   分母 = 本轮连喷的【喷数】，分子 = 本轮【命中的喷数】
#   例：连喷 10 下其中 5 下打中人 → 记「命中 5 / 发射 10」
#   ⚠ 整轮一发没中 → 整轮作废，不进统计（没命中就是无效记录）
var _shot_id := 0              # 每一喷一个递增编号，用来认「这颗弹丸是哪一喷打的」
var _volley_open := false      # 有一轮连喷还在等弹丸落地结算
var _volley_from := 0          # 本轮第一喷的编号
var _hit_sids := {}            # 本轮已经命中过的喷编号


# 结算当前这一轮。
# ⚠ 两个计数器都【必须限定在本轮的喷号区间里】。
#   早先版本直接拿 _hit_sids.size() 和 _volley_shots 相加，一旦上一轮还有
#   弹丸没落地就开了新一轮（_volley_shots 被清零、_hit_sids 还留着旧记录），
#   两轮的账就混到一起，偶发算出「命中 > 发射」。这就是那个 bug 的修法。
func _settle_volley() -> void:
	if not _volley_open:
		return
	var fired: int = _shot_id - (_volley_from - 1)
	if fired < 0:
		fired = 0
	var n := 0
	for sid in _hit_sids.keys():
		if int(sid) >= _volley_from:
			n += 1
	# 整轮一发没中就整轮作废，不进统计
	if n > 0:
		skill_cast += fired
		skill_hit += mini(n, fired)
	_volley_open = false
	_hit_sids.clear()


# 弹丸全落地之后结算这一轮连喷的成绩。
# ⚠ 必须在「本轮打出去的弹丸全都消失」之后结算：
#   一喷打完到最后一颗子弹落地有 0.1~0.2 秒，提前结算会把命中漏掉
func _settle_volley_if_done() -> void:
	if not _volley_open:
		return
	for p in pellets:
		if int(p["sid"]) >= _volley_from:
			return
	_settle_volley()


func _init() -> void:
	display_name = "霰弹球"
	color = Color("#2b9c8a")
	radius = 50.0
	hp = 100.0
	max_hp = 100.0
	mass = 70.0
	travel_speed = 510.0
	contact_damage = 0.0


func on_spawn() -> void:
	# 开局先等一轮，别一出生就贴脸偷袭
	cool_t = fire_interval
	volley_count = 0
	burst_left = 0
	shot_t = 0.0
	muzzle = 0.0
	pellets.clear()
	# 上一局没结算完的那一轮别带进新局
	_shot_id = 0
	_volley_open = false
	_volley_from = 0
	_hit_sids.clear()


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "fire_interval", "label": "发射 · 间隔（秒）", "type": "num", "min": 0.1, "max": 30.0, "step": 0.1},
		{"key": "pellet_count", "label": "发射 · 每喷颗数", "type": "num", "min": 1.0, "max": 30.0, "step": 1.0},
		{"key": "pellet_damage", "label": "子弹 · 单颗伤害", "type": "num", "min": 0.0, "max": 50.0, "step": 0.1},
		{"key": "pellet_range_mult", "label": "子弹 · 射程（×半径）", "type": "num", "min": 0.2, "max": 20.0, "step": 0.1},
		{"key": "pellet_speed", "label": "子弹 · 速度", "type": "num", "min": 50.0, "max": 4000.0, "step": 10.0},
		{"key": "pellet_radius", "label": "子弹 · 半径", "type": "num", "min": 2.0, "max": 60.0, "step": 1.0},
		{"key": "spread_deg", "label": "子弹 · 扇面角度", "type": "num", "min": 0.0, "max": 180.0, "step": 1.0},
		{"key": "burst_delay", "label": "连喷 · 每喷间隔（秒）", "type": "num", "min": 0.01, "max": 2.0, "step": 0.01},
		{"key": "max_burst", "label": "连喷 · 上限（喷）", "type": "num", "min": 1.0, "max": 10.0, "step": 1.0},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  连喷等级
#  第 n 轮连喷几次：1,1,2,2,3,3,4,4…… 每射两次加一喷，封顶 max_burst
# ═══════════════════════════════════════════════════════════════

func burst_at(n: int) -> int:
	if n < 1:
		return 1
	var b: int = int(floor(float(n + 1) / 2.0))
	return clampi(b, 1, maxi(1, int(max_burst)))


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		pellets.clear()
		return

	muzzle = maxf(0.0, muzzle - dt)
	_update_pellets(dt)
	_turn_aim(dt)
	_settle_volley_if_done()

	# 被压制：连喷和冷却一起停（在途弹丸已经被 interrupt_skill 收干净了）
	if skill_blocked():
		return

	# 被冰霜叠层之后：蓄力和连喷都变稀（倒计时走得慢 = 隔更久）
	var rm: float = rate_mult()

	# 正在连喷：等 shot_t 到点再补一喷
	if burst_left > 0:
		shot_t -= dt * rm
		if shot_t <= 0.0:
			_fire_once()
			burst_left -= 1
			shot_t = burst_delay
			if burst_left <= 0:
				cool_t = fire_interval
		return

	# 冷却：到点开新一轮，立刻打第一喷
	cool_t -= dt * rm
	if cool_t <= 0.0:
		volley_count += 1
		# 开新一轮前先把上一轮强制结掉：弹丸可能还在天上飞，
		# 不结的话新一轮的喷号区间会把上一轮的命中漏在外面
		_settle_volley()
		_volley_open = true
		_volley_from = _shot_id + 1
		burst_left = burst_at(volley_count)
		_fire_once()
		burst_left -= 1
		shot_t = burst_delay
		if burst_left <= 0:
			cool_t = fire_interval


# 枪口慢慢转向最近的活球，纯粹为了好看；真正发射方向在开火那一刻精确算
func _turn_aim(dt: float) -> void:
	var t = _nearest()
	if t == null:
		if vel.length() > 0.01:
			aim_dir = _turn_toward(aim_dir, vel.normalized(), dt * 5.0)
		return
	var d: Vector2 = t.pos - pos
	if d.length() > 0.001:
		aim_dir = _turn_toward(aim_dir, d.normalized(), dt * 10.0)


# 被压制时收招：连喷当场断、空中弹丸全收、冷却压满。
#   ⚠ `_volley_open = false` 必须一起做：命中率统计的窗口是按「一轮连喷」开合的，
#     半路掐断不关窗，这一轮就会被记成「发起了一堆、一发没中」
func interrupt_skill() -> void:
	# ⚠ 冷却冻住不重置（用户 2026-12-03：沉默只堵「不能放」，不清空读秒）
	burst_left = 0
	_volley_open = false
	pellets.clear()


# 打一喷：pellet_count 颗按扇面均匀铺开
func _fire_once() -> void:
	var dir := _aim_at_nearest()
	aim_dir = dir
	muzzle = MUZZLE_LIFE
	# 每一喷一个编号：弹丸飞在空中可能跨喷落地，靠编号才知道它是哪一喷打的
	_shot_id += 1

	var n: int = maxi(1, int(pellet_count))
	var half: float = deg_to_rad(spread_deg) * 0.5
	for i in n:
		var t: float = 0.5 if n == 1 else float(i) / float(n - 1)
		var a: float = dir.angle() + lerpf(-half, half, t)
		# 一颗一点小抖动，别像一把直尺摆在那
		a += randf_range(-0.025, 0.025)
		var v := Vector2(cos(a), sin(a))
		pellets.append({
			"pos": pos + v * (radius * 1.02),
			"dir": v,
			"trav": 0.0,
			"sid": _shot_id,
		})


func _aim_at_nearest() -> Vector2:
	var t = _nearest()
	if t != null:
		var d: Vector2 = t.pos - pos
		if d.length() > 0.001:
			return d.normalized()
	if vel.length() > 0.01:
		return vel.normalized()
	return aim_dir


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


# 子弹推进：分段走，高速时一帧也不会跨过小球；命中或飞完射程就消失
func _update_pellets(dt: float) -> void:
	if pellets.is_empty():
		return
	var range_len: float = radius * maxf(0.2, pellet_range_mult)
	var keep: Array = []

	for p in pellets:
		var step: float = pellet_speed * dt
		var seg_n: int = maxi(1, int(ceil(step / maxf(pellet_radius, 2.0))))
		var seg: float = step / float(seg_n)
		var hit = null
		var blocked := false
		for _k in seg_n:
			var prev: Vector2 = p["pos"]
			p["pos"] += p["dir"] * seg
			p["trav"] += seg
			# ── 法战球的屏障（名单内）：霰弹撞上去就被吃掉，不穿过去
			if world != null and world.barrier_block(prev, p["pos"]) != null:
				blocked = true
				break
			hit = _pellet_hit(p["pos"])
			if hit != null or p["trav"] >= range_len:
				break

		if blocked:
			continue          # 挡在屏障上，散掉
		if hit != null:
			if world != null and world.damage(hit, pellet_damage, self):
				# 这一喷只要有任意一颗弹丸打到人，这喷就算命中
				_hit_sids[int(p["sid"])] = true
			continue          # 打中就吃掉，不穿透
		if p["trav"] >= range_len:
			continue          # 飞完射程散掉
		keep.append(p)

	pellets = keep


func _pellet_hit(at: Vector2):
	if world == null:
		return null
	for b in foe_pool():
		# 队友身上直接穿过去，不然子弹会被自己人挡下来白瞎一轮
		if b == self or b.is_gone() or is_ally(b):
			continue
		if at.distance_to(b.pos) <= b.radius + pellet_radius:
			return b
	return null


func _turn_toward(from: Vector2, to: Vector2, max_step: float) -> Vector2:
	var diff: float = fposmod(to.angle() - from.angle() + PI, TAU) - PI
	var step: float = clampf(diff, -max_step, max_step)
	return Vector2(cos(from.angle() + step), sin(from.angle() + step))


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

func draw_extra(ci, _font) -> void:
	if not alive:
		return

	var dir := aim_dir
	var perp := Vector2(-dir.y, dir.x)
	var r := radius

	# ── 两根长管，双管霰弹枪的感觉（管尖稍微收窄，看得出朝向）
	for s in [-1.0, 1.0]:
		var o: Vector2 = perp * (r * 0.34 * s)
		var p0: Vector2 = pos + o + dir * (r * 0.30)
		var p1: Vector2 = pos + o + dir * (r * 1.86)
		ci.draw_line(p0, p1, Color("#123f39"), maxf(6.0, r * 0.17))
		ci.draw_line(p0 + perp * (-1.6 * s), p1 + perp * (-1.6 * s),
			Color("#43c4ad"), maxf(2.0, r * 0.055))
		# 枪口环
		ci.draw_line(p1 + perp * (r * 0.11), p1 - perp * (r * 0.11), Color("#63e0c8"), maxf(3.0, r * 0.075))

	# ── 枪口爆闪（「崩」的那一下）：连喷时每喷都会重新触发一次
	if muzzle > 0.0:
		var k: float = clampf(muzzle / MUZZLE_LIFE, 0.0, 1.0)   # 1 → 0
		var kd: float = k * k                                    # 锥体收得更快，不会长时间糊住别人
		var m: Vector2 = pos + dir * (r * 1.90)
		var grow: float = 1.0 - k

		# 向外炸开的冲击环，两层：外圈淡而宽，内圈亮而细
		ci.draw_arc(m, r * (0.50 + 2.30 * grow), 0.0, TAU, 48,
			Color(0.75, 1.0, 0.92, 0.30 * k * k), 22.0 * k + 2.0)
		ci.draw_arc(m, r * (0.45 + 1.80 * grow), 0.0, TAU, 48,
			Color(0.92, 1.0, 0.97, 0.70 * k), 10.0 * k + 1.5)

		# 朝发射方向的枪焰锥：外层大而淡，内层小而白
		var spike: float = r * (0.70 + 1.90 * k)
		var hw: float = r * 0.80 * k
		ci.draw_colored_polygon(PackedVector2Array([
			m + dir * (spike * 1.20), m + perp * (hw * 1.50), m - perp * (hw * 1.50)
		]), Color(1.0, 0.97, 0.86, 0.16 * kd))
		ci.draw_colored_polygon(PackedVector2Array([
			m + dir * spike, m + perp * hw, m - perp * hw
		]), Color(1.0, 0.98, 0.88, 0.55 * kd))
		ci.draw_colored_polygon(PackedVector2Array([
			m + dir * (spike * 0.62), m + perp * (hw * 0.52), m - perp * (hw * 0.52)
		]), Color(1.0, 1.0, 0.97, 0.95 * kd))

		# 十字星芒
		ci.draw_line(m - dir * (r * 1.05 * k), m + dir * (r * 2.45 * k),
			Color(1.0, 1.0, 0.96, 0.90 * k), maxf(2.0, r * 0.20 * k))
		ci.draw_line(m - perp * (r * 1.35 * k), m + perp * (r * 1.35 * k),
			Color(1.0, 1.0, 0.96, 0.58 * k), maxf(2.0, r * 0.13 * k))
		# 斜向的四条短芒，让星芒不那么规整
		for s in [-1.0, 1.0]:
			var dx: Vector2 = (dir + perp * s).normalized()
			ci.draw_line(m + dx * (r * 0.42), m + dx * (r * 1.45 * k),
				Color(1.0, 1.0, 0.94, 0.45 * k), maxf(1.5, r * 0.09 * k))

		# 核心光斑，两层叠出过曝感
		ci.draw_circle(m, r * (0.45 + 0.85 * k), Color(1.0, 0.96, 0.78, 0.38 * k))
		ci.draw_circle(m, r * (0.25 + 0.45 * k), Color(1.0, 1.0, 1.0, 0.95 * k))

		# 自己整个被照亮一下，配合冲击环往外胀一点
		ci.draw_circle(pos, r * (1.0 + 0.14 * grow), Color(1.0, 1.0, 1.0, 0.16 * k))

	# ── 外圈：冷却时是进度环，连喷时是脉冲环
	if burst_left > 0:
		var pulse: float = 0.5 + 0.5 * sin(muzzle * 42.0)
		ci.draw_arc(pos, r + 16.0, 0.0, TAU, 56, Color(0.55, 1.0, 0.92, 0.28 + 0.35 * pulse), 8.0)
	else:
		var tot: float = maxf(fire_interval, 0.001)
		var t2: float = clampf(1.0 - cool_t / tot, 0.0, 1.0)
		ci.draw_arc(pos, r + 16.0, 0.0, TAU, 64, Color(1.0, 1.0, 1.0, 0.10), 8.0)
		ci.draw_arc(pos, r + 16.0, -PI * 0.5, -PI * 0.5 + TAU * t2, 64,
			Color(0.24, 0.86, 0.74, 0.95), 8.0)

	# ── 球下方的小点：下一轮会连喷几次
	var nb: int = burst_at(volley_count + 1) if burst_left <= 0 else burst_at(volley_count)
	var dot_r := 4.5
	var gap := 15.0
	var total_w: float = gap * float(nb - 1)
	# 画在名字标签（半径 + 34）下面，别把球名糊住
	var dy: float = r + 64.0
	for i in nb:
		var dx: float = -total_w * 0.5 + gap * float(i)
		ci.draw_circle(pos + Vector2(dx, dy), dot_r, Color(0.24, 0.86, 0.74, 0.9))
		ci.draw_circle(pos + Vector2(dx, dy), dot_r * 0.45, Color(1, 1, 1, 0.75))

	# ── 子弹：亮青色的火花，带一段跟着速度方向的短拖尾
	var rng_len: float = radius * maxf(0.2, pellet_range_mult)
	for p in pellets:
		var fade: float = 1.0 - clampf(p["trav"] / maxf(rng_len, 1.0), 0.0, 1.0)
		var a: float = 0.35 + 0.65 * fade
		var tail: Vector2 = p["pos"] - p["dir"] * (pellet_radius * 4.2)
		ci.draw_line(tail, p["pos"], Color(0.50, 1.0, 0.90, 0.42 * a), pellet_radius * 1.7)
		ci.draw_line(tail, p["pos"], Color(0.88, 1.0, 0.97, 0.85 * a), pellet_radius * 0.8)
		ci.draw_circle(p["pos"], pellet_radius * 1.25, Color(0.55, 1.0, 0.90, 0.30 * a))
		ci.draw_circle(p["pos"], pellet_radius * 0.85, Color(0.94, 1.0, 0.99, a))


# 给侧边数据卡用的一句话状态
func phase_text() -> String:
	if burst_left > 0:
		var cur: int = burst_at(volley_count)
		var done: int = cur - burst_left
		return "连喷 %d/%d（第%d轮）" % [done, cur, volley_count]
	return "冷却 %.1fs（第%d轮 %d连喷）" % [
		maxf(0.0, cool_t), volley_count + 1, burst_at(volley_count + 1)]


func codex_intro() -> String:
	return "贴脸输出的散弹枪。一轮五发扇形喷出去，喷够两轮就多叠一层连喷，越打越密。"


func codex_points() -> Array:
	return [
		"每 3 秒开一轮，一轮 5 颗子弹，扇形铺开",
		"每打两轮，下一轮的连喷次数 +1，有上限",
		"子弹有射程限制，飞完射程自己消失，打不了太远",
		"单颗伤害很低，全靠数量和贴身喷，被它贴住很疼",
	]
