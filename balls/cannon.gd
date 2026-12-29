extends "res://ball_base.gd"

#  ═══════════════════════════════════════════════════════════════
#  激光球
#  · 循环：边跑边蓄力 → 蓄满的瞬间定住 → 朝锁定目标射激光柱 3 秒 → 继续边跑边蓄力
#  · 蓄力一次比一次短：首发的时长每次减去「每次缩短」，减到「最短」就钉住
#  · 蓄力（移动中）时始终盯着「场上除自己外血量最低的那个」，炮口一路跟着转
#  · 定住开火期间球体表面盖一层光白，免疫一切伤害，位置钉死不被人推走
#  · 激光柱宽 x 可调，每 0.3 秒结算一次伤害；不打乱别人走位，只在范围内就掉血
#  · 发射方向在定住那一刻精确锁死，中途不再改
#  · 打完重新起步时方向自动朝「远离最近那个球」，速度仍是配置的移动速度
#  数值全部在游戏里的参数界面调，不用改代码
#  ═══════════════════════════════════════════════════════════════

const PH_CHARGE := 0    # 边跑边蓄力，炮口追着血量最低的那个
const PH_FIRE := 1      # 蓄满了：定住、无敌、激光柱打出去

# ── 激光柱贴图（用户 2026-10-31 给的美术资源，替换掉原来手画的多边形光柱）
#   pixelfx · arcane/arcane-beam：36 帧、30fps、循环，整张图 1056×900，
#   单帧 264×100、一行 4 张（9 行）。
#   ⚠ 源图里光束是「左尾 + 右端大爆点」的形态，所以不能整张等比拉伸 ——
#     整根拉长会把右端那个爆点拉成一条糊。拆成三段：
#       尾段（x 26→60）   固定大小（只乘竖直缩放），不跟着拉长
#       身体段（x 60→186）横向随便拉长
#       头段（x 186→242） 固定大小，最亮那一列对准场地边线
#   ⚠ 尾段为什么要固定：源图最左边有一小段「引导线」，alpha 只有 10~90，几乎看不见。
#     以前整根一直在拉伸，这段引导线也跟着被拉长（长光柱能拉到几十像素），
#     表现就是「光柱离炮口忽远忽近」——用户 2026-10-31 14:25 截图说的就是这个。
#     尾段不拉伸之后，炮口到光柱实体之间永远是同一个距离（≈7×竖直缩放）。
const BEAM_SHEET := "res://特效/sheets/arcane/001_arcane-beam.png"
const BEAM_COLS := 4
const BEAM_FRAMES := 36
const BEAM_FW := 264.0
const BEAM_FH := 100.0
const BEAM_ANIM_FPS := 30.0
# 源图里的光束起点（尾部）与核心中线。
# ⚠ json 里的 pivot 写的是 (26,84)，但逐像素量下来最亮的一行是 y≈59.5，
#   84 落在光晕下缘，拿它当锚点整条光柱会往上偏 25 像素。所以不用 pivot。
const BEAM_ANCHOR := Vector2(26.0, 59.5)
# 尾段真正的起始列：源图 x 26~31 那几列 alpha 只有 30~90，肉眼基本看不见。
# 从 28 开始画，等于把这截「看不见的引导线」掐掉，光柱实体会更贴近炮口
# （用户 2026-10-31 14:25：「激光离炮口有一点点远，略微靠近一点，但也不要接上」）。
# ⚠ 别直接改成 32（全亮那一列）—— 那样会贴着炮口，没有留白。
const BEAM_TAIL_X0 := 28.0
const BEAM_TAIL_X1 := 60.0      # 尾段到此为止，从这里开始才允许横向拉长
const BEAM_BODY_X1 := 186.0     # 身体段到此为止，右边是全图的爆点
const BEAM_BURST_X := 210.0     # 爆点最亮那一列（逐像素扫出来 x=208~216 一带）
const BEAM_HEAD_X1 := 242.0     # 整个特效的右端
# 竖直缩放 = 激光宽度 × 这个数。
#   源图亮芯只有 17 像素高、隔着外面一大圈淡光晕，所以「看起来多粗」得按亮芯算：
#     0.032 → 亮芯 0.53 倍宽（用户反馈「这么细的激光」，作废）
#     0.045 → 亮芯 0.77 倍宽、中段光带 ≈ 1.4 倍宽 —— 跟伤害判定范围（宽 x）对得上
#   ⚠ 再往上加，那圈几乎透明的光晕会先糊满半个场地，别硬拉。
const BEAM_V_SCALE := 0.045
# 宽度调到 400（几乎是半个场地）时竖直缩放会到 18 倍，光晕能把场地糊成紫的。
# 封在 12 倍；伤害范围照旧跟着 laser_width 走，只是画面不再无限涨。
const BEAM_V_SCALE_MAX := 12.0
# 炮口在球心往外多远：draw_extra 里那根炮管画到 radius × 1.72，
# 光柱就从那儿冒出来，不从球心冒。
const BEAM_MUZZLE_K := 1.72


