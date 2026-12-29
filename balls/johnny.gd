extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  强尼 · 双持左轮枪手
#
#  · 不吃碰撞流，靠「自动索敌 + 双枪点射」打输出：每 fire_interval 秒挑一把
#    还上着膛的枪打一发。子弹是实体（pellets），会被法战球格挡、会被墙挡。
#  · 【弹夹】：每把枪各 30 发，打空就自己换弹（reload_time 秒），换弹的那把
#    在环形进度条走完之前不参与开火。两把错开打，所以换弹是轮流来的：
#    A 空 → A 换弹，这 1.8 秒里全靠 B 顶着；A 上完膛，差不多 B 也快空了。
#  · 【手炮子弹】：每发有 cannon_chance 概率打出。贯穿第一个敌人（巨额伤害 +
#    挂长时间流血），之后【再】撞到墙或第二个敌人就炸：范围伤害 + 四散破片。
#    没穿人之前撞墙只是哑火 —— 用户 2026-11-11 明确要求爆炸是"贯穿之后"的奖励。
#  · 美术来自 `左轮资产包`：写真俯视左轮 + 5 帧后坐序列（p00→p22）+ 枪口爆焰
#    + 硝烟 + 火星 + 抛壳。锚点是资产包里给的（握把 242.67,107.5 / 枪口 1786.5）。
#    ⚠ 后坐【绝不能用旋转】模拟：俯视下"枪口上扬"是枪身沿 X 透视缩短，
#      已经烘进 5 帧里了，再转一下立刻穿帮（资产包文档第一条硬提醒）。
#  · 素材加载写在 _init()：球库图标走的是 s.new()，不调 on_spawn，
#    放 on_spawn 里会导致图标画不出枪。
# ═══════════════════════════════════════════════════════════════

const ART_DIR := "res://balls/art/johnny/"
# 球身 = 一顶俯视的牛仔帽（用户给的图抠的）。图上「左边」是帽子的正前方，
# 所以画的时候整体多转 180°，让帽子朝着瞄准方向 —— 看起来像它扭头盯着对手
const BODY_FRAME := "hat.png"
const GUN_FRAMES := ["gun_top_p00.png", "gun_top_p05.png", "gun_top_p10.png",
	"gun_top_p16.png", "gun_top_p22.png"]
const FLASH_FRAMES := ["fx_flash_1.png", "fx_flash_2.png", "fx_flash_3.png"]
# 三帧枪口焰里「亮核」在贴图里的位置（按亮度重心量出来的，各不相同）：
# 不逐帧对准，焰团会在枪口前方上下左右跳。x 取亮区左沿，让焰从枪口长出去
const FLASH_ANCHOR := [Vector2(0.18, 0.50), Vector2(0.16, 0.50), Vector2(0.22, 0.50)]

# 资产包给的锚点（精灵像素坐标，画布 1800×215）
const GUN_W := 1800.0
const GUN_H := 215.0
const PIVOT_PX := Vector2(242.67, 107.5)
const MUZZLE_PX := Vector2(1786.5, 107.5)

# 开火时间轴（资产包文档第 4 节）：0 → p22，30ms → p16，90ms → p10，150ms → p05，220ms → p00
const RECOIL_STEPS := [[0.030, 4], [0.090, 3], [0.150, 2], [0.220, 1], [9.0, 0]]

const G_SHOT := "射击"
const G_GUN := "枪械"
const G_CANNON := "手炮"
const G_LOOK := "表现"

# ── 索敌 / 转身
const AIM_TOLERANCE := 0.21   # 枪口对准目标 ±12° 内才扣扳机（转不到位就不打）
const W_DIST := 0.65          # 索敌评分里「距离」的权重
const W_ANG := 0.35           # 索敌评分里「还要转多少」的权重
const TARGET_STICKY := 0.12   # 换目标的门槛：新目标得比当前好这么多才换（防抖）

var fire_interval := 0.30     # 每发间隔（双持时左右轮流，一发算一次）
var shot_damage := 9.0        # 每发伤害
var bullet_speed := 950.0     # 子弹速度 px/s
var fire_range := 720.0       # 索敌距离
var bullet_radius := 5.0      # 子弹判定半径
# 转身角速度上限（度/秒）。0 = 不限 = 瞬间锁头（老的作弊手感）。
# ⚠ 这是"反应速度"的唯一来源：枪口没转到目标 ±AIM_TOLERANCE 之内就【不扣扳机】，
#   所以转得慢 = 被人绕背时真的打不着
var turn_speed := 300.0
var dual := true              # true = 双持（两把枪轮流打）；false = 单枪
var gun_scale := 1.7          # 枪身长度 = 半径 × 2.3 × 这个
var gun_fat := 1.60           # 横向加粗（俯视真比例 8.4:1 太细，站远了看不见）
var gun_splay := 8.0          # 双枪外张角（±°，两把枪各往外撇一点，才有"张开双臂"的张力）
var spread_deg := 1.2         # 散布角（±）
var recoil_kick := 1.0        # 后坐位移量（枪身整体后移的幅度）
var fx_scale := 1.0           # 枪火大小
var fx_on := true             # 枪火 / 硝烟 / 火星 / 抛壳

# ── 弹夹
var mag_size := 30            # 每把枪几发
var reload_time := 1.8        # 换弹要多久（这期间那把枪不参与开火）

# ── 手炮子弹
var cannon_chance := 0.10     # 每发有多大概率是手炮
var cannon_damage := 55.0     # 贯穿第一人时的全额伤害
var cannon_speed := 1250.0    # 手炮飞得快
var cannon_radius := 13.0     # 判定的"弹体"更粗
var cannon_range := 1200.0    # 手炮能飞更远（要比索敌距离长，否则穿不到第二个人）
# ⚠ 名字不能叫 brittle_mult / brittle_dur 里的 mult：基类里 brittle_mult 是【状态】，
#   和它同名会 "member already exists in parent class" 直接解析失败
var brittle_amp := 1.2        # 脆弱：被挂上的人【受任何伤害都乘这个】
var brittle_dur := 6.0        # 脆弱持续几秒
var blast_radius := 170.0     # 爆炸范围
var blast_damage := 26.0      # 爆炸范围内每人吃多少
var frag_count := 7           # 炸出几片破片
var frag_damage := 7.0        # 每片破片多少伤害
var frag_range := 300.0       # 破片能飞多远
var frag_speed := 720.0       # 破片飞多快
var frag_radius := 5.0        # 破片判定粗细

const BLAST_LIFE := 0.42      # 爆炸演多久

