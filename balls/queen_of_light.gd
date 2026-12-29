extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  光之女皇球（第 17 种球）
#
#  · 本体是一颗发光的光球：白心→淡金→粉→玫紫边，外面一圈暖金光晕，
#    头顶一圈慢慢转的「光冠」，两侧三对半透明的光翼，周围飘着光尘
#  · 冷却一到就在自己身上炸开「太阳舞」：三组光刃依次辐射出去，
#    每组 6 条，组间错开 15°，整体顺时针加速旋转
#  · 光刃【一根一根慢慢伸出来】——伸多慢由「一根刃伸出来要几秒」这个旋钮定，
#    三组之间的间隔另有旋钮，都在参数页里调
#  · 光刃扫到谁就给谁结算一次伤害；【同一组里同一个目标只算一次】，
#    所以一轮最多吃 3 下（三组各一下）
#  · 伤害判定直接用 shader 那套「垂线距离」几何，跟画出来的刀锋严丝合缝
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

const SUN := preload("res://特效/sun_dance/sun_dance.gd")
# 光矢的光柱走 shader（质感照太阳舞的光刃来）。为什么不按 _draw() 画见它的文件头
const LIGHT_ARROW := preload("res://特效/light_arrow/light_arrow.gd")
# 永恒彩虹（技能三）：星弹沿螺旋向外盘开，纯视觉
const RAINBOW := preload("res://特效/everlasting_rainbow/everlasting_rainbow.gd")

# 参数页里的折叠组名。一个技能一个组，加技能就多一组
const SG := "太阳舞"            # 大招（靠能量条解锁）
const SB := "光矢"              # 技能二：平行光扫
const SR := "永恒彩虹"          # 技能三：螺旋向外扩张

# ── 可调参数 · 太阳舞（大招）
var blade_damage := 4.0        # 每挨一下掉多少血（一刀的基础伤害）
var tick_interval := 0.7       # 同一个敌人两次挨打至少隔几秒
var multi_bonus := 0.5         # 同时被多一根刃穿过 → 伤害再 +50%
var blade_rays := 6.0          # 每组几条刃（原版 6 条）
var blade_sets := 3.0          # 几组（原版 3 组依次辐射）
# 刃长 = 自身半径 × 这个数（2026-11-07 用户：「范围变成根据自身半径为范围」）
#   ⚠ 12.3 = 原来「场地边长 820 × 0.6」在半径 40 时的等效倍数 —— 换基准后视觉大小不变
var blade_len_radii := 12.3
var blade_width := 0.0032      # 刃的半宽（占屏幕高度的比例，越小越细）
var blade_spin_time := 2.15    # 旋转持续多久（秒）
var blade_grow_time := 0.42    # 一根刃从 0 长到满长要几秒（＝伸出来的速度）
var blade_set_delay := 0.26    # 两组之间隔几秒（一组比一组晚出来多少）
var blade_root_width := 1.70   # 根部宽度倍数（越大「粗→细」越明显）
var blade_edge_soft := 0.55    # 边缘光晕化 0 = 硬刀锋 / 1 = 柔光带
var golden := 0.0              # 0 = 粉紫彩虹 / 1 = 亮金
var fx_quality := 2.0          # 0 省电 / 1 标准 / 2 完整

# ── 低血狂暴（2026-11-07 用户：「光女血量低于10点时，释放的太阳舞变的更亮，
#      彩色光芒变得像太阳一般的纯光芒，伤害翻倍」）
#   ⚠ 判的是【释放那一刻】的血量，演出中途掉血不会中途变脸
var ult_lowhp := 10.0          # 血量低于几点算濒死
var ult_lowhp_dmg := 2.0       # 濒死时太阳舞伤害倍数
var ult_lowhp_glow := 1.35     # 濒死时亮度倍数
var ult_lowhp_shake := 4.0     # 血量跌破阈值那一瞬间震多猛（像素，0 = 不震）。**只震一下，不持续**
# 白光状态下放太阳舞期间的血量下限（0.1 = 打不死，最低只剩 0.1；0 = 该状态下也会被打死）
var ult_lowhp_floor := 0.1
# 白光状态下的攻速倍数（用户 2026-11-07：「白光状态下攻速翻倍」）
#   「攻速」= 技能冷却走得快慢：光矢 / 永恒彩虹的 cd 都乘这个。
#   ⚠ 不动 `ult_cd`（太阳舞内置冷却）—— 那 5 秒是对玩家的承诺，不该被自己加速。
var ult_lowhp_rate := 2.0

# 上一帧是否是「濒死」—— 用来抓掉进阈值的那一瞬间（边沿触发，见 _tick_lowhp_shake）
var _low_was := false

# ── 大招能量条（2026-11-07 用户拍板：太阳舞不再走冷却，靠这条攒满才能放）
var ult_need := 100.0          # 条满要多少能量
var energy_per_hit := 10.0     # 别的技能每命中一次攒多少
# 内置冷却（用户 2026-11-07：「太阳舞内置cd，至少5秒才能释放一次，如果5秒内充能完毕则憋着」）
#   ⚠⚠ 计时从【演出结束】开始，不是从释放那一刻 —— 用户第二次拍板：
#     「是释放完之后开始计时5秒」。从释放起算的话 3 秒演出会把冷却吃掉大半，
#     实际只等 1.9 秒，等于没做（被用户当场骂「做了跟没做一样」）。
#   ⚠ 条满了只是「够格」，冷却没好就憋着：能量本来就卡在 max，不会溢出、不会白攒。
var ult_cd := 5.0              # 演出结束之后还要等几秒才能再放（0 = 关掉这个冷却）
var ult_cd_t := 0.0            # 冷却剩余
# 太阳舞演出期间自身移动速度。用户 2026-11-07：「释放太阳舞时不释放其他任何技能，
# 且自身速度骤降至100」—— 释放大招是「站桩开大」，不能边跑边放
var ult_speed := 100.0
# 演出期间整段挨打额度（用户 2026-11-07：「释放太阳舞期间最多受到10点伤害」）
#   ⚠ 是【整段演出累计】的额度，不是「每一下最多 10 点」—— 打满 10 点之后就全免
var ult_dmg_cap := 10.0
# 释放那一下的屏幕震动强度（像素）。改成 0 就是不震
var ult_shake := 14.0

# ── 可调参数 · 光矢（技能二）
var beam_cd := 3.6             # 每隔几秒放一次
var beam_count := 3.0          # 几道平行光
var beam_spread := 52.0        # 相邻两道的间距（世界像素）
var beam_width := 13.0         # 一道光的半宽（世界像素）
var beam_damage := 3.0         # 被传导扫中掉多少血
var beam_travel_time := 0.38   # 光从头传到尾要几秒（越小越快）
var beam_life := 0.42          # 全部点亮之后还亮多久
var beam_flow := 7.00          # 光柱内部能量脉冲的流速（0 = 不动）
# 索敌预判：1.0 = 正好瞄在「光扫到它那一刻」它会在的位置；0 = 只看当前位置
#   ⚠ 光不是瞬间到的（起手 0.12s + 传导 0.38s），不预判就只能打它站过的地方
var beam_lead := 1.0
# 锁定点沿光柱横排方向的随机偏移，单位 = 「相邻光间距」的倍数。
#   0    = 每次都从正中心铺（老三道全中的手感）
#   0.85 = 偏到 0.85 个间距 → 三发全中大约只剩四分之一，但至少有一发擦到
#   ≥2   = 开始出现整组空放
var beam_aim_jitter := 0.65

# ── 光柱质感（照太阳舞的光刃来，2026-11-07 用户指定）
#   ⚠ 这几项跟判定无关，纯外观。原因见 light_arrow.gdshader 文件头
var beam_root_width := 1.55    # 根部宽度倍数（越大「根粗梢细」越夸张）
var beam_taper := 0.28         # 梢部宽度倍数（越小越尖；太阳舞是 0.28）
var beam_edge_soft := 0.72     # 0 硬刀锋 / 1 柔光带
var beam_flow_freq := 3.0      # 沿一条光柱有几个流动的能量脉冲
var beam_intensity := 1.00     # 整体亮度
var beam_hue_turn := 0.20     # 色相沿长度走几圈（0 = 一条光柱一个纯色 / 1 = 彩虹）

# ── 可调参数 · 永恒彩虹（技能三）
#   ⚠⚠ 下面这组默认值是【用户在参数页调好后存盘的值】（2026-11-07 从真存档回填），
#     不是占位数。改任何一个都要先问用户。
var rainbow_cd := 8.0           # 隔几秒放一次
var rainbow_stars := 13.0       # 星数 = 花瓣数（原版 13）
# 轨迹最大半径 = 自身半径 × 这个数（2026-11-07 用户：彩虹也改成按自身半径）
#   ⚠ 6.15 = 原来「场地半边长 410 × 0.6」在半径 40 时的等效倍数 —— 视觉大小不变
var rainbow_radius_radii := 6.15
var rainbow_duration := 2.0     # 一次演出的总时长（秒）
var rainbow_stagger := 0.0      # 每颗弹药错开多久出发（秒）。⚠ 默认 0 = 【一起冲出去】
var rainbow_spiral_p := 1.70    # 螺旋间隔递增指数（1 = 等距，>1 = 越往外间隔越大）
var rainbow_fade := 0.45        # 收尾淡出（秒）
var rainbow_spread := 0.5       # 进度上限（0.5 = 只扩散不回收）
var rainbow_trail := 0.32       # 拖尾长度
var rainbow_width := 0.0055     # 拖尾线宽（占屏高比例）
var rainbow_star_size := 0.01   # 星头大小（占屏高比例）
var rainbow_glow := 0.10        # 整体柔光强度（代替全局 glow；0.16 会把中心的球糊住）
var rainbow_quality := 1.0      # 0 只画星和尾 / 1 加整体柔光
var rainbow_hue := 0.0          # 彩虹相位
var rainbow_damage := 2.0       # 一颗弹药碰到人掉多少血（0 = 纯视觉，不打人）
var rainbow_hit_radius := 10.0  # 弹药的碰撞半径（世界像素）

