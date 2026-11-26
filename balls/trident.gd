extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  海皇（原名三叉戟球，2026-11-24 用户改名）
#
#  用户 2026-11-24：「球旁边竖着一个三叉戟，敌人靠近时连续转三圈伤害，
#  较远时刺出三叉戟，将球插在墙壁上动弹不得，过一会再收回去」
#  同日追加三条：
#    ① 三叉戟要【扔出去】，不是原地变长  → 戟是真飞的物体，插完飞回来
#    ② 挥舞要【残影特效】                  → 金色扇面 + 三把残影戟
#    ③ 线条太卡通、【细长写实】、别圆润、【头部太大】
#                                          → 全部改硬边多边形，柄更细、叉头收窄
#
#  三招，按【敌人距离】自己挑：
#    ① 旋   —— 敌人进了 spin_range：三叉戟绕身连转 spin_turns 圈，
#                叉头扫过谁谁掉血（每圈每人最多吃一次，三圈最多三次）
#    ② 掷   —— 敌人还在 thrust_range 内：整把戟脱手飞出去，
#                叉尖扎中就把对方【钉到最近的墙上】定住，戟插在那儿；
#                空掷则插进墙里；到时间戟自己飞回手里
#    ③ 待机 —— 三叉戟竖立在球上，慢慢晃
#
#  ⚠ 戟是独立飞行的：spear_pos 是「握把」在世界里的坐标，脱手后不再跟球。
#    「钉在墙上」也不是给个推力让他自己撞墙：直接算「沿命中方向到场地内壁的交点」，
#    一帧把人放到位，接着 apply_stun 定住 —— 这样柄、叉、人三点永远在一条线上
# ═══════════════════════════════════════════════════════════════

enum Mode { IDLE, SPIN, THROW, STUCK, BACK }

# ── 出手距离
var spin_range := 340.0        # 敌人比这近 → 用旋转
var thrust_range := 620.0      # 敌人比这远、但在范围内 → 掷戟（射程内才出手）
var reach_extra := 14.0        # 掷戟命中的额外宽容（旋转不吃这个，见下面的两个大小）

# ── 戟的两个大小（2026-11-25 用户：「判定范围要和旋转状态下三叉戟的大小一致，
#   旋转和常态的戟大小是不一样的，常态没有旋转起来的大」，且【两个状态都要能调】）
#   旋转时的戟靠 size_spin 放大（连判定一起放大），常态靠 size_idle。
#   旋转判定 = 叉尖的真实半径（_tip_len() * size_spin）+ 对方球半径
#   —— 看着有多长，就打多远，不再有「挥了半天打不到人」。
var size_idle := 1.0           # 常态（待机 / 掷出 / 钉住 / 收回）的戟大小倍率
var size_spin := 1.42          # 旋转时的戟大小倍率（默认＝原来水刃扫到的最大范围）

# ── 旋
var spin_turns := 3            # 转几圈
var spin_time := 0.62          # 转完这几圈用多久（秒）
var spin_damage := 4.0         # 每圈每人的伤害
var spin_cd := 1.5             # 转完之后歇多久才能再出手

# ── 掷
var throw_speed := 2100.0      # 戟脱手后的飞行速度（像素/秒）
var thrust_damage := 10.0      # 扎中一下多少血
var thrust_heal := 12.0        # 扎中人立刻回多少血（2026-11-25 用户：「击中人立刻回大量血」）
var thrust_out := 0.55         # 空掷（只扎进墙里）插多久才飞回来
var thrust_back := 0.65        # 冷却：掷完歇多久
var pin_time := 2.2            # 把人钉在墙上最多多久（0 = 只扎不定身）
var thrust_cd := 2.4           # 收回来之后还要再歇多久
# ── 回程自旋（2026-11-25 用户：「三叉戟回来时，以自旋的样子回到海皇手中，
#   在旋转路上碰到敌人造成一次伤害，从钉在墙上到戟回来到手里整个过程流畅」）
#   2026-11-26 用户改口径：「它旋转速度应该和近战一样……常态下它回来时你应该
#   给我的参数是【回来时旋转圆心的移动速度】，而不是转几圈，他是一直在转的」
#   → 转的角速度直接取近战那一套（spin_turns / spin_time），
#     玩家调的是【戟的圆心往回收多快】，转几圈是这两者算出来的结果，不再单独设。
var back_speed := 820.0        # 收回时旋转圆心的移动速度（像素/秒），越小转得越久
var back_damage := 4.0         # 回程路上每切到一个人多少血（整段回程每人只算一次）
#  大招里掷中之后：2026-11-26 用户「插到人……死死的把人定在墙上，
#  然后短暂的延迟再旋转收回来」——所以先钉住 ult_pin_delay 秒，再走自旋收回
var ult_pin_delay := 0.45      # 大招里扎中人之后，先在墙上钉多久再抽回来

# ── 钉住 = 只锁移动（2026-11-25 用户澄清：禁锢就是「动不了」，
#   技能照放、CD 照走，之前那套「冻结技能 CD」是我理解错了，已全部拆掉）
#   钉住期间干两件事：
#     ① 被钉的人每秒砸戟 N 次（挣脱），砸空 `pin_hp` 就提前自由
#     ② 戟持续抽被钉人的血，抽到多少自己按比例回多少（这就是海皇的回血来源）
#   ⚠ 原来「每秒」是每帧结算，一帧一个字刷满屏（用户看到的红字乱跳），
#     现在全部改成按次结算：掉血一秒分几次、每次几滴，都能单独调
# 戟被钉住时的独立血量（0 = 打不断，只能等时间）。
#   ⚠ 2026-11-25 用户：「三叉戟自己不会掉磨损，这个是你自作主张了，
#     把这个每秒自动掉血条删了」—— 原来有一份「每秒自动掉 pin_break 血」的磨损，
#     那是上一轮我自己加的机制，已经整段删掉。
#     现在戟血【只】会被真正打上来的招式扣掉（被钉的人优先索敌打戟、别人打到戟身上），
#     没有任何球碰它，它就一滴不掉，老老实实钉满 pin_time。
var pin_hp := 220.0
var pin_drain_times := 2.0     # 抽血一秒结算几次（1 = 一秒一个伤害字）
var pin_drain_dmg := 4.5       # 每次抽几滴血
var pin_leech := 1.0           # 抽到的血回给自己多少（1.0 = 抽多少回多少）

# ── 决战技 · 嗜血（2026-11-25 用户定的新机制，旧的「血祭」整套已拆）
#   计量方式：戟【不在手上】的时间累加 —— 掷出中 / 钉住中 / 飞回来中都算。
#   攒够 ult_need 秒 → 一次性扣一大管血，进入嗜血：
#     · 伤害加成从 ult_boost 开始【线性衰减】到 0（越打越虚）
#     · 回血 × ult_heal_mul
#     · 期间【不再投掷】，只能用旋
#     · 结束那一瞬间（加成和回血都先清掉）立刻补一记投掷
#   ⚠ 扣的是海皇【本体】的 hp，不是戟那根 pin_hp
var ult_need := 40.0           # 戟脱手累计多少秒放决战技
var ult_cost := 25.0           # 放的那一下自扣多少血（一大管）
var ult_time := 12.0           # 嗜血持续几秒
var ult_boost := 2.0           # 嗜血开始时伤害 +几成（2.0 = +200%），线性衰减到 0
var ult_heal_mul := 3.0        # 嗜血期间回血提高几倍（3.0 = 三倍）
# 2026-11-25 用户补的四条：
#   ① 大招期间旋转【会扣血】（跟以前血祭一样），命中人会回血；常态不扣也不回
#   ② 大招期间 CD 时间减半（用户澄清：「我说的是 cd 时间减半」，不是动作变快）
#   ③ 开局不投掷：掷的冷却一开始就是满的
var ult_spin_cost := 8.0       # 大招期间：每转一次自扣多少血（0＝不扣）
var ult_spin_heal := 3.0       # 大招期间：旋每命中一次回多少血（0＝不回）
var ult_speed_mul := 2.0       # 大招期间 CD 缩短倍数（2.0 = 冷却时间减半）
var start_throw_cd := 3.0      # 开局掷的冷却（秒，0＝开局立刻能扔）

# ── 三叉戟外形（2026-11-24 用户要「圆心可调 / 更修长 / 尖头」）
#   几何只剩「整根多长 + 球心在整根的哪个位置」，前后长度由这两个数推出来，
#   跟参考包 index.html 的 grip 是同一个意思（改 grip 就等于改前后比例）
var tri_span := 440.0          # 整根总长（柄尾 → 叉尖）
var tri_grip := 0.60           # 球心在整根上的位置：0.5=正中，越大柄越长、叉头那截越短
var tri_slim := 1.15           # 修长程度：>1 = 沿轴不变、横向压窄（头更细、柄更瘦）
var tri_scale := 1.0           # 整体缩放
var pin_pierce := 26.0         # 钉墙时戟尖插进墙里多深
# 图标那条路专用：main 把「世界→图标格」的画布变换塞进来，_base_xf() 直接交出去。
# 留成 IDENTITY 表示按正常的世界变换走（战场）
var icon_xf := Transform2D.IDENTITY

# ── 运行时状态
var mode: int = Mode.IDLE
var mode_t := 0.0              # 当前状态走了多久
var cd_spin := 0.0             # 旋的独立冷却（跟掷互不影响）
var cd_throw := 0.0            # 掷的独立冷却
var spin_angle := 0.0          # 旋转角度（弧度，0 = 指向上）
var spin_ang0 := 0.0           # 这一轮起手时的角度（算「第几圈」用，见 _begin_spin）
var spin_hits: Dictionary = {} # 目标 instance_id -> 已经被扫到第几圈（-1 = 这圈还没挨）
var rest_lean := 0.0           # 待机时那把戟的小摆动（弧度）

# ── 戟本体（脱手后独立于球）
var spear_pos := Vector2.ZERO  # 握把（柄靠近球那一端）在世界里的坐标
var spear_dir := Vector2.UP    # 戟指向
var spear_from := Vector2.ZERO # 飞回来时的起点
var spear_back_t := 0.0        # 飞回来走了多久
var spear_back_dur := 0.25     # 飞回来要多久
var back_from_ang := 0.0       # 回程自旋的起转角（插着那一刻的朝向）
var back_hits: Dictionary = {} # 回程已经切过的人（整段每人只吃一下）
var back_ang := 0.0            # 回程当前的朝向角（UP 基准，绘制残影要用）
var stuck_t := 0.0             # 还插着多久
var fly_dist := 0.0            # 已经飞了多远（超过射程就收）
var thrust_hit = null          # 扎中的人（钉住期间保持引用）
var pin_hp_cur := 0.0          # 戟当前剩多少血（钉住时才 > 0）
var pin_hp_max := 0.0          # 这一钉开始时满血多少（给血条用，pin_hp 改参数后不会横跳）
var pin_break_fx := 0.0        # 戟被砸时那一下的火星计时
var pin_drain_acc := 0.0       # 抽血累加器：攒够 1/pin_drain_times 结算一次
var pin_hp_shown := 0.0        # 血条显示值：追着真实戟血走，避免一格一格猛跳
# 被钉的人「就贴在戟身上」这件事，要按节拍喂给他的 on_contact，
# 否则音速冲刺、焰苇爆炸这类「靠碰上才触发」的招式一辈子打不到戟
#   · PIN_TOUCH_TICK：贴脸节拍，跟 main._collide 里定身磨的 0.18 秒同一个口径
#   · PIN_MASH_TICK ：他本体的碰撞伤害，用户定的口径是【一秒一次】
var pin_touch_acc := 0.0
var pin_mash_acc := 0.0
# 决战技 · 嗜血（见文件头「决战技」那一段的机制说明）
var ult_off := 0.0             # 戟脱手累计了多久（掷出/钉住/收回都算，攒够 ult_need 就放）
var ult_active := false        # 现在是不是在嗜血状态
var ult_t := 0.0               # 嗜血还剩多久
var ult_len := 1.0             # 这一轮嗜血总共多久（算衰减比例用，参数中途被改也不会乱）
var ult_pending_throw := false # 嗜血刚结束、还欠一记投掷（等回到待机那一帧补）
var ult_boost_off := false     # 血不够付 ult_cost：进大招但不扣血、也没增伤
# 被钉的人「优先索敌」要打的那个假目标（见 balls/pin_proxy.gd）——
# 它挂在【对方】身上（对方.pin_proxy），海里这边留一份引用好每帧同步位置
var pin_victim_proxy = null
# ── 拖行（2026-11-25 用户：插中人要顺着戟的速度一路顶到墙上，不能瞬移）
#   戟扎到人的那一刻不把人瞬移贴墙，而是【接着飞】、把人一路推到内壁，
#   推到头才真正钉住。drag_left = 还剩多少像素才到墙
var drag_hit = null
var drag_left := 0.0

# ── 纯视觉
var fly_trails: Array = []     # {p: 握把位置, d: 方向, t: 剩余寿命} —— 飞行拖尾

# ── 水特效运行时
var fx_drops: Array = []       # 水珠 {p, v, t, r}
var fx_hits: Array = []        # 命中 {c: 接触点, bp: 球心, d: 冲量方向, t, sc}
var fx_drop_t := 0.0           # 上一次甩水珠过去多久
var blood_puffs: Array = []    # 血雾 {t, max, r, sc, sd} —— 出招/大招起手时从球身炸开的那一圈
var blood_seed := 0.0          # 每次冒血雾换一个种子，形状才不会每帧一样
# ── 嗜血血雾（决战技期间一直挂着的一层）
#   2026-11-25 用户：「大招期间特效带上浓厚的血雾，特效不要用现在简单的
#   红色的小球替代，做精致一点」—— 所以不是几个红圆点，是
#   ① 三圈错开转动的不规则柔雾（wobble 多边形，不是圆）
#   ② 绕身甩出去的血丝（带分节拖尾，越远越淡）
#   ③ 压在球身上的一层薄雾 + 台面上摊开的一圈
var ult_swirl := 0.0           # 血雾整体相位（一直转，所有层都吃它）
const TRAIL_LIFE := 0.20