var pellets: Array = []       # {"pos","dir","trav","ang","t","cannon","pierced","frag","hits"}
var blasts: Array = []        # 爆炸特效 {"p","t"}

var _aim := Vector2.RIGHT
var _target = null
var _cd := 0.0
var _recoil := [0.0, 0.0]     # 每把手离开枪过了多久
var _flash := [-1.0, -1.0]    # 枪口焰已播多久（<0 = 没在播）
var _smoke := [-1.0, -1.0]
var _ammo := [30, 30]         # 每把枪还剩几发
var _reload := [-1.0, -1.0]   # 每把枪换弹走了多久（<0 = 没在换）
var _case: Array = []         # 抛壳 {"pos","vel","rot","spin","t","life"}
var _spark: Array = []        # 火星 {"pos","vel","t","life","hot"}
var _side := 0                # 交替开火时轮到哪只手

static var _gun_tex: Array = []
static var _flash_tex: Array = []
static var _smoke_tex: Array = []
static var _spark_tex: Texture2D = null
static var _glow_tex: Texture2D = null
static var _fire_tex: Texture2D = null
static var _body_tex: Texture2D = null   # 帽子


func _init() -> void:
	display_name = "强尼"
	color = Color("#5c7a9c")
	radius = 44.0
	hp = 210.0
	max_hp = 210.0
	mass = 60.0
	travel_speed = 300.0
	contact_damage = 0.0
	_load_art()


# 素材只在第一次 new() 时读一遍，之后的实例共用（静态缓存）
func _load_art() -> void:
	if _gun_tex.is_empty():
		for f in GUN_FRAMES:
			_gun_tex.append(_art(f))
		for f in FLASH_FRAMES:
			_flash_tex.append(_art(f))
		_smoke_tex = [_art("fx_smoke_1.png"), _art("fx_smoke_2.png")]
		_spark_tex = _art("fx_spark.png")
		_body_tex = _art(BODY_FRAME)    # 帽子（透明底，帽檐正好撑满正方形）
		_glow_tex = _make_blob(2.0)     # 灯晕：掉得快，适合当光
		_fire_tex = _make_blob(0.40)    # 火球：掉得慢，中间是实的，才像一团火


# 软圆贴图。falloff 越大掉得越快：
#   2.0 → 中间亮、边上迅速透明（当"光"用）
#   0.4 → 一直到 70% 半径都还是实的（当"火球"用）
# ⚠ 别用 draw_circle 叠几层硬边圆来冒充 —— 边界一眼就看出是圆的
func _make_blob(falloff: float) -> Texture2D:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var dx: float = (x + 0.5) / float(n) * 2.0 - 1.0
			var dy: float = (y + 0.5) / float(n) * 2.0 - 1.0
			var r: float = sqrt(dx * dx + dy * dy)
			var a: float = pow(clampf(1.0 - r, 0.0, 1.0), falloff)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	return ImageTexture.create_from_image(img)


func _art(name: String) -> Texture2D:
	var p: String = ART_DIR + name
	if not ResourceLoader.exists(p):
		return null
	return load(p) as Texture2D


func on_spawn() -> void:
	pellets.clear()
	blasts.clear()
	_case.clear()
	_spark.clear()
	_cd = 0.0
	_side = 0
	_aim = Vector2.RIGHT
	_target = null
	clear_brittle()        # 上一局自己挂上的脆弱别带过来
	for i in 2:
		_recoil[i] = 9.0
		_flash[i] = -1.0
		_smoke[i] = -1.0
		_ammo[i] = maxi(mag_size, 1)
		_reload[i] = -1.0


func on_battle_reset() -> void:
	on_spawn()


func _play_sfx(key: String, vol_db: float, pitch: float = 1.0) -> void:
	if world != null and world.has_method("play_sfx"):
		world.play_sfx(key, pos, vol_db, pitch)


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		# ⚠ 口径写进标签：这是【双枪交替】时相邻两发的间隔；只剩一把能打时自动 ×2
		{"key": "fire_interval", "label": "★ 每发间隔（双枪；单把×2）", "type": "num", "min": 0.08, "max": 3.0, "step": 0.02, "group": G_SHOT},
		{"key": "shot_damage", "label": "★ 每发伤害", "type": "num", "min": 0.0, "max": 120.0, "step": 0.1, "group": G_SHOT},
		{"key": "bullet_speed", "label": "弹速", "type": "num", "min": 120.0, "max": 3000.0, "step": 20.0, "group": G_SHOT},
		{"key": "fire_range", "label": "索敌距离", "type": "num", "min": 60.0, "max": 2000.0, "step": 20.0, "group": G_SHOT},
		# 0 = 不限 = 一帧就转到位（等于没有转身时间）。步长给 5，随手就能调到 90/180/360
		{"key": "turn_speed", "label": "★ 转身角速度（°/秒，0=瞬间）", "type": "num", "min": 0.0, "max": 1440.0, "step": 5.0, "group": G_SHOT},
		{"key": "bullet_radius", "label": "弹丸粗细", "type": "num", "min": 1.0, "max": 40.0, "step": 1.0, "group": G_SHOT},
		{"key": "dual", "label": "双持（两把枪左右轮流）", "type": "bool", "group": G_GUN},
		{"key": "gun_scale", "label": "枪身长短", "type": "num", "min": 0.6, "max": 3.6, "step": 0.05, "group": G_GUN},
		{"key": "gun_fat", "label": "枪身粗细（1 = 资产原比例）", "type": "num", "min": 0.6, "max": 3.0, "step": 0.05, "group": G_GUN},
		{"key": "gun_splay", "label": "双枪外张角", "type": "num", "min": 0.0, "max": 30.0, "step": 0.5, "group": G_GUN},
		{"key": "spread_deg", "label": "散布角度", "type": "num", "min": 0.0, "max": 30.0, "step": 0.2, "group": G_GUN},
		{"key": "mag_size", "label": "★ 每把弹容", "type": "num", "min": 1.0, "max": 200.0, "step": 1.0, "group": G_GUN},
		{"key": "reload_time", "label": "★ 换弹时间（秒）", "type": "num", "min": 0.2, "max": 6.0, "step": 0.1, "group": G_GUN},
		{"key": "cannon_chance", "label": "★ 手炮概率", "type": "num", "min": 0.0, "max": 1.0, "step": 0.01, "group": G_CANNON},
		{"key": "cannon_damage", "label": "手炮直击伤害", "type": "num", "min": 0.0, "max": 400.0, "step": 0.5, "group": G_CANNON},
		{"key": "brittle_amp", "label": "脆弱 受伤倍率（1.2 = 多挨 20%）", "type": "num", "min": 1.0, "max": 3.0, "step": 0.05, "group": G_CANNON},
		{"key": "brittle_dur", "label": "脆弱 持续秒数", "type": "num", "min": 0.5, "max": 20.0, "step": 0.5, "group": G_CANNON},
		{"key": "blast_radius", "label": "爆炸范围", "type": "num", "min": 20.0, "max": 500.0, "step": 10.0, "group": G_CANNON},
		{"key": "blast_damage", "label": "爆炸伤害", "type": "num", "min": 0.0, "max": 200.0, "step": 1.0, "group": G_CANNON},
		{"key": "frag_count", "label": "破片数量", "type": "num", "min": 0.0, "max": 30.0, "step": 1.0, "group": G_CANNON},
		{"key": "frag_damage", "label": "每片破片伤害", "type": "num", "min": 0.0, "max": 60.0, "step": 0.5, "group": G_CANNON},
		{"key": "recoil_kick", "label": "后坐位移", "type": "num", "min": 0.0, "max": 3.0, "step": 0.05, "group": G_LOOK},
		{"key": "fx_scale", "label": "枪火大小", "type": "num", "min": 0.3, "max": 3.0, "step": 0.05, "group": G_LOOK},
		{"key": "fx_on", "label": "枪火 / 硝烟 / 火星 / 抛壳", "type": "bool", "group": G_LOOK},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  每帧
