extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  班尼球
#  · 每隔一段时间跳起来砸地，砸出一个留在地上的阵法。
#    阵法砸在哪儿就钉在哪儿，球走开了它也不动，到时间自己散掉
#  · 站在阵里的友方单位（含自己）：
#      - 每隔一段时间回一次血
#      - 打出去的伤害按比例加成
#    ⚠ 几个阵叠在一起就是几份效果，没有数量上限，只靠「存在多久」收场
#  · 另外每隔一段时间，从身上一颗一颗冒出火球，各自带弧线追锁定的那个敌人
#    ⚠ 砸地那一段动画里火球是停的，动画放完才接着放
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

# ── 可调参数
var sigil_first := 1.0        # 开局多久砸下第一个阵（秒）
var sigil_interval := 6.0     # 之后每隔几秒砸一个
var sigil_radius := 170.0     # 阵法半径
var sigil_life := 14.0        # 一个阵在地上留多久（秒）
var heal_interval := 1.0      # 阵里每隔几秒回一次血
var heal_amount := 3.0        # 每个阵每次回多少血（几个阵叠着就乘几份）
var buff := 0.25              # 每个阵给多少伤害加成（0.25 = +25%）
var buff_linger := 5.0        # 走出阵之后加成还能留几秒（0 = 一出去就断）
var slam_time := 0.55         # 砸地动画一共放多久（这段时间不放脉冲）
var pulse_interval := 2.5     # 火球 · 每隔几秒放一轮
var pulse_damage := 14.0      # 火球 · 每颗的伤害（一颗打中给一份）
var pulse_range := 240.0      # 火球 · 飞这么远还没打到人就散
var pulse_speed := 800.0      # 火球 · 飞多快
var missile_count := 5        # 火球 · 一轮放几颗
var missile_curve := 30.0     # 火球 · 出膛甩多少度（弹道弧度，0 = 直线）
var missile_size := 1.0       # 火球 · 贴图大小倍率

# ── 运行时状态
var sigil_t := 0.0            # 距离下一个阵还有多久
var heal_t := 0.0             # 距离下一次回血还有多久
var pulse_t := 0.0            # 距离下一道脉冲还有多久
var warm_done := false        # 开局那一下已经砸过了
var slam_t := -1.0            # 砸地动画进度，<0 = 没在砸
var face := Vector2.RIGHT     # 身前是哪个方向（跟着移动方向走）
var sigils: Array = []        # 留在地上的阵 {"p","r","t","seed"}
var bursts: Array = []        # 砸地那一下的冲击波 {"p","r","t","seed"}
var pulses: Array = []        # 回血时从阵心荡出去的一圈 {"p","r","t"}
var bolts: Array = []         # 飞在路上的火球 {"p","v","trav","ang","dmg","tgt","delay","sent","turn","hold","age"}
var booms: Array = []         # 火球炸开的那一炸 {"p","t","ang","fizzle"}
var flashes: Array = []       # 开火那一下枪口的脉冲光环 {"p","dir","t","seed"}
var recoil_t := 0.0           # 后坐还剩多久
var recoil_dir := Vector2.RIGHT  # 往哪边后坐（开火方向的反向）
var aim_tgt = null            # 这一帧锁住的敌人（索敌结果，只用于画蓄力）
# 加伤余韵：走出阵之后还留着的那份加成。键 = 球，值 = {"v": 加成值, "t": 还剩多久}
# ⚠ 每颗球一条，不是全局一个计时器 —— 各自出阵的时间不一样
var linger: Dictionary = {}

const SLAM_IMPACT := 0.62     # 动画走到百分之几的时候落地（前面那一段是在天上）
const HOP := 46.0             # 砸地前跳起来多高（纯视觉，碰撞位置一点不动）
const BURST_LIFE := 0.75      # 砸地冲击波多久散尽
const PULSE_LIFE := 0.70      # 回血那一圈多久散尽
const BOLT_R := 0.34          # 火球的命中半径 = 本体半径 × 这个