static var _beam_tex: Texture2D = null

# ── 可调参数
var laser_width := 100.0       # 激光柱宽度 x（px）
var laser_damage := 2.0       # 激光每结算一次的伤害
var charge_time := 7.0        # 第一次蓄力要多久（边跑边蓄）
var charge_step := 0.4        # 之后每蓄一次再缩短多少秒
var charge_min := 4.0         # 缩短到多少秒就不再往下掉
var fire_time := 3.0          # 激光持续多久
var tick_interval := 0.4      # 每隔多久结算一次伤害
var track_deg := 15.0         # 开火时最多偏多少度去咬目标
var track_speed := 30.0       # 偏转得多快（度/秒）

# ── 运行时状态
var phase := PH_CHARGE
var phase_t := 0.0
var aim_dir := Vector2.RIGHT  # 炮口朝向（蓄力时追目标，开火时在扇区里追）
var target = null             # 当前锁定的球
var fire_dir := Vector2.RIGHT # 开火那一刻的基准方向，跟踪不许偏出它 ±track_deg
var fire_target = null        # 开火时咬死的那个，跟踪就追它
var tick_t := 0.0             # 距离下一次激光结算还有多久
var charge_count := 0         # 本局已经蓄满过几次，越打越快
var volley_ticks := 0         # 本次开火结算了几次（同时就是命中率的分母）
var volley_hits := 0          # 本次开火打中几跳（同时就是命中率的分子）


func _init() -> void:
	display_name = "激光球"
	color = Color("#e0a83c")
	radius = 68.0
	hp = 90.0
	max_hp = 90.0
	mass = 60.0
	travel_speed = 470.0
	contact_damage = 0.0


func on_spawn() -> void:
	phase = PH_CHARGE
	phase_t = 0.0
	tick_t = 0.0
	target = null
	fire_target = null
	charge_count = 0


# 第 n 次蓄力实际要多久：基础时长一路减去 n×步长，减到下限就钉住
func charge_duration() -> float:
	return maxf(charge_min, charge_time - charge_step * float(charge_count))


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "laser_width", "label": "激光 · 宽度 x", "type": "num", "min": 10.0, "max": 400.0, "step": 2.0},
		{"key": "laser_damage", "label": "激光 · 每次伤害", "type": "num", "min": 0.0, "max": 200.0, "step": 0.1},
		{"key": "tick_interval", "label": "激光 · 伤害间隔（秒）", "type": "num", "min": 0.05, "max": 5.0, "step": 0.01},
		{"key": "track_deg", "label": "激光 · 跟踪角度上限（度）", "type": "num", "min": 0.0, "max": 180.0, "step": 1.0},
		{"key": "track_speed", "label": "激光 · 跟踪转速（度/秒）", "type": "num", "min": 0.0, "max": 360.0, "step": 5.0},
		{"key": "charge_time", "label": "蓄力时长 · 首次（秒）", "type": "num", "min": 0.0, "max": 30.0, "step": 0.1},
		{"key": "charge_step", "label": "蓄力时长 · 每次缩短（秒）", "type": "num", "min": 0.0, "max": 10.0, "step": 0.05},
		{"key": "charge_min", "label": "蓄力时长 · 最短（秒）", "type": "num", "min": 0.05, "max": 30.0, "step": 0.1},
		{"key": "fire_time", "label": "激光 · 持续时长（秒）", "type": "num", "min": 0.1, "max": 30.0, "step": 0.1},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

