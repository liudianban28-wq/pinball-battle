extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  钢铁侠球（2026-12-25，机制先行）
#
#  · 技能一 · 左右激光：每隔一段时间，身体【身前】左、右两侧各射出一道光弹，
#    各自瞄准最近的敌人，沿瞄准方向贯穿飞行 —— 撞到敌人不消失，线上碰到的每个敌人各挨一下
#  · 技能二 · 浮游射击（双蓄力条）：蓄力条①随时间自动蓄（0→100 正常速，满 100 变半速、200 封顶），
#    0→100 的进度 = 浮游伤害倍率（100 = ×2）；超过 100 的部分每 1 点给蓄力条②转 10 点；
#    蓄力条②靠左右激光命中攒（左右各自单独算），满 1000 → 释放浮游射击：从背后弹出 N 个
#    （默认 6）无体积碰撞的浮游装置，全锁同一目标、各自带偏角持续伤害；停留后收回，两条从 0 重蓄
#  · 被卷进雪球：已经射出去的激光、已经展开的浮游装置照常跑完，只是不再起新的
#  · 被禁技（沉默）：当场收掉激光和浮游装置，蓄能进度保留，解封接着攒
#  · 冰霜减速：开火/蓄能计时乘 rate_mult()；激光飞行、浮游装置停留时长不乘
#  · 数值全部在游戏里的参数界面调，不用改代码
#
#  ⚠ 美术（2026-12-26 接入）：射击外观全部走开源图集（pixelfx · MIT / Kenney · CC0，见 textures/ironman/README.md）——
#    激光子弹 = 133_laser-bolt，浮游装置 = 145_jetpack，浮游光束 = 001_arcane-beam（暖色调色），
#    命中/释放火花 = 075_hit-spark，枪口闪光 = Kenney muzzle_01；本体仍是基类纯色圆。机制/判定一行没动。
# ═══════════════════════════════════════════════════════════════

# ── 射击特效图集（pixelfx · MIT；地址与许可见 textures/ironman/README.md）
const FX_BOLT := preload("res://特效/sheets/projectiles/133_laser-bolt.png")   # 激光子弹 128×32 · 15帧 · 循环
const FX_BEAM := preload("res://特效/sheets/arcane/001_arcane-beam.png")       # 浮游光束 264×100 · 36帧 · 循环
const FX_SPARK := preload("res://特效/sheets/impacts/075_hit-spark.png")       # 命中火花 136×80 · 16帧 · 一次性
const FX_ROCKET := preload("res://特效/sheets/projectiles/139_rocket.png")     # 追踪导弹 288×76 · 36帧 · 循环
const FX_MUZZLE := preload("res://特效/kenney_particle/muzzle_01.png")         # 枪口闪光 512×512（Kenney CC0）
const FX_EXPL := preload("res://特效/sheets/explosions/035_small-explosion.png") # 追踪导弹爆炸 300×240 · 163帧 · 一次性
const FX_FPS := 30.0
const BOLT_FW := 128.0
const BOLT_FH := 32.0
const BOLT_COLS := 2
const BOLT_N := 15
const BEAM_FW := 264.0
const BEAM_FH := 100.0
const BEAM_COLS := 4
const BEAM_N := 36
const SPARK_FW := 136.0
const SPARK_FH := 80.0
const SPARK_COLS := 4
const SPARK_N := 16
const EXPL_FW := 300.0
const EXPL_FH := 240.0
const EXPL_COLS := 12
const EXPL_N := 163
const EXPL_PLAY := 44.0      # 一次爆炸只放图集前 44 帧（~1.47s@30fps）：火球起爆→冲击环→碎片→烟
const ROCKET_FW := 288.0
const ROCKET_FH := 76.0
const ROCKET_COLS := 4
const ROCKET_N := 36
const VIS_TURN_RATE := 8.0   # 球面外观（手炮位置/胸灯）朝向跟随的平滑转速（弧度/秒）


# ── 可调参数 · 左右激光
var laser_interval := 0.5    # 每隔几秒左右各射一发（秒）
var laser_speed := 1600.0    # 激光子弹飞行速度（px/s）
var laser_width := 16.0      # 激光半宽（px，判定 & 占位绘制共用）
var laser_damage := 4.0      # 一道激光扫到每个敌人掉多少血
var laser_forward := 0.55    # 出射点往前靠多少（自身半径倍数，沿行进方向）
var laser_side := 0.90       # 出射点左右张多开（自身半径倍数，垂直行进方向）
var laser_lead := 1.0        # ★ 索敌预判强度（1 = 按光弹飞到的时刻瞄；0 = 不预判）
var laser_aim_jitter := 0.65 # ★ 索敌随机偏移（按判定半宽算；0 = 必中正中，越大越难打中）

# ── 可调参数 · 两条蓄力条（固定数值见下方 BAR1_FULL / BAR1_MAX / BAR2_MAX）
var charge_rate := 20.0      # 蓄力条①：0→100 的速度（点/秒）；过了 100 变半速，到 150 停
var laser_hit_charge_min := 5.0  # 蓄力条②：每次命中「抽奖」的下限（最低能抽到多少）
var laser_hit_charge_max := 60.0 # 蓄力条②：每次命中「抽奖」的上限（最高能抽到多少）
var laser_hit_charge_peak := 30.0 # 蓄力条②：抽奖峰值（最常抽到的点数；往两边连着递减的三角分布）

# ── 可调参数 · 浮游装置
var drone_count := 6.0       # 同时弹出几个（默认 6）
var drone_life := 4.0        # 弹出后停留几秒开始收回（秒）
var drone_tick := 0.25       # 持续伤害每跳间隔（秒）
var drone_damage := 2.0      # 每个装置每跳伤害（每个装置单独结算一次）
var drone_multi_bonus := 0.5 # 同一目标同一跳被 n 个装置同时命中：每一下 ×(1 + 这个值×(n-1))
var drone_spread_deg := 12.0 # 两端装置的瞄准偏角（度，两端对称分布，中间逐渐过渡）
var drone_orbit := 2.0       # 装置绕本体的半径 = 自身半径 × 这个倍数
var drone_beam_width := 10.0 # 装置光束半宽（px，判定 & 占位绘制共用）

# ── 可调参数 · 追踪导弹（蓄力条① 到 100 的一瞬间从背后发射，蛇形曲线跟踪锁定目标，命中范围伤害）
var missile_count := 5.0        # 一次连发几枚（蓄力条① 到 100 触发）
var missile_interval := 0.12    # 连发间隔（秒）：不是同时发，每隔这么久从背后甩一枚出来
var missile_damage := 6.0       # 每枚爆炸对范围内每个敌人造成多少伤害
var missile_blast_radius := 90.0 # 爆炸半径（px，加上目标自身受击半径）
var missile_speed := 520.0      # 飞行速度（px/s）
var missile_turn_rate := 3.4    # 追踪转向速度（弧度/秒）
var missile_wiggle_amp := 0.9   # 蛇形摆动幅度（弧度）
var missile_wiggle_freq := 3.2  # 蛇形摆动频率（弧度/秒）
var missile_life := 5.0         # 最长飞行时间（秒，到点自爆/消失）

# ── 可调参数 · 被动
var armor_pierce := 0.2         # 免伤穿透：对免伤/无敌的球穿透 20%（对方 50% 免伤 → 只算 40%；无敌/打不动 = 100% 免伤再穿 20%）

# ── 可调参数 · 浮游「跑动」手感（弹簧/转向，全暴露可调）
var drone_launch_spd := 5.5      # 弹出瞬间初速度（×自身半径/秒）
var drone_spring_k := 190.0      # 弹出/收回弹簧刚度
var drone_spring_c := 17.0       # 弹出/收回阻尼（略欠阻尼：冲出去带一点回弹再稳稳停住）
var drone_adjust_k := 380.0      # 球掉头/转向后追槽位的弹簧刚度（硬一点迅速但不瞬移）
var drone_adjust_c := 39.0       # 追槽位的阻尼（临界阻尼不过冲）
var drone_adjust_max_spd := 16.0 # 追槽位最高速度（×自身半径/秒，限速→有加速减速曲线）
var drone_turn_rate := 4.5       # 光束瞄准方向最大转向速度（弧度/秒，不瞬间摆头）

# ── 两条蓄力条的固定数值（用户定死：蓄力条① 0→100→150；满 1000 放浮游射击）
const BAR1_FULL := 100.0
const BAR1_MAX := 150.0
const BAR2_MAX := 1000.0
const BAR2_MISSILE_1 := 400.0   # 蓄力条② 到 400 / 800：各触发一轮追踪导弹连发（每轮各只一次）
const BAR2_MISSILE_2 := 800.0
# 满 100 触发「速射模式」：攻速最快 ×(1/RAPID_MULT)，100→150 线性衰减回 ×1
const RAPID_MULT := 0.5
# 到 100 时球体震动一下（只偏绘制、不动 pos）
const SHAKE_TIME := 0.35
const SHAKE_AMP := 0.16   # 抖动幅度（×自身半径，随时间衰减）

# ── 内部固定时长（不暴露给玩家）
const DRONE_OUT_TIMEOUT := 0.9   # 弹出兜底超时（秒）
const DRONE_IN_TIMEOUT := 0.7    # 收回兜底超时（秒）
const DRONE_ORBIT_SPEED := 0.9   # 兜底排布绕本体缓慢公转（弧度/秒）

# ── 运行时状态
var _laser_t := 0.0          # 距离下一轮左右激光还差多久
var _bar1 := 0.0             # 蓄力条① 0..200（0→100 正常速，100→200 半速）
var _bar2 := 0.0             # 蓄力条② 0..1000（激光命中攒，满 → 释放浮游射击）
var _drone_dmg_scale := 1.0  # 释放时按蓄力条① 0→100 进度快照的伤害倍率（1.0~2.0），整轮固定
var _shake_t := 0.0          # 到 100 的震动剩余时长（只管绘制偏移）
var _slots_cache: Array = [] # 标点槽位缓存（绘制每帧取也不读文件）
var _slots_cache_ok := false
var _bolts: Array = []       # 在飞的激光子弹：[{pos, dir, ids, hit, counted}]
var _drones: Array = []      # 浮游装置：[{k, off, state, age, pos, vel, aim, base_pos, slot/ang}]
var _drone_target = null     # 6 个装置共同锁定的目标
var _drone_t := 0.0          # 本轮装置已经放了多久
var _drone_tick_t := 0.0     # 距离下一跳持续伤害还差多久
var _drone_round_hit := false  # 本轮装置有没有打到过人（命中率口径：一轮只记 1 次）
var _drone_orb := 0.0        # 装置公转角度
var _back_dir := Vector2.LEFT  # 本轮弹出方向（部署时球速度的反方向）
var _front := Vector2.RIGHT    # 朝向：最近一次运动方向（没动过就朝右）
var _hand_dirs: Array = [Vector2.RIGHT, Vector2.RIGHT]   # 左右手炮当前朝向（限速转向，随敌人位置摆）
var _vis_front := Vector2.RIGHT # 外观朝向（平滑跟随 _front：手炮挂点/胸灯不因掉头瞬移）
var _missiles: Array = []      # 追踪导弹：[{pos, a, t, phase, counted}]（a = 当前航向角）
var _missile_pending := 0       # 连发队列里还没甩出去的枚数
var _missile_emit_t := 0.0      # 距离下一枚发射还差多久（秒）
var _missile_seq := 0           # 本轮已发序号（错开角度 / 相位）
var _bar2_mark_400 := false     # 蓄力条② 本轮已经到过 400（别再触发导弹）
var _bar2_mark_800 := false     # 同上，800
var _slots_override = null     # 调试/回归用：非 null 时直接当标点结果用（[] = 强制旧均匀排布）
var _sparks: Array = []        # 命中/释放火花：[{pos, t, dur, s, rot}]（纯视觉）
var _flashes: Array = []       # 枪口闪光：[{pos, rot, t, dur, s}]（纯视觉）
var _booms: Array = []         # 导弹爆炸图集动画：[{pos, t, dur, s}]（纯视觉）
var _fx_clock := 0.0           # 特效动画时钟：只驱动图集帧，不参与战局计时/RNG


