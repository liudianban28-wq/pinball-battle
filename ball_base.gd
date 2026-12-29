extends RefCounted

# ═══════════════════════════════════════════════════════════════
#  球基类
#  每个球继承它，只写自己特殊的地方，其余走默认
#
#  子类可以覆盖：
#    _init()              设定名字、颜色、半径、血量、重量
#    update(dt)           每帧行为（记得调 super.update(dt)）
#    on_spawn()           开战瞬间复位内部状态
#    on_wall_hit(axis)    撞墙时（默认反弹；不想反弹就不调 super）
#    on_contact(other)    碰到别的球时
#    draw_extra(ci,font)  额外绘制（剑、光环之类）
#    param_defs()         往参数面板里加自己特有的可调项
# ═══════════════════════════════════════════════════════════════

var display_name := "球"
var color := Color.WHITE
var radius := 60.0

# ── 纯视觉随机（2026-11-15 加的，修「同种子复现不了」）
#   ⚠⚠ 画图里【绝对】不能调全局 randf() / randf_range() / randi() / pick_random()：
#     绘制每帧都会被调一次，调用次数取决于帧率、窗口大小、遮挡、有没有人在看
#     图鉴……而全局随机和游戏逻辑共用同一条轨道（撞墙抖动、飘字偏移、索敌打平、
#     各种暴击判定）。画图多吃了几个随机数，同一颗种子就会跑出完全不一样的局。
#     实测：同种子跑两遍，headless（不绘制）逐字节一致，开窗口（真绘制）就分岔。
#   视觉要随机就用这颗 —— 它没有任何游戏逻辑在用，种子写死，永远不影响对局。
var fx_rng := RandomNumberGenerator.new()
var _fx_seeded := false


# 视觉随机取数。第一次用的时候把种子钉死（不依赖构造时机，也不依赖谁先调）
func _fx_warm() -> void:
	if _fx_seeded:
		return
	_fx_seeded = true
	fx_rng.seed = 20260101


func fx_randf() -> float:
	_fx_warm()
	return fx_rng.randf()


func fx_randf_range(a: float, b: float) -> float:
	_fx_warm()
	return fx_rng.randf_range(a, b)

var hp := 100.0
var max_hp := 100.0

# 本体撞到别的球时，对方掉多少血
var contact_damage := 0.0

# 出场速度（px/s）
var travel_speed := 300.0

# 重量：只影响碰撞时的物理表现，不影响伤害
var mass := 10.0
var infinite_mass := false   # true = 碰撞时路线完全不受影响

var invulnerable := false    # true = 不吃任何伤害

# 队伍。0 = 没队伍（各自为战）；1..4 是四个队。
# 同队之间不结算伤害（无友伤），但物理碰撞照旧：照样撞在一起、互相推
var team := 0

# 是不是「附属实体」而不是参赛者。
# 大圣亡语变出来的毛猴就是这种：它们在场上是真的球（能被 AoE 打到、能撞人、
# 有自己的血），但【不算参赛者】——不进名单、不算 Rating、不占命中率分母、
# 不出现在侧边数据卡、不影响「还剩几方」。
# main 的 players() 负责把它们从「参赛者」里滤掉。
var is_minion := false

# 附属实体的主人。毛猴 → 它的本体大圣。
# 参赛者这一栏永远是 null（它自己就是参赛者，没有主人）。
var minion_master = null

# 回放录制分配的编号（main 开战时下发；毛猴出生时下发）。
# -1 = 还没进录制（名单页上的球就是这个状态）
var rec_id := -1

# 亡语中的球：本体已经死了，但死亡结算被延后（等分身全灭）。
# ⚠ main 的「还剩几方」判定会把它算作还活着 —— 它确实还占着自己那一方。
# ⚠ 战斗结束时会由 main 强制把它结算掉，免得结算页出现一个没死透的人。
var pending_death := false

# ── 次数护盾（通用机制；默认谁都没盾）──────────────────────────
# ⚠ 这套原本只在宇宙球身上（cosmos.gd）。2026-11-01 提到基类：
#   宇宙球刷盾时要把盾【套给队友】，队友是别的球的脚本，
#   自己没有这套实现就套不上。
var shield_charges := 0     # 还剩几次能吞（0 = 没盾）
var shield_max := 0         # 这层盾总共几次（画格子用）
var shield_scale := 1.0     # 盾半径 = 本体半径 × 这个数（1.0 = 不胀大）
var shield_floor := 0.0     # 盾半径的【保底倍数】：给队友套盾时用，不进存档
var shield_flash := 0.0     # 刚被啃掉一次时闪一下

var pos := Vector2.ZERO
var vel := Vector2.ZERO
var alive := true

# 本局统计，给侧边的数据面板用
var dmg_dealt := 0.0     # 打出去多少伤害（减伤后，真正扣掉的）
var dmg_taken := 0.0     # 挨了多少伤害
var hits_dealt := 0      # 打中多少次
var hits_taken := 0      # 挨了多少次

# ── 结算页的统计（每个球一局一份，开战/回名单时清零）
# 造成伤害记的是【减伤后真正扣掉的血】；对手有免伤时，你本想打 100 最后只扣了 50，
# 那这里就记 50。想知道本该打多少看 dmg_raw_dealt。
var dmg_raw_dealt := 0.0    # 减伤前本该打出去多少（没被免伤吃掉的那个数）
# 等效抗伤：挨的伤害在【减伤前】是多少。
# 比如满血 100、身上有 50 点免伤，一刀砍下来免伤吃掉 50、自己掉 100 死了，
# 那这一刀本来的威力是 150，等效抗伤就记 150。
# ⚠ 每一下按「挨打前还剩多少血」封顶：残血 5 点挨一记 100 的大招只记 5，
#   不然被人一刀砍死能刷出一个虚高的抗伤数字。
var dmg_absorbed := 0.0
var kills := 0              # 击杀人头（最后一击是我打的）
# 和对手血量的最大领先。有符号：全程被压着打就是负数。
# 多人的场合取「当时领先最多的那一个对手」，再跟历史比。
var hp_max_gap := 0.0
var dps_peak := 0.0         # 最大秒伤（1 秒滑动窗口里打出的最高伤害）
var dps_log: Array = []     # 最近一秒的伤害事件，算 dps_peak 用