# 被压制时收招：正在开火的激光当场断掉（_end_fire 会把 phase 退回蓄力、清锁定目标），
# 蓄力进度归零 —— 压完不用接着攒那半截
func interrupt_skill() -> void:
	if phase != PH_CHARGE:
		_end_fire()
	phase_t = 0.0


func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		return

	# 被压制：蓄力停住。开火态已经被 interrupt_skill 退回蓄力了，
	# 这里只负责「压制期间不再起一发新的」
	if skill_blocked():
		return
	if captured_by != null:
		# 被卷：已经开火的激光照常打完；蓄力/待机不再起新的一发
		if phase == PH_FIRE:
			phase_t += dt
			_track_beam(dt)
			_fire_ticks(dt)
			if phase_t >= fire_time:
				_end_fire()
		return

	# 蓄力这一段会被冰霜拖慢（rate_mult<1 = 蓄得更久）；
	# 开火时长不动，不然一被冻激光就赖着不收
	phase_t += dt * (rate_mult() if phase == PH_CHARGE else 1.0)

	match phase:
		PH_CHARGE:
			# 这一段是「边跑边蓄力」：照常弹射，炮口一路咬着最低血的那个转
			_track_target()
			if target != null:
				var d: Vector2 = target.pos - pos
				if d.length() > 0.001:
					aim_dir = _turn_toward(aim_dir, d.normalized(), dt * 9.0)
			elif vel.length() > 0.01:
				aim_dir = _turn_toward(aim_dir, vel.normalized(), dt * 5.0)
			if phase_t >= charge_duration():
				_begin_fire()

		PH_FIRE:
			_track_beam(dt)
			_fire_ticks(dt)
			if phase_t >= fire_time:
				_end_fire()


# 只有「蓄满了正在开火」这一段才定住不动
# （main 据此把速度归零、也不让别的球推动它）
func stays_still() -> bool:
	return phase == PH_FIRE or super.stays_still()


# 发射期间表面盖着光白，免疫一切伤害
func immune_now() -> bool:
	if phase == PH_FIRE:
		return true
	return super.immune_now()


# 找场上除自己外血量最低的（只看活着的，队友跳过——打了也不掉血）
func _track_target() -> void:
	if world == null:
		return
	var best = null
	var best_hp := INF
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		if b.hp < best_hp:
			best_hp = b.hp
			best = b
	target = best


func _begin_fire() -> void:
	# 最后一刻的方向：精确指向当时锁定的目标
	if target != null and not target.is_gone():
		var d: Vector2 = target.pos - pos
		if d.length() > 0.001:
			aim_dir = d.normalized()
	# 记下这一发的基准方向和被咬住的目标：开火期间只许在这条线 ±track_deg 里追
	fire_dir = aim_dir
	log_skill_dir(fire_dir.angle(), "激光")
	fire_target = target if (target != null and not target.is_gone()) else null
	phase = PH_FIRE
	phase_t = 0.0
	tick_t = 0.0
	charge_count += 1        # 这一发打出去，下一次蓄力就更短一点
	volley_ticks = 0
	volley_hits = 0
	if world != null and world.trace:
		print("[cannon] 开火 第%d发 锁=%s 方向=%.1f° 最粗=%.0f 伤=%.0f/%.2fs 下一发蓄力=%.2fs" %
			[charge_count, str(target.display_name) if target != null else "(无)",
			 rad_to_deg(aim_dir.angle()), laser_width, laser_damage, tick_interval,
			 charge_duration()])