func _init() -> void:
	display_name = "钢铁侠球"
	color = Color("#bb3a30")
	radius = 62.0
	hp = 140.0
	max_hp = 140.0
	mass = 85.0
	travel_speed = 240.0
	contact_damage = 1.0



func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "laser_interval", "label": "激光 · 左右各射一发的间隔（秒）", "type": "num", "min": 0.05, "max": 5.0, "step": 0.05, "group": "左右激光"},
		{"key": "laser_speed", "label": "激光 · 子弹飞行速度（px/s）", "type": "num", "min": 200.0, "max": 5000.0, "step": 50.0, "group": "左右激光"},
		{"key": "laser_width", "label": "激光 · 光柱半宽（px，判定同宽）", "type": "num", "min": 2.0, "max": 120.0, "step": 1.0, "group": "左右激光"},
		{"key": "laser_damage", "label": "激光 · 一道扫到每人掉多少血", "type": "num", "min": 0.0, "max": 100.0, "step": 0.5, "group": "左右激光"},
		{"key": "laser_forward", "label": "激光 · 出射点往前靠（自身半径倍数）", "type": "num", "min": 0.0, "max": 1.5, "step": 0.05, "group": "左右激光"},
		{"key": "laser_side", "label": "激光 · 出射点左右张开（自身半径倍数）", "type": "num", "min": 0.0, "max": 1.5, "step": 0.05, "group": "左右激光"},
		{"key": "laser_lead", "label": "★ 索敌预判强度（1 = 按光弹飞到的时刻；0 = 不预判）", "type": "num", "min": 0.0, "max": 3.0, "step": 0.05, "group": "左右激光"},
		{"key": "laser_aim_jitter", "label": "★ 索敌随机偏移（按判定半宽算；0 = 必中正中，越大越难中）", "type": "num", "min": 0.0, "max": 3.0, "step": 0.05, "group": "左右激光"},

		{"key": "charge_rate", "label": "蓄力条① · 0→100 的速度（点/秒；过 100 变半速、200 封顶）", "type": "num", "min": 0.0, "max": 200.0, "step": 0.5, "group": "蓄力条"},
		{"key": "laser_hit_charge_min", "label": "蓄力条② · 抽奖下限（最低能抽到多少）", "type": "num", "min": 0.0, "max": 400.0, "step": 1.0, "group": "蓄力条"},
		{"key": "laser_hit_charge_max", "label": "蓄力条② · 抽奖上限（最高能抽到多少）", "type": "num", "min": 0.0, "max": 400.0, "step": 1.0, "group": "蓄力条"},
		{"key": "laser_hit_charge_peak", "label": "蓄力条② · 抽奖峰值（最常抽到的点数，两边概率递减）", "type": "num", "min": 0.0, "max": 400.0, "step": 1.0, "group": "蓄力条"},

		{"key": "drone_count", "label": "浮游射击 · 弹出几个", "type": "num", "min": 1.0, "max": 12.0, "step": 1.0, "group": "浮游装置"},
		{"key": "drone_life", "label": "浮游射击 · 停留几秒后收回（秒）", "type": "num", "min": 0.2, "max": 30.0, "step": 0.1, "group": "浮游装置"},
		{"key": "drone_tick", "label": "浮游射击 · 持续伤害每跳间隔（秒）", "type": "num", "min": 0.05, "max": 3.0, "step": 0.05, "group": "浮游装置"},
		{"key": "drone_damage", "label": "浮游射击 · 每个装置每跳伤害（单独结算）", "type": "num", "min": 0.0, "max": 100.0, "step": 0.5, "group": "浮游装置"},
		{"key": "drone_multi_bonus", "label": "浮游射击 · 同时命中多一个再加多少（0.5 = +50%）", "type": "num", "min": 0.0, "max": 5.0, "step": 0.05, "group": "浮游装置"},
		{"key": "drone_spread_deg", "label": "浮游射击 · 瞄准偏移幅度（度，两端最大）", "type": "num", "min": 0.0, "max": 60.0, "step": 1.0, "group": "浮游装置"},
		{"key": "drone_orbit", "label": "浮游射击 · 无标点时的绕本体半径（自身半径倍数）", "type": "num", "min": 1.1, "max": 6.0, "step": 0.1, "group": "浮游装置"},
		{"key": "drone_beam_width", "label": "浮游射击 · 光束半宽（px，判定同宽）", "type": "num", "min": 1.0, "max": 80.0, "step": 1.0, "group": "浮游装置"},

		{"key": "drone_launch_spd", "label": "浮游跑动 · 弹出初速度（自身半径倍数/秒）", "type": "num", "min": 0.5, "max": 30.0, "step": 0.5, "group": "浮游跑动"},
		{"key": "drone_spring_k", "label": "浮游跑动 · 弹出/收回弹簧刚度", "type": "num", "min": 10.0, "max": 1200.0, "step": 10.0, "group": "浮游跑动"},
		{"key": "drone_spring_c", "label": "浮游跑动 · 弹出/收回阻尼", "type": "num", "min": 1.0, "max": 150.0, "step": 1.0, "group": "浮游跑动"},
		{"key": "drone_adjust_k", "label": "浮游跑动 · 掉头追槽位弹簧刚度", "type": "num", "min": 10.0, "max": 1200.0, "step": 10.0, "group": "浮游跑动"},
		{"key": "drone_adjust_c", "label": "浮游跑动 · 掉头追槽位阻尼", "type": "num", "min": 1.0, "max": 150.0, "step": 1.0, "group": "浮游跑动"},
		{"key": "drone_adjust_max_spd", "label": "浮游跑动 · 掉头追槽位最高速（自身半径倍数/秒）", "type": "num", "min": 1.0, "max": 60.0, "step": 1.0, "group": "浮游跑动"},
		{"key": "drone_turn_rate", "label": "浮游跑动 · 光束转向速度（弧度/秒，不瞬间摆头）", "type": "num", "min": 0.5, "max": 30.0, "step": 0.5, "group": "浮游跑动"},

		{"key": "missile_count", "label": "追踪导弹 · 一次连发几枚（蓄力① 到 100 触发）", "type": "num", "min": 1.0, "max": 12.0, "step": 1.0, "group": "追踪导弹"},
		{"key": "missile_interval", "label": "追踪导弹 · 连发间隔（秒，不同时发）", "type": "num", "min": 0.0, "max": 2.0, "step": 0.02, "group": "追踪导弹"},
		{"key": "missile_damage", "label": "追踪导弹 · 每枚对范围内每个敌人的伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.5, "group": "追踪导弹"},
		{"key": "missile_blast_radius", "label": "追踪导弹 · 爆炸半径（px）", "type": "num", "min": 10.0, "max": 400.0, "step": 5.0, "group": "追踪导弹"},
		{"key": "missile_speed", "label": "追踪导弹 · 飞行速度（px/s）", "type": "num", "min": 100.0, "max": 2000.0, "step": 20.0, "group": "追踪导弹"},
		{"key": "missile_turn_rate", "label": "追踪导弹 · 追踪转向速度（弧度/秒）", "type": "num", "min": 0.5, "max": 15.0, "step": 0.1, "group": "追踪导弹"},
		{"key": "missile_wiggle_amp", "label": "追踪导弹 · 蛇形摆动幅度（弧度，0 = 直线追）", "type": "num", "min": 0.0, "max": 2.5, "step": 0.05, "group": "追踪导弹"},
		{"key": "missile_wiggle_freq", "label": "追踪导弹 · 蛇形摆动频率（弧度/秒）", "type": "num", "min": 0.5, "max": 12.0, "step": 0.1, "group": "追踪导弹"},
		{"key": "missile_life", "label": "追踪导弹 · 最长飞行时间（秒，到点消失）", "type": "num", "min": 0.5, "max": 20.0, "step": 0.5, "group": "追踪导弹"},

		{"key": "armor_pierce", "label": "被动 · 免伤穿透（0.2 = 穿 20%；无敌按 100% 免伤再穿）", "type": "num", "min": 0.0, "max": 1.0, "step": 0.05, "group": "被动"},
	])
	return d


func on_spawn() -> void:
	_reset_state()


func on_battle_reset() -> void:
	_reset_state()



func _reset_state() -> void:
	_laser_t = 0.0
	_bar1 = 0.0
	_bar2 = 0.0
	_drone_dmg_scale = 1.0
	_shake_t = 0.0
	_slots_cache = []
	_slots_cache_ok = false
	_bolts.clear()
	_drones.clear()
	_drone_target = null
	_drone_t = 0.0
	_drone_tick_t = 0.0
	_drone_round_hit = false
	_drone_orb = 0.0
	_back_dir = Vector2.LEFT
	_front = Vector2.RIGHT
	_vis_front = Vector2.RIGHT
	_hand_dirs = [Vector2.RIGHT, Vector2.RIGHT]
	_missiles.clear()
	_missile_pending = 0
	_missile_emit_t = 0.0
	_missile_seq = 0
	_bar2_mark_400 = false
	_bar2_mark_800 = false
	_booms.clear()
	_sparks.clear()
	_flashes.clear()
	_fx_clock = 0.0


# 被禁技：当场收掉在飞的激光和展开中的浮游装置；蓄能进度保留（跟防空球一个口径）
func interrupt_skill() -> void:
	_bolts.clear()
	_missiles.clear()
	_missile_pending = 0
	_clear_drones()


func _clear_drones() -> void:
	_drones.clear()
	_drone_target = null
	_drone_t = 0.0
	_drone_tick_t = 0.0
	_drone_round_hit = false


