extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  龙卷球
#  · 平时每隔几秒在自身周围呼一口气：
#      先吸气鼓成【高瘦椭圆】→ 呼气扁成【低矮椭圆】，
#      同时气流粒子从球边缘螺旋着荡到攻击边境，范围内的人掉血并被吹开
#  · 呼够 10 下进入强化：自身 90% 免伤、身体缩一半并开始旋转，
#      撑开一个大范围龙卷，把周围的人往里扯
#  · 被扯进来的人跟着转，【转速看质量】：越轻转得越快、挨打越勤；
#      越重转得越慢、挨打越稀
#  · 钢卷（质量无限大）：扯不动、转不起来，但在龙卷里照样掉血
#  · 强化持续几秒后收招，身体复原，重新数下一轮
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

enum Phase { NORMAL, VORTEX }

# ── 可调参数
# ① 呼气
var huff_interval := 1.5       # 隔多久呼一口气
var huff_range := 250.0        # 这口气能吹到多远
var huff_damage := 2.0         # 吹到掉多少血
var huff_push := 150.0         # 往外吹开多远
var huff_time := 0.55          # 一次呼气（吸气+呼气）的动画时长

# 气流的样子
var flow_count := 10.0         # 一口气甩出多少股气流
var flow_blobs := 8.0          # 每股由几个气团串成（团越多越连贯）
var flow_alpha := 1.0          # 气流浓淡（1 = 标准；往上更浓，0 = 不画）
var flow_tail := 0.26          # 每股铺开多长（占整个范围的比例）
var flow_spin := 3.0           # 从内环荡到外环这一路转几圈（越大转得越急，不改变时长）

# ② 强化龙卷
var charge_at := 8.0          # 呼够几口进强化
var vortex_time := 4.0         # 强化持续几秒
var vortex_radius := 380.0     # 龙卷的范围半径
var vortex_damage := 3.0       # 每转一圈【总共】掉多少血
var hits_per_turn := 8.0       # 这一圈里的伤害分几次打（1 = 一整圈才跳一次血）
var vortex_dr := 0.90          # 强化时的免伤（0.9 = 只吃一成）
var vortex_pull := 300.0       # 往里扯的速度
var vortex_spin := 1.4         # 基准转速（圈/秒），实际转速按质量缩放
var spin_mass := 40.0          # 转速的基准质量：质量等于它的球按基准转速转

# 龙卷的样子
var vortex_arms := 5.0         # 有几条旋臂
var vortex_alpha := 1.0        # 龙卷浓淡（0 = 不画）

# 形变：吸气横向压到 1/squash_tall（竖着鼓起来 = 高瘦），
#       呼气横向张开 squash_flat（竖着压下去 = 低矮）。两个都 >1，方向才对称
var squash_tall := 1.35
var squash_flat := 0.74

# ── 运行时状态
var phase: int = Phase.NORMAL
var phase_t := 0.0             # 当前阶段过了多久

# 强化时身体缩到原来的几倍。
#   ⚠⚠ 这一个数【同时】管子两件事：画多大（draw_extra）和好打多大（hit_radius）。
#   2026-12-11 用户报的 bug：以前只把画缩了，命中判定还按整个 radius 算，
#   精灵的箭明明从外面飞过去也能打到 —— 两处必须用同一个常量，绝不许各写各的
const VORTEX_BODY_SCALE := 0.5
var huff_t := 0.0              # 距下一次呼气
var huff_count := 0            # 呼了几口（够 charge_at 就进强化）
var blow := -1.0               # 一次呼气的动画进度 0..1，-1 = 没在呼
var blow_puff := false         # 这口气的气流已经喷出去了没
var huff_hit: Dictionary = {}  # 这一口气打过谁（每人最多一次）
var _huff_landed := false      # 这一口气有没有真的吹到过人
var _vortex_landed := false    # 这一次龙卷有没有真的绞到过人
var spin_ang := 0.0            # 自身旋转相位（强化时转起来）
var vis_t := 0.0               # 纯视觉计时：平时也让气旋缓慢自转（不参与任何判定）

var puffs: Array = []          # 呼气：每口 {o, seed, t}
var victims: Dictionary = {}   # 被卷住的人：球 → {ang, r, dmg_t}
var shoves: Array = []         # 吹开：{b, dir, left}

const BLOW_LIFE := 0.95        # 一口气从荡出到散尽（画面）
const PUFF_MAX := 6
const SHOVE_TIME := 0.18       # 把「吹开」摊到这段时间里，别一下瞬移
const MIN_SPIN := 0.35         # 最慢转速（圈/秒）；也是推不动那些球的挨打频率
const MAX_SPIN := 3.2          # 最快转速，再轻也就这么快
const CORE := 1.15             # 扯到离中心 半径×这个数 就到头了（再近就是撞在自己身上）

const SKY := Color("#cfe9ff")
const WIND := Color("#8fd0f5")
const CORE_C := Color("#eaf9ff")
const DEEP := Color("#3d7fa8")

# 单位圆 16 个采样点（每 22.5°）。龙卷强普一帧有两百来个多边形、
# 三千多个采样点，每个点现算 cos/sin 的话光三角函数就上万个。
# 用常量表 + 复用缓冲：没有三角函数，也没有每帧的数组分配。
# 十六边形边的中点比正圆内缩 1.9%，几百像素半径上也就几个像素，看不出来
#   static var 而不是 const：PackedVector2Array(...) 是构造调用，
#   不算常量表达式，const 会直接解析报错。static 仍然只初始化一次、所有实例共享
static var UC16 := PackedVector2Array([
	Vector2(1.00000, 0.00000), Vector2(0.92388, 0.38268),
	Vector2(0.70711, 0.70711), Vector2(0.38268, 0.92388),
	Vector2(0.00000, 1.00000), Vector2(-0.38268, 0.92388),
	Vector2(-0.70711, 0.70711), Vector2(-0.92388, 0.38268),
	Vector2(-1.00000, 0.00000), Vector2(-0.92388, -0.38268),
	Vector2(-0.70711, -0.70711), Vector2(-0.38268, -0.92388),
	Vector2(0.00000, -1.00000), Vector2(0.38268, -0.92388),
	Vector2(0.70711, -0.70711), Vector2(0.92388, -0.38268),
])