# ── 火球贴图（pixelfx 图集 arcane/002_arcane-missiles，已烘成火焰色）
#    ⚠ 原图是紫的，用色相旋转预先烘了一份 _fire.png 放旁边（紫 275° → 橙 25°）。
#      GDScript 里没法只对一段绘制做色相旋转（material 是挂在 CanvasItem 上的，
#      一挂就把这颗球所有的即时绘制全带进去），所以只能烘。
#    ⚠ 图集画的是「一簇小飞镖」，这里从第 23 帧里裁出最靠左上那一颗，当单颗火球用。
#    ⚠⚠ **裁剪区只取「主体光晕 + 亮核」，左边那几颗孤立的碎屑必须切掉**
#      （切之前裁剪区是 1236,362 44x40，把左下角几颗碎屑也带上了）。
#      missile_size 一放大，碎屑就变成一大片，5 颗叠一起糊成一坨，
#      玩家根本数不出打了几颗 —— 2026-10-31 用户投诉「命中前后火球样子数量不一致」。
#    ⚠⚠ **每颗火球都用这同一张图**，所以从出膛到命中大小完全一致。
const MSL_SHEET := "res://特效/sheets/arcane/002_arcane-missiles_fire.png"
const MSL_SX := 1254.0        # 裁剪区域左上角（图集绝对坐标）
const MSL_SY := 366.0
const MSL_W := 22.0
const MSL_H := 27.0
# ⚠⚠ 弹头锚点必须落在【亮核的亮度重心】上，不是「随便挑个尖」。
#   逐像素量出来的实心核心：包围盒 x[1254,1272] y[375,388]，
#   亮度重心 = 绝对 (1262.4, 381.8) → 裁剪区内 (8.4, 15.8)。
#   以前写的是 (19, 13) —— 那是核心的【右上角】，比重心往右偏了 10 个源像素。
#   后果：命中判定点（= 弹头锚点）落在白核右边，
#   爆炸按判定点炸 → 白亮的爆炸出现在火球白核【左边】，看着就是「炸歪了」。
#   现在锚点=重心，命中点、火球白核、爆炸白核三者落在同一个点上。
const MSL_HEAD := Vector2(8.5, 16.0)   # 弹头位置（亮核重心）—— 旋转支点、也是命中点
const MSL_TILT := -0.41       # 源图这颗自带的上偏（-23.5°），画的时候要补回来
const MSL_SCALE := 1.5        # 贴图放大（再乘上可调参数 missile_size）
const MSL_STAGGER := 0.055    # 一颗一颗冒出来的间隔（秒）
# ⚠⚠⚠ 这两个数必须用【同一个口径】量，否则命中那一瞬间的大小必然对不上。
#   这条路踩了整整三次，每次都是「口径」的问题，别再来第四次：
#
#   ① 整团实心框（MSL 18 / BOOM 148）      → s0 = 0.547  爆炸只有火球的 0.53 倍
#      用户：「火球撞上去唰地缩成一丁点再胀开」
#   ② 白核 PCA 长轴（MSL 18.7 / BOOM 48.7）→ s0 = 1.728  爆炸是火球的 1.69 倍
#      用户：「即将爆炸时的特效大小跟发射出来的不一样」← 就是这一版，太大了
#   ③ √可见面积 alpha>8（MSL 24.4 / BOOM 107.3） → s0 = 1.023
#      但那个 107.3 量的是 002 的「一整个场面」，混着火球拖尾，本身没意义
#   ④ ✅ √可见面积 alpha>96（MSL 13.7 / BOOM 52.8，007 帧9）→ s0 = 1.168
#
#   为什么 ①② 都不对：
#     · 火球的亮核几乎填满整个 22×27 裁剪区（593/594 = 99.8%），
#       所以「亮核长轴」≈「整个火球的尺寸」，勉强能当火球大小用。
#     · 但爆炸帧 24 的亮核只占 3.4%（397/11516），外面那一大团橙光是
#       【看得见的】却不在亮核口径里 —— 拿亮核当爆炸大小，等于只量了大象的牙。
#     · 纯几何上更硬的道理：火球是竖长的（22×27），爆炸帧24是横宽的（191×103），
#       形状差太远，「长轴对长轴」这种一维口径必然有一个方向对不上。
#
#   ✅ √可见面积（= 同面积圆的直径）是唯一自洽的：
#      对旋转免疫（转一圈面积不变）、对形状不敏感、只回答「占多大一块」——
#      而玩家嘴里说的「大小不一样」，说的正是「占多大一块」。
#      MSL_SOLID 13.7 = √188（22×27 裁剪区里 alpha>96 的像素）
#      BOOM_SOLID 66.4 = √4410（爆炸帧7 里 alpha>96 的像素）
#   ⚠⚠ 阈值必须是 alpha>96，不是 alpha>8：见下面 BOOM_SOLID 那段解释
#      （爆炸有一大片几乎透明的橙光，用 alpha>8 会把光晕全算进去，白核显得只有火球 1/3）。
#   量法：`_工具/量可见尺寸.py`（用 alpha 通道，不用亮度，因为亮度口径
#   会被「火球是纯白、爆炸是橙的」染色差异吃掉 —— 这也是踩过的坑）。
const MSL_SOLID := 13.7       # 火球可见部分的 √面积（源像素，alpha>96）
const MISSILE_TURN := 3.0     # 拐弯角速度（弧度/秒）—— 甩出去的那一下靠它收回来
const MISSILE_HOLD := 0.06    # 出膛后先甩这么久再开始拐回来（弧才甩得饱满）
const MISSILE_SPREAD := 2.1   # 差角超过这个（≈120°）就不追了 —— 硬追会绕大圈
# 爆炸段：**换了一张图**（arcane/007_mana-burst，同样烘成火焰橙）。
# ⚠⚠⚠ 为什么不能用 002 那一张的 24~38 帧当爆炸（2026-10-31 用户当场抓包）：
#   002 是一段「一簇火球飞过去、在右边炸开」的**完整场景**动画，
#   每一帧左边都挂着火球的拖尾 —— 帧 24 左边 2~3 条、帧 30 左边还有 1 条，
#   一路伸到爆心旁边。把整帧 240×116 当爆炸画，等于把火球残影一起放进去。
#   用户原话：「你爆炸别把特效的给混剪进来」「严肃怀疑你误把原素材作为爆炸这一定义了」
#   —— 他说得完全对，那根本不是一颗爆炸，是一整个场面。
#   量法见 `_工具/量爆炸裁剪.py`：帧24 以爆心为圆心 r≤60 内有 9151px，
#   圆外还有 2365px 是火球拖尾；裁 x≥118 之后左边仍然挂着残影，根本切不干净。
#
#   007 是同系列（arcane）的**单体爆炸**，每一格独立居中、圆形、零污染，
#   紫 275°→橙 25° 用 `_工具/烘爆炸色.py` 预烘成 007_mana-burst_fire.png。
const BOOM_SHEET := "res://特效/sheets/arcane/007_mana-burst_fire.png"
const BOOM_FW := 208.0        # 单帧 208×150（图集 1456×1200，7 列）
const BOOM_FH := 150.0
const BOOM_COLS := 7
# ⚠ 起始帧选 9 而不是 7（7 才是「爆发那一瞬」），是因为**帧 7 太散**：
#   帧7 的白核只占可见像素 2.9%（511/17428）—— 一大片淡橙光中间一点点白，
#   画出来玩家看着就是「爆炸没炸开、只有一点点亮」。
#   帧9 白核 1270px、占 8.7%（3 倍），而且是「圆环 + 大白玉」的完整造型，
#   一出现就是一颗像样的爆炸。跳掉帧 7~8 损失的那两帧「由小变大」不重要，
#   因为起始缩放本来就把帧 9 压到火球大小，视觉上依然是「砰一下铺开」。
const BOOM_F0 := 9
# 帧 32 之后只剩零星碎屑往上飘，留着会拖一秒钟，切掉。
# 7~32 共 26 帧，45fps → 0.58 秒，撞上去「啪」一下就散完，不糊屏。
const BOOM_F1 := 32
const BOOM_FPS := 45.0
# 爆心锚点 = 帧 7~13 白核质心的稳定值（实测 (103.5,95.2)/(103.4,94.9)/(103.2,94.7)…）。
# 这张图是单体居中的，不存在 002 那种「框中心 ≠ 视觉中心」的坑 —— 直接取质心。
const BOOM_AX := 103.5
const BOOM_AY := 95.0
# 爆炸可见部分的 √面积（源像素）—— 和 MSL_SOLID【同一个阈值 alpha>96】量的，两个一除才对。
# 52.8 = √2786（帧 9 里 alpha>96 的像素数）
# ⚠⚠ 为什么阈值从 alpha>8 提到 alpha>96：两个素材的「白/光晕比例」差 6 倍，用全透明口径对不齐。
#   火球：22×27=594 格里 593 格非透明，其中 106 格是白（占 18%）—— 一小块实光。
#   爆炸帧7：208×150=31200 格里 17428 格非透明，其中只有 511 格是白（2.9%）
#           —— 一大片淡橙光中间一点点白。
#   只按 alpha>8 对齐 → 爆炸白核只有火球的 1/3，看着像没炸开；
#   只按白核（alpha>200）对齐 → 爆炸整团要放大 2 倍，又成了用户骂过的「太大」。
#   折中取 alpha>96（≈38% 不透明，肉眼明确看得见的那一档）：
#     火球 √188 = 13.7   爆炸帧9 √2786 = 52.8
#     s0 = 13.7 × 1.5 × 3 ÷ 52.8 = 1.168 → 整团 61.7 世界像素，和火球(61.6)同口径对齐。
#   ⚠ 历史口径（全部作废，量的都是「一整个场面」或极端阈值）：
#     148 整团框 / 48.7 白核长轴 / 107.3 场面总面积 / 132（alpha>8 全口径）
const BOOM_SOLID := 52.8
# 爆炸最终比起始放大多少倍。
# ⚠ 这个值不能按「起始 × N 最好看」瞎定，得算：贴图自己是在变小的
#   （帧7 可见 √面积 132 → 帧32 只剩 61），缩放要涨得比它缩得快，画面上才是「炸开」。
#   取 2.0 时，起手跟火球一样大，中间胀到 1.4 倍左右，最后收着散掉 —— 就是「炸」的观感。
const BOOM_GROW := 2.0
# 打空的那一炸几乎不涨 —— 看得出是「飞到尽头闪一下就没了」，不是打中了
const BOOM_GROW_FIZZLE := 1.25
static var _msl_tex: Texture2D = null
static var _boom_tex: Texture2D = null

# ── 脉冲火的手感：先蓄一下（脉冲），再「嗖」地甩出去
const FLASH_LIFE := 0.26      # 枪口那圈脉冲光环多久散尽
const RECOIL_TIME := 0.18     # 后坐（本体往后一顿）多久回来
const RECOIL_MAX := 16.0      # 后坐幅度
const CHARGE_LEAD := 0.40     # 开火前多少秒开始亮起来

const JADE := Color("#63d6a4")
const GOLD := Color("#ffd479")
const CORE := Color("#fff6d8")
const FLAME := Color("#ff7a3c")


func _init() -> void:
	display_name = "班尼球"
	color = Color("#3f9c78")
	radius = 58.0
	hp = 95.0
	max_hp = 95.0
	mass = 70.0
	travel_speed = 380.0
	contact_damage = 2.0


func on_spawn() -> void:
	sigil_t = 0.0
	heal_t = 0.0
	pulse_t = 0.0
	warm_done = false
	slam_t = -1.0
	face = Vector2.RIGHT
	sigils.clear()
	bursts.clear()
	pulses.clear()
	bolts.clear()
	booms.clear()
	flashes.clear()
	recoil_t = 0.0
	recoil_dir = Vector2.RIGHT
	aim_tgt = null
	linger.clear()