# 钢铁侠音效（2026-12-28 样板批）：纯反馈，不吃战斗随机轨（fx_randf 是独立轨）
func _sfx(key: String, vol_db: float, jitter: float = 0.0, pitch: float = 1.0) -> void:
	if world == null or not world.has_method("play_sfx"):
		return
	var pt: float = pitch
	if jitter > 0.0:
		pt *= 1.0 + fx_randf_range(-jitter, jitter)
	world.play_sfx(key, pos, vol_db, pt)


func update(dt: float) -> void:
	super.update(dt)
	_shake_t = maxf(0.0, _shake_t - dt)
	_tick_fx(dt)
	if not alive:
		_bolts.clear()
		_clear_drones()
		_missiles.clear()
		_booms.clear()
		_sparks.clear()
		_flashes.clear()
		return
	if world == null:
		return
	if vel.length() > 0.01:
		_front = vel.normalized()   # 朝向 = 最近一次行进方向（激光出射点「身前」按它算）
	# 外观朝向平滑跟随 _front（手炮挂点 / 胸灯不因瞬间掉头瞬移；纯视觉，dt 不乘 rate_mult）
	var fa: float = _front.angle()
	var da: float = angle_difference(_vis_front.angle(), fa)
	var va: float = VIS_TURN_RATE * dt
	if absf(da) <= va:
		_vis_front = _front
	else:
		_vis_front = Vector2.from_angle(_vis_front.angle() + signf(da) * va)
	_steer_hands(dt)                # 左右手炮随敌人位置转向（限速，纯视觉）

	# ① 在飞的激光、已经展开的浮游装置/追踪导弹先走 —— 被卷进雪球后也要照常跑完
	_update_bolts(dt)
	_update_drones(dt)
	_tick_missile_launch(dt)
	_update_missiles(dt)

	# ② 被禁技：不再起新的（interrupt_skill 已收招）；蓄能/冷却原地冻住
	if skill_blocked():
		return
	# 被卷住：只拦新起手 —— 上面的弹体和装置已经照常走了
	if captured_by != null:
		return

	var d: float = dt * rate_mult()
	if freeze_t > 0.0:
		d = 0.0

	# ③ 左右激光：到点左右各射一发（没敌人也照常射，打空就是打空）
	_laser_t += d
	var lv: float = maxf(laser_interval, 0.05) * _fire_rate_mult()   # 速射模式：间隔缩短（攻速翻倍）
	var guard := 0
	while _laser_t >= lv and guard < 8:
		_laser_t -= lv
		guard += 1
		_fire_lasers()


	# ④ 两条蓄力条（浮游在场/收回期间冻结）
	if _drones.is_empty():
		# ① 随时间攒：0→100 用 charge_rate，100→150 半速，到 150 停
		if _bar1 < BAR1_MAX and charge_rate > 0.0:
			var prev_b1: float = _bar1
			var r1: float = charge_rate * (0.5 if _bar1 >= BAR1_FULL else 1.0)
			_add_bar1(r1 * d)
			# 跨过 100：球震动一下 + 左右手炮进入速射模式（100→150 攻速衰减回原本射速）
			if prev_b1 < BAR1_FULL and _bar1 >= BAR1_FULL:
				_shake_t = SHAKE_TIME
				_sfx("charge_tip_a", -8.0)
				_fire_missiles()   # 蓄力条① 到 100：从背后甩出追踪导弹（蛇形跟踪 + 范围爆炸）
		# ② 满了 1000 且有目标 → 释放浮游射击（没目标就满格等着，不清空）
		if _bar2 >= BAR2_MAX and _pick_target() != null:
			_deploy_drones()


# ── 两条蓄力条 ──
# 蓄力条①增加（封顶 150）。⚠ 不再替蓄力条②攒条：条②只由左右激光命中攒
func _add_bar1(inc: float) -> void:
	if inc <= 0.0 or _bar1 >= BAR1_MAX:
		return
	_bar1 = minf(BAR1_MAX, _bar1 + inc)


# 速射模式：蓄力条① ≥100 时生效 —— 攻速 ×(1/RAPID_MULT)=×2；100→150 线性衰减回原本射速 ×1
func _fire_rate_mult() -> float:
	if _bar1 < BAR1_FULL:
		return 1.0
	var t: float = clampf((_bar1 - BAR1_FULL) / maxf(BAR1_MAX - BAR1_FULL, 0.0001), 0.0, 1.0)
	return lerpf(RAPID_MULT, 1.0, t)


# main 画球体时问这个（没这方法的球不受影响）：震动只偏绘制、不动 pos（碰撞/物理不受影响）
func body_draw_offset() -> Vector2:
	if _shake_t <= 0.0:
		return Vector2.ZERO
	var k: float = clampf(_shake_t / SHAKE_TIME, 0.0, 1.0)
	return Vector2(fx_randf() * 2.0 - 1.0, fx_randf() * 2.0 - 1.0) * (radius * SHAKE_AMP * k)


func _add_bar2(v: float) -> void:
	if v <= 0.0:
		return
	var prev: float = _bar2
	_bar2 = clampf(_bar2 + v, 0.0, BAR2_MAX)
	if prev < BAR2_MAX and _bar2 >= BAR2_MAX:
		_sfx("ironman_charge_ready", -4.0)
	# 蓄力条② 跨过 400 / 800：各触发一轮追踪导弹连发（每轮每档只触发一次，条②清零后重新计）
	if not _bar2_mark_400 and prev < BAR2_MISSILE_1 and _bar2 >= BAR2_MISSILE_1:
		_bar2_mark_400 = true
		_sfx("charge_tip_b", -8.0)
		_fire_missiles()
	if not _bar2_mark_800 and prev < BAR2_MISSILE_2 and _bar2 >= BAR2_MISSILE_2:
		_bar2_mark_800 = true
		_sfx("charge_tip_c", -8.0)
		_fire_missiles()


# 一次激光命中的「抽奖」：在 [下限, 上限] 里以【峰值】为峰的三角分布 —— 越靠近峰值越容易抽到，往两边连续递减
# （反函数采样：u 均匀 → x；走全局 randf，受种子轨控）
func _roll_hit_charge() -> float:
	var lo: float = maxf(minf(laser_hit_charge_min, laser_hit_charge_max), 0.0)
	var hi: float = maxf(maxf(laser_hit_charge_min, laser_hit_charge_max), 0.0)
	if hi <= lo:
		return lo
	var mode: float = clampf(laser_hit_charge_peak, lo, hi)
	var span: float = hi - lo
	var u: float = randf()
	var split: float = (mode - lo) / span
	if u < split:
		return lo + sqrt(u * span * (mode - lo))
	return hi - sqrt((1.0 - u) * span * (hi - mode))


func _arena_rect() -> Rect2:
	if world != null and world.ARENA.size.x > 1.0 and world.ARENA.size.y > 1.0:
		return world.ARENA
	return Rect2(0.0, 0.0, 900.0, 900.0)


# ═══════════════════════════════════════════════════════════════
#  技能一 · 左右激光（从身前两侧射出、瞄准敌人的贯穿光弹）
# ═══════════════════════════════════════════════════════════════

# 瞄准用：按离本体的距离挑最近的至多 2 个敌人（平局按 balls 顺序 → 确定性）
func _aim_targets() -> Array:
	var a = null
	var b = null
	var da := INF
	var db := INF
	if world == null:
		return []
	for t in foe_pool():
		if t == null or t == self or t.is_gone() or not t.alive or is_ally(t):
			continue
		var d: float = pos.distance_squared_to(t.pos)
		if d < da:
			db = da
			b = a
			da = d
			a = t
		elif d < db:
			db = d
			b = t
	var out: Array = []
	if a != null:
		out.append(a)
	if b != null:
		out.append(b)
	return out


func _laser_muzzle(side: float) -> Vector2:
	var front: Vector2 = _front if _front.length() > 0.01 else Vector2.RIGHT
	var sidev: Vector2 = front.orthogonal()
	return pos + front * (radius * maxf(laser_forward, 0.0)) \
		+ sidev * (side * radius * maxf(laser_side, 0.0))


# 外观挂点（手炮位置 / 胸灯位置）：用平滑朝向 _vis_front → 掉头时不瞬移
func _vis_muzzle(side: float) -> Vector2:
	var front: Vector2 = _vis_front if _vis_front.length() > 0.01 else Vector2.RIGHT
	var sidev: Vector2 = front.orthogonal()
	return pos + front * (radius * maxf(laser_forward, 0.0)) \
		+ sidev * (side * radius * maxf(laser_side, 0.0))


# 被动：免伤穿透（main.damage 读的是进攻方 source.damage_pierce()）
func damage_pierce() -> float:
	return clampf(armor_pierce, 0.0, 1.0)


# 球体是普通红圆，但球面部件（泊位/胸灯/手炮）都在 draw_extra / draw_overlay 里 →
# 图标里也要叠出来（否则球库里只剩一个纯色圆）；手炮伸到 ~1.05r，整个图标缩一档防裁切
func icon_shows_decor() -> bool:
	return true


func icon_margin() -> float:
	return 1.38


# 左右手炮朝向：各自朝自己的索敌方向（跟 _fire_lasers 同一套目标分配 + 预判），
# 指数缓动转向（越接近目标转得越慢 → 丝滑停住，不瞬移也不硬停）
func _steer_hands(dt: float) -> void:
	if world == null:
		return
	var front: Vector2 = _vis_front if _vis_front.length() > 0.01 else Vector2.RIGHT
	var targets: Array = _aim_targets()
	var ease_k: float = 1.0 - exp(-maxf(drone_turn_rate, 0.0) * dt)
	for i in 2:
		var side: float = -1.0 if i == 0 else 1.0
		var muzzle: Vector2 = _vis_muzzle(side)
		var tgt = null
		if not targets.is_empty():
			tgt = targets[mini(i, targets.size() - 1)]
		var want_dir: Vector2 = front
		if tgt != null:
			var aim_at: Vector2 = _lead_point(tgt, muzzle)
			var to_t: Vector2 = aim_at - muzzle
			if to_t.length_squared() > 0.0001:
				want_dir = to_t.normalized()
		var cur_a: float = (_hand_dirs[i] as Vector2).angle()
		var diff: float = angle_difference(cur_a, want_dir.angle())
		if absf(diff) > 0.0005:
			cur_a += diff * ease_k
		_hand_dirs[i] = Vector2.from_angle(cur_a)