# 开火期间光柱会朝目标偏一点，但相对「开火那一刻的方向」最多偏 track_deg 度。
# 偏转速度也有上限，所以看起来是咬着追，不是瞬移打脸
func _track_beam(dt: float) -> void:
	if fire_target == null or fire_target.is_gone():
		return
	var want: Vector2 = fire_target.pos - pos
	if want.length() < 0.001:
		return

	# 先按最大转速朝目标转一点
	var turned := _turn_toward(aim_dir, want.normalized(), deg_to_rad(maxf(track_speed, 0.0)) * dt)
	# 再把它夹回基准方向两侧 ±track_deg 的扇区里，超了就只能贴着边扫
	var lim: float = deg_to_rad(clampf(track_deg, 0.0, 180.0))
	var base: float = fire_dir.angle()
	var diff: float = fposmod(turned.angle() - base + PI, TAU) - PI
	diff = clampf(diff, -lim, lim)
	aim_dir = Vector2(cos(base + diff), sin(base + diff))


func _fire_ticks(dt: float) -> void:
	var step: float = maxf(tick_interval, 0.05)
	# ⚠ 激光的【伤害节拍】要受冰霜影响：跳间隔跟着 rate_mult 一起变长，
	#   同样长的开火窗口里跳数就变少 —— 这才是「被冻住之后输出真的下降」。
	#   ⚠ 开火【时长】不减速（见 update 里那句注释：不然一被冻激光就赖着不收，
	#     反而是加强）。这两个口径必须分开，别把整段开火一起乘 rt。
	tick_t += dt * rate_mult()
	# 用 while 追帧，掉帧也不会少结算
	while tick_t >= step and phase == PH_FIRE:
		tick_t -= step
		_beam_damage()


# 激光范围内的一次结算。只改血量，不给任何冲量，所以不影响别人走位
#
# 命中率口径（用户拍板）：分母 = 这一发激光「理论上能造成多少次伤害（单个）」，
# 分子 = 实际打中的次数。激光每结算一跳就是一次机会，一个目标全程站在光柱里
# 挨几下，分母就是几；这一跳不管打中几个目标，都只算 1 次命中。
func _beam_damage() -> void:
	if world == null or laser_damage <= 0.0:
		return
	volley_ticks += 1
	note_skill_cast()
	# 光柱最远能打到哪（被法战球的屏障挡住时就到屏障为止）
	var cut: float = pos.distance_to(_beam_limit())
	var landed := false
	for b in foe_pool():
		if b == self or b.is_gone():
			continue
		if _in_beam(b, cut):
			if world.damage(b, laser_damage, self):
				landed = true
	if landed:
		volley_hits += 1
		note_skill_hit()


# cut = 光柱这一跳能走到的最远距离（球心沿 aim_dir 方向）。
# 屏障外面的目标不吃伤害 —— 需求原话「激光碰到屏障就像碰到墙一样」。
func _in_beam(b, cut: float = INF) -> bool:
	var ap: Vector2 = b.pos - pos
	var along: float = ap.dot(aim_dir)
	if along + b.hit_radius() < 0.0:
		return false      # 在炮口后面
	# 整个球都落在屏障外面：墙后面打不到
	if along - b.hit_radius() > cut:
		return false
	var perp: float = absf(ap.dot(Vector2(-aim_dir.y, aim_dir.x)))
	# 用「当前这一刻」的宽度判定，粗细变化到哪伤害范围就到哪
	return perp <= _cur_width() * 0.5 + b.hit_radius()


