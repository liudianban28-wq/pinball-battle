extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  圣剑球
#
#  一个穿着暗金甲、手里握着一把剑的球，两个阶段，都是【先慢后快、到顶后保持】：
#
#  ① 挥剑   —— 开局 3 秒一剑，用 phase1_swings（默认 4 剑）一剑一剑地加速到最快 0.1 秒，
#              之后保持 0.1 秒一直挥到 phase1_time（默认 10 秒）结束才转阶段。
#              10 秒是不能提前的。想改成「按秒数加速」就把 swings 填 0、ramp 填秒数
#  ② 天降   —— 同一套形状：起步 1.5 秒一砸，用 phase2_swings（默认 4 砸）加速到
#              上限 0.1 秒，之后保持这个密度砸下去。
#              举剑蓄力散发圣光，锁定场上血量最多的敌人，从天上砸一把巨剑做定点范围伤害。
#              每 sky_every 次出手砸一次地（默认每次都砸）
#
#  ⚠ 施法（举剑蓄力）期间【照常移动】，不站定。
#    站着不动看着很傻，而且会被当成靶子
# ═══════════════════════════════════════════════════════════════

enum Phase { SWING, SKY }

# ── 可调参数
# ① 挥剑阶段的节奏，一条直线：
#   开局等 base 放第一剑 → 用 accel 秒把间隔从 base 匀速压到 min
#   → 到顶后按 min 保持 hold 秒 → 转阶段
var phase1_interval_base := 3.0   # 开局间隔（第一剑要等多久）
var phase1_interval_min := 0.3    # 上限攻速（最快间隔）
var phase1_accel := 10.0           # 从开局间隔加速到上限要用几秒
var phase1_hold := 5.0            # 到达上限后再保持几秒才转阶段

# ② 天降阶段：同一条直线（没有保持段，一直打到战斗结束）
var phase2_interval_base := 4.0   # 开局间隔
var phase2_interval_min := 1.5    # 上限攻速
var phase2_accel := 3.0           # 加速到上限要用几秒
var sky_every := 1                # 二阶段 · 近战够不着人时才举剑砸地（0＝永不砸，只出剑法）

# ── 二阶段剑招（2026-12-12 用户：二阶段可以用剑刺或挥砍，比一阶段弱一些）──
#   ⚠ 这两个都比一阶段的 swing_* 弱：二阶段的强度主要给天降巨剑，
#     普通剑招只是「砸地之间还有东西在动」，不能和天降一个量级。
var p2_swing_range := 210.0      # 二阶段挥砍 · 够到多远
var p2_swing_damage := 1.8       # 二阶段挥砍 · 伤害
var p2_swing_deg := 110.0        # 二阶段挥砍 · 扇形张角（度）
var poke_chance := 0.5           # 二阶段出手时用「剑刺」的比例（0＝全挥砍，1＝全刺）
var poke_damage := 2.2           # 剑刺 · 伤害
var poke_range := 260.0          # 剑刺 · 刺多远
var poke_width := 24.0           # 剑刺 · 判定半宽（等于剑尖那一段的粗细）
var poke_time := 0.30            # 剑刺 · 画面时长（残影留多久）

# ── 二阶段两种剑招各自的攻速（2026-12-13 用户：挥砍和刺的攻速要能单独设置）──
#   ⚠ 0 = 跟着 phase2_interval_base/min/accel 那条加速曲线走（老手感不变）；
#     填了正数就固定按这个秒数出手，曲线对那一招不再生效
var p2_swing_interval := 0.0     # 二阶段挥砍 · 每次间隔（秒，0＝跟曲线）
var poke_interval := 0.0         # 剑刺 · 每次间隔（秒，0＝跟曲线）

# ② 天降附带定身：二阶段被打中的人，扣血同时原地站一会儿（速度打成 0）
var sky_root_time := 0.5          # 被打中定身几秒（0＝不定身）

# ① 挥剑
var swing_range := 300.0       # 剑能够到多远
var swing_deg := 150.0         # 扇形张角（度）
var swing_damage := 3.0        # 挥中一下掉多少血
var swing_time := 0.22         # 挥一剑的画面时长

# ② 天降巨剑
var sky_range := 200.0         # 砸下来的范围半径
var sky_damage := 5.0         # 范围内吃多少
var sky_charge := 0.5         # 举剑蓄力多久才砸
var sky_fall := 0.22           # 巨剑下落那一下多久

# 圣剑外形（球身上握着那一把，只受这两个管。以前还有个「整体缩放」，跟长/粗三重重复，已删）
var blade_len := 100.0         # 剑多长
var blade_width := 12.0        # 剑身多宽 = 多粗

# ② 圣光：从剑上发出来的那道光
#   ⚠ 光柱的起点是【剑尖】、方向是【剑的朝向】、粗细跟着【剑身宽】走，
#     所以它永远贴在剑上，不会飘在球心当一根独立的柱子
var beam_len := 520.0          # 剑尖射出去的光柱有多长
var beam_width := 0.55         # 光柱多粗（相对剑身宽度的倍数）
var blade_glow := 1.0          # 举剑/砸剑时剑自己发多亮（0＝不发光）
var blade_glow_idle := 0.30    # 二阶段平时剑身上的底光（0＝只有蓄力才亮）
var sky_blade_glow := 1.0      # 天上那把巨剑发多亮（0＝不发光）

# ── 运行时状态
var phase: int = Phase.SWING
var phase_t := 0.0             # 当前阶段已经打了多久
var swing_count := 0           # 本阶段已经出手几次（二阶段用来数什么时候插天降）
var atk_t := 0.0               # 距下次出手还有多久
var interval := 3.0            # 当前这次用多长的间隔

var face := Vector2.RIGHT      # 剑朝哪
var swing_anim := -1.0         # 挥剑进度 0..1，-1 = 没在挥
var glow := 0.0                # 身上的圣光强度 0..1
var holy := 0.0                # 技能释放那一下的闪白 0..1

var sky_pending := false       # 正在举剑蓄力
var sky_t := 0.0
var sky_target := Vector2.ZERO
var sky_drop := -1.0           # 巨剑下落进度 0..1，-1 = 没在落
var sky_hit_done := false

var slashes: Array = []        # 挥剑的残影 {o, dir, t, range, deg}
var thrusts: Array = []        # 剑刺的残影 {o, dir, t, len}
var mists: Array = []          # 雾化圣光 {t}
var crashes: Array = []        # 砸地冲击 {p, t}
var debris: Array = []         # 砸地飞溅的碎石 {p, v, t, r}

const SLASH_LIFE := 0.30
const MIST_LIFE := 0.60        # 雾化圣光散开要多久
const CRASH_LIFE := 0.85       # 砸地冲击余波多长
const DEBRIS_LIFE := 0.75

# 上一次真出的招 —— 决定下一手等多久（两种剑招各自的攻速靠它挑）
const MOVE_NONE := 0
const MOVE_SWING := 1
const MOVE_POKE := 2
const MOVE_SKY := 3
var last_move: int = MOVE_NONE


func _init() -> void:
	display_name = "圣剑球"
	# 暗金甲：底色压暗，靠甲片缝和铆钉撑细节（太亮就没有金属感了）
	color = Color("#8a6a24")
	radius = 50.0
	hp = 80.0
	max_hp = 80.0
	mass = 60.0
	travel_speed = 540.0
	contact_damage = 0.0


func on_spawn() -> void:
	phase = Phase.SWING
	phase_t = 0.0
	swing_count = 0
	atk_t = 0.0
	interval = maxf(phase1_interval_base, 0.05)
	face = Vector2.RIGHT
	swing_anim = -1.0
	glow = 0.0
	holy = 0.0
	sky_pending = false
	sky_t = 0.0
	sky_drop = -1.0
	sky_hit_done = false
	slashes.clear()
	mists.clear()
	crashes.clear()
	debris.clear()


func on_battle_reset() -> void:
	on_spawn()