func _fire_lasers() -> void:
	var front: Vector2 = _front if _front.length() > 0.01 else Vector2.RIGHT
	var targets: Array = _aim_targets()
	for i in 2:
		var side: float = -1.0 if i == 0 else 1.0     # 左、右
		var muzzle: Vector2 = _laser_muzzle(side)
		# 左激光瞄最近的敌人；右激光有第二个敌人就瞄第二个，只有一个就两个一起瞄它
		var tgt = null
		if not targets.is_empty():
			tgt = targets[mini(i, targets.size() - 1)]
		var dir: Vector2 = front
		if tgt != null:
			var aim_at: Vector2 = _lead_point(tgt, muzzle)   # 女皇同款：按光弹飞行时间打提前量
			var to_t: Vector2 = aim_at - muzzle
			if to_t.length_squared() > 0.0001:
				var raw_dir: Vector2 = to_t.normalized()
				# 索敌随机偏移（女皇同款）：沿判定横排方向整组平移瞄准点 → 0 = 必中正中，越大越容易打偏
				var jk: float = clampf(laser_aim_jitter, 0.0, 3.0)
				if jk > 0.001:
					var jit: float = randf_range(-1.0, 1.0) * jk * (maxf(laser_width, 1.0) + tgt.hit_radius())
					aim_at += raw_dir.orthogonal() * jit
					dir = (aim_at - muzzle).normalized()
				else:
					dir = raw_dir
		_bolts.append({
			"pos": muzzle,
			"dir": dir,
			"ids": {},
			"hit": false,
			"age": 0.0,
		})
		# 枪口闪光（纯视觉）：朝出射方向喷
		_flashes.append({"pos": muzzle, "rot": dir.angle() + PI * 0.5, "t": 0.0, "dur": 0.16, "s": 0.24})
		_sfx("ironman_laser_fire_a" if i == 0 else "ironman_laser_fire_b", -4.0, 0.03)
		# 命中率口径：一道激光子弹 = 一次发起；这道扫到人（不管几个）只算 1 次命中
		note_skill_cast()


# 预判瞄准（同女皇光矢的 beam_lead 口径）：把目标沿自己的速度外推「光弹飞过去要多久 × laser_lead」，
# 撞墙按场地边界折回一次；迭代两遍收敛提前量（光弹很快，第二遍基本不动）
func _lead_point(tgt, muzzle: Vector2) -> Vector2:
	if tgt == null:
		return muzzle
	var p: Vector2 = tgt.pos
	if laser_lead <= 0.001 or world == null:
		return p
	var v: Vector2 = tgt.vel
	if v.length_squared() <= 1.0:
		return p
	var spd: float = maxf(laser_speed, 1.0)
	for _i in 2:
		var t_arr: float = maxf((p - muzzle).length() / spd, 0.0)
		p = _bounce_inside(tgt.pos + v * (t_arr * laser_lead), tgt.hit_radius())
	return p


# 把点按场地边界镜像折回一次（同女皇 _bounce_inside）
func _bounce_inside(p: Vector2, r: float) -> Vector2:
	var arena: Rect2 = _arena_rect()
	var pad: float = maxf(r, 0.0)
	var lo: Vector2 = arena.position + Vector2(pad, pad)
	var hi: Vector2 = arena.end - Vector2(pad, pad)
	var out := p
	for k in 2:
		var v: float = out.x if k == 0 else out.y
		var l: float = lo.x if k == 0 else lo.y
		var h: float = hi.x if k == 0 else hi.y
		if h < l:
			v = (l + h) * 0.5
		elif v < l:
			v = l + (l - v)
		elif v > h:
			v = h - (v - h)
		v = clampf(v, l, h)
		if k == 0:
			out.x = v
		else:
			out.y = v
	return out



func _update_bolts(dt: float) -> void:
	if _bolts.is_empty():
		return
	var arena: Rect2 = _arena_rect()
	var keep: Array = []
	for b in _bolts:
		var p: Vector2 = b["pos"]
		var dir: Vector2 = b["dir"]
		var step: float = maxf(laser_speed, 1.0) * dt
		var np: Vector2 = p + dir * step
		# 沿飞行线段扫到谁就咬谁（贯穿不消失）；线段到敌人圆心的最短距离 ≤ 激光半宽 + 受击半径 即命中
		for t in foe_pool():
			if t == null or t == self or t.is_gone() or not t.alive or is_ally(t):
				continue
			var tint: int = t.get_instance_id()
			if b["ids"].has(tint):
				continue
			var hr: float = t.hit_radius()
			var closest: Vector2 = Geometry2D.get_closest_point_to_segment(t.pos, p, np)
			if closest.distance_to(t.pos) > laser_width + hr:
				continue
			b["ids"][tint] = true
			# 蓄力条②：左右激光每命中一人加一份（左右两颗各算各的）；浮游在场/被控时冻结
			if _drones.is_empty() and not skill_blocked() and captured_by == null:
				_add_bar2(_roll_hit_charge())
			if world.damage(t, laser_damage, self, "laser"):
				b["hit"] = true
				_sfx("ironman_laser_hit_a" if fx_randf() < 0.5 else "ironman_laser_hit_b", -9.0, 0.08)
				# 命中火花（纯视觉）：打在受击一侧表面
				var f_dir: Vector2 = p - t.pos
				var f_at: Vector2 = t.pos + (f_dir.normalized() * hr * 0.8 if f_dir.length_squared() > 0.0001 else Vector2.ZERO)
				_spawn_spark(f_at, clampf(hr * 3.0 / 56.0, 0.6, 2.6))
		if bool(b["hit"]) and not bool(b.get("counted", false)):
			# 这一道第一次咬到人：记一次命中（同一道后面再扫到谁也不再记）
			b["counted"] = true
			note_skill_hit()
		b["age"] = float(b.get("age", 0.0)) + dt
		b["pos"] = np
		# 飞出场地边界就收掉
		if np.x >= arena.position.x - 60.0 and np.x <= arena.end.x + 60.0 \
				and np.y >= arena.position.y - 60.0 and np.y <= arena.end.y + 60.0:
			keep.append(b)
	_bolts = keep


# ═══════════════════════════════════════════════════════════════
#  追踪导弹（蓄力条① 到 100 触发）：背后甩出 → 蛇形摆尾 → 锁定最近敌人 → 命中范围爆炸
# ═══════════════════════════════════════════════════════════════

# 起一轮连发（先记队列，按 missile_interval 一枚一枚从背后甩出来，不同时发）
# ⚠ 可叠加：蓄力条① 100 和蓄力条② 400/800 可能先后撞上，都往同一个队列里加，不覆盖正在排的
func _fire_missiles() -> void:
	if world == null:
		return
	var n: int = int(round(clampf(missile_count, 0.0, 16.0)))
	if n <= 0:
		return
	_missile_pending += n
	_tick_missile_launch(0.0)


# 连发队列：到点就从背后甩出一枚（间隔 0 = 一次性全发）
func _tick_missile_launch(dt: float) -> void:
	if _missile_pending <= 0:
		return
	_missile_emit_t -= dt
	var gap: float = maxf(missile_interval, 0.0)
	var guard: int = 0
	while _missile_pending > 0 and _missile_emit_t <= 0.0 and guard < 16:
		guard += 1
		_launch_one_missile()
		_missile_pending -= 1
		_missile_emit_t += gap
		if gap <= 0.001:
			break


# 从背后（-朝向）甩出一枚：按本轮序号把出发角左右错开一点
func _launch_one_missile() -> void:
	var fwd: Vector2 = _front if _front.length() > 0.01 else Vector2.RIGHT
	var back_a: float = (-fwd).angle()
	var n: int = maxi(int(round(clampf(missile_count, 1.0, 16.0))), 1)
	var off: float = 0.0
	if n > 1:
		var k: int = _missile_seq % n
		off = lerpf(-0.55, 0.55, float(k) / float(n - 1))
	var a: float = back_a + off
	var d: Vector2 = Vector2.from_angle(a)
	_missiles.append({
		"pos": pos + d * (radius * 0.85),
		"a": a,
		"t": 0.0,
		"phase": float(_missile_seq) * 1.7,
		"tgt": _pick_target(),
		"ids": {},
	})
	_missile_seq += 1
	note_skill_cast()
	_sfx("ironman_missile_fire_a" if _missile_seq % 2 == 1 else "ironman_missile_fire_b", -5.0, 0.06)
	# 发射动画：尾部两层喷焰（Kenney muzzle_01 暖金染，一大一小错开喷）+ 起点火花 + 球体后坐力轻震
	var mz: Vector2 = pos + d * (radius * 0.86)
	_flashes.append({"pos": mz, "rot": a + PI * 0.5, "t": 0.0, "dur": 0.30, "s": 0.62,
		"col": Color(1.0, 0.62, 0.26), "grow": 1.05})
	_flashes.append({"pos": pos + d * (radius * 0.52), "rot": a + PI * 0.5 + 0.6, "t": 0.0, "dur": 0.20, "s": 0.36,
		"col": Color(1.0, 0.82, 0.46), "grow": 0.75})
	_spawn_spark(mz, clampf(radius / 55.0, 0.8, 1.7), 0.30)
	_shake_t = maxf(_shake_t, SHAKE_TIME * 0.30)


# 离 p 最近的敌人（平局按 foe_pool 顺序取先遇到的 → 确定性）
func _nearest_from(p: Vector2):
	var best = null
	var best_d: float = INF
	for e in foe_pool():
		if e == null or e == self or e.is_gone() or not e.alive or is_ally(e):
			continue
		var dist: float = p.distance_squared_to(e.pos)
		if dist < best_d:
			best_d = dist
			best = e
	return best


func _update_missiles(dt: float) -> void:
	if _missiles.is_empty():
		return
	var arena: Rect2 = _arena_rect()
	var pad: float = radius * 0.4
	var lo: Vector2 = arena.position + Vector2(pad, pad)
	var hi: Vector2 = arena.end - Vector2(pad, pad)
	var keep: Array = []
	for m in _missiles:
		m["t"] = float(m["t"]) + dt
		var age: float = float(m["t"])
		var p: Vector2 = m["pos"]
		var a: float = float(m["a"])
		var tgt = m.get("tgt")
		if tgt == null or tgt.is_gone() or not tgt.alive or is_ally(tgt):
			tgt = _nearest_from(p)
			m["tgt"] = tgt
		# 期望航向 = 朝锁定目标的角度 + 蛇形摆动（弯弯绕绕）
		var desired: float = a
		if tgt != null:
			var to_t: Vector2 = tgt.pos - p
			if to_t.length_squared() > 0.0001:
				desired = to_t.angle()
		var wig: float = sin(age * maxf(missile_wiggle_freq, 0.0) + float(m["phase"])) \
			* maxf(missile_wiggle_amp, 0.0)
		var want_a: float = desired + wig
		var diff: float = angle_difference(a, want_a)
		var step: float = maxf(missile_turn_rate, 0.0) * dt
		if absf(diff) <= step:
			a = want_a
		else:
			a += signf(diff) * step
		var np: Vector2 = p + Vector2.from_angle(a) * maxf(missile_speed, 1.0) * dt
		# 碰墙【不爆炸】：贴着场地边界反弹（镜像航向），拐回来接着追
		if np.x < lo.x or np.x > hi.x:
			a = PI - a
			np.x = clampf(np.x, lo.x, hi.x)
		if np.y < lo.y or np.y > hi.y:
			a = -a
			np.y = clampf(np.y, lo.y, hi.y)
		# 命中（扫到任意敌人） / 超寿命 → 爆炸
		var boom: bool = age >= maxf(missile_life, 0.1)
		if not boom:
			for e in foe_pool():
				if e == null or e == self or e.is_gone() or not e.alive or is_ally(e):
					continue
				var closest: Vector2 = Geometry2D.get_closest_point_to_segment(e.pos, p, np)
				if closest.distance_to(e.pos) <= 14.0 + e.hit_radius():
					boom = true
					break
		if boom:
			_explode_missile(np, m)
			continue
		m["pos"] = np
		m["a"] = a
		keep.append(m)
	_missiles = keep