var _ebuf := PackedVector2Array()   # 椭圆复用缓冲
var _mbuf := PackedVector2Array()   # 雾层复用缓冲


func _init() -> void:
	display_name = "龙卷球"
	color = Color("#7fb8d8")
	radius = 58.0
	hp = 110.0
	max_hp = 110.0
	mass = 45.0
	travel_speed = 500.0
	contact_damage = 0.0


func on_spawn() -> void:
	phase = Phase.NORMAL
	phase_t = 0.0
	huff_t = 0.0
	huff_count = 0
	blow = -1.0
	blow_puff = false
	huff_hit.clear()
	spin_ang = 0.0
	puffs.clear()
	victims.clear()
	shoves.clear()


func on_battle_reset() -> void:
	on_spawn()


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "huff_interval", "label": "① 呼气 · 间隔（秒）", "type": "num", "min": 0.2, "max": 20.0, "step": 0.1},
		{"key": "huff_range", "label": "① 呼气 · 能够到多远", "type": "num", "min": 40.0, "max": 900.0, "step": 10.0},
		{"key": "huff_damage", "label": "① 呼气 · 伤害", "type": "num", "min": 0.0, "max": 200.0, "step": 0.1},
		{"key": "huff_push", "label": "① 呼气 · 往外吹开多远", "type": "num", "min": 0.0, "max": 800.0, "step": 10.0},
		{"key": "huff_time", "label": "① 呼气 · 一次动画多久（秒）", "type": "num", "min": 0.1, "max": 3.0, "step": 0.05},
		{"key": "flow_count", "label": "① 气流 · 甩出多少股", "type": "num", "min": 3.0, "max": 40.0, "step": 1.0},
		{"key": "flow_blobs", "label": "① 气流 · 每股几个气团", "type": "num", "min": 1.0, "max": 8.0, "step": 1.0},
		{"key": "flow_alpha", "label": "① 气流 · 浓淡（0=不画）", "type": "num", "min": 0.0, "max": 2.5, "step": 0.05},
		{"key": "flow_tail", "label": "① 气流 · 每股铺开多长（占范围比例）", "type": "num", "min": 0.02, "max": 0.8, "step": 0.02},
		{"key": "flow_spin", "label": "① 气流 · 从内到外转几圈", "type": "num", "min": 0.0, "max": 6.0, "step": 0.1},
		{"key": "charge_at", "label": "强化 · 呼够几口才进", "type": "num", "min": 1.0, "max": 40.0, "step": 1.0},
		{"key": "vortex_time", "label": "强化 · 持续几秒", "type": "num", "min": 0.5, "max": 30.0, "step": 0.5},
		{"key": "vortex_radius", "label": "强化 · 龙卷范围半径", "type": "num", "min": 40.0, "max": 1200.0, "step": 10.0},
		{"key": "vortex_damage", "label": "强化 · 每转一圈共掉多少血", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1},
		{"key": "hits_per_turn", "label": "强化 · 一圈的伤害分几次打", "type": "num", "min": 1.0, "max": 20.0, "step": 1.0},
		{"key": "vortex_dr", "label": "强化 · 免伤（0.9=减90%）", "type": "num", "min": 0.0, "max": 0.95, "step": 0.05},
		{"key": "vortex_pull", "label": "强化 · 往里扯的速度", "type": "num", "min": 0.0, "max": 1200.0, "step": 10.0},
		{"key": "vortex_spin", "label": "强化 · 基准转速（圈/秒）", "type": "num", "min": 0.1, "max": 8.0, "step": 0.1},
		{"key": "spin_mass", "label": "强化 · 转速的基准质量", "type": "num", "min": 1.0, "max": 300.0, "step": 1.0},
		{"key": "vortex_arms", "label": "强化 · 龙卷几条旋臂", "type": "num", "min": 1.0, "max": 12.0, "step": 1.0},
		{"key": "vortex_alpha", "label": "强化 · 龙卷浓淡（0=不画）", "type": "num", "min": 0.0, "max": 2.5, "step": 0.05},
		{"key": "squash_tall", "label": "形变 · 吸气竖着鼓多少倍", "type": "num", "min": 1.0, "max": 3.0, "step": 0.05},
		{"key": "squash_flat", "label": "形变 · 呼气横着扁多少倍", "type": "num", "min": 1.0, "max": 3.0, "step": 0.05},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		puffs.clear()
		victims.clear()
		shoves.clear()
		return

	_update_fx(dt)

	# 被压制：不呼气、不卷人（龙卷已经被 interrupt_skill 散了，
	# victims 不拦的话，被压制期间还在按 ang 改写全场的位置）
	if skill_blocked():
		return
	if captured_by != null:
		# 被卷：已经转起来的漩涡照常吸人；蓄势待吹的不再起风
		_update_shoves(dt)
		if world != null and phase == Phase.VORTEX:
			_update_vortex(dt)
		return

	_update_shoves(dt)

	if world == null:
		return

	# 强化期间只跑龙卷：不呼气、不数下一轮
	if phase == Phase.VORTEX:
		_update_vortex(dt)
		return

	huff_t += dt * rate_mult()
	if blow < 0.0 and huff_t >= maxf(huff_interval, 0.05):
		huff_t = maxf(0.0, huff_t - maxf(huff_interval, 0.05))
		_blow()
	if blow >= 0.0:
		_update_blow(dt)