# 被压制时收招：举剑蓄力 / 半空的巨剑 / 挥剑残影，一样都不留
func interrupt_skill() -> void:
	sky_pending = false
	sky_t = 0.0
	sky_drop = -1.0          # 巨剑没落地就直接消失（它不是对象，只是一个进度）
	sky_hit_done = false
	swing_anim = -1.0
	# ⚠ atk_t 不归零（用户 2026-12-03）：封技只冻住读秒，解封后接着原来的进度，
	#   不再「重新等一个完整间隔」


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		# ── ① 一阶段 · 挥剑 ──────────────────────────────
		{"key": "phase1_interval_base", "label": "开局间隔（秒）", "type": "num", "min": 0.2, "max": 10.0, "step": 0.1, "group": G_P1},
		{"key": "phase1_interval_min", "label": "上限攻速（最快间隔，秒）", "type": "num", "min": 0.05, "max": 5.0, "step": 0.05, "group": G_P1},
		{"key": "phase1_accel", "label": "加速到上限要用几秒", "type": "num", "min": 0.0, "max": 60.0, "step": 0.5, "group": G_P1},
		{"key": "phase1_hold", "label": "到顶后保持几秒再转阶段", "type": "num", "min": 0.0, "max": 60.0, "step": 0.5, "group": G_P1},
		{"key": "swing_range", "label": "够到多远", "type": "num", "min": 40.0, "max": 800.0, "step": 10.0, "group": G_P1},
		{"key": "swing_deg", "label": "扇形张角（度）", "type": "num", "min": 10.0, "max": 350.0, "step": 5.0, "group": G_P1},
		{"key": "swing_damage", "label": "伤害", "type": "num", "min": 0.0, "max": 200.0, "step": 0.1, "group": G_P1},

		# ── ② 二阶段 · 天降 ──────────────────────────────
		{"key": "phase2_interval_base", "label": "★ 出手节奏 · 开局间隔（秒）", "type": "num", "min": 0.2, "max": 10.0, "step": 0.1, "group": G_SKY},
		{"key": "phase2_interval_min", "label": "★ 出手节奏 · 上限攻速（最快间隔，秒）", "type": "num", "min": 0.05, "max": 5.0, "step": 0.05, "group": G_SKY},
		{"key": "phase2_accel", "label": "出手节奏 · 加速到上限要用几秒", "type": "num", "min": 0.0, "max": 60.0, "step": 0.5, "group": G_SKY},
		{"key": "sky_every", "label": "★ 近战够不着人才砸地（0＝永不砸，只出剑法）", "type": "num", "min": 0.0, "max": 1.0, "step": 1.0, "group": G_SKY},
		{"key": "sky_range", "label": "范围半径", "type": "num", "min": 40.0, "max": 900.0, "step": 10.0, "group": G_SKY},
		{"key": "sky_damage", "label": "伤害", "type": "num", "min": 0.0, "max": 300.0, "step": 0.5, "group": G_SKY},
		{"key": "sky_charge", "label": "举剑蓄力（秒）", "type": "num", "min": 0.1, "max": 5.0, "step": 0.05, "group": G_SKY},
		{"key": "sky_root_time", "label": "打中的人定身几秒（0＝不定）", "type": "num", "min": 0.0, "max": 10.0, "step": 0.1, "group": G_SKY},

		# ── 二阶段剑招（挥砍 / 剑刺，两种各占一半）─────────
		{"key": "poke_chance", "label": "★ 用剑刺的比例（0＝全挥砍 1＝全刺）", "type": "num", "min": 0.0, "max": 1.0, "step": 0.05, "group": G_P2},
		{"key": "p2_swing_interval", "label": "★ 挥砍 · 每次间隔（秒，0＝跟出手节奏曲线）", "type": "num", "min": 0.0, "max": 10.0, "step": 0.1, "group": G_P2},
		{"key": "p2_swing_range", "label": "挥砍 · 够到多远", "type": "num", "min": 40.0, "max": 800.0, "step": 10.0, "group": G_P2},
		{"key": "p2_swing_damage", "label": "挥砍 · 伤害", "type": "num", "min": 0.0, "max": 200.0, "step": 0.1, "group": G_P2},
		{"key": "p2_swing_deg", "label": "挥砍 · 扇形张角（度）", "type": "num", "min": 10.0, "max": 350.0, "step": 5.0, "group": G_P2},
		{"key": "poke_interval", "label": "★ 剑刺 · 每次间隔（秒，0＝跟出手节奏曲线）", "type": "num", "min": 0.0, "max": 10.0, "step": 0.1, "group": G_P2},
		{"key": "poke_damage", "label": "剑刺 · 伤害", "type": "num", "min": 0.0, "max": 200.0, "step": 0.1, "group": G_P2},
		{"key": "poke_range", "label": "剑刺 · 刺多远", "type": "num", "min": 40.0, "max": 800.0, "step": 10.0, "group": G_P2},
		{"key": "poke_width", "label": "剑刺 · 判定半宽（多粗）", "type": "num", "min": 2.0, "max": 200.0, "step": 2.0, "group": G_P2},
		{"key": "poke_time", "label": "剑刺 · 残影时长（秒）", "type": "num", "min": 0.05, "max": 2.0, "step": 0.01, "group": G_P2},

		# ── 外观 · 剑与圣光（纯好看，不影响数值）──────────────
		{"key": "blade_len", "label": "身上剑 · 长度", "type": "num", "min": 20.0, "max": 400.0, "step": 5.0, "group": G_LOOK},
		{"key": "blade_width", "label": "身上剑 · 粗（剑身宽）", "type": "num", "min": 3.0, "max": 80.0, "step": 1.0, "group": G_LOOK},
		{"key": "beam_len", "label": "圣光 · 剑尖光柱有多长", "type": "num", "min": 40.0, "max": 1600.0, "step": 20.0, "group": G_LOOK},
		{"key": "beam_width", "label": "圣光 · 光柱多粗（× 剑身宽）", "type": "num", "min": 0.05, "max": 4.0, "step": 0.05, "group": G_LOOK},
		{"key": "blade_glow", "label": "圣光 · 举剑/砸剑时剑发多亮（0＝不亮）", "type": "num", "min": 0.0, "max": 2.0, "step": 0.05, "group": G_LOOK},
		{"key": "blade_glow_idle", "label": "圣光 · 二阶段平时剑身上的底光", "type": "num", "min": 0.0, "max": 1.0, "step": 0.05, "group": G_LOOK},
		{"key": "sky_blade_glow", "label": "圣光 · 天上巨剑发多亮（0＝不亮）", "type": "num", "min": 0.0, "max": 2.0, "step": 0.05, "group": G_LOOK},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		slashes.clear()
		thrusts.clear()
		mists.clear()
		crashes.clear()
		debris.clear()
		return

	_update_fx(dt)
	_update_debris(dt)

	if world == null:
		return

	# 被压制：技能整条线停住 —— 阶段计时不走、巨剑不再下落、也不再出手。
	#   ⚠ 放在 `phase_t +=` 之前：压在蓄力中间时，解封后不能接着把半空的巨剑砸下来
	#     （那一半已经由 interrupt_skill() 收掉了），而是重新走一个完整间隔
	if skill_blocked():
		return

	# ⚠ 计时必须放在 sky_pending 的 return 之前。
	#   二阶段每次砸地要举剑蓄力 0.55 秒 + 下落 0.22 秒，那段时间不跑计时的话，
	#   「几秒加速到上限」会走成实际十几秒，而且起始的慢频率会被拉得特别长
	phase_t += dt * rate_mult()

	# 一阶段到点就转：第一剑的等待 + 加速 + 到顶后的保持，三个数加起来就是总时长。
	# 放在每帧检查（而不是塞在出手里），转阶段的时刻才不会拖过一整个间隔
	if phase == Phase.SWING and phase_t >= _phase1_total():
		_enter_phase2()
		return

	_tick_sky(dt)

	# ⚠ 蓄力没走完之前不许再出手。
	#   不拦这一下的话，只要 interval 比蓄力时间短，每次新的 _fire 都会把
	#   sky_t 归零，蓄力永远攒不满，二阶段就一发都砸不下来
	if sky_pending:
		return

	# 间隔每帧照当前进度重算：加速是匀滑的一条线，不是一档一档地跳
	interval = _current_interval()

	atk_t += dt * rate_mult()
	if atk_t >= interval:
		atk_t = maxf(0.0, atk_t - interval)
		_fire()


# 出手：一阶段纯挥剑。
#   二阶段看「身边有没有人」：
#     · 近战范围内有敌人 → 出剑法（剑刺 / 弱化挥砍），概率归 poke_chance
#     · 一个都够不着   → 抬头举剑砸地（sky_every = 0 时连砸都不砸，空着）
#   用户 2026-12-12：「二阶段只会下砸，判定改为近战没有目标才蓄力下砸，有目标则二阶段剑法」
func _fire() -> void:
	swing_count += 1

	# ⚠ 巨剑举着 / 正在下落的时候，这一手直接作废，不补挥砍也不补刺
	#   （用户 2026-12-12：「圣剑下砸的时间里不可用剑挥砍或者刺」）
	if sky_pending or sky_drop >= 0.0:
		return

	if phase == Phase.SKY:
		if _melee_target() != null:
			if _roll_poke():
				last_move = MOVE_POKE
				_thrust()
			else:
				last_move = MOVE_SWING
				_swing(true)
		elif sky_every > 0.0:
			# ⚠ sky_every 现在只当开关用，不再按出手次数节流：
			#   砸不砸地完全由「近战有没有目标」决定（见上面用户原话）
			_begin_sky()
		else:
			# 够不着人又不许砸 → 这一手空着。
			# ⚠ 别空挥一刀再记一次发起，否则命中率分母白涨（见 参考_命中率）
			return
		# 每次【真出手】都散一层雾化圣光 + 闪一下
		_bless()
		return

	last_move = MOVE_SWING
	_swing(false)
	_bless()


# 这次出手用不用「剑刺」。二阶段专属。
#   ⚠⚠ 随机必须走 world.rng（战局随机轨道）：同种子回放要靠它跑出同一串招式；
#     换成 fx_rng / randf() 会让回放里的招式跟录制时不一样
func _roll_poke() -> bool:
	var c: float = clampf(poke_chance, 0.0, 1.0)
	if c <= 0.0:
		return false
	if c >= 1.0:
		return true
	if world == null or world.rng == null:
		return c >= 0.5
	return float(world.rng.randf()) < c