# ── 输出端加伤（跟 damage_mult 正好相反：那个管「我挨打吃几成」，这个管「我打人加几成」）
# 地面效果那类东西（班尼球的阵法）每帧往这里写，main 每帧开头统一清零，
# 所以不写它、或者写它的球死了，加伤自然就没了，不用谁去负责收尾。
# ⚠ 只写正的：这里做的是「加成」，想减伤请去覆盖 damage_mult()
var dmg_bonus := 0.0
var heal_total := 0.0       # 本局我一共被回了多少血（记在【被奶的】球身上）
# ── 辅助贡献（Rating 用）：两者都记在【奶人/给加成的那一方】身上
#   heal_done   ：我给别人（含自己）实际奶上去多少血，满血溢出的不算
#   buff_dealt  ：我给的加伤一共帮别人多打出了多少伤害（由 main.damage 归因回填）
#   ⚠ heal_total 是「我被奶」，heal_done 是「我奶出去」—— 方向相反，别记混
var heal_done := 0.0
var buff_dealt := 0.0
# 我身上这份输出加成是谁给的。班尼球的阵法每帧重新指一次，main 每帧和 dmg_bonus 一起清掉；
# 清掉之后我的伤害就不再算到它头上，免得它死了/走开了还在替别人的输出记账
var buff_src = null
var skill_cast := 0         # 技能发动次数
var skill_hit := 0          # 技能命中次数
# 死亡顺序：本局第几个阵亡（1 = 第一个死）。0 = 没死/还活着。
# 乱斗 Rating 的 F_ord 项要用它：死得越晚，顺位分越高
var death_order := 0
# 单挑（只有两个球）时记的血量百分比极值，个人赛 r₁ 的翻盘系数 B 要用：
# pct_behind_max = 对局过程中【对方血百分比高出我多少】的最大值（一直领先就是 0）
# pct_lead_max   = 反过来，【我高出对方多少】的最大值
# 有这两个就够判「曾经落后最后翻盘」和「曾经领先最后被翻」了
var pct_behind_max := 0.0
var pct_lead_max := 0.0

var hit_cd := 0.0
var flash := 0.0

# ── 接触伤害：同一对球「短时间内反复碰撞」的衰减 ──────────────
# 为什么要有这条：
#   接触伤害的触发条件是「上一帧没碰、这一帧碰上了」，本身【没有时间冷却】。
#   正常对局没毛病（撞完就弹开了），但只要有一方被【持续按在对方身上】
#   ——宇宙球的奇点拉扯就是——每帧都会「分开→再撞」，一秒能碰几十次。
#   一堆球被吸进奇点，就会在零点几秒里互相打死。用户实测到的就是这个。
# 规则：同一对球在 CONTACT_DECAY_WINDOW 秒内再次碰撞，伤害按 CONTACT_DECAY 连乘递减，
#   打到 CONTACT_DECAY_MIN 就不再往下掉。脱开超过窗口 → 次数自动归零，重新算第一次。
# ⚠ 只管【接触伤害】，技能伤害（音速冲刺、焰苇灼烧之类）一律不打折
# ⚠⚠ 这条折的是【我方作为攻击方打出去的接触伤害】。钢卷不吃这一套
#   （`contact_decay_immune = true`，见 steel_coil.gd）：它是「越推越硬」的推土机，
#   被奇点按在别人身上时本来就该一直按满额 3 点碾，折成 0.3 反而不像钢卷。
#   ⚠ 反过来【它挨打】照常折 —— 那条记在打它的人自己的 chain 上，跟这个标记无关。
const CONTACT_DECAY_WINDOW := 0.8
const CONTACT_DECAY := 0.5
const CONTACT_DECAY_MIN := 0.10

var contact_chain: Dictionary = {}   # 对方 instance_id -> [连续碰了几次, 最后一次碰上的时刻]
var contact_scale := 1.0             # 这一次接触的伤害倍率（main 在调 on_contact 之前写好）
# 我这个球打出去的接触伤害折不折。默认折；钢卷设 true（打多少就是多少）
var contact_decay_immune := false

# 被禁锢：这段时间内自己不动、也推不动，时间到了接着走它原来的方向。
# 音符波的「夹在两波之间」就是靠这个实现的
var stun_t := 0.0
var stun_keep := Vector2.ZERO   # 被定住之前本来就朝哪走（解开后原样还给它）
var stun_dir := Vector2.ZERO    # 兜底方向：本来就没在动的球（比如大炮球开火中）用这个

# ── 禁技（东皇球压制期间用）：技能当场收掉，这段时间里也放不出来
#   ⚠ 和 stun_t 是两条线，谁都不替代谁。stun_t 只把速度打成 0，
#     各球的技能计时（charge_t / atk_t / phase_t）里写的是 dt * rate_mult()，
#     而 rate_mult() 只看 slows、不看 stun_t —— 所以光靠 apply_stun，
#     被压制的人会「一边被钉住一边接着放技能」（2026-11-07 用户点名要改的就是这个）
var silence_t := 0.0

# ── 被击退（曼巴球肘击这类强制位移）：由【施加方】每帧续期，到点自己消失。
#   ⚠ 和 stun_t 分工：stun 负责「这段时间它自己别动」，这条负责「它现在是被谁推着飞」。
#     分开记是因为「正在被击退的敌人不许再被肘击一次」要靠它判断，
#     而 stun 的语义更宽（音符波夹住、大炮开火都算），拿来当击退标记会误伤。
#   ⚠ 施加方死了/被打断 → 没人续期 → 这里自然归零，不会把球永久钉在「击退中」
var launched_t := 0.0

# 减速层（初雪的冰霜就是往这里叠）：每层各记各的剩余时间，
# 到点自己掉，不影响别的层——所以「每层持续 10 秒且单独计算」是天然成立的
var slows: Array = []           # 每层一个 {cut: 减多少速度, t: 还剩几秒}

# 冻结：单纯把速度打成 0，跟「禁锢」不一样——它照样会被别的球推开、撞飞
var freeze_t := 0.0
var freeze_keep := Vector2.ZERO # 冻住之前的方向，解开后照原方向重新起步

# ── 灼烧（焰苇球点的火）
# 每 BURN_TICK 秒结算一次，扣 burn_power × 层数，所以是一跳一跳的掉血，不是每帧磨。
# 每层活 burn_keep 秒，到期自己退一层；没人续火就慢慢烧干净。
# 只记「谁点的火」是为了把伤害算在对的人头上；火球死了也照样烧完
var burn_stacks := 0
var burn_dot_t := 0.0           # 距下一次结算还有多久
var burn_decay_t := 0.0         # 距掉一层还有多久
var burn_power := 0.4           # 每层每次结算掉多少血
var burn_keep := 2.5            # 每一层能烧多久
var burn_src = null

const BURN_TICK := 0.3

# ── 脆弱（强尼球的手炮打出来的）
# ⚠ 跟灼烧不是一路：它【自己一滴血都不掉】，只在【挨打的时候把伤害放大】。
#   语义是「集火窗口」而不是「消耗」——挂上之后不管谁打它、用什么打，
#   这一下的伤害都 ×brittle_mult（默认 1.2 = 多挨 20%）。
#   · 【不叠层】：倍率取 max、时长取 max。不然一发手炮蒙中两三个人，
#     同一目标叠到 ×2.4 就离谱了
#   · 记着谁挂的：统计归属用（现在只给人头/伤害统计留个来源）
var brittle_mult := 1.0          # 1.0 = 没挂上。受伤倍率
var brittle_t := 0.0             # 还剩几秒
var brittle_src = null

# 接触状态：上一帧碰到的球 / 本帧碰到的球
# 用来实现「碰到一次扣一次，分开再撞才算新的」
var contacts_prev := {}
var contacts_now := {}

# 追尾只抑制本体接触伤害，不拦子类的技能回调。记录使用实例 ID，不持有其他球。
var rear_contact_rounds := {}
var suppress_body_contact := false
var rear_contact_angle := 25.0
var rear_contact_reset_gap := 24.0

# ── 被雪球卷在体内（2026-12-17）──
#   由雪球在吞下那一刻写上；main 每帧把位置贴到雪球身上并跳过所有碰撞对，
#   雪球放开时清空。正常状态下永远是 null。
var captured_by = null
var capture_off := Vector2.ZERO   # 相对雪球圆心的偏移（雪球每帧算好，main 负责贴上去）