# ═══════════════════════════════════════════════════════════════
func update(dt: float) -> void:
	super.update(dt)
	for i in 2:
		_recoil[i] += dt
		_flash[i] = (_flash[i] + dt) if _flash[i] >= 0.0 else -1.0
		_smoke[i] = (_smoke[i] + dt) if _smoke[i] >= 0.0 else -1.0
	_tick_reload(dt)
	_tick_fx(dt)
	_update_pellets(dt)
	_update_blasts(dt)
	if not alive:
		return

	# 选目标（近 + 转得少 综合评分），再按角速度上限转过去
	_target = _pick_target()
	if _target != null:
		_turn_to(_target.pos - pos, dt)

	# ⚠ 封技期间 _cd 原地冻住（用户 2026-12-03），不再偷偷往下读
	if not skill_blocked():
		_cd -= dt * rate_mult()
	if _cd > 0.0 or skill_blocked() or captured_by != null:
		return
	if _target == null:
		return                                   # 没目标就攒着，别空放

	# 还没转到位就不扣扳机 —— 这就是「不能立刻 180° 锁头」的落点。
	# ⚠ 别把这一步挪到 _turn_to 之前：那样转身变成纯装饰，子弹照样瞬间命中
	var da: float = absf(angle_difference(_aim.angle(), (_target.pos - pos).angle()))
	if da > AIM_TOLERANCE:
		return

	_fire()


# 按 turn_speed 往 goal 方向转，一帧最多转 turn_speed*dt 度。
# turn_speed <= 0 当作「不限」= 老行为（一帧到位）
func _turn_to(goal: Vector2, dt: float) -> void:
	if goal.length_squared() < 0.0001:
		return
	var want: float = goal.angle()
	var cur: float = _aim.angle()
	var diff: float = angle_difference(cur, want)     # (-PI, PI]，最短的那一边
	if turn_speed <= 0.0:
		_aim = Vector2(cos(want), sin(want))
		return
	var step: float = deg_to_rad(turn_speed) * dt
	if absf(diff) <= step:
		_aim = Vector2(cos(want), sin(want))          # 这一帧刚好够转到位
	else:
		var na: float = cur + signf(diff) * step
		_aim = Vector2(cos(na), sin(na))


# 换弹推进：走满 reload_time 就补满这一把。两把各算各的
func _tick_reload(dt: float) -> void:
	for i in 2:
		if _reload[i] < 0.0:
			continue
		_reload[i] += dt
		if _reload[i] >= maxf(reload_time, 0.05):
			_reload[i] = -1.0
			_ammo[i] = maxi(mag_size, 1)


func _can_shoot(i: int) -> bool:
	return _ammo[i] > 0 and _reload[i] < 0.0


# 轮到哪把枪。轮空（在换弹）就换另一把顶上 —— 这样两把枪是错开换弹的，
# 不会出现"两把一起空、一起等"的死时间
func _ready_hand() -> int:
	if _can_shoot(_side):
		return _side
	if dual and _can_shoot(1 - _side):
		return 1 - _side
	return -1


func _start_reload(i: int) -> void:
	_reload[i] = 0.0
	_flash[i] = -1.0
	_smoke[i] = -1.0
	# 换弹音效：素材还没给，缺文件时 play_sfx 会静默跳过，不会报错
	_play_sfx("johnny_reload", -6.0)


func interrupt_skill() -> void:
	_cd = maxf(_cd, 0.12)
	pellets.clear()


# 索敌：不再只挑最近的，按「距离 + 还要转多少」综合评分，分低的赢。
#   距离归一到 0..1（占 W_DIST），转角归一到 0..1（占 W_ANG）：
#   正前方 400px 打 0.13，正后方 200px 打 0.415 → 选正前方那个，不选背后贴脸的。
# 加粘性：当前目标只要没被甩开太多就继续锁，否则两个分数接近的敌人会让它
#   左右来回「抽风式」转身，永远转不到位也永远开不了枪
func _pick_target():
	if world == null:
		return null
	var rng: float = maxf(fire_range, 1.0)
	var best = null
	var best_s: float = INF
	# ⚠ 索敌一律遍历 world.balls：毛猴（附属实体）特性跟正常球一样，只是没有技能
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		var d: float = pos.distance_to(b.pos)
		if d > rng:
			continue
		var s: float = _target_score(b, d, rng)
		if s < best_s:
			best = b
			best_s = s
	# 粘住老目标（is_instance_valid：球被移出场景后引用会变成野指针）
	if _target != null and _target != best and is_instance_valid(_target) \
			and not _target.is_gone() and not is_ally(_target):
		var dc: float = pos.distance_to(_target.pos)
		if dc <= rng and _target_score(_target, dc, rng) <= best_s + TARGET_STICKY:
			return _target
	return best


func _target_score(b, d: float, rng: float) -> float:
	var dv: Vector2 = b.pos - pos
	var da: float = absf(angle_difference(_aim.angle(), dv.angle())) / PI
	return (d / rng) * W_DIST + da * W_ANG


