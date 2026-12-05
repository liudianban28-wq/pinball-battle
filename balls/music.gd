extends "res://ball_base.gd"

#  ═══════════════════════════════════════════════════════════════
#  音符球
#  · 每隔一段时间在自己脚下放一道音符波
#  · 波就是水波：从波源朝四面八方传，撞到墙就反弹、继续传，所以形状会被墙切、
#    越弹越不圆（用「沿方向走一段距离、遇墙翻向」的方式算波前，不是画圆环）
#  · 波前走过敌人扣 wave_damage；波在墙之间来回折返，扫过几遍就扣几遍，不封顶
#  · 同一道波里，敌人被原波扫过一次、又被反射波扫到的那一刻，额外禁锢 stun_time 秒
#    （只给这一次；之后继续折返不再重复定身，否则等于永久禁锢）
#  · 释放间隔一次比一次短，一直压到 wave_interval_min 为止
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

# ── 可调参数
var wave_interval := 6.0        # 第一次隔多久放一波
var wave_interval_step := 0.4   # 之后每放一波再缩短多少秒
var wave_interval_min := 3.0    # 最短缩到多少秒
var wave_life := 4.6            # 一波从发出到消失共几秒
var wave_reach := 660.0        # 这 3 秒里波前沿反射路径一共走多远
var wave_damage := 1.5          # 被波前扫到一次扣多少血
var wave_band := 26.0           # 波前厚度（判定宽度 + 画多粗）
var stun_time := 1.8            # 夹在两波之间的禁锢时长
var note_count := 10            # 波前挂几个音符（纯视觉）

# ── 运行时状态
var waves: Array = []           # 每波一个字典：o 波源 / t 已存活 / hit 命中次数 / glow 刚放出来的亮度
var cool_t := 0.0               # 距离下一波还有多久
var wave_count := 0             # 本局已经放过几波
var cast_flash := 0.0           # 刚放波时球本身闪一下

# ── 碰撞涟漪（纯视觉，不参与任何数值判定）
# 本体跟别的球撞上时，一圈光从自己球面冒出来往外荡，撞得越勤冒得越密
const BUMP_LIFE := 0.50         # 一圈涟漪从冒出到散尽用几秒
const BUMP_MAX := 6             # 同时最多留几圈，撞得再密也不会糊成一团
var bumps: Array = []           # 每圈一个字典：dir 撞击方向 / t 已存活


func _init() -> void:
	display_name = "音符球"
	color = Color("#9b6be0")
	radius = 62.0
	hp = 100.0
	max_hp = 100.0
	mass = 80.0
	travel_speed = 450.0
	contact_damage = 1.0


func on_spawn() -> void:
	waves.clear()
	bumps.clear()
	wave_count = 0
	cast_flash = 0.0
	# 开局先等一轮，别一出生就贴着人放波
	cool_t = wave_interval


# 本体和别的球撞上时，记一圈涟漪（画在球面上，往外荡）
# 只画给自己看，不扣血、不影响走位；撞谁、被谁撞都算
func on_contact(other) -> void:
	super.on_contact(other)
	if other == null or other.is_gone():
		return
	var d: Vector2 = other.pos - pos
	if d.length() < 0.001:
		d = Vector2.RIGHT.rotated(randf() * TAU)
	d = d.normalized()
	# 环是绕着球心画的，起点就压在自己球面上，所以是「从表面荡出来」
	bumps.append({"dir": d, "t": 0.0})
	# 定身贴着磨的时候每 0.18 秒就撞一次，超出上限就把最老的一圈挤掉
	if bumps.size() > BUMP_MAX:
		bumps.remove_at(0)


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "wave_interval", "label": "释放 · 首次间隔（秒）", "type": "num", "min": 0.2, "max": 30.0, "step": 0.1},
		{"key": "wave_interval_step", "label": "释放 · 每次缩短（秒）", "type": "num", "min": 0.0, "max": 5.0, "step": 0.05},
		{"key": "wave_interval_min", "label": "释放 · 最短间隔（秒）", "type": "num", "min": 0.1, "max": 30.0, "step": 0.1},
		{"key": "wave_life", "label": "波 · 从发出到消失（秒）", "type": "num", "min": 0.3, "max": 15.0, "step": 0.1},
		{"key": "wave_reach", "label": "波 · 这段时间走多远", "type": "num", "min": 100.0, "max": 6000.0, "step": 20.0},
		{"key": "wave_damage", "label": "波 · 每次扫到伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1},
		{"key": "wave_band", "label": "波 · 波前厚度", "type": "num", "min": 4.0, "max": 160.0, "step": 1.0},
		{"key": "stun_time", "label": "禁锢 · 时长（秒）", "type": "num", "min": 0.0, "max": 10.0, "step": 0.1},
		{"key": "note_count", "label": "视觉 · 波前音符数", "type": "num", "min": 0.0, "max": 40.0, "step": 1.0},
	])
	return d