# 由 main 注入，用来回调伤害、取球列表
var world = null


func update(dt: float) -> void:
	pos += vel * dt
	hit_cd = maxf(0.0, hit_cd - dt)
	# 禁技倒计时。和 stun 各走各的：stun 走完技能还是封着的吗？不是——
	# 东皇按压制时长一次性给到位，两个时长本来就一样长，这里只管到点解锁
	silence_t = maxf(0.0, silence_t - dt)
	# 击退标记：施加方每帧续，断了自然过期（0.1 秒的余量够一帧抖动）
	launched_t = maxf(0.0, launched_t - dt)
	flash = maxf(0.0, flash - dt * 4.0)
	shield_flash = maxf(0.0, shield_flash - dt * 4.0)

	# 减速层各走各的倒计时，到点自己消失，别的层不受影响
	if not slows.is_empty():
		var keep: Array = []
		for s in slows:
			s["t"] = float(s["t"]) - dt
			if float(s["t"]) > 0.0:
				keep.append(s)
		slows = keep
	freeze_t = maxf(0.0, freeze_t - dt)

	if stun_t > 0.0:
		var before := stun_t
		stun_t = maxf(0.0, stun_t - dt)
		# 刚解开：接着走被定住之前的方向，不是被推开的方向。
		# 速度停在 0 的话就再也不动了，所以必须在这里把速度还回去
		if before > 0.0 and stun_t <= 0.0:
			var d: Vector2 = stun_keep
			if d.length() < 0.001:
				d = stun_dir          # 本来就没在动（大炮球开火中），退回兜底方向
			if d.length() < 0.001:
				d = Vector2.RIGHT
			vel = d.normalized() * travel_speed
			stun_keep = Vector2.ZERO
			stun_dir = Vector2.ZERO

	# 灼烧结算。放在基类里，因为「谁被点了火」这件事跟点火的是谁无关——
	# 火球死了、场上换了一个火球，烧着的层数照样得按时跳
	if burn_stacks > 0:
		burn_dot_t -= dt
		if burn_dot_t <= 0.0:
			burn_dot_t += BURN_TICK
			if world != null:
				# ⚠ 第 4 个参数 "dot"：灼烧是持续伤害，不进残影血条（见 main.damage 里那段）
				world.damage(self, burn_power * float(burn_stacks), burn_src, "dot")

		burn_decay_t -= dt
		if burn_decay_t <= 0.0:
			burn_stacks -= 1
			burn_decay_t = burn_keep
			if burn_stacks <= 0:
				clear_burn()

	# 脆弱倒计时。⚠ 它不产生任何伤害 —— 只是把「还能挨多久的双倍痛」走完，
	#   真正生效的地方在 main.damage() 里（乘 brittle_mult）
	if brittle_t > 0.0:
		brittle_t = maxf(0.0, brittle_t - dt)
		if brittle_t <= 0.0:
			clear_brittle()


# ── 冰霜：减速层 + 冻结。写在基类里，因为初雪要能减速任何一个球，
#    不是只有它自己认得这套机制

# 叠一层减速。max_stack 是层数上限，叠满了就把最早那层的时间续上、不再加重。
# src 记下是谁叠的，好让初雪只数「自己叠上去的那几层」——场上要是有两颗初雪，
# 各算各的。返回叠完之后的层数
func add_slow(cut: float, dur: float, max_stack: int, src = null, rate := 0.0) -> int:
	# 已经离场的球（死了 / 亡语残躯）不吃任何效果：跟消失一样
	if is_gone():
		return slows.size()
	if cut <= 0.0 or dur <= 0.0:
		return slows.size()
	if max_stack > 0 and slows.size() >= max_stack:
		slows[0]["t"] = dur      # 满了：不加重，只把最早那层续命
		slows[0]["src"] = src
		slows[0]["rate"] = rate
		return slows.size()
	slows.append({"cut": cut, "t": dur, "src": src, "rate": rate})
	return slows.size()


# 现在被削掉了多少速度
func speed_cut() -> float:
	var c := 0.0
	for s in slows:
		c += float(s["cut"])
	return c


# 动作频率倍率：被冰霜叠了层之后，干什么都慢一拍——剑转得慢、波放得慢、
# 蓄力变慢、连喷变稀、石头减速变慢、钢卷长胖变慢……
# 每层拖慢多少由叠层那一方决定（初雪的 dr_per_layer），跟着层一起带过来。
# 1.0 = 正常速度；0.6 = 只跑到六成快
func rate_mult() -> float:
	if slows.is_empty():
		return 1.0
	var rate := 0.0
	for s in slows:
		var rv: float = float(s.get("rate", 0.0))
		if rv > rate:
			rate = rv
	if rate <= 0.0:
		return 1.0
	# 下限 0.2：层数再高也别把动作彻底停死
	return clampf(1.0 - float(slows.size()) * rate, 0.20, 1.0)


# 冻结 dur 秒：单纯把速度打成 0
func add_freeze(dur: float) -> void:
	if is_gone():
		return
	if dur > freeze_t:
		freeze_t = dur


# 点一把火：叠 n 层。power = 每层每次结算掉多少，keep = 每一层能烧多久。
# cap 是层数上限——不设上限的话站在火路上不动能叠到天上去
func add_burn(n: int, power: float, keep: float, src = null, cap := 99) -> void:
	if is_gone():
		return
	if n <= 0 or power <= 0.0:
		return
	burn_stacks = mini(burn_stacks + n, maxi(1, cap))
	burn_power = power
	burn_keep = maxf(0.1, keep)
	burn_decay_t = burn_keep
	burn_src = src
	# 刚点着先等一个完整 tick，别在同一帧里连跳两次
	if burn_dot_t <= 0.0:
		burn_dot_t = BURN_TICK


# 把火一把掐了。现在只有「层数自然烧完」会走到这儿——
# 焰苇球的爆炸从 2026-11-07 起不再清层（用户要求加强）
func clear_burn() -> void:
	burn_stacks = 0
	burn_dot_t = 0.0
	burn_decay_t = 0.0
	burn_src = null


# 挂上脆弱：mult 是受伤倍率（1.2 = 挨打多掉 20%），dur 是持续秒数。
# ⚠ 不叠加：倍率取 max、时长取 max。再加一发只是把时间续上去，
#   不会变成 ×1.44 —— 那会让连续两发手炮直接终结比赛
func add_brittle(mult: float, dur: float, src = null) -> void:
	if is_gone():
		return
	if mult <= 1.0 or dur <= 0.0:
		return
	brittle_mult = maxf(brittle_mult, mult)
	brittle_t = maxf(brittle_t, dur)
	brittle_src = src


func clear_brittle() -> void:
	brittle_mult = 1.0
	brittle_t = 0.0
	brittle_src = null


func is_brittle() -> bool:
	return brittle_t > 0.0 and brittle_mult > 1.0