# 钉住期间「他贴着戟」的两种节拍（秒），见上面 pin_touch_acc 的注释
const PIN_TOUCH_TICK := 0.18   # 贴脸喂 on_contact：音速冲刺 / 焰苇爆炸这种才触发得到
const PIN_MASH_TICK := 1.0     # 本体碰撞伤害：一秒一次（用户 2026-11-25 定的口径）

# ── 配色（视频里那把是暖金，不是圣剑那种冷银）
const GOLD_HI := Color("#fff6d2")
const GOLD := Color("#f5d068")
const GOLD_MID := Color("#d8a93a")
const GOLD_DEEP := Color("#8b6517")
const GOLD_SHADOW := Color("#4a3007")

# ── 水特效素材（KanaWorks_AI，免费商用但必须署名，见 CREDITS.md）
#   裁过：slash 只留第 0-1 行（帧 0-15），impact 只留第 3-5 行（原第 24-47 帧），
#   格子 128²（原 256² 降一半），两张合计显存约 0.7MB
const TEX_SLASH := preload("res://balls/art/fx/fx_water_slash.png")
const TEX_IMPACT := preload("res://balls/art/fx/fx_water_impact.png")
const FX_CELL := 128
const FX_COLS := 8
const IMPACT_ROW0 := 24        # impact 图集里第 30 帧 = 索引 6

# ── 三叉戟精灵（参考包 assets/fx_trident.png：从截图抠出 + 杆身重建 + 抛光）
#    参数照 fx_trident.json：杆尾 (4.3,422.6)、握把 (525.3,216.2)、主轴 -0.37727 rad
#    ⚠ 缩放只锚定【前端】：叉尖必须精确落在打击点上；按全长缩会短一截，看着像打空
#    三个叉齿的末端已经【改在模型里】做成尖刃了（_工具/削尖戟头.gd 烧进 png），
#    运行时不再叠加任何刃形绘制 —— 所以戟头就是这张图本身，没有贴片痕
const TEX_TRIDENT := preload("res://balls/art/fx/fx_trident_sharp.png")
const TEX_TRIDENT_GHOST := preload("res://balls/art/fx/fx_trident_ghost.png")
const TRD_W := 884.0
const TRD_H := 433.0
const TRD_PX := 525.3          # 握把在精灵里的位置
const TRD_PY := 216.2
const TRD_THETA := -0.37727    # 精灵主轴角度（叉尖朝右上，图像 y 轴朝下）
const TRD_AXIS := 934.1        # 主轴全长（柄尾 → 叉尖）
const TRD_TIP := 382.0         # 握把 → 最远齿尖（削尖后中齿尖外移到 878.9,71.7）

# 被钉住的人「优先索敌」打的那个假目标（冒充一颗球，位置随戟尖走）
#   ⚠ 它放在 entities/ 不在 balls/：balls/ 下每一份都被当「真球」检查
#     （减速倍率、参数面板、图鉴渲染…），一个永不走 update 的假目标没必要去凑那个数
const PinProxy := preload("res://entities/pin_proxy.gd")


func _init() -> void:
	display_name = "海皇"
	color = Color("#d8ab33")
	radius = 52.0
	hp = 95.0
	max_hp = 95.0
	mass = 55.0
	travel_speed = 520.0
	contact_damage = 0.0


func on_spawn() -> void:
	mode = Mode.IDLE
	mode_t = 0.0
	cd_spin = 0.4       # 开局给一点点缓冲，别一落地就出招
	# 2026-11-25 用户：「开局不会投掷，默认开局投掷处于 cd」
	cd_throw = maxf(start_throw_cd, 0.0)
	spin_angle = 0.0
	spin_hits.clear()
	rest_lean = 0.0
	_thrust_home()
	fly_trails.clear()
	fx_drops.clear()
	fx_hits.clear()
	fx_drop_t = 0.0
	blood_puffs.clear()
	ult_off = 0.0
	ult_active = false
	ult_t = 0.0
	ult_len = 1.0
	ult_pending_throw = false
	ult_swirl = 0.0
	ult_boost_off = false


func on_battle_reset() -> void:
	on_spawn()


# 戟归位（握在手里）
func _thrust_home() -> void:
	# 手上这杆戟要归位了：先把挂在别人身上的「优先索敌」假目标摘掉，
	# 不然对方会一直朝一把已经回手的戟挥拳
	if thrust_hit != null and is_instance_valid(thrust_hit):
		thrust_hit.pin_detach()
	pin_victim_proxy = null
	drag_hit = null
	drag_left = 0.0
	spear_pos = pos
	spear_dir = Vector2.UP.rotated(rest_lean)
	spear_from = pos
	spear_back_t = 0.0
	back_ang = 0.0
	back_hits.clear()
	stuck_t = 0.0
	fly_dist = 0.0
	thrust_hit = null


# 被禁技：正在放的招直接收掉，戟立刻回到手里，别留半截戟在空中
func interrupt_skill() -> void:
	_let_go()
	mode = Mode.IDLE
	mode_t = 0.0
	_thrust_home()
	fly_trails.clear()
	fx_drops.clear()
	fx_hits.clear()