func on_battle_reset() -> void:
	on_spawn()


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "sigil_first", "label": "阵法 · 开局多久砸第一个（秒）", "type": "num", "min": 0.0, "max": 60.0, "step": 0.5},
		{"key": "sigil_interval", "label": "阵法 · 之后每隔几秒砸一个", "type": "num", "min": 0.5, "max": 60.0, "step": 0.5},
		{"key": "sigil_radius", "label": "阵法 · 半径", "type": "num", "min": 40.0, "max": 600.0, "step": 1.0},
		{"key": "sigil_life", "label": "阵法 · 留在地上多久（秒）", "type": "num", "min": 1.0, "max": 600.0, "step": 0.5},
		{"key": "heal_interval", "label": "回血 · 每隔几秒一次", "type": "num", "min": 0.1, "max": 20.0, "step": 0.1},
		{"key": "heal_amount", "label": "回血 · 每个阵每次回多少", "type": "num", "min": 0.0, "max": 200.0, "step": 0.1},
		{"key": "buff", "label": "加伤 · 每个阵给多少（0.25=+25%）", "type": "num", "min": 0.0, "max": 2.0, "step": 0.05},
		{"key": "buff_linger", "label": "加伤 · 走出阵后还留几秒", "type": "num", "min": 0.0, "max": 30.0, "step": 0.5},
		{"key": "slam_time", "label": "砸地 · 动画多久（这段时间不放脉冲）", "type": "num", "min": 0.1, "max": 3.0, "step": 0.05},
		{"key": "pulse_interval", "label": "火球 · 每隔几秒放一轮", "type": "num", "min": 0.2, "max": 30.0, "step": 0.1},
		{"key": "pulse_damage", "label": "火球 · 每颗的伤害", "type": "num", "min": 0.0, "max": 400.0, "step": 0.5},
		{"key": "pulse_range", "label": "火球 · 射程", "type": "num", "min": 40.0, "max": 800.0, "step": 5.0},
		{"key": "pulse_speed", "label": "火球 · 飞行速度", "type": "num", "min": 100.0, "max": 2000.0, "step": 10.0},
		{"key": "missile_count", "label": "火球 · 一轮放几颗", "type": "num", "min": 1.0, "max": 16.0, "step": 1.0},
		{"key": "missile_curve", "label": "火球 · 出膛甩多少度（弹道弧度，0=直线）", "type": "num", "min": 0.0, "max": 80.0, "step": 1.0},
		{"key": "missile_size", "label": "火球 · 贴图大小倍率", "type": "num", "min": 0.3, "max": 4.0, "step": 0.05},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

# 被压制时收招：砸地停在半空（阵不会生成）、空中火球全收、地上已经铺开的阵一起散。
# 阵是「法阵 + 全队回血加伤」的，人钉住了阵还在奶，就等于没压住
func interrupt_skill() -> void:
	slam_t = -1.0
	bolts.clear()
	sigils.clear()
	linger.clear()          # 已经走出去还挂着加成的人，一起清掉
	aim_tgt = null
	pulse_t = 0.0


func update(dt: float) -> void:
	super.update(dt)
	_update_fx(dt)
	# 后坐的倒计时放在最外层：万一刚开火就进入砸地，也不能让它卡在那儿不回收
	recoil_t = maxf(0.0, recoil_t - dt)

	# 身前那个方向跟着移动方向走；停下不动就沿用最后一次的朝向
	if vel.length() > 1.0:
		face = vel.normalized()

	if not alive:
		# 球一死，它砸下的阵跟着散 —— 不然一具尸体还在给全队发加成和回血
		sigils.clear()
		bolts.clear()
		slam_t = -1.0
		# 余韵也别留：阵都散了，走出去的人凭什么还挂着它的加成
		linger.clear()
		return
	if world == null:
		return

	# 被压制：阵法节拍、砸地、脉冲火一条线全停，解封后从头走
	if skill_blocked():
		return
	if captured_by != null:
		# 被卷：已飞出的脉冲弹/正在砸地的动作/阵内回血照常；不再起新的砸地与脉冲火
		_apply_buff(dt)
		_slam_step(dt)
		_update_bolts(dt)
		heal_t += dt * rate_mult()
		var hi_c: float = maxf(heal_interval, 0.1)
		if heal_t >= hi_c:
			heal_t = maxf(0.0, heal_t - hi_c)
			_heal_tick()
		return

	var t: float = float(world.game_time)

	# ⚠ 加伤要在【这一帧自己动手之前】就先挂上：脉冲火是在本函数里打出去的，
	#   放在函数末尾写的话，自己射出去的第一发永远吃不到自己阵里的加成
	#   dt 是给「余韵」倒计时用的
	_apply_buff(dt)

	# ── 阵法节拍：开局先等 sigil_first，那一下就当场砸，之后按 sigil_interval 走
	if not warm_done:
		if t < maxf(sigil_first, 0.0):
			return
		warm_done = true
		sigil_t = 0.0
		_begin_slam()
	else:
		sigil_t += dt * rate_mult()
		var iv: float = maxf(sigil_interval, 0.5)
		if sigil_t >= iv:
			sigil_t = maxf(0.0, sigil_t - iv)
			_begin_slam()

	_slam_step(dt)

	# ── 脉冲火：砸地动画期间停手，动画一完接着走原来的节拍。
	#    ⚠ 有索敌：射程里一个敌人都没有就憋着不放（冷却压在满格上），
	#      等人一进射程那一刻「嗖」就出去 —— 不再对着空气瞎打
	if not slamming():
		# 每帧都刷一次索敌结果：蓄力那一圈光要靠它知道该朝哪边亮
		aim_tgt = _find_target()
		pulse_t += dt * rate_mult()
		var pi: float = maxf(pulse_interval, 0.2)
		if aim_tgt == null:
			# 场上一个活敌人都没有，冷却压在满格上，人一出现就打
			pulse_t = minf(pulse_t, pi)
		elif pulse_t >= pi:
			pulse_t = maxf(0.0, pulse_t - pi)
			_fire_pulse(aim_tgt)
	else:
		aim_tgt = null

	# ── 回血节拍
	heal_t += dt * rate_mult()
	var hi: float = maxf(heal_interval, 0.1)
	if heal_t >= hi:
		heal_t = maxf(0.0, heal_t - hi)
		_heal_tick()

	_update_bolts(dt)


func slamming() -> bool:
	return slam_t >= 0.0


# ═══════════════════════════════════════════════════════════════
#  砸地 → 成阵
# ═══════════════════════════════════════════════════════════════

func _begin_slam() -> void:
	# 一次只砸一个：上一次的动画还没放完就先把这次记下，等它放完再说
	if slamming():
		return
	slam_t = 0.0


func _slam_step(dt: float) -> void:
	if not slamming():
		return
	var tot: float = maxf(slam_time, 0.1)
	var impact_at: float = tot * SLAM_IMPACT
	var was: float = slam_t
	slam_t += dt
	# 落地那一刻才真正生成阵：位置取【落点】，不是起跳点
	if was < impact_at and slam_t >= impact_at:
		_land()
	if slam_t >= tot:
		slam_t = -1.0


func _land() -> void:
	var r: float = maxf(sigil_radius, 20.0)
	# ⚠ 这里不设数量上限：能同时存在几个，完全由「多久砸一个」和「阵留多久」自己决定
	sigils.append({"p": pos, "r": r, "t": 0.0, "seed": randf() * TAU})
	bursts.append({"p": pos, "r": r, "t": 0.0, "seed": randf() * TAU})


# ═══════════════════════════════════════════════════════════════
#  火球
# ═══════════════════════════════════════════════════════════════

# 一轮 = 从身上【一颗一颗】冒出 N 颗火球，都瞄着锁定的那个人。
#   ⚠ 每颗是独立的弹体：各自的出膛角度、各自的弧线、各自的命中判定。
#   ⚠ 每颗命中给一份 pulse_damage ——「一个球对应一个伤害」（用户 2026-10-31 原话）
#   ⚠ 每颗用同一张贴图，所以从出膛到命中大小完全一致
func _fire_pulse(tgt) -> void:
	if world == null:
		return

	# ── 索敌：不是照着脸朝的方向瞎打，是瞄着锁定的那个人打。
	#   还带一点提前量（按「飞过去要多久」把目标那一帧的位置算进来），
	#   不然高速球一跑就躲开了
	var aim: Vector2 = tgt.pos - pos
	var sp: float = maxf(pulse_speed, 60.0)
	var lead: float = aim.length() / sp
	aim = (tgt.pos + tgt.vel * lead) - pos
	if aim.length() < 0.001:
		aim = face
	aim = aim.normalized()

	face = aim
	recoil_t = RECOIL_TIME
	recoil_dir = aim
	flashes.append({"p": pos + aim * (radius + 4.0), "dir": aim, "t": 0.0,
		"seed": randf() * TAU})

	var n: int = clampi(int(round(missile_count)), 1, 16)
	var yaw: float = deg_to_rad(clampf(missile_curve, 0.0, 80.0))
	var phase: float = randf()
	for i in n:
		# ── 出膛偏角：分层采样，把 n 颗均匀摊在 [-1, 1] 上。
		#   第 i 颗固定在自己那格的【中心】，只留一点点抖动 ——
		#   要是让它在整个格子里乱跑，相邻两格的两颗可能正好撞在边界上，
		#   偏角就贴到几乎一样（实测过，最小间隔只剩 1° 出头）。
		var u: float = fposmod(phase + (float(i) + 0.5 + 0.2 * (randf() - 0.5))
			/ float(n), 1.0)
		var k: float = u * 2.0 - 1.0
		k = clampf(k, -1.0, 1.0)
		# 往两边推开，免得正好有一颗走直线（那就不叫弧了）
		var sgn: float = 1.0 if k >= 0.0 else -1.0
		k = sgn * (0.28 + 0.72 * absf(k))
		var d: Vector2 = aim.rotated(yaw * k)
		# 从球体边缘按【自己那个方向】冒出来 —— 看着像是从身上「噗」地弹出。
		# ⚠⚠ 出生点必须夹回场地内：球贴着墙的时候 pos + (radius+6) 会落到场外，
		#   而撞墙判定只看「火球头出没出界」—— 一出生就在外面 =
		#   刚冒头就自爆，玩家看到的是「火球在球身上炸了一下就没了」。
		var sp0: Vector2 = pos + d * (radius + 6.0)
		if world != null:
			var ar0: Rect2 = world.ARENA
			sp0 = Vector2(
				clampf(sp0.x, ar0.position.x + 2.0, ar0.position.x + ar0.size.x - 2.0),
				clampf(sp0.y, ar0.position.y + 2.0, ar0.position.y + ar0.size.y - 2.0))
		bolts.append({
			"p": sp0,
			"v": d * sp,
			"trav": 0.0,
			"ang": d.angle(),
			"dmg": maxf(pulse_damage, 0.0),
			"tgt": tgt,
			# 一颗一颗冒出来，别齐射（⚠ 这是【出膛】延迟，不是爆炸延迟）
			"delay": MSL_STAGGER * float(i + 1),
			"sent": false,
			# 每颗自己的转向率：光偏角不同还不够，弧的【弯法】也得不同
			"turn": MISSILE_TURN * randf_range(0.62, 1.38),
			# 每颗自己的「先甩一会儿」时长
			"hold": MISSILE_HOLD * randf_range(0.6, 1.4),
			"age": 0.0,
		})