# 把身上所有【负面状态】清干净。每把开始 / 回名单时由 main._restore_roster 统一调。
# ⚠ 以前这件事是 main 里手写几行的，漏了灼烧和脆弱 —— 于是一把打完回名单，
#   球身上还点着火，下一把开局就在烧。收进这里，以后加新 debuff 只改这一个地方
func clear_debuffs() -> void:
	stun_t = 0.0
	stun_keep = Vector2.ZERO
	stun_dir = Vector2.ZERO
	silence_t = 0.0
	launched_t = 0.0
	slows.clear()
	freeze_t = 0.0
	freeze_keep = Vector2.ZERO
	clear_burn()
	clear_brittle()
	flash = 0.0
	hit_cd = 0.0
	captured_by = null
	capture_off = Vector2.ZERO


# 禁锢 dur 秒。dir 只是兜底方向（球本来停着没速度时用），
# 有速度的球一律记下自己当前的走向，解开后原路继续
func apply_stun(dur: float, dir: Vector2) -> void:
	if is_gone():
		return
	if dur <= 0.0:
		return
	# 只在「从没被定住」这一刻记录方向：禁锢期间 vel 已经被归零，
	# 延长禁锢时再记就会把零方向存进去
	if stun_t <= 0.0 and vel.length() > 0.001:
		stun_keep = vel.normalized()
	if dur > stun_t:
		stun_t = dur
	if dir.length() > 0.001:
		stun_dir = dir.normalized()


# 提前解开禁锢（东皇球的压制中途结束时：自己死了 / 对方死了，别把人留在定身里）。
#   ⚠ 千万别直接把 stun_t 归 0 —— update 里「解开时把速度还回去」那一段是靠
#     `before > 0.0 and stun_t <= 0.0` 才触发的，归 0 之后那段永远进不去，
#     球的速度就一直停在 0，看上去像卡死了。所以留一个极小的尾巴，
#     让下一次 update 正常走「解开」那条路。
func release_stun() -> void:
	if stun_t > 0.0:
		stun_t = minf(stun_t, 0.001)


# ── 禁技：封住技能 dur 秒，并【当场】把正在放的技能收掉
#   `interrupt_skill()` 是子类各自实现的收招动作（清蓄力进度、清已经飞出去的弹、
#   停掉演出节点）。默认什么都不做——没有技能的球（毛猴、钢卷之外的纯被动）天然没事
func silence(dur: float) -> void:
	if is_gone():
		return
	if dur <= 0.0:
		return
	if dur > silence_t:
		silence_t = dur
	interrupt_skill()


# 提前解封（东皇压制提前断掉时，别让人带着剩下的禁技干站着）
func unsilence() -> void:
	silence_t = 0.0


# 现在能不能放技能。各球的施法入口一律先问这一句
func skill_blocked() -> bool:
	return silence_t > 0.0


# 现在正被某个球的强制位移推着飞（曼巴球肘击）。曼巴球靠它避免「一次肘击还没落地又被肘一次」
func launched_now() -> bool:
	return launched_t > 0.0


# ── 专属音乐：阵亡 / 赢下整局时放哪段曲子
#   返回 key（登记在 main.gd 的 MUSIC_KEYS 里），空字符串 = 不放。
#   默认两个都空：绝大多数球暂时没有专属音乐，谁有谁自己覆盖。
#   ⚠ 「赢」指的是【整局收尾时活到最后】，不是打死一个对手
func death_music() -> String:
	return ""


func win_music() -> String:
	return ""


# 子类覆盖：被禁技那一刻，正在放的技能当场收掉。
#   ⚠ 别把「复位」写成「把球的整个状态清空」：飞行中的弹、地上的阵算这一招的延续，
#     该收；已经结算完的 buff / 已经挂到别人身上的层数不动
func interrupt_skill() -> void:
	pass


# 开战时调用一次，让球按新参数把内部状态复位
func on_spawn() -> void:
	pass


# axis = Vector2(1,0) 表示翻转 x 分量，(0,1) 表示翻转 y 分量
func on_wall_hit(axis: Vector2) -> void:
	if axis.x != 0.0:
		vel.x = -vel.x
	if axis.y != 0.0:
		vel.y = -vel.y


# 碰到别的球时自己这一方要做什么
# 默认：按本体碰撞伤害扣对方血；子类想玩花活就覆盖它
#
# ⚠ 「对方是戟的假目标」时这里【不打】本体碰撞伤害：
#   戟不是一颗会动的球，它跟被钉的人【永远贴在一起】（假目标就摆在人身前
#   0.55 个半径处），要是按 0.18 秒一次的贴脸节拍扣，一秒能磨掉好几份。
#   用户 2026-11-25 定的口径是「被插中时，有碰撞伤害的球【一秒】对戟造成一次
#   碰撞伤害」—— 那一下由 trident.gd 自己按 1 秒一次的节拍结算（PIN_MASH_TICK），
#   走 pin_take_hit()，和这里的接触伤害不是同一本账。
#   子类自己的技能（音速冲刺、焰苇爆炸……）照旧能通过 on_contact 打到戟上。
func on_contact(other) -> void:
	if other != null and other.get("is_pin_proxy") == true:
		return
	# 被雪球卷在体内：不能攻击，也没有碰撞伤害（main 也已跳过碰撞对，这是双保险）
	if captured_by != null:
		return
	if not suppress_body_contact and contact_damage > 0.0 and world:
		world.damage(other, contact_damage * contact_scale, self)


# 记一次接触，返回「这一次该打几折」。main._collide 在触发 on_contact 之前调。
# 同一个对手在窗口内连续碰第 n 次 → CONTACT_DECAY 的 n 次方，最低 CONTACT_DECAY_MIN
# ⚠ `contact_decay_immune` 的球（钢卷）直接返回 1.0，**连 chain 都不记**：
#   它不需要这个历史，记了反而会在万一关掉标记时留下一段错误的连续次数
func note_contact(other) -> float:
	if other == null or other == self:
		return 1.0
	if contact_decay_immune:
		return 1.0
	var now: float = 0.0
	if world != null:
		now = float(world.game_time)
	var id: int = other.get_instance_id()
	var n: int = 0
	var rec = contact_chain.get(id)
	if rec is Array and now - float(rec[1]) <= CONTACT_DECAY_WINDOW:
		n = int(rec[0]) + 1
	contact_chain[id] = [n, now]
	return clampf(pow(CONTACT_DECAY, float(n)), CONTACT_DECAY_MIN, 1.0)


# 现在是不是完全免伤。默认看参数里的「免疫所有伤害」，
# 子类可以临时开盾（比如大炮球发射时）而不用改参数
func immune_now() -> bool:
	return invulnerable


# 这一下最多能扣多少血。默认原样放行（不封顶）。
#   main.damage() 在【减伤之前】调它，一次结算只调一次 ——
#   所以实现里可以在这里直接扣掉自己的「挨打额度」，它就是额度闸门本身。
#   返回 0 = 这一下整份吃掉（等效抗伤照记，跟无敌期一个口径），
#   返回中间值 = 只吃这么多，剩下的挡掉。
#   光之女皇球开太阳舞时用它做「整段演出最多吃 N 点」。
func damage_cap(amount: float) -> float:
	return amount


# 血量下限：结算完这一下，hp 不许低于这个数。默认 0.0（会死）。
#   main.damage() 在扣血那一刻调它。返回 > 0 就是「这一下打不死我」。
#   光之女皇球在白光状态放太阳舞期间用它兜底 0.1（用户 2026-11-07：
#   「白光状态下释放太阳舞期间不会死亡，血量最低降至 0.1」）。
#   ⚠ 只影响「会不会死」，不改变伤害记账（承伤/飘字照旧）。
func hp_floor() -> float:
	return 0.0