# ⚠ 双持是「左右轮流」，不是一起射（用户 2026-11-11 明确）：
#   两把枪同时开只有一声闷响、后坐也对不上，节奏感全没了。
#   每发一次 _shot，_side 在 0/1 之间交替；某把在换弹就自动跳到另一把
#
# ⚠ fire_interval 的口径 = 【双持交替时】相邻两发的间隔（也就是你耳朵听到的节奏）。
#   只剩一把能打（另一把在换弹 / 没子弹 / dual=false）时**间隔翻倍**，射速减半
#   —— 这样"双枪射速是单枪的两倍"成立，而且双枪的手感跟你调惯的那个数一模一样。
#   ⚠ 别反过来做（把 fire_interval 当"每把枪的周期"、双枪时砍半）：那样双枪会变成
#     0.1 秒一发，听起来就是无间断连射，用户 2026-11-11 当场就叫停了
func _fire() -> void:
	var i: int = _ready_hand()
	if i < 0:
		return                                   # 两把都在换弹：这帧不打，也不吃冷却
	# ⚠ 要在 _shot 之前判：_shot 会扣弹，打完这一发再问"另一把还能不能打"
	#   会误判成"打空了"（其实是这一把刚打完）
	var both: bool = dual and _can_shoot(1 - i)
	var gap: float = fire_interval
	if not both:
		gap *= 2.0                               # 只剩一把：慢一半
	# ⚠ 用「累加余数」而不是直接赋值：一帧只有 1/60 = 0.0167 秒，0.2 秒的间隔
	#   要等满 13 帧（0.216 秒）才 <= 0。直接赋值长期会整体偏慢、还带抖动，
	#   把多等的那一帧还给下一发，节奏才跟你填的数一致
	#
	# ⚠⚠ `_cd` 在【不开火】的时候是会被一直往下减的：两把枪都在换弹的 3 秒里，
	#   update 每帧 `_cd -= dt` 会把它减到 -3 左右。这时如果只做 `minf(_cd, 0) + gap`，
	#   -3 + 0.2 = -2.8 还是负数 → 每帧都能再开一枪，6 发弹夹在 3 帧内倾泻光。
	#   这就是用户报的"一梭子一次性射完"（2026-11-11）。
	#   所以：欠得比一个 gap 还多，就直接当"刚打完"从满间隔重新起算
	_cd += maxf(gap, 0.02)
	if _cd < 0.0:
		_cd = maxf(gap, 0.02)
	_shot(i)
	_side = (0 if i == 1 else 1) if dual else 0


# 第 i 只手开一枪
func _shot(i: int) -> void:
	if skill_blocked() or captured_by != null:
		return
	_recoil[i] = 0.0
	_flash[i] = 0.0
	_smoke[i] = 0.0
	note_skill_cast()

	var mz: Vector2 = _muzzle_pos(i)
	# ⚠ 子弹从【枪口】往【目标】飞，不是从球心出发：
	#   枪挂在球两侧，两把枪的枪口各偏出 1.34 个半径，照着球心方向平飞会整体擦过去
	#   （实测在 4 米外就 0 命中）。所以在这里按"枪口 → 目标"重新算一次收敛角
	var spawn: Vector2 = mz
	var base_v: Vector2 = _aim
	var tv: Vector2 = _target.pos - pos if _target != null else Vector2.ZERO
	# ⚠ 贴脸：枪比手臂长，枪口（离球心 ~180px）已经顶到对手身后了，
	#   子弹从枪口生成会落在对手背后、一直飞走 —— 越近越打不中。近身改从球皮出膛
	if _target != null and tv.length() < pos.distance_to(mz):
		spawn = pos + tv.normalized() * (radius + maxf(bullet_radius, 1.0))
	if _target != null:
		var dv: Vector2 = _target.pos - spawn
		if dv.length_squared() > 1.0:
			base_v = dv.normalized()
	var base: float = base_v.angle()
	var spread: float = deg_to_rad(absf(spread_deg))
	var ang: float = base + (world.rng.randf_range(-spread, spread) if (spread > 0.0 and world != null) else 0.0)
	var dir := Vector2(cos(ang), sin(ang))

	# 这一发是不是手炮。用 world.rng 而不是 randf()：仿真要靠固定种子复现
	var is_cannon: bool = _roll_cannon()
	pellets.append({
		"pos": spawn, "dir": dir, "trav": 0.0, "ang": ang, "t": 0.0,
		"from": spawn, "hand": i,
		# axis = 【球心 → 目标】那条线。手炮贯穿之后要顺着它继续飞，
		# 不能顺着 dir：dir 是"从侧边枪口收敛到目标"的斜线，穿过去就是歪的
		"axis": _aim,
		"cannon": is_cannon, "pierced": false, "frag": false, "hits": [],
	})
	# 左右手各给一点点变调（0.97 / 1.05）+ 每发再抖 ±2%：两把枪听起来才是两把，
	# 否则同一段采样连播 = 一挺机枪。手炮再压低一点、加长一点，一听就不一样
	var pt: float = (1.05 if i == 1 else 0.97) * randf_range(0.98, 1.02)
	if is_cannon:
		pt *= 0.80
	_play_sfx("johnny_shot", (-3.0 if is_cannon else -4.0), pt)
	if fx_on:
		_spawn_debris(i, dir, mz)
		if is_cannon:
			_spawn_cannon_charge(i, dir, mz)

	# 打一发少一发；打空了当场开始换弹
	_ammo[i] -= 1
	if _ammo[i] <= 0:
		_ammo[i] = 0
		_start_reload(i)


# 掷一次手炮。概率满了就一定出，0 就永远不出（也方便自检里固定成必出/必不出）
func _roll_cannon() -> bool:
	var p: float = clampf(cannon_chance, 0.0, 1.0)
	if p <= 0.0:
		return false
	if p >= 1.0:
		return true
	if world != null:
		return world.rng.randf() < p
	return randf() < p


# 手炮出膛：比普通枪口焰更大的一团金火 + 一圈火星
func _spawn_cannon_charge(i: int, dir: Vector2, mz: Vector2) -> void:
	for _k in 10:
		_spark.append({
			"pos": mz,
			"vel": dir * randf_range(340.0, 860.0)
				+ dir.orthogonal() * randf_range(-420.0, 420.0),
			"t": 0.0, "life": randf_range(0.12, 0.30), "hot": true,
		})


func _muzzle_pos(i: int) -> Vector2:
	var k: float = _px_scale()
	var off := _hand_offset(i).rotated(_aim.angle())
	var pivot: Vector2 = pos + off + _aim * _kick(i)
	var along: float = (MUZZLE_PX.x - PIVOT_PX.x) * k
	# 枪口沿【枪身自己的朝向】走（含外张角），不然枪撇出去了、火光还留在正前方
	return pivot + Vector2(cos(_hand_ang(i)), sin(_hand_ang(i))) * along