# ── 给法战球的格挡判定用：这条光柱算不算朝 at 打过来 ──────────
# 返回 Dictionary，null = 没在开火 / 没对着它：
#   at  = 光柱上离 at 最近的那个点 —— 只用来排「哪一发更近」，【不能】拿来定盾的朝向
#   aim = 炮口（也就是光柱的源头）—— 盾朝它举
# ⚠⚠ 2026-12-13 用户：「格挡盾要始终朝向激光，现在走着走着就背对或者侧对着」。
#   病根就在这：以前只返回 foot，那是【垂足】—— 球偏在光柱旁边时，foot 永远在垂直于
#   光柱的方向上，法战照着它举盾就等于横着挡光柱。朝向必须给炮口，距离判定才用垂足。
func beam_threat(at: Vector2):
	if phase != PH_FIRE:
		return null
	if laser_damage <= 0.0:
		return null
	var ap: Vector2 = at - pos
	var along: float = ap.dot(aim_dir)
	if along < 0.0:
		return null        # 在炮口后面
	var endp: Vector2 = _beam_end(0.0)
	if along > pos.distance_to(endp):
		return null        # 超出光柱长度
	var perp: float = absf(ap.dot(Vector2(-aim_dir.y, aim_dir.x)))
	# 比实际光柱再放宽一点：擦着柱子边就该举盾，别等打身上才反应
	if perp > _cur_width() * 0.5 + 60.0:
		return null
	var foot: Vector2 = pos + aim_dir * along
	return {"at": foot, "aim": pos}


# ── 法战球的屏障（名单内）：激光碰到屏障就像碰到墙，光柱当场被截断。
#   返回光柱实际能走到的最远点（没被挡就是场地边线）。
#   ⚠ 名单是硬的：别的球身上没有 barrier_hit 方法，barrier_block 会直接跳过它们，
#     所以这里不需要自己判「是不是法战球」
func _beam_limit() -> Vector2:
	var endp := _beam_end(0.0)
	if world == null:
		return endp
	var reach: float = pos.distance_to(endp)
	if reach < 1.0:
		return endp
	var hit = world.barrier_block(pos, pos + aim_dir * (reach + 8.0))
	if hit == null:
		return endp
	if pos.distance_to(hit) >= reach:
		return endp
	return hit



# 激光宽度随时间呼吸：起步细 → 迅速变粗 → 中段最粗 → 收尾变细
# 起止保留 16% 的底宽，不至于细成一根针
func width_scale() -> float:
	if fire_time <= 0.0:
		return 1.0
	var t: float = clampf(phase_t / fire_time, 0.0, 1.0)
	return 0.16 + 0.84 * pow(sin(PI * t), 0.55)


func _cur_width() -> float:
	return laser_width * width_scale()


func _end_fire() -> void:
	# 打完朝「远离最近那个球」的方向重新出发，速度还是配置值
	var dir := _away_dir()
	var a: float = _avoid_axis(dir.angle(), 22.0)

	if world != null and world.trace:
		var nearest = null
		var best := INF
		for b in world.balls:
			if b != self and not b.is_gone() and pos.distance_to(b.pos) < best:
				best = pos.distance_to(b.pos)
				nearest = b
		print("[cannon] 停火 结算%d次 命中%d次 自伤=%.1f | 最近=%s 距离=%.0f | 末向=%.1f° 基准=%.1f° | 出发方向=%.1f° 实际速度=%.0f" %
			[volley_ticks, volley_hits, dmg_taken,
			 str(nearest.display_name) if nearest != null else "(无)", best,
			 rad_to_deg(aim_dir.angle()), rad_to_deg(fire_dir.angle()),
			 rad_to_deg(a), travel_speed])

	# 停火后重新走起来，蓄力从头开始算
	phase = PH_CHARGE
	phase_t = 0.0
	tick_t = 0.0
	target = null
	fire_target = null

	aim_dir = Vector2(cos(a), sin(a))
	vel = aim_dir * travel_speed


# 从最近的那个球指向自己，就是「远离」的方向
func _away_dir() -> Vector2:
	var nearest = null
	var best := INF
	if world != null:
		for b in foe_pool():
			if b == self or b.is_gone():
				continue
			var d: float = pos.distance_to(b.pos)
			if d < best:
				best = d
				nearest = b
	if nearest == null:
		return Vector2.RIGHT
	var dir: Vector2 = pos - nearest.pos
	if dir.length() < 0.001:
		return Vector2.RIGHT
	return dir.normalized()