# ── 运行时状态
var ult_energy := 0.0              # 大招能量（满了才放太阳舞）
var beam_cd_t := 0.0               # 距离下一次光矢还有多久
var _beams: Array = []             # 正在播的光矢（一放就是一组，整组一起消失）
var _arrow_fx = null               # 光矢的 shader 载体（常驻，没有光时就 wipe 藏起来）
var _rainbow_fx = null             # 永恒彩虹的特效节点（常驻，播完自己隐藏）
var rainbow_cd_t := 0.0            # 距离下一次永恒彩虹还有多久
var _rb_prev: Dictionary = {}      # 星体下标 → 上一帧的世界坐标（屏障判定要按线段扫）
var _fx = null                 # 正在播的特效节点（播完就 free 掉）
var _hurt_cd: Dictionary = {}      # 目标 → 距离下一次能挨打还剩几秒
var hit_multi_max := 0             # 这一轮里最多同时被几根刃穿过（自检看叠加有没有生效）
var _dance_landed := false         # 这一轮太阳舞有没有打到过人（命中率分子，一轮只记 1 次）
# ⚠ 别再声明 dmg_dealt —— 基类已经有「打出去多少伤害」这个账，main.damage() 会自己记
var _phase := 0.0              # 光冠 / 光翼的自转相位
var _cast_flash := 0.0         # 刚放出来时本体亮一下
var _ult_dmg_left := 0.0       # 本次太阳舞还剩多少「挨打额度」（演出结束就作废）
var _ult_low_hp := false       # 这一次太阳舞是不是濒死状态放出来的
var _ult_dmg_mult := 1.0       # 本次太阳舞的伤害倍数（濒死翻倍）

var _body_tex: Texture2D = null    # 本体径向渐变（白心→粉→玫紫边）
var _glow_tex: Texture2D = null    # 外圈光晕

const BEAM_WIND := 0.12        # 光矢起手：先淡淡地亮 0.12 秒再开始传导
const BEAM_TAIL := 0.16        # 光矢收尾淡出多久

const SPIN_RATE := 0.34        # 光冠自转多快（弧度/秒）
const CROWN_N := 6             # 光冠上几个尖
const MOTES := 7               # 绕着飘几粒光尘


func _init() -> void:
	display_name = "光之女皇球"
	color = Color("#f3cf7a")
	radius = 80.0
	hp = 110.0
	max_hp = 110.0
	mass = 40.0
	travel_speed = 330.0
	contact_damage = 2.0


func on_spawn() -> void:
	ult_energy = 0.0                       # 大招从 0 攒起
	ult_cd_t = 0.0                         # 开局没有冷却（第一次够格就能放）
	beam_cd_t = 1.1                        # 光矢开局不用干等
	rainbow_cd_t = 2.4                     # 彩虹晚点再开，别跟光矢撞一起
	_beams.clear()
	_phase = 0.0
	_cast_flash = 0.0
	_hurt_cd.clear()
	hit_multi_max = 0
	_ult_dmg_left = 0.0
	_drop_fx()
	_ensure_tex()
	# 濒死震屏的边沿状态重开一局要清掉，不然上一局已经「在阈值下面」了，
	# 这局掉进去反而不会震
	_low_was = false


func on_battle_reset() -> void:
	_drop_fx()
	_beams.clear()
	if _arrow_fx != null and is_instance_valid(_arrow_fx):
		_arrow_fx.wipe()
	ult_energy = 0.0
	ult_cd_t = 0.0
	beam_cd_t = 0.0
	rainbow_cd_t = 0.0
	_hurt_cd.clear()
	_ult_dmg_left = 0.0
	_low_was = false


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		# ⚠ 每条都带 "group"：参数页会把这些归到一个可折叠的「太阳舞」里。
		#   以后再加技能，换个 group 名（比如 "日蚀"）就是另一个折叠块，页面不会越铺越长
		{"key": "tick_interval", "label": "同一个敌人两次挨打隔几秒", "type": "num", "min": 0.05, "max": 5.00, "step": 0.01, "group": SG},
		{"key": "blade_damage", "label": "挨一下掉多少血（基础伤害）", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1, "group": SG},
		{"key": "multi_bonus", "label": "同时被多一根刃穿过再加多少（0.5 = +50%）", "type": "num", "min": 0.0, "max": 3.0, "step": 0.05, "group": SG},
		{"key": "blade_rays", "label": "每组几条刃", "type": "num", "min": 1.0, "max": 16.0, "step": 1.0, "group": SG},
		{"key": "blade_sets", "label": "一共几组", "type": "num", "min": 1.0, "max": 3.0, "step": 1.0, "group": SG},
		{"key": "blade_grow_time", "label": "一根刃伸出来要几秒（越大越慢）", "type": "num", "min": 0.05, "max": 2.00, "step": 0.01, "group": SG},
		{"key": "blade_set_delay", "label": "两组之间隔几秒", "type": "num", "min": 0.00, "max": 2.00, "step": 0.01, "group": SG},
		{"key": "blade_len_radii", "label": "刃长（自身半径的倍数）", "type": "num", "min": 0.20, "max": 60.00, "step": 0.10, "group": SG},
		{"key": "blade_width", "label": "刃的粗细", "type": "num", "min": 0.0005, "max": 0.0200, "step": 0.0001, "group": SG},
		{"key": "blade_spin_time", "label": "旋转时长（秒）", "type": "num", "min": 0.2, "max": 12.0, "step": 0.05, "group": SG},
		{"key": "blade_root_width", "label": "根部粗（越大粗细差越明显）", "type": "num", "min": 0.20, "max": 4.00, "step": 0.05, "group": SG},
		{"key": "blade_edge_soft", "label": "边缘光晕化（0 硬 / 1 柔）", "type": "num", "min": 0.0, "max": 1.0, "step": 0.01, "group": SG},
		{"key": "golden", "label": "亮金形态（0 彩虹 / 1 金）", "type": "num", "min": 0.0, "max": 1.0, "step": 1.0, "group": SG},

		# 大招能量条：太阳舞不放冷却了，攒满这条才放
		{"key": "ult_need", "label": "★ 大招条攒满要多少能量", "type": "num", "min": 10.0, "max": 1000.0, "step": 5.0, "group": SG},
		{"key": "energy_per_hit", "label": "★ 别技能每命中一次攒多少", "type": "num", "min": 0.0, "max": 100.0, "step": 1.0, "group": SG},
		{"key": "ult_cd", "label": "★ 内置冷却（两次太阳舞至少隔几秒，满了也得等）", "type": "num", "min": 0.0, "max": 60.0, "step": 0.5, "group": SG},
		{"key": "ult_speed", "label": "★ 放太阳舞期间自身移动速度（演出结束自动恢复）", "type": "num", "min": 0.0, "max": 800.0, "step": 5.0, "group": SG},
		{"key": "ult_dmg_cap", "label": "★ 太阳舞期间整段最多吃多少伤害（0 = 完全免伤）", "type": "num", "min": 0.0, "max": 500.0, "step": 1.0, "group": SG},
		{"key": "ult_shake", "label": "★ 释放那一下的屏幕震动（像素，0 = 不震）", "type": "num", "min": 0.0, "max": 80.0, "step": 1.0, "group": SG},

		# 低血狂暴：血量低于阈值时太阳舞变亮 + 变纯光 + 伤害翻倍
		{"key": "ult_lowhp", "label": "★ 濒死阈值（血量低于几点算濒死）", "type": "num", "min": 0.0, "max": 999.0, "step": 1.0, "group": SG},
		{"key": "ult_lowhp_dmg", "label": "★ 濒死时伤害倍数（太阳舞 / 光矢 / 永恒彩虹 都乘）", "type": "num", "min": 1.0, "max": 10.0, "step": 0.1, "group": SG},
		{"key": "ult_lowhp_glow", "label": "★ 濒死时亮度倍数", "type": "num", "min": 1.0, "max": 3.0, "step": 0.05, "group": SG},
		{"key": "ult_lowhp_shake", "label": "★ 血量跌破阈值那一下的震动（像素，只震一下，0 = 不震）", "type": "num", "min": 0.0, "max": 40.0, "step": 0.5, "group": SG},
		{"key": "ult_lowhp_floor", "label": "★ 白光放太阳舞期间血量下限（0.1 = 打不死，0 = 会死）", "type": "num", "min": 0.0, "max": 10.0, "step": 0.1, "group": SG},
		{"key": "ult_lowhp_rate", "label": "★ 白光状态下攻速倍数（1 = 不变，2 = 光矢/彩虹冷却快一倍）", "type": "num", "min": 1.0, "max": 5.0, "step": 0.1, "group": SG},

		# ── 技能二 · 光矢
		{"key": "beam_cd", "label": "每隔几秒放一次", "type": "num", "min": 0.3, "max": 30.0, "step": 0.1, "group": SB},
		{"key": "beam_count", "label": "几道平行光", "type": "num", "min": 1.0, "max": 9.0, "step": 1.0, "group": SB},
		{"key": "beam_spread", "label": "相邻两道的间距（像素）", "type": "num", "min": 4.0, "max": 240.0, "step": 2.0, "group": SB},
		{"key": "beam_width", "label": "一道光的半宽（像素）", "type": "num", "min": 1.0, "max": 90.0, "step": 1.0, "group": SB},
		{"key": "beam_damage", "label": "被扫中掉多少血", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1, "group": SB},
		{"key": "beam_travel_time", "label": "光从一头传到另一头要几秒", "type": "num", "min": 0.05, "max": 3.00, "step": 0.01, "group": SB},
		{"key": "beam_life", "label": "全亮之后还停留几秒", "type": "num", "min": 0.0, "max": 3.00, "step": 0.01, "group": SB},
		{"key": "beam_flow", "label": "★ 光柱能量脉冲流速（0 = 不动）", "type": "num", "min": 0.0, "max": 30.0, "step": 0.5, "group": SB},
		{"key": "beam_lead", "label": "★ 索敌预判强度（1 = 按光扫到的时刻；0 = 不预判）", "type": "num", "min": 0.0, "max": 3.0, "step": 0.05, "group": SB},
		{"key": "beam_aim_jitter", "label": "★ 索敌随机偏移（按光间距算；0 = 必中正中，越大三发越难全中）", "type": "num", "min": 0.0, "max": 3.0, "step": 0.05, "group": SB},
		{"key": "beam_flow_freq", "label": "★ 一条光柱上有几个流动脉冲", "type": "num", "min": 0.0, "max": 40.0, "step": 0.5, "group": SB},
		{"key": "beam_root_width", "label": "★ 根部粗细倍数（越大根粗梢细越夸张）", "type": "num", "min": 0.4, "max": 4.0, "step": 0.05, "group": SB},
		{"key": "beam_taper", "label": "★ 梢部粗细倍数（越小越尖）", "type": "num", "min": 0.05, "max": 2.0, "step": 0.05, "group": SB},
		{"key": "beam_edge_soft", "label": "★ 边缘柔化（0 硬刀锋 / 1 柔光带）", "type": "num", "min": 0.0, "max": 1.0, "step": 0.01, "group": SB},
		{"key": "beam_intensity", "label": "★ 整体亮度", "type": "num", "min": 0.1, "max": 3.0, "step": 0.05, "group": SB},
		{"key": "beam_hue_turn", "label": "★ 色相沿长度走几圈（0 = 一条光柱一个纯色 / 1 = 彩虹）", "type": "num", "min": 0.0, "max": 1.0, "step": 0.05, "group": SB},
		{"key": "rainbow_cd", "label": "★ 隔几秒放一次", "type": "num", "min": 0.5, "max": 60.0, "step": 0.1, "group": SR},
		{"key": "rainbow_stars", "label": "★ 星数（= 花瓣条数）", "type": "num", "min": 3.0, "max": 24.0, "step": 1.0, "group": SR},
		{"key": "rainbow_radius_radii", "label": "★ 螺旋最大半径（自身半径的倍数）", "type": "num", "min": 0.10, "max": 30.00, "step": 0.05, "group": SR},
		{"key": "rainbow_duration", "label": "★ 一次演出总时长（秒）", "type": "num", "min": 0.2, "max": 6.00, "step": 0.05, "group": SR},
		{"key": "rainbow_stagger", "label": "★ 每颗弹药错开多久出发（秒，0 = 一起冲出去）", "type": "num", "min": 0.0, "max": 0.30, "step": 0.005, "group": SR},
		{"key": "rainbow_spiral_p", "label": "★ 螺旋间隔递增指数（1 = 等距，越大越外圈越疏）", "type": "num", "min": 0.3, "max": 3.0, "step": 0.05, "group": SR},
		{"key": "rainbow_fade", "label": "★ 收尾淡出（秒）", "type": "num", "min": 0.05, "max": 3.00, "step": 0.05, "group": SR},
		{"key": "rainbow_spread", "label": "★ 进度上限（0.5 = 只扩散不回收 / 1 = 来回一趟）", "type": "num", "min": 0.05, "max": 1.0, "step": 0.05, "group": SR},
		{"key": "rainbow_trail", "label": "★ 拖尾长度", "type": "num", "min": 0.05, "max": 1.0, "step": 0.01, "group": SR},
		{"key": "rainbow_width", "label": "★ 拖尾线宽（占屏高比例）", "type": "num", "min": 0.001, "max": 0.040, "step": 0.0005, "group": SR},
		{"key": "rainbow_star_size", "label": "★ 星头大小（占屏高比例）", "type": "num", "min": 0.002, "max": 0.060, "step": 0.001, "group": SR},
		{"key": "rainbow_glow", "label": "★ 整体柔光强度", "type": "num", "min": 0.0, "max": 0.60, "step": 0.01, "group": SR},
		{"key": "rainbow_quality", "label": "★ 质量（0 只画星和尾 / 1 加整体柔光）", "type": "num", "min": 0.0, "max": 1.0, "step": 1.0, "group": SR},
		{"key": "rainbow_hue", "label": "★ 彩虹相位（每次放还会再随机错开一点）", "type": "num", "min": 0.0, "max": 1.0, "step": 0.02, "group": SR},
		{"key": "rainbow_damage", "label": "★ 一颗弹药碰到人掉多少血（0 = 纯视觉）", "type": "num", "min": 0.0, "max": 100.0, "step": 0.5, "group": SR},
		{"key": "rainbow_hit_radius", "label": "★ 弹药碰撞半径（世界像素）", "type": "num", "min": 0.0, "max": 120.0, "step": 1.0, "group": SR},
	])
	return d