# 吸一口气鼓起来，再呼出去
func _blow() -> void:
	blow = 0.0
	blow_puff = false
	huff_hit.clear()
	huff_count += 1
	if huff_count >= maxi(1, int(round(charge_at))):
		_enter_vortex()
		return          # 这一口没呼出去就直接进气旋了，不算一次哈气
	note_skill_cast()   # 呼一口气 = 一次技能发动
	_huff_landed = false


# 前 42% 吸气鼓成高瘦，后 58% 呼气扁成低矮。
# ⚠ 伤害【不是瞬发】——整个呼气段都在判定，跟着气流一起扫出去。
#   但每个人最多被打一次：挨过这口气的就不再吃第二次，
#   被吹出去又跑回来的那种，因为没被打过，照样能吃上这一下
func _update_blow(dt: float) -> void:
	blow += dt / maxf(huff_time, 0.05)
	if blow >= 0.42:
		if not blow_puff:
			blow_puff = true
			_huff_puff()
		_huff_sweep()
	if blow >= 1.0:
		blow = -1.0
		huff_hit.clear()


# 这口气的气流喷出去。
# ⚠ 只记 seed 和进度，【绝不记发出时的位置】——
#   存了位置的话，球一走开那团气流就孤零零留在原地飘着了
func _huff_puff() -> void:
	puffs.append({"seed": randf() * TAU, "t": 0.0})
	if puffs.size() > PUFF_MAX:
		puffs.remove_at(0)


# 呼气期间持续扫：这一口气还没打过的人，进到范围里就吃一下。
# 挨过的记进 huff_hit，之后再进范围也不重复吃——
# 但被吹出去、又在动画结束前跑回来的，因为它没挨过，照样能吃上这一下
func _huff_sweep() -> void:
	if world == null:
		return
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		if huff_hit.has(b):
			continue
		var dv: Vector2 = b.pos - pos
		var dist: float = dv.length()
		if dist > huff_range + b.hit_radius():
			continue
		huff_hit[b] = true
		# 一口气吹到几个人都只算一次命中
		if world.damage(b, huff_damage, self) and not _huff_landed:
			_huff_landed = true
			note_skill_hit()

		# 无限质量的（钢卷）和被定住的：吹不动，位置不动
		if huff_push > 0.0 and not b.infinite_mass and not b.stays_still() and not b.is_anchor():
			var pd: Vector2 = (dv / dist) if dist > 0.001 else Vector2.RIGHT.rotated(randf() * TAU)
			shoves.append({"b": b, "dir": pd, "left": huff_push})


# 把「吹开」摊到几帧里做，别一下瞬移，看着像卡帧
func _update_shoves(dt: float) -> void:
	if shoves.is_empty():
		return
	var keep: Array = []
	for s in shoves:
		var b = s["b"]
		if b == null or b.is_gone():
			continue
		var move: float = minf(float(s["left"]), (huff_push / SHOVE_TIME) * dt)
		var sd: Vector2 = s["dir"]
		b.pos = _clamp_in(b, b.pos + sd * move)
		s["left"] = float(s["left"]) - move
		if float(s["left"]) > 0.5:
			keep.append(s)
	shoves = keep


# ── 强化：龙卷

func _enter_vortex() -> void:
	phase = Phase.VORTEX
	phase_t = 0.0
	huff_count = 0
	blow = -1.0
	blow_puff = false
	huff_hit.clear()
	note_skill_cast()      # 进气旋（强普）= 一次技能发动
	_vortex_landed = false
	# 进强化的那一刻，把已经在范围内的人直接登记上，
	# 不用等它们被扯进来——站得近的当场就卷走
	if world != null:
		for b in world.balls:
			if b == self or b.is_gone() or is_ally(b):
				continue
			if pos.distance_to(b.pos) <= vortex_radius + b.hit_radius():
				_grab(b)


func _grab(b) -> void:
	if victims.has(b):
		return
	var dv: Vector2 = b.pos - pos
	var d: float = dv.length()
	victims[b] = {
		"ang": atan2(dv.y, dv.x) if d > 0.001 else randf() * TAU,
		"r": maxf(d, 1.0),
		"dmg_t": 0.0,
	}


func _update_vortex(dt: float) -> void:
	phase_t += dt * rate_mult()
	spin_ang += dt * TAU * 2.2     # 自身转起来

	if world == null:
		return

	# 龙卷撑开期间一直吸人：新踏进范围的当场登记
	for b in world.balls:
		if b == self or b.is_gone() or is_ally(b):
			continue
		if pos.distance_to(b.pos) <= vortex_radius + b.hit_radius():
			_grab(b)

	var keep: Dictionary = {}
	for b in victims:
		if b == null or b.is_gone():
			continue
		var v: Dictionary = victims[b]
		var dv: Vector2 = b.pos - pos
		var d: float = dv.length()
		# 跑出龙卷外了就放掉（别把远处的人硬拽回来）
		if d > vortex_radius + b.hit_radius():
			continue

		# 伤害频率跟着转速走：转得快就挨打得勤。
		# ⚠ 一圈的伤害是【分几次打】的，不是攒满一圈才跳一次——
		#   转得最快的球一秒转三圈多，攒满才结算的话血条半天不动一下，
		#   看着根本不像在被持续绞。总量不变，只是打碎成一小口一小口
		var w: float = _spin_of(b)
		var nth: float = maxf(hits_per_turn, 1.0)
		var step: float = 1.0 / nth
		var per: float = maxf(vortex_damage, 0.0) / nth
		v["dmg_t"] = float(v["dmg_t"]) + dt * w
		while float(v["dmg_t"]) >= step:
			v["dmg_t"] = float(v["dmg_t"]) - step
			# 一次龙卷绞到几个人都只算一次命中
			if world.damage(b, per, self) and not _vortex_landed:
				_vortex_landed = true
				note_skill_hit()

		# 位移和旋转：无限质量的（钢卷）和被定住的，扯不动也转不起来，
		# 上面的伤害照结——它们在龙卷里照样掉血
		if not b.infinite_mass and not b.stays_still() and not b.is_anchor():
			v["r"] = maxf(float(v["r"]) - vortex_pull * dt, radius * CORE)
			var want: float = float(v["r"])
			# 它自己往外挣（或被撞开）时，平滑地拉回该待的半径
			var rr: float = lerpf(d, want, clampf(dt * 5.0, 0.0, 1.0))
			v["ang"] = float(v["ang"]) + dt * TAU * w
			b.pos = _clamp_in(b, pos + Vector2(cos(float(v["ang"])), sin(float(v["ang"]))) * rr)

		keep[b] = v
	victims = keep

	if phase_t >= maxf(vortex_time, 0.05):
		_leave_vortex()


