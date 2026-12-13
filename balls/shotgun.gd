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

# ── 外观配色（纯视觉，跟数值无关）
const SHELL_DARK := Color("#0d2b2a")   # 弹壳/枪管的暗部
const STEEL := Color("#1c5a52")        # 受光面的钢绿
const COPPER := Color("#d8a64a")       # 铜（底缘箍、底火、枪口环）
const COPPER_HI := Color("#f6d894")    # 铜高光
const COPPER_DARK := Color("#8a5f22")  # 铜暗部
const GLOW := Color("#63e0c8")         # 球的青色光

# ── 枪口焰贴图：Kenney Particle Pack（CC0，见 特效/kenney_particle/README.md）
#   ⚠⚠ 一律 preload，绝不在 _draw 里 load()（同帧采样会得到一张纯白图）
const MUZZLE_SOFT := preload("res://特效/kenney_particle/muzzle_04.png")   # 外圈软焰
const MUZZLE_CORE := preload("res://特效/kenney_particle/muzzle_01.png")   # 内圈锐芯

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
		if at.distance_to(b.pos) <= b.hit_radius() + pellet_radius:
			return b
	return null


func _turn_toward(from: Vector2, to: Vector2, max_step: float) -> Vector2:
	var diff: float = fposmod(to.angle() - from.angle() + PI, TAU) - PI
	var step: float = clampf(diff, -max_step, max_step)
	return Vector2(cos(from.angle() + step), sin(from.angle() + step))


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

# 球体整个自己画（弹壳明暗 + 双管 + 枪口），战场和球库图标都走 draw_extra。
#   ⚠ 覆盖成 true 之后 main 不再画实心圆/描边/受击闪白 —— 球体的层次全在 draw_extra 里
func has_custom_body() -> bool:
	return true


# 两根管子伸到 1.30r、枪口端面再外扩一点，格子按 radius 贴边会裁掉
func icon_margin() -> float:
	return 1.62


# 确定性哈希（纯视觉随机一律走它）：0..1。别用 randf —— 跟帧率乱蹦、还污染回放轨道
# 把一张柔光贴图按正方形糊在 at（不旋转），特效里的烟/光晕用它
func _draw_soft(ci, tex: Texture2D, at: Vector2, size: float, col: Color) -> void:
	if tex == null or size <= 1.0:
		return
	var hs: float = size * 0.5
	ci.draw_polygon(PackedVector2Array([
		at + Vector2(-hs, -hs), at + Vector2(hs, -hs),
		at + Vector2(hs, hs), at + Vector2(-hs, hs)]),
		PackedColorArray([col, col, col, col]),
		PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]),
		tex)


# 把一张「火头朝上」的贴图，沿 dir 方向糊成一片火焰
#   ⚠ 手算四边形 + UV（不用 draw_set_transform：那是替换，父级的世界变换会丢）
func _draw_flame(ci, tex: Texture2D, from: Vector2, dir: Vector2, length: float, width: float, col: Color) -> void:
	if tex == null or length <= 1.0:
		return
	var perp := Vector2(-dir.y, dir.x)
	var base: Vector2 = from
	var tip: Vector2 = from + dir * length
	var hw: float = width * 0.5
	var pts := PackedVector2Array([
		base - perp * hw, base + perp * hw, tip + perp * hw, tip - perp * hw])
	var cols := PackedColorArray([col, col, col, col])
	# 贴图的火头在上（v=0），所以尖端配 v=0
	var uvs := PackedVector2Array([
		Vector2(0.0, 1.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0), Vector2(0.0, 0.0)])
	ci.draw_polygon(pts, cols, uvs, tex)


func _h31(x: float) -> float:
	var v: int = int(x * 7919.0) & 0x7fffffff
	v = (v ^ (v >> 13)) * 1274126177
	v = v ^ (v >> 16)
	return float(v & 0xffff) / 65535.0


