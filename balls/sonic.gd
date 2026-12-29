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

# ── 外观（2026-12-14 重做，纯视觉，一个字节都不碰机制）
const BOOM_LIFE := 0.55     # 起步音爆环活多久
const BODY_BANDS := 8       # 球面外圈加速带分几段

# ── 素材（pixelfx · water，本来就是青蓝系，不用染色就是音速球的色）
# ⚠⚠⚠ 贴图必须 preload，_draw() 里 load() 同帧会拿到纯白
# ⚠ 帧参数照 .json 抄，别自己算网格
# 起步音爆：水波涟漪，60 帧里跳 4 取 16 张（0.55s ÷ 16 ≈ 34ms）
const RIPPLE_SHEET := preload("res://特效/sheets/water/214_ripples.png")
const RIPPLE_FW := 136.0
const RIPPLE_FH := 52.0
const RIPPLE_COLS := 5
const RIPPLE_FIRST := 12    # ⚠ 前 12 帧只是几圈小水花，起步就该是有量的大环
const RIPPLE_STEP := 3
const RIPPLE_COUNT := 16
const RIPPLE_INNER := 115.0   # 源图里涟漪实际只占这么宽，按它定标才不会一炸占满场
# 起步音爆里的闪电链：248×104、5 列、55 帧，横向拉满、右端带一颗亮球头
const LIGHT_SHEET := preload("res://特效/sheets/lightning/081_chain-lightning.png")
const LIGHT_FW := 248.0
const LIGHT_FH := 104.0
const LIGHT_COLS := 5
const LIGHT_FIRST := 6
const LIGHT_STEP := 3
const LIGHT_COUNT := 16
# 拖尾上的电弧：144×112、5 列、28 帧。放射状四向分叉，方向不敏感。
# ⚠⚠ 别用 086_spark-arc —— 那套 64 帧全是「从下往上劈开的 Y 形树杈」，
#   横铺在拖尾上等于每段都竖一根枝，方向全错。
const ARC_SHEET := preload("res://特效/sheets/lightning/090_zap-hit.png")
const ARC_FW := 144.0
const ARC_FH := 112.0
const ARC_COLS := 5
const ARC_FRAMES := 28
# 球面旋涡：漩涡，30fps 循环
const SWIRL_SHEET := preload("res://特效/sheets/water/220_whirlpool.png")
const SWIRL_FW := 128.0
const SWIRL_FH := 84.0
const SWIRL_COLS := 8
const SWIRL_FRAMES := 90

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

# 纯视觉状态（不进存档、不影响任何判定）
var swirl_t := 0.0              # 球面旋涡相位。⚠ 不乘 rate_mult，冻住也照转
var booms: Array = []           # 起步音爆：每圈 {p 起点, t 已活多久, dir 朝向}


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
	# 纯视觉时钟：球面旋涡和音爆环。⚠ 不跟 rate_mult，冻住的时候环还得转完
	swirl_t += dt
	_update_booms(dt)
	if not alive:
		trail.clear()
		return

	# 被压制：阶段机停住（冲刺已经被 interrupt_skill 拉回蓄力了），尾巴照常淡出
	if skill_blocked():
		_fade_trail(dt)
		return
	if captured_by != null:
		# 被卷：已经冲起来的那一段照常跑完；蓄力中不再起新的冲刺
		_fade_trail(dt)
		if phase == PH_DASH:
			phase_t += dt
			if phase_t >= maxf(dash_time, 0.05):
				_begin_rest()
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
	# 起步那一下在脚下留一圈音爆（纯视觉，不给 vel 加任何东西）
	booms.append({"p": pos, "t": 0.0, "dir": dash_dir})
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


# 音爆环：只往前跑时间，不碰别的东西
func _update_booms(dt: float) -> void:
	if booms.is_empty():
		return
	var keep: Array = []
	for b in booms:
		b["t"] = float(b["t"]) + dt
		if float(b["t"]) < BOOM_LIFE:
			keep.append(b)
	booms = keep


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