# 这一次放完，下一次要等多久
func cur_interval() -> float:
	return maxf(wave_interval_min, wave_interval - wave_interval_step * float(wave_count))


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		waves.clear()
		bumps.clear()
		return

	cast_flash = maxf(0.0, cast_flash - dt * 5.0)

	# 碰撞涟漪推进：活过 BUMP_LIFE 就扔掉
	if not bumps.is_empty():
		var keep_b: Array = []
		for bp in bumps:
			bp["t"] = float(bp["t"]) + dt
			if float(bp["t"]) < BUMP_LIFE:
				keep_b.append(bp)
		bumps = keep_b

	# 被压制：节拍停住，不再放新的波（在途的已经被 interrupt_skill 收了）
	if skill_blocked():
		return

	# 放音符的节奏会被冰霜拖慢：倒计时走得慢 = 隔更久才放一道
	cool_t -= dt * rate_mult()
	if cool_t <= 0.0:
		_release_wave()
		cool_t = cur_interval()

	_update_waves(dt)


# 被压制时收招：在途的音波当场散掉（它以发射点为中心独立扩张，
# 人钉住了波还在扫全场，等于这条压制没生效），解封后重新等一个完整间隔
func interrupt_skill() -> void:
	# ⚠ 冷却冻住不重置（用户 2026-12-03：沉默只堵「不能放」，不清空读秒）
	waves.clear()


func _release_wave() -> void:
	wave_count += 1
	cast_flash = 1.0
	note_skill_cast()      # 放出一道音符波 = 一次技能发动
	# 每道波各自定一个「走多远」：不超过设定值，也不超过「到最远角 × 1.25」。
	# 走太远会在场地里来回弹成一团乱线，看不出是水波了
	var far: float = _far_corner(pos)
	waves.append({
		"o": pos,
		"t": 0.0,
		"hit": {},
		"glow": 1.0,
		"reach": minf(maxf(wave_reach, 100.0), far * 1.25),
	})


# 波源到场地四个角里最远的那个
func _far_corner(p: Vector2) -> float:
	var r: Rect2 = world.ARENA if world != null else Rect2(0, 0, 820, 820)
	var best: float = p.distance_to(r.position)
	best = maxf(best, p.distance_to(Vector2(r.end.x, r.position.y)))
	best = maxf(best, p.distance_to(r.end))
	best = maxf(best, p.distance_to(Vector2(r.position.x, r.end.y)))
	return best


# 波前沿反射路径已经走了多远
func _traveled(w: Dictionary) -> float:
	var life: float = maxf(wave_life, 0.05)
	return float(w.get("reach", wave_reach)) * clampf(float(w["t"]) / life, 0.0, 1.0)


func _update_waves(dt: float) -> void:
	if waves.is_empty():
		return
	var keep: Array = []
	for w in waves:
		w["t"] = float(w["t"]) + dt
		w["glow"] = maxf(0.0, float(w["glow"]) - dt * 4.0)

		if float(w["t"]) >= maxf(wave_life, 0.05):
			continue          # 到点就散

		_scan(w)
		keep.append(w)
	waves = keep