# 数据栏的「技能冷却」三条。
#   太阳舞比较特殊：它有两道闸门 —— 能量条攒满 + 内置冷却走完。
#   任一没满足就不算「就绪」，所以用 note 直接写清楚卡在哪一步：
#     「冷却 3.2 秒」/「蓄能 62%」/「就绪」
func hud_skills() -> Array:
	if not alive:
		return []
	var out: Array = []
	var pr: float = ult_ratio()
	if ult_cd_t > 0.0:
		out.append({"name": "太阳舞", "left": ult_cd_t,
			"total": maxf(ult_cd, 0.1), "note": "冷却 %.1f 秒" % ult_cd_t})
	elif pr < 0.999:
		out.append({"name": "太阳舞", "left": (1.0 - pr) * maxf(ult_need, 1.0),
			"total": maxf(ult_need, 1.0), "note": "蓄能 %d%%" % int(round(pr * 100.0))})
	else:
		out.append({"name": "太阳舞", "left": 0.0, "total": 1.0})
	out.append({"name": "光矢", "left": beam_cd_t, "total": maxf(beam_cd, 0.1)})
	out.append({"name": "永恒彩虹", "left": rainbow_cd_t, "total": maxf(rainbow_cd, 0.1)})
	return out


func codex_intro() -> String:
	return "披着一身光的女皇。她连撞人都懒得急，随手甩几道光过去把对手串起来；等身上那条光攒满，才肯站起来跳完整支「太阳舞」。"


func codex_points() -> Array:
	return [
		"本体是一颗发光的光球：白心 → 淡金 → 粉 → 玫紫边，外面一圈暖金光晕，头顶转着六尖光冠",
		"技能一「光矢」：隔几秒锁定一个敌人脚下的位置，随机挑个方向铺几道平行光，"
			+ "光从一头亮起来、迅速传到另一头，扫过的敌人挨一下",
		"技能二「太阳舞」（大招）：不再走冷却，靠光矢命中攒能量条，条满了才在自己身上炸开三组光刃",
		"光刃是一根一根慢慢伸出来的——伸得多慢由「一根刃伸出来要几秒」定，三组的间隔另有一个旋钮",
		"整体顺时针旋转，速度缓慢加快；三组先后出现，不是一起冒出来",
		"光刃罩住敌人就结算伤害：同一个人 0.7 秒最多挨一下，站着不动就是每 0.7 秒掉一次",
		"判定用的是「垂线距离」——刀锋等宽，不是近粗远细的扇形，跟画出来的一模一样",
		"同一瞬间被好几根刃同时穿过，每一根额外的再 +50% 伤害（三层叠在一起就是两倍）",
		"刃长、粗细、组数、射线数、伸出速度、挨打间隔全部在参数页的「太阳舞」折叠组里调",
		"切「亮金」会变成暴怒形态的金色刀锋，本体也跟着偏金，数值不变",
	]