func _leave_vortex() -> void:
	phase = Phase.NORMAL
	phase_t = 0.0
	huff_t = 0.0
	huff_count = 0
	victims.clear()
	spin_ang = 0.0


# 被压制时收招：龙卷当场散（_leave_vortex 会清 victims、并把 90% 免伤一起撤掉），
# 正在吹的那一口气也收掉，分帧推动列表清空
func interrupt_skill() -> void:
	_leave_vortex()
	blow = -1.0
	blow_puff = false
	huff_hit.clear()
	shoves.clear()


# 被卷进去的人转多快（圈/秒）。越轻转得越快。
# ⚠ 钢卷那些无限质量的、还有被定住的：转不起来，
#   退到最低转速——它们照样掉血，只是不跟着转、位置也不动
func _spin_of(b) -> float:
	if b.infinite_mass or b.stays_still() or b.is_anchor():
		return MIN_SPIN
	var w: float = vortex_spin * (maxf(spin_mass, 1.0) / maxf(b.mass, 1.0))
	return clampf(w, MIN_SPIN, MAX_SPIN)


# 强化期间 90% 免伤
func damage_mult() -> float:
	if phase == Phase.VORTEX:
		return clampf(1.0 - clampf(vortex_dr, 0.0, 0.95), 0.05, 1.0)
	return 1.0


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

# 身体自己画（要做形变，圆球那个实心圆得让出来）
func has_custom_body() -> bool:
	return true


# 铺在球下面：呼气的气流、龙卷
func draw_under(ci, _font) -> void:
	if not alive:
		return

	# ── 强化：大范围龙卷
	if phase == Phase.VORTEX:
		_draw_vortex(ci)

	# ── 呼气：气流粒子从球边缘螺旋着荡出去
	for p in puffs:
		_draw_puff(ci, p)


# 一口气的气流：一股股从内环螺旋到外环。
# ⚠ 螺旋的要点是「往外飞」和「转圈」同时进行且都匀速——
#   只往外飞不转就是一簇放射线，只转不往外就是同心圆，都不像气流
# ⚠ 位置一律用【当前 pos】，不存发出时的位置：
#   球一直在走，存了位置那团气就孤零零留在原地飘着了
func _draw_puff(ci, p: Dictionary) -> void:
	var al: float = clampf(flow_alpha, 0.0, 2.5)
	if al <= 0.001:
		return
	var k: float = clampf(float(p["t"]) / BLOW_LIFE, 0.0, 1.0)
	if k >= 1.0:
		return
	var sd: float = float(p.get("seed", 0.0))
	# 猛地荡出去，边荡边淡（淡得比线性慢一点，不然还没到边就没了）
	var fade: float = pow(clampf(1.0 - k, 0.0, 1.0), 1.35)
	var inner: float = radius * 1.05
	var outer: float = huff_range
	var span: float = clampf(flow_tail, 0.02, 0.8)
	# ⚠ 每股气流 = 一条螺旋底衬 + 串在上面的一溜气团，两个缺一不可：
	#   只有气团的话，团与团之间有空隙，一眼数得出是一颗颗珠子；
	#   只有线的话又回到「几根线条」。底衬给形体，气团给蓬松感
	var n: int = int(clampf(flow_count, 3.0, 40.0))
	var nb: int = maxi(1, int(clampf(flow_blobs, 1.0, 8.0)))
	# 从内环荡到外环，这一路上转过几圈。
	# ⚠ 这个只影响「转得急不急」，不改动画时长：
	#   气流的进度仍是按 k（0→1）走完 BLOW_LIFE，加大这个就是让它在同样的
	#   时间里多转几圈——转得更快，但一点没拖长
	var sk: float = clampf(flow_spin, 0.0, 6.0)

	# 呼出去那一下：身边先崩开一圈气环，给这口气一个起点
	if k < 0.32:
		var ek: float = k / 0.32
		var er: float = lerpf(radius * 1.15, huff_range * 0.60, ek)
		var ea: float = 0.40 * (1.0 - ek) * al
		ci.draw_arc(pos, er, 0.0, TAU, 44, Color(CORE_C, ea), 5.0 * (1.0 - ek) + 1.0)
		ci.draw_arc(pos, er * 0.76, 0.0, TAU, 36, Color(SKY, ea * 0.75), 3.0)

	for i in n:
		var s1: float = _h(sd * 31.0 + float(i) * 1.37)
		var s2: float = _h(sd * 17.0 + float(i) * 2.71)
		var a0: float = sd + TAU * float(i) / float(n) + (s1 - 0.5) * 0.30
		# 每股自己的进度错开一点，免得整齐地一起到边
		var head: float = clampf(k * (0.80 + 0.40 * s2), 0.0, 1.0)
		if head <= 0.03:
			continue
		# ① 底衬：沿螺旋线一段段画粗线，把这一股连成一条。
		#    宽度从尾巴的细逐步鼓到头部，气团才不会散成一颗颗珠子
		var sseg := 8
		var spine := PackedVector2Array()
		spine.resize(sseg + 1)
		for j in sseg + 1:
			var u0: float = float(j) / float(sseg)
			var prog: float = clampf(head - (1.0 - u0) * span, 0.0, 1.0)
			var rr: float = lerpf(inner, outer, prog)
			var a: float = a0 + prog * TAU * sk       # 边往外边转
			spine[j] = pos + Vector2(cos(a), sin(a)) * rr
		for j in sseg:
			var uu: float = float(j) / float(sseg)
			var cw: float = radius * (0.10 + 0.26 * uu)
			var af0: float = (0.30 + 0.70 * uu) * fade * al
			ci.draw_line(spine[j], spine[j + 1], Color(WIND, 0.30 * af0), cw)
			ci.draw_line(spine[j], spine[j + 1], Color(SKY, 0.26 * af0), cw * 0.58)

		# ② 气团：串在底衬上，形状大小都抖开，边缘才是「化开」的
		for j in nb:
			# u：0 = 这股的尾巴，1 = 这股的头
			var u: float = float(j) / float(maxi(nb - 1, 1))
			var prog: float = clampf(head - (1.0 - u) * span, 0.0, 1.0)
			var rr: float = lerpf(inner, outer, prog)
			var a: float = a0 + prog * TAU * sk
			var c: Vector2 = pos + Vector2(cos(a), sin(a)) * rr
			# 长轴顺着气流走的方向（切线 = 半径方向转 90°），气才是被「扯」出来的
			var tang: float = a + PI * 0.5
			var af: float = (0.25 + 0.75 * u) * fade * al
			# 每团的大小也抖一下，排整齐了一眼就看出是算出来的
			var sz: float = radius * (0.24 + 0.28 * u) * (0.7 + 0.6 * s2)
			# 芯部只给头部几团，不然整条灰扑扑
			_blob(ci, c, sz, tang, af, u > 0.45)