func param_defs() -> Array:
	var d := super.param_defs()
	# 2026-11-25 用户：参数别再乱成一团，按技能分组折叠起来
	#   ⚠ 同组的条目必须【连续排列】，main 是「group 变了才开一个新组」
	#
	# 2026-11-25 用户第二次骂：「调参数数值你有的选项会限制我的数字，
	#   我要填 1，你最低只能弄到 2」—— 根因是 main._num_field 把输入 snappedf 到
	#   步长网格上（步长 2 的项输入 1 就被吃成 0 或 2）。那边已经改成「手打不吸附」，
	#   这里再把 min 放宽、step 调细一遍：上下限只管「别填出会崩的数」，不管人。
	d.append_array([
		{"key": "spin_range", "group": "旋 · 近身",
		 "label": "比这近就转（距离）", "type": "num", "min": 0.0, "max": 800.0, "step": 10.0},
		{"key": "spin_turns", "group": "旋 · 近身",
		 "label": "转几圈", "type": "num", "min": 0.5, "max": 10.0, "step": 0.5},
		{"key": "spin_time", "group": "旋 · 近身",
		 "label": "转这几圈用几秒", "type": "num", "min": 0.02, "max": 4.0, "step": 0.02},
		{"key": "spin_damage", "group": "旋 · 近身",
		 "label": "每圈每人的伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1},
		{"key": "spin_cd", "group": "旋 · 近身",
		 "label": "转完歇几秒（和掷分开算）", "type": "num", "min": 0.0, "max": 10.0, "step": 0.1},

		{"key": "thrust_range", "group": "掷 · 远程",
		 "label": "最远能扎到多远", "type": "num", "min": 0.0, "max": 1400.0, "step": 10.0},
		{"key": "throw_speed", "group": "掷 · 远程",
		 "label": "戟飞多快", "type": "num", "min": 50.0, "max": 6000.0, "step": 50.0},
		{"key": "thrust_damage", "group": "掷 · 远程",
		 "label": "扎中一下多少血", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1},
		{"key": "thrust_heal", "group": "掷 · 远程",
		 "label": "扎中人立刻回多少血（0＝不回）", "type": "num", "min": 0.0, "max": 200.0, "step": 0.5},
		{"key": "thrust_out", "group": "掷 · 远程",
		 "label": "扎空时插在墙里几秒才飞回", "type": "num", "min": 0.0, "max": 3.0, "step": 0.05},
		{"key": "thrust_cd", "group": "掷 · 远程",
		 "label": "收回来后再歇几秒（和旋分开算）", "type": "num", "min": 0.0, "max": 12.0, "step": 0.1},
		{"key": "reach_extra", "group": "掷 · 远程",
		 "label": "掷戟扎人的宽容（像素，旋转不吃这个）", "type": "num", "min": 0.0, "max": 120.0, "step": 1.0},
		{"key": "start_throw_cd", "group": "掷 · 远程",
		 "label": "开局掷的冷却几秒（0＝开局立刻能扔）", "type": "num", "min": 0.0, "max": 30.0, "step": 0.5},

		{"key": "back_speed", "group": "收回 · 自旋",
		 "label": "收回时旋转圆心往回收多快（像素/秒）", "type": "num", "min": 60.0, "max": 3000.0, "step": 10.0},
		{"key": "back_damage", "group": "收回 · 自旋",
		 "label": "回程切到一个人多少血（每人只算一次）", "type": "num", "min": 0.0, "max": 100.0, "step": 0.5},
		{"key": "ult_pin_delay", "group": "收回 · 自旋",
		 "label": "大招里扎中人后先在墙上钉几秒再抽回来", "type": "num", "min": 0.0, "max": 4.0, "step": 0.05},

		{"key": "pin_time", "group": "钉住 · 禁锢",
		 "label": "把人钉在墙上最多几秒（0＝不钉）", "type": "num", "min": 0.0, "max": 8.0, "step": 0.1},
		{"key": "pin_pierce", "group": "钉住 · 禁锢",
		 "label": "戟尖插进墙里多深", "type": "num", "min": 0.0, "max": 60.0, "step": 0.5},

		{"key": "pin_hp", "group": "钉住 · 戟的血",
		 "label": "戟被打断需要多少血（0＝打不断）", "type": "num", "min": 0.0, "max": 800.0, "step": 1.0},

		{"key": "ult_need", "group": "决战技 · 嗜血",
		 "label": "戟脱手累计多少秒放决战技", "type": "num", "min": 1.0, "max": 120.0, "step": 0.5},
		{"key": "ult_cost", "group": "决战技 · 嗜血",
		 "label": "放的时候一次扣多少血（一大管）", "type": "num", "min": 0.0, "max": 500.0, "step": 1.0},
		{"key": "ult_time", "group": "决战技 · 嗜血",
		 "label": "嗜血持续几秒（期间不投掷）", "type": "num", "min": 0.5, "max": 60.0, "step": 0.5},
		{"key": "ult_boost", "group": "决战技 · 嗜血",
		 "label": "开场伤害提高几成（2＝+200%，线性降到 0）", "type": "num", "min": 0.0, "max": 20.0, "step": 0.1},
		{"key": "ult_heal_mul", "group": "决战技 · 嗜血",
		 "label": "嗜血期间回血提高几倍（3＝三倍）", "type": "num", "min": 1.0, "max": 10.0, "step": 0.1},
		{"key": "ult_spin_cost", "group": "决战技 · 嗜血",
		 "label": "大招期间：每转一次自扣多少血", "type": "num", "min": 0.0, "max": 200.0, "step": 0.5},
		{"key": "ult_spin_heal", "group": "决战技 · 嗜血",
		 "label": "大招期间：旋每命中一次回多少血", "type": "num", "min": 0.0, "max": 100.0, "step": 0.5},
		{"key": "ult_speed_mul", "group": "决战技 · 嗜血",
		 "label": "大招期间 CD 缩短倍数（2＝冷却减半）", "type": "num", "min": 1.0, "max": 5.0, "step": 0.1},

		{"key": "pin_drain_times", "group": "钉住 · 吸血",
		 "label": "一秒抽几次血（1＝一秒一个字）", "type": "num", "min": 0.0, "max": 10.0, "step": 0.1},
		{"key": "pin_drain_dmg", "group": "钉住 · 吸血",
		 "label": "每次抽几滴血", "type": "num", "min": 0.0, "max": 60.0, "step": 0.1},
		{"key": "pin_leech", "group": "钉住 · 吸血",
		 "label": "抽到的血回给自己几成（1＝抽多少回多少）", "type": "num", "min": 0.0, "max": 3.0, "step": 0.05},

		{"key": "tri_span", "group": "戟 · 外形",
		 "label": "整根总长（柄尾到叉尖）", "type": "num", "min": 40.0, "max": 900.0, "step": 5.0},
		{"key": "tri_grip", "group": "戟 · 外形",
		 "label": "球心在戟身的位置（0.5 正中，越大柄越长）", "type": "num", "min": 0.02, "max": 0.98, "step": 0.01},
		{"key": "tri_slim", "group": "戟 · 外形",
		 "label": "修长程度（越大头越窄柄越细）", "type": "num", "min": 0.20, "max": 3.00, "step": 0.01},
		{"key": "tri_scale", "group": "戟 · 外形",
		 "label": "整体缩放", "type": "num", "min": 0.05, "max": 3.0, "step": 0.01},

		{"key": "size_idle", "group": "戟 · 两个大小",
		 "label": "常态的戟多大（倍率，掷出/钉住都算常态）", "type": "num", "min": 0.10, "max": 4.00, "step": 0.01},
		{"key": "size_spin", "group": "戟 · 两个大小",
		 "label": "旋转时的戟多大（倍率，判定范围就按这个算）", "type": "num", "min": 0.10, "max": 4.00, "step": 0.01},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		fly_trails.clear()
		_let_go()
		_thrust_home()
		return
	if world == null:
		return

	_tick_fx(dt)

	# 被禁技：戟扔在外面的自己飞回来，别永远留在半空
	if skill_blocked():
		if mode == Mode.THROW or mode == Mode.STUCK:
			_recall()
		elif mode == Mode.BACK:
			_tick_back(dt)          # 已经在回来的路上，让它走完
		return

	var dm: float = rate_mult()
	mode_t += dt * dm

	# 决战技：① 戟脱手的时间（掷出/钉住/收回）累加；② 嗜血倒计时
	_tick_ult(dt)

	match mode:
		Mode.IDLE:
			_tick_idle(dt * dm)
		Mode.SPIN:
			_tick_spin(dt * dm)
		Mode.THROW:
			_tick_throw(dt)
		Mode.STUCK:
			_tick_stuck(dt)
		Mode.BACK:
			_tick_back(dt)


# 决战技的计时：① 戟脱手多久 ② 嗜血还剩多久
func _tick_ult(dt: float) -> void:
	# ① 脱手计时：掷出 / 钉住 / 收回 都算「手上没戟」
	if mode == Mode.THROW or mode == Mode.STUCK or mode == Mode.BACK:
		ult_off += dt
		if not ult_active and ult_need > 0.0 and ult_off >= ult_need:
			_begin_ult()
	# ② 嗜血倒计时：到点就结束（结束里会补那一记投掷）
	if ult_active:
		ult_t -= dt
		ult_swirl += dt * 1.6      # 血雾相位：所有层都靠它转起来
		if ult_t <= 0.0:
			_end_ult()
	# ③ 欠着的那一记投掷：一旦回到待机就立刻补上
	if ult_pending_throw and mode == Mode.IDLE:
		_try_ult_throw()


func _tick_idle(dt: float) -> void:
	# 待机：戟慢慢地转（视频里它一直转，不是死竖着），顺手带一点点摆动
	rest_lean = wrapf(rest_lean + dt * 0.75, -PI, PI)
	spear_dir = Vector2.UP.rotated(rest_lean)
	spear_pos = pos
	# 近程、远程两条冷却各算各的：旋完只封旋，掷完只封掷
	cd_spin = maxf(cd_spin - dt, 0.0)
	cd_throw = maxf(cd_throw - dt, 0.0)

	var t = _nearest()
	if t == null:
		mode_t = 0.0     # 没敌人就一直待机，摆动相位归零免得越飘越远
		return
	var dist: float = pos.distance_to(t.pos)
	# 掷的距离按【预判落点】量：人在跑的时候，得按他跑到哪来算射程，
	#   否则明明追得上，却因为「现在太远」白站一帧
	var throw_dist: float = pos.distance_to(_aim_point(t))
	# 2026-11-24 用户：掷的技能好了就【优先】扔出去，不要等人走远了才肯扔。
	#   所以先看掷、再看旋 —— 掷在射程内且 CD 好了就立刻脱手，贴身也照样扎
	#   ⚠ 2026-11-25 用户改了：嗜血期间【也可以投掷】了 ——
	#     但那一发变成「命中回一次血就立刻自旋回来」，不把人钉在墙上（见 _tick_throw）
	if throw_dist <= thrust_range and cd_throw <= 0.0:
		_begin_throw(t)
	elif dist <= spin_range and cd_spin <= 0.0:
		_begin_spin()


# ① 旋：绕身连转 spin_turns 圈，每圈每人最多吃一次
func _begin_spin() -> void:
	# 2026-11-25 用户：「大招期间，海皇旋转三叉戟会扣血，和之前一样，
	#   然后命中人会回血，常态还是保持现在」—— 所以只在大招里烧血
	if ult_active and ult_spin_cost > 0.0:
		hp = maxf(hp - ult_spin_cost, 1.0)
		blood_mist(0.85)
	mode = Mode.SPIN
	mode_t = 0.0
	# 从当前朝向接着转，别跳一下
	#   ⚠ 「第几圈」必须按【这一轮转过的角度】算（spin_angle - spin_ang0），
	#   不能按绝对角度 floor(spin_angle / TAU)：起手角度不是 0 的话会多出一个圈号，
	#   同一个目标就会多吃一次伤害（仿真里表现为「三圈打四次」）
	spin_ang0 = rest_lean
	spin_angle = rest_lean
	spin_hits.clear()
	note_skill_cast()


func _tick_spin(dt: float) -> void:
	var total: float = maxf(spin_time, 0.05)
	var turns: float = maxf(spin_turns, 1.0)
	var speed: float = TAU * turns / total
	spin_angle += speed * dt


	# 水珠：每 33 毫秒从叉尖沿【切线】甩一颗（水一旦离刃，在台面惯性系里就是直线滑）
	fx_drop_t += dt
	var kk: float = _fx_k()
	while fx_drop_t >= 0.033:
		fx_drop_t -= 0.033
		var tan: Vector2 = Vector2.UP.rotated(spin_angle + PI * 0.5)
		if fx_drops.size() < 40:
			fx_drops.append({
				"p": pos + Vector2.UP.rotated(spin_angle) * _tip_now(),
				"v": tan * (330.0 * kk),
				"t": 0.0,
				"r": (2.4 + 2.2 * _hash1(fx_drops.size() + 5)) * kk,
			})

	var dir := Vector2.UP.rotated(spin_angle)
	spear_dir = dir
	spear_pos = pos

	# 旋转判定：戟是从球心往外伸的一根，转一圈 = 把半径内的整个圆盘扫一遍。
	#   ⚠ 2026-11-25 用户：「经常没打到人就开始挥舞」—— 原来判定只有 b.radius + 14，
	#   而旋转时看到的戟比这个长得多（水刃+残影扫到 1.4 倍）。
	#   现在判定半径直接取【当前旋转倍率下叉尖的真实半径】，看着多长就打多远。
	var tip_r: float = _tip_now()

	for b in world.balls:
		if b == self or b.is_gone() or is_ally(b):
			continue
		# 这一轮最多扫到「转了几圈」那么多个圈号：
		#   收尾那一帧 spin_angle 会刚好跨过第 N 圈的边界，不夹住就会多打一次
		var lap: int = mini(int(floor((spin_angle - spin_ang0) / TAU)),
			maxi(int(ceil(turns)) - 1, 0))
		if int(spin_hits.get(b.get_instance_id(), -1)) >= lap:
			continue     # 这一圈已经扫过他一次了
		if pos.distance_to(b.pos) <= tip_r + b.radius:
			spin_hits[b.get_instance_id()] = lap
			if world.damage(b, spin_damage * _ult_mult(), self):
				note_skill_hit()
				# 大招期间命中回血（常态不回，用户要「常态还是保持现在」）
				if ult_active and ult_spin_heal > 0.0:
					_ult_heal(ult_spin_heal)
			# 命中水花：接触点在球缘朝支点那一侧（不是球心）
			var n: Vector2 = b.pos - pos
			if n.length() < 0.01:
				n = Vector2.RIGHT
			n = n.normalized()
			_fx_hit(b.pos - n * (b.radius * 0.86), b.pos, n,
				[0.62, 0.80, 1.15][mini(lap, 2)])

	if mode_t >= total:
		mode = Mode.IDLE
		mode_t = 0.0
		cd_spin = spin_cd * cd_mul()


# ② 掷：整把戟脱手飞出去
func _begin_throw(target) -> void:
	mode = Mode.THROW
	mode_t = 0.0
	thrust_hit = null
	fly_dist = 0.0
	spear_pos = pos
	spear_dir = (_aim_point(target) - pos).normalized()
	if spear_dir.length() < 0.001:
		spear_dir = Vector2.UP
	fly_trails.clear()
	note_skill_cast()


func _tick_throw(dt: float) -> void:
	# 0. 正在顶着人走：这一段里戟和人是同一个整体，位置全由 _drag_step 摆
	#    （不这么写的话，戟会照常往前飞、人却留在原地，看着就是「穿过去」）
	if drag_hit != null:
		_drag_step(dt)
		return

	var L: float = _tip_now()
	var step: float = throw_speed * dt
	var old_tip: Vector2 = spear_pos + spear_dir * L
	spear_pos += spear_dir * step
	fly_dist += step
	var new_tip: Vector2 = spear_pos + spear_dir * L

	# 拖尾：留下刚才握把的位置
	fly_trails.append({"p": spear_pos - spear_dir * step, "d": spear_dir, "t": TRAIL_LIFE})

	# 1. 扎到人：扎中之后【不瞬移】——先顺着飞的方向把人顶到墙上（见 _drag_step）
	for b in world.balls:
		if b == self or b.is_gone() or is_ally(b):
			continue
		if _seg_hits_circle(old_tip, new_tip, b.pos, b.radius + reach_extra):
			thrust_hit = b
			if world.damage(b, thrust_damage * _ult_mult(), self):
				note_skill_hit()
			# 2026-11-25 用户：「投掷：击中人立刻回大量血」——
			#   常态和大招都回，量由 thrust_heal 定（大招里再吃 ult_heal_mul 倍率）
			if thrust_heal > 0.0:
				_ult_heal(thrust_heal)
			# 2026-11-26 用户：「大招状态应该是插到人死死的把人定在墙上，
			#   然后短暂的延迟再旋转收回来」
			#   → 大招里【照样拖行 + 钉墙】，只是钉的时间换成 ult_pin_delay，
			#     钉完自然走 _recall 自旋收回（见 _pin_hold()）
			_begin_drag(b)
			return

	# 2. 扎到墙：戳进内壁里
	var a: Rect2 = world.ARENA
	var pad: float = 3.0
	if new_tip.x < a.position.x + pad or new_tip.x > a.end.x - pad \
			or new_tip.y < a.position.y + pad or new_tip.y > a.end.y - pad:
		var tp := Vector2(
			clampf(new_tip.x, a.position.x + pad, a.end.x - pad),
			clampf(new_tip.y, a.position.y + pad, a.end.y - pad))
		_fx_hit(tp, tp, spear_dir, 0.75)
		_lodge(tp, thrust_out, false)
		return

	# 3. 飞满射程还没扎到：收回来
	if fly_dist >= thrust_range:
		_recall()


# ══════════════════════════════════════════════════════════════
#  拖行：扎中人之后「顺着戟飞的方向把人一路顶到墙上」
#
#  用户 2026-11-25：「海王插到人应该顺着三叉戟哦的速度插到墙面，
#  我看你现在做的像是碰到球直接瞬移到墙上去了」
#  —— 以前是命中那一帧直接把人算到墙边（pos 赋值），视觉上就是瞬移。
#  现在：命中那一刻只把人【定住】，然后每帧跟戟用同一个 throw_speed 往前推，
#  推到外缘贴住内壁才真正钉死。推的时间 = 剩余距离 / throw_speed，
#  所以他真的是被「顶着飞过去」的，而不是被传送过去。
# ══════════════════════════════════════════════════════════════

# 命中瞬间：登记拖行目标，算还有多远到墙，把人先定住（不然他会自己走开）
func _begin_drag(target) -> void:
	# 不定身（pin_time <= 0）的那一版没有「钉住」可言，就按老样子点到为止
	if pin_time <= 0.0 or world == null:
		var tip_at: Vector2 = _pin_to_wall(target, spear_dir)
		_fx_hit(tip_at, target.pos, spear_dir, 1.15)
		_lodge(tip_at, pin_time, true)
		return

	drag_hit = target
	var d: Vector2 = spear_dir.normalized()
	# 还差多远才到墙：球心走到「wall - d*radius」的那个点
	var wall: Vector2 = _wall_point(target.pos, d, 0.0)
	drag_left = maxf(wall.distance_to(target.pos) - target.radius, 0.0)
	# 定住他（时长给够：拖行 + 后面钉着的那一段），方向朝反方向，解开后往回弹
	target.vel = Vector2.ZERO
	target.apply_stun(pin_time + drag_left / maxf(throw_speed, 1.0) + 0.2, -d)
	_fx_hit(target.pos, target.pos, d, 1.15)
	if world.has_method("shake"):
		world.shake(5.0, 0.10)


# 每帧：人和戟一起往前走，走到墙边就交给 _pin_to_wall 钉死
func _drag_step(dt: float) -> void:
	var b = drag_hit
	# 中途人没了（被别人打死 / 不算场上了）→ 戟别傻扛着，直接收
	if b == null or not is_instance_valid(b) or b.is_gone():
		drag_hit = null
		drag_left = 0.0
		_recall()
		return

	var d: Vector2 = spear_dir.normalized()
	var step: float = throw_speed * dt
	var move: float = minf(step, drag_left)

	# ① 人往前顶
	b.pos += d * move
	b.vel = d * throw_speed       # 只是给他一个「被顶飞」的速度感，定身会把它归零
	drag_left -= move

	# ② 戟跟着人：叉尖扎在他身上（比球心浅一点，看着才像插进去而不像穿过去）
	var L: float = _tip_now()
	var tip: Vector2 = b.pos - d * (b.radius * 0.35)
	spear_pos = tip - d * L
	fly_dist += move
	fly_trails.append({"p": spear_pos - d * move, "d": d, "t": TRAIL_LIFE})

	# ③ 顶到头了：这时候才真的钉住（_pin_to_wall 里那一下 pos 赋值已经是空操作）
	if drag_left <= 0.001:
		drag_hit = null
		var tip_at: Vector2 = _pin_to_wall(b, d)
		_fx_hit(tip_at, b.pos, d, 1.15)
		_lodge(tip_at, _pin_hold(), true)


# 这一钉该钉多久：
#   常态 = pin_time（玩家调的「把人钉在墙上最多几秒」）
#   嗜血 = ult_pin_delay（2026-11-26 用户：「大招状态应该是插到人死死的
#          把人定在墙上，然后短暂的延迟再旋转收回来」——钉一下就好，钉完自旋收回）
func _pin_hold() -> float:
	if ult_active:
		return maxf(ult_pin_delay, 0.0)
	return maxf(pin_time, 0.0)


# 把戟「钉」在 tip_at 这个点上，插 stay 秒
func _lodge(tip_at: Vector2, stay: float, into_body: bool) -> void:
	spear_pos = tip_at - spear_dir * _tip_now()
	mode = Mode.STUCK
	mode_t = 0.0
	stuck_t = maxf(stay, 0.02)
	if into_body and stay <= 0.0:
		# 不定身也让它停一下，不然竿子一闪就没了
		stuck_t = maxf(stuck_t, 0.25)


# 放人：只解禁锢（2026-11-25 用户澄清禁锢就只是「动不了」，不碰技能，
# 所以这里也没有任何解封动作，对方技能从一开始就没被影响过）
func _let_go() -> void:
	if thrust_hit != null and is_instance_valid(thrust_hit):
		# 把「优先索敌」的假目标摘掉：摘完对方立刻恢复正常的索敌
		thrust_hit.pin_detach()
		if not thrust_hit.is_gone():
			thrust_hit.release_stun()
	thrust_hit = null
	pin_victim_proxy = null
	drag_hit = null
	drag_left = 0.0
	pin_hp_cur = 0.0
	pin_hp_max = 0.0
	pin_hp_shown = 0.0
	pin_drain_acc = 0.0
	pin_touch_acc = 0.0
	pin_mash_acc = 0.0


# 假目标问我一句「这把戟现在还插着、还能打吗」（balls/pin_proxy.gd 的 is_gone）
func pin_alive() -> bool:
	if not alive or mode != Mode.STUCK:
		return false
	if thrust_hit == null or not is_instance_valid(thrust_hit) or thrust_hit.is_gone():
		return false
	# pin_hp <= 0 = 打不断的戟：血条不参与，永远算「还在」
	return pin_hp <= 0.0 or pin_hp_cur > 0.0


# 戟挨了一下真的攻击（被钉的人优先索敌打过来的，走 main.damage 的那个口子）。
#   —— 这跟「一秒一次碰撞伤害」是两本账：那条是站着磨，这条是真的打上来
func pin_take_hit(amount: float, _source) -> bool:
	if amount <= 0.0 or not pin_alive():
		return false
	if pin_hp <= 0.0:
		# 参数填 0 = 打不断的戟，伤害吸收掉但不掉血
		pin_break_fx = 0.22
		return true
	pin_hp_cur = maxf(pin_hp_cur - amount, 0.0)
	pin_break_fx = 0.22
	# 挨打反馈：戟身上冒一下火星（叉尖那一段，不是球心）
	var at: Vector2 = spear_pos + spear_dir * _tip_now() * 0.55
	if thrust_hit != null and is_instance_valid(thrust_hit):
		_fx_hit(at, thrust_hit.pos, spear_dir, 0.30)
	# 2026-11-26 用户：「光矢伤害对三叉戟打不满」——查下来伤害其实打上了
	#   （实测 8 秒能打掉 131 点戟血），只是【戟身上从来不冒伤害数字】，
	#   和打普通球的手感完全不一样，看着就像没吃到伤害。这里补上飘字。
	#   ⚠ 别直接调 main._fmt_hp（那是 main 的私有方法），这里自己按同口径格式化：
	#     保留一位小数，0.01~0.04 这种会被舍成 0 的兜到 0.1，免得看着像没打中
	if world != null and world.has_method("float_text"):
		var shown: float = roundf(amount * 10.0) / 10.0
		if shown <= 0.0:
			shown = 0.1
		world.float_text(at, "-" + str(shown), Color(1.0, 0.55, 0.45), 2)
	if pin_hp_cur <= 0.0:
		_break_pin()
	return true


# 戟被砸断：人立刻自由、戟自己飞回来（用户 2026-11-25：
# 「时间到之前血条清空则立刻回到海皇手里」）
func _break_pin() -> void:
	if world != null and world.has_method("shake"):
		world.shake(7.0, 0.14)
	_let_go()
	_recall()


# 抽到的血回给自己：走基类的 heal()（它会把「被奶了多少」记进 heal_total），
# 自己再补一笔 heal_done，然后冒一个绿色回血飘字
#   ⚠ 用户 2026-11-25：「你妈的海皇回血的数字呢」——
#     回血必须看得见，不然「抽血回血」这条机制在屏幕上等于不存在
func _suck_blood(dmg: float) -> void:
	if pin_leech <= 0.0:
		return
	var got: float = heal(dmg * pin_leech)
	if got <= 0.0:
		return
	heal_done += got
	if world != null and world.has_method("float_heal"):
		world.float_heal(pos, got)


# ══════════════════════════════════════════════════════════════
#  决战技 · 嗜血（2026-11-25 用户定的新机制）
#    计量：戟【不在手上】的时间 —— 掷出中 / 钉住中 / 飞回来中都算。
#          累计到 ult_need 秒 → 一次性扣一大管血，进嗜血。
#    嗜血：伤害加成从 ult_boost 开始【线性衰减】到 0；回血 × ult_heal_mul；
#          期间【不再投掷】（只能用旋）。
#    结束那一瞬间：加成和回血先清掉，紧接着立刻补一记投掷（那一记就是常态伤害）。
#    ⚠ 扣的是海皇【本体】的 hp，不是戟那根 pin_hp
#    ⚠ 旧的「每次出招自扣血 / 命中回血 / 30 血以下翻倍回血」整套已按用户要求删掉
# ══════════════════════════════════════════════════════════════

# 这一招的伤害倍率：只有嗜血期间才 > 1，而且随时间线性掉回 1
#   ⚠ 放的时候血不够付 ult_cost → 进大招但不扣血、也【没有增伤】（ult_boost_off）
func _ult_mult() -> float:
	if not ult_active or ult_boost_off:
		return 1.0
	var k: float = clampf(ult_t / maxf(ult_len, 0.01), 0.0, 1.0)   # 1 → 0
	return 1.0 + maxf(ult_boost, 0.0) * k


# 回血倍率：嗜血期间整体乘上去（用户：「回血提高 x 倍」）
func heal(amount: float) -> float:
	var a: float = amount
	if ult_active and a > 0.0:
		a = a * maxf(ult_heal_mul, 1.0)
	return super.heal(a)


# 打中了回血：走 heal()（于是也吃嗜血的倍率），回上去才冒绿字
func _ult_heal(amount: float) -> void:
	if amount <= 0.0:
		return
	var got: float = heal(amount)
	if got <= 0.0:
		return
	heal_done += got
	if world != null and world.has_method("float_heal"):
		world.float_heal(pos, got)


# 冷却倍率：嗜血期间【CD 时间减半】（用户 2026-11-25 澄清：
#   「攻速这里你可能有误解，我说的是 cd 时间减半」—— 不是动作变快，
#   旋/掷的冷却直接按这个倍率缩短，招式本身还是原来那么快）
func cd_mul() -> float:
	if not ult_active:
		return 1.0
	return 1.0 / maxf(ult_speed_mul, 1.0)


# 放决战技：扣一大管血 + 进嗜血 + 血雾；先把戟收回手里
func _begin_ult() -> void:
	ult_off = 0.0
	ult_active = true
	ult_t = maxf(ult_time, 0.05)
	ult_len = maxf(ult_time, 0.05)
	ult_boost_off = false
	# 用户 2026-11-25：「开启大招时立刻收回三叉戟」
	#   ⚠ 必须在改 mode 之前收：_recall 只在 THROW/STUCK 时才该走回来
	if mode == Mode.THROW or mode == Mode.STUCK:
		_recall()
	# 用户 2026-11-25：「如果开启大招时血量少于开启大招所消耗血条，
	#   则不会扣血也能进入大招状态，只是会失去增伤效果，其他效果依然正常」
	if ult_cost > 0.0 and hp < ult_cost:
		ult_boost_off = true
	elif ult_cost > 0.0:
		hp = maxf(hp - ult_cost, 1.0)
	blood_mist(1.6)
	note_skill_cast()


# 嗜血结束：先清掉加成和回血，紧接着补一记投掷（用户：「结束一瞬间……投掷」）
func _end_ult() -> void:
	ult_active = false
	ult_t = 0.0
	ult_off = 0.0
	ult_boost_off = false
	# 还在旋/收回的路上就先记一笔，等回到待机那一帧立刻扔（_tick_ult 里消化）
	ult_pending_throw = true
	_try_ult_throw()


# 结束之后的那一记投掷：只在【已经回到待机】时才真扔，
# 不然会把旋/收回硬切掉（用户要的是「结束一瞬间投掷」，不是「结束一瞬间打断自己」）
func _try_ult_throw() -> void:
	if not ult_pending_throw or mode != Mode.IDLE:
		return
	ult_pending_throw = false
	var t = _nearest()
	if t == null:
		return
	if pos.distance_to(t.pos) <= thrust_range:
		cd_throw = 0.0
		_begin_throw(t)


# 血雾：从球身炸开一圈深红（决战技起手 / 大招里的旋用）
func blood_mist(sc: float = 1.0) -> void:
	blood_seed += 1.7
	blood_puffs.append({"t": 0.0, "max": 0.55, "r": radius, "sc": sc, "sd": blood_seed})
	while blood_puffs.size() > 3:
		blood_puffs.pop_front()
	if world != null and world.has_method("shake"):
		world.shake(2.6, 0.10)



func _tick_blood(dt: float) -> void:
	if blood_puffs.is_empty():
		return
	var keep: Array = []
	for p in blood_puffs:
		p["t"] = float(p["t"]) + dt
		if float(p["t"]) < float(p["max"]):
			keep.append(p)
	blood_puffs = keep


# 一片 12 边形不规则柔雾：绕 c 画一圈半径带噪声的多边形
#   ⚠ 只给「爆开那一圈」用（一帧一次、不叠同心层）；
#     大招那种一直挂着的雾走 _wisp_at（沿轴拉长），因为同心圆叠起来
#     就是用户说的「一圈圈难看的像素圆圈」
# 一片柔边雾丝：沿 axis 拉长的椭圆，用「由大到小、由淡到浓」三层叠出柔边
#   ⚠ 必须是【同一中心、同一形状、等比缩小】的软渐变，不能是一圈套一圈的硬环
#     （用户吐槽的「一圈圈难看的像素圆圈」就是后者）。
#     层数不多、每层都很淡，叠出来只看得见「雾」，看不见边。
func _wisp_at(ci, c: Vector2, axis: Vector2, ra: float, rc: float,
		spin: float, a: float, lobes: float, ph: float,
		col: Color = Color(0.58, 0.05, 0.09)) -> void:
	if a <= 0.004 or ra <= 0.5:
		return
	var d: Vector2 = axis.normalized()
	if d.length_squared() < 0.0001:
		d = Vector2.UP
	var nrm := Vector2(-d.y, d.x)
	var n := 40
	# 外→内：0.34 / 0.30 / 0.24 的透明度，半径 1.0 / 0.72 / 0.46
	var scales: Array = [1.0, 0.72, 0.46]
	var alphas: Array = [0.34, 0.30, 0.24]
	for li in 3:
		var sc: float = float(scales[li])
		var al: float = a * float(alphas[li])
		if al <= 0.004:
			continue
		var pts := PackedVector2Array()
		for i in n:
			var ang: float = TAU * float(i) / float(n) + spin * (1.0 + 0.10 * float(li))
			var w: float = 1.0 + 0.16 * sin(ang * lobes + ph * 1.7) \
				+ 0.09 * sin(ang * lobes * 2.0 - ph * 2.4)
			var u: float = cos(ang) * ra * sc * w        # 沿轴
			var v: float = sin(ang) * rc * sc * w        # 横轴
			pts.append(c + d * u + nrm * v)
		ci.draw_colored_polygon(pts, Color(col.r, col.g, col.b, al))


# 一片不规则柔雾：绕 c 画一圈半径带噪声的多边形（叠几片就有「一团」的厚度，
# 比一堆同色圆点干净得多 —— 用户要的是雾，不是小球）
func _blob_at(ci, c: Vector2, rr: float, spin: float, a: float,
		lobes: float, ph: float) -> void:
	if a <= 0.004 or rr <= 0.5:
		return
	var n := 34
	var pts := PackedVector2Array()
	for i in n:
		var ang: float = TAU * float(i) / float(n) + spin
		var w: float = 1.0 + 0.13 * sin(ang * lobes + ph * 1.7) \
			+ 0.07 * sin(ang * lobes * 2.0 - ph * 2.6)
		pts.append(c + Vector2(cos(ang), sin(ang)) * rr * w)
	ci.draw_colored_polygon(pts, Color(0.58, 0.05, 0.09, a))


# 一圈往外扩的血雾 + 一圈崩出去的血丝（纯几何，不占图集）
func _draw_blood_mist(ci) -> void:
	for p in blood_puffs:
		var t: float = float(p["t"])
		var mx: float = maxf(float(p["max"]), 0.01)
		var prog: float = clampf(t / mx, 0.0, 1.0)
		var r0: float = float(p["r"])
		var k: float = float(p["sc"])
		var sd: float = float(p.get("sd", 0.0))
		var fade: float = 1.0 - prog
		# ① 一团不规则柔雾（只画一片，别叠同心层 —— 叠出来就是一环一环的难看圈）
		var pr: float = clampf(prog * 1.4, 0.0, 1.0)
		if pr > 0.0:
			_blob_at(ci, pos, r0 * (0.75 + 1.25 * pr) * k,
				sd * 0.6 + prog * 0.6, 0.19 * (1.0 - pr) * k, 3.0, sd * 5.0)
		# ② 血丝：往外崩的细线，分三节递减宽度（不是圆点）
		for i in 14:
			var h1: float = _hash1(i * 31 + int(sd * 100.0))
			var h2: float = _hash1(i * 17 + int(sd * 77.0))
			var a: float = TAU * float(i) / 14.0 + 0.5 * (h1 - 0.5)
			var spd: float = 0.6 + 1.4 * h2
			var d0: float = r0 * (0.90 + spd * prog * 1.5) * k
			var ln: float = r0 * (0.26 + 0.34 * spd) * k * fade
			var dir: Vector2 = Vector2(cos(a), sin(a))
			var p0: Vector2 = pos + dir * d0
			var al: float = 0.42 * fade
			if al <= 0.01 or ln <= 0.5:
				continue
			for j in 3:
				var f0: float = 1.0 - float(j) / 3.0
				ci.draw_line(p0 + dir * ln * float(j), p0 + dir * ln * (float(j) + 1.0),
					Color(0.72, 0.08, 0.12, al * f0), maxf(0.7, 3.2 * f0 * k))


# ── 嗜血血雾：贴在【戟身上】冒的那几层（用户 2026-11-25：
#    「大招期间，三叉戟身上也附带血雾特效，残影血红渐变样式」）
#    ⚠ 这里【不许】再画任何以球心为圆心的东西：
#      用户前后两次吐槽「旋转时多出一圈圈难看的像素圆圈」「海皇字左边的三层同心圆」
#      都是上一版把血雾画在球外面、还叠了几层同心多边形造成的 —— 已全部删掉。
#      雾只允许长在戟的主轴上，而且是【沿轴拉长】的椭圆雾丝，不是圆。
func _draw_trident_mist(ci, anchor: Vector2, dir: Vector2, front: bool = false) -> void:
	if not ult_active:
		return
	var k: float = minf(clampf((ult_len - ult_t) / 0.30, 0.0, 1.0),
		clampf(ult_t / 0.45, 0.0, 1.0))
	if k <= 0.01:
		return
	var d: Vector2 = dir.normalized()
	if d.length_squared() < 0.0001:
		d = Vector2.UP
	var nrm := Vector2(-d.y, d.x)
	var tip: float = _tip_now()
	var sz: float = _size_cur()
	# ① 沿戟身分布的雾丝：从柄尾一路铺到叉尖
	#    back 那一遍：大而暗的酒红雾（读成「一团血雾裹着戟」）
	#    front 那一遍：小而亮的猩红余烬（压在戟身上，读成「刃在冒血」）
	var cnt: int = 9 if front else 8
	for i in cnt:
		var h1: float = _hash1(i * 37 + 5)
		var h2: float = _hash1(i * 61 + 17)
		# 铺满整根：从柄尾（-grip 那截）一直越过叉尖一点点
		var lo: float = -_span() * _grip() * 0.85
		var hi: float = tip * 1.10
		var along: float = lerpf(lo, hi, (float(i) + 0.5) / float(cnt))
		var side: float = (h1 - 0.5) * _span() * (0.09 if front else 0.13)
		var wob: float = (0.03 if front else 0.05) * sin(ult_swirl * 2.2 + h2 * 6.28)
		var c: Vector2 = anchor + d * (along + wob * tip) + nrm * side
		var ra: float
		var rc: float
		var col: Color
		if front:
			ra = (13.0 + 15.0 * h2) * sz
			rc = ra * (0.42 + 0.22 * h1)
			col = Color(0.86, 0.16, 0.14, (0.20 + 0.10 * h1) * k)
		else:
			ra = (34.0 + 26.0 * h2) * sz * (0.72 + 0.50 * float(i) / float(maxi(cnt - 1, 1)))
			rc = ra * (0.34 + 0.16 * h1)
			col = Color(0.62, 0.05, 0.10, (0.30 + 0.10 * h2) * k)
		# 呼吸：每片各自一个相位，不要整片一起亮一起灭
		var pulse: float = 0.72 + 0.28 * sin(ult_swirl * 3.1 + h1 * 6.28 + float(i) * 0.9)
		_wisp_at(ci, c, d, ra, rc, ult_swirl * (0.9 if front else 0.55) + h1 * 6.0,
			col.a * pulse, 3.0 + h2 * 2.0, h2 * 9.0, col)
	# ② 沿戟往后飘的血丝：被戟带着走的那条方向（-d），越往后越细越淡
	if front:
		return          # 血丝只画 back 那一遍，省得糊在刃上看不清
	for i in 9:
		var h1: float = _hash1(i * 23 + 41)
		var h2: float = _hash1(i * 47 + 71)
		var t0: float = float(i) / 9.0
		var p: Vector2 = anchor + d * (tip * (0.05 + 0.85 * t0)) \
			+ nrm * ((h1 - 0.5) * _span() * 0.11)
		var back: float = tip * (0.16 + 0.20 * h2) * (0.5 + 0.7 * t0)
		var al: float = 0.34 * k * (0.55 + 0.45 * sin(ult_swirl * 2.6 + h1 * 6.28))
		if al <= 0.01:
			continue
		for j in 4:
			var f0: float = 1.0 - float(j) / 4.0
			ci.draw_line(p - d * back * float(j) * 0.8,
				p - d * back * (float(j) + 1.0) * 0.8,
				Color(0.74, 0.07, 0.11, al * f0), maxf(0.7, 2.6 * f0))


# 嗜血时的残影颜色：冷白 → 血红渐变（越靠外越深，越靠内越亮）
func _ghost_tint(base_a: float, f: float) -> Color:
	if not ult_active:
		return Color(1.0, 1.0, 1.0, base_a)
	var mix: float = clampf(f, 0.0, 1.0)
	return Color(
		lerpf(0.52, 0.96, mix),
		lerpf(0.03, 0.16, mix),
		lerpf(0.06, 0.16, mix),
		base_a)


# 开始飞回来
#   2026-11-25 用户：「三叉戟回来时，以自旋的样子回到海皇手中，在旋转路上
#   碰到敌人造成一次伤害，从钉在墙上到戟回来到手里整个过程流畅」
#   2026-11-26 用户改口径：「它旋转速度应该和近战一样，然后常态下它回来时
#   你应该给我的参数是【回来时旋转圆心的移动速度】，而不是转几圈，他是一直在转的」
#   所以：
#     ① 【转速】直接复用近战那一套：TAU * spin_turns / spin_time
#     ② 【参数】是圆心的移动速度 back_speed（像素/秒），时长 = 距离 / 速度
#     ③ 转几圈 = 转速 × 时长，是算出来的，不再单独设
#     ④ 到家那一刻把待机角对齐到当前朝向，不跳
func _recall() -> void:
	_let_go()
	spear_from = spear_pos
	spear_back_t = 0.0
	# 圆心按 back_speed 匀速往回收（用户要的就是「移动速度」这个量）
	var dist: float = spear_from.distance_to(pos)
	spear_back_dur = clampf(dist / maxf(back_speed, 1.0), 0.08, 4.0)
	#   角度基准：Vector2.UP.rotated(r) 在 atan2 基准下是 r - PI/2，
	#   所以从 atan2 转过来要 +PI/2，否则整段偏 90°（踩过）
	back_from_ang = atan2(spear_dir.y, spear_dir.x) + PI * 0.5
	back_hits.clear()
	mode = Mode.BACK
	mode_t = 0.0


# 近战旋转的角速度（弧度/秒）—— 回程自旋直接用它，用户要「和近战一样」
func _spin_rate() -> float:
	return TAU * maxf(spin_turns, 1.0) / maxf(spin_time, 0.05)


func _tick_stuck(dt: float) -> void:
	stuck_t -= dt

	# 钉住期间的拉锯。全部【按次】结算，不再每帧扣 —— 每帧扣会刷出一片红字
	var tgt = thrust_hit
	var alive_tgt: bool = tgt != null and is_instance_valid(tgt) and not tgt.is_gone()
	if alive_tgt:
		# ① 抽血：一秒分 pin_drain_times 次，每次 pin_drain_dmg 滴
		var ticks: float = maxf(pin_drain_times, 0.0)
		if ticks > 0.0 and pin_drain_dmg > 0.0 and world != null:
			pin_drain_acc += dt
			var step: float = 1.0 / ticks
			while pin_drain_acc >= step:
				pin_drain_acc -= step
				if world.damage(tgt, pin_drain_dmg, self):
					# ② 这就是海皇的回血来源：抽多少，按 pin_leech 回多少
					#    （回血会冒绿字，见 _suck_blood）
					_suck_blood(pin_drain_dmg)
				if tgt.is_gone():
					break

		# ⚠ 这里【曾经】有一段「每秒自动掉 pin_break 血」的挣脱磨损，
		#   2026-11-25 用户点名删掉：「三叉戟自己不会掉磨损，这个是你自作主张了，
		#   把这个每秒自动掉血条删了」「为什么哪怕球没有碰撞伤害三叉戟也会扣血」。
		#   现在戟血只由 pin_take_hit() 扣 —— 也就是【真有人打到它身上】才掉。
		pin_break_fx = maxf(pin_break_fx - dt, 0.0)
		# 血条显示值平滑追真实值：伤害是一秒一次的，但条子逐帧往回缩，
		# 否则一次掉 50% 看着像血条在抽搐（用户 2026-11-25 说的「异常血条跳动」）
		pin_hp_shown = lerpf(pin_hp_shown, pin_hp_cur, minf(1.0, dt * 9.0))

		# ④ 假目标跟着戟走：它就在被钉的人身前那一段戟身上，
		#    这样对方挥拳 / 放招都朝着戟打（优先索敌）
		if pin_victim_proxy != null and is_instance_valid(pin_victim_proxy):
			pin_victim_proxy.sync(
				tgt.pos + spear_dir * maxf(tgt.radius * 0.55, 24.0),
				team, pin_hp_cur, pin_hp_max)

			# ⑤ 贴住节拍：0.18 秒喂一次 on_contact(戟)。
			#    用户 2026-11-25：「音速球如果进入高速状态自身免伤就不配有了吗，
			#    碰撞伤害变成 3 不要了吗」——音速的 3 点是在 on_contact 里按
			#    「正在冲刺」结算的，而戟不在 world.balls 里、永远不会被 _collide
			#    碰到，不喂这一下它就一辈子打不到戟（同理还有焰苇的爆炸、
			#    钢卷这类靠接触说话的球）。
			#    ⚠ 本体碰撞伤害已被 ball_base.on_contact 挡掉（那个走 1 秒 1 次），
			#      这里喂进去的只会触发各球自己写的「撞上就发生什么」
			pin_touch_acc += dt
			while pin_touch_acc >= PIN_TOUCH_TICK:
				pin_touch_acc -= PIN_TOUCH_TICK
				if pin_victim_proxy == null or not is_instance_valid(pin_victim_proxy):
					break
				if not tgt.alive or tgt.is_gone():
					break
				tgt.on_contact(pin_victim_proxy)

			# ⑥ 本体碰撞伤害：一秒一次，走 pin_take_hit（掉的是戟血，不是海皇本体）
			#    ⚠ 用户 2026-11-25：「被插中时，敌人如果有碰撞伤害，
			#      则一秒对三叉戟造成一次碰撞伤害」
			pin_mash_acc += dt
			if pin_mash_acc >= PIN_MASH_TICK:
				pin_mash_acc -= PIN_MASH_TICK
				var mash: float = maxf(tgt.contact_damage, 0.0)
				if mash > 0.0 and not tgt.is_gone():
					pin_take_hit(mash, tgt)
	elif thrust_hit != null:
		# 目标没了（被别人打死 / 已经不算场上）→ 戟不用干等着，直接收
		_recall()
		return

	if stuck_t <= 0.0:
		_recall()


func _tick_back(dt: float) -> void:
	spear_back_t += dt
	var k: float = clampf(spear_back_t / maxf(spear_back_dur, 0.02), 0.0, 1.0)
	# 位置：圆心以 back_speed 匀速往回收（用户要的就是「移动速度」这个量），
	#   所以这里【线性】插值，不走 ease —— ease 会让速度忽快忽慢，那就不是恒定的移动速度了
	var prev_pos: Vector2 = spear_pos
	spear_pos = spear_from.lerp(pos, k)
	# 朝向：角速度和近战旋转完全一样（TAU * spin_turns / spin_time），
	#   一直在转，转几圈是「转速 × 这段路花的时间」算出来的，不另外设
	back_ang = back_from_ang + _spin_rate() * spear_back_t
	spear_dir = Vector2.UP.rotated(back_ang)
	fly_trails.append({"p": spear_pos, "d": spear_dir, "t": TRAIL_LIFE})

	# 回程切人：整根戟在转，扫过的就是「叉尖半径 + 对方半径」那个圆；
	#   用这一帧「从哪个位置扫到哪个位置」的胶囊判定，飞得快也不会穿过去
	if world != null and back_damage > 0.0:
		var tip_r: float = _tip_now()
		for b in world.balls:
			if b == self or b.is_gone() or is_ally(b):
				continue
			if back_hits.has(b.get_instance_id()):
				continue                       # 整段回程每人只吃一下
			if _seg_hits_circle(prev_pos, spear_pos, b.pos, tip_r + b.radius):
				back_hits[b.get_instance_id()] = true
				if world.damage(b, back_damage * _ult_mult(), self):
					note_skill_hit()
					# 2026-11-25 用户：「转圈回来路上造成的伤害能在大招期间回血」
					if ult_active and ult_spin_heal > 0.0:
						_ult_heal(ult_spin_heal)
				var n: Vector2 = b.pos - spear_pos
				if n.length() < 0.01:
					n = Vector2.RIGHT
				n = n.normalized()
				_fx_hit(b.pos - n * (b.radius * 0.86), b.pos, n, 0.85)

	if k >= 1.0:
		# 到家那一刻：把待机角直接对齐到「手上这一帧的朝向」，手上不会拧一下；
		#   之后待机只是在这个角上继续慢慢晃
		rest_lean = wrapf(back_ang, -PI, PI)
		_let_go()
		_thrust_home()
		back_hits.clear()
		mode = Mode.IDLE
		mode_t = 0.0
		cd_throw = thrust_cd * cd_mul()


# 把人按在「沿命中方向最近的墙」上；返回【戟尖】该停的位置。
#   2026-11-24 用户：扔出去插到球时要【穿过球】，戟尖要【刺在场地边缘】。
#   所以人贴在墙上（外缘顶住内壁），戟尖越过人、探进墙里 pin_pierce。
#   2026-11-25 用户澄清：禁锢就是「只会限制移动」——
#     不封技、不打断、不拖 CD，被钉的人技能照放。钉住期间只有两件事：
#     ① 他每秒砸戟一下，砸空 pin_hp 就提前自由 ② 戟抽他的血，抽到的回给自己
func _pin_to_wall(target, dir: Vector2) -> Vector2:
	if dir.length() < 0.001:
		return target.pos
	var d := dir.normalized()
	if pin_time <= 0.0:
		# 不定身就不穿过去：人会走开，戟插在半空很奇怪
		return target.pos - d * (target.radius * 0.92)

	var wall: Vector2 = _wall_point(target.pos, d, 0.0)      # 场地内壁
	target.pos = wall - d * target.radius                   # 人贴上去，外缘正好碰壁
	target.vel = Vector2.ZERO
	target.apply_stun(pin_time, -d)                         # 定住时朝向给反方向，解开后往回弹
	pin_hp_cur = pin_hp                                     # 戟的独立血量，从满开始
	pin_hp_max = maxf(pin_hp, 1.0)
	pin_hp_shown = pin_hp_cur
	pin_break_fx = 0.0
	pin_drain_acc = 0.0
	pin_touch_acc = 0.0
	pin_mash_acc = 0.0
	# ── 优先索敌：给被钉的这位挂一个「戟」的假目标，让它把第一目标换成这把戟。
	#   用户 2026-11-25：「三叉戟有血条，且对于被插中的人是优先索敌，
	#   比如法战球就应该不停的砍三叉戟」——这里就是那条的唯一入口。
	pin_victim_proxy = PinProxy.new()
	pin_victim_proxy.holder = self
	pin_victim_proxy.sync(wall + d * (target.radius * 0.55), team, pin_hp_cur, pin_hp_max)
	target.pin_attach(self, pin_victim_proxy)
	if world != null and world.has_method("shake"):
		world.shake(9.0, 0.18)
	return wall + d * maxf(pin_pierce, 0.0)


# 从 from 沿 dir 走到场地内壁（留出 rad 的余量）的位置
func _wall_point(from: Vector2, dir: Vector2, rad: float) -> Vector2:
	if world == null:
		return from
	var a: Rect2 = world.ARENA
	var lo: Vector2 = a.position + Vector2(rad, rad)
	var hi: Vector2 = a.end - Vector2(rad, rad)
	var t := INF
	if dir.x > 0.0001:
		t = minf(t, (hi.x - from.x) / dir.x)
	elif dir.x < -0.0001:
		t = minf(t, (lo.x - from.x) / dir.x)
	if dir.y > 0.0001:
		t = minf(t, (hi.y - from.y) / dir.y)
	elif dir.y < -0.0001:
		t = minf(t, (lo.y - from.y) / dir.y)
	if t == INF or t <= 0.0:
		return from
	return from + dir * t


# 线段（a..b）与圆（c, r）有没有交
func _seg_hits_circle(a: Vector2, b: Vector2, c: Vector2, r: float) -> bool:
	var ab: Vector2 = b - a
	var len2: float = ab.length_squared()
	if len2 < 0.0001:
		return a.distance_to(c) <= r
	var t: float = clampf((c - a).dot(ab) / len2, 0.0, 1.0)
	return (a + ab * t).distance_to(c) <= r


# 索敌：挑「最值得扔」的那个人
#   ⚠ 2026-11-25 用户：「投掷索敌优化一下」
#   原来只按「现在谁离我最近」挑人 —— 可戟飞过去是要时间的（2100 px/s），
#   人在跑的时候，最近的那个往往正是打空中最远的那个，一掷就空。
#   现在按【预判落点】算距离：用飞行时间 × 对方当前速度推出它那时在哪，再挑预判落点最近的。
func _aim_point(b) -> Vector2:
	if b == null or not is_instance_valid(b):
		return pos
	var v: Vector2 = Vector2.ZERO
	var vv = b.get("vel")
	if vv is Vector2:
		v = vv
	var sp: float = maxf(throw_speed, 1.0)
	var t: float = pos.distance_to(b.pos) / sp
	var p: Vector2 = b.pos + v * t
	# 迭代一次：落点变了，飞行时间也跟着变
	t = pos.distance_to(p) / sp
	p = b.pos + v * t
	if world != null:
		var a: Rect2 = world.ARENA
		p.x = clampf(p.x, a.position.x, a.end.x)
		p.y = clampf(p.y, a.position.y, a.end.y)
	return p


func _nearest():
	if world == null:
		return null
	var best = null
	var bd := INF
	for b in world.balls:
		if b == self or b.is_gone() or is_ally(b):
			continue
		var d: float = pos.distance_squared_to(_aim_point(b))
		if d < bd:
			bd = d
			best = b
	return best


func _tick_fx(dt: float) -> void:
	var keep2: Array = []
	for t in fly_trails:
		t["t"] = float(t["t"]) - dt
		if float(t["t"]) > 0.0:
			keep2.append(t)
	# 拖尾只留最近几段，别越攒越多
	while keep2.size() > 9:
		keep2.pop_front()
	fly_trails = keep2
	# 水珠：沿切线滑，带阻力减速，0.36 秒散掉
	var keep3: Array = []
	for d in fx_drops:
		d["t"] = float(d["t"]) + dt
		if float(d["t"]) < 0.36:
			d["p"] = (d["p"] as Vector2) + (d["v"] as Vector2) * dt
			d["v"] = (d["v"] as Vector2) * (1.0 - 2.6 * dt)
			keep3.append(d)
	fx_drops = keep3
	# 命中：0.55 秒后彻底删掉
	var keep4: Array = []
	for h in fx_hits:
		h["t"] = float(h["t"]) + dt
		if float(h["t"]) < 0.55:
			keep4.append(h)
	fx_hits = keep4
	_tick_blood(dt)


# ═══════════════════════════════════════════════════════════════
#  几何
# ═══════════════════════════════════════════════════════════════

func _sc() -> float:
	return maxf(tri_scale, 0.2)


# 整根多长（含针尖）
func _span() -> float:
	return maxf(tri_span, radius * 1.6) * _sc()


# 球心在整根上的位置
func _grip() -> float:
	return clampf(tri_grip, 0.08, 0.92)


# 叉尖到球心多远（往前伸出去那半截）—— 打击判定、水膜半径全用它
func _tip_len() -> float:
	return _span() * (1.0 - _grip())


# 当前状态下这把戟的倍率：旋转（含自旋收回）用 size_spin，其它用 size_idle
func _size_cur() -> float:
	if mode == Mode.SPIN or mode == Mode.BACK:
		return maxf(size_spin, 0.05)
	return maxf(size_idle, 0.05)


# 叉尖现在离球心（或握把）多远 —— 判定和绘制都用这一个数，所以「看着多长就打多远」
func _tip_now() -> float:
	return _tip_len() * _size_cur()


# 柄尾到球心多远。这把戟是【整根穿过球】的，球后面还拖着一截杆
func _tail_len() -> float:
	return _span() * _grip()


# 杆的锚点：握着时就是球心；脱手后跟着戟走
func _anchor() -> Vector2:
	if mode == Mode.THROW or mode == Mode.STUCK or mode == Mode.BACK:
		return spear_pos
	return pos


# 现在戟朝哪
func _aim() -> Vector2:
	return spear_dir


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

# 球底下：水（画在球下面，球永远露出来）+ 手里那把戟
func draw_under(ci, _font) -> void:
	if not alive:
		return

	# ① 命中留下的一圈水环 + 水渍
	_draw_fx_rings(ci)

	# ② 旋转带起的水：沿弧连续的水膜 + 切线甩出的水珠
	if mode == Mode.SPIN:
		_draw_water_spin(ci)

	# ③ 命中射流（从接触点沿插入方向挤出去的水）
	_draw_fx_jets(ci)

	# ⚠ 戟不在这层了（2026-11-24 用户要「三叉戟在球的图层上面」）：
	#   水必须压在球下面，戟必须压在球上面，所以两边各画一半，见 draw_extra


# 接触爆点 + 白芯：必须压在戟和球之上（叉尖就顶在接触点上，画在下面会被完全盖住）
func draw_overlay(ci, _font) -> void:
	if not alive:
		return
	_draw_fx_burst(ci)
	# 血雾压在球身之上：烧血出招时「从球身蹦出来」的那一圈
	_draw_blood_mist(ci)
	_draw_suppress(ci)


# 钉住演出 2026-11-24 改版：不再是「压制」（那一版封技+打断，用户要求取消），
#   现在画的是「束缚环 + 戟的血条」——被钉的人一边挣扎一边砸戟，戟血没了就自由。
#   所以环只是「被钉住」的读法，真正推动这段的是头顶那根戟血条
func _draw_suppress(ci) -> void:
	var tgt = thrust_hit
	if tgt == null or not is_instance_valid(tgt) or tgt.is_gone():
		return
	ci.draw_set_transform_matrix(_base_xf())
	var r: float = tgt.radius
	var t: float = clampf(1.0 - stuck_t / maxf(pin_time, 0.05), 0.0, 1.0)
	var pulse: float = 0.55 + 0.45 * sin(t * TAU * 3.0)
	var ang0: float = t * 2.2
	# 两圈反向转的破口环（被叉尖按住的地方）
	for i in range(2):
		var rr: float = r * (1.28 + 0.10 * float(i)) * (1.0 - 0.06 * pulse)
		var spin: float = ang0 * (1.0 if i == 0 else -1.4)
		for k in range(3):
			var a0: float = spin + float(k) / 3.0 * TAU
			ci.draw_arc(tgt.pos, rr, a0, a0 + 1.15, 18,
				Color(GOLD_HI, 0.34 + 0.18 * pulse), maxf(1.6, r * 0.055))
	# 四道往里收的短刺（像按住它的四根手指）
	for k in range(4):
		var a: float = float(k) / 4.0 * TAU + ang0 * 0.8
		var dir: Vector2 = Vector2.RIGHT.rotated(a)
		var p0: Vector2 = tgt.pos + dir * (r * 1.42 * (1.0 - 0.10 * pulse))
		var p1: Vector2 = tgt.pos + dir * (r * 0.98)
		ci.draw_line(p0, p1, Color(GOLD, 0.42), maxf(2.0, r * 0.075))
	_draw_pin_bar(ci, tgt)


# 戟的血条：钉在谁身上就画在谁头顶。被砸掉多少一眼看得见，
#   满金 → 空红，砸空的那一刻人就自由了
func _draw_pin_bar(ci, tgt) -> void:
	if pin_hp_max <= 0.0:
		return
	var w: float = maxf(tgt.radius * 2.6, 112.0)
	var h: float = maxf(8.0, tgt.radius * 0.18)
	var k: float = clampf(pin_hp_shown / pin_hp_max, 0.0, 1.0)
	var base: Vector2 = tgt.pos + Vector2(-w * 0.5, -tgt.radius - h * 3.4)
	# 底槽：先铺一条暗红（= 已经被砸掉的那截），再把剩下的盖成金色。
	# 这样「越来越短」一眼就看得出来，而不是「一条白线慢慢消失」
	ci.draw_rect(Rect2(base + Vector2(-3.0, -3.0), Vector2(w + 6.0, h + 6.0)),
		Color(0.0, 0.0, 0.0, 0.62))
	ci.draw_rect(Rect2(base, Vector2(w, h)), Color(0.40, 0.12, 0.10, 0.90))
	if k > 0.0:
		# 满金 → 空红。别用 lerp 到 GOLD_HI（那是接近白的），
		# 高血量时必须还是清清楚楚的金色，否则整条看着像「没上色」
		var col: Color = Color("#e0503a").lerp(Color(GOLD), clampf(k * 1.15, 0.0, 1.0))
		ci.draw_rect(Rect2(base, Vector2(w * k, h)), col)
		# 条子上沿一道高光，让它是「一根金属条」不是一块色块
		ci.draw_line(base + Vector2(1.0, 1.0), base + Vector2(w * k - 1.0, 1.0),
			Color(1.0, 1.0, 1.0, 0.42), 1.5)
	ci.draw_rect(Rect2(base, Vector2(w, h)), Color(1.0, 1.0, 1.0, 0.30), false, 1.5)


# ═══════════════════════════════════════════════════════════════
#  水特效
# 素材：KanaWorks_AI（kanaworks-sakuga-vfx，免费商用，必须署名，见 CREDITS.md）
# 做法照《水流棍旋-美术规格》：水膜=同一片月牙沿弧叠很多次、每次极淡；
# 水珠沿【切线】甩出（不是径向）；命中=接触点定向射流，不是八方向开花
# ═══════════════════════════════════════════════════════════════

# 素材是按「球半径 44」做的，我们球半径 52，整体按比例放大
func _fx_k() -> float:
	return radius / 44.0


# 画一格图集：center 是世界坐标，px 是这一格显示多大（世界单位），rot 是旋转
func _fx_blit(ci, tex: Texture2D, frame: int, center: Vector2, px: float,
		alpha: float, rot: float) -> void:
	if alpha <= 0.004:
		return
	var f: int = frame
	var sx: float = float(f % FX_COLS) * float(FX_CELL)
	var sy: float = float(f / FX_COLS) * float(FX_CELL)
	var s: float = px / float(FX_CELL)
	var base := _base_xf()
	ci.draw_set_transform_matrix(base * Transform2D(rot, Vector2(s, s), 0.0, center))
	ci.draw_texture_rect_region(tex,
		Rect2(-FX_CELL * 0.5, -FX_CELL * 0.5, FX_CELL, FX_CELL),
		Rect2(sx, sy, FX_CELL, FX_CELL), Color(1, 1, 1, alpha))
	ci.draw_set_transform_matrix(base)


# 当前的世界变换（跟 main._world_xform 一致），画完必须还原
func _base_xf() -> Transform2D:
	# 球库 / 名单图标不在世界里画：main 已经用 draw_set_transform 把画布设成了
	# 「世界→图标格」那一层，而 _trd_blit 会 set_transform_matrix 直接覆盖，
	# 所以图标那条路要让 main 把这层变换先喂进 icon_xf，这里原样交出去
	if icon_xf != Transform2D.IDENTITY:
		return icon_xf
	if world == null:
		return Transform2D.IDENTITY
	return Transform2D(0.0, Vector2(world.world_zoom, world.world_zoom), 0.0, world.world_off)


# 旋转带起的水
#   物理：戟刃在薄水层里扫过，水被沿弧拖走；尾端的水被离心甩成细丝。
#   所以是「一片沿弧连续的膜 + 几条切向甩出的水珠」，不是七片各转各的月牙
func _draw_water_spin(ci) -> void:
	var kk: float = _fx_k()
	var k: float = clampf(mode_t / maxf(spin_time, 0.05), 0.0, 1.0)
	var ease: float = 1.0 - pow(1.0 - k, 3.0)
	var grow: float = 0.55 + 0.45 * ease
	# 水膜基准长度是【常态戟尖】—— 它的 1.167~1.422 系数刚好把尺寸推到
	# 旋转时戟尖（_tip_now）的位置，所以不能再乘 size_spin，否则会糊成一团
	var front: float = _tip_len()
	var axis: float = deg_to_rad(35.0)
	# 水膜是一格一格走的（跟参考包一样循环 0-11 帧），否则整片水看着像静止的贴纸
	var cyc: float = k * maxf(spin_turns, 1.0)
	var frame: int = int((cyc - floor(cyc)) * 12.0)
	if frame < 0:
		frame = 0

	# 水膜：同一片月牙沿弧叠 20 次，每片极淡 —— 叠加积分出来才是连续的一片水，
	# 单片高 alpha 会读成「七片各转各的月亮」（那是电风扇，不是水）
	var ns := 20
	var span := 3.3
	for j in range(ns, 0, -1):
		var aj: float = spin_angle - (float(j) / float(ns)) * span
		var dirj: Vector2 = Vector2.UP.rotated(aj)      # 朝外
		var tipj: Vector2 = pos + dirj * front
		var back: float = atan2(dirj.y, dirj.x)
		# 尺寸跟【前端长度】挂钩（参考包 238~278px / 前端 204px = 1.17~1.36 倍）
		var sz: float = front * (1.167 + 0.196 * ease) * (1.0 - float(j) * 0.006)
		var a: float = 0.085 * pow(1.0 - float(j) / float(ns + 2), 1.15) * grow
		if a < 0.006:
			continue
		# 月牙往【球心那侧】压 0.15 个身位：水是被刃拖着走的，贴刃不在刃外面
		_fx_blit(ci, TEX_SLASH, frame, tipj - dirj * (0.15 * sz), sz, a, back - axis)

	# 刃口：最前一片必须实，否则整片水糊成雾，看不出「有把戟在切」
	var dir_now: Vector2 = Vector2.UP.rotated(spin_angle)
	var tip_now: Vector2 = pos + dir_now * front
	var ang_now: float = atan2(dir_now.y, dir_now.x)
	var sz_now: float = front * (1.206 + 0.216 * ease)
	_fx_blit(ci, TEX_SLASH, frame, tip_now - dir_now * (0.15 * sz_now),
		sz_now, 0.60 * grow, ang_now - axis)
	# ⚠ 2026-11-25 用户第三次点名：「把三叉戟尖尖上那个无意义的圆圈删了」——
	#   这里原来有一个 draw_circle 的冷光点，正圆、很规则，和戟是两回事。已删。
	#   要亮就在刃上亮（见 _draw_trident 的第三层贴身血光），不要再落一个圆点上来。

	# 水珠：贴着台面沿切线滑走，没有重力
	for d in fx_drops:
		var t: float = float(d["t"])
		var kk2: float = clampf(t / 0.36, 0.0, 1.0)
		var p: Vector2 = d["p"]
		var rr: float = float(d["r"]) * (1.0 - kk2 * 0.5)
		var a2: float = 0.55 * pow(1.0 - kk2, 2.0)
		ci.draw_circle(p, rr * 1.9, Color(0.51, 0.86, 0.97, a2 * 0.35))
		ci.draw_circle(p, rr, Color(0.92, 0.99, 1.0, a2))
		var v: Vector2 = d["v"]
		if v.length() > 1.0:
			ci.draw_line(p, p - v.normalized() * (rr * 3.4),
				Color(0.74, 0.94, 1.0, a2 * 0.45), maxf(0.8, rr * 0.8))



# 冰蓝色的整戟残影（不只是尖头：戟身每一点都以同一角速度扫过同一段角）
#   硬指标三条：①采样够密（44 份 / 0.16 弧度，副本之间几乎完全重合）
#              ②每份淡到快看不见（单片 0.034）—— 叠两大份会变成一块「色板」
#              ③盖住整根（连柄一起），只拖尖头是错的
#   参数化（2026-11-25）：收回那一段也在自旋，所以锚点/角度/淡入时间都得能传进来
func _draw_trident_ghosts(ci, anc: Vector2, ang: float, fade_t: float) -> void:
	var ng := 52
	var gst := 0.26 / float(ng)
	var ta: float = clampf(fade_t / 0.10, 0.0, 1.0)     # 起手 0.1 秒淡入
	for j in range(ng, 0, -1):
		var a: float = 0.048 * pow(1.0 - float(j) / float(ng + 3), 1.15) * ta
		if a < 0.004:
			continue
		var dj: Vector2 = Vector2.UP.rotated(ang - float(j) * gst)
		# 外层（j 大）暗、内层（j 小）亮 → 残影本身就是一道血红渐变；
		# 不开大招时还是原来的冷白
		var f0: float = 1.0 - float(j) / float(ng)
		_trd_blit(ci, TEX_TRIDENT_GHOST, _trd_xf(anc, dj, _size_cur()),
			_ghost_tint(a, f0))
	ci.draw_set_transform_matrix(_base_xf())


# 命中射流：从接触点沿冲量方向挤出去的一道水 + 一点反向回溅
func _draw_fx_jets(ci) -> void:
	var kk: float = _fx_k()
	var axis: float = deg_to_rad(35.0)
	for h in fx_hits:
		var t: float = float(h["t"])
		if t >= 0.24:
			continue
		var prog: float = clampf(t / 0.24, 0.0, 1.0)
		var sc: float = float(h["sc"])
		var c: Vector2 = h["c"]
		var dir: Vector2 = h["d"]
		var base_a: float = atan2(dir.y, dir.x)
		var frame: int = 4 + int(prog * 7.0)
		# 主线射流：沿冲量方向串成一条，从接触点往外推
		for k in range(4):
			var a: float = base_a + (_hash1(k + 2) - 0.5) * 0.34
			var dist: float = (radius * 1.04 + (18.0 + 62.0 * prog) * (float(k) + 1.0) * 0.30) * sc * kk
			var sz: float = (150.0 + 90.0 * prog) * sc * kk * (1.0 - float(k) * 0.05)
			_fx_blit(ci, TEX_SLASH, frame, c + Vector2(cos(a), sin(a)) * dist,
				sz, 0.78 * sc * (1.0 - prog * 0.66) * (0.95 - 0.14 * float(k)),
				a + PI * 0.5 - axis)
		# 反向回溅：少量、短、弱。没有回溅，冲击会显得「无阻力」
		for k in range(2):
			var a2: float = base_a + PI + (_hash1(k + 31) - 0.5) * 0.85
			var d2: float = (18.0 + 56.0 * prog) * sc * kk
			_fx_blit(ci, TEX_SLASH, 6, c + Vector2(cos(a2), sin(a2)) * d2,
				92.0 * sc * kk, 0.23 * sc * (1.0 - prog), a2 + PI * 0.5 - axis)


# 命中水环 / 水渍 —— 2026-11-25 用户第三次点名删除：
#   「旋转的时候会多出来一圈圈难看的像素圆圈」「海皇字左边的三层同心圆」
#   根因：这里拿 TEX_IMPACT 图集里那几帧【正圆】的水环/水渍，放大到
#   400×sc 那么大去画，还是个环套环 —— 放大后像素感特别重，而且形状太规则。
#   现在命中反馈只靠水花（_draw_fx_jets / _draw_fx_burst 里的 TEX_SLASH），不再画任何圆。
func _draw_fx_rings(_ci) -> void:
	pass


# 接触爆点 + 白芯（压在所有东西之上）
func _draw_fx_burst(ci) -> void:
	var kk: float = _fx_k()
	var axis: float = deg_to_rad(35.0)
	for h in fx_hits:
		var t: float = float(h["t"])
		if t >= 0.26:
			continue
		var prog: float = clampf(t / 0.26, 0.0, 1.0)
		var sc: float = float(h["sc"])
		var c: Vector2 = h["c"]
		var dir: Vector2 = h["d"]
		var base_a: float = atan2(dir.y, dir.x)
		var frame: int = 4 + int(prog * 6.0)
		for k in range(6):
			var a: float = float(k) / 6.0 * TAU + base_a + 0.5
			var d: float = (22.0 + 78.0 * prog) * sc * kk
			var sz: float = (100.0 + 70.0 * prog) * sc * kk
			_fx_blit(ci, TEX_SLASH, frame, c + Vector2(cos(a), sin(a)) * d,
				sz, 0.45 * sc * (1.0 - prog * 0.85), a + PI * 0.5 - axis)
		# ⚠ 2026-11-25 用户第二次点名「海皇字左边那三层同心圆」——
		#   就是这里原来那三个 draw_circle 的白芯（70/44/24 三层正圆，太规则、太假）。
		#   已经整段删掉，命中反馈只留上面那 6 片被撞飞的水花。


# 记一次命中（接触点、球心、冲量方向、规模）
func _fx_hit(contact: Vector2, ball_at: Vector2, dir: Vector2, sc: float) -> void:
	fx_hits.append({"c": contact, "bp": ball_at, "d": dir.normalized(), "t": 0.0, "sc": sc})
	while fx_hits.size() > 6:
		fx_hits.pop_front()


# 确定性伪随机（同一帧重画结果一致，截图才可复现）
func _hash1(n: int) -> float:
	var x: float = sin(float(n) * 127.1) * 43758.5453
	return x - floor(x)

# 单把实心残影（飞行拖尾用）：还是那把戟的精灵，只是染成冷色、压低 alpha
func _ghost_fill(ci, anchor: Vector2, dir: Vector2, col: Color) -> void:
	if col.a <= 0.004:
		return
	_trd_blit(ci, TEX_TRIDENT_GHOST, _trd_xf(anchor, dir, 1.0), col)
	ci.draw_set_transform_matrix(_base_xf())


func draw_extra(ci, _font) -> void:
	if not alive:
		return
	# ① 球面的大徽记先画：它是球面上的贴花，戟是插在球上的，戟必须在徽记上面
	_draw_emblem(ci)

	# ② 飞出去 / 插住 / 飞回来的那几道残影
	if (mode == Mode.THROW or mode == Mode.BACK) and fly_trails.size() >= 2:
		var m: int = fly_trails.size()
		for i in range(0, m - 1):
			var f: float = float(i + 1) / float(m)
			_ghost_fill(ci, fly_trails[i]["p"], fly_trails[i]["d"],
				_ghost_tint(0.16 * f * f, f))

	# ③ 戟本体：整根压在球上面（球心在戟身上，所以看起来是「戟穿过球」，
	#    而不是「戟被球从中间咬掉一段」）
	var anc: Vector2 = pos if (mode == Mode.IDLE or mode == Mode.SPIN) else spear_pos
	if mode == Mode.SPIN:
		_draw_trident_ghosts(ci, pos, spin_angle, mode_t)
	elif mode == Mode.BACK:
		# 回程自旋：残影跟着戟一起飞（锚点在握把上，不是球心）
		_draw_trident_ghosts(ci, spear_pos, back_ang, spear_back_t)
	# 嗜血：血雾贴着戟身冒 —— 先在戟下面铺一层浓的，戟画完再压一层亮的
	_draw_trident_mist(ci, anc, spear_dir, false)
	_draw_trident(ci, anc, spear_dir, _glow_now())
	if ult_active:
		_draw_trident_mist(ci, anc, spear_dir, true)


# 球库/名单里的小图标：main 画完球体后单独问一句，把戟补上
#（战场上的戟走 draw_extra，压在球上面；图标走的是另一条路，所以单独给个口子）
# ⚠ 图标这条路的画布变换是 main 给的（存在 icon_xf），不能用世界变换，
#   否则戟会被画到球场坐标上去 —— 那一格里就只剩一个黄球（踩过）
func draw_icon(ci) -> void:
	if not alive:
		return
	# 图标格 124px、球占掉 96%。整根按「对角线上放得下」定：140×1.097≈154 < 175
	# 不能再小了 —— 小于 130 时叉尖出不了球缘，看起来就是个纯黄球
	var keep: float = tri_scale
	var keep_i: float = size_idle
	var keep_s: float = size_spin
	tri_scale = keep * (140.0 / maxf(tri_span, 1.0))
	# 图标格是固定尺寸的，两个状态倍率一律归 1，免得用户把 size 调大后图标爆格
	size_idle = 1.0
	size_spin = 1.0
	_draw_trident(ci, pos, Vector2.UP.rotated(0.785), 0.45)
	size_idle = keep_i
	size_spin = keep_s
	tri_scale = keep
	_draw_emblem(ci)
	icon_xf = Transform2D.IDENTITY


# 场角署名：main 会挨个问球一句「要不要在场地上挂行小字」
func credit_text() -> String:
	return "海皇 · 灵感来源 Kizu——Na"


# 现在叉头有多亮（转/飞的时候亮，待机只有一层薄光）
func _glow_now() -> float:
	match mode:
		Mode.SPIN:
			return 1.0
		Mode.THROW:
			return 1.0
		Mode.STUCK:
			return 0.55
		Mode.BACK:
			# 自旋回家那一段要跟「旋」一样亮，不然看不出它在转
			return 1.0
		_:
			return 0.10


# ═══════════════════════════════════════════════════════════════
#  整把戟（精灵贴图版）
#    anchor = 握把在世界里的位置，dir = 叉尖朝向
#    往前 _tip_len()（叉尖＝打击点）、往后 _tail_len()（柄），整根穿过球
# ═══════════════════════════════════════════════════════════════

# 把精灵的局部坐标摆到世界里。
#   三步：先把精灵转正（主轴对齐 +x）→ 沿轴 / 横向分别缩放 → 转到 dir 并平移。
#   ⚠ 横向单独缩放才有「修长」：只等比放大会把头顶放大成一团，压窄才显细
func _trd_xf(anchor: Vector2, dir: Vector2, extra: float) -> Transform2D:
	var d: Vector2 = dir.normalized()
	if d.length_squared() < 0.0001:
		d = Vector2.UP
	var s_along: float = _span() / TRD_AXIS
	var s_cross: float = s_along / pow(maxf(tri_slim, 0.40), 0.85)
	# 握把要落在：球心往前 front，再退掉「握把→中齿尖+针尖」那一截
	var off: float = _tip_len() - TRD_TIP * s_along
	var phi: float = atan2(d.y, d.x)
	return _base_xf() \
		* Transform2D(phi, Vector2.ONE, 0.0, anchor + d * off) \
		* Transform2D(0.0, Vector2(s_along, s_cross) * extra, 0.0, Vector2.ZERO) \
		* Transform2D(-TRD_THETA, Vector2.ONE, 0.0, Vector2.ZERO)


func _trd_blit(ci, tex: Texture2D, xf: Transform2D, col: Color) -> void:
	ci.draw_set_transform_matrix(xf)
	ci.draw_texture_rect_region(tex,
		Rect2(-TRD_PX, -TRD_PY, TRD_W, TRD_H),
		Rect2(0.0, 0.0, TRD_W, TRD_H), col)


# 三根齿的尖头【已经烧进贴图本身】（_工具/削尖戟头.gd），
# 所以这里不再叠任何自绘刃形 —— 之前那版在这里画的三角就是用户说的「只是贴在上面」。
# 以后想改尖的长短 / 锋利度，改工具里的 TEETH 表重跑一次，不要回到运行时叠加。


func _draw_trident(ci, anchor: Vector2, dir: Vector2, glow: float) -> void:
	if not alive:
		return
	# 当前状态下的戟大小（旋转跟常态不一样，两个都能在参数里调）
	var sz: float = _size_cur()
	# ① 影子：往右下偏一点压住台面（参考包是 shadowBlur 13 / 偏移 5,7）
	#    硬边精灵直接投影会像「多画了一把」，所以拆两层、外层大一圈先铺开
	_trd_blit(ci, TEX_TRIDENT, _trd_xf(anchor + Vector2(5.0, 7.0), dir, 1.045 * sz),
		Color(0.0, 0.0, 0.0, 0.13))
	_trd_blit(ci, TEX_TRIDENT, _trd_xf(anchor + Vector2(4.0, 6.0), dir, 1.0 * sz),
		Color(0.0, 0.0, 0.0, 0.28))
	# ② 光晕：用染色残影放大两三圈，越外越淡（只在挥舞/飞出时开）
	#    嗜血期间换成血红渐变（用户：「残影血红渐变样式」）
	if glow > 0.05:
		_trd_blit(ci, TEX_TRIDENT_GHOST, _trd_xf(anchor, dir, 1.20 * sz),
			_ghost_tint(0.055 * glow, 0.0))
		_trd_blit(ci, TEX_TRIDENT_GHOST, _trd_xf(anchor, dir, 1.10 * sz),
			_ghost_tint(0.085 * glow, 0.45))
		if ult_active:
			# 贴身的第三层：让戟刃本身「烧」着红，而不是只有一圈外晕
			_trd_blit(ci, TEX_TRIDENT_GHOST, _trd_xf(anchor, dir, 1.02 * sz),
				_ghost_tint(0.10 * glow, 1.0))
	# ③ 本体
	_trd_blit(ci, TEX_TRIDENT, _trd_xf(anchor, dir, sz), Color(1.0, 1.0, 1.0, 0.97))
	# _trd_blit 把画布换成了 xf，画完还原，免得影响同层后续绘制
	ci.draw_set_transform_matrix(_base_xf())


# 球面的大徽记：三根带倒钩的粗箭头 + 一根竖杆（视频里占了大半个球）
func _draw_emblem(ci) -> void:
	var r: float = radius
	var col := Color(GOLD_SHADOW, 0.38)
	ci.draw_line(pos + Vector2(0, -r * 0.66), pos + Vector2(0, r * 0.80),
		col, maxf(2.0, r * 0.095))
	_arrow(ci, pos + Vector2(0, r * 0.06), Vector2.UP, r * 0.80, r * 0.088, col)
	_arrow(ci, pos + Vector2(-r * 0.34, r * 0.20), Vector2.UP.rotated(-0.19),
		r * 0.64, r * 0.076, col)
	_arrow(ci, pos + Vector2(r * 0.34, r * 0.20), Vector2.UP.rotated(0.19),
		r * 0.64, r * 0.076, col)


func _arrow(ci, base: Vector2, dir: Vector2, ln: float, half: float, col: Color) -> void:
	var d: Vector2 = dir.normalized()
	var nrm := Vector2(-d.y, d.x)
	var cb: Vector2 = base + d * (ln * 0.52)      # 箭头根部
	var tip: Vector2 = base + d * ln
	ci.draw_line(base, cb, col, maxf(1.5, half * 0.40))
	ci.draw_colored_polygon(PackedVector2Array([tip, cb + nrm * half, cb - nrm * half]), col)
	# 两侧倒钩
	ci.draw_colored_polygon(PackedVector2Array([
		cb + nrm * half, cb + nrm * (half * 1.55) - d * (ln * 0.12),
		cb + nrm * (half * 0.45)]), col)
	ci.draw_colored_polygon(PackedVector2Array([
		cb - nrm * half, cb - nrm * (half * 1.55) - d * (ln * 0.12),
		cb - nrm * (half * 0.45)]), col)

# ═══════════════════════════════════════════════════════════════
#  信息
# ═══════════════════════════════════════════════════════════════

# 球下方那两条：旋、掷各算各的冷却（2026-11-24 用户：远程和近程应该是两条技能条）
#   —— 之前只报「最快能好的那一条」，两条 CD 独立却挤成一根，看着像共用一个冷却
func hud_skills() -> Array:
	if not alive:
		return []
	var out: Array = []

	# ① 旋（近程）
	if mode == Mode.SPIN:
		out.append({"name": "旋", "left": maxf(spin_time - mode_t, 0.0),
			"total": maxf(spin_time, 0.1)})
	else:
		out.append({"name": "旋", "left": maxf(cd_spin, 0.0),
			"total": maxf(spin_cd, 0.1)})

	# ② 掷（远程）
	match mode:
		Mode.THROW:
			out.append({"name": "掷", "left": maxf(thrust_out - mode_t, 0.0),
				"total": maxf(thrust_out, 0.1)})
		Mode.STUCK:
			out.append({"name": "钉", "left": maxf(stuck_t, 0.0),
				"total": maxf(_pin_hold() if _pin_hold() > 0.0 else thrust_out, 0.1)})
		Mode.BACK:
			out.append({"name": "收", "left": maxf(1.0 - spear_back_t / maxf(spear_back_dur, 0.02), 0.0),
				"total": 1.0})
		_:
			out.append({"name": "掷", "left": maxf(cd_throw, 0.0),
				"total": maxf(thrust_cd, 0.1)})

	# ③ 决战技：嗜血中显示还剩几秒；平时显示「脱手计时攒到哪了」
	if ult_active:
		out.append({"name": "嗜", "left": maxf(ult_t, 0.0), "total": maxf(ult_len, 0.1)})
	else:
		out.append({"name": "决", "left": maxf(ult_need - ult_off, 0.0),
			"total": maxf(ult_need, 0.1)})
	return out


func phase_text() -> String:
	if ult_active:
		return "嗜血 %.1fs" % maxf(ult_t, 0.0)
	match mode:
		Mode.SPIN:
			return "旋转中 %.2fs" % maxf(spin_time - mode_t, 0.0)
		Mode.THROW:
			return "掷出中"
		Mode.STUCK:
			return "插住 %.2fs" % maxf(stuck_t, 0.0)
		Mode.BACK:
			return "收回中"
		_:
			return "待机 冷却 旋%.1fs / 掷%.1fs" % [maxf(cd_spin, 0.0), maxf(cd_throw, 0.0)]


func codex_intro() -> String:
	return "身边竖着一把金色三叉戟的球。掷的技能好了就先把整把戟扔出去——叉尖扎中的那位会被一带顶到最近的墙上钉住，扎中的同时当场回一大口血；没到那么远就绕身连转三圈，叉齿扫过的都要掉血。时间一到，戟会一边自旋一边飞回手里，回程路上从谁身上切过就再补一刀。戟脱手的时间攒满会放决战技「嗜血」：一次扣掉一大管血，换来一段越打越虚的高伤高回复；这段时间掷照扔，只是改成「扎中回一口、死死钉在墙上一小会、再自旋抽回来」。"


func codex_points() -> Array:
	return [
		{"title": "掷", "text": "远近都能扔，只要在 %.0f 内且掷的冷却好了就【优先】脱手（哪怕人贴着也不改用旋）。扎中 %.0f 点，并把人按在最近的墙上钉 %.1f 秒；【扎中人当场回 %.1f 血】；掷空了就插在墙上 %.2f 秒，然后自己飞回来。" % [
			thrust_range, thrust_damage, pin_time, thrust_heal, thrust_out],
		 "color": GOLD_HI},
		{"title": "旋", "text": "掷还在冷却、敌人又进了 %.0f 内：绕身连转 %d 圈，每圈每人挨 %.0f 点。近身缠斗时最划算。" % [
			spin_range, int(spin_turns), spin_damage],
		 "color": GOLD},
		{"title": "戟的两个大小", "text": "常态 %.2f 倍、旋转 %.2f 倍 —— 旋转时那把戟本来就比拿在手上大一圈。旋转的【判定范围就是旋转时叉尖的真实半径】：看着多长，就扫多远，不会出现「挥了半天没打到人」。掷出去的戟按常态大小算，另外再加 %.0f 像素的宽容。" % [
			size_idle, size_spin, reach_extra],
		 "color": GOLD},
		{"title": "投掷索敌", "text": "挑人不是「谁现在最近就扔谁」，而是按【预判落点】挑：先用戟的飞行速度算出要飞多久，再看那个人照现在的速度会跑到哪，谁离预判点最近就扔谁。人跑得越快，这一条越管用。",
		 "color": GOLD_MID},
		{"title": "两条冷却", "text": "近程、远程【各算各的】：旋完只歇 %.1f 秒，掷完只歇 %.1f 秒，互不阻塞。球下面的技能条也是分开的两根。" % [
			spin_cd, thrust_cd],
		 "color": GOLD_MID},
		{"title": "钉住", "text": "叉尖扎中人之后【不会瞬移】：顺着戟飞的方向把人一路顶到墙边（按 throw_speed 走），顶到内壁才钉死 %.1f 秒。禁锢只锁【移动】——技能照放、CD 照走。被钉的人会【优先索敌】打这把戟：不管他是哪颗球，招式都往戟身上招呼。" % [
			pin_time],
		 "color": GOLD_HI},
		{"title": "收回 · 自旋", "text": "时间到了（或者戟被打断）不是平平地飘回来：它从插着那一刻的朝向【直接起转】，一路自旋着飞回海皇手里，转速和近身旋转【完全一样】。圆心往回走多快由「收回时旋转圆心往回收多快」定（%.0f 像素/秒）——转几圈不是单独设的，是「转速 × 这段路花的时间」算出来的。回程路上从谁身上切过去，那个人就吃一次 %.1f 点伤害（整段回程每人只算一次）。大招期间这一下也照样回血。" % [
			back_speed, back_damage],
		 "color": GOLD_HI},
		{"title": "戟的血", "text": "戟钉住时自己有一条 %.0f 的血，画在被钉的人头顶（满金 → 空红）。它【不会自己掉】——只有真有人打到戟身上才扣：被钉的人优先索敌往戟上招呼，别人顺手扫到也算。血条清空 = 立刻松手、戟当场飞回；没人碰它就一直钉满 %.1f 秒。" % [
			pin_hp, pin_time],
		 "color": GOLD_HI},
		{"title": "决战技 · 嗜血", "text": "戟【不在手上】的时间会攒着：掷出、钉住、飞回来都算，累计满 %.0f 秒就放。放的那一下一次扣 %.0f 血，然后进入嗜血 %.0f 秒：伤害从 +%.0f%% 开始【线性衰减】到 0，回血提高到 %.1f 倍，旋和掷的 CD 缩短到 1/%.1f（默认为减半）。嗜血期间【照常投掷】，但那一发不一样：命中回一次血、把人【死死钉在墙上】%.2f 秒（常态是 %.1f 秒），然后立刻自旋抽回来。旋也照常，只是旋会自扣 %.1f 血、每命中一次回 %.1f 血（常态旋不扣也不回）。嗜血结束的那一瞬间，加成和回血先清掉，紧接着立刻补一记投掷。" % [
			ult_need, ult_cost, ult_time, ult_boost * 100.0, ult_heal_mul,
			ult_speed_mul, ult_pin_delay, pin_time, ult_spin_cost, ult_spin_heal],
		 "color": Color("#e2564f")},
		{"title": "开局不投掷", "text": "掷的冷却一开局就是满的：要等 %.1f 秒才第一次脱手（参数「开局掷的冷却」）。旋不受这条限制，该转就转。" % [
			start_throw_cd],
		 "color": GOLD_MID},
		{"title": "抽血", "text": "钉住期间每秒抽 %.1f 次，每次 %.1f 滴；抽到的血按 %.0f%% 回给海皇自己，屏幕上会冒【绿色】加号数字——这就是它的回血来源，不是白给的回血。嗜血期间这一份回血也按倍率放大。" % [
			pin_drain_times, pin_drain_dmg, pin_leech * 100.0],
		 "color": GOLD_MID},
		{"title": "回给自己几成", "text": "「抽到的血回给自己几成」= 回血量 ÷ 抽血量。1.0 抽多少回多少（默认）；0.5 抽 10 只回 5，一半算损耗；0 = 只抽血不回血；大于 1 就是超额回血（抽 10 回 15），拿来堆吸血很凶。" , "color": GOLD_MID},
		{"title": "致谢", "text": "灵感来自 Kizu——Na 的球。因为特别喜欢，就自己复刻了一把，又按自己的想法改成了现在这样；原创的点子与设计归原作者。水系特效素材来自 KanaWorks_AI。", "color": Color("#9fd8ff")},
	]