# 一阶段总共要打多久：第一剑的等待 + 加速段 + 到顶后的保持
func _phase1_total() -> float:
	return maxf(phase1_interval_base, 0.05) + maxf(phase1_accel, 0.0) + maxf(phase1_hold, 0.0)


# 此刻该用多长的出手间隔。一条直线：
#   第一剑老老实实等 base；从它落下去起，用 accel 秒把间隔匀速压到 min，
#   到顶之后不再变，一直按最快的打下去。
# ⚠ 加速的进度从「第一剑挥出去之后」起算（phase_t - base），
#   不能从阶段一开始就算：开局那一下本身就要等 base 那么久，
#   把这段也折进加速里的话，等它落下去进度已经烧掉一大半，
#   第二剑就直接逼近满速——就是上一版「挥第二下就拉满」的病根
func _current_interval() -> float:
	if phase == Phase.SWING:
		return _interval_now(maxf(phase1_interval_base, 0.05),
			maxf(phase1_interval_min, 0.02), phase1_accel)
	# 二阶段：上一手是剑刺/挥砍，并且那一招设了独立的攻速 → 就按它来
	#   （0 表示没设，乖乖退回下面这条加速曲线，老手感一点不变）
	if last_move == MOVE_POKE and poke_interval > 0.0:
		return maxf(poke_interval, 0.02)
	if last_move == MOVE_SWING and p2_swing_interval > 0.0:
		return maxf(p2_swing_interval, 0.02)
	return _interval_now(maxf(phase2_interval_base, 0.05),
		maxf(phase2_interval_min, 0.02), phase2_accel)


func _interval_now(base: float, fast: float, accel: float) -> float:
	var k: float = clampf((phase_t - base) / maxf(accel, 0.05), 0.0, 1.0)
	return maxf(lerpf(base, fast, k), 0.02)


# 进二阶段：计时和剑数归零，间隔立刻回到二阶段的起步值重新加速
func _enter_phase2() -> void:
	phase = Phase.SKY
	phase_t = 0.0
	swing_count = 0
	last_move = MOVE_NONE
	interval = maxf(phase2_interval_base, 0.02)
	atk_t = 0.0
	glow = 1.0
	_bless()
	if world != null and world.trace:
		print("[sword] 进入第 2 阶段")


# 释放技能那一刻：身上闪一下、散一圈雾化圣光
func _bless() -> void:
	holy = 1.0
	mists.append({"t": 0.0})


# ── ① 挥剑：朝最近的人挥一道扇形
func _swing(weak := false) -> void:
	note_skill_cast()      # 挥出一道扇形剑 = 一次技能发动
	var t = _nearest()
	if t != null:
		var d: Vector2 = t.pos - pos
		if d.length() > 0.001:
			face = d.normalized()

	# 二阶段的挥砍走自己那套（更短、更小、更弱）——残影也要按这套画，
	# 所以把用到的 range / deg 一起塞进残影字典，别让绘制去读全局参数
	var use_range: float = maxf(p2_swing_range, 20.0) if weak else maxf(swing_range, 20.0)
	var use_deg: float = p2_swing_deg if weak else swing_deg
	var use_dmg: float = maxf(p2_swing_damage, 0.0) if weak else maxf(swing_damage, 0.0)

	swing_anim = 0.0
	slashes.append({"o": pos, "dir": face, "t": 0.0, "range": use_range, "deg": use_deg, "p2": weak})
	log_skill_dir(face.angle(), "挥剑")

	if world == null:
		return
	var half: float = clampf(use_deg, 5.0, 350.0) * 0.5 * PI / 180.0
	var cos_lim: float = cos(half)
	var landed := false
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		var dv: Vector2 = b.pos - pos
		var dist: float = dv.length()
		if dist > use_range + b.hit_radius():
			continue
		# 贴脸的直接算中，远处的要在扇形里
		if dist > 0.001 and (dv / dist).dot(face) < cos_lim:
			continue
		if world.damage(b, use_dmg, self):
			landed = true
		# 二阶段的剑带定身：挨一下原地站一会儿。一阶段的剑没这个待遇
		if phase == Phase.SKY and sky_root_time > 0.0:
			b.add_freeze(sky_root_time)
	# 一道扇形劈到几个人都只算一次命中
	if landed:
		note_skill_hit()


# ── ①' 剑刺（二阶段专属）：朝最近的人一条直线捅出去
#   ⚠ 判定是「点到线段」而不是「点在扇形里」：剑是直的，用扇形判会把旁边的人一起扫到。
#   ⚠ 一条刺穿一串都只算【一次】命中（跟挥剑同一个口径，见 参考_命中率）。
func _thrust() -> void:
	note_skill_cast()
	var t = _nearest()
	if t != null:
		var d: Vector2 = t.pos - pos
		if d.length() > 0.001:
			face = d.normalized()

	var L: float = maxf(poke_range, 20.0)
	thrusts.append({"o": pos, "dir": face, "t": 0.0, "len": L})
	log_skill_dir(face.angle(), "剑刺")

	if world == null:
		return
	var tip: Vector2 = pos + face * L
	var rr: float = maxf(poke_width, 1.0)
	var dmg: float = maxf(poke_damage, 0.0)
	var landed := false
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		if _seg_point_dist(pos, tip, b.pos) > rr + b.hit_radius():
			continue
		if world.damage(b, dmg, self):
			landed = true
		if phase == Phase.SKY and sky_root_time > 0.0:
			b.add_freeze(sky_root_time)
	if landed:
		note_skill_hit()


# 点到线段的距离（剑刺判定用）
func _seg_point_dist(a: Vector2, bb: Vector2, p: Vector2) -> float:
	var ab: Vector2 = bb - a
	var l2: float = ab.length_squared()
	if l2 < 0.0001:
		return a.distance_to(p)
	var u: float = clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return (a + ab * u).distance_to(p)


# ── ② 天降巨剑：锁定当前血量最多的敌人，定点砸
func _begin_sky() -> void:
	# ⚠ 上一把巨剑还没落地，就别急着再举这一把。
	#   interval 缩到 0.1 之后，「出手→蓄力→落地」要走 0.77 秒，比间隔长得多。
	#   不拦这一下的话，新一轮的 begin_sky 会把正在推进的 sky_drop 冲掉，
	#   巨剑永远挂在半空落不下来、一次伤害都结算不到——
	#   实测第二阶段砸了三下之后就彻底卡死在这个状态
	if sky_pending or sky_drop >= 0.0:
		# ⚠⚠ 用户 2026-12-12：「圣剑下砸的时间里不可用剑挥砍或者刺」。
		#   举剑蓄力 + 巨剑下落这段时间，这一手【直接作废】，不补挥砍也不补刺。
		#   （以前是改成挥一剑，白送一刀；现在按用户的意思封掉）
		return

	var t = _strongest()
	if t == null:
		return
	note_skill_cast()      # 举剑砸下来 = 一次技能发动（上面那条改挥剑的已经记过了）
	# 定点：只记下这一瞬间它的位置，之后它跑了也照砸原处
	sky_target = t.pos
	log_skill_dir((sky_target - pos).angle(), "天降巨剑")
	sky_pending = true
	sky_t = 0.0
	last_move = MOVE_SKY
	glow = 1.0
	# 举剑了，剑尖朝上
	face = Vector2.UP


func _tick_sky(dt: float) -> void:
	if sky_pending:
		sky_t += dt * rate_mult()
		if sky_t >= maxf(sky_charge, 0.05):
			sky_pending = false
			sky_drop = 0.0
			sky_hit_done = false
		return

	if sky_drop >= 0.0:
		var before: float = sky_drop
		sky_drop += dt / maxf(sky_fall, 0.02)
		# 剑尖着地那一刻结算，只结一次
		if not sky_hit_done and sky_drop >= 0.72:
			sky_hit_done = true
			_sky_impact()
		if before < 1.0 and sky_drop >= 1.0:
			sky_drop = -1.0


func _sky_impact() -> void:
	# 落地这一下要有分量：冲击环 + 裂纹 + 竖直光爆 + 碎石飞溅，全在 _draw_crash 里画
	crashes.append({"p": sky_target, "t": 0.0})
	_bless()
	for i in 18:
		var a: float = TAU * float(i) / 18.0 + randf() * 0.5
		var sp: float = randf_range(180.0, 560.0)
		debris.append({
			"p": sky_target + Vector2(cos(a), sin(a)) * randf_range(0.0, 30.0),
			"v": Vector2(cos(a), sin(a)) * sp - Vector2(0.0, randf_range(120.0, 320.0)),
			"t": 0.0,
			"r": randf_range(3.0, 8.0),
		})

	if world == null:
		return
	var landed := false
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		if sky_target.distance_to(b.pos) > sky_range + b.hit_radius():
			continue
		if world.damage(b, sky_damage, self):
			landed = true
		# 被砸中的原地站一会儿（速度打成 0，跟初雪的冻结同一套，照样会被别的球撞开）
		if sky_root_time > 0.0:
			b.add_freeze(sky_root_time)
	# 巨剑砸中几个都只算一次命中
	if landed:
		note_skill_hit()