# 索敌：全图最近的、活着的、不是队友的那个 —— 跟耄耋球的 _nearest() 一个口径。
# ⚠ 这里【不按射程过滤】。射程只决定这一发能飞多远，不管锁不锁得上：
#   要是按射程过滤，敌人一远就整个球都不动了，看着像死了。
#   够不着就是打空，那是「短射程」本来就该付的代价。
func _find_target():
	if world == null:
		return null
	# 被海皇的戟钉住时：第一目标就是那把戟（优先索敌，见 ball_base.pin_foe）
	var pf = pin_foe()
	if pf != null:
		return pf
	var best = null
	var best_d: float = INF
	for b in world.balls:
		if b == self or b.is_gone() or is_ally(b):
			continue
		var d: float = pos.distance_to(b.pos)
		if d < best_d:
			best_d = d
			best = b
	return best


func _update_bolts(dt: float) -> void:
	if bolts.is_empty():
		return
	var keep: Array = []
	var sp: float = maxf(pulse_speed, 60.0)
	var br: float = maxf(radius * BOLT_R, 16.0)
	for b in bolts:
		# ── 还没轮到出膛的：在球身上等着（所以是「一颗一颗冒出来」，不是齐射）
		if not bool(b.get("sent", false)):
			b["delay"] = float(b["delay"]) - dt
			if float(b["delay"]) > 0.0:
				keep.append(b)
				continue
			b["sent"] = true
			# 命中率的分母按【每颗】记，一颗一次机会
			note_skill_cast()
			log_skill_dir((b["v"] as Vector2).angle(), "火球")

		var p: Vector2 = b["p"]
		var v: Vector2 = b["v"]
		var step: Vector2 = v * dt
		var np: Vector2 = p + step
		var gone := false

		# ── 法战球的屏障（名单内）：火球撞上去就在屏障上炸，不穿过去。
		#   ⚠ 判在「打中球」之前：屏障本来就该先挡住，不能先扣血再拦。
		if world != null:
			var bh = world.barrier_block(p, np)
			if bh != null:
				booms.append({"p": bh, "t": 0.0, "ang": float(b["ang"]), "fizzle": true})
				continue

		# 这一帧扫过的那一段都算打中 —— 速度 800 一帧飞 13 px，
		# 只判终点的话擦边飞过会漏；按线段判就不会
		for o in foe_pool():
			if o == self or o.is_gone() or is_ally(o):
				continue
			# ⚠ 要的是【命中点】，不是「中没中」——
			#   判定点就是火球的头（弹头锚在 p 上），命中时它离目标球心
			#   正好是 o.hit_radius() + br，也就是【贴着球面外面一点点】。
			#   以前爆炸一律放在目标球心，差了整整一个球半径（70px），
			#   看着就像「炸的地方跟火球对不上」。
			var hitp: Vector2 = _seg_hit_point(p, np, o.pos, o.hit_radius() + br)
			if hitp == Vector2.INF:
				continue
			# ⚠ 一颗火球 = 一份伤害（用户 2026-10-31：「一个球对应一个伤害」）
			world.damage(o, float(b["dmg"]), self)
			note_skill_hit()
			# ── 碰到就炸，当场炸。不延迟、不错开、不排队。
			#   ⚠⚠ 这里曾经加过「按出膛序号把爆炸错开 0.06 秒」和「火球命中后
			#     留在原地等着爆炸接上」两套逻辑，是为了让「命中前后的数量数得清」。
			#     结果反而制造了用户看到的问题：
			#       · 火球停在命中点等着 → 那几帧画面上「火球还在飞」的假象
			#       · 爆炸延迟播放 → 爆炸的大小在 delay 期间没法跟火球对上
			#     用户 2026-10-31：「几个跟踪的火球，走着弧线轨迹，碰到敌人就爆炸，
			#     你搞这么麻烦干嘛」—— 全部删掉，就按最直白的做法：
			#     这一帧火球没了，这一帧爆炸就在同一个点上出现。
			#   ⚠ 命中点【一点都不要随机挪】：判定点就是火球头碰到球面的那一点。
			booms.append({
				"p": hitp,
				"t": 0.0,
				"ang": float(b["ang"]),
				"fizzle": false,
			})
			gone = true
			break

		b["trav"] = float(b["trav"]) + step.length()
		if not gone and float(b["trav"]) >= maxf(pulse_range, 20.0):
			# ── 射程尽头：在这儿炸一下再消失。
			#   用户 2026-10-31 原话：「如敌人远离火球超出时间，则火球在尽头
			#   发出爆炸然后消失的特效，而不是现在的直接消失」
			var fs: float = randf() * TAU
			booms.append({
				"p": np + Vector2(cos(fs), sin(fs)) * (br * randf_range(0.4, 1.0)),
				"t": 0.0, "ang": float(b["ang"]), "fizzle": true,
			})
			gone = true
		# ── 撞墙：弧线拐不回来、一头撞到场地边上，当场炸掉。
		#   用户 2026-10-31：「若弧度转不过来撞到墙上就直接爆炸」。
		#   ⚠ 以前没有这条，火球会一路飞出场地外面还在飞，直到跑满射程才消失 ——
		#     画面上就是「火球飞到场外去了」，等于这一段特效白给。
		#   炸点夹到墙上那一点（不是场地外的坐标），爆炸才会贴着墙根炸。
		if not gone and world != null:
			var ar: Rect2 = world.ARENA
			if not ar.has_point(np):
				var hitw := Vector2(
					clampf(np.x, ar.position.x, ar.position.x + ar.size.x),
					clampf(np.y, ar.position.y, ar.position.y + ar.size.y))
				booms.append({
					"p": hitw, "t": 0.0, "ang": float(b["ang"]), "fizzle": true,
				})
				gone = true
		if gone:
			continue

		# ── 拐弯：每帧朝目标方向最多转 turn 弧度/秒，出膛甩出去的那一下靠它收回来，
		#    轨迹就是一条弧。
		#    ⚠⚠ 只做「尽力索敌」，绝不硬掰弹道：
		#      · 出膛先甩一小会儿（hold），弧才甩得饱满
		#      · 目标绕到正后方（差角 > 120°）就不追了 —— 硬追会绕大圈，
		#        追不上就到射程尽头炸掉，那才是「射程短」本该付的代价
		b["age"] = float(b.get("age", 0.0)) + dt
		var tg = b["tgt"]
		if tg != null and not tg.is_gone() and float(b["age"]) >= float(b.get("hold", 0.0)):
			var want: Vector2 = tg.pos - np
			if want.length() > 1.0:
				want = want.normalized()
				var cur: Vector2 = v.normalized()
				var diff: float = wrapf(want.angle() - cur.angle(), -PI, PI)
				if absf(diff) < MISSILE_SPREAD:
					var max_turn: float = float(b.get("turn", MISSILE_TURN)) * dt
					cur = cur.rotated(clampf(diff, -max_turn, max_turn))
					b["v"] = cur * sp
					b["ang"] = cur.angle()

		b["p"] = np
		keep.append(b)
	bolts = keep


