extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  初雪球
#  · 开局自带 60% 免伤，自己一下都不打人（本体碰撞伤害恒为 0）
#  · 熬过「蓄势」那 20 秒之后，每隔 1 秒朝自己周围放一圈冰霜，
#    范围是以自己为圆心、半径 = 本体半径 × frost_mult（永远比自己大）
#  · 命中：掉 2 点血，并叠一层减速（每层 -50 速度，最多 4 层，
#    每层各算 10 秒，互不影响）
#  · 叠到 4 层（>3）之后，每再挨一下就多吃 1 点伤害
#  · 连着挨两下（中间没断档）→ 冻住 2 秒，就是单纯把速度打成 0
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

# ── 可调参数
var dr := 0.6                # 蓄力期的免伤（0.6 = 只吃四成伤害）
var dr_per_layer := 0.12     # 开打之后：场上最厚的那叠有几层，每层给多少免伤
var warmup := 20.0           # 开打之前要熬多久
var frost_interval := 1.0    # 之后每隔几秒放一圈
var frost_mult := 4.1        # 冰霜半径 = 本体半径 × 这个数（>1，所以永远比自己大）
var frost_damage := 2.0      # 每次命中的伤害
var slow_cut := 80.0         # 每层减多少速度
var slow_max := 4.0          # 最多叠几层
var slow_dur := 12.0         # 每层各自持续几秒
var extra_damage := 1.0      # 到了门槛之后，每下额外多吃多少
var extra_at_layer := 2.0    # 从第几层起开始加这份伤（默认 2 层就能吃到）
var freeze_time := 2.0       # 连挨两下冻多久

# ── 运行时状态
var frost_t := 0.0           # 距离下一圈还有多久
var volley := 0              # 放过第几圈了
var hit_seq := {}            # 目标 → 上次挨的是第几圈（用来判「连着挨」）
var novas: Array = []        # 正在扩散的冰霜圈
var marks: Array = []        # 打完后留在地上的霜痕

const NOVA_LIFE := 1.05      # 一圈冰霜从荡出到散尽
const MARK_LIFE := 2.30      # 地上霜痕留多久
const FLAKES := 22           # 每圈甩出多少片雪晶
const BODY := 7              # 雾的「身体」由几个大团拼成（不画整圆，靠它凑出形状）
const MIST := 26             # 往外飘的碎雾团有几个（散开感全靠这一层）

const FROST := Color("#8fd4ff")
const ICE_CORE := Color("#eaf8ff")
const DEEP := Color("#3f9ad6")
const HEAD := preload("res://textures/初雪_head.png")   # 截屏抠出来的初雪头像（`_工具/抠初雪头.gd` 生成）


func _init() -> void:
	display_name = "初雪球"
	color = Color("#bfe4f5")
	radius = 66.0
	hp = 80.0
	max_hp = 80.0
	mass = 55.0
	travel_speed = 200.0
	contact_damage = 0.0


func has_custom_body() -> bool:
	return true


func icon_margin() -> float:
	return 1.42


func on_spawn() -> void:
	frost_t = 0.0
	volley = 0
	hit_seq = {}
	novas.clear()
	marks.clear()
	slows.clear()
	freeze_t = 0.0
	freeze_keep = Vector2.ZERO