# 挨完一下之后的通知：扣血已经发生、统计已经记完，main.damage() 在死亡判定之前调。
#   默认什么都不做 —— 绝大多数球一行都不用改。
#   东皇球用它把挨到的伤害【一比一】转给被自己压制的人（用户 2026-11-07）。
#   ⚠ amount 是【最终真正扣掉的血】（额度 / 减伤 / 取整之后），不是原始值；
#     被盾吃掉的、无敌期挨的、根本打不动的那些【不会走到这里】。
#   ⚠ 在死亡判定之前：这一下把人打死，转嫁也照样要落地。
func on_damage_taken(_amount: float, _source) -> void:
	pass


# 这一刻算不算「推不动的大家伙」。碰撞解算里当锚点的那一方：
# 自己路线不变、把对方顶开。
# 默认是 false：真正推不动的两种情况（无限质量、正定身）在 main.gd 的
# _is_anchor 里单独判。这里留的口子是给「临时当锚点」用的——
# 耄耋球扑出去那一段会顶上这个身份，用来实现「撞开一切、自己不停」。
# 它和 infinite_mass 是两回事：后者是玩家参数，运行时乱改会污染存档
func is_anchor() -> bool:
	return false


# 对方是不是队友。没队伍（0）的球谁都不是队友，照样互相打
func is_ally(other) -> bool:
	if other == null or other == self:
		return false
	return team != 0 and other.team == team


# 「打不出伤害」的自己人 —— main.damage() 拿它当无友伤的判据。
# 默认就是 is_ally()，其它球一个字节都没变。
#
# ⚠ 召唤物必须覆盖这个：1v1 / 自由混战的 team 全是 0，is_ally() 一律判敌人，
#   于是芙芙和水侍之间、水侍和水侍之间会互相扣血
#   （用户 2026-11-14 报的 bug：「召唤物之间有友伤」）。
#   加这一层钩子而不是去改 is_ally()，是因为 is_ally() 被几十个球当「是不是同队」
#   到处用，改它会连累所有索敌/护盾判定
func is_friendly(other) -> bool:
	return is_ally(other)


# ═══════════════════════════════════════════════════════════════
#  被海皇的戟钉住时的「优先索敌」
#
#  用户 2026-11-25：「三叉戟有血条，且对于被插中的人是优先索敌，
#  比如法战球就应该不停的砍三叉戟」。
#
#  做法：钉住我的那把戟会往我身上挂一个【假目标】(pin_proxy，见 balls/pin_proxy.gd)，
#  它的 pos 就是戟尖在世界里的位置，对外装成一颗球（有 pos / radius / is_gone）。
#  我这边只要寻敌时先看 pin_foe()，就是把第一目标换成了那把戟；
#  命中结算的循环改用 foe_pool()，戟才会真的挨打。
#
#  ⚠ 假目标【不进 world.balls】：balls 被三十多处当「参赛者集合」遍历，
#    塞进去会连累名单、结算、锁敌、碰撞、血条一大片，得不偿失。
#    所以只有「想要优先索敌」的那几条路需要显式问一句 pin_foe()。
var pin_by = null        # 钉住我的那把戟（海皇本体），没有就是 null
var pin_proxy = null     # 给优先索敌用的假目标，没有就是 null

# 「我是海皇插着的那把戟的假目标」的身份标记。
#   ⚠ 只有 entities/pin_proxy.gd 会把它置 true，真球永远是 false。
#   main.damage() 靠它把伤害分给戟的血条 —— 【不能】按方法名判：
#   海皇本体自己也有 pin_take_hit()（它是收伤害的那一头），
#   按 has_method 判会让海皇挨打时也拐进戟血条里，当场变成无敌
#   （用户 2026-11-25 抓到的 bug）。
var is_pin_proxy := false


# 被钉住：戟把假目标挂过来（由 trident.gd 调）
func pin_attach(holder, proxy) -> void:
	pin_by = holder
	pin_proxy = proxy


# 自由了：摘掉假目标
func pin_detach() -> void:
	pin_by = null
	pin_proxy = null


# 「优先索敌」的唯一入口：被钉住就返回那把戟的假目标，否则 null。
#   各球寻敌的第一行调这个就对了
func pin_foe():
	if pin_proxy == null or not is_instance_valid(pin_proxy):
		return null
	if pin_proxy.is_gone():
		return null
	return pin_proxy


# 这一帧能被我打到的目标池 = 场上所有球；被钉住时【再加上那把戟】。
#   命中结算的循环写 `for b in foe_pool():` 就自动两头都打得到，
#   没被钉的时候它原样返回 world.balls —— 一个字节的额外开销都没有
func foe_pool() -> Array:
	var pf = pin_foe()
	if pf == null:
		return world.balls if world != null else []
	var out: Array = world.balls.duplicate()
	out.append(pf)
	return out


# ═══════════════════════════════════════════════════════════════
#  数据栏（对局右侧）显示什么
#
#  用户 2026-11-15：「右侧只留血量 + 当前 buff + 技能 CD，无效信息都不要」。
#  所以把「显示什么」做成两个约定好的钩子，画法归 main，内容归球自己：
#
#    hud_buffs()  → [[文字, 颜色], ...]          胶囊标签
#    hud_skills() → [{"name": "火雨", "left": 3.2, "total": 15.0}, ...]
#
#  ⚠ 两个都【默认不空手】：buff 这份直接把基类自带的 debuff 全列出来，
#    三十多颗球一行都不用改就有状态显示；技能那份默认空数组 =
#    这颗球没有主动技能，那就不画技能行，而不是画一行空白。
# ═══════════════════════════════════════════════════════════════
func hud_buffs() -> Array:
	var out: Array = []
	if not alive:
		return out

	# 一档一档来：越「要紧」的排越前面，人一眼先看到致命的那个
	if immune_now():
		out.append(["无敌", Color(1.0, 0.86, 0.36)])
	if shield_charges > 0:
		out.append(["护盾 %d" % shield_charges, Color(0.55, 0.78, 1.0)])
	if freeze_t > 0.0:
		out.append(["冻结 %.1fs" % freeze_t, Color(0.58, 0.9, 1.0)])
	if stun_t > 0.0:
		out.append(["禁锢 %.1fs" % stun_t, Color(0.86, 0.6, 1.0)])
	if silence_t > 0.0:
		out.append(["封技 %.1fs" % silence_t, Color(0.78, 0.62, 1.0)])
	if burn_stacks > 0:
		out.append(["灼烧 %d" % burn_stacks, Color(1.0, 0.55, 0.26)])
	if brittle_t > 0.0:
		out.append(["脆弱 x%.2f" % brittle_mult, Color(0.96, 0.45, 0.72)])
	# 减速可能叠好几层：只报叠得最狠的那一层，不然一排胶囊全是「减速」
	var cut := 0.0
	for s in slows:
		cut = maxf(cut, float(s.get("cut", 0.0)))
	if cut > 0.0:
		out.append(["减速 %d%%" % int(round(clampf(cut, 0.0, 0.95) * 100.0)),
			Color(0.55, 0.72, 1.0)])
	return out