# 导弹爆炸：对 blast_radius + 受击半径 内每个敌人造成 missile_damage
func _explode_missile(at: Vector2, m = null) -> void:
	if world == null:
		return
	var br: float = maxf(missile_blast_radius, 0.0)
	var hit_any: bool = false
	for e in foe_pool():
		if e == null or e == self or e.is_gone() or not e.alive or is_ally(e):
			continue
		if at.distance_to(e.pos) > br + e.hit_radius():
			continue
		if world.damage(e, missile_damage, self, "missile"):
			hit_any = true
	if hit_any and m != null and not bool(m.get("counted", false)):
		m["counted"] = true
		note_skill_hit()
	# 爆炸（纯视觉）：035_small-explosion 图集动画（火球→冲击环→碎屑→烟）+ 一次性小火花
	_spawn_spark(at, clampf(br / 60.0, 0.7, 2.2), 0.40)
	_booms.append({"pos": at, "t": 0.0, "dur": 1.45, "s": clampf(br / 68.0, 0.6, 2.4)})
	_sfx("ironman_missile_boom_a" if fx_randf() < 0.5 else "ironman_missile_boom_b", -3.0, 0.07)


# ═══════════════════════════════════════════════════════════════
#  技能二 · 浮游装置
# ═══════════════════════════════════════════════════════════════

# 找最近的敌人（平局按 balls 顺序取先遇到的 → 确定性）
func _pick_target():
	if world == null:
		return null
	var best = null
	var best_d := INF
	for t in foe_pool():
		if t == null or t == self or t.is_gone() or not t.alive or is_ally(t):
			continue
		var dist: float = pos.distance_squared_to(t.pos)
		if dist < best_d:
			best_d = dist
			best = t
	return best


func _anchor_pos() -> Vector2:
	# 「身上」：朝向后方偏一点的身体内侧，装置从这里弹出来
	return pos - _front * (radius * 0.30)


func _slot_target(dr: Dictionary) -> Vector2:
	if dr.has("slot"):
		# 标点是按「球正向朝下」画的（弧在屏幕上方 = 身后）：把整张布局转到当前朝向的正后方
		var rot: float = _front.angle() - PI * 0.5
		return pos + (dr["slot"] as Vector2).rotated(rot) * radius
	return pos + Vector2.from_angle(float(dr["ang"]) + _drone_orb) * _orbit_r()



# 弹簧阻尼一步：朝 target 加速、带阻尼减速/回弹 → 有「冲出来再稳稳停住」的加速度感
# k/c 不传时用弹出/收回那套（drone_spring_k/c）；spd_cap > 0 时速度封顶（防止一帧蹦过去）
func _spring_to(dr: Dictionary, target: Vector2, dt: float, k: float = -1.0, c: float = -1.0, spd_cap: float = 0.0) -> void:
	var kk: float = k if k >= 0.0 else maxf(drone_spring_k, 0.0)
	var cc: float = c if c >= 0.0 else maxf(drone_spring_c, 0.0)
	var p: Vector2 = dr["pos"]
	var v: Vector2 = dr["vel"]
	var acc: Vector2 = (target - p) * kk - v * cc
	v += acc * dt
	if spd_cap > 0.0:
		v = v.limit_length(spd_cap)
	p += v * dt
	dr["pos"] = p
	dr["vel"] = v



# 每帧把装置的瞄准朝向朝「指向锁定目标 + 自身偏角」转，最多转 drone_turn_rate×dt 弧度
#  → 装置位移、目标移动/换人时，光束是缓缓扫过去的，不会一帧瞬间摆头
func _steer_aim(dr: Dictionary, tgt, dt: float) -> void:
	var off: float = float(dr["off"])
	var want_dir: Vector2 = _front
	if tgt != null and is_instance_valid(tgt) and not tgt.is_gone() and tgt.alive and not is_ally(tgt):
		var to_t: Vector2 = tgt.pos - (dr["pos"] as Vector2)
		if to_t.length_squared() > 0.0001:
			want_dir = to_t.normalized()
	var want: float = want_dir.angle() + off
	var cur_a: float = (dr["aim"] as Vector2).angle()
	var diff: float = angle_difference(cur_a, want)
	var step: float = maxf(drone_turn_rate, 0.0) * dt
	if absf(diff) <= step:
		cur_a = want
	else:
		cur_a += signf(diff) * step
	dr["aim"] = Vector2.from_angle(cur_a)



func _deploy_drones() -> void:
	var tgt = _pick_target()
	if tgt == null:
		return                       # 没目标：两条蓄力条保留（满格等着），不白清
	_drone_target = tgt
	# 释放瞬间快照：蓄力条① 0→100 的进度 = 整轮浮游的伤害倍率（100 就是 ×2.0）
	_drone_dmg_scale = 1.0 + clampf(_bar1, 0.0, BAR1_FULL) / BAR1_FULL
	_bar1 = 0.0
	_bar2 = 0.0
	_bar2_mark_400 = false
	_bar2_mark_800 = false
	var n: int = maxi(1, int(round(drone_count)))
	_drones.clear()
	_drone_t = 0.0
	_drone_tick_t = 0.0
	_drone_round_hit = false
	_drone_orb = 0.0
	_back_dir = -_front
	var spread: float = deg_to_rad(maxf(drone_spread_deg, 0.0))
	var anchor: Vector2 = _anchor_pos()
	# 标点结果（_工具/标点_浮游装置.gd 导出）：相对球心的偏移，单位 = 自身半径倍数
	var slots: Array = _get_slots()
	for k in n:
		var off: float = 0.0 if n <= 1 else lerpf(-spread, spread, float(k) / float(n - 1))
		var dr: Dictionary = {
			"k": k,
			"off": off,
			"state": "out",
			"age": 0.0,
			"pos": anchor,
			"vel": Vector2.ZERO,
		}
		if not slots.is_empty():
			dr["slot"] = slots[k % slots.size()]
		else:
			# 兜底：还没标点时按旧的均匀绕本体排布
			dr["ang"] = _back_dir.angle() + float(k) * (TAU / float(n))
		# 初始瞄准方向：朝锁定目标（没目标就朝前）+ 自身偏角；之后每帧限速转向（不瞬间摆头）
		var aim0: Vector2 = _front
		if _drone_target != null and is_instance_valid(_drone_target):
			var to_t0: Vector2 = _drone_target.pos - anchor
			if to_t0.length_squared() > 0.0001:
				aim0 = to_t0.normalized()
		dr["aim"] = aim0.rotated(off)
		dr["base_pos"] = pos        # 上一帧球心位置：lock 后球平移时装置搭车，掉头转向才靠弹簧追
		# 初速朝自己槽位射出去：从身上「弹」出来，再由弹簧减速停住
		var to_slot: Vector2 = _slot_target(dr) - anchor
		if to_slot.length_squared() > 0.0001:
			dr["vel"] = to_slot.normalized() * (radius * maxf(drone_launch_spd, 0.0))
		_drones.append(dr)
	note_skill_cast()   # 一轮浮游装置 = 一次发起
	_sfx("ironman_drone_deploy", -1.0)
	_spawn_spark(anchor, 2.2, 0.5)   # 释放爆点（纯视觉）


# 读标点工具导出的 `res://_工具/浮游装置标点.txt`（没有就用空数组 → 旧均匀排布）
#   `_slots_override` 非 null 时优先用它（回归/调试用）
func _load_slots() -> Array:
	if _slots_override != null:
		return _slots_override
	const SLOT_FILE := "res://_工具/浮游装置标点.txt"
	if not FileAccess.file_exists(SLOT_FILE):
		return []
	var f := FileAccess.open(SLOT_FILE, FileAccess.READ)
	if f == null:
		return []
	var txt: String = f.get_as_text()
	var idx: int = txt.find("const DRONE_SLOTS_NORM")
	if idx < 0:
		return []
	var head: String = txt.substr(idx)
	var endi: int = head.find("]")
	if endi < 0:
		return []
	var line: String = head.substr(0, endi + 1)
	var re := RegEx.new()
	re.compile("Vector2\\(\\s*(-?[0-9]+(?:\\.[0-9]+)?)\\s*,\\s*(-?[0-9]+(?:\\.[0-9]+)?)\\s*\\)")
	var out: Array = []
	for m in re.search_all(line):
		out.append(Vector2(float(m.get_string(1)), float(m.get_string(2))))
	return out



# 标点槽位（带缓存，绘制每帧取也不读文件）；_slots_override 优先
func _get_slots() -> Array:
	if not _slots_cache_ok:
		_slots_cache = _load_slots()
		_slots_cache_ok = true
	return _slots_cache


func _orbit_r() -> float:
	return radius * maxf(drone_orbit, 1.05) + 8.0


func _update_drones(dt: float) -> void:
	if _drones.is_empty():
		return
	_drone_t += dt
	_drone_orb += dt * DRONE_ORBIT_SPEED
	# 目标死了/没了/变队友了 → 整轮一起重新锁定同一个新目标
	var tgt = _drone_target
	if tgt == null or not is_instance_valid(tgt) or tgt.is_gone() or not tgt.alive or is_ally(tgt):
		_drone_target = _pick_target()
		tgt = _drone_target

	var life: float = maxf(drone_life, 0.05)
	var anchor: Vector2 = _anchor_pos()
	var keep: Array = []
	for dr in _drones:
		var state: String = dr["state"]
		if state == "retract":
			dr["age"] = float(dr["age"]) + dt
			_spring_to(dr, anchor, dt)
			var d_anchor: float = (dr["pos"] as Vector2).distance_to(anchor)
			if d_anchor > maxf(2.5, radius * 0.05) and float(dr["age"]) < DRONE_IN_TIMEOUT:
				keep.append(dr)
			continue
		var slot: Vector2 = _slot_target(dr)
		if state == "out":
			dr["age"] = float(dr["age"]) + dt
			_spring_to(dr, slot, dt)
			var d_slot: float = (dr["pos"] as Vector2).distance_to(slot)
			var spd: float = (dr["vel"] as Vector2).length()
			# 停稳（或兜底超时）→ lock，之后跟着球走并持续朝自己槽位收拢
			if (d_slot < maxf(1.5, radius * 0.02) and spd < maxf(18.0, radius * 0.25)) \
					or float(dr["age"]) >= DRONE_OUT_TIMEOUT:
				dr["pos"] = slot
				dr["vel"] = Vector2.ZERO
				dr["base_pos"] = pos
				dr["state"] = "lock"
		else:
			# 球平移：装置直接搭车（不滞后）；球掉头/转向把槽位甩到新位置：硬弹簧追过去（限速，不瞬移）
			var mv: Vector2 = pos - (dr["base_pos"] as Vector2)
			dr["base_pos"] = pos
			dr["pos"] = (dr["pos"] as Vector2) + mv
			_spring_to(dr, slot, dt, drone_adjust_k, drone_adjust_c, radius * maxf(drone_adjust_max_spd, 0.0))
		_steer_aim(dr, tgt, dt)      # 瞄准方向限速转过去，不瞬间摆头
		if _drone_t >= life:
			dr["state"] = "retract"
			dr["age"] = 0.0
		keep.append(dr)
	_drones = keep
	if _drones.is_empty():
		_drone_target = null
		return

	# 持续伤害：停留期间按跳结算（弹出/收回动画阶段不开火）
	if _drone_t < life:
		_drone_tick_t += dt
		var iv: float = maxf(drone_tick, 0.05)
		var guard := 0
		while _drone_tick_t >= iv and guard < 16:
			_drone_tick_t -= iv
			guard += 1
			_drone_tick_damage()
			_sfx("ironman_drone_beam_a" if fx_randf() < 0.5 else "ironman_drone_beam_b", -13.0, 0.08)