# ═══════════════════════════════════════════════════════════════
#  杂项
# ═══════════════════════════════════════════════════════════════

func _update_fx(dt: float) -> void:
	glow = maxf(0.0, glow - dt * 1.6)
	holy = maxf(0.0, holy - dt * 3.4)

	if swing_anim >= 0.0:
		swing_anim += dt / maxf(swing_time, 0.02)
		if swing_anim >= 1.0:
			swing_anim = -1.0

	var ks: Array = []
	for s in slashes:
		s["t"] = float(s["t"]) + dt
		if float(s["t"]) < SLASH_LIFE:
			ks.append(s)
	slashes = ks

	var kt: Array = []
	for s in thrusts:
		s["t"] = float(s["t"]) + dt
		if float(s["t"]) < maxf(poke_time, 0.05):
			kt.append(s)
	thrusts = kt

	var km: Array = []
	for m in mists:
		m["t"] = float(m["t"]) + dt
		if float(m["t"]) < MIST_LIFE:
			km.append(m)
	mists = km

	var kh: Array = []
	for c in crashes:
		c["t"] = float(c["t"]) + dt
		if float(c["t"]) < CRASH_LIFE:
			kh.append(c)
	crashes = kh


func _update_debris(dt: float) -> void:
	if debris.is_empty():
		return
	var keep: Array = []
	for s in debris:
		s["t"] = float(s["t"]) + dt
		if float(s["t"]) >= DEBRIS_LIFE:
			continue
		var v: Vector2 = s["v"]
		v.y += 1400.0 * dt          # 抛物线往下掉
		v *= 1.0 - 2.2 * dt         # 空气阻力
		s["v"] = v
		s["p"] = Vector2(s["p"]) + v * dt
		keep.append(s)
	debris = keep


func _clamp_in(p: Vector2) -> Vector2:
	if world == null:
		return p
	var r: Rect2 = world.ARENA
	return Vector2(
		clampf(p.x, r.position.x, r.end.x),
		clampf(p.y, r.position.y, r.end.y))


# 最近的活着的敌人（不分队伍，只看不是自己人）
func _nearest():
	if world == null:
		return null
	# 被海皇的戟钉住时：第一目标就是那把戟（优先索敌，见 ball_base.pin_foe）
	var pf = pin_foe()
	if pf != null:
		return pf
	var best = null
	var bd := INF
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		var d: float = pos.distance_squared_to(b.pos)
		if d < bd:
			bd = d
			best = b
	return best


# 近战范围内最近的敌人 —— 「身边有没有人」的判定（二阶段选剑法还是砸地）
#   ⚠ 口径取【两种剑法里够得最远的那个】：挥砍看 p2_swing_range，剑刺看 poke_range。
#     只按挥砍算的话，210~260 之间站着的敌人会被判成「够不着」→ 明明一刺就到，
#     却跑去砸地，看着像傻站着发呆
#   ⚠ 跟 _nearest() 分开写：_nearest() 管「朝谁打」，这个只管「身边有没有人在近战距离内」
func _melee_target():
	if world == null:
		return null
	var reach: float = maxf(p2_swing_range, 20.0)
	if poke_chance > 0.0:
		reach = maxf(reach, maxf(poke_range, 20.0))
	var best = null
	var bd := INF
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		var d: float = pos.distance_to(b.pos)
		if d > reach + b.hit_radius():
			continue
		var d2: float = d * d
		if d2 < bd:
			bd = d2
			best = b
	return best


# 场上血条最长的敌人——二阶段砸谁
func _strongest():
	if world == null:
		return null
	var best = null
	var bh := -1.0
	for b in world.balls:
		if b == self or b.is_gone() or is_ally(b):
			continue
		if b.hp > bh:
			bh = b.hp
			best = b
	return best


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

# 甲：暗金底 + 冷调接缝 + 亮金铆钉
const G_P1 := "① 一阶段 · 挥剑"
const G_SKY := "② 二阶段 · 天降"
const G_P2 := "二阶段剑招"      # 参数面板里的折叠块
const G_LOOK := "外观 · 剑与圣光"

const ARMOR_SEAM := Color("#2a1d06")
const ARMOR_LIGHT := Color("#d9b45a")
const ARMOR_HI := Color("#f0d99a")

const GOLD := Color("#ffe9a8")
const GOLD_DEEP := Color("#d9a72e")
const STEEL := Color("#eef3ff")
const STEEL_EDGE := Color("#9fb6d8")
const HOLY := Color("#fff6d0")


# 球底下：挥剑扇形、天空落点、砸地冲击
func draw_under(ci, _font) -> void:
	if not alive:
		return

	# ① 挥剑的扇形残影（带花纹）
	for s in slashes:
		_draw_slash(ci, s)

	# ①' 剑刺的光锥
	for s in thrusts:
		_draw_thrust(ci, s)

	# ② 举剑蓄力：脚下先亮一个落点圈
	if sky_pending:
		var k: float = clampf(sky_t / maxf(sky_charge, 0.05), 0.0, 1.0)
		var r: float = sky_range * (0.35 + 0.65 * k)
		# 盘面压得很淡，主要是勾勒边界。以前 alpha 高到 0.16，一整块灰扑扑的大饼
		ci.draw_circle(sky_target, r, Color(GOLD, 0.030 + 0.045 * k))
		ci.draw_arc(sky_target, r, 0.0, TAU, 48, Color(GOLD, 0.35 + 0.35 * k), 3.0)
		ci.draw_arc(sky_target, sky_range, 0.0, TAU, 48, Color(HOLY, 0.20 + 0.25 * k), 2.0)
		# 落点里再压一圈旋转的刻度，让人一眼看出「这里要挨砸」
		for i in 8:
			var a: float = TAU * float(i) / 8.0 + k * 3.0
			var p0: Vector2 = sky_target + Vector2(cos(a), sin(a)) * r * 0.82
			var p1: Vector2 = sky_target + Vector2(cos(a), sin(a)) * r * 0.98
			ci.draw_line(p0, p1, Color(GOLD, 0.22 + 0.30 * k), 2.0)
		# 准心：两道十字线，越到落点越亮
		var ch: float = r * 1.10
		ci.draw_line(sky_target - Vector2(ch, 0), sky_target + Vector2(ch, 0),
			Color(GOLD, 0.10 + 0.20 * k), 2.0)
		ci.draw_line(sky_target - Vector2(0, ch), sky_target + Vector2(0, ch),
			Color(GOLD, 0.10 + 0.20 * k), 2.0)

	# ② 巨剑砸下来
	if sky_drop >= 0.0:
		_draw_sky_blade(ci, sky_drop)

	# ④ 砸地余波
	for c in crashes:
		_draw_crash(ci, c)

	# ⑤ 碎石飞溅
	for s in debris:
		var k3: float = clampf(float(s["t"]) / DEBRIS_LIFE, 0.0, 1.0)
		var f3: float = 1.0 - k3
		var p: Vector2 = s["p"]
		var v: Vector2 = s["v"]
		var rr2: float = float(s["r"]) * (0.4 + 0.6 * f3)
		ci.draw_line(p, p - v * 0.03, Color(ARMOR_LIGHT, 0.45 * f3), rr2 * 0.9)
		ci.draw_circle(p, rr2, Color(ARMOR_LIGHT, 0.85 * f3))