func on_battle_reset() -> void:
	on_spawn()


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "dr", "label": "蓄力期 · 免伤（0.6=减60%）", "type": "num", "min": 0.0, "max": 0.95, "step": 0.05},
		{"key": "dr_per_layer", "label": "开打后 · 每层冻结值给多少免伤", "type": "num", "min": 0.0, "max": 0.50, "step": 0.01},
		{"key": "warmup", "label": "初雪 · 蓄势多久才开打（秒）", "type": "num", "min": 0.0, "max": 120.0, "step": 1.0},
		{"key": "frost_interval", "label": "冰霜 · 间隔（秒）", "type": "num", "min": 0.1, "max": 10.0, "step": 0.1},
		{"key": "frost_mult", "label": "冰霜 · 半径倍数（>1）", "type": "num", "min": 1.05, "max": 6.0, "step": 0.05},
		{"key": "frost_damage", "label": "冰霜 · 伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1},
		{"key": "slow_cut", "label": "减速 · 每层减多少速度", "type": "num", "min": 0.0, "max": 500.0, "step": 1.0},
		{"key": "slow_max", "label": "减速 · 最多几层", "type": "num", "min": 1.0, "max": 20.0, "step": 1.0},
		{"key": "slow_dur", "label": "减速 · 每层持续（秒）", "type": "num", "min": 0.5, "max": 60.0, "step": 0.5},
		{"key": "extra_damage", "label": "加伤 · 每下额外伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1},
		{"key": "extra_at_layer", "label": "加伤 · 从第几层开始", "type": "num", "min": 1.0, "max": 20.0, "step": 1.0},
		{"key": "freeze_time", "label": "连挨两下 · 冻结（秒）", "type": "num", "min": 0.0, "max": 20.0, "step": 0.1},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

# 被压制时收招：节拍清零 + 正在扩散的霜圈当场收掉
func interrupt_skill() -> void:
	# ⚠ frost_t 不重置（用户 2026-12-03）：封技只冻住读秒，解封接着读
	volley = 0
	novas.clear()
	marks.clear()


func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		novas.clear()
		marks.clear()
		return

	_update_novas(dt)
	if world == null:
		return

	# 蓄势期：什么都不做，老老实实挨打
	if float(world.game_time) < maxf(warmup, 0.0):
		return

	# 被压制：冰霜节拍停住，解封后从头攒（圈已经被 interrupt_skill 收了）
	if skill_blocked() or captured_by != null:
		return   # 被卷：已经荡出去的霜环（novas）照常走；不再起新一圈

	# 自己要是被别的初雪冻上，放冰霜的节奏也会跟着变慢
	frost_t += dt * rate_mult()
	if frost_t >= maxf(frost_interval, 0.05):
		frost_t = maxf(0.0, frost_t - maxf(frost_interval, 0.05))
		_nova()


# 冰霜半径。乘完再兜个底，保证一定比自己大
func frost_radius() -> float:
	return radius * maxf(frost_mult, 1.05)


# 放一圈冰霜：范围内每个敌人掉血 + 叠减速，叠满了加伤，连挨两下就冻住
func _nova() -> void:
	volley += 1
	note_skill_cast()      # 放一圈霜 = 一次技能发动
	var fr: float = frost_radius()
	novas.append({"r": fr, "t": 0.0, "seed": randf() * TAU})
	marks.append({"p": pos, "r": fr, "t": 0.0, "seed": randf() * TAU})

	if world == null:
		return

	var hits := 0
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		if pos.distance_to(b.pos) > fr + b.hit_radius():
			continue
		hits += 1

		world.damage(b, frost_damage, self)

		# 叠一层减速（记上是谁叠的，免伤要靠数这些层；rate 带过去让它动作变慢）。
		# 满了就把最早那层续上，不再加重
		var layers: int = b.add_slow(slow_cut, slow_dur, int(maxf(slow_max, 1.0)), self, dr_per_layer)
		# 叠到门槛层数（默认第 2 层）起，以后每挨一下就多吃一份
		if layers >= maxi(1, int(round(extra_at_layer))) and extra_damage > 0.0:
			world.damage(b, extra_damage, self)

		# 连着挨两下：上一圈也挨了，这一圈又挨 → 冻住
		if freeze_time > 0.0 and int(hit_seq.get(b, -9999)) == volley - 1:
			b.add_freeze(freeze_time)
		hit_seq[b] = volley

	if world.trace:
		print("[snow] 第%d圈 范围=%.0f 命中=%d" % [volley, fr, hits])
	# 这一圈扫到人就算命中，扫到几个都只记一次
	if hits > 0:
		note_skill_hit()


func _update_novas(dt: float) -> void:
	var kn: Array = []
	for n in novas:
		n["t"] = float(n["t"]) + dt
		if float(n["t"]) < NOVA_LIFE:
			kn.append(n)
	novas = kn

	var km: Array = []
	for m in marks:
		m["t"] = float(m["t"]) + dt
		if float(m["t"]) < MARK_LIFE:
			km.append(m)
	marks = km


# 免伤只在蓄力期白给；熬过蓄势之后，改成靠场上自己叠出来的冻结值换：
# 场上最厚的那个人身上有几层（只数这颗初雪自己叠的），就免伤几成（每层 10%）。
# 也就是说叠满 4 层时它是免伤 40% 的，越打越硬
func damage_mult() -> float:
	if world != null and float(world.game_time) < maxf(warmup, 0.0):
		return clampf(1.0 - clampf(dr, 0.0, 0.95), 0.05, 1.0)
	var layers: int = _field_max_layers()
	return clampf(1.0 - float(layers) * clampf(dr_per_layer, 0.0, 0.50), 0.05, 1.0)


# 场上「这颗初雪自己叠上去的」最多有几层
func _field_max_layers() -> int:
	if world == null:
		return 0
	var m := 0
	for b in world.balls:
		if b == self or b.is_gone():
			continue
		var c := 0
		for s in b.slows:
			if s.get("src", null) == self:
				c += 1
		if c > m:
			m = c
	return m


func phase_text() -> String:
	if world != null and float(world.game_time) < maxf(warmup, 0.0):
		return "蓄势 %.1fs · 免伤%.0f%%" % [maxf(warmup, 0.0) - float(world.game_time), dr * 100.0]
	var extra: String = ""
	if _field_max_layers() >= maxi(1, int(round(extra_at_layer))) and extra_damage > 0.0:
		# 整数就不拖一个 .0（"加伤+1" 比 "加伤+1.0" 好看）
		extra = " · 加伤+%s" % ("%.1f" % extra_damage).trim_suffix(".0")
	return "冰霜 范围%.0f · 免伤%.0f%%%s" % [
		frost_radius(), (1.0 - damage_mult()) * 100.0, extra]


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

# 冰霜圈铺在球体下面，免得把别的球糊住
func draw_under(ci, _font) -> void:
	if not alive:
		return

	# ── 地上残留的霜痕：一整片结霜的地面，慢慢化掉
	for m in marks:
		var mk: float = clampf(float(m["t"]) / MARK_LIFE, 0.0, 1.0)
		var mf: float = (1.0 - mk) * (1.0 - mk)
		var mr: float = float(m["r"])
		var mp: Vector2 = m["p"]
		var msd: float = float(m.get("seed", 0.0))

		# 霜面：不画整圆。一整块正圆铺下去，边上就是一条规规矩矩的圆弧，
		# 一眼看出是「画上去的一块面」。改成几团大小不一、位置错开的冷色块
		# 互相压着，拼出一片边缘本来就参差的地面
		for j in 7:
			var s1: float = _h(msd * 47.0 + float(j) * 3.71)
			var s2: float = _h(msd * 53.0 + float(j) * 2.39)
			var sa: float = msd + TAU * float(j) / 7.0 + (s1 - 0.5) * 0.62
			var sc: Vector2 = mp + Vector2(cos(sa), sin(sa)) * mr * (0.02 + 0.20 * s2)
			var sr: float = mr * (0.38 + 0.22 * s1)
			ci.draw_circle(sc, sr, Color(DEEP, 0.056 * mf))
			ci.draw_circle(sc, sr * 0.62, Color(FROST, 0.045 * mf))
		ci.draw_circle(mp, mr * 0.26, Color(ICE_CORE, 0.09 * mf))

		# 边缘不画线。改成沿一条不规则半径撒一圈碎霜块——
		# 一块块叠出来的毛边像「结霜」，一道线不管揉得多不规则都还是「画了个圈」。
		# 半径带故意拉得很宽（0.74~1.06），块的大小也差三倍，
		# 免得排成一条匀称的珠子项链
		for i in 38:
			var ha: float = _h(msd * 23.0 + float(i) * 4.13)
			var hb: float = _h(msd * 29.0 + float(i) * 5.77)
			var hc: float = _h(msd * 31.0 + float(i) * 6.19)
			var ea: float = msd + TAU * float(i) / 38.0 + (ha - 0.5) * 0.30
			var er: float = mr * (0.74 + 0.20 * hb + 0.12 * _wob(ea, msd, 0.11))
			var ec: Vector2 = mp + Vector2(cos(ea), sin(ea)) * er
			var eb: float = mr * (0.028 + 0.085 * hc * hc + 0.03 * hb)
			ci.draw_circle(ec, eb, Color(FROST, 0.150 * mf))
			ci.draw_circle(ec, eb * 0.55, Color(ICE_CORE, 0.115 * mf))

		# 霜针：扎在边缘那圈碎霜之间，长短差得比较开，不整齐反而像冰
		for i in 30:
			var g1: float = _h(msd * 37.0 + float(i) * 2.29)
			var a: float = msd + TAU * float(i) / 30.0 + (g1 - 0.5) * 0.16
			var inner: float = mr * (0.80 + 0.10 * sin(float(i) * 1.7))
			var outer: float = mr * (0.94 + 0.15 * sin(float(i) * 2.9) + 0.05 * g1)
			ci.draw_line(mp + Vector2(cos(a), sin(a)) * inner,
				mp + Vector2(cos(a), sin(a)) * outer, Color(ICE_CORE, 0.24 * mf), 2.6 * mf + 0.5)

	# ── 正在扩散的冰霜圈：本体表面起手，一路荡到范围边缘
	for n in novas:
		var k: float = clampf(float(n["t"]) / NOVA_LIFE, 0.0, 1.0)
		var fade: float = 1.0 - k
		var fr: float = float(n["r"])
		var sd: float = float(n.get("seed", 0.0))

		# ── 冰雾：一团冷气由里往外松开，分三层。
		# 边界的浓淡全靠「一层层叠上去」自然形成，不靠任何一条线
		var spread: float = 0.35 + 0.65 * k

		# ① 雾的「身体」：不画整圆。
		# 同心大圆叠起来一定是一块边缘规矩的圆盘子，看着就像贴了张半透明圆片；
		# 改成几个大团挤在中心、大小和位置都错开，拼出一坨本来就不规则的气。
		# 顺带解决了同心圆叠多了会咬出一圈圈暗带的问题
		for i in BODY:
			var b1: float = _h(sd * 41.0 + float(i) * 2.11)
			var b2: float = _h(sd * 43.0 + float(i) * 3.53)
			var b3: float = _h(sd * 47.0 + float(i) * 1.87)
			var ba: float = sd + TAU * float(i) / float(BODY) + (b1 - 0.5) * 0.80
			var bc: Vector2 = pos + Vector2(cos(ba), sin(ba)) * fr * spread * (0.04 + 0.28 * b2)
			var br: float = fr * spread * (0.34 + 0.24 * b3)
			ci.draw_circle(bc, br, Color(DEEP, 0.052 * fade))
			ci.draw_circle(bc, br * 0.62, Color(FROST, 0.046 * fade))

		# ③ 往外飘的碎雾团：一堆大小不一的软团，越到后面飘得越开、越淡。
		# 这一层专门负责「散开」的感觉——一坨一坨的气，比一道环像雾多了。
		# 距离按 t 拉开（0.42~1.60 倍），越靠外的团越小越淡，就有了往外散的味道
		for i in MIST:
			var h1: float = _h(sd * 13.0 + float(i) * 1.71)
			var h2: float = _h(sd * 17.0 + float(i) * 2.53)
			var h3: float = _h(sd * 19.0 + float(i) * 3.37)
			var a: float = sd + TAU * float(i) / float(MIST) + (h1 - 0.5) * 0.78
			var t: float = 0.42 + 0.84 * h2 + 0.34 * k
			var dd: float = fr * spread * t
			var rr: float = fr * (0.065 + 0.235 * h3) * (1.0 - 0.34 * t)
			var c: Vector2 = pos + Vector2(cos(a), sin(a)) * dd
			var th: float = clampf(1.0 - (t - 0.42) * 0.70, 0.15, 1.0)
			# 每团分三层由外向内叠——外圈大而淡、里圈小而浓，
			# 边缘才是「化开」的。只画一层实心圆，放大看就是一颗颗气泡
			ci.draw_circle(c, rr, Color(DEEP, 0.100 * fade * th))
			ci.draw_circle(c, rr * 0.68, Color(DEEP, 0.080 * fade * th))
			ci.draw_circle(c, rr * 0.42, Color(FROST, 0.110 * fade * th))

		ci.draw_circle(pos, fr * spread * 0.24, Color(ICE_CORE, 0.09 * fade))

		# ── 四道环已经删掉：环不管画得多不规则，本质还是一圈线，
		# 跟「寒气散开」是两回事。范围感交给雾本身的浓淡去做

		# ── 甩出去的雪晶：往外飞、一边自转一边化掉。
		# 距离和角度都按每片自己的固定随机数错开——排成一个等距的正圆
		# 太规矩了，一眼就看出是「画了个圈」，不是寒气拱出来的
		for i in FLAKES:
			var h1: float = _h(sd * 3.0 + float(i) * 1.37)
			var h2: float = _h(sd * 5.0 + float(i) * 2.71)
			var a: float = sd + TAU * float(i) / float(FLAKES) + (h1 - 0.5) * 0.13
			var d: float = (radius + (fr - radius) * (0.12 + 0.92 * k)) \
				* (0.86 + 0.30 * h2) * _wob(a, sd, 0.075)
			var fp: Vector2 = pos + Vector2(cos(a), sin(a)) * d
			var sz: float = (radius * 0.20 + 5.0) * (1.0 - k * 0.50) * (0.75 + 0.50 * h1)
			_flake(ci, fp, sz, a + k * 2.4, Color(ICE_CORE, 0.85 * fade))

		# ── 放射状冰棱：从本体边缘往外戳，铺满整个扇面。
		# 长度和角度都错开，不然就是一把等分的太阳辐条
		for i in 16:
			var g1: float = _h(sd * 7.0 + float(i) * 3.11)
			var g2: float = _h(sd * 11.0 + float(i) * 1.93)
			var a2: float = sd * 0.5 + TAU * float(i) / 16.0 + (g1 - 0.5) * 0.22
			var d0: float = radius * 1.02
			var d1: float = (radius + (fr - radius) * (0.26 + 0.74 * k) \
				* (0.80 + 0.28 * g2 + 0.10 * sin(float(i) * 2.3))) * _wob(a2, sd * 1.7, 0.060)
			ci.draw_line(pos + Vector2(cos(a2), sin(a2)) * d0,
				pos + Vector2(cos(a2), sin(a2)) * d1,
				Color(ICE_CORE, 0.34 * fade), 4.0 * fade + 1.0)



func _shard(ci, base: Vector2, dir: Vector2, length: float,
		col_hi: Color, col_lo: Color) -> void:
	var perp2 := Vector2(-dir.y, dir.x)
	var tip: Vector2 = base + dir * length
	var w: float = maxf(1.6, length * 0.26)
	ci.draw_colored_polygon(PackedVector2Array([
		base - perp2 * w * 0.5, tip, base + perp2 * w * 0.5
	]), col_lo)
	ci.draw_colored_polygon(PackedVector2Array([
		base - perp2 * w * 0.5, tip, base
	]), col_hi)
# 便宜的确定哈希：同一个输入永远给同一个 0~1 的数。
# 用来给每片雪晶／每根冰棱一个固定的随机偏移——固定才不会一帧一个样地乱抖
func _h(x: float) -> float:
	var v: float = sin(x * 12.9898) * 43758.5453
	return v - floor(v)


# 便宜的不规则半径：给一个角度，返回「这个方向上圆鼓出去多少」的倍数。
# 拿它算落点，雪晶／冰棱就不会落在一条完美的正圆上。
# ⚠ 只影响【画在哪】，判定半径一点不动（_nova 里还是用 frost_radius() 算圆）
# ⚠ 不要再拿它去 draw_polyline 勾一个闭合圈——环已经全部删了
func _wob(a: float, seed_v: float, amp: float) -> float:
	return 1.0 \
		+ amp * sin(a * 3.0 + seed_v) \
		+ amp * 0.62 * sin(a * 5.0 + seed_v * 1.7) \
		+ amp * 0.34 * sin(a * 8.0 + seed_v * 2.9)


# 六角雪花，一片片往外飞的那个
func _flake(ci, p: Vector2, r: float, rot: float, col: Color) -> void:
	for i in 3:
		var a: float = rot + PI * float(i) / 3.0
		var d := Vector2(cos(a), sin(a))
		ci.draw_line(p - d * r, p + d * r, col, maxf(1.4, r * 0.30))
		var perp := Vector2(-d.y, d.x)
		for s in [-1.0, 1.0]:
			var mid: Vector2 = p + d * r * 0.58
			ci.draw_line(mid, mid + perp * r * 0.34 * s + d * r * 0.22, col, maxf(1.0, r * 0.20))
	ci.draw_circle(p, maxf(1.2, r * 0.20), col)


func draw_extra(ci, _font) -> void:
	if not alive:
		return
	var r := radius
	var gt: float = 0.0
	if world != null:
		gt = float(world.game_time)
	var pulse: float = 0.5 + 0.5 * sin(gt * 2.0)

	# ── ① 外围冷光晕：三层叠，越往外越淡（单层会像贴了个圆环）
	for i in 3:
		var t: float = float(i) / 2.0
		ci.draw_arc(pos, r + 4.0 + 9.0 * t + 3.0 * pulse, 0.0, TAU, 64,
			Color(FROST, 0.09 - 0.024 * t), 10.0 - 3.0 * t)

	# ── ② 球体：冰面。30 层同心圆往左上偏 —— 层数少了会看出一圈圈色带（像洋葱）
	for i in 30:
		var t2: float = float(i) / 29.0
		var rr: float = r * (1.0 - 0.88 * t2)
		ci.draw_circle(pos + Vector2(-0.09, -0.11) * (r * t2), rr,
			Color("#1d5d8c").lerp(Color("#e6f6ff"), pow(t2, 0.80)))

	# ── ③ 头像：按圆形裁进球面（48 边形 + 手算 UV，不依赖 clip）
	_draw_portrait(ci, HEAD, pos, r * 0.94, Vector2(0.50, 0.41), 0.54, Color(1, 1, 1, 1))

	# ── ④ 冰壳：上缘亮、下缘暗，像头像封在冰里；外沿压暗一圈，别像贴纸
	ci.draw_arc(pos, r * 0.955, deg_to_rad(155.0), deg_to_rad(335.0), 48,
		Color(1.0, 1.0, 1.0, 0.34), 3.0)
	ci.draw_arc(pos, r - 1.5, 0.0, TAU, 72, Color("#0a3350", 0.55), 6.0)
	ci.draw_arc(pos, r - 4.0, 0.0, TAU, 72, Color(FROST, 0.42), 2.2)

	# ── ⑤ 边缘六根冰晶：身份感靠这几根戳出来的尖
	for i in 6:
		var a: float = TAU * float(i) / 6.0 + 0.26
		var d := Vector2(cos(a), sin(a))
		_shard(ci, pos + d * (r * 0.94), d,
			r * (0.20 + 0.06 * sin(gt * 1.7 + float(i))),
			Color(ICE_CORE, 0.75), Color("#5aa8d4", 0.55))

	# ── ⑥ 蓄势期：外圈倒计时环，走满就开始放冰霜
	if world != null:
		var left: float = clampf(1.0 - float(world.game_time) / maxf(warmup, 0.01), 0.0, 1.0)
		if left > 0.0:
			var rq: float = r + 15.0
			ci.draw_arc(pos, rq, 0.0, TAU, 48, Color(1, 1, 1, 0.09), 7.0)
			ci.draw_arc(pos, rq, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - left), 48,
				Color(FROST, 0.95), 7.0)
			ci.draw_arc(pos, rq, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - left), 48,
				Color(1.0, 1.0, 1.0, 0.55), 2.4)