# 一跳持续伤害：每个装置朝锁定目标（带自己的瞄准偏角）射一道【贯穿整行】的光束，
# 光束线上的每个敌人各挨这个装置单独的一下；同一目标被 n 道同时命中，每一下 ×(1 + multi_bonus×(n-1))
func _drone_tick_damage() -> void:
	if world == null:
		return
	var beams: Array = []
	for dr in _drones:
		if dr["state"] != "lock":
			continue
		var dp: Vector2 = dr["pos"]
		# 直接用每帧平滑转向维护的瞄准方向（已含自身偏角）—— 不在这里瞬间重算，避免摆头
		var bd: Vector2 = dr["aim"] if dr.has("aim") else _front.rotated(float(dr["off"]))
		beams.append({"pos": dp, "dir": bd})
	if beams.is_empty():
		return
	# 先数这一跳每个目标被几道光束同时命中（贯穿线：射线上的每个敌人都在判定里）
	var counts: Dictionary = {}
	var enemies: Array = []
	var hit_at: Dictionary = {}      # 每个目标第一道扫到它的光束起点（用来摆火花朝向）
	for b in beams:
		var bp: Vector2 = b["pos"]
		var bd: Vector2 = b["dir"]
		for t in foe_pool():
			if t == null or t == self or t.is_gone() or not t.alive or is_ally(t):
				continue
			var rel: Vector2 = t.pos - bp
			if rel.dot(bd) < -t.hit_radius():
				continue                      # 在光束后方，不算被扫到
			var perp: float = absf(rel.cross(bd))
			if perp > t.hit_radius() + drone_beam_width:
				continue
			if not counts.has(t):
				counts[t] = 0
				enemies.append(t)
				hit_at[t] = bp
			counts[t] = int(counts[t]) + 1
	# 每个装置单独结算一次 damage（不合并）；n 道同时命中时每下都按 n 加成
	for t in enemies:
		var n: int = int(counts[t])
		var one: float = drone_damage * _drone_dmg_scale * (1.0 + maxf(drone_multi_bonus, 0.0) * float(n - 1))
		var hr_d: float = t.hit_radius()
		var g_dir: Vector2 = (hit_at[t] as Vector2) - t.pos
		var g_at: Vector2 = t.pos + (g_dir.normalized() * hr_d * 0.8 if g_dir.length_squared() > 0.0001 else Vector2.ZERO)
		_spawn_spark(g_at, clampf(hr_d * 2.4 / 56.0, 0.5, 2.2), 0.34)   # 光束灼烧火花（纯视觉）
		for i in n:
			if world.damage(t, one, self, "drone"):
				if not _drone_round_hit:
					_drone_round_hit = true
					note_skill_hit()


# ═══════════════════════════════════════════════════════════════
#  数据栏 / 图鉴
# ═══════════════════════════════════════════════════════════════


func hud_skills() -> Array:
	if not alive:
		return []
	var out: Array = []
	var rm: float = _fire_rate_mult()
	var lv_now: float = maxf(laser_interval, 0.05) * rm
	var dl: Dictionary = {
		"name": "左右激光",
		"left": maxf(0.0, lv_now - _laser_t),
		"total": lv_now,
	}
	if rm < 0.999:
		dl["note"] = "速射 ×%.1f" % (1.0 / rm)   # 只有速射时才带 note（空 note 会把 HUD 的就绪/秒数盖掉）
	out.append(dl)
	# 蓄力条①：0→200（100 之前正常速、之后半速）；note 标出 0→100 进度对应的伤害倍率
	var b1_full: float = clampf(_bar1, 0.0, BAR1_FULL)
	var note1: String = "蓄能 %d / %d · 伤害 ×%.2f" % [int(round(_bar1)), int(round(BAR1_MAX)), 1.0 + b1_full / BAR1_FULL]
	out.append({
		"name": "蓄力条①",
		"left": maxf(0.0, BAR1_MAX - _bar1),
		"total": BAR1_MAX,
		"note": note1,
	})
	# 蓄力条②：0→1000，满 1000 就绪释放浮游射击
	if _drones.is_empty():
		var note2: String
		if _bar2 >= BAR2_MAX:
			note2 = "就绪 · 伤害 ×%.2f" % [1.0 + b1_full / BAR1_FULL]
		else:
			note2 = "蓄能 %d / %d" % [int(round(_bar2)), int(round(BAR2_MAX))]
		out.append({
			"name": "浮游射击",
			"left": maxf(0.0, BAR2_MAX - _bar2),
			"total": BAR2_MAX,
			"note": note2,
		})
	else:
		var life: float = maxf(drone_life, 0.05)
		out.append({
			"name": "浮游射击",
			"left": maxf(0.0, life - _drone_t),
			"total": life,
			"note": "发射中 %d 个 · ×%.2f" % [_drones.size(), _drone_dmg_scale],
		})
	return out



func phase_text() -> String:
	if not _drones.is_empty():
		var life: float = maxf(drone_life, 0.05)
		if _drone_t >= life:
			return "浮游装置收回中"
		return "浮游装置 %d 个 · 剩 %.1fs" % [_drones.size(), maxf(0.0, life - _drone_t)]
	if _bar2 >= BAR2_MAX:
		return "浮游射击 就绪"
	return "蓄力① %d · 蓄力② %d" % [int(round(_bar1)), int(round(_bar2))]



func codex_intro() -> String:
	return "两侧的炮口挪到了身前，一左一右盯着最近的家伙——两道激光还会打提前量，穿过第一个人还不停；身上的浮游炮一直在蓄能，蓄得越久越狠，激光每咬到人就往另一条蓄力条里灌，灌满一千，背后的六个浮游装置一起弹出来轰一轮。"



func codex_points() -> Array:
	return [
		"技能一「左右激光」：每隔一段时间，从身前左右两侧各射出一道激光子弹",
		"两道激光各自【瞄准最近的敌人】：左瞄最近的、右有第二个敌人就瞄第二个，只有一个就俩一起瞄它",
		"瞄的是【提前量 + 随机偏移】（女皇同款索敌）：按目标速度和光弹飞行时间外推，再按判定半宽随机偏一点——预判强度、随机偏移两个旋钮都在参数页（偏移 0 = 必中正中，越大越难中）",
		"激光【贯穿不消失】：打中第一个人后继续沿瞄准线飞，线上碰到的每个敌人各挨一下",
		"出射点往前靠多少、左右张多开，各有参数可调（单位是自身半径倍数）",
		"判定是「瞄准线加半宽的胶囊」，宽度跟画出来的光柱一样（激光半宽参数）",
		"技能二「浮游射击」有两条蓄力条：",
        "蓄力条①：随时间自动蓄，0→100 正常速度；满 100 进入二段变【半速】，到 150 停；满 100 的一瞬间球体震动一下、从背后甩出追踪导弹，左右手炮进入【速射模式】——攻速翻倍，再随蓄力 100→150 一路衰减回原本射速",
        "蓄力条① 0→100 的进度就是浮游的伤害倍率（100 = ×2.0，伤害翻倍）；⚠ 蓄力条①不再替蓄力条②攒条",
        "蓄力条②：只靠左右激光命中攒（左右各自单独算），每次命中先「抽奖」——在上下限之间以【峰值】为最常抽到的点数、往两边概率连续递减；到 400 和 800 各触发一轮追踪导弹连发，满 1000 → 释放浮游射击",
        "球面自带两条蓄力环：外圈（炽红）= 蓄力条②，内圈（金）= 蓄力条①，内圈上的白热刻度是速射起点（100 / 150）",
		"释放时从身上【弹】出 6 个无体积碰撞的浮游装置（弹簧阻尼，有加速度感），全锁最近的同一个目标；球掉头/转向时装置平滑飞回新槽位，瞄准方向限速转动不摆头",
		"每个装置的光束【贯穿整行】【单独结算一次伤害】，同一敌人同一跳被 n 个装置命中时每下 ×(1 + 叠加加成×(n-1))；整轮伤害再乘释放瞬间的蓄力条①倍率",
		"装置停留一段时间后收回，两条蓄力条从 0 重新蓄；被卷进雪球时已展开的装置照常打完，被禁技当场收招（蓄力条保留）",
		"蓄力条① 到 100 时从背后甩出追踪导弹：一次连发 5 枚，按连发间隔【一枚一枚错开发射】（不是同时发）；蓄力条② 每轮蓄到 400 / 800 也各触发一轮（每档只一次）；导弹蛇形摆尾锁定最近的敌人，碰墙反弹不爆炸，命中或超时后范围爆炸（爆炸半径 + 受击半径内的每个敌人都吃一发）",
		"被动「免伤穿透」：对免伤 / 无敌 / 整份挡掉的球穿透 20% —— 对方 50% 免伤只算 40%；无敌或打不动的按 100% 免伤再穿 20%，照样掉 20% 的血",
		"蓄力条速率 / 每命中加多少 / 浮游的弹出·收回·掉头·转向手感 / 导弹·穿透 全在参数页里调",
	]


# ═══════════════════════════════════════════════════════════════
#  绘制 · 射击特效（开源图集；纯视觉，不参与任何判定）
#  ⚠ draw_set_transform 是【替换】不是【相乘】：每次贴图都把 world_off/world_zoom 叠回去，
#    画完统一还原（否则后面所有球/血条全跑飞 —— 同 cannon.gd 的坑）
# ═══════════════════════════════════════════════════════════════