# 现在实际在往哪个方向跑。撞墙反弹之后尾巴跟着转，不再一直指着出发方向
func _move_dir() -> Vector2:
	if vel.length() > 0.001:
		return vel.normalized()
	return dash_dir


# 球面是青蓝能量球，自带完整外形 —— main 不用再垫实心圆和描边
# ⚠⚠ 覆盖成 true 的代价：受击闪白也归自己画（见 _draw_sonic_body 末尾）
func has_custom_body() -> bool:
	return true


# 外圈加速带顶到 0.88r + 硬边，留一点余量给球库格子
func icon_margin() -> float:
	return 1.04


# 球面：青蓝能量球 + 旋转加速带 + 速度核心
# ⚠⚠ 外圈别用整圈 draw_arc —— 那画出来就是个圆环。要等分短弧 + 相位偏移才转得起来
func _draw_sonic_body(ci, c: Vector2, r: float, lean: Vector2 = Vector2.ZERO) -> void:
	# 2026-12-14 定稿：回到第一版（用户点名「改成你改的第一版」）
	# ⚠⚠ 所有颜色从 color 派生，不许写死 RGB
	# lean：冲刺时把光源往前推，亮面朝前 = 迎风
	var lit: Vector2 = Vector2(-0.11, -0.13) * r + lean * r

	# ① 背光面
	ci.draw_circle(c, r, color.darkened(0.58))

	# ② 主体：11 圈不透明插值，外圈深、内圈本色
	#   ⚠ 不能用同一个亮色 alpha 叠十层（中心与边缘一样亮 = 平板铁片）
	#   ⚠⚠⚠ 圆心跟着 lit 平移，半径就必须同步收 —— 否则 rr + |lit|*k > r 的那几圈
	#     直接顶出球壳，在球外留下一道实心月牙（用户三次读成「铁环」）。
	#     第一版看着没事只是因为它没 lean，偏移朝左上、和亮部同色看不出来。
	var lmax: float = lit.length()
	for i in 11:
		var k: float = float(i) / 10.0
		var rr: float = minf(r * (0.98 - 0.062 * k), r - lmax * k)
		ci.draw_circle(c + lit * k, rr, color.darkened(lerpf(0.62, 0.02, k)))

	# ③ 旋涡：三道偏心弧，圆心跟着 swirl_t 绕圈
	for i in 3:
		var ph: float = swirl_t * 1.9 + TAU * float(i) / 3.0
		var off: Vector2 = Vector2(cos(ph), sin(ph)) * (r * 0.18) + lit * 0.5
		ci.draw_arc(c + off, r * (0.66 - 0.11 * float(i)), ph * 1.4, ph * 1.4 + PI * 1.20, 20,
			Color(0.88, 1.0, 1.0, 0.16 + 0.07 * float(i)), r * (0.15 - 0.03 * float(i)))

	# ④ 核心：偏左上一颗光核，越往里越白
	ci.draw_circle(c + lit, r * 0.44, Color(color.lightened(0.35), 0.26))
	ci.draw_circle(c + lit, r * 0.26, Color(color.lightened(0.72), 0.42))
	ci.draw_circle(c + lit * 1.2, r * 0.09, Color(1, 1, 1, 0.30))

	# ⑤ 外圈加速带：八段短弧反向转
	for i in BODY_BANDS:
		var a0: float = TAU * float(i) / float(BODY_BANDS) - swirl_t * 2.6
		ci.draw_arc(c, r * 0.90, a0, a0 + TAU / float(BODY_BANDS) * 0.46, 10,
			Color(color.lightened(0.55), 0.26), maxf(1.2, r * 0.045))

	# ⑥ 硬边 + 左上环境反光
	ci.draw_arc(c, r - 1.0, 0.0, TAU, 48, Color(0, 0, 0, 0.18), 2.0)
	ci.draw_arc(c + lit * 1.1, r * 0.84, PI * 1.02, PI * 1.74, 20,
		Color(1, 1, 1, 0.26), maxf(1.5, r * 0.055))

	# ⑦ 受击闪白
	if flash > 0.02:
		ci.draw_circle(c, r * 0.99, Color(1, 1, 1, flash * 0.34))