func update(dt: float) -> void:
	super.update(dt)

	# 光冠 / 光翼的自转是动作，被冻住就转得慢（跟别的球的动画一个口径）
	_phase = fposmod(_phase + dt * SPIN_RATE * rate_mult(), TAU)
	_cast_flash = maxf(0.0, _cast_flash - dt * 3.0)

	# ⚠ 贴图只在这里造，绝不在 _draw 里造：现造的贴图要等 GPU 传完，
	#   同一帧直接采样可能拿到纯白（场地底图踩过同一个坑）
	if _body_tex == null:
		_ensure_tex()

	if not alive:
		_drop_fx()
		_beams.clear()          # 球一死，飞在半路的光也一起收掉，别留幽灵
		if _arrow_fx != null and is_instance_valid(_arrow_fx):
			_arrow_fx.wipe()
		return
	if world == null:
		return

	# 被压制：三个技能一起停 —— 太阳舞演出、光矢、永恒彩虹都已经由
	# interrupt_skill() 收干净了，这里只管压制期间不再起新的
	if skill_blocked():
		return
	if captured_by != null:
		# 被卷住：不爆新技能，但已经起手的一律跑完 ——
		# 太阳舞演出+判定、光矢在途的、彩虹在放的、场上的光箭 FX 全都照常走
		beam_cd_t = maxf(0.0, beam_cd_t - dt * atk_rate_mult())
		_update_beams(dt)
		_sync_arrow_fx()
		rainbow_cd_t = maxf(0.0, rainbow_cd_t - dt * atk_rate_mult())
		if is_rainbow_casting():
			_rainbow_hit()
		if is_ult_casting():
			_sync_ult_lowhp()
			_detect(dt)
		_tick_lowhp_shake()
		if is_rainbow_casting() and _rainbow_fx != null and is_instance_valid(_rainbow_fx):
			_rainbow_fx.pure_mix = 1.0 if is_enraged_low() else 0.0
		return

	# ── 太阳舞：条满了就放。⚠ 必须排在「别的技能」之前判定：
	#   放大招的那一帧如果先跑了光矢，这一帧就变成「边放大边放光矢」了
	# ── 内置冷却（用户 2026-11-07）：演出结束之后再等 ult_cd 秒才能放下一发。
	#   ⚠ 按【真实时间】走，不乘 rate_mult —— 「5 秒」是对玩家的承诺，
	#     被减速了也不该偷跑快。
	#   ⚠ 条满 + 冷却没好 = 憋着。能量早就卡在 max，等它到期那一帧自动放出去。
	ult_cd_t = maxf(0.0, ult_cd_t - dt)
	if ult_cd_t <= 0.0 and ult_energy >= ult_need and _fx == null:
		_cast()
		# ⚠ 冷却【不在这里起算】—— 用户 2026-11-07 拍板：
		#   「释放完之后开始计时 5 秒」。挂在这里的话，3 秒的演出把冷却吃掉大半，
		#   实际只等了 1.9 秒，等于没做。起算点在 _on_cast_finished()。

	# ── 光矢：按冷却自己放，不看大招条。
	#   ⚠ 太阳舞演出期间一发都不许放（用户 2026-11-07：「释放太阳舞时不释放其他
	#     任何技能」）。已经在飞的照常走完 —— 那是「已经放出去的」，不是新放的
	#   ⚠ 永恒彩虹【不挡】光矢（用户 2026-11-07 改口：「三技能释放不影响光矢的释放」）——
	#     两个各走各的冷却，同时在场上互不干扰
	#   ⚠ 冷却走 `atk_rate_mult()`：白光状态下 ×ult_lowhp_rate（攻速翻倍）
	beam_cd_t = maxf(0.0, beam_cd_t - dt * atk_rate_mult())
	if not is_ult_casting() and beam_cd_t <= 0.0 and _fire_beams():
		beam_cd_t = maxf(beam_cd, 0.2)
	_update_beams(dt)
	_sync_arrow_fx()

	# ── 永恒彩虹：按冷却自己放。纯视觉，不打伤害、不做命中判定
	#   ⚠ 太阳舞期间同样不放 ——「释放太阳舞时不释放其他任何技能」对新技能一样生效
	rainbow_cd_t = maxf(0.0, rainbow_cd_t - dt * atk_rate_mult())
	if not is_ult_casting() and rainbow_cd_t <= 0.0 and _fire_rainbow():
		rainbow_cd_t = maxf(rainbow_cd, 0.5)
	if is_rainbow_casting():
		_rainbow_hit()

	if is_ult_casting():
		_sync_ult_lowhp()          # 先校正白光形态，这一帧的伤害就用新倍数
		_detect(dt)

	# ── 濒死：**只在刚掉进阈值的那一瞬间震一下**，不一直震
	#   （用户 2026-11-07：「只要低于阈值震一下，不要一直震」——
	#     全程震动只有两处：掉进阈值的一瞬间 · 释放太阳舞那一下）
	_tick_lowhp_shake()
	# 永恒彩虹也是「另外两个技能」之一：濒死时同样变纯光
	if is_rainbow_casting() and _rainbow_fx != null and is_instance_valid(_rainbow_fx):
		_rainbow_fx.pure_mix = 1.0 if is_enraged_low() else 0.0


# 血量是不是掉到濒死阈值以下了（严格小于；判「现在」的状态，不是释放瞬间快照）
func is_enraged_low() -> bool:
	return alive and hp > 0.0 and hp < maxf(ult_lowhp, 0.0)


# 技能冷却的推进速度 = 动作频率（吃减速）× 白光攻速。
#   用户 2026-11-07：「白光状态下攻速翻倍」—— 光矢 / 彩虹的 cd 走两倍快，
#   也就是「放得更勤」，伤害不变（伤害翻倍是另一条 `ult_lowhp_dmg`）。
#   ⚠ 不复用 `rate_mult()` 的返回值去改基类，也不动太阳舞的 `ult_cd`：
#     前者会把减速口径搅在一起，后者是对玩家的 5 秒承诺。
func atk_rate_mult() -> float:
	var low_k: float = maxf(ult_lowhp_rate, 0.0) if is_enraged_low() else 1.0
	return rate_mult() * low_k


# 太阳舞演出【全程】盯着血量：掉进阈值那一帧立刻换成白光形态，回血出去也立刻换回来。
#   用户 2026-11-07：「大于10血释放技能或者太阳舞，结果在释放途中降到了10一下
#   就立马切换白光，哪怕已经释放或者正在释放」
#   ⚠ 只改外观 + 这一发的伤害倍数 + 打不死的下限，**不改演出的时间轴**（刃照样转完）。
#   ⚠ 变了才写，不是每帧无脑写 —— 免得把 shader uniform 每帧刷一遍（而且方便调试）。
func _sync_ult_lowhp() -> void:
	if not is_ult_casting():
		return
	var low: bool = is_enraged_low()
	if low == _ult_low_hp:
		return
	_ult_low_hp = low
	_ult_dmg_mult = maxf(ult_lowhp_dmg, 1.0) if low else 1.0
	if _fx != null and is_instance_valid(_fx):
		_fx.enraged = (golden > 0.5) or low
		_fx.pure_mix = 1.0 if low else 0.0
		_fx.intensity = _ult_fx_intensity(low)


# 血量下限：白光状态下放太阳舞，整段演出打不死，最低只掉到 ult_lowhp_floor（0.1）。
#   用户 2026-11-07：「白光状态下释放太阳舞期间不会死亡，血量最低降至 0.1」
#   ⚠ 判的是【释放那一刻是不是白光】（`_ult_low_hp` 快照），不是每帧现算：
#     整段演出是一套固定形态，跟伤害倍数、亮度用的是同一个口径。
#   ⚠ 演出一结束就立刻恢复「打得死」—— 血量停在 0.1，下一发就没了。
#   ⚠ 只兜「会不会死」，伤害记账照旧（承伤/飘字还是按实际打的数）。
func hp_floor() -> float:
	if not _ult_low_hp or not is_ult_casting():
		return 0.0
	return maxf(ult_lowhp_floor, 0.0)


# 血量跌破阈值的那一瞬间震一下（边沿触发，不是持续震）。
#   用户 2026-11-07：「只要低于阈值震一下，不要一直震；
#   震动只有两种情况：低于阈值的一瞬间，以及释放太阳舞」
#   → 太阳舞那一下在 _cast() 里用 ult_shake，跟这里互不相干，两边不会互相顶。
#   ⚠ 判据是「上一帧不濒死 & 这一帧濒死」，所以：
#     · 一直在阈值下面不会再震（想再看一次得先回血出去再掉回来）
#     · 死的时候 hp 归 0 → is_enraged_low() 假 → 自动把边沿状态清干净
func _tick_lowhp_shake() -> void:
	var low: bool = is_enraged_low()
	var entering: bool = low and not _low_was
	_low_was = low
	if not entering:
		return
	if world == null or not world.has_method("shake"):
		return
	var amp: float = maxf(ult_lowhp_shake, 0.0)
	if amp <= 0.0:
		return
	world.shake(amp)

# 太阳舞正在演出（从 _cast() 那一刻起，到所有刃淡出为止）。
# 演出期间：不发起任何别的技能 + 自身速度压到 ult_speed
func is_ult_casting() -> bool:
	return _fx != null and is_instance_valid(_fx) and _fx.is_casting()


# ⚠ 覆盖基类的 speed_now()，而不是去改 travel_speed：
#   travel_speed 是玩家在参数页调的配置值，改了会写进存档、演出结束后还回不来。
#   _hold_speed() 每帧按 speed_now() 把 vel 的长度锁回来，所以这里返回多少，
#   球实际就跑多快（方向不变，只是慢下来）
func speed_now() -> float:
	if is_ult_casting():
		return maxf(ult_speed, 0.0)
	return super.speed_now()


# 太阳舞演出期间整段挨打额度（用户 2026-11-07：「最多受到10点伤害」）。
#   ⚠ main.damage() 在【减伤之前】调它、一次结算只调一次 → 额度就在这里扣。
#   ⚠ 是【累计】额度：10 点打满之后这一整段就全免，不是「每一下封顶 10」。
#   ⚠ 额度只在演出期间存在，演出一结束 is_ult_casting() 就 false → 立刻恢复全额挨打，
#     不用手动还（跟 ult_speed 一个思路）
func damage_cap(amount: float) -> float:
	if not is_ult_casting():
		return amount
	var allow: float = minf(amount, maxf(_ult_dmg_left, 0.0))
	_ult_dmg_left = maxf(_ult_dmg_left - allow, 0.0)
	return allow


# ═══════════════════════════════════════════════════════════════
#  技能
# ═══════════════════════════════════════════════════════════════

# 刃长（屏幕像素）。跟特效那边 max_radius 是同一个数
#   ⚠ 基准 = 自身半径（世界单位），乘完再乘 world_zoom 换成屏幕像素 ——
#     球调大/调小，刃就跟着长/短（2026-11-07 用户要求）
func blade_len_px() -> float:
	var len_world: float = radius * maxf(blade_len_radii, 0.02)
	if world == null:
		return len_world
	return len_world * world.world_zoom


# 一次演出总共多久（秒）。冷却排在这个之下就会出现「上一轮还没播完又放」的等待
func cast_duration() -> float:
	return float(clampi(int(round(blade_sets)), 1, 3) - 1) * maxf(blade_set_delay, 0.0) \
		+ maxf(blade_grow_time, 0.02) + maxf(blade_spin_time, 0.2)


# 太阳舞的基准亮度（低血时再乘 ult_lowhp_glow）
const ULT_FX_INTENSITY := 0.72


# 太阳舞演出的「白光形态」亮度
func _ult_fx_intensity(low: bool) -> float:
	return ULT_FX_INTENSITY * (maxf(ult_lowhp_glow, 1.0) if low else 1.0)