# ── 球体额外绘制：球缘 6 个深蓝小方钮（中间一颗蓝点，对应浮游泊位）
func draw_extra(ci, _font) -> void:
	if not alive:
		return
	var bp: Vector2 = pos + body_draw_offset()
	var r: float = radius
	for i in 6:
		var ang: float = TAU * float(i) / 6.0 + deg_to_rad(15.0)
		var d := Vector2.from_angle(ang)
		var perp := Vector2(-d.y, d.x)
		var c: Vector2 = bp + d * (r * 0.915)
		var hs: float = r * 0.072
		ci.draw_colored_polygon(PackedVector2Array([
			c - d * hs - perp * hs, c - d * hs + perp * hs,
			c + d * hs + perp * hs, c + d * hs - perp * hs]), Color("#1c3157"))
		ci.draw_circle(c, r * 0.036, Color("#5fc8f2"))
		ci.draw_circle(c + Vector2(-r * 0.010, -r * 0.010), r * 0.016, Color(0.82, 0.96, 1.0, 0.85))
	if flash > 0.02:
		ci.draw_circle(bp, r, Color(1.0, 1.0, 1.0, flash * 0.3))


# 胸口蓝灯：球前面白边深蓝圆灯 + 青蓝圆芯（发光呼吸），位置跟随平滑朝向
func _draw_chest_light(ci: CanvasItem) -> void:
	var fwd: Vector2 = _vis_front if _vis_front.length() > 0.01 else Vector2.RIGHT
	var c: Vector2 = pos + fwd * (radius * 0.52)
	var rr: float = radius * 0.17
	ci.draw_circle(c, rr, Color("#e9d7a4"))
	ci.draw_circle(c, rr * 0.84, Color("#16294d"))
	var pulse: float = 0.84 + 0.16 * sin(_fx_clock * 4.0)
	ci.draw_circle(c, rr * 0.62, Color(0.33, 0.82, 1.0, 0.42 * pulse))
	ci.draw_circle(c, rr * 0.44, Color(0.36, 0.84, 1.0, pulse))
	ci.draw_circle(c, rr * 0.26, Color(0.76, 0.95, 1.0, pulse))
	ci.draw_circle(c + Vector2(-rr * 0.12, -rr * 0.12), rr * 0.11, Color(1.0, 1.0, 1.0, 0.8 * pulse))


# 纯视觉计时 / 生成 / 过期清理
func _tick_fx(dt: float) -> void:
	_fx_clock += dt
	if not _sparks.is_empty():
		var ks: Array = []
		for sp in _sparks:
			sp["t"] = float(sp["t"]) + dt
			if float(sp["t"]) < float(sp["dur"]):
				ks.append(sp)
		_sparks = ks
	if not _flashes.is_empty():
		var kf: Array = []
		for fl in _flashes:
			fl["t"] = float(fl["t"]) + dt
			if float(fl["t"]) < float(fl["dur"]):
				kf.append(fl)
		_flashes = kf
	if not _booms.is_empty():
		var kb: Array = []
		for bm in _booms:
			bm["t"] = float(bm["t"]) + dt
			if float(bm["t"]) < float(bm["dur"]):
				kb.append(bm)
		_booms = kb


# 命中/释放火花（走 fx_randf：不碰战局 RNG）
func _spawn_spark(at: Vector2, s: float, dur: float = 0.5333) -> void:
	_sparks.append({"pos": at, "t": 0.0, "dur": dur, "s": s, "rot": fx_randf() * TAU})


# 图集网格：第 idx 帧的源矩形（row-major，cols 列）
func _fx_cell(cols: int, fw: float, fh: float, count: int, idx: int) -> Rect2:
	var f: int = clampi(idx, 0, count - 1)
	var col: int = f % cols
	var row: int = f / cols
	return Rect2(float(col) * fw, float(row) * fh, fw, fh)


# 在世界坐标 at 处画一帧图集：rot 旋转、s 世界缩放（1.0 = 源像素 1:1）、pivot = 帧内锚点（源像素）
# stretch 非零时把源矩形拉伸到 stretch 指定的源像素尺寸（光束身体段用）
func _fx_draw(ci: CanvasItem, tex: Texture2D, src: Rect2, at: Vector2, rot: float, s: float,
		pivot: Vector2, mod: Color = Color.WHITE, stretch: Vector2 = Vector2.ZERO) -> void:
	var wz: float = 1.0
	var wo := Vector2.ZERO
	if world != null:
		wz = float(world.world_zoom)
		wo = world.world_off
	var ds: Vector2 = src.size if stretch == Vector2.ZERO else stretch
	ci.draw_set_transform(wo + at * wz, rot, Vector2(s * wz, s * wz))
	ci.draw_texture_rect_region(tex, Rect2(-pivot.x, -pivot.y, ds.x, ds.y), src, mod)


func _fx_restore(ci: CanvasItem) -> void:
	if world != null:
		ci.draw_set_transform(world.world_off, 0.0, Vector2(world.world_zoom, world.world_zoom))
	else:
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# 激光子弹：亮头对准 pos（图集亮头在源 x≈108），朝飞行方向
func _draw_bolts(ci: CanvasItem) -> void:
	var s: float = clampf(laser_width / 8.0, 0.7, 3.0)   # 默认半宽 16 → ×2.0
	for b in _bolts:
		var age: float = float(b.get("age", 0.0))
		var fr: int = int(age * FX_FPS) % BOLT_N
		var cell: Rect2 = _fx_cell(BOLT_COLS, BOLT_FW, BOLT_FH, BOLT_N, fr)
		_fx_draw(ci, FX_BOLT, cell, b["pos"], (b["dir"] as Vector2).angle(), s, Vector2(108.0, 16.0))


# 浮游光束：尾段（源 17..42）自然大小 + 身体段（源 42..180）拉长到目标 + 爆头（源 180..238）落在瞄准线上
# 源图：光束中线 y=59，头部爆点中心 x≈206
func _draw_beam(ci: CanvasItem, dp: Vector2, aim: Vector2, length: float, phase: int) -> void:
	var s: float = clampf(drone_beam_width / 14.0, 0.35, 2.5)   # 默认半宽 10 → ×0.714
	var tint := Color(1.0, 0.82, 0.48, 1.0)                     # 冷紫 → 暖金
	var fr: int = int(_fx_clock * FX_FPS + float(phase) * 6.0) % BEAM_N
	var cell: Rect2 = _fx_cell(BEAM_COLS, BEAM_FW, BEAM_FH, BEAM_N, fr)
	var ang: float = aim.angle()
	var l_src: float = maxf(length / maxf(s, 0.001), 70.0)      # 世界长度换算成源像素
	_fx_draw(ci, FX_BEAM, Rect2(cell.position.x + 17.0, cell.position.y, 25.0, 100.0),
		dp, ang, s, Vector2(0.0, 59.0), tint)
	var head_x: float = l_src - 26.0
	# 身体段：按自然宽度【平铺】（整段拉伸会把能量纹理糊成一条实心色块）
	var want: float = head_x - 25.0
	var px: float = 0.0
	var guard: int = 0
	while px < want - 0.5 and guard < 48:
		guard += 1
		var w_src: float = minf(138.0, want - px)
		_fx_draw(ci, FX_BEAM, Rect2(cell.position.x + 42.0, cell.position.y, w_src, 100.0),
			dp + aim * ((25.0 + px) * s), ang, s, Vector2(0.0, 59.0), tint)
		px += w_src
	_fx_draw(ci, FX_BEAM, Rect2(cell.position.x + 180.0, cell.position.y, 58.0, 100.0),
		dp + aim * length, ang, s, Vector2(26.0, 59.0), tint)


# 沿 aim 打到场地边界的距离：光束视觉上【贯穿整行】到墙，不终止在目标身上
func _beam_reach(from: Vector2, dir: Vector2) -> float:
	var arena: Rect2 = _arena_rect()
	var best: float = 4000.0
	if absf(dir.x) > 0.0001:
		var tx: float = ((arena.end.x - from.x) / dir.x) if dir.x > 0.0 else ((arena.position.x - from.x) / dir.x)
		best = minf(best, tx)
	if absf(dir.y) > 0.0001:
		var ty: float = ((arena.end.y - from.y) / dir.y) if dir.y > 0.0 else ((arena.position.y - from.y) / dir.y)
		best = minf(best, ty)
	return maxf(best, 60.0)


# 浮游装置（全息投影浮游炮）+ 锁定期间的光束
func _draw_drones(ci: CanvasItem) -> void:
	if _drones.is_empty():
		return
	for dr in _drones:
		var dp: Vector2 = dr["pos"]
		var st: String = dr["state"]
		if st == "lock":
			var aim: Vector2 = dr["aim"] if dr.has("aim") else _front.rotated(float(dr["off"]))
			_draw_beam(ci, dp, aim, _beam_reach(dp, aim), int(dr["k"]))
		# 装置本体：弹出时放大登场、收回时缩小消失
		var sk: float = 1.0
		if st == "out":
			sk = clampf(float(dr["age"]) / 0.16, 0.0, 1.0)
		elif st == "retract":
			sk = clampf(1.0 - float(dr["age"]) / 0.7, 0.0, 1.0)
		if sk <= 0.02:
			continue
		_fx_restore(ci)   # 上面画光束可能改过画布变换；炮舱按世界坐标画
		var aim_rot: float = (dr["aim"] as Vector2).angle() if dr.has("aim") else (_front.angle() + float(dr["off"]))
		var bob: Vector2 = Vector2(0.0, sin(_fx_clock * 2.6 + float(dr["k"]) * 1.7) * radius * 0.02)
		_draw_pod(ci, dp + bob, aim_rot, sk)


# 炮舱轮廓：圆角矩形 = 切角八边形（hl 半长、hw 半宽、cut 切角）
func _pod_oct(at: Vector2, fwd: Vector2, perp: Vector2, hl: float, hw: float, cut: float) -> PackedVector2Array:
	var c: float = clampf(cut, 0.0, minf(hl, hw) * 0.9)
	return PackedVector2Array([
		at + fwd * hl - perp * (hw - c),
		at + fwd * hl + perp * (hw - c),
		at + fwd * (hl - c) + perp * hw,
		at - fwd * (hl - c) + perp * hw,
		at - fwd * hl + perp * (hw - c),
		at - fwd * hl - perp * (hw - c),
		at - fwd * (hl - c) - perp * hw,
		at + fwd * (hl - c) - perp * hw])