# 两只手各自的朝向：瞄准角 ± 外张角，i=0 是下侧那把（往屏幕下方撇），i=1 上侧
func _hand_ang(i: int) -> float:
	var s: float = deg_to_rad(clampf(absf(gun_splay), 0.0, 40.0))
	return _aim.angle() + (s if i == 0 else -s)


# 两把枪挂在球的左右两侧偏前（用户 2026-11-11：离得再远一点、靠两侧靠前）
#   x：握把位置沿瞄准方向前移 —— 枪身大部分探到球前面去，球体不挡枪
#   y：上下各 1.34 个半径，两个握把都落在球的轮廓【外面】
func _hand_offset(i: int) -> Vector2:
	var sep: float = radius * 1.34
	return Vector2(radius * 0.52, sep) if i == 0 else Vector2(radius * 0.52, -sep)


# 开火后枪身整体后移（用户 2026-11-11：不要靠球位移表现，要枪自己往后顿）
# 阻尼弹簧：0 秒瞬间退到 -A，之后回弹并轻微过冲一下才稳住 —— 有"顿"、有回弹才对
func _kick(i: int) -> float:
	var t: float = _recoil[i]
	if t >= 0.5:
		return 0.0
	var a: float = radius * 0.95 * recoil_kick
	return -a * exp(-t * 7.0) * cos(t * 14.0)


func _px_scale() -> float:
	return (radius * 2.3 * gun_scale) / GUN_W


# ═══════════════════════════════════════════════════════════════
#  子弹
# ═══════════════════════════════════════════════════════════════
# 三种弹共用这一套推进：普通弹 / 手炮弹 / 破片。
# 差别只在速度、粗细、能飞多远、打中之后干什么
func _update_pellets(dt: float) -> void:
	var keep: Array = []
	for p in pellets:
		p["t"] = float(p["t"]) + dt
		var is_c: bool = bool(p["cannon"])
		var is_f: bool = bool(p["frag"])
		var speed: float = cannon_speed if is_c else (frag_speed if is_f else bullet_speed)
		var thick: float = cannon_radius if is_c else (frag_radius if is_f else bullet_radius)
		var reach: float = cannon_range if is_c else (frag_range if is_f else fire_range)
		speed = maxf(speed, 1.0)
		var seg_n: int = maxi(1, int(ceil(speed * dt / maxf(thick, 2.0))))
		var step: float = speed * dt / float(seg_n)
		var hit = null
		var boom := false
		var done := false
		for _k in seg_n:
			var prev: Vector2 = p["pos"]
			p["pos"] += p["dir"] * step
			p["trav"] += step

			# 屏障拦一发就没了（法战球的墙）。手炮穿透之后撞屏障算"撞墙"，照样炸
			if world != null and world.has_method("barrier_block") and world.barrier_block(prev, p["pos"]) != null:
				if is_c:
					boom = true
				done = true
				break

			# 场地边界：子弹打墙就没了，不能穿出去打场外（也不能飞出视口）
			if world != null and not world.ARENA.has_point(p["pos"]):
				if is_c:
					boom = true
				elif fx_on:
					_spark.append({"pos": prev, "vel": _aim * 120.0,
						"t": 0.0, "life": 0.12})
				done = true
				break

			hit = _hit_at(p["pos"], thick, p["hits"])
			if hit != null:
				if is_c and not bool(p["pierced"]):
					# 手炮第一人：吃全额 + 挂【脆弱】，然后【穿过去继续飞】。
					# ⚠ 乘数要在伤害【之后】挂：这一发本身不吃自己的脆弱，
					#   否则同一发手炮里的 1.2 倍会把直伤也算进去（口径会飘）
					if world.damage(hit, maxf(cannon_damage, 0.0), self):
						note_skill_hit()
					hit.add_brittle(brittle_amp, brittle_dur, self)
					p["hits"].append(hit)
					p["pierced"] = true
					# ⚠ 穿过之后把飞行方向扳回「球心 → 目标」那条轴线：
					#   dir 是从侧边枪口收敛到目标中心的斜线，照着它继续飞会歪出去，
					#   后面站的第二个人永远撞不上（实测直接飞过头）
					var ax: Vector2 = p.get("axis", p["dir"])
					if ax.length() > 0.001:
						p["dir"] = ax.normalized()
						p["ang"] = p["dir"].angle()
					hit = null
					continue
				if is_c:
					# 已经穿过一个了，再撞到第二个人 → 当场炸
					boom = true
					done = true
					break
				done = true
				break

			if float(p["trav"]) >= reach:
				# 手炮飞完射程还挂着"已穿透" → 也算哑火，不炸（没撞上任何东西）
				done = true
				break
		if boom:
			_blast(p["pos"])
		if hit != null:
			var dmg: float = frag_damage if is_f else (cannon_damage if is_c else shot_damage)
			if world.damage(hit, maxf(dmg, 0.0), self):
				note_skill_hit()
		if not done:
			keep.append(p)
	pellets = keep


func _hit_at(at: Vector2, thick: float = -1.0, skip: Array = []):
	if world == null:
		return null
	var r: float = maxf(bullet_radius, 1.0) if thick < 0.0 else maxf(thick, 1.0)
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		if b in skip:
			continue          # 手炮已经穿过它了，别在原地又打一次
		if at.distance_to(b.pos) <= b.hit_radius() + r:
			return b
	return null


# 给法战球格挡用：pellets 的 pos/dir 键名跟基类 ammo_list() 约定一致，用默认实现即可
func ammo_list() -> Array:
	var out: Array = []
	for i in pellets.size():
		out.append({
			"pos": pellets[i]["pos"], "vel": pellets[i]["dir"],
			"kind": "子弹", "id": i,
		})
	return out