# 挥剑残影：一整片扇形 + 同心剑气纹 + 外缘亮边
func _draw_slash(ci, s: Dictionary) -> void:
	var k: float = clampf(float(s["t"]) / SLASH_LIFE, 0.0, 1.0)
	var fade: float = 1.0 - k
	# ⚠ 从残影字典里读：二阶段的挥砍比一阶段小一圈，读全局参数会画成一张过大的扇子
	var deg: float = float(s.get("deg", swing_deg))
	var rng: float = float(s.get("range", swing_range))
	var half: float = clampf(deg, 5.0, 350.0) * 0.5 * PI / 180.0
	var base: float = float(Vector2(s["dir"]).angle()) - half
	var sweep: float = half * 2.0
	var r0: float = radius * 0.8
	var r1: float = rng * (1.0 - 0.12 * k)

	# ⚠ 整条扇形一次画完，不要切成一片片各画各的。
	#   以前是 14 片各画一个四边形，片与片之间必然有缝/亮度台阶，
	#   在暗底上就是一道道放射状虚线，整片扇形像把折扇的骨架
	var n := 22
	var pts := PackedVector2Array()
	for i in n + 1:
		var a: float = base + sweep * float(i) / float(n)
		pts.append(pos + Vector2(cos(a), sin(a)) * r1)
	for i in range(n, -1, -1):
		var a: float = base + sweep * float(i) / float(n)
		pts.append(pos + Vector2(cos(a), sin(a)) * r0)
	ci.draw_colored_polygon(pts, Color(GOLD.r, GOLD.g, GOLD.b, 0.15 * fade))

	# 底纹：几道同心的剑气纹，越靠外越亮，像剑锋荡开的波纹。
	# 只留 3 道、压淡一档，给祥云当背景；4 道 + 祥云就太杂，成一团金糊
	for j in 3:
		var rr: float = lerpf(r0, r1, 0.30 + 0.26 * float(j))
		var al: float = (0.055 + 0.030 * float(j)) * fade
		ci.draw_arc(pos, rr, base + 0.02, base + sweep - 0.02, 26, Color(GOLD, al * 1.9), 2.5)

	# 祥云纹：沿扇形铺两层，云头顺着挥剑方向、尾巴往后拖
	var band: float = maxf(r1 - r0, 24.0)
	for layer in 2:
		var rt: float = 0.30 + 0.34 * float(layer)
		var rr: float = lerpf(r0, r1, rt)
		var cs: float = clampf(band * 0.108, 4.5, 19.0) * (1.0 + 0.10 * float(layer))
		var cnt: int = maxi(3, int(sweep / 0.38))
		var gap: float = sweep / float(cnt)
		for i in cnt:
			var u: float = (float(i) + 0.5) / float(cnt)
			# ⚠ 抖动只能给一点点。给大了（半格以上）两层云会互相穿插，
			#   整片扇形就成了散落的弹簧，看不出「云带」的走向
			var jit: float = _h31(float(layer) * 37.1 + float(i) * 9.7) - 0.5
			var jit2: float = _h31(float(layer) * 13.3 + float(i) * 21.9 + 5.0) - 0.5
			var aa: float = base + sweep * u + jit * gap * 0.34
			var rb: float = rr + jit2 * band * 0.11
			if rb < r0 + cs * 0.8 or rb > r1 - cs * 0.4:
				continue
			var cc: Vector2 = pos + Vector2(cos(aa), sin(aa)) * rb
			# 云头朝「角度增大」方向（也就是挥剑扫过去的方向），大小随抖动略有出入
			var fwd: Vector2 = Vector2(-sin(aa), cos(aa))
			var al2: float = (0.20 + 0.10 * float(layer)) * fade
			_draw_cloud(ci, cc, fwd, cs * (0.82 + 0.36 * (jit + 0.5)), Color(HOLY, al2))

	# 外缘亮边：剑真正扫到的那条线
	# 刃光：一阶段是金色圣光，二阶段换成偏冷的白蓝 —— 两种挥砍在画面上一眼分得开
	var edge_col: Color = Color("#dff0ff") if bool(s.get("p2", false)) else GOLD
	ci.draw_arc(pos, r1 - 1.5, base, base + sweep, 26, Color(edge_col, 0.60 * fade), 2.5)

	# 剑锋火花：外缘挂几粒碎星，越到收尾越暗
	#   ⚠ 位置一律走 _h31（同一个 i 永远同一个位置），不然整圈亮点会跟着帧率乱蹦
	for i in 9:
		var u2: float = _h31(float(i) * 7.31 + 2.0)
		var a2: float = base + sweep * u2
		var dv2: Vector2 = Vector2(cos(a2), sin(a2))
		var rh: float = r1 * (0.80 + 0.17 * _h31(float(i) * 3.17))
		var szh: float = (1.1 + 2.0 * _h31(float(i) * 11.7)) * fade
		ci.draw_circle(pos + dv2 * rh, szh, Color(HOLY, 0.50 * fade))

	# 起手/收手两条边上各压一道短亮条，让扇形的边界有「刃」
	for e in [-1.0, 1.0]:
		var a: float = base + (0.0 if e < 0.0 else sweep)
		var d: Vector2 = Vector2(cos(a), sin(a))
		ci.draw_line(pos + d * r0, pos + d * r1, Color(GOLD, 0.30 * fade), 2.0)


# 剑刺的残影：一道从身上冲出去的光锥 + 直亮芯 + 剑尖星芒。
#   ⚠ 分两段走：前 45% 的时间光锥「冲出去」，之后原地定住淡出。
#     全程匀速张开的话看不出「刺」的那一下，像一道慢慢长的棍子。
func _draw_thrust(ci, s: Dictionary) -> void:
	var life: float = maxf(poke_time, 0.05)
	var k: float = clampf(float(s["t"]) / life, 0.0, 1.0)
	var fade: float = 1.0 - k * k
	var o: Vector2 = s["o"]
	var dir: Vector2 = s["dir"]
	var L: float = float(s["len"])
	var n: Vector2 = Vector2(-dir.y, dir.x)
	var reach: float = L * clampf(k / 0.45, 0.0, 1.0)
	var half_guard: float = maxf(radius * 0.55, 8.0)
	if reach < half_guard + 2.0:
		return
	var tip: Vector2 = o + dir * reach
	# ⚠ 起点从球心挪到球体表面外一点：从圆心画的话，前半截全被自己的身子压住，
	#   看着像「一条从球里长出来的线」而不是「刺出去的一道光」
	var st: Vector2 = o + dir * half_guard
	var w0: float = maxf(poke_width, 2.0) * 0.95
	var w1: float = maxf(poke_width, 2.0) * 0.14
	var pts := PackedVector2Array([st + n * w0, tip + n * w1, tip - n * w1, st - n * w0])
	ci.draw_colored_polygon(pts, Color(HOLY, 0.20 * fade))
	# 芯：一条又直又亮的中线（剑走的那条）
	ci.draw_line(st, tip, Color(HOLY, 0.62 * fade), 2.4)
	ci.draw_line(st - dir * 8.0, tip, Color(STEEL, 0.40 * fade), 1.1)
	# 剑尖顶开的空气环
	ci.draw_arc(tip, 14.0 + 26.0 * fade, 0.0, TAU, 22, Color(HOLY, 0.26 * fade), 2.0)
	# 剑尖那一下的星芒
	var sm: float = 0.55 + 0.45 * fade
	for i in 4:
		var a: float = TAU * float(i) / 4.0 + 0.62
		var dv: Vector2 = Vector2(cos(a), sin(a))
		var l: float = (9.0 + 18.0 * fade) * sm
		ci.draw_line(tip, tip + dv * l, Color(HOLY, 0.50 * fade), 2.0)
	ci.draw_circle(tip, 3.0 + 5.0 * fade, Color(HOLY, 0.50 * fade))


# 一朵祥云（如意云头）。
# ⚠ 关键在「卷」：半径一路收、角度一路转，收成一个小涡。
#   画成同心圆弧是洋流/靶纸，画成整圈圆是泡泡，只有螺旋收尖才认得出是云纹。
#   另外必须有副卷和尾巴——单条螺旋就是一根蚊香，两条反向的卷 + 一道拖尾才是祥云。
func _draw_cloud(ci, c: Vector2, fwd: Vector2, s: float, col: Color) -> void:
	var af: float = fwd.angle()
	# side 指向云的「外」侧（径向朝外），副卷和尾巴都往这边错开
	var side := Vector2(fwd.y, -fwd.x)

	# ① 主旋涡：从外沿起向内旋 1.45 圈，卷心收到 0.16 倍半径。
	#    圈数再多就成蚊香了，1.4~1.5 圈是最像「如意云头」的松紧度
	var seg := 15
	var pts := PackedVector2Array()
	for i in seg + 1:
		var t: float = float(i) / float(seg)
		var ang: float = af + 0.55 + t * 1.45 * TAU
		var rad: float = s * (1.0 - 0.84 * t)
		pts.append(c + Vector2(cos(ang), sin(ang)) * rad)
	# 内外两截分开画：外截粗、内截细。整条同宽的话卷心会糊成一个实心点
	for half in 2:
		var a0: int = 0 if half == 0 else seg / 2
		var a1: int = seg / 2 if half == 0 else seg
		var sub := PackedVector2Array()
		for i in range(a0, a1 + 1):
			sub.append(pts[i])
		var wth: float = maxf(1.0, s * (0.23 - 0.11 * float(half)))
		var al: float = col.a * (1.0 - 0.30 * float(half))
		ci.draw_polyline(sub, Color(col.r, col.g, col.b, al), wth, true)

	# ② 副卷：小一号、反向旋，往侧后方错开
	var c2: Vector2 = c + side * s * 0.90 - fwd * s * 0.32
	var seg2 := 11
	var pts2 := PackedVector2Array()
	for i in seg2 + 1:
		var t: float = float(i) / float(seg2)
		var ang: float = af - 0.40 - t * 1.42 * TAU
		var rad: float = s * 0.60 * (1.0 - 0.82 * t)
		pts2.append(c2 + Vector2(cos(ang), sin(ang)) * rad)
	ci.draw_polyline(pts2, Color(col.r, col.g, col.b, col.a * 0.80),
		maxf(1.0, s * 0.155), true)

	# ③ 云尾：从副卷后面拖一道弯线收尖。二次贝塞尔，纯直线会像根棍子
	var t0: Vector2 = c2 - side * s * 0.30 - fwd * s * 0.45
	var t1: Vector2 = t0 - fwd * s * 0.95 - side * s * 0.42
	var t2: Vector2 = t0 - fwd * s * 1.75 - side * s * 0.30
	var tail := PackedVector2Array()
	for i in 9:
		var t: float = float(i) / 8.0
		var u: float = 1.0 - t
		tail.append(t0 * u * u + t1 * 2.0 * u * t + t2 * t * t)
	ci.draw_polyline(tail, Color(col.r, col.g, col.b, col.a * 0.66),
		maxf(1.0, s * 0.135), true)

	# ④ 卷心一点亮：云的「眼」。必须小且偏冷，画大了就是个句号
	ci.draw_circle(c + Vector2(cos(af + 4.55), sin(af + 4.55)) * s * 0.14,
		maxf(1.0, s * 0.055), Color(1, 1, 1, col.a * 0.85))