func draw_extra(ci, _font) -> void:
	if not alive:
		return

	var dir := aim_dir
	var perp := Vector2(-dir.y, dir.x)
	var r := radius
	var k_mz: float = clampf(muzzle / MUZZLE_LIFE, 0.0, 1.0) if MUZZLE_LIFE > 0.0 else 0.0
	# 开火后坐：管子整体往后缩一点，缩得干净利落再弹回去
	var recoil: float = r * 0.17 * k_mz

	# ═══════ ① 球体：一颗立在枪架上的巨型弹壳 ═══════
	#    ⚠ 全部叠在基类那颗圆上（不接管 has_custom_body），受击闪白还能透出来
	# 球面明暗：16 层同心圆，圆心逐层往左上偏 —— 出来的是「左上受光、右下入暗」
	# 的球体体积感。⚠ 不要用「一个半透明大圆压上去」那种做法，那只会变成一块脏斑
	var steps: int = 22
	for i in steps:
		var t: float = float(i) / float(steps - 1)
		var rr: float = r * (1.0 - 0.87 * t)
		var off: Vector2 = Vector2(-0.11, -0.13) * (r * t)
		ci.draw_circle(pos + off, rr, SHELL_DARK.lerp(Color("#37bda6"), t * t * 0.92))
	# 左上硬高光 + 一条弧形反光（金属球必须有的那两笔）
	ci.draw_circle(pos + Vector2(-0.42, -0.46) * r, r * 0.19, Color(1, 1, 1, 0.22))
	ci.draw_arc(pos, r * 0.62, deg_to_rad(196.0), deg_to_rad(268.0), 18,
		Color(0.80, 1.0, 0.96, 0.22), maxf(2.0, r * 0.05))
	# 底部环境反光：一条冷弧
	ci.draw_arc(pos, r * 0.70, deg_to_rad(52.0), deg_to_rad(128.0), 18,
		Color(GLOW, 0.22), maxf(2.0, r * 0.07))

	# 弹壳滚花：细放射纹，只在最外圈一点点
	for i in 20:
		var ka: float = TAU * float(i) / 20.0 + dir.angle() * 0.5
		var kd: Vector2 = Vector2(cos(ka), sin(ka))
		ci.draw_line(pos + kd * (r * 0.930), pos + kd * (r * 0.978),
			Color(SHELL_DARK, 0.35), maxf(1.0, r * 0.012))

	# 铜带：暗底 → 铜面 → 受光侧亮线，三层才是金属，单层一定像生锈
	ci.draw_arc(pos, r * 0.845, 0.0, TAU, 80, Color("#4a2e0d"), maxf(4.0, r * 0.070))
	ci.draw_arc(pos, r * 0.845, 0.0, TAU, 80, Color("#b8842f", 0.98), maxf(2.0, r * 0.042))
	ci.draw_arc(pos, r * 0.872, deg_to_rad(150.0), deg_to_rad(300.0), 26,
		Color(COPPER_HI, 0.85), maxf(1.0, r * 0.016))
	ci.draw_arc(pos, r * 0.818, 0.0, TAU, 80, Color(SHELL_DARK, 0.55), maxf(1.0, r * 0.012))

	# 边缘压暗：球体和背景分开
	ci.draw_arc(pos, r - maxf(1.0, r * 0.030), 0.0, TAU, 56,
		Color(SHELL_DARK, 0.90), maxf(2.0, r * 0.060))

	# 底火：六边形铜帽三层（暗底 → 铜面 → 深孔），加一点斜高光
	_draw_hex(ci, pos, r * 0.315, Color(COPPER_DARK, 0.98))
	_draw_hex(ci, pos, r * 0.268, Color(COPPER, 0.98))
	_draw_hex(ci, pos + Vector2(-0.03, -0.035) * r, r * 0.215, Color(COPPER_HI, 0.60))
	_draw_hex(ci, pos, r * 0.135, Color(0.035, 0.075, 0.075, 0.96))
	ci.draw_circle(pos + Vector2(-0.045, -0.05) * r, r * 0.042, Color(COPPER_HI, 0.85))

	# ═══════ ② 双枪管：短、粗、带机匣 ═══════
	#   ⚠ 比例是重点：以前 1.86r 长 + 0.15r 粗，细长得像两根筷子插在球上
	var tip_len: float = r * 1.30
	for s2 in [-1.0, 1.0]:
		var o: Vector2 = perp * (r * 0.175 * s2)
		var b0: Vector2 = pos + o + dir * (r * 0.10 - recoil)
		var tip: Vector2 = pos + o + dir * (tip_len - recoil)
		var bw: float = maxf(9.0, r * 0.300)

		# 机匣：管根那一坨，短而厚，管子和球体的接缝就藏进去了
		var rc0: Vector2 = pos + o - dir * (r * 0.12 - recoil)
		var rc1: Vector2 = pos + o + dir * (r * 0.58 - recoil)
		ci.draw_line(rc0, rc1, Color("#071f1e"), bw * 1.50)
		ci.draw_line(rc0 - perp * (bw * 0.42), rc1 - perp * (bw * 0.42),
			Color(STEEL, 0.75), maxf(1.5, bw * 0.13))
		# 机匣尾部一颗铜铆钉
		ci.draw_circle(rc0 + dir * (r * 0.12), maxf(1.5, bw * 0.21), Color(COPPER_DARK, 0.95))
		ci.draw_circle(rc0 + dir * (r * 0.12) + Vector2(-0.02, -0.02) * r,
			maxf(1.0, bw * 0.09), Color(COPPER_HI, 0.9))

		# 管身三层：暗底 → 受光上缘 → 细高光
		ci.draw_line(b0, tip, Color("#04191a"), bw)
		ci.draw_line(b0 - perp * (bw * 0.28), tip - perp * (bw * 0.28),
			Color(STEEL, 0.95), maxf(2.0, bw * 0.30))
		ci.draw_line(b0 - perp * (bw * 0.36), tip - perp * (bw * 0.36),
			Color(GLOW, 0.60), maxf(1.0, bw * 0.10))
		ci.draw_line(b0 + perp * (bw * 0.44), tip + perp * (bw * 0.44),
			Color(STEEL, 0.70), maxf(1.2, bw * 0.11))

		# 管中段一道铜箍
		var band: Vector2 = b0.lerp(tip, 0.44)
		ci.draw_line(band - perp * (bw * 0.60), band + perp * (bw * 0.60),
			Color(COPPER_DARK, 0.98), maxf(2.0, bw * 0.22))

		# 枪口端面：一块横跨两管的金属面 + 两个黑孔。
		#   ⚠ 别一根管各画一个铜环 —— 两环相邻会连成一个「8」字，像挂了两枚戒指
		#   ⚠⚠ 端面半高必须 = 孔心偏移 + 孔半径，否则两个孔的铜环会从端面上下探出去，
		#      看着像被刀切掉两个半圆
		var half_gap: float = r * 0.175
		var face_r: float = bw * 0.56
		var face_h: float = half_gap + face_r * 0.96
		ci.draw_circle(tip, face_r, Color("#071f1e"))
		ci.draw_colored_polygon(PackedVector2Array([
			tip - perp * face_h - dir * face_r,
			tip + perp * face_h - dir * face_r,
			tip + perp * face_h + dir * face_r,
			tip - perp * face_h + dir * face_r,
		]), Color("#0a2624"))
		# 上缘受光亮边，跟管身同一套光
		ci.draw_line(tip - perp * face_h - dir * (face_r * 0.86),
			tip + perp * face_h - dir * (face_r * 0.86),
			Color(COPPER_DARK, 0.95), maxf(2.0, bw * 0.13))
		# 两个孔
		for s3 in [-1.0, 1.0]:
			var hole: Vector2 = tip + perp * (half_gap * s3) - dir * (bw * 0.04)
			ci.draw_circle(hole, face_r * 0.56, Color(0.010, 0.030, 0.030, 1.0))
			ci.draw_arc(hole, face_r * 0.56, 0.0, TAU, 22, Color(COPPER, 0.75), maxf(1.2, bw * 0.07))
			if k_mz <= 0.0:
				# 刚打完还烫：孔里的暗红余温呼吸
				var heat: float = 0.18 + 0.10 * sin(cool_t * 2.6)
				ci.draw_circle(hole, face_r * 0.40, Color(1.0, 0.45, 0.14, maxf(heat, 0.0) * 0.55))

	# 两管之间压一条暗缝：两管贴得紧、颜色又一样，不压缝就是一整块带条纹的板
	ci.draw_line(pos + dir * (r * 0.16 - recoil), pos + dir * (r * 1.24 - recoil),
		Color("#020e0d", 0.92), maxf(1.6, r * 0.030))

	# 两管之间的连接筋 + 中间一颗小铜环（真枪的管夹）
	#   ⚠ 管夹别往 0.98r 靠 —— 会正好落在枪口端面两个孔中间，看着像第三只孔
	var mid0: Vector2 = pos + dir * (r * 0.46)
	var mid1: Vector2 = pos + dir * (r * 0.72)
	ci.draw_line(mid0, mid1, Color("#071f1e"), maxf(3.0, r * 0.10))
	ci.draw_circle(mid0.lerp(mid1, 0.5), maxf(3.0, r * 0.075), Color(COPPER_DARK, 0.95))
	ci.draw_circle(mid0.lerp(mid1, 0.5) + Vector2(-0.01, -0.012) * r,
		maxf(1.5, r * 0.032), Color(COPPER_HI, 0.9))

	# ═══════ ③ 枪口爆闪 ═══════
	if k_mz > 0.0:
		var k: float = k_mz
		var kd: float = k * k                       # 锥体收得更快，不会长时间糊住别人
		var m: Vector2 = pos + dir * (tip_len + r * 0.04 - recoil)
		var grow: float = 1.0 - k

		# 向外炸开的冲击环，两层：外圈淡而宽，内圈亮而细
		#   ⚠ 环也是暖白的 —— 全用冷白叠上去，枪口就成了一团灰雾，火气全没了
		ci.draw_arc(m, r * (0.42 + 1.15 * grow), 0.0, TAU, 40,
			Color(1.0, 0.88, 0.62, 0.20 * kd), 14.0 * k + 2.0)
		ci.draw_arc(m, r * (0.38 + 0.90 * grow), 0.0, TAU, 40,
			Color(1.0, 0.94, 0.80, 0.46 * k), 7.0 * k + 1.5)

		# 枪焰本体：Kenney 的贴图，外软内锐两层
		#   ⚠ 贴图「火头朝上」画，这里手算四边形 + UV 把它转到 aim_dir，
		#     不用 draw_set_transform —— 那个是【替换】变换，会把外面世界的偏移/缩放一起抹掉
		# 枪焰分三层：底层是 Kenney 的软光贴图（染成暖橙，负责柔和的外圈衰减），
		# 中层是手画的锥（形状和颜色完全可控），顶层贴一张锐芯当纹理。
		#   ⚠ 白色贴图直接 alpha 混在深色底上会发灰、像烟不像火，
		#     所以贴图只当「光晕」，真正决定形状和颜色的是中间那几层锥
		var spike: float = r * (0.75 + 1.75 * k)
		var hw: float = r * 0.72 * k
		# 锥体分 6 层往里收：单层三角的直边一眼就能看出来，叠几层并且越里越亮，
		#   边缘就被一层层浅色糊掉了，看着才是火不是纸片
		for li in 6:
			var lt: float = float(li) / 5.0
			var sp2: float = spike * lerpf(1.26, 0.44, lt)
			var hw2: float = hw * lerpf(1.46, 0.32, lt)
			var col2: Color = Color(1.0, 0.50, 0.13).lerp(Color(1.0, 1.0, 0.95), lt * lt)
			ci.draw_colored_polygon(PackedVector2Array([
				m + dir * sp2, m + perp * hw2, m - perp * hw2
			]), Color(col2, (0.055 + 0.52 * lt * lt) * kd))

		# 焰心：一颗死白的圆，压在最里面
		ci.draw_circle(m + dir * (r * 0.10 * k), r * (0.30 + 0.42 * k), Color(1.0, 1.0, 0.97, 0.95 * kd))

		# 十字星芒 + 四条斜芒（让星芒不那么规整）
		ci.draw_line(m - dir * (r * 0.55 * k), m + dir * (r * 1.35 * k),
			Color(1.0, 1.0, 0.96, 0.80 * k), maxf(1.6, r * 0.13 * k))
		ci.draw_line(m - perp * (r * 0.80 * k), m + perp * (r * 0.80 * k),
			Color(1.0, 1.0, 0.96, 0.50 * k), maxf(1.4, r * 0.09 * k))
		for s in [-1.0, 1.0]:
			var dx: Vector2 = (dir + perp * s).normalized()
			ci.draw_line(m + dx * (r * 0.42), m + dx * (r * 1.45 * k),
				Color(1.0, 1.0, 0.94, 0.45 * k), maxf(1.5, r * 0.09 * k))

		# 崩出去的火星：位置走确定性哈希，不吃帧率
		for i in 7:
			var ha: float = _h31(float(i) * 3.7 + 1.0) * TAU
			var hs: float = 0.35 + 0.65 * _h31(float(i) * 9.1 + 4.0)
			var hp: Vector2 = m + Vector2(cos(ha), sin(ha)) * (r * (0.55 + 2.1 * grow) * hs)
			var hr: float = maxf(0.8, r * 0.038 * (0.5 + hs))
			ci.draw_circle(hp, hr, Color(1.0, 0.94, 0.78, 0.90 * k))

		# 两团淡烟，慢慢飘
		for i in 2:
			var side: float = -1.0 + 2.0 * float(i)
			var sp: Vector2 = m + perp * (side * r * 0.55 * grow) - dir * (r * 0.30 * grow)
			ci.draw_circle(sp, r * (0.42 + 0.85 * grow), Color(0.78, 0.88, 0.86, 0.085 * k))

		# 核心光斑：两层叠出过曝感。
		#   ⚠ 半径别超过 0.7r —— 以前给到 1.3r + alpha 0.38，在深色场上就是个
		#     糊住半个球的白圆盘，把枪管和火焰全吃了
		ci.draw_circle(m, r * (0.12 + 0.11 * k), Color(1.0, 1.0, 0.98, 0.92 * k))

	# ═══════ ④ 枪口余烟：一轮打完之后管子还冒两口烟 ═══════
	var fi: float = maxf(fire_interval, 0.001)
	var since: float = (fi - clampf(cool_t, 0.0, fi))
	if burst_left <= 0 and since < 1.5 and muzzle <= 0.0:
		var sk: float = clampf(since / 1.5, 0.0, 1.0)
		for s in [-1.0, 1.0]:
			for i in 2:
				var ph: float = _h31(float(i) * 5.3 + s * 2.1)
				var t: float = fmod(since * 0.9 + ph, 1.0)
				var mp: Vector2 = pos + perp * (r * 0.255 * s) + dir * (r * 1.42)
				mp += Vector2(0.0, -1.0) * (r * 0.55 * t) + perp * (sin(t * 5.0 + ph * 6.0) * r * 0.10)
				var wsm: float = r * (0.34 + 0.70 * t)
				_draw_soft(ci, MUZZLE_SOFT, mp, wsm,
					Color(0.86, 0.92, 0.90, 0.16 * (1.0 - t) * (1.0 - sk)))

	# ═══════ ⑤ 外圈：冷却进度 / 连喷脉冲 ═══════
	var ring_r: float = r + 16.0
	ci.draw_arc(pos, ring_r, 0.0, TAU, 72, Color(0.02, 0.08, 0.08, 0.30), 6.0)
	if burst_left > 0:
		var pulse: float = 0.5 + 0.5 * sin(muzzle * 42.0)
		ci.draw_arc(pos, ring_r, 0.0, TAU, 56, Color(0.55, 1.0, 0.92, 0.26 + 0.35 * pulse), 7.0)
		ci.draw_arc(pos, ring_r + 4.0, 0.0, TAU, 56, Color(0.55, 1.0, 0.92, 0.10 + 0.18 * pulse), 2.0)
	else:
		var tot: float = maxf(fire_interval, 0.001)
		var t2: float = clampf(1.0 - cool_t / tot, 0.0, 1.0)
		ci.draw_arc(pos, ring_r, -PI * 0.5, -PI * 0.5 + TAU * t2, 72,
			Color(0.24, 0.86, 0.74, 0.78), 4.0)
		# 进度头部的小亮点：一眼看出读到哪了
		var ha2: float = -PI * 0.5 + TAU * t2
		var head: Vector2 = pos + Vector2(cos(ha2), sin(ha2)) * ring_r
		ci.draw_circle(head, 8.0, Color(0.55, 1.0, 0.92, 0.18))
		ci.draw_circle(head, 4.0, Color(0.92, 1.0, 0.98, 0.90))

	# ═══════ ⑥ 球下方的小点：下一轮会连喷几次 ═══════
	var nb: int = burst_at(volley_count + 1) if burst_left <= 0 else burst_at(volley_count)
	var dot_r := 4.2
	var gap := 15.0
	var total_w: float = gap * float(nb - 1)
	var dy: float = r + 64.0
	for i in nb:
		var dx: float = -total_w * 0.5 + gap * float(i)
		var dp: Vector2 = pos + Vector2(dx, dy)
		ci.draw_circle(dp, dot_r + 1.4, Color(COPPER_DARK, 0.75))
		ci.draw_circle(dp, dot_r, Color(0.24, 0.86, 0.74, 0.90))
		ci.draw_circle(dp, dot_r * 0.42, Color(1, 1, 1, 0.75))

	# ═══════ ⑦ 弹丸：气波化 ═══════
	#   用户 2026-12-13：「喷出的子弹判定保持不变，气波化处理看上去更像喷出来的一样，
	#   看不清有多少子弹，模糊一点」
	#   ⚠ 只改画法：pellets 的数据结构、_pellet_hit 的判定、pellet_radius 的碰撞口径
	#     一个字都不动，看到的一团气底下还是原来那几颗
	if not pellets.is_empty():
		var rng_len: float = radius * maxf(0.2, pellet_range_mult)

		# ① 整片扇形底雾：让这一梭子连成「一口气」而不是几颗散珠子
		var near_d: float = 1.0e9
		var far_d: float = 0.0
		var mid_a: float = 0.0
		var cnt: int = 0
		for p2 in pellets:
			var vv: Vector2 = p2["pos"] - pos
			var dd: float = vv.length()
			near_d = minf(near_d, dd)
			far_d = maxf(far_d, dd)
			mid_a += vv.angle()
			cnt += 1
		if cnt > 0:
			mid_a /= float(cnt)
			var half: float = deg_to_rad(clampf(spread_deg, 4.0, 150.0)) * 0.62
			#   二次改版：多边形那两条直边一眼就是「贴纸」，改成沿扇面撒一串极淡的软圆，
			#   中间密两边稀 —— 只为了把一梭子糊成一片气，不产生任何可见边界
			#   近端别糊到枪口上：气雾一盖，枪焰就从暖橙变成一团灰白，白瞎了那几层火
			var d_near: float = maxf(minf(near_d * 0.82, far_d * 0.60), r * 0.95)
			var d_far: float = far_d * 1.04
			for i in 15:
				var u: float = float(i) / 14.0
				var aa: float = mid_a - half + 2.0 * half * u
				var dv2 := Vector2(cos(aa), sin(aa))
				var wgt: float = maxf(1.0 - absf(u - 0.5) * 1.1, 0.0)
				for j in 3:
					var t3: float = float(j) / 2.0
					var dd2: float = lerpf(d_near, d_far, t3)
					ci.draw_circle(pos + dv2 * dd2, pellet_radius * (4.4 + 2.4 * t3),
						Color(0.58, 1.0, 0.92, 0.005 + 0.011 * wgt))

		# 先定「这一梭哪几颗带弹轨」：哈希过线的全要，不够 4 道就拿哈希最大的补满
		#   用户 2026-12-13：「随机弹轨有时候会比较少，至少每次随机4道以上来保证观感」
		var cand: Array = []
		for p3 in pellets.size():
			cand.append(_h31(float(p3) * 7.31 + float(volley_count) * 3.70 + 1.0))
		var pick: Dictionary = {}
		for p3 in pellets.size():
			if cand[p3] < 0.52:
				pick[p3] = cand[p3]
		while pick.size() < 4 and pick.size() < pellets.size():
			var best_i: int = -1
			var best_h: float = -1.0
			for p3 in pellets.size():
				if pick.has(p3):
					continue
				if float(cand[p3]) > best_h:
					best_h = float(cand[p3])
					best_i = p3
			if best_i < 0:
				break
			pick[best_i] = best_h

		# 排位：按序号定第几道，后面按「均分扇面」给角度 —— 不跟弹丸自己的角度走，
		#   弹丸偶尔两发挨得近，跟着走就会两道糊在一起（用户 2026-12-13「有时候都挤到一起」）
		var rank_of: Dictionary = {}
		var order_k: Array = pick.keys()
		order_k.sort()
		for rr in order_k.size():
			rank_of[order_k[rr]] = rr
		var n_pick: int = pick.size()

		# 角度分布：不等间距。每道抽一个权重做累积中点 → 有疏有密但顺序严格不变，
		#   既不像均分那么像尺子量出来的，也天然不会交叉（用户 2026-12-13「有点太规整了」）
		var slot_arr: Array = []
		var wts: Array = []
		var wsum: float = 0.0
		for rr in n_pick:
			var wv: float = 0.42 + 1.05 * _h31(float(rr) * 9.13 + float(volley_count) * 21.7 + 4.0)
			wts.append(wv)
			wsum += wv
		var acc_w: float = 0.0
		var prev_w: float = 0.0
		for rr in n_pick:
			acc_w += float(wts[rr])
			slot_arr.append((prev_w + acc_w) * 0.5 / maxf(wsum, 0.001))
			prev_w = acc_w

		var pi2: int = 0
		for p2 in pellets:
			var fade: float = 1.0 - clampf(p2["trav"] / maxf(rng_len, 1.0), 0.0, 1.0)
			var a: float = 0.35 + 0.65 * fade
			var hd: Vector2 = p2["pos"]
			var dv: Vector2 = p2["dir"]
			var idx: int = pi2
			pi2 += 1

			# ② 每一颗 = 9 层同心柔光，没有硬边、没有亮核：几颗叠在一起就成一团气，
			#    数不清到底喷了几发（这正是用户要的）
			#    ⚠ 层数少 / 单层 alpha 高 → 能看到同心圆环边界（像靶纸），必须多而淡
			for k in 9:
				var uu: float = float(k) / 8.0
				var rr: float = pellet_radius * (5.4 - 4.3 * uu)
				ci.draw_circle(hd, rr, Color(0.60, 1.0, 0.93, (0.009 + 0.030 * uu * uu) * a))
			# 最里面留一点点亮，纯粹为了「知道这儿有东西飞过去」，不是轮廓
			ci.draw_circle(hd, pellet_radius * 0.90, Color(0.86, 1.0, 0.97, 0.075 * a))

			# ③ 尾迹：三团往后越淡，接成一条雾带，不是一根线
			for k in 3:
				var tt: float = float(k) / 2.0
				var tp: Vector2 = hd - dv * (pellet_radius * (1.1 + 3.4 * tt))
				ci.draw_circle(tp, pellet_radius * (3.4 - 1.5 * tt),
					Color(0.64, 1.0, 0.95, 0.026 * a * (1.0 - 0.65 * tt)))

			# ④ 力量感：从枪口射出去的几道热白弹轨
			#   用户 2026-12-13：「随机弹轨…要保证是从枪口里喷出来的，有时候移动过程中会偏离」
			#   ⚠ 尾巴必须钉死在【枪口】、整道轨迹吃「枪口 → 弹丸」这条线。
			#     以前把尾巴挂在弹丸后面再横向错开，弹丸一飞岔，轨迹就飘得没根了
			var sh1: float = float(pick[idx]) if pick.has(idx) else 1.0
			if pick.has(idx):
				# 枪口点：两根管按奇偶分工，两道不会叠在同一根管上
				# 枪口点：所有道共用【一个】点 —— 从两个管口分别起，靠内侧的两道必然交叉，
				#   喷出来的东西不可能左右互相穿过（用户 2026-12-13「也不要交叉」）
				var mz: Vector2 = pos + dir * (r * 1.30)
				var dlen: float = maxf(hd.distance_to(mz), pellet_radius * 2.0)
				# 角度按排位均分扇面，再加一点哈希抖动：道与道之间恒定有间距，不会挤成一坨
				var rk: int = int(rank_of[idx]) if rank_of.has(idx) else 0
				var half_sp: float = deg_to_rad(clampf(spread_deg, 4.0, 150.0)) * 0.46
				var uk: float = float(slot_arr[rk]) if rk < slot_arr.size() else 0.5
				var sang: float = dir.angle() + lerpf(-half_sp, half_sp, uk)
				var dn := Vector2(cos(sang), sin(sang))
				var nperp := Vector2(-dn.y, dn.x)
				var tw: float = pellet_radius * (0.62 + 0.55 * sh1)
				# 长度也各不一样：有的一口气冲得远，有的半路就收，才不会像五根等长棍子
				var hlen: float = dlen * (0.84 + 0.34 * _h31(float(idx) * 3.17 + float(volley_count) * 5.51))
				var tpt: Vector2 = mz + dn * (hlen + pellet_radius * 1.10)
				var bpt: Vector2 = mz + dn * (r * 0.06)
				# 三层锥形：外晕 → 亮芯 → 死白细尖，尾巴收成线才有破空的锐感
				for li in 3:
					var lt2: float = float(li) / 2.0
					var hw2: float = tw * lerpf(1.85, 0.40, lt2)
					var col3: Color = Color(1.0, 0.70, 0.34).lerp(Color(1.0, 1.0, 0.90), lt2)
					var aa2: float = lerpf(0.07, 0.80, lt2 * lt2) * a
					ci.draw_colored_polygon(PackedVector2Array([
						bpt + nperp * (hw2 * 0.22), tpt + nperp * hw2,
						tpt - nperp * hw2, bpt - nperp * (hw2 * 0.22),
					]), Color(col3, aa2))
				ci.draw_circle(tpt, pellet_radius * 0.52, Color(1.0, 0.94, 0.78, 0.80 * a))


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
