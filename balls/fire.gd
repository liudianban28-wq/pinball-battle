extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  焰苇球（火球）
#  · 一路走一路在地上留火路，每段留 fire_life 秒才灭
#  · 站在火路上的敌人每 0.3 秒被烧一次：扣 fire_damage + 叠一层灼烧
#  · 灼烧本身每 0.3 秒跳一次血，层数越多跳得越疼；没人续火就一层层退掉
#  · 火球撞上【带灼烧的人】就地炸开：层数越高，范围越大、伤害越高
#    ⚠ 炸完【不清层】（2026-11-07 用户要求加强）：原来是一炸就把火冲干净，
#      现在层数原样留着——只要火还在烧，撞一次炸一次，层数越叠越值钱
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

# ── 可调参数
var ring_r := 90.0          # 火焰环半径（也是爆炸圆心离球心多远）
var ring_w := 10.0          # 火焰环多粗
var fire_life := 4.0        # 火路一段留多久
var fire_radius := 40.0     # 火路多粗（判定和画面一起变）
var fire_damage := 0.1      # 火路每 0.3 秒烧掉多少
var burn_max := 3.0         # 灼烧最多叠几层
var burn_dot := 0.1         # 灼烧每层每次跳多少血
var burn_stay := 3.5        # 每一层能烧多久
var blast_dmg := 2.5        # 爆炸基础伤害（0 层时）
var blast_dmg_per := 1.0    # 爆炸每层多加多少伤害
var blast_r := 90.0         # 爆炸基础半径
var blast_r_per := 30.0     # 爆炸每层多大多半径
var blast_cd := 0.8         # 两次爆炸之间至少隔多久

# ⚠ 内置硬下限（用户 2026-11-13：「焰苇球的碰撞爆炸弄一个内置cd，0.8s」）：
#   参数面板只能把它调得【更久】，调不到 0.8 以下 —— 贴着人来回蹭也不会连炸。
#   真正生效的判断只有 _blast() 里那一行 cd = maxf(blast_cd, BLAST_CD_BUILTIN)，
#   所以存档里留着的旧值（老版本默认 0.1）同样被兜住。
const BLAST_CD_BUILTIN := 0.8

# ── 运行时状态
var trail: Array = []       # 火路：每段 {a, b, t}
var blasts: Array = []      # 爆炸特效 {pos, r, t}
var _seg_from := Vector2.ZERO
var _seg_open := false
var _fire_t := 0.0          # 距下一次火路结算
var cd := 0.0               # 爆炸冷却
var spin := 0.0             # 火焰跳动的相位

# ⚠ 段长只影响两件事：火路折线的精度，和画面上要盖多少个圆。
#   伤害判定走的是 _dist_to_seg（整条线段的距离），不是按采样点判的，
#   所以拉长段长不会漏判。原来 24，火路一拉满就是三十多段、每段好几层圆
const SEG_STEP := 32.0      # 走过这么远补一段新火路
const BLAST_LIFE := 0.55    # 一次爆炸放多久


func _init() -> void:
	display_name = "焰苇球"
	color = Color("#e0542a")
	radius = 50.0
	hp = 92.0
	max_hp = 92.0
	mass = 100.0
	travel_speed = 350.0
	contact_damage = 0.5


func on_spawn() -> void:
	trail.clear()
	blasts.clear()
	_seg_from = pos
	_seg_open = false
	_fire_t = 0.0
	cd = 0.0
	spin = 0.0