# 大范围龙卷：几条旋臂绕着中心转，越靠中心越紧
func _draw_vortex(ci) -> void:
	var al: float = clampf(vortex_alpha, 0.0, 2.5)
	if al <= 0.001:
		return
	var R: float = vortex_radius
	var t: float = float(spin_ang)
	var arms: int = int(clampf(vortex_arms, 1.0, 12.0))
	var core_r: float = radius * 1.7

	# ① 先铺一层【锥形雾底】：一层层往中心叠，越靠中心越浓。
	#   ⚠ 没有这层底，旋臂就是几条孤零零的螺旋条带飘在空地上，
	#     每条带子的边缘都清清楚楚——风是有整体的，不是几条线。
	#   ⚠ 每层的边不能是正圆：draw_circle 的圆边太齐整，八层叠起来
	#     最外圈就是一道干净的圆弧，看着就是一张灰圆饼。用带抖动的多边形
	for i in 7:
		var u: float = float(i) / 7.0
		var rr: float = lerpf(R * 1.02, R * 0.16, u)
		_mist(ci, rr, Color(WIND if u < 0.45 else SKY, 0.052 * al), float(i) * 9.7)

	# ② 外缘风墙：一圈气团，角度、半径、大小全抖开，边上毛糙。
	#   ⚠ 别垫 draw_arc 的粗环当底：那个圆的边太齐整，一眼就看出是个圈
	for i in 34:
		var w1: float = _h(float(i) * 1.71)
		var w2: float = _h(float(i) * 2.93 + 5.0)
		var a: float = TAU * float(i) / 34.0 + t * 0.35 + (w2 - 0.5) * 0.16
		var rr: float = R * (0.88 + 0.20 * w1)
		_blob(ci, pos + Vector2(cos(a), sin(a)) * rr,
			R * 0.062 * (0.55 + 0.85 * w2), a + PI * 0.5, 0.55 * al, false)

	# ③ 旋臂：每条画成【一整块】飘带，不再一段段拼。
	#   ⚠ 分段画必然在段与段之间留下接缝和亮暗台阶——
	#     那正是「条带感很重、边缘看得清清楚楚」的根源。
	#     一整块多边形只有两道边（外缘、内缘），中间不会出现台阶
	#   三层叠：扫得越长越宽越淡（尾巴化开），越短越窄越亮（头部聚拢）
	for arm in arms:
		# ⚠ 每条旋臂的起点、宽度、长度都要抖开。
		#   五条一模一样的话，一眼就看出是算出来的扇叶，条带感又回来了
		var sv: float = _h(float(arm) * 13.7)
		var sv2: float = _h(float(arm) * 23.1 + 4.0)
		var base: float = t + TAU * float(arm) / float(arms) + (sv2 - 0.5) * 0.30
		var wm: float = 0.78 + 0.46 * sv
		var arcm: float = 0.84 + 0.34 * sv2
		# 外层给得宽，相邻旋臂的外层互相重叠，边就化在一起了；
		# 内层细而暗——最亮最窄的那层就是「清晰边缘」的来源，不能给得太狠
		_arm(ci, base, R, core_r, R * 0.175 * wm, 1.05 * arcm, Color(WIND, 0.15 * al))
		_arm(ci, base, R, core_r, R * 0.105 * wm, 0.62 * arcm, Color(SKY, 0.19 * al))
		_arm(ci, base, R, core_r, R * 0.042 * wm, 0.28 * arcm, Color(CORE_C, 0.18 * al))
		# 沿旋臂再挂几团气把轮廓打毛，不然就是一条光滑的塑料条
		for k in 5:
			var u: float = 0.10 + 0.21 * float(k)
			var s: float = _h(float(arm) * 7.3 + float(k) * 3.1)
			var rr: float = lerpf(R, core_r, u * u * 0.85 + u * 0.15)
			var a: float = base + u * TAU * 1.05 + (s - 0.5) * 0.26
			_blob(ci, pos + Vector2(cos(a), sin(a)) * rr,
				R * 0.070 * (1.0 - 0.30 * u) * (0.7 + 0.6 * s), a + PI * 0.5,
				0.50 * al, u < 0.35)

	# ④ 往里吸的碎风：一堆小点沿着各自的圆圈往中心收
	for i in 32:
		var s1: float = _h(float(i) * 3.11)
		var s2: float = _h(float(i) * 5.77 + 2.0)
		var ph: float = float(world.game_time) if world != null else 0.0
		var u: float = fmod(s1 + ph * 0.42, 1.0)          # 0=外 1=内
		var a: float = TAU * s2 + t * 1.4 + u * TAU * 1.9
		var rr: float = lerpf(R, core_r, u)
		var c: Vector2 = pos + Vector2(cos(a), sin(a)) * rr
		ci.draw_circle(c, 2.2 + 3.0 * (1.0 - u),
			Color(CORE_C, 0.26 * al * (1.0 - absf(u - 0.5) * 1.2)))

	# ⑤ 中心那口气：越靠里越亮。
	#   ⚠ 这里也别用 draw_circle——三层正圆叠起来就是一个清清楚楚的靶心，
	#     比什么都要出戏。用抖边的雾，中心才是「卷进去的漩涡」而不是靶子
	_mist(ci, radius * 2.4, Color(DEEP, 0.10 * al), 3.3)
	_mist(ci, radius * 1.4, Color(SKY, 0.13 * al), 8.1)