func hud_skills() -> Array:
	return []


# ── 弹药类（可被屏障挡下的飞行物）统一入口 ─────────────────────────────
# 用户 2026-11-07：「法战球可抵挡的技能类型都属于弹药类，把以前就可以格挡的
#   都归属到弹药类，包括女皇的永恒彩虹也属于弹药」。
#
# 约定：每项 = { "pos": Vector2 当前位置,
#               "vel": Vector2 可选 —— 只用来判「是不是朝我飞来」，
#                      是方向就行（不要求真速度）；**缺省 = 不做朝向判定**,
#               "kind": String 中文类型名（火球 / 霰弹 / 巨石 / 奇点弹 / 棒子 / 流星）,
#               "id": int 在这颗球自己那套数组里的下标（击碎时要靠它杀那一颗） }
#
# 默认实现直接扫老字段名，**所有以前就能被格挡的球都不用改代码就归到弹药类里来**；
# 结构特殊的（大圣的棒子、女皇的永恒彩虹）自己覆盖。
const AMMO_LEGACY_KEYS := ["bolts", "pellets", "rocks", "bombs"]


func ammo_list() -> Array:
	var out: Array = []
	for key in AMMO_LEGACY_KEYS:
		var arr = get(key)
		if arr == null or not (arr is Array):
			continue
		for i in arr.size():
			var s = arr[i]
			if not (s is Dictionary):
				continue
			var sp = s.get("p")
			if sp == null:
				sp = s.get("pos")
			var sv = s.get("v")
			if sv == null:
				sv = s.get("dir")
			if sp == null or sv == null:
				continue
			out.append({"pos": sp, "vel": sv, "kind": _ammo_kind(key), "id": i})
	return out


func _ammo_kind(key: String) -> String:
	match key:
		"bolts": return "火球"
		"pellets": return "霰弹"
		"rocks": return "巨石"
		"bombs": return "奇点弹"
	return key


# 现在实际该跑多快。默认就是配置的移动速度；
# 会临时加速的球（音速球冲刺）覆盖它，这样不用去改 travel_speed 本身
func speed_now() -> float:
	return travel_speed


# ── 碰撞半径 ──
# 参与球与球之间物理碰撞的那个半径。默认就是本体半径。
# 只有「身上套了一圈比本体大的实心东西」的球才变大（宇宙球的次数护盾就是），
# 表现是别的球会被那圈东西顶开、贴不到本体上。
#
# ⚠ 这是【物理】半径，不是伤害判定半径：挨打、被击中、进范围这些照旧看 radius。
#   墙也不受它影响 —— 护盾是软的力场，不该把球从墙上顶离。
func collision_radius() -> float:
	if shield_up():
		return shield_radius()
	return radius


# ── 命中半径（挨打 / 被技能扫到用的那个圈）──
# 默认就是 radius。**所有攻击方判定「有没有打到人」一律问这个**，别直接读 radius。
#
# ⚠ 为什么单独开一个：有的球在某些阶段里身体会缩（龙卷球强化时缩到一半），
#   但 radius 是【存档参数】，运行时改它迟早会被 _save_roster() 存成永久值，
#   玩家的数值就废了（2026-11-07 栽过一次，绝不重来）。
#   所以「看起来多大」和「实际多好打」都用这个只读的函数表达，radius 永远不动。
#
# ⚠ 跟 collision_radius() 的区别：那个是【物理顶撞】半径（护盾比本体大一圈时用的），
#   这个是【挨打】半径。龙卷缩小的时候两个都该小，但语义不要混。
func hit_radius() -> float:
	return radius


# 弹药撞「可阻挡实体」（笼壁这类 contact_prop）—— 就地改 b 的 pos/vel，返回 true = 弹开了。
#   协议：实体实现 block_projectile(b, pad)。
#   ⚠ 笼壁是 contact_prop 不是球，所以不能走 foe_pool 那一套；这是专门的入口。
func bounce_off_props(b, pad: float) -> bool:
	if world == null:
		return false
	var hit := false
	for pr in world.contact_props:
		if pr == null or not is_instance_valid(pr):
			continue
		if not pr.has_method("block_projectile"):
			continue
		if pr.block_projectile(b, pad):
			hit = true
	return hit


# 球被技能【硬推】的时候撞「可阻挡实体」（笼壁这类 contact_prop）。
#   from = 这一步之前的位置，want = 想去的位置，dir = 推的方向（长度保留）
#   返回 {pos, dir, hit}
#
#   ⚠ 跟上面 bounce_off_props 不是一回事：那个服务【弹体】（东西自己有 pos/vel）；
#     这个服务【球的强制位移】——位移和方向都由技能自己保管（曼巴的 _hit_dir），
#     球身上的 vel 根本没人看，所以必须把位移和方向一起交出去修。
#   实体协议：block_shove(from, want, pad, dir)。
func shove_off_props(from: Vector2, want: Vector2, pad: float, dir: Vector2) -> Dictionary:
	var res := {"pos": want, "dir": dir, "hit": false}
	if world == null:
		return res
	for pr in world.contact_props:
		if pr == null or not is_instance_valid(pr):
			continue
		if not pr.has_method("block_shove"):
			continue
		var got: Dictionary = pr.block_shove(from, res["pos"], pad, res["dir"])
		res["pos"] = got["pos"]
		res["dir"] = got["dir"]
		if bool(got["hit"]):
			res["hit"] = true
	return res


# 线段有没有被「可阻挡实体」（目前就是囚笼壁）挡住。
#   ⚠ 只问 contact_props 的 segment_block()，【不碰】法战的屏障名单
#     （那是 barrier_block 的活，名单是硬的，别混）。
#   给「一帧瞬移一段距离、撞了就消失」的弹体用：魔术线这类。
func blocked_by_props(from: Vector2, to: Vector2) -> bool:
	if world == null:
		return false
	for pr in world.contact_props:
		if pr == null or not is_instance_valid(pr):
			continue
		if not pr.has_method("segment_block"):
			continue
		if pr.segment_block(from, to) != null:
			return true
	return false


# ── 次数护盾（通用机制）────────────────────────────────────────
# 整下吞掉一次伤害。由 main.damage() 在扣血之前问一句：
#   返回 true  = 这一下被盾吃了 → 不扣血、不给进攻方记伤害、不算「打到人」
#   返回 false = 没盾/没吃掉 → 照常结算
# 默认没有盾 —— 得显式 grant_shield() 才有。
func shield_absorb(_amount: float) -> bool:
	if shield_charges <= 0:
		return false
	shield_charges -= 1
	shield_flash = 1.0
	on_shield_absorbed()
	if shield_charges <= 0:
		shield_charges = 0
		shield_max = 0
		on_shield_broken()
	return true


# 现在身上有没有盾
func shield_up() -> bool:
	return shield_charges > 0


# 盾的半径。
# ⚠ 跟着本体半径走：本体胀大、缩小，盾也跟着变，
#   「盾始终略大于球」这条才恒成立（钢卷那种会长大的球尤其需要）
# ⚠ shield_floor 是【保底倍数】不是增量：给队友套盾时用它把盾撑到 1.65 倍，
#   而队友自己那个 shield_scale 参数（宇宙球有）照样说话 ——
#   两个宇宙球组队时，队友的盾还是 1.65 倍，不会变成 1.65+1.65。
func shield_radius() -> float:
	return radius * clampf(maxf(shield_scale, shield_floor), 1.0, 4.0)