# 把角度从墙的法向/切向拉开，别一出发就正对着墙撞
func _avoid_axis(a: float, min_deg: float) -> float:
	var q := PI * 0.5
	var m := fposmod(a, q)
	var base := a - m
	var lim := deg_to_rad(min_deg)
	m = clampf(m, lim, q - lim)
	return base + m


func _turn_toward(from: Vector2, to: Vector2, max_step: float) -> Vector2:
	var diff: float = fposmod(to.angle() - from.angle() + PI, TAU) - PI
	var step: float = clampf(diff, -max_step, max_step)
	return Vector2(cos(from.angle() + step), sin(from.angle() + step))


# ═══════════════════════════════════════════════════════════════
#  绘制：激光/瞄准线画在球体下面，炮管和光白画在球体上面
# ═══════════════════════════════════════════════════════════════

func draw_under(ci, _font) -> void:
	if not alive or world == null:
		return
	if phase == PH_CHARGE:
		_draw_aim_line(ci)
	elif phase == PH_FIRE:
		_draw_beam(ci)


# 激光柱射到场地边界为止。
# reserve 是光束的横向半宽：端点两侧还有这么多宽度，按方向把边界预先让出来，
# 这样激光四角正好贴着墙，不会戳到场外
func _beam_end(reserve: float = 0.0) -> Vector2:
	var pad := Vector2(absf(aim_dir.y), absf(aim_dir.x)) * reserve
	var rect: Rect2 = world.ARENA.grow_individual(-pad.x, -pad.y, -pad.x, -pad.y)
	var t_max := 100000.0
	var d := aim_dir
	if absf(d.x) > 0.0001:
		var tx: float = ((rect.position.x if d.x < 0.0 else rect.end.x) - pos.x) / d.x
		t_max = minf(t_max, tx)
	if absf(d.y) > 0.0001:
		var ty: float = ((rect.position.y if d.y < 0.0 else rect.end.y) - pos.y) / d.y
		t_max = minf(t_max, ty)
	return pos + d * maxf(t_max, 0.0)


# 贴图只 load 一次，所有激光球共用
func _sheet() -> Texture2D:
	if _beam_tex == null:
		_beam_tex = load(BEAM_SHEET) as Texture2D
	return _beam_tex


# 当前播到第几帧：从开火那一刻从头播，一发激光大概走 2.5 轮循环
func _sheet_frame() -> int:
	var f: int = int(phase_t * BEAM_ANIM_FPS)
	f = f % BEAM_FRAMES
	if f < 0:
		f += BEAM_FRAMES
	return f