# 确定性伪随机：同一个下标永远给同一个值。
# 绘制每帧都会重算，用 randf() 会让裂纹每帧乱跳
func _h31(x: float) -> float:
	var v: float = sin(x * 12.9898 + 4.1414) * 43758.5453
	return v - floor(v)


# 砸地余波：地面亮盘 + 冲击环 + 折线裂纹 + 白光团 + 上升光锥
func _draw_crash(ci, c: Dictionary) -> void:
	var k: float = clampf(float(c["t"]) / CRASH_LIFE, 0.0, 1.0)
	var p: Vector2 = c["p"]
	var fade: float = (1.0 - k) * (1.0 - k)

	# 地面被砸亮：用一块中心亮、边缘化开的盘（顶点色渐变），
	# 而不是三层同心圆。三层实心圆的边界会自己画出一圈圈线，看着就是靶纸
	var R: float = sky_range * (1.05 + 0.55 * k)
	var disc := PackedVector2Array([p])
	var cols := PackedColorArray([Color(GOLD, 0.17 * fade)])
	for i in 25:
		var a2: float = TAU * float(i) / 24.0
		disc.append(p + Vector2(cos(a2), sin(a2)) * R)
		cols.append(Color(GOLD, 0.0))
	ci.draw_polygon(disc, cols)

	# 向外甩出去的冲击环：只两圈，一大一小、一快一慢、粗细拉开差距
	# 圈数多了就成了靶盘，这里必须克制
	for j in 2:
		var kk: float = clampf(k * (1.75 - 0.55 * float(j)), 0.0, 1.0)
		var rr: float = sky_range * (0.32 + 2.30 * kk)
		var w: float = (15.0 - 6.5 * float(j)) * (1.0 - kk) + 1.5
		ci.draw_arc(p, rr, 0.0, TAU, 56, Color(GOLD, (0.80 - 0.28 * float(j)) * (1.0 - kk)), w)

	# 裂纹：必须是亮色（以前用深色压在深色地面上，等于没画），而且必须是【折线】。
	# 九条从中心笔直射出去的直线是太阳光芒，不是地裂
	for i in 9:
		var sd: float = float(i) * 7.13
		var a: float = TAU * float(i) / 9.0 + _h31(sd) * 0.52
		var ln: float = sky_range * (0.40 + 1.15 * k) * (0.72 + 0.55 * _h31(sd + 1.7))
		var p0: Vector2 = p + Vector2(cos(a), sin(a)) * sky_range * 0.16
		var amid: float = a + (_h31(sd + 3.1) - 0.5) * 0.55
		var mid: Vector2 = p + Vector2(cos(a), sin(a)) * ln * 0.55
		mid += Vector2(cos(amid + 1.5708), sin(amid + 1.5708)) * ln * 0.07
		var a_end: float = amid + (_h31(sd + 5.3) - 0.5) * 0.70
		var far_p: Vector2 = mid + Vector2(cos(a_end), sin(a_end)) * ln * 0.45
		ci.draw_line(p0, mid, Color(GOLD, 0.62 * fade), 3.0)
		ci.draw_line(mid, far_p, Color(HOLY, 0.40 * fade), 1.8)

	# 中央白光：三层同心、快速衰减，只是核心一亮，不是一块白饼
	ci.draw_circle(p, sky_range * (0.20 + 0.10 * k), Color(HOLY, 0.30 * fade))
	ci.draw_circle(p, sky_range * (0.12 + 0.07 * k), Color(1, 1, 1, 0.34 * fade))

	# 竖直光爆：一根往上散开的光锥，底下窄、顶上宽、越上越淡。
	# 上下等宽的直筒子看着像一根玻璃柱，不像冲起来的冲击
	# ⚠ 要画在白色圆团【之后】，不然会被那团白吃掉，只剩一个灰心形的怪东西
	var hb: float = 560.0 * (0.30 + 0.70 * k)
	var a_bot: float = 0.88 * fade
	ci.draw_polygon(PackedVector2Array([
		p + Vector2(-24.0, 0.0), p + Vector2(24.0, 0.0),
		p + Vector2(72.0, -hb), p + Vector2(-72.0, -hb),
	]), PackedColorArray([
		Color(HOLY, a_bot), Color(HOLY, a_bot),
		Color(HOLY, 0.0), Color(HOLY, 0.0),
	]))
	# 中间再压一根更细更亮的核心
	ci.draw_polygon(PackedVector2Array([
		p + Vector2(-9.0, 0.0), p + Vector2(9.0, 0.0),
		p + Vector2(16.0, -hb * 0.70), p + Vector2(-16.0, -hb * 0.70),
	]), PackedColorArray([
		Color(1, 1, 1, 0.70 * fade), Color(1, 1, 1, 0.70 * fade),
		Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0),
	]))

	# 侧面再喷几束短光朝上炸开。
	# 只有「一圈圈」的话永远像水波，得有往外冲的方向才叫冲击
	for i in 7:
		var a: float = -PI * 0.5 + (float(i) - 3.0) * 0.42
		var dd := Vector2(cos(a), sin(a))
		var q0: float = sky_range * (0.26 + 0.42 * k)
		var q1: float = sky_range * (0.60 + 1.20 * k)
		ci.draw_line(p + dd * q0, p + dd * q1, Color(GOLD, 0.45 * fade), 3.5)


# 天上的巨剑：从高处竖直砸下来，落到落点时正好剑尖着地
func _draw_sky_blade(ci, k: float) -> void:
	var w: float = blade_width * 2.2
	# ⚠ 这里的长度必须从 blade_len 派生，不能跟着 radius 走。
	#   以前写的是 radius*3.6，于是参数面板里调「身上剑 · 长度」时，
	#   手里那把跟着变，唯独天降这把纹丝不动——看着像失灵
	var L: float = blade_len * 1.4
	# 剑尖最终落在 sky_target；下落过程中整体位置在目标点上方
	var tip_y: float = sky_target.y
	var fall: float = (1.0 - k) * 900.0
	var base: Vector2 = Vector2(sky_target.x, tip_y - L - fall)

	# 下落拖影
	ci.draw_colored_polygon(PackedVector2Array([
		Vector2(base.x - w * 0.5, base.y - 260.0),
		Vector2(base.x + w * 0.5, base.y - 260.0),
		Vector2(base.x + w * 0.35, base.y),
		Vector2(base.x - w * 0.35, base.y),
	]), Color(GOLD, 0.12))

	# 巨剑自己发的光（底层）：沿剑身铺一层，越靠剑尖越亮。
	# ⚠ 垫在剑身【下面】画，剑刃才不会被半透明糊掉；
	#   剑尖那几道光芒和爆亮点要压在最上面，所以放到函数末尾
	var gl: float = clampf(sky_blade_glow, 0.0, 2.0)
	if gl > 0.02:
		var b0: Vector2 = Vector2(base.x, base.y - 30.0)
		var b1: Vector2 = Vector2(base.x, base.y + L * 1.22)
		var hw: float = maxf(8.0, w * 1.50)
		# ⚠ 绕向「近+ → 近- → 远- → 远+」，写反了多边形自交、Godot 什么都不画
		ci.draw_polygon(PackedVector2Array([
			Vector2(b0.x + hw, b0.y), Vector2(b0.x - hw, b0.y),
			Vector2(b1.x - hw * 0.42, b1.y), Vector2(b1.x + hw * 0.42, b1.y),
		]), PackedColorArray([
			Color(HOLY, 0.0), Color(HOLY, 0.0),
			Color(HOLY, 0.32 * gl), Color(HOLY, 0.32 * gl),
		]))
		var hw2: float = maxf(4.0, w * 0.62)
		ci.draw_polygon(PackedVector2Array([
			Vector2(b0.x + hw2, b0.y), Vector2(b0.x - hw2, b0.y),
			Vector2(b1.x - hw2 * 0.34, b1.y), Vector2(b1.x + hw2 * 0.34, b1.y),
		]), PackedColorArray([
			Color(HOLY, 0.02 * gl), Color(HOLY, 0.02 * gl),
			Color(HOLY, 0.44 * gl), Color(HOLY, 0.44 * gl),
		]))

	# 剑身
	ci.draw_colored_polygon(PackedVector2Array([
		Vector2(base.x - w * 0.5, base.y),
		Vector2(base.x + w * 0.5, base.y),
		Vector2(base.x + w * 0.5, base.y + L),
		Vector2(base.x - w * 0.5, base.y + L),
	]), Color(STEEL, 0.90))
	# 中脊
	ci.draw_colored_polygon(PackedVector2Array([
		Vector2(base.x - w * 0.10, base.y + 6.0),
		Vector2(base.x + w * 0.10, base.y + 6.0),
		Vector2(base.x + w * 0.10, base.y + L * 0.92),
		Vector2(base.x - w * 0.10, base.y + L * 0.92),
	]), Color(STEEL_EDGE, 0.55))
	# 剑尖
	ci.draw_colored_polygon(PackedVector2Array([
		Vector2(base.x - w * 0.5, base.y + L * 0.86),
		Vector2(base.x + w * 0.5, base.y + L * 0.86),
		Vector2(base.x, base.y + L * 1.22),
	]), Color(STEEL, 0.95))
	# 护手
	ci.draw_rect(Rect2(base.x - w * 1.5, base.y - 16.0, w * 3.0, 16.0), Color(GOLD_DEEP, 0.95))
	# 剑柄
	ci.draw_rect(Rect2(base.x - w * 0.22, base.y - 86.0, w * 0.44, 72.0), Color(STEEL_EDGE, 0.9))
	ci.draw_circle(Vector2(base.x, base.y - 96.0), w * 0.46, Color(GOLD, 0.95))

	# 剑尖的光芒 + 爆亮点（压在最上层，让人看出光是从剑尖炸出来的）
	if gl > 0.02:
		# ⚠ +y 是下，所以芒尖朝下方扇形散开
		var tp: Vector2 = Vector2(base.x, base.y + L * 1.22)
		for i in 7:
			var a: float = PI * 0.5 + (float(i) - 3.0) * 0.30
			var dd := Vector2(cos(a), sin(a))
			ci.draw_line(tp + dd * (w * 0.55), tp + dd * (w * (2.4 + 1.3 * gl)),
				Color(HOLY, 0.32 * gl), maxf(2.0, w * 0.20))
		ci.draw_circle(tp, w * 1.70, Color(HOLY, 0.28 * gl))
		ci.draw_circle(tp, w * 0.62, Color(1, 1, 1, 0.88 * gl))