# 倾斜椭圆的采样点：基向量 × 长短轴，纯数学，不需要 draw_set_transform
func _ellipse_pts(c: Vector2, a: float, b: float, rot: float) -> PackedVector2Array:
	var ux := Vector2(cos(rot), sin(rot))
	var uy := Vector2(-sin(rot), cos(rot))
	var pts := PackedVector2Array()
	for i in 33:
		var t: float = TAU * float(i) / 32.0
		pts.append(c + ux * (cos(t) * a) + uy * (sin(t) * b))
	return pts


# 拖尾：两层梯形带 —— 外层宽而淡铺体积，内层窄而亮定路线。
# ⚠⚠ 逐段 draw_line 宽度一阶一阶变，接缝处会露出「台阶」。要用四边形按两端宽度收口，
#     再在拐点补圆堵住急转弯豁开的三角。
func _draw_trail(ci, r: float) -> void:
	if trail.size() < 2:
		return
	for pass_i in 2:
		var wide: float = 2.20 if pass_i == 0 else 1.0
		var dim: float = 0.34 if pass_i == 0 else 1.0
		var tint := Color(0.42, 0.92, 1.0)
		if pass_i == 1:
			tint = Color(0.80, 1.0, 1.0)
		for i in range(1, trail.size()):
			var a0: float = clampf(float(trail[i - 1]["a"]), 0.0, 1.0)
			var a1: float = clampf(float(trail[i]["a"]), 0.0, 1.0)
			var p0: Vector2 = trail[i - 1]["p"]
			var p1: Vector2 = trail[i]["p"]
			# ⚠⚠⚠ 拖尾是画在球【之后】的。最新那几个点就贴着球（上一帧位置），
			#   梯形半宽能到 1.7r，会把整颗球糊成一块灰白。
			#   光靠 skip 会在球后留下断层 —— 正确做法是让宽度【按离球距离收细】，
			#   到球面上收到 0，自然接上球缘。
			var d0: float = p0.distance_to(pos)
			var d1: float = p1.distance_to(pos)
			if d0 < r * 0.52 or d1 < r * 0.52:
				continue
			var tp0: float = clampf((d0 - r * 0.62) / (r * 0.95), 0.0, 1.0)
			var tp1: float = clampf((d1 - r * 0.62) / (r * 0.95), 0.0, 1.0)
			var seg: Vector2 = p1 - p0
			if seg.length_squared() < 0.0001:
				continue
			var nrm: Vector2 = Vector2(-seg.y, seg.x).normalized()
			var w0: float = r * 0.78 * a0 * wide * (0.25 + 0.75 * tp0)
			var w1: float = r * 0.78 * a1 * wide * (0.25 + 0.75 * tp1)
			var al: float = (a0 + a1) * 0.5 * dim * 0.46
			ci.draw_colored_polygon(PackedVector2Array([
				p0 + nrm * w0 * 0.5, p1 + nrm * w1 * 0.5,
				p1 - nrm * w1 * 0.5, p0 - nrm * w0 * 0.5]), Color(tint, al))

	# 拖尾上爬的电弧：沿路径撒四个不同帧的电流，越靠球越亮。
	# ⚠ 素材不能旋转（draw_set_transform 会冲掉 main 的世界变换），所以选的是
	#   四向放射的 zap-hit，乱窜本身就是电弧的样子；不追求沿拖尾方向对齐。
	for k in 4:
		var ai: int = int(float(trail.size() - 1) * (0.20 + 0.19 * float(k)))
		if ai <= 0 or ai >= trail.size():
			continue
		var aa: float = clampf(float(trail[ai]["a"]), 0.0, 1.0)
		if aa < 0.08:
			continue
		var ap: Vector2 = trail[ai]["p"]
		var af: int = (int(swirl_t * 34.0) + k * 9) % ARC_FRAMES
		var ax: float = float(af % ARC_COLS) * ARC_FW
		var ay: float = float(af / ARC_COLS) * ARC_FH
		# ⚠ 尺寸别低于 1.8r：zap-hit 图案在格子里只占中间约 65%，缩到 1.4r 后
		#   实际电弧只剩几十像素，压在拖尾里根本看不见
		var asz: float = r * (1.90 + 0.34 * float(k))
		var ash: float = asz * ARC_FH / ARC_FW
		ci.draw_texture_rect_region(ARC_SHEET,
			Rect2(ap - Vector2(asz, ash) * 0.5, Vector2(asz, ash)),
			Rect2(Vector2(ax, ay), Vector2(ARC_FW, ARC_FH)),
			Color(0.92, 1.0, 1.0, 1.15 * aa))
			# ⚠ 别在每个接点补圆：点距比半宽还小，圆叠成一串珠子，带子会变毛毛虫。
			#   梯形本身两侧是直线收口，天然接得上。