func draw_extra(ci, _font) -> void:
	if not alive:
		return

	var vs: float = VORTEX_BODY_SCALE if phase == Phase.VORTEX else 1.0   # 强化时身体缩一半
	var r: float = radius * vs
	var sx: float = _body_sx()                  # 吸气/呼气的高低形变
	var sy: float = 1.0 / maxf(sx, 0.05)
	# 强化时身体跟着真实转速旋（椭圆长轴也转）；平时长轴横着
	var rot: float = spin_ang if phase == Phase.VORTEX else 0.0
	# 气旋相位：强化时跟真实转速，平时慢慢自转（纯视觉）
	var spin: float = spin_ang if phase == Phase.VORTEX else vis_t * 0.75
	# 吸气进度 0（平静）→ 1（吸满）：气丝往里收、涡眼变亮
	var k_suck := 0.0
	if blow >= 0.0 and blow < 0.42:
		k_suck = blow / 0.42

	# ── ① 贴地暗影：让球站在地上，而不是浮在场地里 ──
	_ellipse_rot(ci, pos + Vector2(0.0, r * 0.96), r * sx * 0.86, r * sy * 0.24, 0.0,
		Color(0.04, 0.10, 0.17, 0.30))

	# ── ② 外面两圈毛边气雾 ──
	#   ⚠ 用 _mist（半径抖动的多边形）而不是正圆：几层正圆叠在一起，
	#     最外圈就是一道干净的圆弧，看着像一张灰饼。抖动是确定哈希，不会闪
	_mist(ci, r * (1.38 + 0.05 * k_suck), Color(WIND, 0.060), 7.3)
	_mist(ci, r * (1.12 + 0.04 * k_suck), Color(SKY, 0.055), 19.1)

	# ── ③ 球体：四层同心椭圆叠出体积（深边 → 主色 → 受光 → 亮核）──
	#   光从左上来：每层往左上偏一点，偏得越多越靠核
	_ellipse_rot(ci, pos, r * sx * 1.07, r * sy * 1.07, rot, Color(DEEP, 0.70))
	_ellipse_rot(ci, pos, r * sx, r * sy, rot, color)
	# 下半压暗：只有上半亮会像个肥皂泡，底下得有阴影才"实"
	_ellipse_rot(ci, pos + Vector2(0.0, r * 0.30 * sy), r * sx * 0.92, r * sy * 0.62, rot,
		Color(DEEP, 0.22))
	_ellipse_rot(ci, pos + Vector2(-r * 0.13 * sx, -r * 0.17 * sy),
		r * sx * 0.60, r * sy * 0.60, rot, Color(SKY, 0.24))
	_ellipse_rot(ci, pos + Vector2(-r * 0.21 * sx, -r * 0.27 * sy),
		r * sx * 0.30, r * sy * 0.30, rot, Color(CORE_C, 0.15))

	# ── ④ 气旋纹：六条细螺旋，从外缘卷向中心 ──
	#   ⚠ 一条一次 draw_polyline_colors 画完（不分段）：分段画会在接缝处留下亮暗台阶
	#   ⚠ 宽度交替 1.4 / 2.3，六条才有层次；全给一样的粗细就是一盘蚊香
	var seg := 14
	for i in 8:
		var a0: float = spin + TAU * float(i) / 8.0
		var pts := PackedVector2Array()
		var cols := PackedColorArray()
		pts.resize(seg + 1)
		cols.resize(seg + 1)
		for j in seg + 1:
			var u: float = float(j) / float(seg)
			var a: float = a0 + u * TAU * 0.85
			# 半径收得越来越快：看着是往中心卷，不是等距螺旋
			var rr: float = r * (0.95 - 0.78 * u * (0.35 + 0.65 * u))
			pts[j] = pos + Vector2(cos(a) * rr * sx, sin(a) * rr * sy)
			cols[j] = Color(CORE_C, (0.07 + 0.26 * pow(u, 1.5)) * (1.0 - 0.30 * k_suck))
		ci.draw_polyline_colors(pts, cols, 1.3 + 0.5 * float(i % 2))

	# ── ⑤ 涡眼：偏上那一小块「往内塌」的亮口，整颗球的标识 ──
	var eye: Vector2 = pos + Vector2(-r * 0.04 * sx, -r * 0.30 * sy)
	var er: float = r * (0.29 + 0.04 * k_suck)
	_ellipse_rot(ci, eye, er * sx * 1.20, er * sy * 0.88, rot, Color(DEEP, 0.62))
	_ellipse_rot(ci, eye, er * sx * 0.74, er * sy * 0.52, rot, Color(SKY, 0.40))
	_ellipse_rot(ci, eye, er * sx * 0.32, er * sy * 0.22, rot, Color(CORE_C, 0.80 + 0.15 * k_suck))

	# ── ⑥ 绕球转的碎屑：四小团气，各自轨道略不同 ──
	#   ⚠ y 方向压到 0.62：不压就是四条水平直线上的点，压了才有「绕着球转」的俯视感
	for i in 4:
		var a: float = spin * 1.5 + TAU * float(i) / 4.0
		var rorb: float = r * (1.16 + 0.10 * sin(spin * 0.7 + float(i) * 2.1))
		var pp: Vector2 = pos + Vector2(cos(a) * rorb * sx, sin(a) * rorb * 0.62 * sy)
		var sz: float = r * (0.090 + 0.035 * _h(float(i) * 3.7))
		_ellipse_rot(ci, pp, sz * 2.4, sz * 1.40, a, Color(DEEP, 0.26))
		_ellipse_rot(ci, pp, sz * 1.35, sz * 0.82, a, Color(SKY, 0.40))
		_ellipse_rot(ci, pp, sz * 0.70, sz * 0.44, a, Color(CORE_C, 0.62))

	if flash > 0.02:
		_ellipse_rot(ci, pos, r * sx, r * sy, rot, Color(1, 1, 1, 0.30 * flash))