# 套一层盾。n = 能吞几次；floor_scale = 盾半径的保底倍数
# ⚠ 直接盖上去：身上原来有没有盾都照盖（用户 2026-11-01 明确：
#   「盾是直接刷到队友身上的，不考虑能不能接住」）
func grant_shield(n: int, floor_scale: float = 0.0) -> void:
	if n <= 0:
		return
	shield_charges = n
	shield_max = n
	shield_floor = maxf(floor_scale, 0.0)
	shield_flash = 1.0
	on_shield_raised()


# 刚套上盾
func on_shield_raised() -> void:
	pass


# 盾刚被啃掉一次（次数还剩着）
func on_shield_absorbed() -> void:
	pass


# 盾被打光了（次数归零）
func on_shield_broken() -> void:
	pass


# 挨打实际承受的比例。1.0 = 全额吃；0.8 = 只吃八成（免伤 20%）
# 和 immune_now 的区别：免疫是全不吃，这个是按比例打折，血量/飘字/统计都按打完折的数走
func damage_mult() -> float:
	return 1.0


# 免伤穿透（钢铁侠球被动）：对免伤 / 无敌 / 整份档掉的目标，按比例穿掉一部分防御。
#   0.0 = 不穿（默认，别的球一个像素都不影响）；0.2 = 穿 20%：
#     对方 50% 免伤（damage_mult 0.5）→ 有效免伤 (1-0.5)×(1-0.2)=40%（只吃 0.6 倍伤害）；
#     无敌 / 整份挡掉（按 100% 免伤算）→ 只吃 20% 伤害。
#   main.damage() 里读的是【进攻方 source】的这个值
func damage_pierce() -> float:
	return 0.0


# 打出去实际放大的倍数。1.0 = 原样；1.25 = 伤害 +25%
# 伤害在 main.damage() 里统一乘上去，所以本体碰撞、技能、持续伤害一个都跑不掉。
# 加成算在「减伤之前」，所以对方的等效抗伤也会跟着涨——本来就是打得更重了
func out_damage_mult() -> float:
	return 1.0 + clampf(dmg_bonus, 0.0, 9.0)


# 参数被改写时由 main 回调一次（参数页改动、读存档、套模板都会走这里）。
# 给「参数之间要联动」的球用：比如钢卷的半径一改，基准半径得跟着改。
#
# ⚠ 别想着用 `_set()` 去拦 —— GDScript 对【脚本自己声明的变量】是直接赋值的，
#   `_set()` 根本不会被调用。钢卷的 base_r 就是这么被坑了整整一版：
#   参数页把半径改成 100，下一帧就被 _reset_growth 掰回 92，连存盘写的都是 92。
func on_param_changed(_key: String, _v) -> void:
	pass


# 回血。直接加血，不走 damage() 那条线：
# 所以免伤、无敌、友伤拦截、等效抗伤统计统统不掺和——回血就是回血。
# 返回真正回了多少（满血时是 0），界面想只在真回上去的时候飘字就靠它
func heal(amount: float) -> float:
	if not alive or amount <= 0.0:
		return 0.0
	var before: float = hp
	hp = minf(max_hp, hp + amount)
	var got: float = hp - before
	if got > 0.0:
		heal_total += got
	return got


# 存盘时记下来的半径。默认就是当前半径；
# 会临时变大的球（钢卷随时间长体积）覆盖它，返回玩家设定的基准值，
# 不然一存盘就把变大后的尺寸写进存档了
func radius_for_save() -> float:
	return radius


# ── 技能埋点（结算页的「技能命中率」用它）
# 各球在自己技能【真正打出去】的那一刻调一次 note_skill_cast()。
# 打中的次数不用自己数：技能伤害调 world.damage(..., is_skill=true) 时，
# main 会回头给这里记一次命中。这样「发动」和「命中」不会各数各的、数岔了。
func note_skill_cast() -> void:
	skill_cast += 1


## 技能真的打到人时由 main.damage(is_skill=true) 回调

# ── 技能方向埋点（回放录制用）──
# 各球在「技能朝某个方向发出去」的那一刻调一次 log_skill_dir(方向弧度, "技能名")。
# 只在录制时记一笔（球、时间、角度、标签）；没在录制就是一次空查询。
# 方向用弧度（和 vel.angle() 一致），main 那边统一转成度存文件。
func log_skill_dir(dir: float, tag: String) -> void:
	if world != null:
		world.rec_skill_dir(self, dir, tag)
func note_skill_hit() -> void:
	skill_hit += 1


## 技能命中率 0..1。一次都没发动过返回 -1，界面显示「—」
func skill_accuracy() -> float:
	if skill_cast <= 0:
		return -1.0
	return clampf(float(skill_hit) / float(skill_cast), 0.0, 1.0)


# 回名单 / 开新一局之前调用一次：把只在战斗里才存在的临时状态收回默认
func on_battle_reset() -> void:
	pass


# ── 图鉴用：这个球是干什么的。子类各自覆盖，写成人话，别写代码注释
func codex_intro() -> String:
	return ""


# 图鉴里的要点，一条一个字符串，显示时前面自动加「·」
func codex_points() -> Array:
	return []


# 现在是不是要钉死不动（蓄力、被禁锢之类）。true 的时候：
#   速度每帧归零、不被别的球推动、撞墙不打转
func stays_still() -> bool:
	return stun_t > 0.0


# 缩略图模式（球库 / 名单 / 图鉴）：true 表示此刻正按「半径贴边」缩放画一颗球，
# 不是战场。剑、巨石、光矢这类会伸到格子外面的东西别画 —— 画了也只会被裁成半截。
# ⚠ 由 main._draw_ball_icon 进出时成对设置，别在别处手动改
var icon_mode := false


# 外形不按圆球画的球（贴了自己那张脸的），覆盖成 true：
# main 就不画实心圆、描边和受击闪白了，球体长什么样全由 draw_extra 负责。
# 碰撞、冰壳、霜边、队伍光环照旧按 radius 那个圆算，一秒都不变
func has_custom_body() -> bool:
	return false


# 自定义身体可能比 radius 往外冒（魔术球的礼帽顶到 1.24r、精灵的枝条也出圈）。
# 球库 / 图鉴的格子按 radius 贴边缩放，冒出去的部分会被裁掉 ——
# 这里报一个「视觉半径是 radius 的几倍」，图标就整体缩一档。
# ⚠ 默认 1.0：没覆盖的球一个像素都不动。
func icon_margin() -> float:
	return 1.0


# 普通圆球的图标里要不要再叠自己的装饰层（draw_extra / draw_overlay）。
# 默认 false：大多数球的 draw_extra 是「战场上的东西」（弹体、轨迹），图标里不该出现。
# 例：钢铁侠球的球面部件（泊位、胸灯、手炮）全在 draw_extra / draw_overlay 里，
# 不开这个开关的话球库里只能看到一个纯色圆（2026-12-28 用户报的「还在用色块」）。
# ⚠ 开着的时候图标绘制期间 icon_mode 一定是 true，draw_overlay 里要按图标态走。
func icon_shows_decor() -> bool:
	return false