func _cast() -> void:
	if world == null:
		return
	_drop_fx()

	var fx = SUN.new()
	fx.host = world
	fx.follow = self
	fx.ray_count = int(round(blade_rays))
	fx.set_count = clampi(int(round(blade_sets)), 1, 3)
	fx.set_angle_offset_deg = 15.0
	fx.spin_duration = maxf(blade_spin_time, 0.2)
	fx.set_delay = maxf(blade_set_delay, 0.0)
	fx.grow_time = maxf(blade_grow_time, 0.02)
	fx.fade_time = 0.55
	fx.spin_speed_start = 0.72
	fx.spin_speed_end = 1.05
	fx.thickness = maxf(blade_width, 0.0002)
	fx.root_width = maxf(blade_root_width, 0.05)
	fx.taper_amount = 0.14
	fx.edge_soft = clampf(blade_edge_soft, 0.0, 1.0)
	fx.tip_fade = 0.34
	# 根部让位：十几条刃在球心交汇会叠成一坨白饼，把整颗球吞掉（实拍翻过车）。
	# 让刃从球面外面才开始亮 —— 一轮演出 3 秒、冷却 6 秒，一半时间球被糊住就没法玩了
	fx.root_gap = 0.34
	fx.max_radius = blade_len_px()
	fx.core_radius_px = radius * 0.18          # 核心比球小一圈，球边还看得见
	# ── 低血狂暴：血量低于阈值时放出来的太阳舞【更亮 + 变纯光 + 伤害翻倍】
	#   ⚠ 这一份只是「开演那一帧」的初值；演出期间由 _sync_ult_lowhp() 每帧校正 ——
	#     用户 2026-11-07 追加：「大于10血释放，途中降到10以下就立马切换白光，
	#     哪怕已经释放或者正在释放」。
	var low: bool = is_enraged_low()
	_ult_low_hp = low
	_ult_dmg_mult = maxf(ult_lowhp_dmg, 1.0) if low else 1.0
	fx.enraged = (golden > 0.5) or low          # 濒死时强制离开彩虹配色
	fx.pure_mix = 1.0 if low else 0.0           # 彩/金全收掉 → 太阳般的纯白光
	fx.intensity = _ult_fx_intensity(low)
	fx.quality = clampi(int(round(fx_quality)), 0, 2)
	fx.clip_to_arena = true
	fx.spin_dir = 1.0

	world.add_child(fx)
	fx.cast_finished.connect(_on_cast_finished.bind(fx))
	_fx = fx
	fx.play()

	ult_energy = 0.0               # 一条命只够放一次，放完从 0 重新攒
	_hurt_cd.clear()
	hit_multi_max = 0
	_cast_flash = 1.0
	# 演出期间的挨打额度（整段累计，见 damage_cap()）+ 开大那一下震屏
	_ult_dmg_left = maxf(ult_dmg_cap, 0.0)
	if ult_shake > 0.0 and world.has_method("shake"):
		world.shake(ult_shake)
	_dance_landed = false          # 这一轮还没打到人（命中率口径：一轮只记 1 次命中）
	note_skill_cast()


func _on_cast_finished(fx) -> void:
	if is_instance_valid(fx):
		fx.queue_free()
	if _fx == fx:
		_fx = null
		# 内置冷却从【演出结束】才开始走（用户 2026-11-07：「释放完之后开始计时 5 秒」）。
		# ⚠ 只认当前这一发（`_fx == fx`），过期的 fx 回调不许把冷却按上去。
		ult_cd_t = maxf(ult_cd, 0.0)
	# 演出结束，濒死加成跟着作废（别让它一直挂到下一轮）
	_ult_dmg_mult = 1.0
	_ult_low_hp = false


func _drop_fx() -> void:
	if _fx != null and is_instance_valid(_fx):
		_fx.stop()
		_fx.queue_free()
	_fx = null
	_ult_dmg_mult = 1.0
	_ult_low_hp = false


# 被压制时收招：太阳舞、光矢、永恒彩虹三样一起停，三个冷却全部推满。
#   ⚠ `_ult_dmg_left` 必须清 —— 那是太阳舞期间「还能挨多少」的额度，
#     不清的话演出没了额度还在，等于白送一段免伤
func interrupt_skill() -> void:
	_drop_fx()
	_beams.clear()
	if _arrow_fx != null and is_instance_valid(_arrow_fx):
		_arrow_fx.wipe()
	if _rainbow_fx != null and is_instance_valid(_rainbow_fx):
		_rainbow_fx.stop()
	_ult_dmg_left = 0.0
	# ⚠ 三个冷却【一律不重置】（用户 2026-12-03）：封技只让技能暂时放不出去，
	#   读秒原地冻住，解封后接着原来的进度走。
	#   以前这里把 ultr_cd / beam_cd / rainbow_cd 全写回满值 —— 打一发暗丝
	#   就能让光矢多等 3.6 秒、彩虹多等一大截，等于沉默额外罚了一整个 cd。


# ═══════════════════════════════════════════════════════════════
#  技能二 · 光矢（2026-11-07 用户拍板）
#
#  每隔几秒：锁定一个敌人【脚下的位置】→ 随机挑一个方向 → 以那个点为中心
#  铺几道互相平行的光，一头先亮起来，再迅速传到另一头把整条点亮，
#  传导过程中被扫到的敌人挨一次伤害。
#  命中会攒大招条（太阳舞的能量来源）。
#
#  ⚠ 光是一整条【铺满场地】的，所以端点要按 ARENA 裁一遍（_clip_line）。
#  ⚠ 每一道光是【各自】传导、各自结算的：三道都穿过同一个人就是挨三下。
#  ⚠ 命中率口径跟激光球一致：一道光的传导 = 一次「发起」，
#    这道线这一轮扫到人（不管扫到几个）只算 1 次命中 → 分子恒 ≤ 分母。
# ═══════════════════════════════════════════════════════════════

# 能挨打的目标集合 = 场上所有活着的敌人，**包括毛猴这类附属实体**
#   ⚠ 2026-11-07 用户：「光女技能打不到毛猴」「打到小猴子不补充能量条」——
#     原来这里走的是 world.players()，那个集合是专门用来「数参赛者」的（毛猴被滤掉），
#     于是三个技能全都摸不到毛猴、自然也攒不到能量条。
#     伤害判定要的是「谁能挨打」，所以走 balls —— 其它球的 AoE 本来也是这么写的。
#   ⚠ 反过来：结算 / Rating / 死亡顺位 / 命中率分母仍然只能用 players()，别混
func _foes() -> Array:
	var out: Array = []
	if world == null:
		return out
	for t in foe_pool():
		if t == null or t == self or t.is_gone() or is_ally(t):
			continue
		out.append(t)
	return out


# 放一组光矢。返回 false = 场上没有敌人（不放，也不吃冷却）
#
#  ── 索敌：带预判（2026-11-12 用户提出「优化光矢索敌，带点预判」）──
#  老版本拿敌人【此刻的位置】当锁定点。可光不是立刻到的：先起手 0.12 秒（BEAM_WIND），
#  再从头传到尾（beam_travel_time），所以真正扫过它身上是 0.12~0.5 秒之后的事。
#  一个 300px/s 的敌人这期间已经横移 40~150px，而一道光连球半径才判 ~65px 宽 ——
#  等于光永远打在它【刚才站的地方】。
#
#  现在的做法：
#    ① 先按当前位置铺一遍线 —— 这一遍只用来量几何
#    ② 算出「光从 a 端扫到它」要多久 t（起手 + 传导进度）
#    ③ 把它沿自己的速度外推 t×beam_lead，拿这个点重新铺一遍线
#    ④ 撞墙会把点折回来（只折一次：光很快就到，弹两次来不及）
#  ⚠ 外推一遍就够：光柱是平行铺的、朝向固定，锁定点沿着光的方向挪多远，
#    「a 端到它的距离 / 全长」这个比值几乎不变，所以第二轮算出来的 t 和第一轮
#    只差一点点 —— 那点残差来自「光被场地裁出来的长度会随锁定点微变」，是二阶量
#    （实测 1~2px，一道光半宽就有 13px），再迭代收益为零。
#  ⚠ beam_lead = 0 的时候退化成老行为（只看当前位置），方便对照。
func _fire_beams() -> bool:
	if world == null:
		return false
	var foes: Array = _foes()
	if foes.is_empty():
		return false

	# ① 锁定：随机挑一个敌人
	var tp = foes[randi() % foes.size()]
	# ② 随机方向
	var ang: float = randf() * TAU
	var d := Vector2(cos(ang), sin(ang))
	var nrm := Vector2(-d.y, d.x)

	# ②b 锁定点沿「光柱横排方向」随机偏一点（用户 2026-11-13：
	#    「索敌太强了……在至少保证大概率命中人的基础上，让她三道光矢
	#      同时命中的概率下降一点」）
	#
	#    为什么偏这里：三道光是以锁定点为【正中】沿 nrm 铺开的（中间那道 off = 0），
	#    锁定点又正好压在球心上 → 球心到中线的横向距离恒为 0 → 判定宽度
	#    （球半径 + 光半宽 ≈ 50+13）比光间距（52）还大，于是三道光【全都】擦得到它，
	#    一个人稳定吃满三下伤害、攒三份能量。这就是「索敌太强」的几何来源。
	#
	#    做法：整组平移一个「不到一个光间距」的随机量。光柱的平行关系、粗细、
	#    方向全都不变，只是球心相对中线的偏移从「恒 0」变成随机 →
	#    三发全中变成有时一发、有时两发、偶尔三发。
	#    ⚠ 上限压在 1 个间距附近：最边上那道光仍然扫得到球，
	#      「至少命中一下」有保证，不会变成空放。调大到 2 以上就是故意放空了。
	var jit_k: float = clampf(beam_aim_jitter, 0.0, 3.0)
	var jit: float = 0.0
	if jit_k > 0.001:
		jit = randf_range(-1.0, 1.0) * jit_k * maxf(beam_spread, 1.0)
	var lock: Vector2 = tp.pos + nrm * jit

	# ③ 先按它此刻的位置铺一遍（只为了量时间，不一定就是最终那组）
	var lines: Array = _build_beam_lines(lock, d, nrm)
	if lines.is_empty():
		return false

	# ④ 预判：把它挪到「光真的扫到它」那一刻它将在的地方，再铺一遍
	var lead: float = clampf(beam_lead, 0.0, 3.0)
	if lead > 0.001:
		var v: Vector2 = tp.vel
		# 站着不动的目标不用算：外推点跟原点一样，浪费一次铺线
		if v.length_squared() > 1.0:
			var t_arr: float = _beam_arrival(lines, tp.pos)
			var aim: Vector2 = _bounce_inside(lock + v * (t_arr * lead), tp.radius)
			if aim.distance_to(tp.pos) > 0.5:
				var lines2: Array = _build_beam_lines(aim, d, nrm)
				if not lines2.is_empty():
					lines = lines2

	var grp := {
		"dir": d, "nrm": nrm, "t": 0.0,
		"wind": BEAM_WIND,
		"travel": maxf(beam_travel_time, 0.05),
		"life": maxf(beam_life, 0.0),
		"lines": lines,
	}

	_beams.append(grp)
	# 一道光算一次发起：三道光扫过去，只有一道穿过人 → 这一轮命中率 1/3
	for _i in lines.size():
		note_skill_cast()
	return true