# 点 c 到线段 ab 的最近点。
#   距离在 r 以内 → 返回那个最近点（也就是「火球头碰到目标的那一点」）；
#   不在 → 返回 Vector2.INF。
# ⚠ 以前这个函数只返回「中没中」，爆炸一律放目标球心 —— 差了整整一个球半径。
func _seg_hit_point(a: Vector2, b: Vector2, c: Vector2, r: float) -> Vector2:
	var ab: Vector2 = b - a
	var l2: float = ab.length_squared()
	if l2 < 0.0001:
		return a if a.distance_to(c) <= r else Vector2.INF
	var t: float = clampf((c - a).dot(ab) / l2, 0.0, 1.0)
	var p: Vector2 = a + ab * t
	return p if p.distance_to(c) <= r else Vector2.INF


# ═══════════════════════════════════════════════════════════════
#  阵内效果
# ═══════════════════════════════════════════════════════════════

# 这个球算不算站在某个阵里。按球心算，再多给一点身子，半个身子探进来也算
func _inside(s, b) -> bool:
	var sp: Vector2 = s["p"]
	return sp.distance_to(b.pos) <= float(s["r"]) + b.hit_radius() * 0.6


# 站在几个阵里 —— 重叠几层就是几份效果，这就是「叠加」的全部实现
func _count_in(b) -> int:
	var n := 0
	for s in sigils:
		if _inside(s, b):
			n += 1
	return n


# 给自己和队友加伤。
#   站在阵里 → 按重叠层数给 buff×n，同时把余韵计时重置成满
#   走出阵外 → 加成不断，按离开前那份值继续给 buff_linger 秒（用户 2026-10-31 要求）
#   余韵用尽 → 归零
# ⚠ 余韵里保存的是【离开那一刻的值】，不是「阵还在就按当前阵数重算」：
#   人是走出去的，那份加成跟着人走，不能因为人走了阵还在就继续按阵算
func _apply_buff(dt: float) -> void:
	if world == null:
		return
	if buff <= 0.0:
		# 加成设成 0 了，余韵也没意义，直接收干净
		linger.clear()
		return
	# 地上没阵、也没人挂着余韵 —— 这一帧什么都不用做
	if sigils.is_empty() and linger.is_empty():
		return

	# 死了的球把余韵一起收掉，别让尸体占着字典
	if not linger.is_empty():
		for b in linger.keys():
			if b.is_gone():
				linger.erase(b)

	for b in world.balls:
		if b.is_gone():
			continue
		# 自己也算友方（需求原话：友方单位包括自己）
		if b != self and not is_ally(b):
			continue

		var n: int = _count_in(b)
		if n > 0:
			# 在阵里：值按重叠层数算，余韵计时重置（人还没走，一直是满的）
			var want: float = buff * float(n)
			if linger.has(b):
				var e: Dictionary = linger[b]
				e["v"] = want
				e["t"] = maxf(buff_linger, 0.0)
			else:
				linger[b] = {"v": want, "t": maxf(buff_linger, 0.0)}
		elif linger.has(b):
			# 出阵了：开始倒计时，时间没到就接着给
			# ⚠ 先按【当前参数】夹一次再减：不然界面上把余韵调小（调到 0）之后，
			#   已经挂着的旧余量还会继续走完，改参数看着像没生效
			var e2: Dictionary = linger[b]
			e2["t"] = minf(float(e2["t"]), maxf(buff_linger, 0.0)) - dt
			if float(e2["t"]) <= 0.0:
				linger.erase(b)
				continue
		else:
			# 既不在阵里也没有余韵 —— 本来就轮不到它
			continue

		var v: float = float(linger[b]["v"])
		# 几个班尼球的阵可能同时罩住同一个球，取大的那份，不跨球无限叠
		b.dmg_bonus = maxf(b.dmg_bonus, v)
		# 盖个来源戳：这颗球之后靠这份加成多打出来的伤害，记到这边头上。
		# main 每帧和 dmg_bonus 一起清掉，所以余韵断了之后就不算我的了。
		if is_equal_approx(b.dmg_bonus, v):
			b.buff_src = self


# 回血：阵里每个友方（含自己）按「站在几个阵里」回几份
func _heal_tick() -> void:
	var healed := false
	for b in world.balls:
		if b.is_gone():
			continue
		if b != self and not is_ally(b):
			continue
		var n: int = _count_in(b)
		if n <= 0:
			continue
		var got: float = b.heal(heal_amount * float(n))
		if got > 0.0:
			healed = true
			# 记在【我奶出去】这一本账上 —— b.heal_total 记的是「他被奶了多少」，
			# 每个人的被奶量加起来是别人的账，Rating 要看的是我这个班尼的产出
			heal_done += got
			_float_heal(b, got)
	# 这一跳真回了血，阵心荡一圈绿光出去
	if healed:
		for s in sigils:
			pulses.append({"p": s["p"], "r": float(s["r"]), "t": 0.0})


func _float_heal(b, got: float) -> void:
	if world == null:
		return
	world.floats.append({
		"pos": b.pos + Vector2(randf_range(-46, 46), -b.radius - 8 + randf_range(-20, 20)),
		"text": "+" + world._fmt(got),
		"life": 0.9,
		"max": 0.9,
		"vx": randf_range(-70, 70),
		"rise": randf_range(56, 130),
		# ⚠ 字号必须走 world.float_size()：自己 randf_range 会凭空多出十几种字号，
		#   动态字体图集会被反复撑大重传（混战掉帧的主因）
		"size": world.float_size(0, 2),
		"col": JADE,
	})


func _update_fx(dt: float) -> void:
	var life: float = maxf(sigil_life, 1.0)
	var ks: Array = []
	for s in sigils:
		s["t"] = float(s["t"]) + dt
		if float(s["t"]) < life:
			ks.append(s)
	sigils = ks

	var kb: Array = []
	for m in bursts:
		m["t"] = float(m["t"]) + dt
		if float(m["t"]) < BURST_LIFE:
			kb.append(m)
	bursts = kb

	var kp: Array = []
	for p in pulses:
		p["t"] = float(p["t"]) + dt
		if float(p["t"]) < PULSE_LIFE:
			kp.append(p)
	pulses = kp

	var kf: Array = []
	for f in flashes:
		f["t"] = float(f["t"]) + dt
		if float(f["t"]) < FLASH_LIFE:
			kf.append(f)
	flashes = kf

	# 爆炸是播一遍就没了的那一种，播完直接丢。
	# ⚠ 这里曾经有过一套「delay 还没归零就先不老化」的排队逻辑（为了把几声爆炸
	#   错开），是用户点名要删的东西 —— 现在命中即炸，booms 里的一切都从 t=0
	#   开始播，没有任何前置条件。
	var life_boom: float = float(BOOM_F1 - BOOM_F0) / maxf(BOOM_FPS, 1.0)
	var km: Array = []
	for m in booms:
		m["t"] = float(m["t"]) + dt
		if float(m["t"]) < life_boom:
			km.append(m)
	booms = km


func phase_text() -> String:
	if not alive:
		return "阵已散"
	if world == null:
		return "阵法"
	if slamming():
		return "砸地中 · 脉冲暂停"
	var left: float = 0.0
	if warm_done:
		left = maxf(sigil_interval, 0.5) - sigil_t
	else:
		left = maxf(0.0, maxf(sigil_first, 0.0) - float(world.game_time))
	var per: String = world._fmt(heal_amount)
	return "阵 %d个 · 加伤%.0f%%/个 · 回%s/个 · 下阵%.1fs · 火球%.1fs" % [
		sigils.size(), buff * 100.0, per, left,
		maxf(pulse_interval, 0.2) - pulse_t]


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

# 球体由这里全权负责（跳起来、落地压扁都要动位置，main 画不了）
func has_custom_body() -> bool:
	return true