# 球身上握着的那把剑 + 甲纹 + 圣光
func draw_extra(ci, _font) -> void:
	if not alive:
		return
	var r: float = radius

	_draw_armor(ci)

	# 蓄力发光：整颗球罩一层圣光
	if glow > 0.02:
		ci.draw_circle(pos, r * (1.18 + 0.10 * glow), Color(HOLY, 0.14 * glow))
		ci.draw_arc(pos, r + 8.0 + 6.0 * glow, 0.0, TAU, 48, Color(GOLD, 0.55 * glow), 4.0)

	# 雾化圣光：几团错开的雾向外化开
	for m in mists:
		_draw_mist(ci, float(m["t"]))

	# 放技能那一下的闪白
	if holy > 0.02:
		ci.draw_circle(pos, r * (1.30 + 0.55 * (1.0 - holy)), Color(HOLY, 0.34 * holy))
		ci.draw_arc(pos, r * (1.05 + 0.30 * (1.0 - holy)), 0.0, TAU, 40, Color(1, 1, 1, 0.55 * holy), 3.0)

	# 剑当前朝哪：挥剑时随动画扫过去，平时就朝 face
	var ang: float = face.angle()
	if swing_anim >= 0.0:
		var half: float = clampf(swing_deg, 5.0, 350.0) * 0.5 * PI / 180.0
		# 从 -half 扫到 +half，起手收手都在扇形的两条边上
		ang = face.angle() - half + 2.0 * half * clampf(swing_anim, 0.0, 1.0)
	var sdir := Vector2(cos(ang), sin(ang))

	# 剑自己发多亮：二阶段身上常亮一点，举剑蓄力时一路涨满，
	# 巨剑砸下来那一下最亮
	var lit: float = 0.0
	if phase == Phase.SKY:
		lit = maxf(lit, clampf(blade_glow_idle, 0.0, 1.0))
	if sky_pending:
		lit = maxf(lit, 0.35 + 0.65 * clampf(sky_t / maxf(sky_charge, 0.05), 0.0, 1.0))
	if sky_drop >= 0.0:
		lit = 1.0

	# 举剑蓄力：一道圣光顺着剑的方向从剑尖射出去。
	# ⚠ 必须画在剑【之前】——叠在剑身上会把刚画好的剑糊成一片灰
	if sky_pending:
		_draw_beam(ci, sdir, clampf(sky_t / maxf(sky_charge, 0.05), 0.0, 1.0))

	_draw_held_blade(ci, sdir, lit)

	# 挥剑瞬间的一道白亮刃光
	if swing_anim >= 0.0 and swing_anim < 0.45:
		var a: float = 1.0 - swing_anim / 0.45
		var d0 := Vector2(cos(ang), sin(ang))
		var sc2: float = 1.0
		var hand: Vector2 = pos + Vector2(-d0.y, d0.x) * (r * 0.80)
		var tip: Vector2 = hand + d0 * (blade_len * sc2 + r * 0.45)
		ci.draw_line(hand, tip, Color(HOLY, 0.85 * a), maxf(3.0, blade_width * sc2 * 1.2))


# 暗金甲：底色靠 color，这里补甲片缝、铆钉和中央徽记
func _draw_armor(ci) -> void:
	var r: float = radius
	# 六条径向缝，但**只画外圈那一段**（0.52 起）。从圆心一路拉到边缘就是自行车轮辐了，
	# 留出中间一块完整的甲面，才像「一块胸甲 + 六片裙甲」
	for i in 6:
		var a0: float = TAU * float(i) / 6.0 - PI * 0.5
		var p0: Vector2 = pos + Vector2(cos(a0), sin(a0)) * r * 0.52
		var p1: Vector2 = pos + Vector2(cos(a0), sin(a0)) * r * 0.95
		ci.draw_line(p0, p1, Color(ARMOR_SEAM, 0.55), 2.5)
	# 中部一道箍，把「胸甲」和「裙甲」分开
	ci.draw_arc(pos, r * 0.52, 0.0, TAU, 32, Color(ARMOR_LIGHT, 0.42), 2.5)
	# 外圈亮金边，把甲片收口
	ci.draw_arc(pos, r * 0.955, 0.0, TAU, 40, Color(ARMOR_LIGHT, 0.50), 3.0)
	# 铆钉：六颗，钉在两条缝中间
	for i in 6:
		var a: float = TAU * float(i) / 6.0 - PI * 0.5 + TAU / 12.0
		var p: Vector2 = pos + Vector2(cos(a), sin(a)) * r * 0.80
		ci.draw_circle(p, maxf(2.2, r * 0.042), Color(ARMOR_HI, 0.9))
	# 中央甲板：一块菱形，压出一点明暗，像打磨过的甲面
	var s: float = r * 0.40
	ci.draw_colored_polygon(PackedVector2Array([
		pos + Vector2(0, -s * 1.05), pos + Vector2(s * 0.85, 0),
		pos + Vector2(0, s * 1.05), pos + Vector2(-s * 0.85, 0),
	]), Color(ARMOR_LIGHT, 0.30))
	ci.draw_colored_polygon(PackedVector2Array([
		pos + Vector2(0, -s * 1.05), pos + Vector2(s * 0.85, 0), pos + Vector2(0, 0),
	]), Color(ARMOR_HI, 0.22))
	# 菱形正中一枚小十字（剑的记号）
	var t: float = r * 0.17
	ci.draw_line(pos + Vector2(0, -t), pos + Vector2(0, t), Color(ARMOR_SEAM, 0.75), maxf(2.0, r * 0.048))
	ci.draw_line(pos + Vector2(-t * 0.75, 0), pos + Vector2(t * 0.75, 0),
		Color(ARMOR_SEAM, 0.75), maxf(2.0, r * 0.048))
	# 左上高光弧：金属一定要有一道反光，不然就是一块平涂的塑料
	ci.draw_arc(pos + Vector2(-r * 0.10, -r * 0.10), r * 0.82, PI * 1.06, PI * 1.80, 18,
		Color(ARMOR_HI, 0.40), maxf(3.0, r * 0.075))
	ci.draw_arc(pos + Vector2(-r * 0.14, -r * 0.14), r * 0.62, PI * 1.12, PI * 1.62, 14,
		Color(1, 1, 1, 0.22), maxf(2.0, r * 0.05))


# 雾化圣光：由外到内叠三层不同 alpha，才有「化开」的边；单层实心圆就是个气泡
func _draw_mist(ci, t: float) -> void:
	var k: float = clampf(t / MIST_LIFE, 0.0, 1.0)
	var fade: float = (1.0 - k) * (1.0 - k)
	var fr: float = radius * (1.05 + 2.10 * k)
	# 三团错开的雾，圆心不重合，边缘就不会是一条完美的圆弧
	for j in 3:
		var sa: float = TAU * float(j) / 3.0 + 0.7
		var off: Vector2 = Vector2(cos(sa), sin(sa)) * fr * 0.20
		ci.draw_circle(pos + off, fr * (1.00 - 0.16 * float(j)), Color(HOLY, (0.085 - 0.020 * float(j)) * fade))