# ── 冲刺：力量感是四层叠出来的 ──
#   ① 残影（刚还在这儿）② 弓形激波前沿（空气被压成一道壁）
#   ③ 身后气锥（突破音障那朵云）④ 楔形速度线（撕开的边）
func _draw_dash_fx(ci, r: float) -> void:
	var dirv := _move_dir()
	var back := -dirv
	var perp := Vector2(-dirv.y, dirv.x)

	# ① 残影：沿路径留三个半透明球影，越旧越小越淡
	#   ⚠⚠ 残影圆弧半径跟球几乎一样，如果落点离球太近，两圆相叠就只剩球边一道灰月牙
	#     —— 读成「铁环」。必须等 trail 真正甩开 r 以上才画。
	if trail.size() >= 6:
		for k in 3:
			var idx: int = int(float(trail.size() - 1) * (0.42 + 0.16 * float(k)))
			if idx < 0 or idx >= trail.size():
				continue
			var ar: float = clampf(float(trail[idx]["a"]), 0.0, 1.0)
			var ap0: Vector2 = trail[idx]["p"]
			if ap0.distance_to(pos) < r * 1.15:
				continue
			ci.draw_circle(ap0, r * (0.94 - 0.11 * float(k)),
				Color(0.72, 0.98, 1.0, 0.10 * ar))

	# ② 空气墙撤了。
	#   ⚠⚠⚠ 手摆折线也只是「浅弧」，只要它跟球等距、圆滑、两端不收成尖，
	#     静态图里永远是 WiFi 信号 —— 试过 reach 1.12r（贴球 = 灰月牙）和 1.72r
	#     （甩开 = 两道 WiFi），两种都错。空气被顶开这件事交给音爆椭圆和气锥去做，
	#     球前方不留任何弧线。

	# ③ 音障锥：三层从球后缘向后收成尖 —— 突破音障那朵云的形状。
	#   ⚠⚠⚠ 前顶点必须落在【球后缘】。放 ±perp（球心横截面）时三角形前半截压在球面上，
	#     alpha 叠出个白色大楔子，看着像球缺了一块。
	# ⚠⚠⚠ 三个前顶点必须退到球【后缘以外】(>= 1.02r)。底边是横跨 perp 的直线，
	#   只要它的中点（在 back 轴上）离球心 < r，整条边就穿进球内，三角形铺在球面上，
	#   读成「球被削掉一块灰白」。0.46r / 0.34r / 0.22r 都是穿过球的。
	# ⚠⚠ 横向别张太开（0.90r 时是一朵很宽的扇形云，抢戏）——
	#   音障锥是【贴着球身往后收】的一条，不是朝两侧摊开的裙摆。
	ci.draw_colored_polygon(PackedVector2Array([
		pos + back * (r * 1.02) + perp * (r * 0.58), pos + back * (r * 3.10),
		pos + back * (r * 1.02) - perp * (r * 0.58)]),
		Color(0.86, 0.99, 1.0, 0.13))
	ci.draw_colored_polygon(PackedVector2Array([
		pos + back * (r * 1.02) + perp * (r * 0.36), pos + back * (r * 2.20),
		pos + back * (r * 1.02) - perp * (r * 0.36)]),
		Color(0.94, 1.0, 1.0, 0.20))
	ci.draw_colored_polygon(PackedVector2Array([
		pos + back * (r * 1.02) + perp * (r * 0.16), pos + back * (r * 1.45),
		pos + back * (r * 1.02) - perp * (r * 0.16)]),
		Color(1.0, 1.0, 1.0, 0.28))

	# ④ 速度线：四条楔形，从球后缘散开成扇形，中间两条最长。
	#   ⚠⚠ 别让四条等距等宽地平行拉出去 —— 那是「栅栏」，不是被撕开的气流。
	#     尾端要比头端散得更开，每条长度也拉开，才有往后飙出去的感觉。
	for i in 4:
		var sp: float = (float(i) - 1.5) / 1.5
		var av: float = absf(sp)
		var off0: Vector2 = perp * (sp * r * 0.60)
		var off1: Vector2 = perp * (sp * r * 1.60)
		var l0: float = r * 1.00
		var l1: float = r * (4.20 - 0.50 * av)
		var wd: float = r * (0.10 + 0.06 * (1.0 - av))
		ci.draw_colored_polygon(PackedVector2Array([
			pos + back * l0 + off0 + perp * wd,
			pos + back * l1 + off1,
			pos + back * l0 + off0 - perp * wd,
		]), Color(0.96, 1.0, 1.0, 0.30 + 0.16 * (1.0 - av)))

	# ⑥ 起步瞬间的白热：冲出去头 0.35 秒整颗球在过曝 —— 这才是「砰」的那一下。
	#   ⚠ 普通 alpha 混合（不是加性），所以 0.42 不会饱和成死白，只是亮一档
	#   ⚠⚠ 这里【不许】再套整圈 draw_arc：亮球外面一道等粗闭合圆环，读出来就是「铁环」。
	#     周围的空气墙已经由弓形激波前沿 + 音爆椭圆交代了，不缺这一圈。
	if phase_t < 0.35:
		var bo: float = 1.0 - phase_t / 0.35
		# ⚠⚠⚠ 别再用「一个大圆 + 外扩」。单层硬边 draw_circle 半径一旦超过 r，
		#   露在球外那一圈就是一道闭合灰环 —— 用户三次读成「铁环」。
		#   要过曝就多层 alpha 递减往球心里叠，半径封在球面上，靠叠亮不靠往外长。
		for k in 5:
			var gk: float = float(k) / 4.0
			ci.draw_circle(pos, r * (1.00 - 0.16 * gk), Color(0.92, 1.0, 1.0, 0.11 * bo))