# 本体要临时偏多少（纯视觉，碰撞位置一点不动）：砸地起跳 + 开火后坐
func _body_offset() -> Vector2:
	var off := Vector2.ZERO
	if slamming():
		var tot: float = maxf(slam_time, 0.1)
		var impact_at: float = tot * SLAM_IMPACT
		if slam_t <= impact_at:
			off.y = -HOP * sin(PI * slam_t / maxf(impact_at, 0.01))
	if recoil_t > 0.0:
		# 开火那一下往后一顿，很快弹回来 —— 「嗖」的手感一半在这
		off += -recoil_dir * RECOIL_MAX * (recoil_t / RECOIL_TIME)
	return off


# 落地那一下压扁再弹回来。返回 (横向半径, 纵向半径)
func _body_shape() -> Vector2:
	if not slamming():
		return Vector2(radius, radius)
	var tot: float = maxf(slam_time, 0.1)
	var impact_at: float = tot * SLAM_IMPACT
	if slam_t <= impact_at:
		return Vector2(radius, radius)
	var k: float = clampf((slam_t - impact_at) / maxf(tot - impact_at, 0.01), 0.0, 1.0)
	var s: float = sin(PI * k) * 0.20
	return Vector2(radius * (1.0 + s * 0.55), radius * (1.0 - s))


# 阵法和冲击波铺在球体下面，免得糊住球
func draw_under(ci, _font) -> void:
	var gt := 0.0
	if world != null:
		gt = float(world.game_time)

	# ── 蓄力：起跳之前地上先亮起一圈往里收的光，落地那一下才有交代
	if slamming():
		var tot0: float = maxf(slam_time, 0.1)
		var imp0: float = tot0 * SLAM_IMPACT
		if slam_t <= imp0:
			var ck: float = clampf(slam_t / maxf(imp0, 0.01), 0.0, 1.0)
			ci.draw_circle(pos, radius * (2.1 - 1.0 * ck), Color(GOLD, 0.05 + 0.07 * ck))
			ci.draw_arc(pos, radius * (2.8 - 1.7 * ck), 0.0, TAU, 64,
				Color(GOLD, 0.16 + 0.34 * ck), 2.0 + 2.0 * ck)

	for s in sigils:
		var p: Vector2 = s["p"]
		var r: float = float(s["r"])
		var t: float = float(s["t"])
		var life: float = maxf(sigil_life, 1.0)
		var sd: float = float(s.get("seed", 0.0))
		# 起手 0.3 秒淡入、快散时最后 1 秒自己淡出
		var a: float = clampf(t / 0.30, 0.0, 1.0) * clampf((life - t) / 1.0, 0.0, 1.0)
		if a <= 0.001:
			continue

		# ── 地面辉光：越靠中心越浓，把阵脚和地面分出层次来
		ci.draw_circle(p, r, Color(JADE, 0.026 * a))
		ci.draw_circle(p, r * 0.55, Color(GOLD, 0.030 * a))

		# ── 外圈双环。这里是【人画出来的阵】，就该是规矩的正圆，
		#    跟初雪那种天然结霜正好相反 —— 别拿碎块去糊它
		ci.draw_arc(p, r, 0.0, TAU, 64, Color(GOLD, 0.50 * a), 2.4)
		var spin: float = gt * 0.42 + sd
		ci.draw_arc(p, r * 0.66, -spin * 0.7, -spin * 0.7 + TAU * 0.78, 48,
			Color(JADE, 0.44 * a), 2.0)

		# ── 外圈符文：一圈小菱形沿边排开，跟着时间慢慢转
		for i in 12:
			var ang: float = spin + TAU * float(i) / 12.0
			var rp: Vector2 = p + Vector2(cos(ang), sin(ang)) * r * 0.975
			_diamond(ci, rp, 5.4 + 1.6 * sin(gt * 2.2 + float(i) * 0.7), ang,
				Color(GOLD, 0.58 * a))

		# ── 中心六芒星：两个三角叠着，转速和外环错开
		for tri in 2:
			var off: float = spin * 0.5 + PI * float(tri)
			var pts := PackedVector2Array()
			for i in 3:
				var ta: float = off + TAU * float(i) / 3.0
				pts.append(p + Vector2(cos(ta), sin(ta)) * r * 0.34)
			pts.append(pts[0])
			ci.draw_polyline(pts, Color(GOLD, 0.36 * a), 1.8, true)

	# ── 回血那一圈：从阵心往外荡，荡到阵沿散尽
	for q in pulses:
		var k: float = clampf(float(q["t"]) / PULSE_LIFE, 0.0, 1.0)
		var f: float = 1.0 - k
		var qp: Vector2 = q["p"]
		var qr: float = float(q["r"])
		ci.draw_arc(qp, qr * (0.18 + 0.82 * k), 0.0, TAU, 64,
			Color(JADE, 0.40 * f), 3.2 * f + 1.0)

	# ── 冲击波：砸地那一下，和脉冲火打中人那一下都用它
	for m in bursts:
		var k2: float = clampf(float(m["t"]) / BURST_LIFE, 0.0, 1.0)
		var f2: float = 1.0 - k2
		var mp: Vector2 = m["p"]
		var mr: float = float(m["r"])
		var msd: float = float(m.get("seed", 0.0))
		var warm: bool = bool(m.get("flame", false))
		var c1: Color = FLAME if warm else CORE
		var c2: Color = GOLD
		ci.draw_arc(mp, mr * (0.06 + 0.74 * k2 * k2), 0.0, TAU, 72,
			Color(c1, 0.62 * f2), 5.0 * f2 + 1.0)
		ci.draw_arc(mp, mr * (0.02 + 0.50 * k2), 0.0, TAU, 72,
			Color(c2, 0.38 * f2), 3.0 * f2 + 1.0)
		# 碎块沿不规则半径往外蹦，越蹦越小 —— 排成正圆就成了一串珠子
		for i in 18:
			var h1: float = _h(msd * 21.0 + float(i) * 3.17)
			var h2: float = _h(msd * 27.0 + float(i) * 1.93)
			var ea: float = msd + TAU * float(i) / 18.0 + (h1 - 0.5) * 0.34
			var ed: float = mr * (0.26 + 0.60 * h2) * (0.28 + 0.88 * k2)
			var ec: Vector2 = mp + Vector2(cos(ea), sin(ea)) * ed
			_diamond(ci, ec, mr * 0.026 * f2 * (0.6 + 0.8 * h1) + 1.0, ea,
				Color(c2, 0.70 * f2))