# 浮游炮舱 / 手炮（参考图风格）：圆角矩形红底 + 薄金边 + 前端亮蓝发光窗；朝向 = rot
# slim = true 时拉长压窄（手炮比浮游炮舱明显更细长）
func _draw_pod(ci: CanvasItem, at: Vector2, rot: float, sc: float, slim: bool = false) -> void:
	if sc <= 0.01:
		return
	var R: float = radius * 0.30 * sc
	var gold := Color("#e9c98e")
	var red := Color("#b5372d")
	var fwd := Vector2.from_angle(rot)
	var perp := Vector2(-fwd.y, fwd.x)
	# 薄金边外壳
	var hl: float = R * (1.62 if slim else 1.02)
	var hw: float = R * (0.58 if slim else 0.88)
	var cut: float = R * (0.20 if slim else 0.28)
	ci.draw_colored_polygon(_pod_oct(at, fwd, perp, hl, hw, cut), gold)
	# 红底（内缩一圈 = 金边厚度，参考图里黄边偏薄）
	var g: float = R * 0.10
	var il: float = hl - g
	var iw: float = hw - g
	var ic: float = maxf(cut - g * 0.5, R * 0.08)
	ci.draw_colored_polygon(_pod_oct(at, fwd, perp, il, iw, ic), red)
	# 尾端压一点暗红
	ci.draw_colored_polygon(PackedVector2Array([
		at - fwd * (il * 0.96) - perp * (iw * 0.82),
		at - fwd * (il * 0.96) + perp * (iw * 0.82),
		at - fwd * (il * 0.58) + perp * (iw * 0.82),
		at - fwd * (il * 0.58) - perp * (iw * 0.82)]), Color(0.0, 0.0, 0.0, 0.16))
	# 前端亮蓝发光窗：深蓝框 + 青蓝窗 + 上缘高光（细长手炮的窗也顺长铺开）
	var wx0: float = il * (0.04 if slim else 0.10)
	var wx1: float = il * (0.74 if slim else 0.78)
	var ww: float = iw * (0.50 if slim else 0.46)
	ci.draw_colored_polygon(PackedVector2Array([
		at + fwd * wx0 - perp * (ww * 1.24), at + fwd * wx0 + perp * (ww * 1.24),
		at + fwd * wx1 + perp * (ww * 1.24), at + fwd * wx1 - perp * (ww * 1.24)]), Color("#1c4f74"))
	ci.draw_colored_polygon(PackedVector2Array([
		at + fwd * (wx0 + 1.2) - perp * ww, at + fwd * (wx0 + 1.2) + perp * ww,
		at + fwd * (wx1 - 1.2) + perp * ww, at + fwd * (wx1 - 1.2) - perp * ww]), Color("#5fd2ff"))
	ci.draw_line(at + fwd * (wx0 + 2.6) - perp * (ww * 0.45), at + fwd * (wx1 - 2.6) - perp * (ww * 0.45),
		Color(0.86, 0.96, 1.0, 0.8), maxf(1.2, R * 0.09))


# 左右手炮：挂在球身前侧两肩（用平滑挂点，掉头不瞬移），细长炮身，各自朝各自的索敌方向缓动转向
func _draw_hands(ci: CanvasItem) -> void:
	for i in 2:
		var side: float = -1.0 if i == 0 else 1.0
		var mz: Vector2 = _vis_muzzle(side)
		var d: Vector2 = _hand_dirs[i] if i < _hand_dirs.size() else _vis_front
		_draw_pod(ci, mz, d.angle(), 0.80, true)


# 追踪导弹：139_rocket 图集（红头金焰尾，pivot (252,42) 亮头对准航向），帧循环带相位错开
func _draw_missiles(ci: CanvasItem) -> void:
	var s: float = clampf(radius / 72.0, 0.5, 1.2)                  # 默认 62 → ×0.86（变大）
	var ds := Vector2(ROCKET_FW, ROCKET_FH * 1.35)                 # 再横向拉粗 35%（变粗）
	for m in _missiles:
		var fr: int = int(_fx_clock * FX_FPS + float(m["phase"]) * 5.0) % ROCKET_N
		var cell: Rect2 = _fx_cell(ROCKET_COLS, ROCKET_FW, ROCKET_FH, ROCKET_N, fr)
		_fx_draw(ci, FX_ROCKET, cell, m["pos"], float(m["a"]), s, Vector2(252.0, 42.0 * 1.35), Color.WHITE, ds)


func _draw_booms(ci: CanvasItem) -> void:
	for bm in _booms:
		var t: float = float(bm["t"])
		var dur: float = maxf(float(bm["dur"]), 0.001)
		var k: float = clampf(t / dur, 0.0, 1.0)
		var fr: int = clampi(int(k * EXPL_PLAY), 0, EXPL_N - 1)
		var cell: Rect2 = _fx_cell(EXPL_COLS, EXPL_FW, EXPL_FH, EXPL_N, fr)
		var a: float = clampf((dur - t) / 0.22, 0.0, 1.0)   # 末段淡出
		_fx_draw(ci, FX_EXPL, cell, bm["pos"], 0.0, float(bm["s"]), Vector2(EXPL_FW * 0.5, EXPL_FH * 0.5),
			Color(1.0, 1.0, 1.0, a))


func _draw_sparks(ci: CanvasItem) -> void:
	for sp in _sparks:
		var t: float = float(sp["t"])
		var dur: float = maxf(float(sp["dur"]), 0.001)
		var fr: int = int(t * FX_FPS)
		var cell: Rect2 = _fx_cell(SPARK_COLS, SPARK_FW, SPARK_FH, SPARK_N, fr)
		var a: float = clampf((dur - t) / 0.10, 0.0, 1.0)
		_fx_draw(ci, FX_SPARK, cell, sp["pos"], float(sp["rot"]), float(sp["s"]),
			Vector2(49.0, 47.0), Color(1.0, 1.0, 1.0, a))


func _draw_flashes(ci: CanvasItem) -> void:
	for fl in _flashes:
		var t: float = float(fl["t"])
		var dur: float = maxf(float(fl["dur"]), 0.001)
		var k: float = clampf(t / dur, 0.0, 1.0)
		var grow: float = float(fl.get("grow", 0.55))
		var s: float = float(fl["s"]) * (0.75 + grow * k)   # 越喷越大（grow 可逐条覆盖）
		var col: Color = fl.get("col", Color(1.0, 0.74, 0.40))   # 暖金默认；导弹喷焰偏暖橙
		var mod := Color(col.r, col.g, col.b, (1.0 - k) * 0.95)
		_fx_draw(ci, FX_MUZZLE, Rect2(0.0, 0.0, 512.0, 512.0), fl["pos"], float(fl["rot"]), s,
			Vector2(256.0, 400.0), mod)


# 球面双蓄力环（嵌在装甲内缘的发光刻度圈）：
#   外圈 = 蓄力条② 0→1000（炽红；满了脉冲亮成金白）
#   内圈 = 蓄力条① 0→150（金；过了 100 的速射刻度变白热，100→150 之间是速射衰减段）
#   浮游发射期间两条冻结 → 不画环，留干净装甲
func _draw_charge_rings(ci: CanvasItem) -> void:
	if not _drones.is_empty():
		return
	var c: Vector2 = pos
	var r: float = radius
	var t0: float = -PI * 0.5
	var gold := Color(1.0, 0.80, 0.34)
	var hot := Color(1.0, 0.96, 0.78)
	var red := Color(0.36, 0.83, 1.0)   # 外圈用青蓝：和球缘泊位芯/炮舱蓝窗呼应，红球上也更醒目

	# ── 内圈 · 蓄力条①（缩进一点，给球缘的对接口让位）──
	var r1: float = r * 0.635
	var p1: float = clampf(_bar1 / BAR1_MAX, 0.0, 1.0)
	var rapid: bool = _bar1 >= BAR1_FULL
	var col1: Color = gold.lerp(hot, clampf((_bar1 - BAR1_FULL) / maxf(BAR1_MAX - BAR1_FULL, 0.001), 0.0, 1.0)) if rapid else gold
	ci.draw_arc(c, r1, 0.0, TAU, 40, Color(0.02, 0.01, 0.01, 0.34), 5.0)
	ci.draw_arc(c, r1, 0.0, TAU, 40, Color(gold.r, gold.g, gold.b, 0.22), 1.4)
	if p1 > 0.002:
		var e1: float = t0 + TAU * p1
		ci.draw_arc(c, r1, t0, e1, 40, Color(col1.r, col1.g, col1.b, 0.30), 7.0)
		ci.draw_arc(c, r1, t0, e1, 40, Color(col1.r, col1.g, col1.b, 0.96), 3.0)
		ci.draw_circle(c + Vector2.from_angle(e1) * r1, 3.0, Color(col1.r, col1.g, col1.b, 0.98))
	# 100/150 刻度线（速射起点）：平时暗金，过了 100 变亮白
	var a_rapid: float = t0 + TAU * (BAR1_FULL / BAR1_MAX)
	var tk: Vector2 = Vector2.from_angle(a_rapid)
	ci.draw_line(c + tk * (r1 - 5.0), c + tk * (r1 + 5.0),
		Color(hot if rapid else gold, 0.95 if rapid else 0.55), 2.2)

	# ── 外圈 · 蓄力条② ──
	var r2: float = r * 0.775
	var p2: float = clampf(_bar2 / BAR2_MAX, 0.0, 1.0)
	var ready: bool = _bar2 >= BAR2_MAX
	var col2: Color = red.lerp(hot, 0.85) if ready else red
	ci.draw_arc(c, r2, 0.0, TAU, 48, Color(0.02, 0.01, 0.01, 0.36), 5.5)
	ci.draw_arc(c, r2, 0.0, TAU, 48, Color(red.r, red.g, red.b, 0.20), 1.4)
	if p2 > 0.002:
		var e2: float = t0 + TAU * p2
		ci.draw_arc(c, r2, t0, e2, 48, Color(col2.r, col2.g, col2.b, 0.28), 8.0)
		ci.draw_arc(c, r2, t0, e2, 48, Color(col2.r, col2.g, col2.b, 0.96), 3.4)
		ci.draw_circle(c + Vector2.from_angle(e2) * r2, 3.4, Color(col2.r, col2.g, col2.b, 0.98))
	if ready:
		var pul: float = 0.5 + 0.5 * sin(_fx_clock * 9.0)
		ci.draw_arc(c, r2, 0.0, TAU, 48, Color(1.0, 0.88, 0.55, 0.22 + 0.30 * pul), 7.0)


func draw_overlay(ci: CanvasItem, _font: Font) -> void:
	if not alive:
		return
	# 球库 / 名单 / 参数页图标：沿用 _draw_ball_icon 设好的变换，只画静态外观部件
	# （⚠ 不能走 _fx_restore —— 那会把图标变换重置成世界/单位变换，部件全画飞）
	if icon_mode:
		_draw_chest_light(ci)
		_draw_hands(ci)
		return
	_fx_restore(ci)
	_draw_charge_rings(ci)
	_draw_chest_light(ci)
	_draw_hands(ci)
	if not _drones.is_empty():
		_draw_drones(ci)
	if not _bolts.is_empty():
		_draw_bolts(ci)
	if not _missiles.is_empty():
		_draw_missiles(ci)
	if not _booms.is_empty():
		_draw_booms(ci)
	if not _sparks.is_empty():
		_draw_sparks(ci)
	if not _flashes.is_empty():
		_draw_flashes(ci)
	_fx_restore(ci)