# 以 origin 为中心，沿 nrm 方向均匀铺 n 道平行光，并裁到场地里
#   hit    = 这道光已经打过的目标（同一条线不重复打同一个人）
#   landed = 这道光这一轮已经算过一次「命中」，别把扫到 3 个人算成 3 次
func _build_beam_lines(origin: Vector2, d: Vector2, nrm: Vector2) -> Array:
	var out: Array = []
	if world == null:
		return out
	var n: int = maxi(int(round(beam_count)), 1)
	for i in n:
		var off: float = (float(i) - float(n - 1) * 0.5) * maxf(beam_spread, 1.0)
		var p0: Vector2 = origin + nrm * off
		var seg: Array = _clip_line(p0, d, world.ARENA)
		if seg.is_empty():
			continue
		var a: Vector2 = p0 + d * float(seg[0])
		var b: Vector2 = p0 + d * float(seg[1])
		if a.distance_to(b) < 20.0:
			continue
		out.append({"a": a, "b": b, "hit": {}, "landed": false})
	return out


# 光从 a 端出发、扫到 p 需要几秒（起手 BEAM_WIND + 传导进度）
# 取离 p 最近的那一道量 —— 平行光铺开之后，p 基本只可能贴在最近的那道上
# 返回 [BEAM_WIND, BEAM_WIND + travel]
func _beam_arrival(lines: Array, p: Vector2) -> float:
	var travel: float = maxf(beam_travel_time, 0.05)
	var best_perp: float = INF
	var best_t: float = BEAM_WIND + travel * 0.5      # 兜底：取正中
	for ln in lines:
		var a: Vector2 = ln["a"]
		var b: Vector2 = ln["b"]
		var raw: Vector2 = b - a
		var L: float = raw.length()
		if L < 1.0:
			continue
		var dd: Vector2 = raw / L
		var nn := Vector2(-dd.y, dd.x)
		var rel: Vector2 = p - a
		var perp: float = absf(rel.dot(nn))
		if perp >= best_perp:
			continue
		best_perp = perp
		best_t = BEAM_WIND + clampf(rel.dot(dd) / L, 0.0, 1.0) * travel
	return best_t


# 把外推出的点折回场地里：撞墙就当它弹一下（镜面反射），只折一次
#   ⚠ 光最多半秒就到，来不及弹两次；真折出去就 clamp 兜底，绝不会瞄到场外
func _bounce_inside(p: Vector2, r: float) -> Vector2:
	if world == null:
		return p
	var pad: float = maxf(r, 0.0)
	var lo: Vector2 = world.ARENA.position + Vector2(pad, pad)
	var hi: Vector2 = world.ARENA.end - Vector2(pad, pad)
	var out := p
	for k in 2:
		var v: float = out.x if k == 0 else out.y
		var l: float = lo.x if k == 0 else lo.y
		var h: float = hi.x if k == 0 else hi.y
		if h < l:                       # 场地比球还小（几乎不会）：守中点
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


# 无限长的直线 p + d*t 裁到矩形里，返回 [t0, t1]；完全在外就返回 []
func _clip_line(p: Vector2, d: Vector2, r: Rect2) -> Array:
	var t0: float = -1e9
	var t1: float = 1e9
	for k in 2:
		var pd: float = d.x if k == 0 else d.y
		var pp: float = p.x if k == 0 else p.y
		var lo: float = r.position.x if k == 0 else r.position.y
		var hi: float = (r.position.x + r.size.x) if k == 0 else (r.position.y + r.size.y)
		if absf(pd) < 0.000001:
			if pp < lo or pp > hi:
				return []          # 这条线整条在矩形外
			continue
		var ta: float = (lo - pp) / pd
		var tb: float = (hi - pp) / pd
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
	if t1 <= t0:
		return []
	return [t0, t1]


func _update_beams(dt: float) -> void:
	if _beams.is_empty():
		return
	var keep: Array = []
	for grp in _beams:
		grp["t"] = float(grp["t"]) + dt
		var tot: float = float(grp["t"])
		var wind: float = float(grp["wind"])
		var travel: float = float(grp["travel"])
		# 只有【传导的那一小段】判伤害 —— 全亮之后就只是照明了
		if tot >= wind and tot <= wind + travel:
			var f: float = (tot - wind) / maxf(travel, 0.001)
			if world != null:
				for ln in grp["lines"]:
					_beam_line_hit(grp, ln, f)
		if tot < wind + travel + float(grp["life"]) + BEAM_TAIL:
			keep.append(grp)
	_beams = keep


# 把正在播的光矢同步进 shader 载体（特效/light_arrow/）
#
#   ⚠⚠ 质感是照【太阳舞的光刃】来的（用户 2026-11-07 明确指定），
#      所以这里只喂几何 + 进度，颜色/流动/剖面全在 shader 里算。
#   ⚠ 节点懒创建：on_spawn() 的时候 world 可能还没进树，那时 add_child 会报错
#   ⚠ thickness 传世界像素（beam_width，跟伤害判定同一个数），
#      载体内部乘 world_zoom 换成屏幕像素 —— 这样缩放怎么变，看到的宽度
#      永远等于判定的宽度
func _sync_arrow_fx() -> void:
	if world == null:
		return
	if not world.is_inside_tree():
		return
	if _arrow_fx == null or not is_instance_valid(_arrow_fx):
		_arrow_fx = LIGHT_ARROW.new()
		_arrow_fx.host = world
		world.add_child(_arrow_fx)

	if _beams.is_empty():
		if _arrow_fx.is_drawing():
			_arrow_fx.wipe()
		return

	# 低血狂暴：濒死时另外两个技能也要「和太阳舞一样」—— 彩/金全收掉变纯白光 + 提亮
	var low: bool = is_enraged_low()
	var glow: float = maxf(ult_lowhp_glow, 1.0) if low else 1.0
	_arrow_fx.sync(_beams, golden, {
		# ⚠ thickness 是【半宽】，shader 里的光晕一直延伸到它的 3 倍左右。
		#   直接给 beam_width（13 = 判定半宽）会画出 78px 宽的软雾，胖得没边；
		#   但也不能太小 —— 给 0.52 时细成一条彩线（2026-11-07 用户退回）。
		#   0.72 ≈ 9.4px 屏幕半宽，比太阳舞一道光刃略粗 —— 光柱要横穿全场，细了就没气势
		"thickness": beam_width * 0.72,
		"root_width": beam_root_width,
		"taper": beam_taper,
		"edge_soft": beam_edge_soft,
		"tip_fade": 0.28,
		"flow_freq": beam_flow_freq,
		"flow_speed": beam_flow,
		"intensity": beam_intensity * glow,
		"hue_turn": beam_hue_turn,
		"pure_mix": 1.0 if low else 0.0,
	})


# 放一次永恒彩虹。
#   ⚠ 纯视觉：不出伤害、不做命中判定。伤害和机制等用户定了再加。
#   ⚠ 中心钉在释放那一刻的位置（follow = null），不跟着球跑 —— 跟着跑会变成螺旋桨
func _fire_rainbow() -> bool:
	if world == null or not world.is_inside_tree():
		return false
	if _rainbow_fx == null or not is_instance_valid(_rainbow_fx):
		_rainbow_fx = RAINBOW.new()
		_rainbow_fx.host = world
		# ⚠ 中心跟着球走：用户 2026-11-07：「弹药跟着球一起移动」
		_rainbow_fx.follow = self
		world.add_child(_rainbow_fx)

	_rainbow_fx.star_count = clampi(int(round(rainbow_stars)), 3, 24)
	# 轨迹最大半径 = 自身半径 × 倍数（2026-11-07 用户要求），基准每放一次同步一次
	_rainbow_fx.base_radius = radius
	_rainbow_fx.radius_mult = maxf(rainbow_radius_radii, 0.02)
	_rainbow_fx.duration = maxf(rainbow_duration, 0.1)
	_rainbow_fx.stagger = maxf(rainbow_stagger, 0.0)
	_rainbow_fx.spiral_p = maxf(rainbow_spiral_p, 0.05)
	_rainbow_fx.fade_time = maxf(rainbow_fade, 0.01)
	_rainbow_fx.spread_ratio = clampf(rainbow_spread, 0.05, 1.0)
	_rainbow_fx.trail_len = clampf(rainbow_trail, 0.05, 1.0)
	_rainbow_fx.trail_width = maxf(rainbow_width, 0.0005)
	_rainbow_fx.star_size = maxf(rainbow_star_size, 0.002)
	_rainbow_fx.glow_strength = maxf(rainbow_glow, 0.0)
	_rainbow_fx.quality = clampi(int(round(rainbow_quality)), 0, 1)
	# 每次放相位错开一点，免得每回一模一样
	_rainbow_fx.hue_shift = fposmod(rainbow_hue + randf() * 0.12, 1.0)
	_rainbow_fx.enraged = golden > 0.5
	_rb_prev.clear()                      # 新一轮：上一帧坐标作废，别拿上把的线段去判屏障
	_rainbow_fx.play(pos)
	# ⚠ 命中率口径（跟法战「每挥一拳 +1」一个思路）：
	#   **一颗弹药 = 一次发起**，撞到人 = 一次命中。这样分子才不会超过分母。
	#   纯视觉模式（伤害 0）不记发起。
	if rainbow_damage > 0.0:
		for _si in _rainbow_fx.star_count:
			note_skill_cast()
	return true