# 波前这一刻已经扫过 p 几遍。
# 做法是把矩形沿 x、y 两个方向无限镜像铺开：p 的每一个镜像副本都对应一条真实存在的
# 「反射 n 次之后打到这里」的路，副本到波源的直线距离就是那条路的路程。
# 数一数有多少个副本落在波前已经走到的距离内，就是「这一波扫过它几次」。
# 以前只算「直达 + 撞最近一面墙回来」两条，于是第三遍往后一律不算——来回折返的波
# 明明把人扫了五六遍，只扣两次血。
func _swept(o: Vector2, p: Vector2, rect: Rect2, D: float, half: float) -> int:
	var w: float = rect.size.x
	var h: float = rect.size.y
	if w <= 0.001 or h <= 0.001:
		return 0

	var lim: float = D + half          # 波前前沿 + 厚度，够到这个距离的副本就算扫过
	var lim2: float = lim * lim
	var ux: float = p.x - rect.position.x
	var uy: float = p.y - rect.position.y
	# 超出 lim 的副本不可能被够到，按场地尺寸算出要枚举几格就够，别白算
	var nx: int = int(ceil(lim / w))
	var ny: int = int(ceil(lim / h))

	var n := 0
	for i in range(-nx, nx + 1):
		# 偶数格是原样平移过来的，奇数格是翻面过来的（镜像世界一格一格翻着排）
		var mx: float = rect.position.x + float(i) * w
		mx += ux if (i % 2 == 0) else (w - ux)
		for j in range(-ny, ny + 1):
			var my: float = rect.position.y + float(j) * h
			my += uy if (j % 2 == 0) else (h - uy)
			if o.distance_squared_to(Vector2(mx, my)) <= lim2:
				n += 1
	return n


func _scan(w: Dictionary) -> void:
	if world == null or wave_damage <= 0.0:
		return

	var o: Vector2 = w["o"]
	var D: float = _traveled(w)
	var hit: Dictionary = w["hit"]
	var rect: Rect2 = world.ARENA

	for b in foe_pool():
		if b == self or b.is_gone():
			continue

		var half: float = wave_band * 0.5 + b.radius
		var swept: int = _swept(o, b.pos, rect, D, half)
		var st: int = int(hit.get(b, 0))
		if swept <= st:
			continue
		hit[b] = swept

		# 这一帧多扫过几遍就补几次伤害：波在场地里来回折返，
		# 每回来一趟就再扫一遍，扫几次扣几次，不封顶
		for _k in range(swept - st):
			# 一道波扫到几个人都只记一次命中，不然折返几下命中率就爆表了
			if world.damage(b, wave_damage, self) and not bool(w.get("landed", false)):
				w["landed"] = true
				note_skill_hit()

		# 禁锢只在「原波刚过、反射波头一次回来」那一下给，只给一次。
		# 要是之后每折返一遍都定身，人就被钉死在原地出不来了
		if st < 2 and swept >= 2 and stun_time > 0.0 \
				and not is_ally(b) and b.has_method("apply_stun"):
			var push: Vector2 = b.pos - o
			if push.length() < 0.001:
				push = Vector2.RIGHT
			b.apply_stun(stun_time, push.normalized())


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

const WAVE_COL := Color("#b98cff")
const WAVE_CORE := Color("#efe2ff")
const FRONT_SEG := 80          # 波前采样多少段


func draw_under(ci, font) -> void:
	if not alive or world == null:
		return
	var rect: Rect2 = world.ARENA

	for w in waves:
		var life: float = maxf(wave_life, 0.05)
		var t: float = float(w["t"])
		var D: float = _traveled(w)
		if D < 2.0:
			continue

		# 快消失的最后一小段淡出，别硬切
		var fade: float = clampf((life - t) / (life * 0.22), 0.0, 1.0)
		var pts := _front(w["o"], D, rect)

		ci.draw_polyline(pts, Color(WAVE_COL, 0.10 * fade), wave_band * 2.1)
		ci.draw_polyline(pts, Color(WAVE_COL, 0.46 * fade), wave_band)
		ci.draw_polyline(pts, Color(WAVE_CORE, 0.80 * fade), wave_band * 0.34)

		_draw_notes(ci, font, pts, t, fade)