# 把贴图按圆形贴上去：不用 clip，直接 N 边形 + 手算 UV
func _draw_portrait(ci, tex: Texture2D, center: Vector2, rad: float,
		uv_center: Vector2, uv_scale: float, mod: Color) -> void:
	if tex == null:
		return
	var seg := 56
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	for i in seg:
		var a: float = TAU * float(i) / float(seg)
		var d := Vector2(cos(a), sin(a))
		pts.append(center + d * rad)
		uvs.append(uv_center + d * (uv_scale * 0.5))
		cols.append(mod)
	ci.draw_polygon(pts, cols, uvs, tex)


func codex_intro() -> String:
	return "一片慢悠悠飘着的初雪。它自己从不主动伤人，只在熬过一段蓄势之后，一圈一圈地把寒气往四周荡开——被冻住的次数越多，跑得越慢。"


func codex_points() -> Array:
	return [
		"蓄力期（开局 20 秒）自带 60% 免伤；本体碰撞伤害恒为 0，自己一下都不打人",
		"熬过蓄势之后，每隔 1 秒朝自己周围放一圈冰霜，造成 2 点伤害",
		"范围是「以自己为圆心、半径 = 本体半径 × 2.2」，永远比自己大",
		"每次命中叠一层减速：每层 -50 移速，最多 4 层，每层各算 10 秒、互不影响",
		"从第 2 层起，每再挨一下就额外多吃 1 点伤害（层数门槛可以在参数里调）",
		"连着挨两下（中间没断档）会被冻住 2 秒：单纯把速度打成 0",
		"蓄力期一过，那 60% 免伤就没了，改成靠场上的冻结值换：最厚的那叠有几层，就免伤几成（每层 10%，叠满 4 层 = 40%）",
	]