func on_battle_reset() -> void:
	on_spawn()


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "ring_r", "label": "火焰环 · 半径", "type": "num", "min": 20.0, "max": 500.0, "step": 2.0},
		{"key": "ring_w", "label": "火焰环 · 环多粗", "type": "num", "min": 1.0, "max": 60.0, "step": 1.0},
		{"key": "fire_life", "label": "火路 · 留多久（秒）", "type": "num", "min": 0.2, "max": 12.0, "step": 0.1},
		{"key": "fire_radius", "label": "火路 · 粗细", "type": "num", "min": 6.0, "max": 120.0, "step": 2.0},
		{"key": "fire_damage", "label": "火路 · 每 0.3 秒伤害", "type": "num", "min": 0.0, "max": 50.0, "step": 0.1},
		{"key": "burn_max", "label": "灼烧 · 最多叠几层", "type": "num", "min": 1.0, "max": 30.0, "step": 1.0},
		{"key": "burn_dot", "label": "灼烧 · 每层每次掉血", "type": "num", "min": 0.0, "max": 30.0, "step": 0.1},
		{"key": "burn_stay", "label": "灼烧 · 每层烧多久（秒）", "type": "num", "min": 0.2, "max": 20.0, "step": 0.1},
		{"key": "blast_dmg", "label": "爆炸 · 基础伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1},
		{"key": "blast_dmg_per", "label": "爆炸 · 每层加多少伤害", "type": "num", "min": 0.0, "max": 50.0, "step": 0.1},
		{"key": "blast_r", "label": "爆炸 · 基础半径", "type": "num", "min": 20.0, "max": 600.0, "step": 5.0},
		{"key": "blast_r_per", "label": "爆炸 · 每层加多少半径", "type": "num", "min": 0.0, "max": 100.0, "step": 1.0},
		{"key": "blast_cd", "label": "爆炸 · 两次之间隔多久（内置最少 0.8 秒）", "type": "num", "min": 0.8, "max": 10.0, "step": 0.1},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

# 被压制时收招：火路当场断（_seg_open=false 之后火路不会从旧位置「拉一条直线」接上
# 解封后的新位置），已经铺出去的火也一起灭 —— 它是这颗球铺的，人钉住了火还在烧
func interrupt_skill() -> void:
	_seg_open = false
	trail.clear()


func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		trail.clear()
		blasts.clear()
		return

	# ⚠ 动作频率受冰霜影响，跟别的球一个口径：被初雪的霜叠了层就慢一拍 ——
	#   火路结算变稀、炸过一次要等更久才能再炸。
	#   ⚠ 火路【寿命】不减速：那是留在火地上的火，不是这颗球的动作；
	#     而且球自己变慢之后同样时间里走过的路更短，火路自然就短了。
	#   ⚠ spin 只是画面抖动相位，不减速 —— 冻住的时候画面不该一顿一顿地卡。
	var rt: float = rate_mult()
	spin += dt * 2.2
	cd = maxf(0.0, cd - dt * rt)

	# 被压制：不再铺新火路、火路也不再结算（旧的已经被 interrupt_skill 清了），
	# 只剩爆炸的特效演完 —— 火是一层一层铺出来的，人钉住了火还在烧就等于没压住
	if skill_blocked():
		_update_blasts(dt)
		return

	_update_trail(dt)
	_tick_fire(dt, rt)
	_update_blasts(dt)


# 火路：老段自己走完一生，球走够一段距离就补一段新的
func _update_trail(dt: float) -> void:
	var life: float = maxf(fire_life, 0.1)
	if not trail.is_empty():
		var keep: Array = []
		for s in trail:
			s["t"] = float(s["t"]) + dt
			if float(s["t"]) < life:
				keep.append(s)
		trail = keep

	if not _seg_open:
		_seg_from = pos
		_seg_open = true
		return
	if captured_by != null:
		# 被卷住：球被钉在雪球里不挪窝，不铺新火段（旧段上面已按寿命走完）
		_seg_from = pos
		return
	if pos.distance_to(_seg_from) >= SEG_STEP:
		trail.append({"a": _seg_from, "b": pos, "t": 0.0})
		_seg_from = pos


# 火路结算：每 0.3 秒扫一遍，踩在火上的扣一次血 + 叠一层灼烧。
# 用全局节拍而不是「每个球各算各的」，同一片火才不会被叠成几倍伤害
# ⚠ rt 是冰霜叠层带来的动作频率倍率：被冻住的时候烧人的节拍也跟着变稀。
#   ⚠ 补拍那一行写的是 += BURN_TICK 而不是 += BURN_TICK*rt：
#     节拍本身是「多久烧一次」，减慢体现在累积变慢上，
#     把补偿量也乘 rt 的话会越跑越偏、掉帧时少结算
func _tick_fire(dt: float, rt: float) -> void:
	_fire_t -= dt * rt
	if _fire_t > 0.0:
		return
	_fire_t += BURN_TICK
	if world == null:
		return

	var cap: int = maxi(1, int(round(burn_max)))
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		if not _on_fire(b.pos, b.hit_radius()):
			continue
		# 火路每 BURN_TICK 秒烧一次，是持续伤害 → 不进残影血条
		world.damage(b, fire_damage, self, "dot")
		b.add_burn(1, burn_dot, burn_stay, self, cap)


func _on_fire(p: Vector2, r: float) -> bool:
	var reach: float = fire_radius + r
	for s in trail:
		if _dist_to_seg(p, s["a"], s["b"]) <= reach:
			return true
	return false


func _dist_to_seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var l2: float = ab.length_squared()
	if l2 < 0.0001:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


# 撞上带灼烧的人就炸。层数越高炸得越大越疼。
# ⚠ 炸完【不清层】（用户 2026-11-07「碰撞产生爆炸后不再清除灼烧层数」）：
#   层数只由火路续、按 burn_stay 自然退，爆炸不再把人身上的火冲掉。
#   于是「撞一次 → 层数还在 → 再撞再炸」，层数越高连炸越狠。
# 炸点不在球心，而在火焰环上朝着对方那一侧——火是从环上窜出去的
func on_contact(other) -> void:
	super.on_contact(other)
	if skill_blocked():
		return
	if cd > 0.0 or other == null or other.is_gone():
		return
	if int(other.burn_stacks) <= 0:
		return

	var dir := Vector2.RIGHT
	var off: Vector2 = other.pos - pos
	if off.length() > 0.001:
		dir = off.normalized()
	_blast(int(other.burn_stacks), pos + dir * ring_radius())


func ring_radius() -> float:
	return maxf(ring_r, radius * 1.02)


func _blast(layers: int, center: Vector2) -> void:
	# 内置 0.8 秒硬下限：参数只能往上调，绕不过去
	cd = maxf(blast_cd, BLAST_CD_BUILTIN)
	var R: float = maxf(blast_r + blast_r_per * float(layers), 10.0)
	var dmg: float = maxf(blast_dmg + blast_dmg_per * float(layers), 0.0)
	blasts.append({"pos": center, "r": R, "t": 0.0})

	if world == null:
		return
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		if b.pos.distance_to(center) > R + b.hit_radius():
			continue
		world.damage(b, dmg, self)
		# ⚠ 这里【故意不清层】—— 想恢复「一炸冲干净」的旧手感，在下一行补 b.clear_burn()


func _update_blasts(dt: float) -> void:
	if blasts.is_empty():
		return
	var keep: Array = []
	for bl in blasts:
		bl["t"] = float(bl["t"]) + dt
		if float(bl["t"]) < BLAST_LIFE:
			keep.append(bl)
	blasts = keep


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

const EMBER_HOT := Color(1.0, 0.94, 0.66)
const EMBER_MID := Color(1.0, 0.52, 0.10)
const EMBER_DEEP := Color(0.72, 0.09, 0.02)
const CHAR := Color(0.20, 0.05, 0.03)      # 烧焦的地面：暗红褐，不能给纯黑（纯黑在黑底上是一圈灰）


# 确定性伪随机：同一个 (a, b) 永远给同一个 0~1 的数。
# 火塘的位置要固定死（不然火会自己在地上乱爬），只有火苗在跳
func _rnd01(a: int, b: int) -> float:
	var s: int = absi(a * 374761393 + b * 668265263)
	s = (s ^ (s >> 13)) * 1274126177
	s = absi(s ^ (s >> 16))
	return float(s % 100000) / 100000.0


# 按【世界坐标】取随机数：同一个位置永远同一个值。
# 火路的抖动必须挂在地点上，不能挂在数组下标上——下标会随着最老那一段
# 熄灭而整体往后退，那样火就会自己挪地方，看着像跟着球爬。
# cell 是取整格子的边长：格子小 → 细粒度的毛边；格子大 → 一片一片的团块。
# 形状抖动用 6~8 px（不然边缘会变成台阶），明暗呼吸用 18~20 px（要成片）
func _rnd_at(p: Vector2, s: int, cell: float = 20.0) -> float:
	var cx: int = int(floor(p.x / cell))
	var cy: int = int(floor(p.y / cell))
	return _rnd01(cx + s * 9176, cy + s * 3571)


# 单位圆的十六个采样点（每 22.5° 一个）。
# ⚠ 火球一条火路上有两百多个圆，如果每个圆都现算 cos/sin、再交给
#   ci.draw_circle 按半径去细分顶点，光这一项一帧就吃掉好几毫秒。
#   常量表 + 复用同一个缓冲，就没有三角函数、也没有每帧的数组分配。
#   十六边形边的中点比正圆内缩约 1.9%，六十像素半径上差一个像素，看不出来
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

var _dbuf := PackedVector2Array()   # 画圆的复用缓冲
var _ebuf := PackedVector2Array()   # 画椭圆的复用缓冲
# 三角形的复用缓冲（外焰 / 爆炸火舌都走它）。
# ⚠ 别每根火舌现搓 PackedVector2Array([...])：每个字面量都要先把变体数组
#   转成 Packed 数组，一次分配加一次逐元素拷贝。一圈七十根火舌、一次爆炸
#   三十二根，混战时这几个循环就是纯白烧的 CPU 时间。复用缓冲只改元素
var _fbuf := PackedVector2Array()
var _cbuf := PackedColorArray()
var _tbuf := PackedVector2Array()


# 火路用的火焰斑纹理：一张径向渐变的圆斑。
# ⚠ 为什么要有它：火路上每个采样点原来要画【四个圆】（焦土/外焰/主焰/烫芯），
#   一条拉满的火路一帧就是一百多次绘制调用。实测每次绘制调用光跨
#   GDScript → RenderingServer 的边界就要几十微秒，这一项就吃掉十几毫秒
#   —— 火球比龙卷球还重，就重在这里，而不是重在多边形多。
# ⚠ 换成一张预先做好的渐变纹理，一次盖印就同时给出四层的颜色过渡：
#   绘制调用降到四分之一，过度绘制也降了四倍（原来同一个像素被四层圆各涂一遍）。
#   观感反而更柔和：纹理本身是连续渐变的，不会再有层层圆的痕迹。
#   只生成一次，之后所有火球共用。
static var _FLAME_TEX: Texture2D = null
static var _CORE_TEX: Texture2D = null


static func flame_tex() -> Texture2D:
	if _FLAME_TEX != null:
		return _FLAME_TEX
	var n := 96
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c: float = float(n - 1) * 0.5
	for y in n:
		for x in n:
			var dx: float = (float(x) - c) / c
			var dy: float = (float(y) - c) / c
			var d: float = sqrt(dx * dx + dy * dy)      # 0 中心 → 1 边缘
			img.set_pixel(x, y, _flame_ramp(d) if d < 1.0 else Color(0, 0, 0, 0))
	_FLAME_TEX = ImageTexture.create_from_image(img)
	return _FLAME_TEX


# 烫芯纹理：只画最里面那一小团白黄。
# ⚠ 为什么不合并进火焰斑里：一块斑从中心到边缘是一次画完的，
#   那样下一个斑的外圈会把上一个斑的芯盖掉，整条火带只剩橙色、没有亮点
#   （这个坑在原版「按层分四遍画」的注释里就写着，换成纹理后又踩了一次）。
#   所以芯必须单独一遍遍历，所有点的芯一起画，谁也盖不住谁
static func core_tex() -> Texture2D:
	if _CORE_TEX != null:
		return _CORE_TEX
	var n := 48
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c: float = float(n - 1) * 0.5
	for y in n:
		for x in n:
			var dx: float = (float(x) - c) / c
			var dy: float = (float(y) - c) / c
			var d: float = sqrt(dx * dx + dy * dy)
			var col := Color(1.0, 0.90, 0.62, 0.0)
			if d < 1.0:
				if d < 0.45:
					col = Color(1.0, 0.98, 0.88, 0.94).lerp(
						Color(1.0, 0.93, 0.66, 0.72), d / 0.45)
				else:
					col = Color(1.0, 0.93, 0.66, 0.72).lerp(
						Color(1.0, 0.82, 0.42, 0.0), (d - 0.45) / 0.55)
			img.set_pixel(x, y, col)
	_CORE_TEX = ImageTexture.create_from_image(img)
	return _CORE_TEX


# 径向颜色的分段：段的位置跟原来四层圆的半径比例对齐
#   烫芯 0.34/1.28 ≈ 0.27，主焰 0.60/1.28 ≈ 0.47，外焰 0.94/1.28 ≈ 0.73，焦土 1.0
# ⚠ 中心的透明度必须给到 0.9 往上：原来四层圆叠在同一个点时，
#   alpha 是累积起来的（最中心累积到 0.9 左右），现在只剩一层，
#   按老的单层数值给就会透出底色，火带看着是一条暗红的带子，一点都不烫
static func _flame_ramp(d: float) -> Color:
	if d < 0.27:
		return Color(1.0, 0.86, 0.46, 0.88).lerp(
			Color(1.0, 0.78, 0.32, 0.80), d / 0.27)
	if d < 0.47:
		return Color(1.0, 0.90, 0.56, 0.84).lerp(
			Color(EMBER_MID.r, EMBER_MID.g, EMBER_MID.b, 0.72), (d - 0.27) / 0.20)
	if d < 0.73:
		return Color(EMBER_MID.r, EMBER_MID.g, EMBER_MID.b, 0.72).lerp(
			Color(EMBER_DEEP.r, EMBER_DEEP.g, EMBER_DEEP.b, 0.46), (d - 0.47) / 0.26)
	return Color(EMBER_DEEP.r, EMBER_DEEP.g, EMBER_DEEP.b, 0.46).lerp(
		Color(CHAR.r, CHAR.g, CHAR.b, 0.0), (d - 0.73) / 0.27)


# 画一个实心圆（走多边形，不调 ci.draw_circle）
# ⚠ 半径小的圆用八边形：直径才十几像素，八个边和十六个边在屏幕上根本看不出差别，
#   但顶点数直接减半。混战时一帧有几百个这种小圆（火舌根斑、火星、岩浆斑），
#   省下来的全是实打实的绘制开销。
#   八边形直接从 UC16 里隔一个取（UC16 是 22.5° 一步，隔一个正好 45°），不用另建表
func _disc(ci, c: Vector2, r: float, col: Color) -> void:
	var n: int = 8 if r < 12.0 else 16
	if _dbuf.size() != n:
		_dbuf.resize(n)
	var step: int = 16 / n
	for i in n:
		var u: Vector2 = UC16[i * step]
		_dbuf[i] = Vector2(c.x + u.x * r, c.y + u.y * r)
	ci.draw_colored_polygon(_dbuf, col)


# 画一个压扁的椭圆。
# ⚠ 绝对不能用 draw_set_transform 来做这个缩放：那个函数改的是整块画布的变换，
#   main.gd 在 _draw() 里设好的「场地缩放 + 平移」会被它一起冲掉，
#   之后画的所有球、血条、飘字都会跑到场地外面去（真实踩过的坑）。
#   自己拼多边形，一个 draw call，不碰任何全局状态
func _ellipse(ci, c: Vector2, rx: float, ry: float, col: Color) -> void:
	if _ebuf.size() != 16:
		_ebuf.resize(16)
	for i in 16:
		var u: Vector2 = UC16[i]
		_ebuf[i] = Vector2(c.x + u.x * rx, c.y + u.y * ry)
	ci.draw_colored_polygon(_ebuf, col)


# 火路：一条跟着球跑的火龙。
# ⚠ 不能用「逐段画粗线」来做：段长只有 20~30 px，带宽却有 80 px，
#   每段就是一块粗短方块、接缝全是直角，出来是一条砖块蛇（踩过）。
# ⚠ 也不能用多边形带：撞墙 180° 反弹时带宽比转弯半径还大，带子会自交，
#   三角化直接报 "Invalid polygon data, triangulation failed"（也踩过）。
#   最终方案是沿着中心线盖一摞一摞重叠的圆：永远不会失败，
#   重叠处自己堆亮，边缘天然是软的
func draw_under(ci, _font) -> void:
	if not alive or trail.is_empty():
		return

	var life: float = maxf(fire_life, 0.1)
	var rad: float = maxf(fire_radius, 3.0)

	# 沿路采样成中心线。记两样东西：
	#   fdv[i] 这个点的火还剩多少（0 快灭 → 1 刚烧上）
	#   sdv[i] 这个点属于哪一团火（段号），给每团火一个固定的抖动相位
	#
	# ⚠ 这里绝对不能再做「沿弧长推进的亮度波」（sin(弧长×频率 − 时间)）。
	#   那样亮的地方会顺着火路朝球那边滑过去，整条火看起来像一条毛毛虫
	#   跟着球往前爬（真实被指出来过）。火是原地烧的：每一团从点着的那一刻
	#   就不动了，唯一的变化是它自己的火苗在跳，以及到时间了灭掉。
	#   所以抖动全部挂在【世界坐标】上，不挂数组下标——下标会随着最老那段
	#   熄灭而整体往后退，那样火又会自己挪地方。
	var pts := PackedVector2Array()
	var fdv := PackedFloat32Array()
	# ⚠ 采样步长决定这条火路上要盖多少个圆，而每个圆都是一次独立的绘制调用
	#   （Godot 每次 draw 都要单独三角化 + 提交，一次就是二十几微秒）。
	#   原来给的是 rad*0.34，也就是相邻两点只隔十三像素、圆半径却有五十一像素，
	#   重叠七成以上——完全没必要，白白让一帧的绘制调用翻了一倍。
	#   给到 rad*0.60 时相邻圆心大约隔一个半径的一半，仍然重叠一半以上，
	#   看着还是连成一条，看不出一个个圆
	var step: float = maxf(rad * 0.60, 8.0)

	for i in trail.size():
		var seg = trail[i]
		var a: Vector2 = seg["a"]
		var b: Vector2 = seg["b"]
		var L: float = a.distance_to(b)
		if L < 0.5:
			continue
		var k: float = clampf(float(seg["t"]) / life, 0.0, 1.0)   # 0 刚烧上 → 1 快灭
		# 年龄：前七成保持满强度，最后三成才快速暗下去。
		# ⚠ 别用 pow(1-k, 1.35) 那种一直往下掉的曲线——火路最长的时候
		#   平均亮度只有 0.3，整条看着是一条暗红绳子，一点都不烫
		var fd: float = clampf((1.0 - k) * 1.7, 0.0, 1.0)
		var n: int = maxi(1, int(ceil(L / step)))
		for j in n:
			var t: float = float(j) / float(n)
			pts.append(a.lerp(b, t))
			fdv.append(fd)

	if pts.size() < 2:
		return
	# 收尾把最后一个点补上，火路才接得到球身上
	var last = trail[trail.size() - 1]
	pts.append(last["b"])
	fdv.append(clampf((1.0 - clampf(float(last["t"]) / life, 0.0, 1.0)) * 1.7, 0.0, 1.0))

	var n2: int = pts.size()

	# 每一点的「原地呼吸」相位。按世界坐标取值，所以永远不挪地方
	var flv := PackedFloat32Array()
	flv.resize(n2)
	for i in n2:
		flv[i] = 0.55 + 0.45 * sin(spin * 4.6 + _rnd_at(pts[i], 4) * TAU)

	# ① 火路：每个采样点盖一枚【径向渐变的火焰斑】，一次绘制调用给出四层过渡。
	#   ⚠ 原来是四层不同大小的圆各画一遍，一个采样点四次调用，
	#     拉满的火路一帧一百多次——那才是火球真正的大头（见 flame_tex 的注释）。
	#   ⚠ 为什么不直接用多边形带：撞墙 180° 反弹时带宽比转弯半径还大，
	#     带子会自交、三角化直接失败（真实踩过）。叠斑永远不会失败。
	var tex: Texture2D = flame_tex()
	var ctex: Texture2D = core_tex()
	for i in n2:
		# 半径抖动：原来四层各抖各的，混在一起看不出规律；
		# 现在只剩这一层，幅度给大就会鼓成一节一节的香肠，
		# 所以幅度收小、格子放大（成片地粗一点，不是隔一个点凸一块）
		var s: float = rad * (1.28 + 0.16 * _rnd_at(pts[i], 1, 11.0)) * (0.94 + 0.10 * flv[i])
		var a: float = fdv[i] * (0.78 + 0.22 * flv[i])
		ci.draw_texture_rect(tex,
			Rect2(pts[i].x - s, pts[i].y - s, s * 2.0, s * 2.0),
			false, Color(1.0, 1.0, 1.0, a))

	# 第二遍：烫芯。必须单独走一遍，见 core_tex() 的注释
	for i in n2:
		var hot: float = flv[i] * flv[i]
		var cs: float = rad * (0.34 + 0.10 * hot)
		var ca: float = fdv[i] * (0.55 + 0.45 * hot)
		ci.draw_texture_rect(ctex,
			Rect2(pts[i].x - cs, pts[i].y - cs - rad * 0.05, cs * 2.0, cs * 2.0),
			false, Color(1.0, 1.0, 1.0, ca))

	# ② 火星：原地上下飘，横坐标不动。少而小，多了像一群苍蝇
	var k3: int = 0
	while k3 < n2:
		var p3: Vector2 = pts[k3]
		if _rnd_at(p3, 8) < 0.30:
			var ph3: float = _rnd_at(p3, 9)
			var h3: float = absf(sin(spin * 3.4 + ph3 * TAU))
			_disc(ci, 
				p3 + Vector2((_rnd_at(p3, 10) - 0.5) * rad * 1.1, -h3 * rad * 1.5),
				rad * 0.06,
				Color(1.0, 0.88, 0.50, 0.55 * fdv[k3] * (1.0 - h3)))
		k3 += 5


# 球本体：环着一圈火焰环。半径可调，爆炸的圆心就落在这圈环上
func draw_extra(ci, _font) -> void:
	if not alive:
		return

	var R: float = ring_radius()
	var w: float = maxf(ring_w, 1.5)

	# 球体里透出来的岩浆：几块慢慢晃的亮斑，别让它看着是个纯色圆
	for i in 5:
		var ang: float = TAU * float(i) / 5.0 + spin * 0.55
		var rr: float = radius * (0.20 + 0.42 * _rnd01(i, 3))
		var p: Vector2 = pos + Vector2(cos(ang), sin(ang)) * rr
		_disc(ci, p, radius * (0.17 + 0.12 * _rnd01(i, 9)), Color(1.0, 0.86, 0.46, 0.24))

	# 火焰环。ring_r 现在是【内径】，环带整个长在内缘外面，
	# 所以洞比原来大得多，球和火之间留出空隙
	var band: float = w * 2.4
	var inner: float = R
	var outer: float = R + band

	# ① 底火：沿着环盖两圈「半径抖过」的软圆，往外淡下去。
	# ⚠ 不能用多层 draw_arc 做渐变——同心圆的边缘会露出一圈圈纹路，像唱片纹；
	#   也不能在内缘单独画一道亮圆弧，那会立刻变成一个霓虹灯管／发光甜甜圈。
	#   「火感」全靠下面那一圈挤在一起的火舌
	var m: int = clampi(int(R * 0.58), 26, 130)
	for i in m:
		var a1: float = TAU * float(i) / float(m) + _rnd01(i, 47) * 0.12
		var d1 := Vector2(cos(a1), sin(a1))
		var jb: float = _rnd01(i, 51)
		var jc: float = _rnd01(i, 57)
		# 外圈暗红，铺满整个环带
		_disc(ci, pos + d1 * (inner + band * (0.30 + 0.55 * jb)),
			band * (0.55 + 0.35 * jc), Color(1.0, 0.26, 0.03, 0.13))
		# 内圈橙红，压在靠内的位置
		_disc(ci, pos + d1 * (inner + band * (0.05 + 0.40 * jb)),
			band * (0.30 + 0.25 * jc), Color(1.0, 0.52, 0.12, 0.16))

	# ② 火舌：一圈密到互相挤住的锥形火，根亮尖暗（逐顶点给色，才有渐变）。
	#    根部落在内缘往里一点到环带中部，随机分布 → 内缘是毛的，不是圆的。
	#    长短、粗细、歪斜三重随机，火才不像齿轮。长度只到 1.5 倍环宽，是「短舌」
	var n: int = clampi(int(R * 0.78), 36, 170)
	for i in n:
		var j1: float = _rnd01(i, 2)
		var j2: float = _rnd01(i, 6)
		var j3: float = _rnd01(i, 12)
		var a0: float = TAU * float(i) / float(n) + spin * 0.18 + (j1 - 0.5) * 0.20
		var dir := Vector2(cos(a0), sin(a0))
		var per := Vector2(-dir.y, dir.x)
		var pulse: float = 0.72 + 0.28 * sin(spin * 6.0 + float(i) * 2.3)
		var r0: float = inner - band * 0.04 + band * 0.34 * j2
		var ln: float = w * (0.50 + 1.45 * j3) * pulse
		var hw: float = w * (0.26 + 0.34 * j2)
		var d2 := Vector2(cos(a0 + (j1 - 0.5) * 0.50), sin(a0 + (j1 - 0.5) * 0.50))
		var b0: Vector2 = pos + dir * r0

		# 外焰：根烫橙、尖收成暗红并几乎透明
		# ⚠ 用复用缓冲，不要现搓 PackedVector2Array([...])：Array 字面量要先转成
		#   Packed 数组（一次分配 + 一次逐元素拷贝），一圈七十根就是一百四十次
		if _fbuf.size() != 3:
			_fbuf.resize(3)
			_cbuf.resize(3)
		_fbuf[0] = b0 + per * hw
		_fbuf[1] = b0 - per * hw
		_fbuf[2] = b0 + d2 * ln
		_cbuf[0] = Color(1.0, 0.72, 0.26, 0.90 * pulse)
		_cbuf[1] = _cbuf[0]
		_cbuf[2] = Color(1.0, 0.24, 0.02, 0.26 * pulse)
		ci.draw_polygon(_fbuf, _cbuf)
		# 根部亮斑：把一嘴一嘴的火舌连成一圈，同时负责「根上烧白」那口气。
		# ⚠ 原来这里还画了一个「内焰」小三角（贴根烧白的那一段），2026-11-13 删了：
		#   它整个被这枚亮斑盖住（底边只有亮斑直径的六成），等于画了看不见的东西。
		#   烧白的观感改由亮斑自己要 —— 颜色调白、半径略放大。
		#   验证方法：改前改后各拍一张 760×760 特写，只统计环带（半径 88~118）里的
		#   「很强亮斑」占比。第一版只把颜色微调，那一项掉了 41%（环内侧的白色火星没了），
		#   调到下面这组数才回到 −6%，肉眼就分不出来了
		_disc(ci, b0, hw * 0.86, Color(1.0, 0.94, 0.66, 0.52 * pulse))

	# 偶尔蹦出去的火星，飘在环外面
	# ⚠ 原来是 9 个。环上肉眼能分辨的也就五六个，多出来的三个纯属白画
	for i in 6:
		var ph: float = _rnd01(i, 61) * TAU
		var a1: float = TAU * float(i) / 6.0 + spin * 0.30
		var rr2: float = outer + w * (0.6 + 1.8 * absf(sin(spin * 2.2 + ph)))
		_disc(ci, pos + Vector2(cos(a1), sin(a1)) * rr2, w * 0.22,
			Color(1.0, 0.80, 0.36, 0.22 + 0.34 * absf(sin(spin * 5.0 + ph))))

	if flash > 0.02:
		_disc(ci, pos, radius, Color(1, 1, 1, flash * 0.30))

	for bl in blasts:
		_draw_blast(ci, bl)


func _draw_blast(ci, bl: Dictionary) -> void:
	var t: float = clampf(float(bl["t"]) / BLAST_LIFE, 0.0, 1.0)
	var fade: float = 1.0 - t
	var p: Vector2 = bl["pos"]
	var R: float = float(bl["r"])

	# 中心：小而烫的核往外炸，别糊成一大片灰。
	# 芯子用饱和的橘黄而不是白——白压在黑底上会变成脏灰
	_disc(ci, p, R * 0.26 * (0.35 + 0.65 * fade), Color(1.0, 0.88, 0.46, 0.88 * fade))
	_disc(ci, p, R * 0.42 * (0.45 + 0.55 * fade), Color(1.0, 0.38, 0.04, 0.30 * fade))

	# 火舌：十六条三角形火焰朝外窜，根宽尖窄、长短各不相同、角度也错开一点。
	# 用线画会变成「辐条」，用三角才像火
	if _fbuf.size() != 3:
		_fbuf.resize(3)
	for i in 16:
		var ang: float = TAU * float(i) / 16.0 + t * 0.8 + _rnd01(i, 3) * 0.26
		var d := Vector2(cos(ang), sin(ang))
		var per := Vector2(-d.y, d.x)
		var lf: float = 0.45 + 0.78 * _rnd01(i, 7)      # 有的窜得远，有的刚冒头
		var r0: float = R * 0.08
		var r1: float = R * (0.30 + 0.80 * t) * lf
		var bw: float = (24.0 * fade + 5.0) * lf        # 根部多宽

		_fbuf[0] = p + d * r0 + per * bw
		_fbuf[1] = p + d * r0 - per * bw
		_fbuf[2] = p + d * r1
		ci.draw_colored_polygon(_fbuf, Color(1.0, 0.34, 0.05, 0.58 * fade))

		var r2: float = r0 + (r1 - r0) * 0.70
		_fbuf[0] = p + d * r0 + per * bw * 0.42
		_fbuf[1] = p + d * r0 - per * bw * 0.42
		_fbuf[2] = p + d * r2
		ci.draw_colored_polygon(_fbuf, Color(1.0, 0.80, 0.32, 0.78 * fade))

	# 冲击波：比火舌跑得快，很快就脱离出去，不会跟火舌尖糊成一圈
	ci.draw_arc(p, R * (0.25 + 1.05 * t), 0.0, TAU, 64,
		Color(1.0, 0.45, 0.08, 0.62 * fade), 18.0 * fade + 3.0)
	ci.draw_arc(p, R * (0.25 + 1.05 * t), 0.0, TAU, 64,
		Color(1.0, 0.95, 0.70, 0.55 * fade), 5.0 * fade + 1.0)

	# 溅出去的火星
	for i in 10:
		var ang2: float = TAU * float(i) / 10.0 + 0.3
		var dd := Vector2(cos(ang2), sin(ang2))
		_disc(ci, p + dd * R * (0.50 + 0.55 * t), 4.0 * fade + 1.0,
			Color(1.0, 0.80, 0.36, 0.70 * fade))


# ═══════════════════════════════════════════════════════════════
#  数据卡 / 图鉴
# ═══════════════════════════════════════════════════════════════

func phase_text() -> String:
	if cd > 0.0:
		return "爆炸冷却 %.1fs　火路 %d 段" % [cd, trail.size()]
	return "火路 %d 段" % trail.size()


func codex_intro() -> String:
	return "一路烧过去的火球。脚下拖出长长一条火路，谁踩上去都得掉一层皮、还得挂着火继续烧。等他们烧得差不多了，它撞上去就是一声巨响——火攒得越久，炸得越狠。"


func codex_points() -> Array:
	return [
		"一边走一边在地上留火路，每段 3 秒后才灭",
		"踩在火路上的人每 0.3 秒被烧一次，同时叠一层灼烧",
		"灼烧每 0.3 秒跳一次血，层数越多跳得越疼；没人续火就一层层退掉",
		"火球周围环着一圈火焰环，环的半径可以在参数里调；爆炸的圆心就落在环上",
		"火球撞上带灼烧的人会炸开：层数越高范围越大、伤害越高",
		"炸点不在球心，而在火焰环朝对方那一侧——所以要算准距离再撞",
		"被这一炸打到的敌人，身上的灼烧层会被清空",
		"所以要么趁早跑开，要么干脆让它多烧一会儿再撞——攒得越足炸得越狠",
		"爆炸内置 0.8 秒冷却，贴着人蹭也不会一帧一炸（参数里只能调得更久）",
	]