# 波前：按角度取一圈射线，每条沿反射路径走 D 那么远，落点连起来就是水波的形状。
# 撞过墙、弹回来之后自然就不再是圆了
func _front(o: Vector2, D: float, rect: Rect2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in FRONT_SEG + 1:
		var a: float = TAU * float(i) / float(FRONT_SEG)
		# clamp 兜底：反射算到极限情况（正好在墙角、贴墙出发）也绝不让波前跑到场外
		pts.append(_walk(o, Vector2(cos(a), sin(a)), D, rect).clamp(rect.position, rect.end))
	return pts


# 从 o 沿 dir 走 dist，路上撞墙就翻向，返回最终落点。
# 每次都先判「x 和 y 哪面墙先到」，只翻那一轴——比按坐标猜墙稳，角落里不会抖出毛刺
func _walk(o: Vector2, dir: Vector2, dist: float, rect: Rect2) -> Vector2:
	var p := o
	var d := dir
	var left := dist
	var guard := 0
	while left > 0.001 and guard < 12:
		guard += 1

		var tx := 100000.0
		var ty := 100000.0
		if d.x > 0.0001:
			tx = (rect.end.x - p.x) / d.x
		elif d.x < -0.0001:
			tx = (rect.position.x - p.x) / d.x
		if d.y > 0.0001:
			ty = (rect.end.y - p.y) / d.y
		elif d.y < -0.0001:
			ty = (rect.position.y - p.y) / d.y
		tx = maxf(tx, 0.0)
		ty = maxf(ty, 0.0)

		var t: float = minf(tx, ty)
		if t >= left:
			return p + d * left

		if tx <= ty:
			p.x = rect.end.x if d.x > 0.0 else rect.position.x
			p.y += d.y * tx
			d.x = -d.x
		else:
			p.y = rect.end.y if d.y > 0.0 else rect.position.y
			p.x += d.x * ty
			d.y = -d.y

		left -= t
		# 刚翻完向要往外挪一丝，不然还在墙面上会被算出 0 距离
		p += d * 0.5
	return p


# 从 p 沿 d 打到墙还有多远（判定用不到，留着方便调试）
func _exit_dist(p: Vector2, d: Vector2, rect: Rect2) -> float:
	var t := 100000.0
	if d.x > 0.0001:
		t = minf(t, (rect.end.x - p.x) / d.x)
	elif d.x < -0.0001:
		t = minf(t, (rect.position.x - p.x) / d.x)
	if d.y > 0.0001:
		t = minf(t, (rect.end.y - p.y) / d.y)
	elif d.y < -0.0001:
		t = minf(t, (rect.position.y - p.y) / d.y)
	return maxf(t, 0.0)


# 音符挂在波前上，跟着波一起在场地里跑
func _draw_notes(ci, font, pts: PackedVector2Array, t: float, fade: float) -> void:
	var n: int = maxi(0, int(note_count))
	if n <= 0 or pts.size() < 2:
		return

	var fs := 40
	for i in n:
		var pos_i: float = float(i) / float(n) * float(pts.size() - 1) + t * 16.0
		var idx: int = int(pos_i) % (pts.size() - 1)
		if idx < 0:
			idx += pts.size() - 1
		var p: Vector2 = pts[idx]
		var txt: String = "♪" if i % 2 == 0 else "♫"
		var w2: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var col := Color(1.0, 0.96, 1.0, 0.95 * fade)
		ci.draw_string_outline(font, p + Vector2(-w2 * 0.5, fs * 0.35), txt,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0.28, 0.10, 0.45, 0.55 * fade))
		ci.draw_string(font, p + Vector2(-w2 * 0.5, fs * 0.35), txt,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func draw_extra(ci, font) -> void:
	if not alive:
		return

	var r := radius

	# 撞上那一瞬间：一圈光从球体表面冒出来，往外荡开
	# 起始半径就贴着球面（0.96r），所以看着是「从表面出来」，不是从球心长出来的
	for bp in bumps:
		var k: float = clampf(float(bp["t"]) / BUMP_LIFE, 0.0, 1.0)   # 0 → 1
		var d: Vector2 = bp["dir"]
		var ang: float = d.angle()
		var fd: float = (1.0 - k) * (1.0 - k)                          # 二次衰减，扫得快
		var rad: float = r * (0.96 + 1.24 * k)                         # 最大荡到 2.2 倍半径

		# 外侧一圈柔光垫底，让环看起来是「光」而不是「线」
		ci.draw_arc(pos, rad, 0.0, TAU, 64, Color(WAVE_COL, 0.26 * fd), 16.0 * fd + 3.0)
		# 主环
		ci.draw_arc(pos, rad, 0.0, TAU, 64, Color(WAVE_COL, 0.55 * fd), 7.0 * fd + 1.6)
		# 内芯细亮环，紧贴在主环内侧
		ci.draw_arc(pos, rad * 0.965, 0.0, TAU, 64, Color(WAVE_CORE, 0.85 * fd), 2.6 * fd + 0.9)

		# 朝被撞的那一侧再压一段更白的弧，方向感就出来了
		ci.draw_arc(pos, rad, ang - 0.80, ang + 0.80, 20,
			Color(1.0, 1.0, 1.0, 0.72 * fd), 4.5 * fd + 1.2)

		# 接触点那小块亮斑，跟着环一起往外挪，像溅出来的一点水花
		var c: Vector2 = pos + d * (r * (0.95 + 0.85 * k))
		ci.draw_circle(c, r * 0.16 * (1.0 - k) + 1.5, Color(WAVE_CORE, 0.60 * fd))

	# 刚放波的那一下，往外荡一圈
	if cast_flash > 0.0:
		var k: float = cast_flash
		ci.draw_arc(pos, r + (1.0 - k) * r * 1.6 + r * 0.2, 0.0, TAU, 48,
			Color(WAVE_COL, 0.55 * k), 6.0 * k + 1.0)
		ci.draw_circle(pos, r * (1.0 + 0.12 * (1.0 - k)), Color(WAVE_COL, 0.18 * k))

	# 冷却进度环
	var tot: float = maxf(cur_interval(), 0.001)
	var t2: float = clampf(1.0 - cool_t / tot, 0.0, 1.0)
	ci.draw_arc(pos, r + 16.0, 0.0, TAU, 64, Color(1, 1, 1, 0.09), 7.0)
	ci.draw_arc(pos, r + 16.0, -PI * 0.5, -PI * 0.5 + TAU * t2, 64,
		Color(WAVE_COL, 0.95), 7.0)

	# 球面正中一个音符
	var fs: int = int(clampf(r * 0.62, 22.0, 52.0))
	var mark := "♪"
	var mw: float = font.get_string_size(mark, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	ci.draw_string(font, pos + Vector2(-mw * 0.5, fs * 0.36), mark,
		HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.98, 1.0, 0.92))


# 给侧边数据卡用的一句话状态
func phase_text() -> String:
	return "下一波 %.1fs（第%d波）" % [maxf(0.0, cool_t), wave_count + 1]


func codex_intro() -> String:
	return "脚下不断放出一圈圈音符波。波像水波一样撞墙就反弹，被两道波前后夹住的球会被钉在原地动弹不得。"


func codex_points() -> Array:
	return [
		"原地放波，波前顺着反射路径铺满整个场地，形状会被墙切",
		"波在墙之间来回折返，扫过几次就扣几次血，折返得越多次数越多",
		"同一道波里被原波和反射波先后扫到的球，额外被禁锢一段时间",
		"禁锢每道波只给一次，之后再怎么折返也不会重复定身",
		"释放间隔一波比一波短，压到下限之后就一直那么快",
		"本体不撞人，全靠波打输出，本体被撞只会冒一圈涟漪（纯好看，不掉血）",
	]