# 手里那把剑的剑尖在哪。
# ⚠ 光柱和剑身必须共用这一个算法，各写一遍迟早会漂——
#   以前光柱从球心往上打、剑却握在身侧偏 0.62r，
#   就是两套坐标各算各的后果，看着完全不像剑发出来的光
func _blade_tip(d: Vector2) -> Vector2:
	var sc: float = 1.0
	var w: float = blade_width * sc
	var perp := Vector2(-d.y, d.x)
	var hand: Vector2 = pos + perp * (radius * 0.62) + d * (radius * 0.30)
	return hand + d * (w * 1.15) + d * (blade_len * sc)


# 举剑时从剑尖射出去的那道圣光。
# ⚠ 起点是【剑尖】、方向是【剑的朝向】、粗细跟着【剑身宽】——
#   以前是从球心竖直往上打一根固定 13 px 宽的柱子，
#   而剑握在身侧偏 0.62r，两者压根不在一条线上，
#   看着就是球自己在冒烟，跟剑没关系。现在这道光是长在剑上的
func _draw_beam(ci, d: Vector2, k: float) -> void:
	var sc: float = 1.0
	var w: float = blade_width * sc
	var perp := Vector2(-d.y, d.x)
	var tip: Vector2 = _blade_tip(d)

	var h: float = beam_len * (0.30 + 0.70 * k)
	var bw: float = maxf(4.0, w * maxf(beam_width, 0.05))
	var far: Vector2 = tip + d * h
	# 外层光晕：顶点色，从剑尖一路淡到尽头。
	#   ⚠ 绕向必须是「近+ → 近- → 远- → 远+」，写反了会自交成蝴蝶结，
	#     Godot 报 Invalid polygon data 然后什么都不画
	ci.draw_polygon(PackedVector2Array([
		tip + perp * bw, tip - perp * bw,
		far - perp * bw * 0.30, far + perp * bw * 0.30,
	]), PackedColorArray([
		Color(HOLY, 0.46 * k), Color(HOLY, 0.46 * k),
		Color(HOLY, 0.0), Color(HOLY, 0.0),
	]))
	# 芯部白线：没有它整根光柱在半透明叠加下就是一根灰棒子。
	#   「亮」只能靠接近不透明的白来做，外面那层只是光晕
	var bw2: float = maxf(2.0, w * 0.20)
	var far2: Vector2 = tip + d * h * 0.82
	ci.draw_polygon(PackedVector2Array([
		tip + perp * bw2, tip - perp * bw2,
		far2 - perp * bw2 * 0.35, far2 + perp * bw2 * 0.35,
	]), PackedColorArray([
		Color(1, 1, 1, 0.85 * k), Color(1, 1, 1, 0.85 * k),
		Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0),
	]))
	# 剑尖那一点爆亮，让人一眼看出来光是从这儿出去的
	ci.draw_circle(tip, maxf(5.0, w * 1.05), Color(HOLY, 0.38 * k))
	ci.draw_circle(tip, maxf(3.0, w * 0.30), Color(1, 1, 1, 0.80 * k))


# 手里那把剑：握在身侧，剑柄贴球面，剑身往外伸
# lit = 剑自己发多亮（0 = 不发光）
func _draw_held_blade(ci, dir: Vector2, lit: float = 0.0) -> void:
	var r: float = radius
	var sc: float = 1.0
	var L: float = blade_len * sc
	var w: float = blade_width * sc
	var d: Vector2 = dir.normalized()
	var perp := Vector2(-d.y, d.x)

	# ⚠ 握点在身体的侧面，不是球心。
	#   从球心捅出去看着像「球上插了根棍」，握在身侧才像拿着
	#   再往前挪一点点，让剑柄看起来是「握着」而不是「挂在旁边」
	var hand: Vector2 = pos + perp * (r * 0.62) + d * (r * 0.30)
	var guard: Vector2 = hand + d * (w * 1.15)
	var tip: Vector2 = _blade_tip(d)
	var pommel: Vector2 = hand - d * (w * 1.30)

	# 剑自己发的光：铺在剑身【下面】，这样剑刃照样清楚，只有轮廓在冒光
	var gl: float = clampf(lit, 0.0, 1.0) * clampf(blade_glow, 0.0, 2.0)
	if gl > 0.02:
		var a0: Vector2 = pommel - d * (w * 0.55)
		var a1: Vector2 = tip + d * (w * 0.70)
		var hw: float = maxf(6.0, w * 1.55)
		ci.draw_polygon(PackedVector2Array([
			a0 + perp * hw, a0 - perp * hw,
			a1 - perp * hw * 0.50, a1 + perp * hw * 0.50,
		]), PackedColorArray([
			Color(HOLY, 0.04 * gl), Color(HOLY, 0.04 * gl),
			Color(HOLY, 0.30 * gl), Color(HOLY, 0.30 * gl),
		]))
		var hw2: float = maxf(3.0, w * 0.70)
		ci.draw_polygon(PackedVector2Array([
			a0 + perp * hw2, a0 - perp * hw2,
			a1 - perp * hw2 * 0.38, a1 + perp * hw2 * 0.38,
		]), PackedColorArray([
			Color(HOLY, 0.08 * gl), Color(HOLY, 0.08 * gl),
			Color(HOLY, 0.52 * gl), Color(HOLY, 0.52 * gl),
		]))

	# 剑柄
	ci.draw_line(pommel, guard, Color(GOLD_DEEP, 0.95), maxf(3.0, w * 0.46))
	ci.draw_circle(pommel, maxf(3.5, w * 0.34), Color(GOLD, 0.95))
	# 护手（两端各带一点翘）
	ci.draw_line(guard + perp * w * 1.20, guard - perp * w * 1.20, Color(GOLD, 0.95), maxf(3.0, w * 0.40))
	for e in [-1.0, 1.0]:
		var g_end: Vector2 = guard + perp * (w * 1.20 * e)
		ci.draw_line(g_end, g_end + d * (w * 0.55), Color(GOLD, 0.95), maxf(2.0, w * 0.26))
	# 剑身（描边 + 填充）
	ci.draw_colored_polygon(PackedVector2Array([
		guard + perp * w * 0.62, guard - perp * w * 0.62,
		tip - perp * w * 0.20, tip + perp * w * 0.20,
	]), Color(STEEL_EDGE, 0.85))
	ci.draw_colored_polygon(PackedVector2Array([
		guard + perp * w * 0.48, guard - perp * w * 0.48,
		tip - perp * w * 0.12, tip + perp * w * 0.12,
	]), Color(STEEL, 0.96))
	# 中脊
	ci.draw_line(guard, tip, Color(STEEL_EDGE, 0.75), maxf(1.5, w * 0.16))
	if gl > 0.02:
		# 中脊再压一条亮芯，剑身自己「通电」的那种亮。
		#   只加在剑身段、两头各留一点，别戳出剑尖去
		ci.draw_line(guard + d * (L * 0.12), tip - d * (L * 0.06),
			Color(1, 1, 1, 0.50 * gl), maxf(1.5, w * 0.20))
	# 剑尖一点光
	ci.draw_circle(tip, maxf(2.5, w * 0.22), Color(HOLY, 0.90))
	if gl > 0.02:
		ci.draw_circle(tip, maxf(4.0, w * (0.42 + 0.30 * gl)), Color(HOLY, 0.30 * gl))
		ci.draw_circle(tip, maxf(2.5, w * 0.26), Color(1, 1, 1, 0.88 * gl))


func phase_text() -> String:
	if phase == Phase.SWING:
		return "① 挥剑 · 间隔 %.2fs · %.0f 秒后转阶段" % [
			interval, maxf(_phase1_total() - phase_t, 0.0)]
	return "② 天降 · 间隔 %.2fs" % interval


func codex_intro() -> String:
	return "一身暗金甲的剑士。它越打越急：先是稳稳一剑一剑地挥，越挥越快直到快成一片残影，热身够了就召来天罚——巨剑一把接一把地砸下来，挨砸的还得原地站一会儿。"


func codex_points() -> Array:
	return [
		"第一阶段：开局等 3 秒挥第一剑，之后用 2 秒把间隔从 3 秒匀速压到 0.1 秒，按 0.1 秒的密度保持 5 秒后转阶段（三个数都能调）",
		"第二阶段：同一套先慢后快——起步 1.5 秒一出手，2 秒内加速到上限 0.1 秒后一直保持。举剑蓄力散发圣光，锁定血量最多的敌人从天上砸巨剑，落地有冲击波和碎石",
		"二阶段打中的人会定身：挨一下原地站 1 秒（速度打成 0，照样会被别的球撞开）",
		"砸地的密度另有一条：每「二阶段每几次出手砸一次地」次出手砸一次。默认 1＝每次都砸；调成 2 或 3 就是边挥边砸；调成 0 就是纯挥剑",
		"二阶段举剑蓄力期间照常移动，不会钉在原地当靶子",
	]