# 画完必须把画布变换还原回「世界坐标」那套，否则后面所有球、血条、飘字
# 都会跟着现在的旋转跑飞（main.gd 里专门写过这个坑）
func _restore_xform(ci) -> void:
	if world != null:
		ci.draw_set_transform(world.world_off, 0.0, Vector2(world.world_zoom, world.world_zoom))
	else:
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_beam(ci) -> void:
	var w := _cur_width()
	var tex: Texture2D = _sheet()
	# 爆点中心正好落在场地边线上：reserve 传 0，别像以前那样缩 w/2 进去
	# ⚠ 用 _beam_limit() 而不是 _beam_end(0)：法战球的屏障挡在前面时，
	#   光柱必须当场断在屏障上，不能画穿过去（需求原话「碰到屏障就像碰到墙」）
	var endp := _beam_limit()
	if tex == null:
		# 贴图没导入 / 加载失败时退回一根实心线，别一声不响什么都看不见
		ci.draw_line(pos, endp, Color(1.0, 1.0, 1.0, 0.9), maxf(3.0, w * 0.24))
		return

	# ⚠⚠ draw_set_transform 是【替换】画布变换，不是【相乘】。
	#   场景本身那套「场地缩放 world_zoom + 偏移 world_off」是 main.gd 用
	#   draw_set_transform(world_off, 0, Vector2(zoom, zoom)) 铺上的，
	#   这里要是不自己叠回去，光柱就会按 1:1 画到屏幕坐标上 ——
	#   表现就是「整根光柱飘到场地外面、和球对不上」（2026-10-31 用户截图抓到的就是这个）。
	var wz: float = 1.0
	var wo := Vector2.ZERO
	if world != null:
		wz = float(world.world_zoom)
		wo = world.world_off

	var ang := aim_dir.angle()
	var sy: float = clampf(w * BEAM_V_SCALE, 0.02, BEAM_V_SCALE_MAX)
	# 从炮口冒出来，不是从球心 —— 球心那一段反正被球体盖住了。
	# 贴着墙开火时炮口会捅到墙外，所以再夹一次：炮口最多走到一半
	var muzzle_d: float = minf(radius * BEAM_MUZZLE_K, pos.distance_to(endp) * 0.5)
	var muzzle: Vector2 = pos + aim_dir * muzzle_d

	var fi := _sheet_frame()
	var col: int = fi % BEAM_COLS
	var row: int = int(floor(float(fi) / float(BEAM_COLS)))
	var fx: float = float(col) * BEAM_FW
	var fy: float = float(row) * BEAM_FH

	# 爆点中心到身体段末端的距离（横向也是等比，所以它在世界里是固定长度）
	var burst_back: float = (BEAM_BURST_X - BEAM_BODY_X1) * sy
	var tail_len: float = (BEAM_TAIL_X1 - BEAM_TAIL_X0) * sy
	var body_src_w: float = BEAM_BODY_X1 - BEAM_TAIL_X1
	# 身体段要铺多长：炮口 → 爆点中心，减掉尾段和爆点往回的那一截
	var body_len: float = maxf(muzzle.distance_to(endp) - tail_len - burst_back, 0.0)
	var sx: float = body_len / maxf(body_src_w, 0.001)

	# ── 尾段：固定大小，不拉伸（炮口到实体之间的距离才是恒定的）
	ci.draw_set_transform(wo + muzzle * wz, ang, Vector2(sy, sy) * wz)
	ci.draw_texture_rect_region(tex,
		Rect2(0.0, -BEAM_ANCHOR.y, BEAM_TAIL_X1 - BEAM_TAIL_X0, BEAM_FH),
		Rect2(BEAM_TAIL_X0 + fx, fy, BEAM_TAIL_X1 - BEAM_TAIL_X0, BEAM_FH))

	# ── 身体段：横向按需拉长（竖着按 sy）
	if body_len > 0.5:
		ci.draw_set_transform(wo + (muzzle + aim_dir * tail_len) * wz, ang,
			Vector2(sx * wz, sy * wz))
		ci.draw_texture_rect_region(tex,
			Rect2(0.0, -BEAM_ANCHOR.y, body_src_w, BEAM_FH),
			Rect2(BEAM_TAIL_X1 + fx, fy, body_src_w, BEAM_FH))

	# ── 头段：爆点，横向也等比（不跟着拉长），最亮点对准场地边线
	var head_src_w: float = BEAM_HEAD_X1 - BEAM_BODY_X1
	var head_at: Vector2 = endp - aim_dir * burst_back
	ci.draw_set_transform(wo + head_at * wz, ang, Vector2(sy, sy) * wz)
	ci.draw_texture_rect_region(tex,
		Rect2(0.0, -BEAM_ANCHOR.y, head_src_w, BEAM_FH),
		Rect2(BEAM_BODY_X1 + fx, fy, head_src_w, BEAM_FH))

	_restore_xform(ci)