func draw_extra(ci, _font) -> void:
	if not alive:
		return
	var gt := 0.0
	if world != null:
		gt = float(world.game_time)
	var pulse: float = 0.5 + 0.5 * sin(gt * 2.6)

	var off: Vector2 = _body_offset()
	var c: Vector2 = pos + off
	var sh: Vector2 = _body_shape()
	var r := radius

	# ── 增幅标记：谁身上挂着班尼的加成，就在谁身上画一圈金环 + 几颗绕转的
	#    金色火星。用户原话「当吃到增幅时，身上要有对应的特效」。
	#    分两档强度：
	#      · 还站在阵里  → 满亮、火星绕得快（人还在阵里，效果最猛）
	#      · 已经走出去  → 亮度跟着余韵剩余时间衰减，外圈再补一段圆弧当倒计时
	#    不画这一层的话，人走出去了伤害还高，看着像 bug
	if not linger.is_empty():
		for b in linger.keys():
			if b.is_gone():
				continue
			var e: Dictionary = linger[b]
			var in_sigil: bool = _count_in(b) > 0
			var frac := 1.0
			if not in_sigil:
				if buff_linger > 0.001:
					frac = clampf(float(e["t"]) / buff_linger, 0.0, 1.0)
				if frac <= 0.0:
					continue
			var rr: float = b.radius + 9.0
			var glow: float = 0.34 + 0.16 * sin(gt * 4.2 + float(b.pos.x) * 0.01)
			# 主环
			ci.draw_arc(b.pos, rr, 0.0, TAU, 32,
				Color(GOLD, (glow if in_sigil else glow * (0.25 + 0.75 * frac))), 3.4)
			# 贴着球体的内环，越亮说明加成越高
			var lv: float = clampf(float(e["v"]) / maxf(buff, 0.01), 1.0, 4.0)
			ci.draw_arc(b.pos, b.radius + 2.0, 0.0, TAU, 28,
				Color(CORE, (0.20 if in_sigil else 0.20 * frac) * minf(lv, 2.0) * 0.5), 2.0)
			# 几颗绕圈的火星：站在阵里绕得快，走出去越绕越慢
			var spin: float = gt * (3.0 if in_sigil else 1.2)
			var sats: int = 3 if in_sigil else 2
			for k in sats:
				var ang: float = spin + TAU * float(k) / float(sats)
				var sp: Vector2 = b.pos + Vector2(cos(ang), sin(ang)) * (rr + 3.0)
				var sa: float = (0.85 if in_sigil else 0.85 * frac)
				ci.draw_circle(sp, 3.2 if in_sigil else 2.4, Color(GOLD, sa))
				ci.draw_circle(sp, 1.4, Color(CORE, sa))
			# 余韵那一档再补个倒计时弧，一眼看出还剩多少
			if not in_sigil:
				ci.draw_arc(b.pos, rr + 5.0, -PI * 0.5, -PI * 0.5 + TAU * frac, 32,
					Color(CORE, 0.22 + 0.34 * frac), 2.2)

	# ── 蓄力：锁到人、离开火不到 CHARGE_LEAD 秒，核心和一圈环先鼓起来。
	#    这就是「脉冲」的前半下 —— 先憋一口气，紧接着才嗖地甩出去
	var chg := 0.0
	if aim_tgt != null and not slamming():
		var pi: float = maxf(pulse_interval, 0.2)
		chg = clampf((pulse_t - (pi - CHARGE_LEAD)) / CHARGE_LEAD, 0.0, 1.0)
		chg = chg * chg                      # 越接近开火涨得越快
	if chg > 0.02:
		var aim_dir: Vector2 = (aim_tgt.pos - pos)
		if aim_dir.length() > 0.001:
			aim_dir = aim_dir.normalized()
		ci.draw_arc(c, r + 4.0 + 10.0 * chg, 0.0, TAU, 48,
			Color(FLAME, 0.10 + 0.26 * chg), 3.0 + 4.0 * chg)
		# ⚠⚠ 这里千万别画整块贴图。锁着的时候玩家看到的应该是
		#   「几颗小火球在球身上攒着」，不是一整张大图糊在球身上。
		#   随蓄力进度一个一个点亮，出膛顺序也是从近到远。
		var mn: int = clampi(int(round(missile_count)), 1, 16)
		var side := Vector2(-aim_dir.y, aim_dir.x)
		for i in mn:
			var k2: float = float(i) / float(mn)
			var lit: float = clampf((chg - k2 * 0.7) / 0.3, 0.0, 1.0)
			if lit <= 0.001:
				continue
			var hp2: Vector2 = c + aim_dir * (r * 0.66 + 11.0 * float(i)) \
				+ side * (sin(gt * 6.0 + float(i) * 1.3) * 2.2)
			var rr2: float = r * 0.085 * lit
			ci.draw_circle(hp2, rr2 * 2.0, Color(FLAME, 0.26 * lit))
			ci.draw_circle(hp2, rr2, Color(GOLD, 0.85 * lit))
			ci.draw_circle(hp2, rr2 * 0.45, Color(CORE, 0.95 * lit))

	# ── 地面影子：跳起来时变小变淡，落地铺开。有没有跳起来全靠它读出来
	if off.y < -0.5:
		var hk: float = clampf(-off.y / HOP, 0.0, 1.0)
		ci.draw_circle(pos + Vector2(0, radius * 0.62), radius * (0.70 - 0.30 * hk),
			Color(0, 0, 0, 0.24 - 0.12 * hk))

	# ── 外圈光晕 + 金边（跟着本体走）
	ci.draw_arc(c, r + 5.0 + 3.0 * pulse, 0.0, TAU, 48,
		Color(JADE, 0.13 + 0.10 * pulse), 8.0)
	ci.draw_arc(c, r + 1.0, 0.0, TAU, 48, Color(GOLD, 0.44), 2.4)

	# ── 本体：用多边形画椭圆，落地那一下才能压扁
	var pts := PackedVector2Array()
	for i in 32:
		var a: float = TAU * float(i) / 32.0
		pts.append(c + Vector2(cos(a) * sh.x, sin(a) * sh.y))
	ci.draw_colored_polygon(pts, color)
	pts.append(pts[0])
	ci.draw_polyline(pts, Color(0, 0, 0, 0.28), 3.0, true)
	ci.draw_circle(c + Vector2(-sh.x * 0.32, -sh.y * 0.34), r * 0.30, Color(1, 1, 1, 0.10))
	if flash > 0.02:
		ci.draw_circle(c, r * 0.96, Color(1, 1, 1, flash * 0.30))

	# ── 本体上刻的阵纹：一圈小符文 + 中心六芒星，跟地上的阵呼应
	var spin: float = gt * 0.9
	for i in 8:
		var ang: float = spin + TAU * float(i) / 8.0
		var rp: Vector2 = c + Vector2(cos(ang) * sh.x * 0.74, sin(ang) * sh.y * 0.74)
		_diamond(ci, rp, r * 0.085, ang, Color(GOLD, 0.62))

	for tri in 2:
		var off2: float = -spin * 0.6 + PI * float(tri)
		var hp := PackedVector2Array()
		for i in 3:
			var ta: float = off2 + TAU * float(i) / 3.0
			hp.append(c + Vector2(cos(ta) * sh.x * 0.40, sin(ta) * sh.y * 0.40))
		hp.append(hp[0])
		ci.draw_polyline(hp, Color(CORE, 0.58), 2.2, true)

	# 中心亮核：砸地前越亮，落地那一下炸开；蓄力时也跟着亮
	var core: float = 0.50 + 0.25 * pulse + 0.35 * chg
	if slamming():
		var tot1: float = maxf(slam_time, 0.1)
		var imp1: float = tot1 * SLAM_IMPACT
		if slam_t <= imp1:
			core = 0.55 + 0.45 * clampf(slam_t / maxf(imp1, 0.01), 0.0, 1.0)
	ci.draw_circle(c, r * 0.15 * (sh.x / maxf(r, 1.0)), Color(CORE, minf(core, 1.0)))
	ci.draw_circle(c, r * 0.07, Color(1.0, 1.0, 1.0, 0.75))

	# ── 枪口脉冲：一圈光环炸开 + 顺着开火方向甩出去的几道火花。
	#    这是「脉冲」的后半下，跟上面的蓄力接在一起才叫脉冲
	for f in flashes:
		var fk: float = clampf(float(f["t"]) / FLASH_LIFE, 0.0, 1.0)
		var fa: float = 1.0 - fk
		var fp: Vector2 = f["p"]
		var fd: Vector2 = f["dir"]
		var fsd: float = float(f.get("seed", 0.0))
		var fbr: float = maxf(r * BOLT_R, 12.0)
		# 两层往外炸的环，越炸越大越淡
		ci.draw_arc(fp, fbr * (0.8 + 5.2 * fk), 0.0, TAU, 56, Color(FLAME, 0.55 * fa), 5.0 * fa + 1.0)
		ci.draw_arc(fp, fbr * (0.5 + 3.0 * fk), 0.0, TAU, 48, Color(CORE, 0.42 * fa), 3.0 * fa + 1.0)
		# 中心一团白
		ci.draw_circle(fp, fbr * (1.5 - 0.9 * fk), Color(CORE, 0.75 * fa))
		ci.draw_circle(fp, fbr * (0.9 - 0.5 * fk), Color(1.0, 1.0, 1.0, 0.90 * fa))
		# 顺着方向甩出去的火星，短而快
		for i in 6:
			var fh: float = _h(fsd * 7.0 + float(i) * 1.77)
			var dir2: Vector2 = fd.rotated((fh - 0.5) * 0.9)
			var d0: float = fbr * (0.6 + 1.2 * fh) + fbr * 3.2 * fk
			var d1: float = d0 + fbr * (1.6 - 0.9 * fk) * (0.6 + 0.7 * fh)
			ci.draw_line(fp + dir2 * d0, fp + dir2 * d1, Color(GOLD, 0.60 * fa), 3.0 * fa + 1.0)

	# ── 火球簇和它的爆炸：画在球体上面，贴图才盖得住球体
	_draw_missiles(ci)


# ═══════════════════════════════════════════════════════════════
#  绘制：火球簇 / 爆炸
# ═══════════════════════════════════════════════════════════════

func _msl_texture() -> Texture2D:
	if _msl_tex == null:
		_msl_tex = load(MSL_SHEET) as Texture2D
	return _msl_tex


# 爆炸贴图是另一张（单体爆炸），别和火球混用
func _boom_texture() -> Texture2D:
	if _boom_tex == null:
		_boom_tex = load(BOOM_SHEET) as Texture2D
	return _boom_tex