# 永恒彩虹的弹药碰到人 → 造成伤害 → 这颗弹药立刻消失
func _rainbow_hit() -> void:
	if _rainbow_fx == null or not is_instance_valid(_rainbow_fx) or world == null:
		return
	if rainbow_damage <= 0.0:
		return
	for i in _rainbow_fx.star_count:
		if not _rainbow_fx.star_is_alive(i):
			continue
		var sp: Vector2 = _rainbow_fx.star_world_pos(i)
		# ── 法战的屏障挡在前面 → 这颗弹药当场消失（用户 2026-11-07：
		#   「女皇的永恒彩虹也属于弹药」）。按【上一帧→这一帧】的线段判，
		#   不然弹药一帧飞得远、擦着屏障边过去会漏。
		var pv: Vector2 = _rb_prev.get(i, sp)
		_rb_prev[i] = sp
		if world.barrier_block(pv, sp) != null:
			_rainbow_fx.kill_star(i)
			continue
		for other in _foes():
			if sp.distance_to(other.pos) > other.collision_radius() + maxf(rainbow_hit_radius, 0.0):
				continue
			if world.damage(other, maxf(rainbow_damage, 0.0) * lowhp_dmg_mult(), self):
				_rainbow_fx.kill_star(i)          # 造成伤害 → 这颗弹药消失
				note_skill_hit()
				_add_energy(energy_per_hit)      # 命中也能攒大招条
				break


# ── 弹药类：彩虹的每一颗流星都算弹药（能被法战屏障挡住）
#   ⚠ 螺旋轨道上飞的东西没有「朝你冲」的方向感，所以**不给 vel** ——
#     法战那边见到没有 vel 的弹药就只按距离判，不做朝向过滤。
func ammo_list() -> Array:
	var out: Array = []
	if _rainbow_fx == null or not is_instance_valid(_rainbow_fx):
		return out
	if rainbow_damage <= 0.0 or not _rainbow_fx.is_casting():
		return out
	for i in _rainbow_fx.star_count:
		if not _rainbow_fx.star_is_alive(i):
			continue
		out.append({"pos": _rainbow_fx.star_world_pos(i), "kind": "流星", "id": i})
	return out


# 永恒彩虹正在演出
func is_rainbow_casting() -> bool:
	return _rainbow_fx != null and is_instance_valid(_rainbow_fx) and _rainbow_fx.is_casting()


# 一道光走到哪儿、扫到谁。ln 是这一道自己的（a/b/hit/landed），三道光互不干扰
func _beam_line_hit(grp: Dictionary, ln: Dictionary, f: float) -> void:
	var a: Vector2 = ln["a"]
	var b: Vector2 = ln["b"]
	var raw: Vector2 = b - a
	var L: float = raw.length()
	if L < 1.0:
		return
	var d: Vector2 = raw / L
	var nrm := Vector2(-d.y, d.x)
	var head: float = L * clampf(f, 0.0, 1.0)
	var hit: Dictionary = ln["hit"]

	for t in _foes():
		if hit.has(t):
			continue                   # 这一道已经打过它了
		var rel: Vector2 = t.pos - a
		var u: float = rel.dot(d)
		# 传导头还没扫到它 / 已经扫过去了就算挨过 —— 两头都用球半径放宽
		if u > head + t.hit_radius() or u < -t.hit_radius() - 4.0:
			continue
		if absf(rel.dot(nrm)) > maxf(beam_width, 1.0) + t.hit_radius():
			continue
		hit[t] = true
		if world.damage(t, maxf(beam_damage, 0.0) * lowhp_dmg_mult(), self):
			# 命中计数：这一道光这一轮只记一次（扫到几个人都只算 1 次）
			if not bool(ln["landed"]):
				ln["landed"] = true
				note_skill_hit()
			# 能量按「打中一个人加一份」攒 —— 三道光都穿过它就攒三份
			_add_energy(energy_per_hit)


# 攒大招条。光矢每命中一次就加一点
func _add_energy(v: float) -> void:
	if v <= 0.0:
		return
	ult_energy = clampf(ult_energy + v, 0.0, maxf(ult_need, 1.0))


func ult_ratio() -> float:
	return clampf(ult_energy / maxf(ult_need, 1.0), 0.0, 1.0)


# ═══════════════════════════════════════════════════════════════
#  光矢的绘制
#
#  ⚠⚠⚠ 光矢【不再】在 _draw() 里画了。
#     用户 2026-11-07：「我让你参考的是我给你的太阳舞的光柱特效」
#     —— 太阳舞那套质感（锥形刀锋 + 沿长度流动的能量脉冲 + 彩虹边 + 加性混合）
#     必须逐像素算，CanvasItem 的 polyline 怎么叠都叠不出来。
#     现在全部交给 shader：特效/light_arrow/light_arrow.gdshader
#     同步入口：_sync_arrow_fx()
#
#  ⚠ 这个空函数是给 main.gd 的绘制流程兜底的，别删。
# ═══════════════════════════════════════════════════════════════

func draw_under(_ci, _font) -> void:
	pass


# 每帧扫一遍：谁被光刃覆盖着
#
# ── 伤害模型（用户 2026-11-07 拍板）─────────────────────────────
#   ① 每个敌人自己有一个「挨打间隔」：被刃覆盖就结算一下，然后 tick_interval
#      秒内不再结算 —— 所以一个站着不动的人正好每 0.7 秒挨一次
#   ② 结算的那一瞬间数「有几根刃同时压在身上」，每多一根，这一下再 +50%
#   ⚠ 老版本是「同一组同一个目标只算一次，一轮最多 3 下」，已经作废。
#     现在一轮能打几下取决于刀锋扫过几次 + 间隔，是连续伤害而不是三下爆发。
func _detect(dt: float) -> void:
	if world == null or _fx == null:
		return
	var vp: Vector2 = world.view_size
	if vp.y <= 0.0:
		return
	var zoom: float = maxf(world.world_zoom, 0.0001)
	var sp: Vector2 = world.world_off + pos * zoom
	var len_px: float = blade_len_px()
	var gap_px: float = len_px * clampf(_fx.root_gap, 0.0, 0.6)

	for t in _foes():
		var tp: Vector2 = world.world_off + t.pos * zoom
		var dv: Vector2 = tp - sp
		var r_px: float = dv.length()
		# ⚠ 2026-12-20 用户：吞着自己的雪球必须挨打（之前目标是雪球圆心 ≈ 自己圆心，
		#   r_px < 1 被跳、或落在刃的根部留白里被 continue → 太阳舞打它「无伤」）
		var is_captor: bool = (t == captured_by)
		if r_px < 1.0 and not is_captor:
			continue

		# 挨打间隔一直在走，没被覆盖也在走（不然下次一进刃就白送一下）
		var cd: float = maxf(float(_hurt_cd.get(t, 0.0)) - dt, 0.0)
		var is_pin: bool = t.get("is_pin_proxy") == true
		# 吞着自己的雪球：刃从它体内发出，同样豁免根部留白（和戟插在女皇身上一个道理）
		var n: int = _blades_on(dv.angle(), r_px, t.hit_radius() * zoom, len_px, gap_px, is_pin or is_captor)
		if n > 0 and cd <= 0.0:
			hit_multi_max = maxi(hit_multi_max, n)
			var dmg: float = hit_damage(n)
			if world.damage(t, dmg, self) and not _dance_landed:
				# 命中率口径跟「法战刺拳 / 初雪 / 石头」一个规矩：
				# 一次施法 = 1 次发起，这一轮哪怕扫了 5 下、扫到 3 个人，也只算 1 次命中
				_dance_landed = true
				note_skill_hit()
			cd = maxf(tick_interval, 0.05)
		_hurt_cd[t] = cd


# 这一下打多少：n = 同时穿过的刃数（1 根是基础伤害，每多一根 +multi_bonus）
# ⚠ 再乘本次演出的伤害倍数 —— 濒死放出来的太阳舞翻倍（用户 2026-11-07）
func hit_damage(n: int) -> float:
	if n <= 0:
		return 0.0
	return maxf(blade_damage, 0.0) * (1.0 + maxf(multi_bonus, 0.0) * float(n - 1)) \
		* maxf(_ult_dmg_mult, 1.0)


# 濒死伤害倍数：**另外两个技能也吃**（用户 2026-11-07：
#   「白光伤害翻倍怎么没在其他两个技能上体现」）。
#   太阳舞那边用 `_ult_dmg_mult`（释放那一刻的快照，一段固定演出）；
#   光矢 / 彩虹是瞬间结算的，直接按【这一刻】的血量现算，跟它们的纯光特效同一个口径。
func lowhp_dmg_mult() -> float:
	return maxf(ult_lowhp_dmg, 1.0) if is_enraged_low() else 1.0