func _draw_aim_line(ci) -> void:
	var t: float = clampf(phase_t / maxf(charge_duration(), 0.001), 0.0, 1.0)
	var hw: float = laser_width * 0.5
	var endp := _beam_end(hw)
	var perp := Vector2(-aim_dir.y, aim_dir.x)
	# 只勾两条边线示意「将来这么宽」，中间不填色，免得糊成一条灰带
	var ec := Color(1.0, 0.96, 0.86, 0.10 + 0.22 * t)
	ci.draw_line(pos + perp * hw, endp + perp * hw, ec, 2.0)
	ci.draw_line(pos - perp * hw, endp - perp * hw, ec, 2.0)
	# 中轴线随蓄力变亮，读得出现在瞄谁
	ci.draw_line(pos, endp, Color(1.0, 0.96, 0.86, 0.14 + 0.34 * t), 2.0 + 2.0 * t)


func draw_extra(ci, _font) -> void:
	if not alive:
		return

	var dir := aim_dir
	var perp := Vector2(-dir.y, dir.x)
	var r := radius

	# ── 炮管
	var hw: float = r * 0.30
	var p0: Vector2 = pos + dir * (r * 0.45)
	var p1: Vector2 = pos + dir * (r * 1.72)
	ci.draw_colored_polygon(PackedVector2Array([
		p0 + perp * hw, p1 + perp * (hw * 0.82), p1 - perp * (hw * 0.82), p0 - perp * hw
	]), Color("#8a6a30"))
	# 管身上的一道高光，看着是金属圆管而不是一条线
	ci.draw_line(p0 + perp * (hw * 0.28), p1 + perp * (hw * 0.22), Color("#c9a04c"), 4.0)
	# 炮口环
	ci.draw_line(p1 + perp * (hw * 0.95), p1 - perp * (hw * 0.95), Color("#e0bd6a"), 9.0)

	if phase == PH_FIRE:
		# 表面覆盖光白，粗细跟着激光一起起伏
		var s := width_scale()
		ci.draw_circle(pos, r, Color(1.0, 1.0, 1.0, 0.74 + 0.18 * s))
		ci.draw_circle(pos, r * (0.52 + 0.20 * s), Color(1.0, 1.0, 1.0, 0.92))
		ci.draw_arc(pos, r + 6.0, 0.0, TAU, 48, Color(1.0, 1.0, 0.92, 0.30 + 0.35 * s), 6.0)

	elif phase == PH_CHARGE:
		var t: float = clampf(phase_t / maxf(charge_duration(), 0.001), 0.0, 1.0)
		# 进度环：底环 + 跑动的亮弧
		ci.draw_arc(pos, r + 18.0, 0.0, TAU, 64, Color(1.0, 1.0, 1.0, 0.10), 9.0)
		ci.draw_arc(pos, r + 18.0, -PI * 0.5, -PI * 0.5 + TAU * t, 64,
			Color(1.0, 0.80, 0.32, 0.95), 9.0)
		# 快满了就冒一点光
		if t > 0.75:
			ci.draw_circle(pos, r * 1.15, Color(1.0, 0.85, 0.45, (t - 0.75) * 0.5))


# 给侧边数据卡用的一句话状态
func phase_text() -> String:
	if phase == PH_FIRE:
		return "开火 %.1fs（第%d发）" % [maxf(0.0, fire_time - phase_t), charge_count]
	return "蓄力 %.1fs（第%d发）" % [maxf(0.0, charge_duration() - phase_t), charge_count + 1]


func codex_intro() -> String:
	return "一边跑一边蓄力，炮口始终咬着场上血最少的那个。蓄满就钉死在原地，把一道光柱整根轰出去。"


func codex_points() -> Array:
	return [
		"蓄力时照常移动，炮口自动锁定「除自己外血量最低」的球",
		"蓄满立刻定身开火，开火期间表面覆白光、全程无敌",
		"光柱开火后还能偏转去咬目标，但最多偏 30 度，跑出这个扇区就打不到了",
		"光柱每 0.3 秒结算一次伤害，只掉血、不改别人走位",
		"每轰一发，下一次蓄力就更短一点（有下限）",
		"射完自动朝远离最近敌人的方向重新起步",
	]