# ═══════════════════════════════════════════════════════════════
#  爆炸
# ═══════════════════════════════════════════════════════════════
# 手炮贯穿之后的落点炸开：范围内每人一份 + 四散破片
func _blast(at: Vector2) -> void:
	blasts.append({"p": at, "t": 0.0, "seed": randf()})
	if world == null:
		return

	# ① 范围伤害
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		if at.distance_to(b.pos) <= blast_radius + b.hit_radius():
			if world.damage(b, maxf(blast_damage, 0.0), self):
				note_skill_hit()

	# ② 破片：角度均匀铺开再抖一下，别真的等角分布（等角看着像烟花）
	var n: int = maxi(0, int(frag_count))
	for k in n:
		var a: float = TAU * float(k) / float(maxi(n, 1)) + randf_range(-0.45, 0.45)
		var d := Vector2(cos(a), sin(a))
		pellets.append({
			"pos": at + d * radius * 0.4, "dir": d, "trav": 0.0, "ang": a, "t": 0.0,
			"from": at, "hand": -1,
			"cannon": false, "pierced": false, "frag": true, "hits": [],
		})

	if fx_on:
		for _k in 14:
			var a2: float = randf() * TAU
			_spark.append({
				"pos": at, "vel": Vector2(cos(a2), sin(a2)) * randf_range(240.0, 780.0),
				"t": 0.0, "life": randf_range(0.15, 0.38), "hot": true,
			})
	_play_cannon_boom()


# 爆炸音：暂时借曼巴那一下的肘击音压低变调（用户还没给爆炸素材）
func _play_cannon_boom() -> void:
	_play_sfx("johnny_boom", -3.0, randf_range(0.86, 0.96))


func _update_blasts(dt: float) -> void:
	if blasts.is_empty():
		return
	var keep: Array = []
	for b in blasts:
		b["t"] = float(b["t"]) + dt
		if float(b["t"]) < BLAST_LIFE:
			keep.append(b)
	blasts = keep


# ═══════════════════════════════════════════════════════════════
#  枪火 / 抛壳 / 火星
# ═══════════════════════════════════════════════════════════════
func _spawn_debris(i: int, dir: Vector2, mz: Vector2) -> void:
	# 抛壳：往枪身右侧甩出去（俯视，弹壳都是横着飞的）
	var side: Vector2 = dir.orthogonal() * (-1.0 if i == 0 else 1.0)
	_case.append({
		"pos": mz - dir * radius * 0.7,
		"vel": side * randf_range(160.0, 240.0) - dir * randf_range(20.0, 70.0),
		"rot": randf() * TAU, "spin": randf_range(-14.0, 14.0),
		"t": 0.0, "life": randf_range(0.55, 0.8),
	})
	for _k in 5:
		_spark.append({
			"pos": mz,
			"vel": dir * randf_range(300.0, 760.0)
				+ dir.orthogonal() * randf_range(-380.0, 380.0),
			"t": 0.0, "life": randf_range(0.10, 0.24), "hot": false,
		})


func _tick_fx(dt: float) -> void:
	var ck: Array = []
	for c in _case:
		c["t"] += dt
		if c["t"] >= c["life"]:
			continue
		c["pos"] += c["vel"] * dt
		c["vel"] *= exp(-4.0 * dt)
		c["rot"] += c["spin"] * dt
		ck.append(c)
	_case = ck

	var sk: Array = []
	for s in _spark:
		s["t"] += dt
		if s["t"] >= s["life"]:
			continue
		s["pos"] += s["vel"] * dt
		s["vel"] *= exp(-9.0 * dt)
		sk.append(s)
	_spark = sk


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════
func has_custom_body() -> bool:
	# 球身改成一顶牛仔帽（贴图），交给 draw_extra 自己画。
	# ⚠ 一旦返回 true，main 就不画那圈实心圆和【受击闪白】了，得在 _draw_body 里补
	return _body_tex != null


# 球身：帽子按 2r × 2r 贴，帽檐正好贴满碰撞圆（抠图时已经拉成正方形，
# 纵向拉伸 9%，肉眼看不出来）。多转 180°：图上左边是帽子的正前方
func _draw_body(ci: CanvasItem) -> void:
	if _body_tex == null:
		# 贴图丢了也别变成隐形球
		ci.draw_circle(pos, radius, color)
		return
	var wo: Vector2 = world.world_off
	var wz: float = world.world_zoom
	var d: float = radius * 2.0
	var rc := Rect2(-Vector2(d, d) * 0.5, Vector2(d, d))
	ci.draw_set_transform(wo + pos * wz, _aim.angle() + PI, Vector2(wz, wz))
	ci.draw_texture_rect(_body_tex, rc, false, Color(1, 1, 1, 1))
	# 受击闪白：用同一张图叠一层白，闪的是帽子的轮廓，不是一个白圆
	if flash > 0.02:
		ci.draw_texture_rect(_body_tex, rc, false, Color(1, 1, 1, minf(flash * 0.55, 0.85)))
	ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))


func draw_extra(ci: CanvasItem, _font: Font) -> void:
	# ⚠ 图标里优先看 icon_mode：名单行/参数页身份卡拿的是【名单里的真实例】，
	#   它们的 world 不是 null —— 只判 world == null 会走进战场分支，
	#   按世界坐标偏移画到格子外，图标就成了空白（2026-12-28 用户报的）
	if icon_mode or world == null:
		_draw_icon(ci)          # 球库 / 图鉴图标：不转，一把枪横在球身上
		return
	_draw_battle(ci)


# 图标：帽子打底 + 一把枪横放，枪长压在球径内，不然会被裁掉
func _draw_icon(ci: CanvasItem) -> void:
	var d: float = radius * 2.0
	if _body_tex != null:
		ci.draw_texture_rect(_body_tex,
			Rect2(pos - Vector2(d, d) * 0.5, Vector2(d, d)), false, Color(1, 1, 1, 1))
	elif radius > 0.0:
		ci.draw_circle(pos, radius, color)
	if _gun_tex.is_empty() or _gun_tex[0] == null:
		return
	var tex: Texture2D = _gun_tex[0]
	var k: float = (radius * 1.9) / GUN_W
	var sz := Vector2(GUN_W, GUN_H) * k
	sz.y *= 2.2
	var tl: Vector2 = pos - Vector2(PIVOT_PX.x * k, PIVOT_PX.y * k * 2.2) - Vector2(radius * 0.35, 0.0)
	ci.draw_texture_rect(tex, Rect2(tl, sz), false, Color(1, 1, 1, 1))