# 这个球还算不算「场上站着的一颗球」：
#   死了（alive=false），或者正在亡语（大圣本体 0 血、等毛猴全灭，alive 还是 true）。
# 索敌要跳过它、技能也别往它身上套 —— 对别人来说跟已经消失了完全一样。
# ⚠ 千万别拿 alive 直接判：亡语期间 alive 仍是 true（那是给死亡结算用的），
#   会变成一颗看不见的球在抢仇恨、吃减速。
func is_gone() -> bool:
	return not alive or pending_death


# 致命一击的接管钩子。默认 false = 照常死亡结算。
# 大圣这类「亡语」球返回 true，表示这一下它自己接管：
# 本体死了但【不结算】（不进死亡顺序、不记人头），
# 改成变出毛猴，等毛猴全灭了再回来找 main 正式结算。
# ⚠ 返回 true 时 main 不碰 hp / alive / death_order，全归这个球自己管
func on_lethal() -> bool:
	return false


# 现在是不是被冻住（速度打成 0）。对外一律问这个，别直接读 freeze_t：
# 有的球有那么一段「冻不住」的时候（耄耋球扑出去那一下），
# 它覆盖这里返回 false，冻在身上的冰照样走倒计时、就是停不下它
func frozen_now() -> bool:
	return freeze_t > 0.0


# 画在球体下方的东西（激光、光柱之类），由 main 在画球之前统一调用
func draw_under(_ci, _font) -> void:
	pass


# 把存档里的一整套参数灌进一颗球。
#   ⚠⚠ 这是【唯一】的入口：游戏读档、套模板、以及 _工具 下的自检/基准/出图脚本
#   都必须走这里。以前这段代码是 main._apply_saved() 的私有实现，测试脚本拿不到，
#   于是它们 new() 出来的球全是「代码默认值」—— 跟玩家调好的数值完全对不上，
#   量出来的性能、出出来的图、跑出来的断言都不是玩家那套（2026-11-13 因此把
#   塔露拉的血量当成 240 报给玩家）。提成静态函数就是为了谁都能复用同一段代码。
#   ps 里的键名与 param_defs() 的 key 一一对应；缺的键保持球自己的默认值。
static func apply_saved_params(b, ps: Dictionary) -> void:
	for def in b.param_defs():
		var k: String = def["key"]
		if not ps.has(k):
			continue
		var v = ps[k]
		match str(def.get("type", "num")):
			"color":
				b.set(k, Color(str(v)))
			"num":
				b.set(k, float(v))
			"bool":
				b.set(k, bool(v))
			_:
				b.set(k, str(v))
		# 读档/套模板也走一次联动，不然「钢卷改过半径再重启」还是会退回基准值
		b.on_param_changed(k, b.get(k))
	# 血量配置项同时是满血值
	if ps.has("hp"):
		b.max_hp = float(ps["hp"])


# ═══════════════════════════════════════════════════════════════
#  参数面板定义
#  返回一组参数描述，界面会照着自动生成控件。
#  子类覆盖时先调 super.param_defs()，再 append 自己特有的项。
#  type: text / num / bool / color
# ═══════════════════════════════════════════════════════════════

func param_defs() -> Array:
	return [
		{"key": "display_name", "label": "名字", "type": "text"},
		{"key": "color", "label": "颜色", "type": "color"},
		# 队伍在参数页里是专门的一排按钮，不是普通的数字框
		{"key": "team", "label": "队伍（0 = 无）", "type": "num", "min": 0.0, "max": 4.0, "step": 1.0},
		{"key": "radius", "label": "半径", "type": "num", "min": 10.0, "max": 300.0, "step": 1.0},
		{"key": "hp", "label": "血量", "type": "num", "min": 1.0, "max": 9999.0, "step": 1.0},
		{"key": "travel_speed", "label": "移动速度", "type": "num", "min": 10.0, "max": 1500.0, "step": 1.0},
		{"key": "mass", "label": "质量", "type": "num", "min": 1.0, "max": 5000.0, "step": 1.0},
		{"key": "infinite_mass", "label": "质量无限大", "type": "bool"},
		{"key": "contact_damage", "label": "本体碰撞伤害", "type": "num", "min": 0.0, "max": 200.0, "step": 0.1},
		{"key": "rear_contact_angle", "label": "追尾判定角度（0 = 关闭）", "group": "碰撞", "type": "num", "min": 0.0, "max": 60.0, "step": 1.0},
		{"key": "rear_contact_reset_gap", "label": "重新计伤所需球面间距", "group": "碰撞", "type": "num", "min": 0.0, "max": 200.0, "step": 1.0},
		{"key": "invulnerable", "label": "免疫所有伤害", "type": "bool"},
	]


# 额外绘制，ci 是 CanvasItem，直接用 ci.draw_xxx
func draw_extra(_ci, _font) -> void:
	pass


# 画身上的护盾。由 main 在画完球体和队伍标记之后统一调用
#（谁身上有盾就画谁的 —— 宇宙球自己刷的、以及它给队友刷的，都走这一条）
#
# ⚠ 护盾是「最外面那一圈」，所以画在球体之上、队伍标记之下（标记更外）
# ⚠ 样式全场统一：六边形力场 + 底部一排小点表示还能吞几次
func draw_shield(ci) -> void:
	if not shield_up():
		return
	var sr: float = shield_radius()
	var k: float = shield_flash
	var rim := Color(0.62, 0.88, 1.0, 0.55 + 0.35 * k)

	ci.draw_circle(pos, sr, Color(0.40, 0.70, 1.0, 0.05 + 0.10 * k))

	# 六边形网格：平顶六边形铺满整个圆，圆外的跳过
	var hr: float = sr / 3.0
	var hw: float = sqrt(3.0) * hr
	var dv: float = hr * 1.5
	var gc := Color(0.58, 0.84, 1.0, 0.09 + 0.18 * k)
	for iy in range(-3, 4):
		var cy: float = float(iy) * dv
		var xoff: float = hw * 0.5 if (iy % 2 != 0) else 0.0
		for ix in range(-4, 5):
			var c := Vector2(float(ix) * hw + xoff, cy)
			if c.length() > sr - hr * 0.5:
				continue
			_draw_hex(ci, pos + c, hr * 0.92, gc)

	ci.draw_arc(pos, sr, 0.0, TAU, 64, rim, 3.4)
	ci.draw_arc(pos, sr - 3.2, 0.0, TAU, 64, Color(0.90, 0.97, 1.0, 0.22 + 0.3 * k), 1.4)

	# 剩余次数：盾的底部排一排小点，亮的 = 还能吞几次
	var n: int = maxi(1, shield_max)
	for i in n:
		var u: float = (float(i) + 0.5) / float(n)
		var ang: float = PI * 0.5 + (u - 0.5) * PI * 0.86
		var dot_p: Vector2 = pos + Vector2(cos(ang), sin(ang)) * (sr - 10.0)
		if i < shield_charges:
			ci.draw_circle(dot_p, 4.4, Color(0.78, 0.94, 1.0, 0.95))
		else:
			ci.draw_circle(dot_p, 3.4, Color(0.35, 0.45, 0.58, 0.30))


func _draw_hex(ci, c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 6:
		var a: float = TAU * float(i) / 6.0
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	pts.append(pts[0])
	ci.draw_polyline(pts, col, 1.6)