# 数「有几根刃正压在这个点上」。
# ⚠ 判据跟 shader 画的一致：同一组里每条刃都要单独算一次，
#   因为三组叠在一起时是真的有三根刃穿过去。
func _blades_on(ang: float, r_px: float, tr: float, len_px: float, gap_px: float,
		skip_gap: bool = false) -> int:
	var rays: int = maxi(int(round(blade_rays)), 1)
	var seg: float = TAU / float(rays)
	var rn: float = r_px / maxf(len_px, 0.001)
	var hw: float = _fx.half_width_at(rn)
	var n := 0
	for i in range(_fx.playing_sets()):
		if _fx.current_alpha(i) < 0.45:
			continue
		var eff: float = len_px * _fx.current_len(i)
		if eff <= 8.0:
			continue
		if r_px > eff + tr:            # 超出这一组当前的刃长
			continue
		# ⚠⚠ 2026-11-26：海皇的戟【豁免】根部留白区。
		#   戟的假目标是挂在被钉住的人（也就是女皇自己）身上的：戟身离女皇只有
		#   三四十像素，而刃的根部留白是「刃长 × root_gap」（默认 0.34，
		#   刃长一千多像素 → 留白将近四百像素）。于是戟永远落在留白里，
		#   太阳舞一道刃都扫不到它 —— 用户报的「太阳舞打不到三叉戟」就是这个。
		#   物理上说得通：戟是插在对方身体里的，刃从核心往外扫，当然会掠过那儿。
		if not skip_gap and r_px < gap_px - tr:   # 在根部让位区里，那儿没画刃
			continue
		var spin_i: float = _fx.current_spin() + _fx.current_offset(i)
		for k in rays:
			# ⚠ 必须按【每一条刃自己的角度】算差角，不能先 mod 成一个扇区再数次数
			#   （fposmod(x, seg) 对每个 k 都是同一个值，会把「最近那条刃」数 rays 遍）
			var da: float = wrapf(ang - (spin_i + seg * float(k)), -PI, PI)
			if cos(da) <= 0.0:
				continue                      # 在这条刃的背后，不算穿过
			if absf(r_px * sin(da)) <= hw + tr:   # 垂线距离：等宽刀锋的判法
				n += 1
	return n


# ═══════════════════════════════════════════════════════════════
#  外观
# ═══════════════════════════════════════════════════════════════

func has_custom_body() -> bool:
	return true


# 本体 + 外圈光晕两张径向渐变贴图。只造一次。
# ⚠ 用 GradientTexture2D 而不是自己逐像素写 Image：C++ 那边生成，
#   不占 GDScript 的循环时间；而且径向插值天然平滑，没有色阶断层
func _ensure_tex() -> void:
	if _body_tex != null:
		return

	var gb := Gradient.new()
	gb.offsets = PackedFloat32Array([0.00, 0.30, 0.55, 0.75, 0.88, 0.955, 1.00])
	gb.colors = PackedColorArray([
		Color(1.00, 0.99, 0.96, 1.00),     # 白心
		Color(1.00, 0.955, 0.855, 1.00),   # 淡金
		Color(1.00, 0.885, 0.775, 1.00),   # 暖粉
		Color(0.985, 0.795, 0.800, 1.00),  # 粉
		Color(0.885, 0.635, 0.865, 1.00),  # 玫紫
		Color(0.690, 0.420, 0.820, 1.00),  # 深玫紫（球边）
		Color(0.560, 0.300, 0.720, 0.00),  # 边缘软掉，四角不露方块
	])
	var tb := GradientTexture2D.new()
	tb.gradient = gb
	tb.fill = GradientTexture2D.FILL_RADIAL
	tb.fill_from = Vector2(0.5, 0.5)
	tb.fill_to = Vector2(1.0, 0.5)
	tb.width = 256
	tb.height = 256
	_body_tex = tb

	var gg := Gradient.new()
	gg.offsets = PackedFloat32Array([0.00, 0.35, 0.70, 1.00])
	gg.colors = PackedColorArray([
		Color(1.00, 0.93, 0.74, 0.70),
		Color(1.00, 0.86, 0.62, 0.34),
		Color(0.98, 0.62, 0.76, 0.13),
		Color(0.80, 0.40, 0.70, 0.00),
	])
	var tg := GradientTexture2D.new()
	tg.gradient = gg
	tg.fill = GradientTexture2D.FILL_RADIAL
	tg.fill_from = Vector2(0.5, 0.5)
	tg.fill_to = Vector2(1.0, 0.5)
	tg.width = 256
	tg.height = 256
	_glow_tex = tg


func draw_extra(ci, _font) -> void:
	var r: float = radius
	_ensure_tex()

	# 亮金形态：本体也跟着偏金一点（只是乘个色，不另造贴图）
	var tint: Color = Color(1.0, 0.94, 0.74) if golden > 0.5 else Color(1, 1, 1)

	# ① 外圈光晕：呼吸式明暗
	var pulse: float = 0.82 + 0.18 * sin(_phase * 1.7)
	if _glow_tex != null:
		var gr: float = r * 2.00
		ci.draw_texture_rect(_glow_tex, Rect2(pos - Vector2(gr, gr), Vector2(gr, gr) * 2.0),
			false, Color(1, 1, 1, pulse * (0.85 + 0.5 * _cast_flash)))

	# ② 本体
	if _body_tex != null:
		ci.draw_texture_rect(_body_tex, Rect2(pos - Vector2(r, r), Vector2(r, r) * 2.0), false, tint)
	else:
		ci.draw_circle(pos, r, Color(0.99, 0.90, 0.80, 1.0))

	# ③ 球内一圈「圣环」：极淡的粉金细环，让球面有层次
	ci.draw_arc(pos, r * 0.70, 0.0, TAU, 48, Color(1.0, 0.86, 0.72, 0.16), r * 0.020)

	# ④ 光冠：六道金芒 + 贴着球面的一圈暖白边光
	_draw_crown(ci, r)

	# ⑤ 光尘：绕着飘的小亮点
	for i in MOTES:
		var a: float = _phase * 1.6 + TAU * float(i) / float(MOTES)
		var rr: float = r * (1.26 + 0.16 * sin(_phase * 2.1 + float(i) * 1.7))
		var b: float = 0.55 + 0.45 * sin(_phase * 3.0 + float(i) * 2.3)
		ci.draw_circle(pos + Vector2(cos(a), sin(a)) * rr,
			maxf(r * 0.026 * (0.7 + 0.5 * b), 1.2),
			Color(1.0, 0.93, 0.72, 0.55 * b))

	# ⑥ 收边：一道粉金细线 + 一道玫紫暗线，跟场上别的球区分开
	ci.draw_arc(pos, r - 1.0, 0.0, TAU, 56, Color(1.0, 0.90, 0.66, 0.60), r * 0.026)
	ci.draw_arc(pos, r * 0.955, 0.0, TAU, 56, Color(0.62, 0.34, 0.72, 0.45), r * 0.020)

	# ⑦ 大招能量条：队伍环外面再套一圈，从正上方顺时针涨
	#   ⚠ 队色环在 r+9、宽 8px（占 r+5 ~ r+13），能量条必须推到 r+20 之外才看得清
	var frac: float = ult_ratio()
	if frac > 0.002:
		var er: float = r + 21.0
		var ew: float = maxf(r * 0.050, 2.0)
		ci.draw_arc(pos, er, 0.0, TAU, 64, Color(0.22, 0.17, 0.30, 0.55), ew)
		ci.draw_arc(pos, er, -PI * 0.5, -PI * 0.5 + TAU * frac, 64,
			Color(1.0, 0.90, 0.56, 0.98), ew)
	if frac >= 0.999:
		# 条满了：整圈亮一下，一眼就知道大招好了
		var pl: float = 0.5 + 0.5 * sin(_phase * 6.0)
		ci.draw_arc(pos, r + 21.0, 0.0, TAU, 64,
			Color(1.0, 0.98, 0.80, 0.30 + 0.38 * pl), r * 0.075)

	if _cast_flash > 0.02:
		ci.draw_arc(pos, r + 8.0, 0.0, TAU, 56, Color(1.0, 0.96, 0.82, _cast_flash * 0.75), r * 0.05)
	if flash > 0.02:
		ci.draw_circle(pos, r, Color(1, 1, 1, flash * 0.3))


# ── 光冠：六道从球面射出去的金芒 + 一圈贴面的暖白边光 ────────
#   ⚠ 别画整圈的环：队伍标记本来就在 r+9 套了一圈 8px 的队色环，
#     再画一圈金环会跟它叠成一坨，队色也看不清了。所以只留六道往外射的芒。
#   ⚠ 用【三角形】而不是等宽的 polyline：光刃就该根粗尖细，
#     而且这块画了删、删了画，用描边的版本在 160px 上只会变成六根小棍
func _draw_crown(ci, r: float) -> void:
	var lift: float = _cast_flash * 0.06
	ci.draw_arc(pos, r * 1.02, 0.0, TAU, 56, Color(1.0, 0.94, 0.82, 0.30), r * 0.055)
	for i in CROWN_N:
		var a: float = _phase + TAU * float(i) / float(CROWN_N)
		var d := Vector2(cos(a), sin(a))
		var n := Vector2(-d.y, d.x)
		var b0: Vector2 = pos + d * r * (1.02 + lift)      # 芒的根部
		var tip: Vector2 = pos + d * r * (1.62 + lift * 2.2)
		ci.draw_colored_polygon(PackedVector2Array([
			b0 + n * r * 0.130, b0 - n * r * 0.130, tip]), Color(1.0, 0.78, 0.40, 0.20))
		ci.draw_colored_polygon(PackedVector2Array([
			b0 + n * r * 0.058, b0 - n * r * 0.058, tip]), Color(1.0, 0.95, 0.76, 0.58))