# 起步音爆：直接放水波涟漪的序列帧。
# ⚠⚠⚠ 这活儿别自己画 —— 手画的圆环+刺永远是一圈几何图形，
#   素材里每一帧的边都是碎的、带二次涟漪的，那股「空气被推出去」是真的。
func _draw_boom(ci, bm: Dictionary, r: float) -> void:
	var t: float = clampf(float(bm["t"]) / BOOM_LIFE, 0.0, 1.0)
	var bp: Vector2 = bm["p"]
	var f: float = 1.0 - t
	var idx: int = clampi(int(t * float(RIPPLE_COUNT)), 0, RIPPLE_COUNT - 1)
	var fi: int = RIPPLE_FIRST + idx * RIPPLE_STEP
	var sx: float = float(fi % RIPPLE_COLS) * RIPPLE_FW
	var sy: float = float(fi / RIPPLE_COLS) * RIPPLE_FH
	var sc: float = r * (3.90 + 6.20 * t) / RIPPLE_INNER
	# 闪电链：音爆不只是「一圈波」，还得是「一道电」。
	# ⚠⚠ 素材是横向的，而我们没法旋转贴图（draw_set_transform 是替换不是相乘，
	#   会把 main 传进来的世界变换冲掉）—— 所以只在起步那一瞬间横着炸开，方向不敏感
	var lf: int = clampi(int(t * float(LIGHT_COUNT)), 0, LIGHT_COUNT - 1)
	var lfi: int = LIGHT_FIRST + lf * LIGHT_STEP
	var lx: float = float(lfi % LIGHT_COLS) * LIGHT_FW
	var ly: float = float(lfi / LIGHT_COLS) * LIGHT_FH
	# ⚠ 别拉到 7.2r —— 球在起步后只飞出 1~2r，半幅 3.6r 的闪电会整片糊在球面上，
	#   把青蓝球盖成一块灰白。5.2r 刚好铺满椭圆长轴、够不着球。
	var lw: float = r * 5.20
	var lh: float = lw * LIGHT_FH / LIGHT_FW
	ci.draw_texture_rect_region(LIGHT_SHEET,
		Rect2(bp - Vector2(lw, lh) * 0.5, Vector2(lw, lh)),
		Rect2(Vector2(lx, ly), Vector2(LIGHT_FW, LIGHT_FH)),
		Color(1.0, 1.0, 1.0, 0.92 * f))

	ci.draw_texture_rect_region(RIPPLE_SHEET,
		Rect2(bp - Vector2(RIPPLE_FW, RIPPLE_FH) * sc * 0.5,
			Vector2(RIPPLE_FW, RIPPLE_FH) * sc),
		Rect2(Vector2(sx, sy), Vector2(RIPPLE_FW, RIPPLE_FH)),
		Color(1.0, 1.0, 1.0, 0.55 * f * f))

	# 绷紧的椭圆光圈：两层错开、越涨越扁。
	# ⚠⚠ 光靠素材不够「顶」—— 素材边缘是碎的、柔的，缺一条绷直的边。
	#   叠这两道锐利椭圆，冲击波才有「把空气顶出去」的那道壁。
	# ⚠⚠⚠ 长轴必须【垂直于冲刺方向】。波前是被球顶开的一块扁平盘 ——
	#   顺着跑道拉长（长轴沿 dir）怎么调都像在地上画了个跑道椭圆，永远不垂直。
	#   所以 rx 给 perp、ry 给 dir：横向张到 5.8r，沿方向只铺 2.2r。
	# ⚠⚠ 方向锁在【起步那一刻】（bm["dir"]），不跟实时 vel。
	#   波前是历史痕迹、钉在起点上，本就该固定朝出发方向；跟 vel 走反而会在
	#   撞墙反弹那一帧整盘翻转 180°，闪一下。
	var bd: Vector2 = bm.get("dir", Vector2.RIGHT)
	if bd.length_squared() < 0.0001:
		bd = Vector2.RIGHT
	bd = bd.normalized()
	var bq := Vector2(-bd.y, bd.x)      # 垂直方向 = 椭圆长轴
	for i in 2:
		var tt: float = clampf(t - 0.10 * float(i), 0.0, 1.0)
		var ff: float = 1.0 - tt
		# ⚠ 指数 0.62：起手快、收尾慢。线性涨看着像匀速气球，不像冲击波
		var grow: float = pow(tt, 0.62)
		# rx 是长轴（横向，⊥ 冲刺），ry 是短轴（沿冲刺，只薄薄一层）
		var rx: float = r * (1.45 + 4.35 * grow) * (1.0 + 0.25 * float(i))
		var ry: float = r * (0.50 + 1.15 * grow)
		var pts := PackedVector2Array()
		for j in 33:
			var a: float = TAU * float(j) / 32.0
			pts.append(bp + bq * (cos(a) * rx) + bd * (sin(a) * ry))
		ci.draw_polyline(pts, Color(0.60, 0.95, 1.0, 0.72 * ff * ff),
			maxf(1.5, r * (0.17 - 0.06 * float(i))), true)
		# 长轴两端各一个亮点：横向绷到头的两个尖（垂直于冲刺方向的那两端）
		for sgn in [-1.0, 1.0]:
			ci.draw_circle(bp + bq * (sgn * rx), r * 0.14 * ff,
				Color(0.75, 0.99, 1.0, 0.65 * ff * ff))

	# 第二重：贴在大波前内侧的小椭圆 —— 双重加速感。
	#   大环是「已经冲出去了」，这一小圈紧跟在后、涨得更快更亮，读作「还在使劲」。
	#   ⚠⚠ 同样长轴 ⊥ 冲刺方向；也【不】用 draw_arc，只许沿 bq/bd 采样铺折线，
	#     否则两端朝向跟冲刺方向毫无关系。
	var t2: float = clampf(t * 1.55, 0.0, 1.0)
	var ff2: float = 1.0 - t2
	if ff2 > 0.01:
		var g2: float = pow(t2, 0.55)
		var rx2: float = r * (0.68 + 1.66 * g2)
		var ry2: float = r * (0.26 + 0.46 * g2)
		# ⚠ 中心往后（-bd）挪一道，两环不能同心 —— 同心读成「环套环」，
		#   错开才有「一波接一波推出去」的意思
		var c2: Vector2 = bp - bd * (r * 1.52)
		var pts2 := PackedVector2Array()
		for j in 33:
			var a2: float = TAU * float(j) / 32.0
			pts2.append(c2 + bq * (cos(a2) * rx2) + bd * (sin(a2) * ry2))
		ci.draw_polyline(pts2, Color(0.72, 0.98, 1.0, 0.85 * ff2 * ff2),
			maxf(1.5, r * 0.10), true)
		for sgn in [-1.0, 1.0]:
			ci.draw_circle(c2 + bq * (sgn * rx2), r * 0.09 * ff2,
				Color(0.85, 1.0, 1.0, 0.70 * ff2 * ff2))