# ── 爆炸的缩放：起始必须和火球【一样大】，否则命中那一瞬间会「大小对不上」
#   ⚠⚠⚠ 分子分母必须是同一个口径（都是 alpha>96 的「可见部分 √面积」）：
#      火球 = MSL_SOLID(13.7) × MSL_SCALE(1.5) × missile_size
#      爆炸 = BOOM_SOLID(52.8) × 起始缩放
#   两个一除 = 起始缩放。用户 missile_size=3 时 → 1.168，
#   爆炸 √面积 = 61.6 世界像素，正好等于火球 13.7×1.5×3 = 61.6。
#   ⚠ 四种口径都试过，只剩这一个是对的（详见 MSL_SOLID 上面那段）：
#      整团实心框 148   → 0.547，爆炸只有火球的 0.53 倍（缩成一小点）
#      白核长轴 48.7   → 1.728，爆炸是火球的 1.69 倍（一大团）
#      alpha>8 全口径   → s0 = 1.02，量的是整张场面，白核仍然只占火球 1/3
#      √可见面积 107.3 → 1.023，两边 1.00 倍  ✅
func boom_start_scale() -> float:
	return MSL_SOLID * MSL_SCALE * maxf(missile_size, 0.05) / BOOM_SOLID


# 爆炸最终长到多大（打空的那一炸几乎不涨，看得出是「没打中」）
func boom_end_scale(fizzle: bool) -> float:
	return boom_start_scale() * (BOOM_GROW_FIZZLE if fizzle else BOOM_GROW)


# 火球在屏上的可见尺寸（√面积，世界像素）—— 回归自检核对「命中瞬间大小是否一致」
func bolt_solid_px() -> float:
	return MSL_SOLID * MSL_SCALE * maxf(missile_size, 0.05)


# 爆炸在屏上的可见尺寸（√面积，世界像素）。fizzle = 打空的那一炸
func boom_solid_px(fizzle: bool) -> float:
	if fizzle:
		return boom_start_scale() * BOOM_SOLID
	return boom_end_scale(fizzle) * BOOM_SOLID


# ⚠⚠ draw_set_transform 是【替换】不是【相乘】。main 在 _draw_world 里铺了
#   一套 (world_off, 0, world_zoom)，这里一动就得自己叠回去，画完再还原。
#   不然排在这颗球后面画的所有东西（别的球、血条、飘字）全按 1:1 掉到场地外面去。
func _draw_missiles(ci) -> void:
	if bolts.is_empty() and booms.is_empty():
		return
	var tex: Texture2D = _msl_texture()

	var wz: float = 1.0
	var wo := Vector2.ZERO
	if world != null:
		wz = float(world.world_zoom)
		wo = world.world_off

	if tex == null:
		# 贴图没加载上：退回几个小火团，至少让人看见东西在飞
		for b in bolts:
			ci.draw_circle(b["p"], maxf(radius * BOLT_R, 12.0), Color(FLAME, 0.85))
		ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))
		return

	# ── 飞在路上的火球：每颗都是同一张贴图，所以大小完全一致
	var sc: float = maxf(MSL_SCALE * missile_size, 0.05)
	for b in bolts:
		var p: Vector2 = b["p"]
		# 还没出膛的那几颗：只在球身上当一个小火点，不画完整贴图
		if not bool(b.get("sent", false)):
			continue
		ci.draw_set_transform(wo + p * wz, float(b["ang"]) - MSL_TILT,
			Vector2(sc, sc) * wz)
		ci.draw_texture_rect_region(tex,
			Rect2(-MSL_HEAD.x, -MSL_HEAD.y, MSL_W, MSL_H),
			Rect2(MSL_SX, MSL_SY, MSL_W, MSL_H))

	# ── 命中 / 打空时放的那一炸：播 007 图集的第 7~32 帧，一遍就完
	#    ⚠⚠ 缩放必须从【火球那个大小】起步，再一路涨开：
	#      起始缩放 = 火球 √面积(61.6) ÷ 爆炸帧9 √面积(52.8) = 1.168，
	#      也就是帧 7 画出来天然就等于飞行中的火球，玩家看不出跳变。
	var cols: int = BOOM_COLS
	var life_boom: float = float(BOOM_F1 - BOOM_F0) / maxf(BOOM_FPS, 1.0)
	var s0: float = boom_start_scale()
	var btex: Texture2D = _boom_texture()
	if btex == null:
		ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))
		return

	# ── 爆炸：命中那一帧原地出现，播一遍就完。
	#    ⚠ 这里曾经有一段「还没轮到爆炸的火球留在命中点上等着」的绘制，
	#      是为了让数量数得清；用户点名要的就是「碰到就炸，火球没了换爆炸」，
	#      所以那一段已整个删掉 —— 画面上现在只会出现「火球」或「爆炸」其中之一。
	for m in booms:
		var t: float = float(m["t"])
		var fi: int = BOOM_F0 + int(t * BOOM_FPS)
		if fi > BOOM_F1:
			fi = BOOM_F1
		var col: int = fi % cols
		var row: int = int(floor(float(fi) / float(cols)))
		var mp: Vector2 = m["p"]
		# 缓出：先快速涨开，再慢下来，同时图集自带的画面也在散
		var k: float = clampf(t / maxf(life_boom, 0.001), 0.0, 1.0)
		var ease: float = 1.0 - pow(1.0 - k, 3.0)
		var bs: float = lerp(s0, boom_end_scale(bool(m.get("fizzle", false))), ease)
		# ⚠ 爆炸【不跟着火球的方向转】：它是圆的，转了也看不出来，
		#   而且 002 那版是被转成一个横条才显得「细长」的。
		ci.draw_set_transform(wo + mp * wz, 0.0, Vector2(bs, bs) * wz)
		# ⚠ rect 必须给【原始尺寸】：缩放已经写在 transform 里了，
		#   再乘一次就是把爆炸缩成一个小点（踩过一次）
		ci.draw_texture_rect_region(btex,
			Rect2(-BOOM_AX, -BOOM_AY, BOOM_FW, BOOM_FH),
			Rect2(float(col) * BOOM_FW, float(row) * BOOM_FH, BOOM_FW, BOOM_FH))

	ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))


# 一个小菱形，画在什么角度上就是一个朝那个方向的尖
func _diamond(ci, p: Vector2, size: float, rot: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 4:
		var a: float = rot + TAU * float(i) / 4.0
		pts.append(p + Vector2(cos(a), sin(a)) * size)
	pts.append(pts[0])
	ci.draw_polyline(pts, col, maxf(1.0, size * 0.30), true)


# 便宜的确定哈希：同一个输入永远给同一个 0~1 的数（碎块的位置靠它固定住）
func _h(x: float) -> float:
	var v: float = sin(x * 12.9898) * 43758.5453
	return v - floor(v)


func codex_intro() -> String:
	return "一个会跳起来砸地布阵的球。阵砸在哪儿就钉在哪儿，几个阵叠在一起，效果也跟着叠 —— 站在阵里的队友和自己又回血又加伤。它自己还有一手贴身火球：一颗一颗小火镖从身上冒出来，各带各的弧线扑向锁定的那个人，射程不长，但每颗撞上一下都算一份伤害。"


func codex_points() -> Array:
	return [
		"每隔一段时间跳起来砸地，砸出一个留在地上的阵法；砸在哪儿钉在哪儿，球走开它也不跟着走",
		"阵法没有数量上限，只靠「留在地上多久」收场；砸得快、留得久，地上就会叠成一片",
		"站在阵里的友方单位（包括自己）每隔一段时间回一次血，伤口叠几层就回几份",
		"站在阵里的友方单位打出去的伤害按比例加成，也是叠几层算几层",
		"加伤是「打出去」那边放大，跟挨打那边的减伤各算各的，互不抵消",
		"另外每隔一段时间，从身上一颗一颗冒出火球，每颗都带着自己的弧线追着锁定的那个敌人飞",
		"每颗火球的出膛角和拐弯的快慢都不一样，一整群划出的是一堆不同的弧，不是齐射",
		"一颗火球命中就是一份伤害：打中几颗就吃几下，颗数和伤害分开调",
		"火球是一颗一颗冒出来的，不是一齐射；每颗的大小从头到尾一样",
		"敌人跑得太远、火球追不上时，它不会硬掰弹道 —— 一路飞到射程尽头炸掉就没了",
		"砸地那段动画期间火球是停的，动画放完才接着放",
		"球一死，它布下的阵立刻跟着散，不会留在地上继续发加成",
	]