func _draw_battle(ci: CanvasItem) -> void:
	# ① 球身：帽子（必须第一个画，子弹和枪都盖在它上面）
	_draw_body(ci)
	if _gun_tex.is_empty():
		return
	var wo: Vector2 = world.world_off
	var wz: float = world.world_zoom
	var k: float = _px_scale()
	var ang: float = _aim.angle()

	# ② 子弹：三种弹画法不同 —— 普通弹细亮条、破片小橙点、手炮是一团带尾焰的金火
	for p in pellets:
		var d: Vector2 = p["dir"]
		if bool(p["cannon"]):
			var tail: Vector2 = p["pos"] - d * 58.0
			ci.draw_line(tail, p["pos"], Color(1.0, 0.52, 0.14, 0.40), 13.0)
			ci.draw_line(tail, p["pos"], Color(1.0, 0.88, 0.56, 0.80), 4.5)
			var ft3: Texture2D = _fire_tex if _fire_tex != null else _glow_tex
			if ft3 != null:
				var gs: float = radius * 2.4 * fx_scale
				ci.draw_set_transform(wo + p["pos"] * wz, 0.0, Vector2(wz, wz))
				ci.draw_texture_rect(ft3,
					Rect2(Vector2(-gs, -gs) * 0.5, Vector2(gs, gs)), false,
					Color(1.0, 0.55, 0.13, 0.62))
				var gs2: float = gs * 0.52
				ci.draw_texture_rect(ft3,
					Rect2(Vector2(-gs2, -gs2) * 0.5, Vector2(gs2, gs2)), false,
					Color(1.0, 0.92, 0.66, 0.95))
				ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))
			ci.draw_circle(p["pos"], 4.5, Color(1.0, 1.0, 0.96, 1.0))
			continue
		if bool(p["frag"]):
			ci.draw_line(p["pos"] - d * 11.0, p["pos"], Color(1.0, 0.66, 0.34, 0.55), 2.0)
			ci.draw_circle(p["pos"], 3.2, Color(1.0, 0.80, 0.46, 0.95))
			continue
		var tail2: Vector2 = p["pos"] - d * 22.0
		ci.draw_line(tail2, p["pos"], Color(1.0, 0.86, 0.55, 0.55), 3.0)
		ci.draw_circle(p["pos"], 3.0, Color(1.0, 0.95, 0.78, 0.95))

	# ③ 枪：两把，各自的握把贴在球面两侧，枪口指向目标（各往外撇 gun_splay 度）
	#    换弹的那把整把压暗，枪口再挂一圈进度环 —— 一眼看出"这把在装弹"
	for i in 2:
		var tex: Texture2D = _gun_tex[_recoil_index(i)]
		if tex == null:
			continue
		var ha: float = _hand_ang(i)
		var at: Vector2 = pos + _hand_offset(i).rotated(ang) + Vector2(cos(ang), sin(ang)) * _kick(i)
		var tint: Color = Color(1, 1, 1, 0.42) if _reload[i] >= 0.0 else Color(1, 1, 1, 1)
		ci.draw_set_transform(wo + at * wz, ha, Vector2(wz, wz * gun_fat))
		ci.draw_texture_rect(tex, Rect2(-PIVOT_PX * k, Vector2(GUN_W, GUN_H) * k), false, tint)
		ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))

	# ③' 换弹进度：枪管外侧一排小格，一格一格点亮（像在往弹巢里塞子弹）
	#    ⚠ 别在握把上套圆环：握把正好在球边上，会和球名 / 队伍环糊成一团
	#    ⚠ 也别画成贴在枪管上的细条：枪身本来就有 30px 宽，细条会被枪盖掉
	for i in 2:
		if _reload[i] < 0.0:
			continue
		var rp: float = clampf(_reload[i] / maxf(reload_time, 0.05), 0.0, 1.0)
		var ha2: float = _hand_ang(i)
		var dv2 := Vector2(cos(ha2), sin(ha2))
		var pv2: Vector2 = dv2.orthogonal() * radius * 0.48 * (-1.0 if i == 0 else 1.0)
		var base2: Vector2 = pos + _hand_offset(i).rotated(ang) + pv2 - dv2 * radius * 0.20
		var seg: int = 6
		var gap: float = radius * 0.40
		for k2 in seg:
			var cp: Vector2 = base2 + dv2 * gap * float(k2)
			var lit: bool = rp > float(k2) / float(seg)
			ci.draw_circle(cp, radius * 0.11, Color(0.05, 0.06, 0.09, 0.75))
			if lit:
				ci.draw_circle(cp, radius * 0.085, Color(1.0, 0.86, 0.48, 0.98))

	if not fx_on:
		return

	# ④ 枪口焰：只在开火后 ~110ms 内，三帧轮播（资产包：低于 2 帧看不见，超过 130ms 像在喷火）
	for i in 2:
		var ft: float = _flash[i]
		if ft < 0.0 or ft > 0.11:
			continue
		var fi: int = 0 if ft < 0.025 else (1 if ft < 0.06 else 2)
		var tex: Texture2D = _flash_tex[fi]
		if tex == null:
			continue
		var mz: Vector2 = _muzzle_pos(i)
		# 焰体高度直接挂在球径上（用户：原来的太小了，火光要炸开才看得见）
		var fh: float = radius * 2.3 * gun_scale * 0.95 * fx_scale
		var fw: float = fh * (420.0 / 260.0)
		var fade: float = 1.0 - ft / 0.11

		# 焰心先在枪口铺一层暖光，不然贴图边缘是透明的，看着像是浮在空中
		if _glow_tex != null:
			var gs: float = fh * 1.05
			ci.draw_set_transform(wo + mz * wz, 0.0, Vector2(wz, wz))
			ci.draw_texture_rect(_glow_tex,
				Rect2(Vector2(-gs, -gs) * 0.5, Vector2(gs, gs)), false,
				Color(1.0, 0.66, 0.26, 0.85 * fade))
			ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))

		var an: Vector2 = FLASH_ANCHOR[fi]
		ci.draw_set_transform(wo + mz * wz, _hand_ang(i), Vector2(wz, wz))
		ci.draw_texture_rect(tex, Rect2(-Vector2(fw, fh) * an, Vector2(fw, fh)),
			false, Color(1, 1, 1, 0.95 * fade + 0.05))
		ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))

		# 硝烟：比枪口焰晚一点起，慢慢飘大、淡掉
		var st: float = _smoke[i]
		if st >= 0.0 and st < 0.36 and not _smoke_tex.is_empty() and _smoke_tex[i] != null:
			var r: float = lerpf(0.7, 1.7, clampf(st / 0.36, 0.0, 1.0))
			var sh: float = radius * 2.0 * r * fx_scale
			ci.draw_set_transform(wo + (mz + _aim * radius * 0.45) * wz, _hand_ang(i),
				Vector2(wz, wz))
			ci.draw_texture_rect(_smoke_tex[i],
				Rect2(Vector2(-sh, -sh) * 0.5, Vector2(sh, sh)), false,
				Color(1, 1, 1, 0.34 * (1.0 - st / 0.36)))
			ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))

	# ⑤ 火星（手炮 / 爆炸崩出来的是"hot"，更亮更大一颗）
	for s in _spark:
		var k2: float = 1.0 - float(s["t"]) / float(s["life"])
		var hot: bool = bool(s.get("hot", false))
		var rr: float = (3.0 + 2.4 * k2) if hot else (2.0 + 1.6 * k2)
		var col: Color = Color(1.0, 0.93, 0.72, 0.95 * k2) if hot else Color(1.0, 0.82, 0.45, 0.9 * k2)
		ci.draw_circle(s["pos"], rr, col)

	# ⑤ 抛壳：一小段黄铜线，边飞边转
	for c in _case:
		var k3: float = 1.0 - float(c["t"]) / float(c["life"])
		var d2: Vector2 = Vector2(cos(c["rot"]), sin(c["rot"])) * 7.0
		ci.draw_line(c["pos"] - d2, c["pos"] + d2,
			Color(0.93, 0.76, 0.34, 0.95 * k3), 3.0)

	# ⑥ 爆炸：三层暖光叠出来的火球 + 一道冲击环
	#    ⚠ 两个坑都踩过了：
	#      ① 别拿枪口焰贴图当爆炸 —— 那张是"朝右喷的火舌"，放大就是一根大喇叭
	#      ② 别拿硝烟贴图染色当火球 —— 硝烟本身是深灰（平均亮度 0.27），
	#        乘上橙色只会得到一团脏褐色，怎么调都不"烫"
	#    能信的只有自己烘的软圆 `_glow_tex`（白色、铺满整张图），靠三层大小/颜色叠出火
	for bl in blasts:
		var bt: float = clampf(float(bl["t"]) / BLAST_LIFE, 0.0, 1.0)
		var bp: Vector2 = bl["p"]
		var fade2: float = 1.0 - bt
		var grow: float = clampf(bt / 0.22, 0.0, 1.0)      # 0→1 涨到满（要快，才像"炸"）
		# 直径：涨满时略大于爆炸范围（火往外溢一点才对）
		var size: float = blast_radius * 2.0 * (0.60 + 0.55 * grow) * fx_scale

		ci.draw_set_transform(wo + bp * wz, 0.0, Vector2(wz, wz))
		var ft2: Texture2D = _fire_tex if _fire_tex != null else _glow_tex
		if ft2 != null:
			ci.draw_texture_rect(ft2,
				Rect2(Vector2(-size, -size) * 0.5, Vector2(size, size)), false,
				Color(1.0, 0.36, 0.08, 0.80 * fade2))
			# 外沿再糊三团小的：光画一个正圆就是"太阳"，破一下轮廓才像炸开
			var sd: float = float(bl["seed"]) * TAU
			for kk in 3:
				var ao: float = sd + TAU * float(kk) / 3.0 + 0.5
				var off := Vector2(cos(ao), sin(ao)) * size * 0.28
				var s4: float = size * (0.44 + 0.10 * float(kk))
				ci.draw_texture_rect(ft2,
					Rect2(off - Vector2(s4, s4) * 0.5, Vector2(s4, s4)), false,
					Color(1.0, 0.48, 0.10, 0.55 * fade2))
			var s2: float = size * 0.66
			ci.draw_texture_rect(ft2,
				Rect2(Vector2(-s2, -s2) * 0.5, Vector2(s2, s2)), false,
				Color(1.0, 0.62, 0.16, 0.92 * fade2))
			var s3: float = size * 0.34
			ci.draw_texture_rect(ft2,
				Rect2(Vector2(-s3, -s3) * 0.5, Vector2(s3, s3)), false,
				Color(1.0, 0.94, 0.76, 0.95 * fade2 * fade2))
		ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))

		# 冲击环：一圈就够，多了像靶子
		var rt: float = clampf(bt * 1.25, 0.0, 1.0)
		var rad: float = blast_radius * (0.45 + 0.85 * rt)
		ci.draw_arc(bp, rad, 0.0, TAU, 64,
			Color(1.0, 0.80, 0.46, 0.60 * (1.0 - rt)), 2.0 + 3.0 * (1.0 - rt))