# 身体的横向拉伸倍数：1.0 = 正圆
#   吸气（前 42%）横向一路压到 1/squash_tall → 竖着鼓起来 = 高瘦
#   呼气        横向猛地张开 squash_flat   → 竖着压下去 = 低矮
#   收招        弹回正圆
# 图标整体缩放：本体最外到 1.30r（气雾）、碎屑轨道 1.26r，
#   ⚠ 默认 1.0 会让气雾和碎屑被球库格子裁掉，看着是个缺角球
func icon_margin() -> float:
	return 1.34


func _body_sx() -> float:
	if blow < 0.0:
		return 1.0
	var narrow: float = 1.0 / maxf(squash_tall, 1.02)
	var wide: float = maxf(squash_flat, 1.02)
	if blow < 0.42:
		return lerpf(1.0, narrow, blow / 0.42)
	var k: float = clampf((blow - 0.42) / 0.58, 0.0, 1.0)
	if k < 0.45:
		return lerpf(narrow, wide, k / 0.45)
	return lerpf(wide, 1.0, (k - 0.45) / 0.55)


# 会转的椭圆。
# ⚠ 绝对不能用 draw_set_transform 做旋转：那个函数改的是整块画布的变换，
#   main.gd 在 _draw() 里设好的「场地缩放 + 平移」会被它一起冲掉，
#   之后画的所有球、血条、飘字都会跑到场地外面去


# 一团气：三层叠。
#  ① 最外一圈【开得很大、淡到几乎没有】——它的作用是把相邻几团糊成一片，
#     不留边界；只画跟本体一样大的外圈，每个团都留个硬轮廓，看起来就是一串鱼鳞
#  ② 中间一层是本体，略扁、顺着气流方向拉长
#  ③ 芯只给部分团，接近不透明的白——「亮」全靠它，
#     半透明叠在深底上永远是灰的
func _blob(ci, c: Vector2, sz: float, rot: float, al: float, with_core: bool) -> void:
	_ellipse_rot(ci, c, sz * 2.40, sz * 1.34, rot, Color(WIND, 0.075 * al))
	_ellipse_rot(ci, c, sz * 1.16, sz * 0.64, rot, Color(SKY, 0.22 * al))
	if with_core:
		_ellipse_rot(ci, c, sz * 0.46, sz * 0.30, rot, Color(0.94, 0.98, 1.0, 0.55 * al))


# 一层雾：半径带抖动的多边形，不是正圆。
# ⚠ draw_circle 画出来的边太齐整，几层叠在一起最外圈就是一道干净的圆弧，
#   看着就是一张灰圆饼。半径按确定性哈希抖开，边界才是毛的。
# ⚠ 抖动必须用 _h()（同一个输入永远同一个值），每帧重算才不会乱闪
func _mist(ci, rr: float, col: Color, seed_v: float) -> void:
	if _mbuf.size() != 16:
		_mbuf.resize(16)
	for i in 16:
		var u: Vector2 = UC16[i]
		var s: float = _h(seed_v + float(i) * 1.73)
		var r2: float = rr * (0.88 + 0.24 * s)
		_mbuf[i] = Vector2(pos.x + u.x * r2, pos.y + u.y * r2)
	ci.draw_colored_polygon(_mbuf, col)