func draw_extra(ci, _font) -> void:
	var r := radius

	# 冲刺时把光源往前推，亮面朝前 = 迎风
	# ⚠ 别推太狠（0.17 会让最内圈收缩到 0.6r，亮区塌成小点），0.10 够了
	var lean := Vector2.ZERO
	if phase == PH_DASH:
		lean = _move_dir() * 0.10
	_draw_sonic_body(ci, pos, r, lean)

	# 缩略图（球库 / 名单 / 图鉴）：拖尾、速度线、音爆环都是战场状态，
	# 静态预览里全是假的，格子也只有 124px，一律不画
	if icon_mode:
		return

	# ── 起步音爆
	for b in booms:
		_draw_boom(ci, b, r)

	# ── 拖尾
	_draw_trail(ci, r)

	match phase:
		PH_DASH:
			_draw_dash_fx(ci, r)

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
			ci.draw_arc(pos, r + 17.0, 0.0, TAU, 48, Color(0.70, 0.95, 1.0, 0.035), 3.0)
			ci.draw_arc(pos, r + 17.0, -PI * 0.5, -PI * 0.5 + TAU * t2, 48,
				Color(0.35, 0.88, 1.0, 0.95), 5.0)
			# 快冲了：一圈从外往里收紧的聚焦环 —— 比单纯冒光读得出「要冲了」这个信息
			if t2 > 0.72:
				var k2: float = (t2 - 0.72) / 0.28
				ci.draw_circle(pos, r * 1.10, Color(0.55, 0.95, 1.0, 0.16 * k2))
				ci.draw_arc(pos, lerpf(r * 3.10, r * 1.16, k2), 0.0, TAU, 40,
					Color(0.65, 0.97, 1.0, 0.28 + 0.50 * k2), 3.0 + 3.5 * k2)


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