# 后坐序列：按开火后过了多久挑帧（0=p22 峰值 → 4=p00 回正）
func _recoil_index(i: int) -> int:
	var t: float = _recoil[i]
	for pair in RECOIL_STEPS:
		if t < float(pair[0]):
			return int(pair[1])
	return 0


func phase_text() -> String:
	if skill_blocked():
		return "禁技"
	if _target == null:
		return "待敌"
	if _reload[_side] >= 0.0:
		return "换弹 %.1fs" % maxf(maxf(reload_time, 0.05) - _reload[_side], 0.0)
	# 枪口还没转到目标身上：这段时间它是不开火的，得让玩家看得见
	if absf(angle_difference(_aim.angle(), (_target.pos - pos).angle())) > AIM_TOLERANCE:
		return "转身中"
	return "%d/%d" % [_ammo[_side], maxi(mag_size, 1)]


func codex_intro() -> String:
	return "兜里永远揣着两把左轮的球。它不撞人，站在远处把枪口抬起来，一下一下地敲你。"


func codex_points() -> Array:
	return [
		("自动索敌：双持左右轮流，每 %.2f 秒一发；只剩一把能打时降到每 %.2f 秒一发（射速减半）"
			% [fire_interval, fire_interval * 2.0]) if dual
			else ("自动索敌：单枪点射，每 %.2f 秒一发" % (fire_interval * 2.0)),
		"每把枪 %d 发，打空要花 %.1f 秒换弹（换弹的那把不开火，另一把照打）" % [mag_size, reload_time],
		"每发 %.0f 点伤害，子弹会被墙体挡住，也会被法战球的屏障拦下" % shot_damage,
		"每发有 %.0f%% 概率打出【手炮】：%.0f 点直击并贯穿一人，给他挂 %.1f 秒【脆弱】" % [
			cannon_chance * 100.0, cannon_damage, brittle_dur],
		"脆弱期间他挨的【任何伤害】都 ×%.2f（自己不掉血，是集火窗口，不是流血）" % brittle_amp,
		"贯穿之后再撞到墙或第二个人就炸：%.0f 范围 %.0f 伤，外加 %d 片 %.0f 伤的破片" % [
			blast_radius, blast_damage, int(frag_count), frag_damage],
		("转身有 %.0f°/秒 的上限：被人绕到背后要 %.2f 秒才转得过来，转到 ±%.0f° 内才开火" % [
			turn_speed, 180.0 / maxf(turn_speed, 1.0), rad_to_deg(AIM_TOLERANCE)]) if turn_speed > 0.0
			else "转身不限速：瞬间锁头（老手感）",
		"没有任何位移能力，被贴脸就只能硬吃",
	]