# 一条飘带：给一串中心线点，沿法线两侧展开成【一整块】闭合多边形。
# ⚠ 必须一整块画完，不分段——分段画的话段与段之间一定留下接缝和亮暗台阶，
#   就是那种「一条条带子、边缘看得清清楚楚」的观感
# ⚠ 两端宽度不能真给到 0：外缘和内缘两个点完全重合会让三角化退化
func _band(ci, pts: PackedVector2Array, wid: float, col: Color) -> void:
	var n: int = pts.size()
	if n < 3:
		return
	var op := PackedVector2Array()
	var ip := PackedVector2Array()
	op.resize(n)
	ip.resize(n)
	for i in n:
		var u: float = float(i) / float(n - 1)
		# 法线用前后差分估：中心线是任意曲线，没有解析法线可用
		var p0: Vector2 = pts[maxi(i - 1, 0)]
		var p1: Vector2 = pts[mini(i + 1, n - 1)]
		var d: Vector2 = p1 - p0
		if d.length_squared() < 0.0001:
			d = Vector2.RIGHT
		var nv: Vector2 = Vector2(-d.y, d.x).normalized()
		# 纺锤形：两端细、中间粗。原来用 pow(sin(PI*u), 0.55)，
		# pow 走的是 exp/log，一段两百来个点就是两百多次；
		# 换成开方的抛物线，形状几乎一样，开销小一个量级
		var q: float = 2.0 * u - 1.0
		var w: float = wid * (0.06 + 0.94 * sqrt(maxf(0.0, 1.0 - q * q)))
		op[i] = pts[i] + nv * w
		ip[i] = pts[i] - nv * w
	var poly := PackedVector2Array()
	for i in n:
		poly.append(op[i])
	for i in range(n - 1, -1, -1):
		poly.append(ip[i])
	ci.draw_colored_polygon(poly, col)


# 一条旋臂：从外缘 (R, a0) 沿螺旋卷到中心 (core_r, a0 + arc 圈)。
# 半径收得越来越快（u*u*0.85 + u*0.15），看着才是往中心卷，不是等距螺旋。
# ⚠ 采样给到 24 点：点太少的话外缘就是明显的折线，一折一折全是棱角；
#   但也不用给到 32——螺旋的弧长很长，24 段已经够平滑，多出来的点纯属浪费
func _arm(ci, a0: float, R: float, core_r: float, wid: float, arc: float, col: Color) -> void:
	var seg := 24
	var pts := PackedVector2Array()
	pts.resize(seg + 1)
	for i in seg + 1:
		var u: float = float(i) / float(seg)
		var rr: float = lerpf(R, core_r, u * u * 0.85 + u * 0.15)
		var a: float = a0 + u * arc * TAU
		pts[i] = pos + Vector2(cos(a), sin(a)) * rr
	_band(ci, pts, wid, col)


func _ellipse_rot(ci, c: Vector2, rx: float, ry: float, rot: float, col: Color) -> void:
	var ca: float = cos(rot)
	var sa: float = sin(rot)
	if _ebuf.size() != 16:
		_ebuf.resize(16)
	for i in 16:
		var u: Vector2 = UC16[i]
		var x: float = u.x * rx
		var y: float = u.y * ry
		_ebuf[i] = Vector2(c.x + x * ca - y * sa, c.y + x * sa + y * ca)
	ci.draw_colored_polygon(_ebuf, col)


func _update_fx(dt: float) -> void:
	var kp: Array = []
	for p in puffs:
		p["t"] = float(p["t"]) + dt
		if float(p["t"]) < BLOW_LIFE:
			kp.append(p)
	puffs = kp
	# 纯视觉自转：平时气旋也在慢慢卷（强化时用 spin_ang 的真实转速）
	vis_t += dt


# 便宜的确定哈希：同一个输入永远给同一个 0~1 的数。
# 每帧重算的随机偏移必须用它，不然画面会一帧一个样地乱抖
func _h(x: float) -> float:
	var v: float = sin(x * 12.9898) * 43758.5453
	return v - floor(v)


func _clamp_in(ball, p: Vector2) -> Vector2:
	if world == null:
		return p
	var a: Rect2 = world.ARENA
	return Vector2(
		clampf(p.x, a.position.x + ball.radius, a.position.x + a.size.x - ball.radius),
		clampf(p.y, a.position.y + ball.radius, a.position.y + a.size.y - ball.radius))


func phase_text() -> String:
	if phase == Phase.VORTEX:
		return "龙卷 · 剩 %.1fs" % maxf(vortex_time - phase_t, 0.0)
	return "呼气 · 第 %d/%d 口" % [huff_count, maxi(1, int(round(charge_at)))]


# 命中圈：强化时真的变好打（缩一半），跟画出来的身体一致。
#   ⚠ 只影响「挨打」，不影响物理顶撞（collision_radius 还是整个 radius）——
#   这一条是故意的：身体缩了但气旋的推力还在，别让别的球贴进风里
func hit_radius() -> float:
	return radius * (VORTEX_BODY_SCALE if phase == Phase.VORTEX else 1.0)


func codex_intro() -> String:
	return "一团耐不住性子的旋风。平时它一口一口地往外呼气，把身边的人吹开；憋到第十口气时，它把自己拧成一股大龙卷，把周围的一切都往里扯。"


func codex_points() -> Array:
	return [
		"平时每隔 2.5 秒呼一口气：先吸气鼓成高瘦椭圆，再呼气扁成低矮椭圆",
		"呼气时气流粒子从身边螺旋着荡出去，范围内的人掉 3 点血、被往外吹开 130",
		"一口气从头判到尾：同一个人在这一次呼气里只挨一下，但被吹出去又跑回来的还能再挨一下",
		"呼够 10 口进入强化：自身 90% 免伤，身体缩到一半并开始旋转",
		"强化时撑开半径 420 的龙卷，把范围内的人往里扯，卷进来的人持续掉血",
		"被卷住的人跟着转，【转速看质量】：越轻转得越快、挨打越勤；越重转得越慢、挨打越稀（每转一圈掉 2 点）",
		"钢卷（质量无限大）扯不动也转不起来，但站在龙卷里照样掉血",
		"强化 6 秒后收招，身体复原，重新数下一轮",
	]
