extends "res://ball_base.gd"
# ═══════════════════════════════════════════════════════════════
#  塔露拉球 —— 火雨 / 火焰护盾 / 太刀反击
#  · 火雨大招：一排排从场地左侧水平向右扫，中间那颗与球同高
#  · 每 3 秒攒一层火焰水晶护盾，每层挨打时吸收 60% 并消耗一层
#  · 挨打立刻无视距离回一刀：球前横着的火焰太刀向下挥砍，
#    伤害来源脚下窜火，即时伤害 + 挂灼烧
#  · 开局蓄力 10 秒才放第一个大，之后每 15 秒一轮
# ═══════════════════════════════════════════════════════════════

const G_FIRE := "火雨"
const G_SHIELD := "护盾"
const G_SLASH := "太刀反击"
const G_BURN := "灼烧"
const G_ATK := "近身斩"
const G_LOOK := "表现"

# 台词语音的音效 key（内容是「我是利剑，也是火焰。」）
# ⚠ 单独拎成常量：自检直接拿它去 main.SFX_KEYS 里查，拼错当场红。
#   2026-11-12 踩过 —— 代码拼 "talulah_line%d"，拼出 talulah_line1，
#   表里只有 talulah_line，查不到就静默跳过，用户听着就是「一直没声音」
const LINE_SFX := "talulah_line"

# ── 火雨
var wave_n_a := 5             # 前段：一排几颗
var wave_gap_a := 2.00        # 前段：每排间隔（秒）
var wave_n_b := 13            # 加压后：一排几颗
var wave_gap_b := 1.30        # 加压后：每排间隔（秒）
var phase2_at := 8.9          # 大招第几秒开始加压
var wave_spacing := 46.0      # 同一排里相邻两颗的纵向间距
var fire_damage := 7.0        # 每颗伤害
var fire_speed := 560.0       # 火球速度 px/s
var fire_range := 1100.0      # 飞多远
var fire_radius := 13.0       # 判定粗细
var burn_add := 1             # 火雨命中挂几层灼烧
var seek_range := 900.0       # 索敌距离

# ── 大招节奏：开局蓄力 prep_len 秒才放第一个，之后每轮「19 秒火雨 + burst_cd 秒冷却」
var prep_len := 10.0          # 开局蓄力几秒
var burst_len := 19.0         # 一次大招持续几秒
var burst_cd := 15.0          # 放完之后歇多久

# ── 护盾（火焰水晶）
#  ⚠ 字段名一律带 sh_ 前缀：基类已经有 shield_charges / shield_scale / shield_max /
#    shield_flash 那一套「次数盾」，这里是一套独立的「层数 + 按比例吸伤」，
#    两者不能混（混合会让宇宙球那套统一护盾的存档和绘制一起坏掉）
var sh_gain := 3.0            # 每几秒攒一层
var sh_max := 6               # 最多攒几层
var sh_cut := 0.60            # 每层挨打时吸收多少（0.6 = 六成）
var sh_radius_k := 1.80       # 盾半径 = 本体半径 × 这个数
# 开局自带几层盾（用户 2026-11-12：「初始进入对局自带三层护盾」）
#   ⚠ 只作用于【开局那一刻】，不影响后面每 sh_gain 秒攒一层的节奏；
#     数值会被 sh_max 夹住，把上限调到 2 层时不会凭空冒出 3 层
var sh_start := 3

# ── 盾碎余波（2026-11-15 用户新增）
#  「盾不是会吸收0.9的伤害吗，加一个：盾吸收后塔露拉获得一个免伤90％持续衰减至0的
#   效果，这个效果持续3秒，期间免伤从90降到零」
#  ⚠ 跟盾本身【不连乘】：盾在的时候已经是 (1 - sh_cut)，sh_cut=0.9 时剩 0.10，
#    再叠一层 0.10 就是 0.01 ≈ 无敌。所以取「更强的那一个」（min），不乘
#  ⚠ 反伤冷却那 1 秒里【照样生效】：那 1 秒盾不挡，正是最需要这层保护的时候
var sh_guard_on := true       # 开关：吸掉一层之后给不给这段免伤
var sh_guard_sec := 3.0       # 免伤持续几秒（这段时间里线性衰减到 0）
var sh_guard_cut := 0.90      # 起手免伤比例（0.9 = 刚开始减九成）

# ── 太刀反击
var slash_dmg := 45.0         # 回一刀的伤害
var slash_burn := 1           # 这一刀挂几层灼烧
# 反击回血：这一刀【真打掉多少血】就回自己多少血（1.0 = 一比一，0 = 关掉）
# ⚠ 只算「带盾弹反」这一刀，近身斩（atk_）不回血 —— 用户 2026-11-12 要的是反击
var slash_heal := 1.0
var slash_len := 2.20         # 刀身长度 = 本体半径 × 这个数
var slash_dist := 2.30        # 刀心离球心多远 = 本体半径 × 这个数
var slash_swing := 0.26       # 挥砍动作时长（秒）
var slash_sori := 0.150        # 刀身弧度：中点偏离弦的比例（0 = 直刀，越大越弯）
var sori_in := true            # 弧度朝内（两头的刀尖 / 刀柄朝球勾回来）；关掉就翻面
# 反伤冷却：两刀反击之间至少隔这么久（秒）。
# 用户 2026-11-12：「反伤盾那个，1秒内只能用一次」——
# ⚠ 只管【还刀】，不管挡：冷却里挨打照样掉层，只是这一下不反
var counter_cd := 1.0

# ── 近身斩：敌人贴近就快速出刀。三种花式（横斩 / V 字斩 / 刺）
#    只有【美术】不同 —— 出伤判定、伤害、间隔全都共用这一套参数
var atk_on := true            # 开关
var atk_range := 160.0        # 触发距离（也是出伤距离）
var atk_cd := 1.50            # 两刀之间隔多久（秒）—— 她攻速偏慢，一刀一刀来
var atk_dmg := 30.0           # 一刀多少伤害
var atk_dur := 0.22           # 出刀时长（秒）—— 起手快，刀像残影扫过去
var atk_burn := 1             # 这一刀挂几层灼烧

# ── 灼烧（火雨命中 + 太刀反击共用这一套）
var burn_dmg := 0.40          # 每层每 0.3 秒掉多少血
var burn_life := 3.0          # 每一层能烧几秒
var burn_cap := 12            # 最多叠几层

# ── 表现
var trail_len := 16           # 拖尾采样点数
var glow_scale := 1.0         # 火光大小
var magma_h := 210.0          # 敌人脚下岩浆柱的高度（px）
var magma_w := 1.70           # 柱身加宽倍数（贴图里火焰只占纹理宽的 ~15%，不加宽就是一根细线）
var fx_on := true
# 佩剑姿态（用户 2026-11-12：「斜别在腰间」）
#   sheath_deg = 倾斜角：0 = 平着横在腰上，越大越竖着往下垂
#   sheath_len_k = 佩剑长度（×半径）。挥砍那一把还是走 slash_len，两者互不影响
var sheath_deg := 32.0
var sheath_len_k := 1.75

# ── 贴图（用户 2026-11-12：球体直接用立绘贴图，别拿代码画脸）
#   res://balls/art/talulah/body.png        球体（正方形、透明圆底，按碰撞圆缩放到直径）
#   res://balls/art/talulah/sword_fire.png  剑根那团火（剑身本身还是代码画的细线）
#   缺任何一个 → 对应部分退回兜底绘制，游戏照跑
const ART_DIR := "res://balls/art/talulah/"
var body_scale := 1.0         # 球体贴图多大（超 1.2 玩家会误判碰撞大小）
var _body_tex: Texture2D = null

var _shots: Array = []        # {"pos","dir","trav","t","trail","seed"}
var _ember: Array = []        # 火星 {"pos","vel","t","life"}
# 敌人脚下的岩浆喷发 {"pos","t","life","seed"}
# ⚠ 一套时间轴（单位：秒，按美术规格 0.92 秒那个循环）：
#   0.00-0.10 起鼓  0.10-0.30 上喷  0.30-0.38 到顶  0.38-0.50 掐灭  0.50-0.92 余烬
var _strikes: Array = []
var _magma_cache := {}        # 贴图缓存 name → Texture2D（null = 查过没有）
var _wave_cd := 0.0
var _target = null
var _pulse := 0.0             # 球身火光脉动
var _burst_t := 0.0           # 大招还剩几秒（>0 = 正在下火雨）
var _burst_elapsed := 0.0     # 本发大招已经下了几秒（用来判断要不要加压）
var _rest_t := 0.0            # 大招冷却还剩几秒
var _prep_t := 0.0            # 开局蓄力还剩几秒
var _overload_played := false # 这一轮大招的「加压提示音」播过没

var _sh_layers := 0           # 现在有几层盾
var _sh_t := 0.0              # 下一层还要攒多久
var _sh_flash := 0.0          # 刚吸掉一层时闪一下
var _counter_busy := false    # 正在回刀（防两个塔露拉互相无限回刀）
var _counter_cd_t := 0.0      # 反伤冷却还剩几秒
var _guard_t := 0.0           # 盾碎余波还剩几秒（免伤从 sh_guard_cut 线性降到 0）

var _slash_t := 0.0           # 挥砍动画进度（1 → 0 倒放）
var _slash_dur := 0.26
var _slash_from := 0.0        # 起手角
var _slash_to := 0.0          # 收刀角
var _slash_c := Vector2.ZERO  # 刀的旋转中心（结算那一刻定下来）
var _slash_face := 0.0        # 朝向敌人的角度

var _atk_t := 0.0             # 近身斩动画进度（1 → 0，0 = 没在出刀）
var _atk_kind := 0            # 0 横斩 / 1 V 字斩 / 2 刺
var _atk_cd_t := 0.0          # 下一刀还要等多久
var _atk_face := 0.0          # 这一刀朝哪（出刀那一刻锁定）
var _atk_done := false        # 这一刀已经结算过伤害了（别一帧一刀）

# 斩击特效：跟刀的动作解耦 —— 刀怎么摆都行，这几条才是玩家眼睛看到的
var _slashes: Array = []      # 斩击波 {"c","a0","a1","t","life","kind"}
var _flash_t := 0.0           # 出刀瞬间球心的白热闪光


func _init() -> void:
	display_name = "塔露拉球"
	color = Color("#8e2b1f")
	radius = 42.0
	hp = 240.0
	max_hp = 240.0
	mass = 62.0
	travel_speed = 285.0
	contact_damage = 0.0
	# 贴图在 _init 里就 load 一次：等到 _draw 再 load，第一帧会卡一下
	_body_tex = _load_art("body.png")


func _load_art(nm: String) -> Texture2D:
	var p: String = ART_DIR + nm
	if not ResourceLoader.exists(p):
		return null
	return load(p) as Texture2D


func on_spawn() -> void:
	_shots.clear()
	_ember.clear()
	_strikes.clear()
	_wave_cd = 0.0
	_target = null
	_pulse = 0.0
	_burst_t = 0.0
	_burst_elapsed = 0.0
	_rest_t = 0.0
	_prep_t = maxf(prep_len, 0.0)
	_overload_played = false
	_sh_layers = clampi(int(round(sh_start)), 0, maxi(1, int(sh_max)))
	_sh_t = 0.0                   # 计时从 0 起：第 4 层还是老老实实等 sh_gain 秒
	_sh_flash = 0.0
	_counter_busy = false
	_counter_cd_t = 0.0
	_guard_t = 0.0                # 新一局不带上一局的余波
	_slash_t = 0.0
	_slash_c = Vector2.ZERO
	_slash_face = 0.0
	_atk_t = 0.0
	_atk_kind = 0
	_atk_cd_t = 0.0
	_atk_face = 0.0
	_atk_done = false
	_slashes.clear()
	_flash_t = 0.0


func on_battle_reset() -> void:
	on_spawn()


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "prep_len", "label": "★ 开局蓄力（秒）", "type": "num", "min": 0.0, "max": 40.0, "step": 0.5, "group": G_FIRE},
		{"key": "burst_len", "label": "★ 大招持续（秒）", "type": "num", "min": 1.0, "max": 40.0, "step": 0.5, "group": G_FIRE},
		{"key": "burst_cd", "label": "★ 大招冷却（秒）", "type": "num", "min": 0.0, "max": 90.0, "step": 1.0, "group": G_FIRE},
		{"key": "phase2_at", "label": "★ 第几秒加压", "type": "num", "min": 0.5, "max": 38.0, "step": 0.1, "group": G_FIRE},
		{"key": "wave_n_a", "label": "前段一排几颗", "type": "num", "min": 1.0, "max": 24.0, "step": 1.0, "group": G_FIRE},
		{"key": "wave_gap_a", "label": "前段排间隔（秒）", "type": "num", "min": 0.2, "max": 8.0, "step": 0.05, "group": G_FIRE},
		{"key": "wave_n_b", "label": "★ 加压后一排几颗", "type": "num", "min": 1.0, "max": 40.0, "step": 1.0, "group": G_FIRE},
		{"key": "wave_gap_b", "label": "★ 加压后排间隔（秒）", "type": "num", "min": 0.2, "max": 8.0, "step": 0.05, "group": G_FIRE},
		{"key": "wave_spacing", "label": "火球纵向间距", "type": "num", "min": 8.0, "max": 120.0, "step": 1.0, "group": G_FIRE},
		{"key": "fire_damage", "label": "★ 每颗伤害", "type": "num", "min": 0.0, "max": 120.0, "step": 0.5, "group": G_FIRE},
		{"key": "fire_speed", "label": "火球速度", "type": "num", "min": 80.0, "max": 3000.0, "step": 20.0, "group": G_FIRE},
		{"key": "fire_range", "label": "射程", "type": "num", "min": 80.0, "max": 2200.0, "step": 20.0, "group": G_FIRE},
		{"key": "fire_radius", "label": "火球粗细", "type": "num", "min": 2.0, "max": 40.0, "step": 1.0, "group": G_FIRE},
		{"key": "seek_range", "label": "索敌距离", "type": "num", "min": 60.0, "max": 2400.0, "step": 20.0, "group": G_FIRE},

		{"key": "sh_gain", "label": "★ 每几秒攒一层", "type": "num", "min": 0.2, "max": 20.0, "step": 0.1, "group": G_SHIELD},
		{"key": "sh_max", "label": "★ 最多几层", "type": "num", "min": 1.0, "max": 20.0, "step": 1.0, "group": G_SHIELD},
		{"key": "sh_start", "label": "★ 开局自带几层", "type": "num", "min": 0.0, "max": 20.0, "step": 1.0, "group": G_SHIELD},
		{"key": "sh_cut", "label": "★ 每层吸收比例", "type": "num", "min": 0.0, "max": 0.95, "step": 0.05, "group": G_SHIELD},
		{"key": "sh_radius_k", "label": "盾半径倍数", "type": "num", "min": 1.05, "max": 3.0, "step": 0.01, "group": G_SHIELD},
		{"key": "sh_guard_on", "label": "★ 吸掉一层后进入免伤余波", "type": "bool", "group": G_SHIELD},
		{"key": "sh_guard_cut", "label": "★ 余波起手免伤比例", "type": "num", "min": 0.0, "max": 0.95, "step": 0.05, "group": G_SHIELD},
		{"key": "sh_guard_sec", "label": "★ 余波持续几秒（线性降到 0）", "type": "num", "min": 0.2, "max": 12.0, "step": 0.1, "group": G_SHIELD},

		{"key": "slash_dmg", "label": "★ 回一刀伤害", "type": "num", "min": 0.0, "max": 400.0, "step": 1.0, "group": G_SLASH},
		{"key": "slash_burn", "label": "这一刀挂几层灼烧", "type": "num", "min": 0.0, "max": 10.0, "step": 1.0, "group": G_SLASH},
		{"key": "slash_heal", "label": "★ 反击回血比例（打掉多少回多少）", "type": "num", "min": 0.0, "max": 3.0, "step": 0.05, "group": G_SLASH},
		{"key": "counter_cd", "label": "★ 反伤冷却（秒，1 = 一秒一刀）", "type": "num", "min": 0.2, "max": 6.0, "step": 0.1, "group": G_SLASH},
		{"key": "slash_len", "label": "刀身长度（倍半径）", "type": "num", "min": 0.6, "max": 5.0, "step": 0.05, "group": G_SLASH},
		{"key": "slash_sori", "label": "★ 刀身弧度（0=直刀）", "type": "num", "min": 0.0, "max": 0.40, "step": 0.01, "group": G_SLASH},
		{"key": "sori_in", "label": "弧度朝内（关=翻面）", "type": "bool", "group": G_SLASH},
		{"key": "slash_dist", "label": "刀离球多远（倍半径）", "type": "num", "min": 1.05, "max": 4.0, "step": 0.05, "group": G_SLASH},
		{"key": "slash_swing", "label": "挥砍时长（秒）", "type": "num", "min": 0.08, "max": 1.0, "step": 0.02, "group": G_SLASH},
		{"key": "magma_h", "label": "★ 敌人脚下岩浆柱高度", "type": "num", "min": 60.0, "max": 600.0, "step": 10.0, "group": G_SLASH},
		{"key": "magma_w", "label": "岩浆柱粗细倍数", "type": "num", "min": 0.4, "max": 4.0, "step": 0.05, "group": G_SLASH},

		{"key": "atk_on", "label": "★ 近身自动出刀", "type": "bool", "group": G_ATK},
		{"key": "atk_range", "label": "★ 触发距离（球心距，太小会按贴脸算）", "type": "num", "min": 40.0, "max": 600.0, "step": 10.0, "group": G_ATK},
		{"key": "atk_cd", "label": "★ 两刀间隔（秒）", "type": "num", "min": 0.15, "max": 6.0, "step": 0.05, "group": G_ATK},
		{"key": "atk_dmg", "label": "★ 一刀伤害（三种花式一样）", "type": "num", "min": 0.0, "max": 400.0, "step": 1.0, "group": G_ATK},
		{"key": "atk_dur", "label": "出刀时长（秒，越小越快）", "type": "num", "min": 0.06, "max": 0.60, "step": 0.01, "group": G_ATK},
		{"key": "atk_burn", "label": "这一刀挂几层灼烧", "type": "num", "min": 0.0, "max": 10.0, "step": 1.0, "group": G_ATK},

		{"key": "burn_add", "label": "火雨命中挂几层", "type": "num", "min": 0.0, "max": 10.0, "step": 1.0, "group": G_BURN},
		{"key": "burn_dmg", "label": "★ 每层每跳伤害", "type": "num", "min": 0.0, "max": 40.0, "step": 0.05, "group": G_BURN},
		{"key": "burn_cap", "label": "★ 灼烧层数上限", "type": "num", "min": 1.0, "max": 99.0, "step": 1.0, "group": G_BURN},
		{"key": "burn_life", "label": "每层烧几秒", "type": "num", "min": 0.5, "max": 20.0, "step": 0.1, "group": G_BURN},

		{"key": "glow_scale", "label": "火光大小", "type": "num", "min": 0.3, "max": 3.0, "step": 0.05, "group": G_LOOK},
		{"key": "trail_len", "label": "拖尾长度", "type": "num", "min": 0.0, "max": 30.0, "step": 1.0, "group": G_LOOK},
		{"key": "fx_on", "label": "火光 / 拖尾 / 火星", "type": "bool", "group": G_LOOK},
		{"key": "sheath_deg", "label": "佩剑倾斜角（度）", "type": "num", "min": 0.0, "max": 70.0, "step": 1.0, "group": G_LOOK},
		{"key": "sheath_len_k", "label": "佩剑长度（倍半径）", "type": "num", "min": 1.0, "max": 4.0, "step": 0.05, "group": G_LOOK},
		{"key": "body_scale", "label": "球体贴图大小", "type": "num", "min": 0.6, "max": 1.6, "step": 0.02, "group": G_LOOK},
	])
	return d


func _play_sfx(key: String, vol_db: float, pitch: float = 1.0) -> void:
	if world != null and world.has_method("play_sfx"):
		world.play_sfx(key, pos, vol_db, pitch)


# 台词走 main 的独立通道：火雨一排十几颗火球，命中音效一密集就会把
# 音效池占满，台词播到一半被顶掉 —— 听感就是「后半句被吃了」。台词必须让路
func _play_voice(key: String, vol_db: float = 0.0) -> void:
	if world != null and world.has_method("play_voice"):
		world.play_voice(key, vol_db)


# ═══════════════════════════════════════════════════════════════
#  每帧
# ═══════════════════════════════════════════════════════════════
func update(dt: float) -> void:
	super.update(dt)
	_pulse += dt
	_sh_flash = maxf(0.0, _sh_flash - dt * 4.0)
	_counter_cd_t = maxf(0.0, _counter_cd_t - dt)
	_guard_t = maxf(0.0, _guard_t - dt)
	_update_shots(dt)
	_tick_ember(dt)
	_tick_strikes(dt)
	_tick_slashes(dt)
	if _slash_t > 0.0:
		_slash_t = maxf(0.0, _slash_t - dt / maxf(_slash_dur, 0.05))
	if not alive:
		return

	# ── 护盾：每 sh_gain 秒攒一层，攒到 sh_max 就停。
	#   用 while 而不是 if：把 sh_gain 调到 0.2 时一帧要补好几层
	# ⚠⚠ 满层时【连计时器一起停】：以前 _sh_t 在满层时还在一直涨
	#   （实测满层放 10 秒能涨到 13 秒），结果打掉一层下一帧就补回来 ——
	#   等于满层状态下盾根本打不干。用户 2026-11-15：「修掉，满层就停表」
	var cap: int = maxi(1, int(sh_max))
	if _sh_layers < cap:
		_sh_t += dt
		var guard: int = 0
		while _sh_t >= maxf(sh_gain, 0.05) and _sh_layers < cap and guard < 40:
			_sh_t -= maxf(sh_gain, 0.05)
			_sh_layers += 1
			_sh_flash = 1.0
			guard += 1

	_target = _pick_target()

	# ── 近身斩：跟大招状态机【互不干扰】。放在蓄力 / 冷却的提前 return 之前，
	#    否则开局蓄力 10 秒里敌人贴脸了她也一刀不出
	if captured_by == null:
		_update_melee(dt)

	# ── 开局蓄力：prep_len 秒之内不放第一个大
	if _prep_t > 0.0:
		_prep_t = maxf(0.0, _prep_t - dt)
		return

	# ── 大招状态机：开 → 连下 burst_len 秒 → 歇 burst_cd 秒 → 再开
	if _burst_t > 0.0:
		# 大招途中被封技，当场收招（不能"人被封了火还照下"）
		if skill_blocked():
			_burst_t = 0.0
			_burst_elapsed = 0.0
			_rest_t = maxf(burst_cd, 0.0)
			return
		_burst_t = maxf(0.0, _burst_t - dt)
		_burst_elapsed += dt
		# ── 加压提示音：到 phase2_at 那一刻响一次（用户：加压状态发生同时播放）
		if not _overload_played and _burst_elapsed >= phase2_at:
			_overload_played = true
			_play_sfx("talulah_overload", -2.0)
		if _burst_t <= 0.0:
			# 收招：场上剩的火球飞完就飞完，不再补新的
			_rest_t = maxf(burst_cd, 0.0)
			return
	else:
		if _rest_t > 0.0:
			_rest_t = maxf(0.0, _rest_t - dt)
			return
		if skill_blocked() or captured_by != null or _target == null:
			return
		_start_burst()

	# 大招中：按间隔一排排地铺
	_wave_cd -= dt * rate_mult()
	if _wave_cd > 0.0:
		return
	_fire_wave()


func _start_burst() -> void:
	_burst_t = maxf(burst_len, 0.5)
	_burst_elapsed = 0.0
	_wave_cd = 0.0
	note_skill_cast()
	# 用户要求：施法动作和这个音效【同一帧一起出来】，所以就在开大这一下播。
	# 素材已经从 5.46 秒的录屏里裁掉了开头 0.13 秒静音，起手就是声音本体
	_play_sfx("talulah_cast", 0.0)
	# 台词「我是利剑，也是火焰。」—— 跟火雨同一帧念，压在 cast 底下 -2dB，
	# 不然人声打架。走独立通道（play_voice），不会被火球命中音效顶掉
	_play_voice(LINE_SFX, -2.0)
	_overload_played = false


# ═══════════════════════════════════════════════════════════════
#  近身斩：敌人贴近就出一刀，横斩 / V 字斩 / 刺 随机挑一种
#  · 一次战斗动作只有【一刀】，不是连段；两刀之间隔 atk_cd 秒
#  · 三种花式【只有美术不同】：出伤距离、伤害、间隔、灼烧全都共用一套参数
# ═══════════════════════════════════════════════════════════════
# 近身斩的真实距离阈值
# ⚠⚠ 球心距的物理下限就是「两个半径之和」，再近也不可能。
#   atk_range 判的是【球心距】，面板 min 却是 40 —— 一旦被调到 40~100 这种值，
#   阈值比两球半径和（92+50=142）还小，这一刀就【一刀都出不来】。
#   用户 2026-11-12 报的「莫名其妙不会近身斩」就是它：存档里 atk_range = 50。
#   所以取「参数值」和「贴住 + 12px」里大的那个，参数再小也不会把刀彻底关死
func _melee_reach() -> float:
	var both: float = radius
	if _target != null:
		both += _target.hit_radius()
	return maxf(atk_range, both + 12.0)


func _update_melee(dt: float) -> void:
	if _atk_cd_t > 0.0:
		_atk_cd_t = maxf(0.0, _atk_cd_t - dt)

	if _atk_t > 0.0:
		var before: float = _atk_t
		_atk_t = maxf(0.0, _atk_t - dt / maxf(atk_dur, 0.06))
		# 出伤在进度 0.58 那一瞬，且一刀只结算一次
		if not _atk_done and before > 0.58 and _atk_t <= 0.58:
			_atk_done = true
			_melee_hit()
		return

	if not atk_on or _atk_cd_t > 0.0:
		return
	# 回刀（太刀反击）正在演，先让那一下画完，别两把刀抢同一个位置
	if _slash_t > 0.0:
		return
	if _target == null or skill_blocked():
		return
	if pos.distance_to(_target.pos) > _melee_reach():
		return
	_start_melee()


func _start_melee() -> void:
	_atk_kind = randi() % 3
	_atk_t = 1.0
	_atk_done = false
	_atk_face = (_target.pos - pos).angle() if _target != null else _slash_face
	_atk_cd_t = maxf(atk_cd, 0.05)
	note_skill_cast()
	_spawn_slash_fx()
	# 近身斩音效：跟出刀同一帧，三种花式共用一个（用户只给了这一段素材）
	_play_sfx("talulah_slash", -6.0, randf_range(0.96, 1.06))


# ═══════════════════════════════════════════════════════════════
#  斩击特效：三层辉光的斩击波 + 迸射火星 + 地面灼痕 + 球心白热闪
#  ⚠ 用户 2026-11-12 明确：「刀动不动无所谓，我要的是特效」——
#    所以别只在 _draw_melee 里摆刀，特效要单独一套、活得比刀久
# ═══════════════════════════════════════════════════════════════
func _spawn_slash_fx() -> void:
	var face: float = _atk_face
	var R: float = radius * clampf(slash_dist, 1.05, 4.0)
	var life: float = maxf(atk_dur, 0.12) * 1.7
	_flash_t = 1.0

	var spans: Array = []          # [ [a0, a1, 延迟倍率], ... ]
	if _atk_kind == 2:
		_slashes.append({"c": pos, "a0": face, "a1": face, "t": 0.0,
			"life": life, "kind": 2})
		spans = [[face, face, 1.0]]
	elif _atk_kind == 0:
		_slashes.append({"c": pos, "a0": face - 1.20, "a1": face + 1.20, "t": 0.0,
			"life": life, "kind": 0})
		spans = [[face - 1.20, face + 1.20, 1.0]]
	else:
		_slashes.append({"c": pos, "a0": face + 1.05, "a1": face + 0.16, "t": 0.0,
			"life": life, "kind": 0})
		_slashes.append({"c": pos, "a0": face - 1.05, "a1": face - 0.16, "t": 0.0,
			"life": life * 1.4, "kind": 0})
		spans = [[face + 1.05, face + 0.16, 1.0], [face - 1.05, face - 0.16, 1.0]]

	# 火星：沿着刀扫过的那条弧撒一串，往外飞
	for sp in spans:
		var a0: float = float(sp[0])
		var a1: float = float(sp[1])
		for i in 22:
			var u: float = float(i) / 21.0
			var a: float = lerp(a0, a1, u)
			var dp: Vector2 = Vector2.from_angle(a)
			var p: Vector2 = pos + dp * R * randf_range(0.78, 1.12)
			_ember.append({
				"pos": p,
				"vel": dp * randf_range(70.0, 300.0)
					+ Vector2(randf_range(-80.0, 80.0), randf_range(-90.0, 30.0)),
				"t": 0.0, "life": randf_range(0.18, 0.48),
			})

	# 地面灼痕：刀收尾的那一头烧起来
	var tail_a: float = lerp(float(spans[0][0]), float(spans[0][1]), 0.88)
	var gp: Vector2 = pos + Vector2.from_angle(tail_a) * R
	# 近身斩收尾：还是老的火焰（kind 0），用户明确要求这里不许换成岩浆
	_strikes.append({"pos": gp, "t": 0.0, "life": 0.45, "kind": 0})


func _tick_slashes(dt: float) -> void:
	_flash_t = maxf(0.0, _flash_t - dt * 6.5)
	if _slashes.is_empty():
		return
	var keep: Array = []
	for s in _slashes:
		s["t"] = float(s["t"]) + dt
		if float(s["t"]) < float(s["life"]):
			keep.append(s)
	_slashes = keep


# 一条弧形色带：内半径 → 外半径，沿 a0→a1 扫过去（不经过圆心，是"月牙"不是"扇形"）
# taper > 0 时两头收细、中间最厚 —— 才像一刀劈出来的弧，而不是一个圆环
func _draw_crescent(ci: CanvasItem, a0: float, a1: float, r_in: float, r_out: float,
		col: Color, taper := 0.0) -> void:
	var n: int = 26
	var mid: float = (r_in + r_out) * 0.5
	var half: float = (r_out - r_in) * 0.5
	var pts := PackedVector2Array()
	for i in n + 1:
		var u: float = float(i) / float(n)
		var k: float = lerp(1.0, 0.16 + 0.84 * sin(PI * u), clampf(taper, 0.0, 1.0))
		pts.append(pos + Vector2.from_angle(lerp(a0, a1, u)) * (mid + half * k))
	for i in range(n, -1, -1):
		var u: float = float(i) / float(n)
		var k: float = lerp(1.0, 0.16 + 0.84 * sin(PI * u), clampf(taper, 0.0, 1.0))
		pts.append(pos + Vector2.from_angle(lerp(a0, a1, u)) * (mid - half * k))
	ci.draw_colored_polygon(pts, col)


func _draw_slash_fx(ci: CanvasItem) -> void:
	if not fx_on:
		return
	if _flash_t > 0.0:
		var fl: float = _flash_t
		ci.draw_circle(pos, radius * (1.6 + 1.0 * (1.0 - fl)),
			Color(1.0, 0.55, 0.14, 0.30 * fl))
		ci.draw_circle(pos, radius * 0.95, Color(1.0, 0.94, 0.74, 0.55 * fl))

	var R: float = radius * clampf(slash_dist, 1.05, 4.0)
	for s in _slashes:
		var t: float = float(s["t"])
		var p: float = clampf(t / maxf(float(s["life"]), 0.001), 0.0, 1.0)
		var a0: float = float(s["a0"])
		var a1: float = float(s["a1"])
		var grow: float = 1.0 - pow(1.0 - p, 2.6)      # 起手快、后面拖
		var fade: float = pow(1.0 - p, 0.80)
		var rr: float = R * lerp(0.96, 1.62, grow)     # 往外扩

		if int(s["kind"]) == 2:
			# 刺：一道笔直的火线往外捅，越捅越细
			var dv: Vector2 = Vector2.from_angle(a0)
			var len2: float = R * lerp(1.1, 2.1, grow)
			var q0: Vector2 = pos + dv * (R * 0.45)
			var q1: Vector2 = q0 + dv * len2
			var wd: float = (14.0 * fade + 3.0)
			ci.draw_line(q0, q1, Color(1.0, 0.40, 0.05, 0.50 * fade), wd * 2.1)
			ci.draw_line(q0, q1, Color(1.0, 0.70, 0.24, 0.72 * fade), wd)
			ci.draw_line(q0, q1, Color(1.0, 0.99, 0.92, 0.95 * fade), 2.6)
			continue

		var th: float = R * lerp(0.20, 0.05, grow)     # 越来越薄
		# 三层：外橙光 / 中亮橙 / 芯白热 —— 芯一定要够白，不然整条读成一根铜条
		_draw_crescent(ci, a0, a1, rr - th, rr + th, Color(1.0, 0.42, 0.06, 0.55 * fade), 1.0)
		_draw_crescent(ci, a0, a1, rr - th * 0.60, rr + th * 0.60,
			Color(1.0, 0.78, 0.34, 0.85 * fade), 1.0)
		_draw_crescent(ci, a0, a1, rr - th * 0.20, rr + th * 0.20,
			Color(1.0, 1.0, 0.96, minf(1.0, fade + 0.15)), 1.0)


func _melee_hit() -> void:
	if _target == null or world == null:
		return
	if _target.is_gone() or not _target.alive:
		return
	# 三种花式同一个距离判定：出刀那一刻贴脸了，这一刀就算打中
	if pos.distance_to(_target.pos) > _melee_reach() * 1.20:
		return
	if world.has_method("damage") and world.damage(_target, maxf(atk_dmg, 0.0), self):
		note_skill_hit()
	if int(atk_burn) > 0 and _target.has_method("add_burn"):
		_target.add_burn(int(atk_burn), burn_dmg, burn_life, self, int(burn_cap))


# 最近的敌人（毛猴也算），带一点「已经在打的人别轻易换」的粘性
func _pick_target():
	if world == null:
		return null
	var best = null
	var best_d := seek_range
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		var d: float = pos.distance_to(b.pos)
		if d < best_d:
			best_d = d
			best = b
	return best


# 现在这一排该放几颗、隔多久放下一排
func _phase() -> Array:
	if _burst_elapsed >= phase2_at:
		return [maxi(1, int(wave_n_b)), maxf(wave_gap_b, 0.05)]
	return [maxi(1, int(wave_n_a)), maxf(wave_gap_a, 0.05)]


# ⚠ 火雨是【永远水平从左往右】扫过去的，不朝目标飞：
#   · 方向恒为 Vector2.RIGHT，跟敌人在哪、球在哪都无关
#   · 整排从场地左边缘出发，纵向按 wave_spacing 排开
#   · 排的纵向中心 = 塔露拉此刻的高度 —— 所以正中间那颗和球永远齐平
func _fire_wave() -> void:
	var ph: Array = _phase()
	_wave_cd = float(ph[1])
	var n: int = int(ph[0])
	var gap: float = wave_spacing
	var d := Vector2.RIGHT

	var x0: float = 6.0
	if world != null:
		x0 = world.ARENA.position.x + 6.0
	var cy: float = pos.y

	for i in n:
		var off: float = (float(i) - float(n - 1) * 0.5) * gap
		var p := Vector2(x0, cy + off)
		# 排太宽时会有一部分落在场地外，那几颗直接不放（放出去也是立刻被删）
		if world != null and not world.ARENA.has_point(p):
			continue
		_shots.append({
			"pos": p,
			"dir": d,
			"trav": 0.0,
			"t": 0.0,
			"trail": [],
			"seed": randf() * 12.0,
		})
	note_skill_cast()
	# ⚠ 这里【不】播火雨音效：整段大招只在 _start_burst 里播一次


func _update_shots(dt: float) -> void:
	var keep: Array = []
	for s in _shots:
		s["t"] = float(s["t"]) + dt
		var speed: float = maxf(fire_speed, 1.0)
		var thick: float = maxf(fire_radius, 1.0)
		# 一帧走太远就分段走，否则高速时会穿过敌人
		var seg_n: int = maxi(1, int(ceil(speed * dt / maxf(thick, 2.0))))
		var step: float = speed * dt / float(seg_n)
		var hit = null
		var done := false
		for _k in seg_n:
			var prev: Vector2 = s["pos"]
			s["pos"] += s["dir"] * step
			s["trav"] += step

			# 屏障（法战球的墙）拦下来就地烧掉
			if world != null and world.has_method("barrier_block"):
				if world.barrier_block(prev, s["pos"]) != null:
					_burst(prev)
					done = true
					break

			# 场地边界
			if world != null and not world.ARENA.has_point(s["pos"]):
				done = true
				break

			hit = _hit_at(s["pos"], thick)
			if hit != null:
				done = true
				break

			if float(s["trav"]) >= fire_range:
				done = true
				break

		# 拖尾采样
		if not done and fx_on and trail_len > 0:
			var tr: Array = s["trail"]
			tr.append(s["pos"])
			while tr.size() > int(trail_len):
				tr.pop_front()

		if hit != null:
			if world.damage(hit, maxf(fire_damage, 0.0), self):
				note_skill_hit()
			if int(burn_add) > 0 and hit.has_method("add_burn"):
				hit.add_burn(int(burn_add), burn_dmg, burn_life, self, int(burn_cap))
			_burst(hit.pos)
			# 命中爆炸声：用户要求【每颗火球各自独立触发】，撞到就立刻响，不节流。
			# ⚠ 一排 13 颗可能同帧命中，所以给一点点随机变调，避免叠成一只大喇叭；
			#   同时 main 的音效池要够大（SFX_VOICES），否则会互相顶掉
			_play_sfx("talulah_hit", -10.0, randf_range(0.92, 1.08))
		if not done:
			keep.append(s)
	_shots = keep


func _hit_at(at: Vector2, thick: float):
	if world == null:
		return null
	var r: float = maxf(thick, 1.0)
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		if at.distance_to(b.pos) <= b.hit_radius() + r:
			return b
	return null


# 命中/撞墙炸开一圈火星
func _burst(at: Vector2) -> void:
	if not fx_on:
		return
	for _i in 9:
		var a: float = randf() * TAU
		var sp: float = randf_range(60.0, 260.0)
		_ember.append({
			"pos": at, "vel": Vector2(cos(a), sin(a)) * sp,
			"t": 0.0, "life": randf_range(0.20, 0.46),
		})


func _tick_ember(dt: float) -> void:
	if _ember.is_empty():
		return
	var keep: Array = []
	for e in _ember:
		e["t"] = float(e["t"]) + dt
		if float(e["t"]) >= float(e["life"]):
			continue
		e["vel"] = Vector2(e["vel"]) * (1.0 - dt * 2.2)
		e["pos"] = Vector2(e["pos"]) + Vector2(e["vel"]) * dt
		keep.append(e)
	_ember = keep


func _tick_strikes(dt: float) -> void:
	if _strikes.is_empty():
		return
	var keep: Array = []
	for s in _strikes:
		s["t"] = float(s["t"]) + dt
		if float(s["t"]) < float(s["life"]):
			keep.append(s)
	_strikes = keep


# ═══════════════════════════════════════════════════════════════
#  护盾：层数 → 按比例吸伤
# ═══════════════════════════════════════════════════════════════
# ⚠ 这里【不】复用基类的 shield_charges（那是「整下吞掉、按次数」的宇宙球护盾）。
#   塔露拉要的是「按比例吸、每吸一次掉一层」，语义不同，混用会把宇宙球那套
#   统一护盾的绘制和存档一起带坏，所以自己开一套 _sh_layers。

# 有层就算有盾（基类 draw_shield 靠它判断，本球自己覆盖了绘制，这里只为语义一致）
# ⚠ 余波期间也返回 true：main._draw_world 只对 shield_up() 的球调 draw_shield，
#   只有这一条路能在「只在战场显示」的前提下把余波光环画出来（见 draw_extra 的注释）。
#   外层口径是「有没有东西要画」，不是「还有没有层」
func shield_up() -> bool:
	return _sh_layers > 0 or _guard_t > 0.0


# ⚠⚠ main 会在画完球体和队伍标记之后，对每个「有盾」的球统一调 b.draw_shield(self)。
#   基类那套是【蓝白六边形玻璃】，会①整个铺在球面上挡脸 ②叠在火红盾上变成一层
#   灰紫膜（2026-11-12 出图看到脸上一层蓝网格就是这么来的）。
#   所以覆写成火红盾，把基类那套顶掉。
#   ⚠ 盾必须画在这里、不能画在 draw_extra 里：draw_extra 图标路径也会走
#     （main._draw_ball_icon），而图鉴/球库的图标会复用名单里的真实实例，
#     打完一局后那颗球 world 还在、_sh_layers 还有剩 → 图标上冒出一圈盾。
#     draw_shield 只有 main._draw_world 会调，天然"只在战场显示"。
func draw_shield(ci) -> void:
	_draw_shield_fire(ci)      # 有层才画，没层自己 return
	_draw_guard_aura(ci)       # 盾碎余波：没层也照样画（靠它活过那 3 秒）


# 盾碎余波：一圈金色护体光，随剩余时间一起收缩、变淡
#   画在正圆上（跟火盾同一条规矩：半径不抖，只动亮度），免得轮廓坑坑洼洼
func _draw_guard_aura(ci: CanvasItem) -> void:
	if _guard_t <= 0.0:
		return
	var k: float = clampf(_guard_t / maxf(sh_guard_sec, 0.01), 0.0, 1.0)   # 1 → 0
	var a: float = 0.34 + 0.66 * k
	# 半径跟着免伤一起收：起手最外面，结束时收回贴身
	# ⚠ 必须比火盾（sh_radius_k 默认 1.80）明显靠外：两者同时存在是常态
	#   （开局 3 层盾，吸掉一层之后还有层），贴一起就变成「红盾描了道金边」，
	#   看着像同一个东西坏了。满值时给到 2.5 倍，跟她自己的盾拉开一圈
	var rr: float = radius * (1.95 + 0.55 * k) + sin(_pulse * 5.4) * 1.8
	var gold := Color(1.0, 0.80, 0.32)

	# ① 里面一层淡金雾：球周围「亮」起来，但别浓到挡脸
	ci.draw_circle(pos, rr, Color(gold.r, gold.g, gold.b, 0.040 + 0.055 * k))

	# ② 主环：宽底 + 亮芯（两条，都锁在正圆上）
	ci.draw_arc(pos, rr, 0.0, TAU, 72, Color(gold.r, gold.g, gold.b, 0.50 * a), 7.0)
	ci.draw_arc(pos, rr, 0.0, TAU, 72, Color(1.0, 0.94, 0.74, 0.70 * a), 2.6)
	# ③ 外面再套一圈更淡更大的：把「护体范围」撑开，不然只是球皮上的一道描边
	ci.draw_arc(pos, rr * 1.14, 0.0, TAU, 72, Color(gold.r, gold.g, gold.b, 0.22 * a), 1.8)

	# ④ 绕圈跑的亮弧：只改 alpha，不动半径
	for i in 8:
		var wv: float = sin(_pulse * 3.6 - float(i) * 0.86) * 0.5 + 0.5
		if wv < 0.24:
			continue
		var a0: float = TAU * float(i) / 8.0 - _pulse * 1.25
		ci.draw_arc(pos, rr * 1.004, a0, a0 + TAU / 8.0 * 0.60, 6,
			Color(1.0, 0.92, 0.66, 0.58 * wv * a), 3.2)


func shield_radius() -> float:
	return radius * clampf(sh_radius_k, 1.05, 4.0)


# 挨打的折扣：有层只吃 (1 - sh_cut)。main.damage() 在减伤那一步调它
# ⚠ 盾碎余波和盾本身【取更强的一个，不连乘】：sh_cut=0.9 时盾已经把伤害压到 0.10，
#   再乘一层 0.10 就是 0.01，等于凭空无敌。minf 才是「哪个更能减就用哪个」
func damage_mult() -> float:
	var m := 1.0
	if _sh_layers > 0:
		# 冷却中盾不挡：免伤只给「首先遇到的那一下」
		# （用户 2026-11-13：免伤只针对首先遇到的伤害，但不会额外白白消耗盾）
		# ⚠ 必须和 on_damage_taken 的冷却判断用同一个条件，否则会出现
		#   「减伤了但不掉层」或「掉了层却不减伤」的错位
		if _counter_cd_t <= 0.0:
			m = clampf(1.0 - clampf(sh_cut, 0.0, 0.95), 0.02, 1.0)
	# 盾碎余波：吸掉一层之后的 sh_guard_sec 秒里，免伤从 sh_guard_cut 线性降到 0。
	# ⚠ 反伤冷却里也算 —— 用户要的正是「刚挡完那一下之后」这段保护期，
	#   而冷却那 1 秒盾是不挡的，偏偏最需要它
	if _guard_t > 0.0 and sh_guard_cut > 0.0:
		var k: float = clampf(_guard_t / maxf(sh_guard_sec, 0.01), 0.0, 1.0)
		m = minf(m, 1.0 - clampf(sh_guard_cut, 0.0, 0.95) * k)
	return m


# ⚠ 调用时机：main.damage() 已经把血扣完、统计记完，还没做死亡判定。
#   所以这里可以安全地「消耗一层 + 回一刀」，被打死的那一下也照样反击
#   （东皇球的转嫁就是同一条规矩）。
# ⚠⚠ 没有盾就【什么都不做】：不吸伤（damage_mult 已经返回 1.0）、不消耗、不回刀。
#   用户 2026-11-12 明确：「护盾存在时才能反击，不存在则什么也干不了」
# ⚠⚠ 反伤有冷却（counter_cd，默认 1 秒），用户 2026-11-12：「反伤盾那个，1秒内只能用一次」
#   冷却里被打【照样挡、照样掉层】，只是这一下不还刀 —— 盾是盾，反伤是反伤，别混一起
func on_damage_taken(_amount: float, source) -> void:
	if _sh_layers <= 0:
		return

	# ⚠ 冷却里【什么都不做】：不掉层、不免伤、不还刀。
	#   用户 2026-11-13：「一秒内受到多次伤害确实只会触发一次反击，但相对应的三层盾
	#   会一次性消耗完，你改成同样只消耗一层盾（免伤只针对首先遇到的伤害，
	#   但是不会额外白白消耗盾）」
	#   所以判冷却必须放在【掉层之前】：冷却那 1 秒里挨的伤害当普通伤害吃满，
	#   盾留着，等冷却结束再挡下一次。免伤（damage_mult）也同步关掉。
	if _counter_cd_t > 0.0:
		return

	# 1) 吸掉一层，并且【立刻】开始冷却 —— 不管这次有没有真的还刀。
	#    盾已经花掉了，同一秒里就不能再花第二层
	_sh_layers -= 1
	_sh_flash = 1.0
	_counter_cd_t = maxf(counter_cd, 0.0)
	# 3) 盾碎余波：接下来 sh_guard_sec 秒，免伤从 sh_guard_cut 线性掉到 0。
	#    每吸掉一层都重新给满（连吸两层不是叠加，是刷新）
	#    用户 2026-11-15：「盾吸收后塔露拉获得一个免伤90％持续衰减至0的效果」
	if sh_guard_on and sh_guard_cut > 0.0:
		_guard_t = maxf(sh_guard_sec, 0.0)

	# 2) 回一刀：无视距离，直接结算到伤害来源身上
	if source == null or source == self:
		return
	if _counter_busy:
		return
	if not source.alive or source.is_gone():
		return
	_counter_slash(source)


# 无视距离回一刀：太刀挥砍 + 对方脚下窜火 + 即时伤害 + 一层灼烧
func _counter_slash(source) -> void:
	_counter_busy = true
	# ⚠ 弹反也是一次「技能发动」，必须记 cast：不然每次弹反只记命中不记发起，
	#   结算页的技能命中率会算成 3/2 这种超过 100% 的数（被结算自检抓到过）
	note_skill_cast()

	# 刀的旋转中心是【球心】：刀在半径 slash_dist 的圆周上前方横着，
	# 挥砍时沿圆周转到球的正下方 —— 俯视图里看就是「横刀 → 往下劈」
	var to: Vector2 = source.pos - pos
	_slash_face = to.angle() if to.length_squared() > 0.0001 else 0.0
	_slash_c = pos
	_slash_from = _slash_face
	_slash_to = _slash_face + PI * 0.5
	_slash_dur = maxf(slash_swing, 0.05)
	_slash_t = 1.0

	if fx_on:
		_strikes.append({
			"pos": source.pos, "t": 0.0, "life": 0.92, "seed": randf() * TAU, "kind": 1,
		})
		for _i in 7:
			var a: float = randf() * TAU
			var sp: float = randf_range(70.0, 280.0)
			_ember.append({
				"pos": source.pos + Vector2(randf_range(-20, 20), randf_range(-20, 20)),
				"vel": Vector2(cos(a), sin(a)) * sp,
				"t": 0.0, "life": randf_range(0.18, 0.40),
			})

	if world != null and world.has_method("damage"):
		# ⚠ 回血要按「真打掉多少血」算，不能直接拿 slash_dmg 当战果：
		#   对面有减伤 / 血量下限 / 只剩一丝血 / 被无敌挡掉，名义值都会虚高。
		#   量前后血量差才是这一刀真正造成的东西
		var hp0: float = source.hp
		if world.damage(source, maxf(slash_dmg, 0.0), self):
			note_skill_hit()
			_gain_back(maxf(0.0, hp0 - source.hp) * clampf(slash_heal, 0.0, 10.0))
	if int(slash_burn) > 0 and source.has_method("add_burn"):
		source.add_burn(int(slash_burn), burn_dmg, burn_life, self, int(burn_cap))
	# 弹反音效：只有【有盾】时才会走到这里（见 on_damage_taken 开头那道 guard）
	_play_sfx("talulah_parry", -1.0, randf_range(0.97, 1.05))

	_counter_busy = false


# 反击回血：按这一刀真打掉的血量回自己
# ⚠ 走基类 heal()，不走 damage()：回血不参与免伤/无敌/友伤拦截/等效抗伤统计，
#   也不该被自己的 damage_mult()（有盾时的六折）再打折一次
# ⚠ 调用时 main.damage() 正在处理【她挨的那一下】，血已经扣完、还没做死亡判定。
#   所以「本来会被打死的那一击」，只要这一刀砍出伤害，就能把自己奶回来活下来 ——
#   这是这条链路自然的结果，不是漏判。嫌太肉就把 slash_heal 调小或调成 0
func _gain_back(amount: float) -> void:
	if amount <= 0.0:
		return
	var got: float = heal(amount)
	if got <= 0.0:
		return                    # 满血：不回、不飘字，免得满屏 +0
	if world == null:
		return
	world.floats.append({
		"pos": pos + Vector2(randf_range(-46, 46), -radius - 10 + randf_range(-18, 18)),
		"text": "+" + world._fmt(got),
		"life": 0.9,
		"max": 0.9,
		"vx": randf_range(-64, 64),
		"rise": randf_range(54, 128),
		# ⚠ 字号必须走 world.float_size()：自己 randf_range 会凭空多出十几种字号，
		#   动态字体图集会被反复撑大重传（混战掉帧的主因）
		"size": world.float_size(1, 3),
		"col": Color(1.0, 0.74, 0.38),   # 跟她的一身火一个色系，但带 + 号不会跟掉血看混
	})


# 法战球的激光/屏障判定走这个：把火球当成「子弹」报出去
func ammo_list() -> Array:
	var out: Array = []
	for i in _shots.size():
		out.append({
			"pos": _shots[i]["pos"], "vel": _shots[i]["dir"],
			"kind": "子弹", "id": i,
		})
	return out


func interrupt_skill() -> void:
	_shots.clear()
	_ember.clear()
	# ⚠ _wave_cd 不重置（用户 2026-12-03）：封技只冻住读秒，解封接着读
	_burst_t = 0.0                 # 被封技就当场收招，别继续下火雨


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════
# ── 球体：塔露拉本人（2026-11-12 用户给了立绘，要求「局内局外都换成这个」）
#   白发 / 红瞳 / 黑红服饰 / 头顶两只犄角 / 背后一片黑红巨影
#   ⚠ 和精灵球一样走 has_custom_body：局内球体、球库图标、图鉴大图全都吃这一个函数，
#     所以【不许依赖 world】，否则图标就是一片空白
func has_custom_body() -> bool:
	return _body_tex != null


func draw_extra(ci: CanvasItem, _font: Font) -> void:
	# ⚠ 这里【不】调 draw_set_transform：main 在调进来之前已经设好了世界变换，
	#   全程用世界坐标画就对了。一旦再设一次「wo + pos*wz」，函数里所有绝对坐标
	#   会被叠加两次，火光会飞到屏幕外（踩过一次）
	# ⚠ 2026-11-12 用户：「外面黄的这一坨你就不能删了？」——
	#   原来这里调 _draw_burn_aura 在球外面套一圈跳动的火，贴图上再套火就成一坨脏橘色了，
	#   删掉。函数留着（别的地方没用到，留着不占事）
	_draw_body(ci)
	# ⚠ 盾【不】在这里画：draw_extra 同时被「局内球体」和「库/图鉴/名单图标」共用
	#   （main._draw_ball_icon → b.draw_extra），而图鉴/球库的图标会优先复用名单里
	#   那颗真实球的实例 —— 打完一局后它 world 还在、_sh_layers 也还有剩，
	#   盾就被画进图标里了（2026-11-13 用户截图：「打完一遍后库里的球还是有盾」）。
	#   改由 draw_shield() 独家画：那个函数只有 main._draw_world 会调，图标路径碰不到。
	_draw_shots(ci)
	_draw_katana(ci)
	_draw_slash_fx(ci)
	_draw_melee(ci)
	_draw_strikes(ci, 0)      # 近身斩收尾的老火舌：还是画在球上面，跟以前一样
	_draw_ember(ci)


# 一条尖绺（头发 / 犄角 / 布角 / 剑上的火舌共用）：
# 中线从 root 弯到 tip，两侧宽度线性收到 0，收成单一个尖
#  ⚠ 别写成「左边采样到 tip、右边再从 tip 采样回来」：两头会生成重合点，
#    多边形自交，Godot 当场报 triangulation failed（2026-11-12 踩过）。
#    正确做法是两侧都只采到倒数第二个点，tip 单独补一个，闭合才是干净的
func _spike(ci: CanvasItem, root: Vector2, tip: Vector2, w: float, bend: float,
		col: Color) -> void:
	var d: Vector2 = tip - root
	var ln: float = d.length()
	if ln < 0.5 or w < 0.05:
		return
	var ax: Vector2 = d / ln
	var nx: Vector2 = Vector2(-ax.y, ax.x)
	var n := 10
	var pts := PackedVector2Array()
	for i in n:                                   # 左侧：根 → 近尖端（不含尖）
		var t: float = float(i) / float(n)
		pts.append(root.lerp(tip, t) + nx * (w * (1.0 - t) + bend * sin(PI * t)))
	pts.append(tip)                               # 尖端只补一次
	for i in range(n - 1, -1, -1):                # 右侧：近尖端 → 根
		var t: float = float(i) / float(n)
		pts.append(root.lerp(tip, t) - nx * (w * 0.62 * (1.0 - t) + bend * 0.16 * sin(PI * t)))
	ci.draw_colored_polygon(pts, col)


# ── 球体：直接用立绘贴图（用户 2026-11-12：不要画，直接贴图）
#   res://balls/art/talulah/body.png —— 整张立绘，【不做圆形裁剪】
#   ⚠ 用户 2026-11-12：「外观裁的就是个圆啊，你完整的找出原图，把人头部分裁出来，
#     保证碰撞体积还是圆的就行了」—— 所以贴图保留头发/犄角的完整外轮廓，
#     只有【碰撞】是圆（radius 不变），视觉上可以超出那个圆
#   一个都没有 → 退回纯色圆，游戏照跑
func _draw_body(ci: CanvasItem) -> void:
	var r: float = radius
	if _body_tex != null:
		# 按【高度】适配到 2r × body_scale，宽度按原图比例走（916:800）
		var ts: Vector2 = _body_tex.get_size()
		var hh: float = r * 2.0 * clampf(body_scale, 0.5, 1.8)
		var ww: float = hh * (ts.x / maxf(ts.y, 1.0))
		var box := Rect2(pos - Vector2(ww, hh) * 0.5, Vector2(ww, hh))
		ci.draw_texture_rect(_body_tex, box, false, Color(1, 1, 1, 1))
		# 受击闪白：再贴一遍，用 alpha 叠亮 —— 不能用 draw_circle，
		# 人像不是圆的，画圆会在头发外面露出一圈白边
		if flash > 0.02:
			ci.draw_texture_rect(_body_tex, box, false,
				Color(1, 1, 1, clampf(flash, 0.0, 1.0) * 0.45))
		return
	# 兜底：贴图缺失时至少还是个球
	ci.draw_circle(pos, r, color)
	ci.draw_arc(pos, r - 1.5, 0.0, TAU, 48, Color(0, 0, 0, 0.28), 3.0)


# 只有「岩浆喷发」画在【所有球体下面】—— 它得看起来是从地里冒出来把敌人裹住，
# 而不是像一张贴纸压在敌人脸上。main 画球体之前会统一调一遍 draw_under。
func draw_under(ci, _font) -> void:
	_draw_strikes(ci, 1)


# 蓄力环：开局 prep_len 秒里球外面转一圈收缩的六边形，提示"还没放大"
func _draw_prep_ring(ci: CanvasItem) -> void:
	if _prep_t <= 0.0 or prep_len <= 0.0:
		return
	var r: float = radius
	var u: float = clampf(1.0 - _prep_t / maxf(prep_len, 0.01), 0.0, 1.0)
	var k: float = 0.5 + 0.5 * sin(_pulse * 6.0)
	# 环从 2.2 倍收缩到 1.25 倍，越接近释放越亮
	var rr: float = r * (2.20 - 0.95 * u)
	var col := Color(1.0, 0.55, 0.10, 0.16 + 0.42 * u)
	_hex_ring(ci, pos, rr, _pulse * 0.8, 6, col, 2.6 + 1.6 * u)
	_hex_ring(ci, pos, rr * 0.78, -_pulse * 1.15, 6, Color(1.0, 0.80, 0.32, 0.10 + 0.30 * u), 1.8)


# 画一圈正多边形（六边形纹路到处都用它）
func _hex_ring(ci: CanvasItem, c: Vector2, r: float, rot: float, n: int,
		col: Color, w: float) -> void:
	var pts := PackedVector2Array()
	for i in n + 1:
		var a: float = TAU * float(i % n) / float(n) + rot
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	ci.draw_polyline(pts, col, w, true)


# 球身外一圈脉动的火气（不抢球本身的形状，只是让它在场上认得出来）
func _draw_burn_aura(ci: CanvasItem) -> void:
	if not fx_on:
		return
	var r: float = radius
	var k: float = 0.5 + 0.5 * sin(_pulse * 3.4)

	# 1) 背后的软光晕：多层低 alpha 叠出「有火在烧」的暖场
	for i in 3:
		var sc: float = 1.58 - float(i) * 0.15
		var al: float = 0.052 + float(i) * 0.030
		ci.draw_circle(pos, r * sc * (1.0 + 0.02 * k), Color(1.0, 0.30, 0.05, al))

	# 2) 火焰轮廓：两层【低 alpha】的描边环。
	# ⚠ 踩过的坑：
	#   ① 实心多边形 → 整个球糊成一片黄，球本身没了
	#   ② 三层含「亮黄」+ 大抖动 → 变成一圈锯齿白边，像被啃过的饼干
	#   现在只留两层暗橙，幅度收小：远看是一圈柔和燃烧的边，近看有火苗
	for layer in 2:
		var base: float = 1.03 + 0.11 * float(layer)
		var amp: float = 0.065 - 0.015 * float(layer)
		var col := Color(1.0, 0.40, 0.03, 0.30)
		var wid: float = 17.0
		if layer == 1:
			col = Color(1.0, 0.72, 0.22, 0.52)
			wid = 7.0
		var pts := PackedVector2Array()
		var n: int = 56
		for i in n + 1:            # 多给一个点，让首尾闭合
			var a: float = TAU * float(i % n) / float(n)
			var lp: float = _pulse * (5.0 + 1.4 * float(layer))
			var w: float = 1.0 \
				+ amp * sin(a * 5.0 + lp + float(layer) * 2.2) \
				+ amp * 0.65 * sin(a * 9.0 - lp * 0.8 + float(layer) * 1.1) \
				+ amp * 0.40 * sin(a * 15.0 + lp * 1.3)
			# 峰值火苗：只轻轻抬一点。抬太多 + 描边宽，会长出一块橙色方片
			var spike: float = pow(maxf(0.0, sin(a * 3.0 + lp * 0.6 + float(layer))), 8.0)
			w += spike * 0.12
			# ⚠ 下限必须是 1.0：一旦让轮廓缩到球里面，球边就被啃掉一块
			pts.append(pos + Vector2(cos(a), sin(a)) * r * base * maxf(w, 1.0))
		ci.draw_polyline(pts, col, wid, true)

	_draw_prep_ring(ci)


# 盾只在【战场】里画
# ⚠ 用户 2026-11-12：「右侧库里的塔露拉球是会显示盾的，你改成库里的不会显示，
#   毕竟只有进入战场你才会刷盾啊」
#   球库格子 / 右侧名单行 / 图鉴页头都是 `s.new()` 建的空实例，world 为 null；
#   战场上的球一定接了 world。所以拿 world 当"在不在场"的判据最省事，
#   也别再给这三个地方各加一个开关
func shield_visible() -> bool:
	return _sh_layers > 0 and world != null


# ═══════════════════════════════════════════════════════════════
#  火焰水晶护盾 —— 火红色
#  · 六边形玻璃网格【铺满整个盾面、均匀分布】，每片切两半填色（左上亮/右下暗）
#    + 红描边 + 左上反光边 —— 玻璃质感全靠这个
#  · 火舌：沿圆周往外舔的小火苗，细、短、跳 —— 轮廓仍是正圆，火只在外沿烧
#  · 层数：底部一排菱形刻度，亮点数 = 还剩几层
#  ⚠ 配色【火红】：深红底 / 主红 / 亮橙红高光。
#    不能混蓝白（立刻变成宇宙球的力场），也不能退回纯黄
#    （用户 2026-11-12：「盾保持火红色，有六边形的玻璃质感纹路」）
#  ⚠ 半径【禁止抖动】：用户嫌"不规则的圆"。火感只靠火舌 + 流动亮弧 + 闪白
# ═══════════════════════════════════════════════════════════════
func _draw_shield_fire(ci: CanvasItem) -> void:
	if not shield_visible():
		return
	var sr: float = shield_radius()
	var lay: float = clampf(float(_sh_layers) / float(maxi(1, int(sh_max))), 0.0, 1.0)
	var fl: float = _sh_flash
	# 层数越多，底色越实、外环越亮
	var red_hot := Color(1.0, 0.54, 0.18)

	# ① 整圆一层极淡的火红薄雾：六边形网格不能飘在纯黑上，
	#    底下垫这层"玻璃背后"的红，网格才像长在盾面上而不是贴上去的
	for i in 3:
		ci.draw_circle(pos, sr * (1.0 - 0.09 * float(i)),
			Color(1.0, 0.14, 0.03, 0.020 + 0.016 * lay + 0.055 * fl))

	# ② 均匀六边形玻璃网格：铺满整个盾面，一格一格排整齐
	#    ⚠ 2026-11-12 用户：「六边形均匀分布，现在的太丑陋了，你可以放大六边形啊，
	#      不要怕遮脸」—— 别再做成"只在环带里挤一排"，整圆平铺、格子放大到 sr/4
	var hr: float = sr / 4.0
	var hw: float = sqrt(3.0) * hr
	var dv: float = hr * 1.5
	var gc := Color(1.0, 0.16, 0.04, 0.22 + 0.20 * lay + 0.26 * fl)
	var fa: float = 0.042 + 0.034 * lay + 0.040 * fl
	for iy in range(-4, 5):
		var cy: float = float(iy) * dv
		var xoff: float = hw * 0.5 if (iy % 2 != 0) else 0.0
		for ix in range(-4, 5):
			var hc := Vector2(float(ix) * hw + xoff, cy)
			# 整格都在圆内才画：格心最远 sr-0.92hr，格子最外点刚好压在圆环里沿
			if hc.length() > sr - hr * 0.92:
				continue
			_shield_hex(ci, pos + hc, hr * 0.94, gc, fa)

	# ③ 玻璃高光：左上角一弯短弧 + 一条窄反光带，水晶感全靠这两笔
	ci.draw_arc(pos, sr * 0.80, PI * 1.06, PI * 1.54, 18,
		Color(red_hot.r, red_hot.g, red_hot.b, 0.40 + 0.32 * lay), 3.4 + 2.4 * lay)
	ci.draw_arc(pos, sr * 0.90, PI * 1.12, PI * 1.46, 14,
		Color(1.0, 0.86, 0.60, 0.16 + 0.20 * lay), 1.4)

	# ⑤ 火舌：沿圆周往外舔，细、短、跳 —— 轮廓还是正圆，火只在外沿上烧
	#    （"被火舔着"这个感觉从这儿找回来：以前是靠抖半径，抖成了多边形）
	var tn: int = 16
	for i in tn:
		var a: float = TAU * float(i) / float(tn) + _pulse * 0.50
		var ph: float = sin(_pulse * 5.2 + float(i) * 1.73) * 0.5 + 0.5
		if ph < 0.24:
			continue
		var dv2 := Vector2(cos(a), sin(a))
		var ln: float = sr * (0.030 + 0.072 * ph) * (0.55 + 0.45 * lay) + 4.0 * fl
		_shield_tongue(ci, pos + dv2 * (sr - 1.5), dv2, sr * 0.024 + 1.1, ln,
			0.26 + 0.30 * lay + 0.34 * fl, float(i) * 0.9)

	# ⑥ 外沿：三条【正圆】弧（宽 → 窄 → 亮）把轮廓锁死成圆
	#    ⚠ 2026-11-12 用户：「为什么盾是一个不规则的圆？」
	#      原来叠了两层按 sin 抖半径的 polyline 当"被火舔"，抖出来是坑坑洼洼的多边形。
	#      半径抖动彻底禁用，只用 draw_arc 画真圆
	ci.draw_arc(pos, sr, 0.0, TAU, 96, Color(1.0, 0.14, 0.02, 0.38 + 0.22 * lay), 6.0)
	ci.draw_arc(pos, sr, 0.0, TAU, 96, Color(1.0, 0.26, 0.05, 0.58 + 0.25 * lay), 3.0)
	ci.draw_arc(pos, sr * 1.012, 0.0, TAU, 96, Color(1.0, 0.48, 0.16, 0.24 + 0.22 * lay), 1.5)

	# ⑦ 沿外沿流动的亮弧：12 段，alpha 被 sin 推着跑，像一圈火在绕着烧
	#    半径同样锁死，只改亮度 —— 所以永远不会把圆画歪
	for i in 12:
		var wv: float = sin(_pulse * 3.2 - float(i) * 0.9) * 0.5 + 0.5
		if wv < 0.28:
			continue
		var a0: float = TAU * float(i) / 12.0 + _pulse * 1.5
		ci.draw_arc(pos, sr * 1.004, a0, a0 + TAU / 12.0 * 0.62, 6,
			Color(1.0, 0.50, 0.18, 0.20 * wv * (0.5 + lay) + 0.26 * fl), 3.6)

	# ⑧ 吸掉一层的那一下：内外两圈白热闪（"盾挡了一下"的反馈）
	if fl > 0.04:
		ci.draw_arc(pos, sr * 0.995, 0.0, TAU, 96, Color(1.0, 0.88, 0.70, 0.46 * fl), 2.2)
		ci.draw_arc(pos, radius + 2.0, 0.0, TAU, 72, Color(1.0, 0.78, 0.56, 0.32 * fl), 2.0)

	# ── 层数刻度：护盾【底部】一排小菱形，亮点数 = 还剩几层
	#    ⚠ 别贴着盾口摆一圈：那会和外面那把太刀打架，看着像球旁边掉了碎屑
	var nmax: int = maxi(1, int(sh_max))
	for i in nmax:
		var u: float = (float(i) + 0.5) / float(nmax)
		var a: float = PI * 0.5 + (u - 0.5) * PI * 0.74
		var dp: Vector2 = pos + Vector2(cos(a), sin(a)) * (sr + 11.0)
		var alive_dot: bool = i < _sh_layers
		var dr: float = 5.6 if alive_dot else 3.4
		var lvl: bool = alive_dot and i == _sh_layers - 1
		var dc := Color(1.0, 0.62, 0.24, 0.96) if alive_dot else Color(0.40, 0.09, 0.03, 0.36)
		if lvl:
			ci.draw_circle(dp, dr * 2.0, Color(1.0, 0.34, 0.08, 0.28))
		ci.draw_colored_polygon(PackedVector2Array([
			dp + Vector2(0, -dr), dp + Vector2(dr * 0.66, 0), dp + Vector2(0, dr),
			dp + Vector2(-dr * 0.66, 0), dp + Vector2(0, -dr),
		]), dc)


# 一片六边形玻璃：切两半分别填色（左上亮 / 右下暗），再描一圈火红细线
#  ⚠ 整片只填一个色 = 一片贴纸；切两半才有玻璃片的切面感
func _shield_hex(ci: CanvasItem, c: Vector2, r: float, gc: Color, fa: float) -> void:
	var p := PackedVector2Array()
	for i in 6:
		var a: float = -PI * 0.5 + TAU * float(i) / 6.0
		p.append(c + Vector2(cos(a), sin(a)) * r)
	# p[0] 正上 → p[1] 右上 → p[2] 右下 → p[3] 正下 → p[4] 左下 → p[5] 左上
	ci.draw_colored_polygon(PackedVector2Array([p[3], p[4], p[5], p[0], c]),
		Color(1.0, 0.24, 0.06, fa))
	ci.draw_colored_polygon(PackedVector2Array([p[0], p[1], p[2], p[3], c]),
		Color(0.34, 0.02, 0.01, fa * 1.05))
	ci.draw_polyline(PackedVector2Array([p[0], p[1], p[2], p[3], p[4], p[5], p[0]]), gc, 1.6)
	# 玻璃反光：左上那两条边压一道更亮的线 —— 有斜切高光才像玻璃，不然像塑料格
	ci.draw_line(p[5], p[0], Color(1.0, 0.80, 0.55, gc.a * 0.90), 1.7)
	ci.draw_line(p[0], p[1], Color(1.0, 0.54, 0.26, gc.a * 0.55), 1.3)


# 一簇小火舌：根部在圆周上，沿 out 往外伸，tip 随相位左右摆
#  ⚠ 只往外画，绝不往里啃 —— 里面是球的脸
func _shield_tongue(ci: CanvasItem, at: Vector2, out: Vector2, bw: float, ln: float,
		a: float, ph: float) -> void:
	var sd := Vector2(-out.y, out.x)
	var sway: float = sin(_pulse * 6.4 + ph) * ln * 0.22
	var tip: Vector2 = at + out * ln + sd * sway
	# 外焰：深红，宽，先铺一层
	ci.draw_colored_polygon(PackedVector2Array([
		at - sd * bw, at + out * ln * 0.42 - sd * bw * 0.55, tip,
		at + out * ln * 0.42 + sd * bw * 0.55, at + sd * bw,
	]), Color(1.0, 0.18, 0.04, a * 0.55))
	# 内焰：亮橙红，窄、短，压在中间
	ci.draw_colored_polygon(PackedVector2Array([
		at - sd * bw * 0.42, at + out * ln * 0.36 - sd * bw * 0.24,
		at + out * ln * 0.66 + sd * sway * 0.70,
		at + out * ln * 0.36 + sd * bw * 0.24, at + sd * bw * 0.42,
	]), Color(1.0, 0.54, 0.18, a * 0.62))


# ═══════════════════════════════════════════════════════════════
#  火焰太刀
#  · 平时横在球的前面，刀身垂直于「球 → 敌人」的连线
#  · 挥砍时绕前面的一个点旋转，从横着转到向下 —— 俯视图里就是往下劈
# ═══════════════════════════════════════════════════════════════
func _draw_katana(ci: CanvasItem) -> void:
	if not fx_on:
		return
	# 正在出快刀：这一帧的剑由 _draw_melee 画，别两把剑叠在一起
	if _atk_t > 0.0:
		return
	var r: float = radius
	var R: float = r * clampf(slash_dist, 1.05, 4.0)
	var L: float = r * clampf(slash_len, 0.4, 6.0)

	if _slash_t > 0.0:
		# 挥砍：u 从 0 到 1，用 ease-out 让起手快、收刀稳
		var u: float = 1.0 - _slash_t
		var e: float = 1.0 - pow(1.0 - u, 2.4)
		var ang: float = lerp(_slash_from, _slash_to, e)
		var c: Vector2 = pos + Vector2.from_angle(ang) * R
		_draw_slash_arc(ci, ang, R)
		# 剑身【垂直于朝向】甩出去
		_draw_blade(ci, c, ang - PI * 0.5, L, r)
		return


	# ── 待机：斜别在腰间（用户 2026-11-12：「参考这把剑……并且斜别在腰间」）
	#   ⚠ 以前那句「太刀就是横在身前的」从这一版起作废
	#   剑柄露在右腰外、剑身斜着往下垂到左胯外，剑根那截被躯干挡掉 ——
	#   所以这一个分支要在【画躯干之前】调，看着才像插在腰上
	var tilt: float = deg_to_rad(clampf(sheath_deg, 0.0, 70.0))
	var ang2: float = PI - tilt                          # 剑尖方向：左偏下
	var Ls: float = minf(L, r * clampf(sheath_len_k, 1.0, 4.0))
	var hip: Vector2 = pos + Vector2(r * 0.42, r * 1.14)  # 右腰：剑柄就挂在球缘外，不压脸
	var cc: Vector2 = hip + Vector2.from_angle(ang2) * (Ls * 0.5)
	_draw_blade(ci, cc, ang2, Ls, r)

	# 待机时剑根飘一点火星，看着像"火做的剑"
	# ⚠ 这里只能用 fx_randf / fx_randf_range：绘制每帧都跑，调全局随机
	#   会把游戏逻辑（撞墙抖动、飘字、索敌打平）的随机序列带偏，
	#   结果就是同一个种子跑不出同一局 —— 2026-11-15 修
	if fx_randf() < 0.22:
		var tip: Vector2 = hip + Vector2.from_angle(ang2) * (Ls * 0.42)
		_ember.append({
			"pos": tip + Vector2(fx_randf_range(-6, 6), fx_randf_range(-6, 6)),
			"vel": Vector2(fx_randf_range(-40, 40), fx_randf_range(-90, -20)),
			"t": 0.0, "life": fx_randf_range(0.18, 0.38),
		})


# 一把「橙金火焰刀」——纯代码画，不贴图
#  剑身 = 三层同心三角叠出「外橙 → 中金 → 芯白黄」的火色渐变，外面再罩一层脉动橙光
#  护手 = 橙红菱形 + 尖刺；剑柄 = 深褐杆 + 橙红缠绳 + 圆头；剑尖再飘两簇小火苗
#  ⚠ 待机佩剑、挥砍、近身斩、残影全调这一个函数，改一处全对
#  ⚠ 2026-11-12 用户：「剑的模型先退回之前的那个版本，但是剑的动作和在球上的位置保持现在的」
#    —— 造型回到这把橙金火焰刀（贴图那版已经撤掉），位置/动作全在外面，这里只管长相
func _draw_blade(ci: CanvasItem, c: Vector2, ang: float, L: float, r: float) -> void:
	var dir := Vector2.from_angle(ang)
	var perp := Vector2(-dir.y, dir.x)
	var half: float = L * 0.5
	var w: float = maxf(r * 0.085, 2.4)            # 剑身半宽
	var root: Vector2 = c - dir * half
	var tip: Vector2 = c + dir * half
	var flick: float = 0.5 + 0.5 * sin(_pulse * 7.0 + c.x * 0.02)

	# ① 外罩光：一层很淡的橙，随脉动呼吸 —— 火刀在暗地里要"亮出来"
	ci.draw_colored_polygon(PackedVector2Array([
		root + perp * (w * 2.60), tip + dir * (w * 0.9), root - perp * (w * 2.60),
	]), Color(1.0, 0.34, 0.04, 0.055 + 0.045 * flick))

	# ② 剑身：三层同心三角，外橙 → 中金 → 芯白黄，收到尖
	ci.draw_colored_polygon(PackedVector2Array([
		root + perp * (w * 1.30), tip, root - perp * (w * 1.30),
	]), Color(1.0, 0.36, 0.05, 0.92))
	ci.draw_colored_polygon(PackedVector2Array([
		root + perp * (w * 0.88), tip, root - perp * (w * 0.88),
	]), Color(1.0, 0.62, 0.16, 0.96))
	ci.draw_colored_polygon(PackedVector2Array([
		root + perp * (w * 0.40), tip, root - perp * (w * 0.40),
	]), Color(1.0, 0.93, 0.68, 1.0))
	# 中脊：一条暗橙，不然整片金得发平
	ci.draw_line(root, tip, Color(1.0, 0.28, 0.03, 0.45), maxf(w * 0.26, 0.8), true)

	# ③ 剑尖两簇小火苗：跟着 flick 抖，像刀尖在烧
	for s in [-1.0, 1.0]:
		var ft: Vector2 = tip + dir * (w * (0.5 + 0.9 * flick)) + perp * (w * 0.5 * float(s))
		ci.draw_colored_polygon(PackedVector2Array([
			tip + perp * (w * 0.55 * float(s)),
			tip + perp * (w * 0.10 * float(s)) + dir * (w * 0.2),
			ft,
		]), Color(1.0, 0.72, 0.22, 0.45 + 0.35 * flick))

	# ④ 护手：橙红菱形底板 + 两侧长尖刺 + 朝尖两短刺
	var up := -dir
	var gcen: Vector2 = root + up * (r * 0.015)
	ci.draw_colored_polygon(PackedVector2Array([
		gcen + perp * (r * 0.235), gcen - dir * (r * 0.070),
		gcen - perp * (r * 0.235), gcen + dir * (r * 0.070),
	]), Color(0.98, 0.34, 0.07, 0.98))
	ci.draw_colored_polygon(PackedVector2Array([
		gcen + perp * (r * 0.170), gcen - dir * (r * 0.040),
		gcen - perp * (r * 0.170), gcen + dir * (r * 0.040),
	]), Color(1.0, 0.66, 0.24, 0.90))
	for s in [-1.0, 1.0]:
		_spike(ci, gcen + perp * (r * 0.13) * float(s),
			gcen + perp * (r * 0.40) * float(s) + dir * (r * 0.10),
			r * 0.045, r * 0.010 * float(s), Color(1.0, 0.40, 0.08, 0.96))
		_spike(ci, gcen + dir * (r * 0.05) + perp * (r * 0.07) * float(s),
			gcen + dir * (r * 0.24) + perp * (r * 0.17) * float(s),
			r * 0.026, 0.0, Color(1.0, 0.46, 0.10, 0.90))

	# ⑤ 剑柄：深褐杆 + 三道橙红缠绳 + 圆头
	var g1: Vector2 = gcen + up * (r * 0.46)
	_draw_bar(ci, gcen.lerp(g1, 0.5), up, gcen.distance_to(g1) * 0.5, r * 0.042,
		Color(0.26, 0.10, 0.06, 0.99))
	for i in 3:
		var u2: float = 0.18 + 0.24 * float(i)
		var gp: Vector2 = gcen.lerp(g1, u2)
		ci.draw_line(gp - perp * (r * 0.050) + up * (r * 0.020),
			gp + perp * (r * 0.050) - up * (r * 0.020),
			Color(1.0, 0.48, 0.14, 0.55), maxf(r * 0.020, 1.0), true)
	ci.draw_circle(g1, r * 0.050, Color(0.34, 0.12, 0.06, 0.99))
	ci.draw_circle(g1, r * 0.026, Color(1.0, 0.60, 0.20, 0.95))


# 一根小方条：沿 along 长 half_len，垂直方向厚 half_wid
#  ⚠ 别用 draw_line 画粗杆（刀镡 / 刀柄）：宽度一过 10px 就会出现硬边色块
func _draw_bar(ci: CanvasItem, ctr: Vector2, along: Vector2, half_len: float,
		half_wid: float, col: Color) -> void:
	var ax: Vector2 = along.normalized()
	if ax.length_squared() < 0.5:
		ax = Vector2.RIGHT
	var t2 := Vector2(-ax.y, ax.x)
	ci.draw_colored_polygon(PackedVector2Array([
		ctr - ax * half_len - t2 * half_wid,
		ctr + ax * half_len - t2 * half_wid,
		ctr + ax * half_len + t2 * half_wid,
		ctr - ax * half_len + t2 * half_wid,
	]), col)


# ═══════════════════════════════════════════════════════════════
#  近身斩的三种花式（只画，不结算）
#  0 横斩：从一侧甩到另一侧，一条大弧
#  1 V 字斩：先一刀往身前中间收，再一刀从另一侧往中间收，两刀拼成 V
#  2 刺：刀尖朝敌人往前一送，身后拖一条直线残影
#  ⚠ 残影只勾刀形（不带刀镡刀柄）：快刀的影子不该有细节
# ═══════════════════════════════════════════════════════════════
func _draw_melee(ci: CanvasItem) -> void:
	if _atk_t <= 0.0 or not fx_on:
		return
	var r: float = radius
	var R: float = r * clampf(slash_dist, 1.05, 4.0)
	var L: float = r * clampf(slash_len, 0.4, 6.0)
	var u: float = 1.0 - _atk_t                    # 0 → 1
	var face: float = _atk_face
	var tail: float = clampf(_atk_t * 2.6, 0.0, 1.0)   # 收刀时整体淡出

	# ── 刺
	if _atk_kind == 2:
		var push: float = sin(PI * pow(u, 0.72)) * R * 0.62
		for k in 3:
			var pk: float = maxf(0.0, push - R * 0.20 * float(k + 1))
			_draw_ghost(ci, pos + Vector2.from_angle(face) * (R * 0.55 + pk), face, L, r,
				Color(1.0, 0.62, 0.24, (0.50 - 0.13 * float(k)) * tail))
		_draw_blade(ci, pos + Vector2.from_angle(face) * (R * 0.55 + push), face, L, r)
		return

	# ── 横斩
	if _atk_kind == 0:
		var e: float = 1.0 - pow(1.0 - u, 3.0)     # 起手快、收刀稳
		var a0: float = face - 1.20
		var a1: float = face + 1.20
		for k in 4:
			var le: float = maxf(0.0, e - 0.145 * float(k + 1))
			var ae: float = lerp(a0, a1, le)
			_draw_ghost(ci, pos + Vector2.from_angle(ae) * R, ae + PI * 0.5, L, r,
				Color(1.0, 0.62, 0.24, (0.46 - 0.10 * float(k)) * tail))
		_draw_arc_fan(ci, a0, lerp(a0, a1, e), R, 0.42 * tail, 0.72)
		var a: float = lerp(a0, a1, e)
		_draw_blade(ci, pos + Vector2.from_angle(a) * R, a + PI * 0.5, L, r)
		return

	# ── V 字斩：两刀各占一半时间
	var local: float = fmod(u, 0.5) / 0.5          # 当前这一刀的进度 0 → 1
	var e2: float = 1.0 - pow(1.0 - local, 2.4)
	var second: bool = u >= 0.5
	var sa0: float = (face - 1.05) if second else (face + 1.05)
	var sa1: float = (face - 0.16) if second else (face + 0.16)
	if second:
		# 第一刀已经收完，留在场上当 V 的那一边
		_draw_arc_fan(ci, face + 1.05, face + 0.16, R, 0.26 * tail, 0.70)
	for k in 2:
		var lk: float = maxf(0.0, local - 0.16 * float(k + 1))
		var ek: float = 1.0 - pow(1.0 - lk, 2.4)
		var ak: float = lerp(sa0, sa1, ek)
		_draw_ghost(ci, pos + Vector2.from_angle(ak) * R, ak + PI * 0.5, L, r,
			Color(1.0, 0.62, 0.24, (0.48 - 0.14 * float(k)) * tail))
	_draw_arc_fan(ci, sa0, lerp(sa0, sa1, e2), R, 0.42 * tail, 0.72)
	var aa: float = lerp(sa0, sa1, e2)
	_draw_blade(ci, pos + Vector2.from_angle(aa) * R, aa + PI * 0.5, L, r)


# 残影：只勾一条刀形（刃口 → 刀背），跟真刀一样的弧度，但没有刀镡 / 刀柄 / 高光
# ⚠ 别只填一块低 alpha 的橙色多边形：叠在近黑底上是一片【褐色贴纸】，
#   不像残影。必须再压一条亮白的刃口线，才有"钢扫过去"的感觉（2026-11-12）
func _draw_ghost(ci: CanvasItem, c: Vector2, ang: float, L: float, r: float,
		col: Color) -> void:
	if col.a <= 0.004:
		return
	var dir := Vector2.from_angle(ang)
	var perp := Vector2(-dir.y, dir.x)
	var half: float = L * 0.5
	var w: float = r * 0.135
	var root: Vector2 = c - dir * half
	var tip: Vector2 = c + dir * half
	var sof: float = L * clampf(float(slash_sori), 0.0, 0.40) * (1.0 if sori_in else -1.0)
	var n: int = 12
	var band := PackedVector2Array()
	var ke := PackedVector2Array()
	for i in n + 1:
		var t: float = float(i) / float(n)
		var p: Vector2 = root.lerp(tip, t) + perp * sof * sin(PI * t)
		band.append(p - perp * w * (1.0 - 0.55 * t))
		ke.append(p - perp * w * (1.0 - 0.55 * t) * 0.68)
	for i in range(n, -1, -1):
		var t: float = float(i) / float(n)
		var p: Vector2 = root.lerp(tip, t) + perp * sof * sin(PI * t)
		band.append(p + perp * w * (1.0 - 0.55 * t) * 0.46)
	ci.draw_colored_polygon(band, col)
	ci.draw_polyline(ke, Color(1.0, 0.94, 0.74, minf(col.a * 1.60, 0.95)), 2.4, true)


# 挥砍时扫出来的弧形刀气：从起手角到当前角的一圈渐隐扇形
func _draw_slash_arc(ci: CanvasItem, ang: float, rad: float) -> void:
	var u: float = 1.0 - _slash_t                 # 0 = 刚起手
	var fade: float = clampf(_slash_t * 2.2, 0.0, 1.0)
	_draw_arc_fan(ci, _slash_from, ang, rad, fade * (0.45 + 0.55 * u))


# 一段弧形刀气：几条同心的弧带，越靠外越亮
# ⚠ 别再画"一层低 alpha 的大扇形"：0.28 的橙在近黑背景上叠出来是 (0.28,0.17,0.05)，
#   眼睛看到的是【一片深灰暗扇】，不是刀气（2026-11-12 实测）。
func _draw_arc_fan(ci: CanvasItem, a0: float, a1: float, rad: float, gain: float,
		inner := 0.40) -> void:
	if a1 < a0:
		var tmp: float = a0
		a0 = a1
		a1 = tmp
	if a1 - a0 < 0.02 or gain <= 0.004:
		return
	var n: int = 20
	for k in 8:
		var fk: float = float(k) / 7.0            # 0 = 贴着球，1 = 外沿
		var rr: float = rad * lerp(inner, 1.0, fk)
		var arc_k := PackedVector2Array()
		for i in n + 1:
			var a: float = lerp(a0, a1, float(i) / float(n))
			arc_k.append(pos + Vector2.from_angle(a) * rr)
		ci.draw_polyline(arc_k, Color(1.0, 0.45, 0.10, (0.12 + 0.55 * fk) * gain),
			rad * 0.13, true)
	# 外沿一道亮弧
	var arc := PackedVector2Array()
	for i in n + 1:
		var a: float = lerp(a0, a1, float(i) / float(n))
		arc.append(pos + Vector2.from_angle(a) * rad)
	ci.draw_polyline(arc, Color(1.0, 0.78, 0.40, 0.85 * gain), rad * 0.055, true)


# 敌方脚下的两种地面特效，按 s["kind"] 分派：
#   kind 0 = 老的火舌（近身斩收尾用，画在球上面，跟以前一模一样）
#   kind 1 = 岩浆喷发（只有「带盾弹反」用，画在球下面，从地里冒出来裹住敌人）
#  ⚠ 用户 2026-11-12 明确：岩浆只给反击，近身斩那一下不许动 —— 别再统一成岩浆
func _draw_strikes(ci: CanvasItem, want: int) -> void:
	if not fx_on:
		return
	for s in _strikes:
		if int(s.get("kind", 0)) != want:
			continue
		if want == 1:
			_draw_magma_burst(ci, s)
		else:
			_draw_old_flame(ci, s)


# 老的那套：地面光环 + 几根往上窜的火舌（近身斩收尾，保持原样不要动）
func _draw_old_flame(ci: CanvasItem, s) -> void:
	var u: float = float(s["t"]) / maxf(float(s["life"]), 0.001)
	if u >= 1.0:
		return
	var p: Vector2 = s["pos"]
	var k: float = 1.0 - u
	var grow: float = 0.35 + 0.65 * (1.0 - pow(1.0 - u, 2.0))

	# 地面光环
	ci.draw_circle(p, 46.0 * grow, Color(1.0, 0.30, 0.03, 0.22 * k))
	ci.draw_arc(p, 46.0 * grow, 0.0, TAU, 26, Color(1.0, 0.66, 0.22, 0.55 * k), 3.0)

	# 窜起来的火舌：几根向上（-y）的尖，高度随时间先涨后收
	var rise: float = 78.0 * grow
	for i in 6:
		var bx: float = (float(i) - 2.5) * 12.0
		var h: float = rise * (0.55 + 0.45 * sin(float(i) * 1.9 + _pulse * 9.0))
		var bw: float = 7.5 * k
		var base_p: Vector2 = p + Vector2(bx, 14.0)
		var tip: Vector2 = base_p + Vector2(bx * 0.35, -h)
		ci.draw_colored_polygon(
			PackedVector2Array([
				base_p + Vector2(-bw, 0), tip, base_p + Vector2(bw, 0)]),
			Color(1.0, 0.30, 0.02, 0.62 * k))
		ci.draw_colored_polygon(
			PackedVector2Array([
				base_p + Vector2(-bw * 0.45, 0), tip + Vector2(0, h * 0.28),
				base_p + Vector2(bw * 0.45, 0)]),
			Color(1.0, 0.90, 0.60, 0.78 * k))


# 岩浆喷发（美术规格：一次 0.92 秒）
func _draw_magma_burst(ci: CanvasItem, s) -> void:
	var tex_col := _magma_tex("fx_magma_column_v1")
	var tex_head := _magma_tex("fx_magma_head_v1")
	var tex_cra := _magma_tex("fx_magma_crater_v1")
	var tex_emb := _magma_tex("fx_magma_ember_v1")
	if tex_col == null or tex_cra == null:
		return
	var H0: float = maxf(magma_h, 40.0)

	var t: float = float(s["t"])
	if t >= float(s["life"]):
		return
	var base: Vector2 = s["pos"] + Vector2(0.0, 34.0)   # 落到球的底缘附近，才像从脚底下的地里出来
	var H: float = H0 * float(s.get("k", 1.0))
	var sc: float = H / 300.0          # 规格是按 300px 柱子写的，这里整体缩放
	var sd: float = float(s.get("seed", 0.0))

	# ── ① 地面裂口：全程都在，掐灭之后只剩余温
	var cra: float = 1.0
	if t >= 0.50:
		cra = lerpf(0.55, 0.22, clampf((t - 0.50) / 0.42, 0.0, 1.0))
	var kick: float = 1.0 if t >= 0.10 else lerpf(0.70, 1.0, t / 0.10)
	var cw: float = H * 0.95 * kick
	var ch: float = cw * 0.50
	# 锚点：纹理里椭圆心在 0.52 高度处
	ci.draw_texture_rect(tex_cra,
		Rect2(base.x - cw * 0.5, base.y - ch * 0.52, cw, ch), false,
		Color(1.0, 1.0, 1.0, cra))

	# ── ② 柱体：0.10 才开始往上喷，0.38-0.50 保持高度淡出（不回落）
	var hh: float = 0.0
	var wk: float = 0.62
	var ba: float = 1.0
	if t < 0.10:
		hh = H * 0.16 * (t / 0.10)          # 起鼓：先鼓一个矮胖的根
		wk = 0.92
		ba = clampf(t / 0.05, 0.0, 1.0)
	elif t < 0.30:
		var k: float = (t - 0.10) / 0.20
		var ek: float = 1.0 - pow(1.0 - k, 3.0)      # easeOutCubic：起步极快、到顶减速
		hh = H * ek
		wk = 0.62 + 0.38 * ek
	elif t < 0.50:
		hh = H
		wk = 1.0
		if t >= 0.38:
			ba = 1.0 - (t - 0.38) / 0.12             # 120ms 掐灭，不是慢慢熄
	var col_w: float = hh * 0.5 * wk * maxf(magma_w, 0.2)
	if hh > 1.0:
		ci.draw_texture_rect(tex_col,
			Rect2(base.x - col_w * 0.5, base.y - hh, col_w, hh), false,
			Color(1.0, 1.0, 1.0, ba))

	# ── ③ 顶端熔团：到顶那 80ms 撑开 1.0 → 1.22
	#  ⚠ 别在这里画"白闪大圆"：近白的低 alpha 圆叠在暗背景上是一块【灰圆饼】，
	#    看着像贴了张贴纸（2026-11-12 实测）。熔团贴图本身已经够亮，不需要补光
	if t >= 0.10 and t < 0.50 and tex_head != null:
		var grow: float = clampf((t - 0.30) / 0.08, 0.0, 1.0)
		var hs: float = 128.0 * sc * lerpf(0.92, 1.22, grow)
		var hy: float = base.y - hh - hs * 0.12
		ci.draw_texture_rect(tex_head,
			Rect2(base.x - hs * 0.5, hy - hs * 0.5, hs, hs), false,
			Color(1.0, 1.0, 1.0, ba))

	# ── ④ 飞溅：到顶之后从柱头往下掉，纯按时间算，不用存粒子
	if tex_emb != null and t >= 0.28:
		var u2: float = clampf((t - 0.28) / 0.64, 0.0, 1.0)
		for i in 6:
			var ang: float = sd + float(i) * 1.7
			var vx: float = cos(ang) * (120.0 * sc)
			var vy0: float = -260.0 * sc
			var px: float = base.x + vx * u2
			var py: float = (base.y - H * 0.92) + vy0 * u2 + 0.5 * 1500.0 * sc * u2 * u2
			var ea: float = 1.0 - u2
			var es: float = (16.0 + 12.0 * absf(sin(ang * 2.3))) * sc
			ci.draw_texture_rect(tex_emb,
				Rect2(px - es * 0.5, py - es * 0.5, es, es), false,
				Color(1.0, 1.0, 1.0, ea))


# 岩浆贴图按需加载：缺文件就返回 null，画的时候静默跳过（不会让整个球加载失败）
func _magma_tex(nm: String) -> Texture2D:
	if _magma_cache.has(nm):
		return _magma_cache[nm]
	var path: String = "res://fx/magma/%s.png" % nm
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path)
	_magma_cache[nm] = tex
	return tex


func _draw_shots(ci: CanvasItem) -> void:
	if _shots.is_empty():
		return
	var rr: float = maxf(fire_radius, 2.0)
	var gs: float = maxf(glow_scale, 0.05)
	for s in _shots:
		var p: Vector2 = s["pos"]
		var d: Vector2 = s["dir"]
		var perp := Vector2(-d.y, d.x)
		var t: float = float(s["t"])
		var seed: float = float(s.get("seed", 0.0))
		var trail: Array = s["trail"]

		# ── 拖尾（画在本体下面）
		if fx_on and trail.size() >= 2:
			_draw_flame_trail(ci, trail, perp, rr, gs, seed, t)

		# ── 外发光：大而软，多层低 alpha 累积，不能有硬边
		for k in 5:
			var sc: float = 3.90 - float(k) * 0.60
			var al: float = 0.026 + float(k) * 0.018
			ci.draw_circle(p, rr * sc * gs, Color(1.0, 0.26, 0.03, al))
		var pk: float = 0.5 + 0.5 * sin(t * 21.0 + seed)
		ci.draw_circle(p, rr * (1.86 + 0.14 * pk) * gs, Color(1.0, 0.46, 0.09, 0.30))

		# ── 火身：不规则轮廓（光滑圆看着像灯泡，必须让边在抖）
		var body := PackedVector2Array()
		var n: int = 20
		for i in n:
			var a: float = TAU * float(i) / float(n)
			var w: float = 1.0 \
				+ 0.17 * sin(a * 5.0 + t * 26.0 + seed) \
				+ 0.10 * sin(a * 9.0 - t * 17.0 + seed * 2.1)
			body.append(p + Vector2(cos(a), sin(a)) * rr * 1.34 * w * gs)
		ci.draw_colored_polygon(body, Color(1.0, 0.50, 0.09, 0.88))

		# ── 白热核：前圆钝、后拖长的彗星头。用规则椭圆会像灯泡的磨砂玻璃
		var hot := PackedVector2Array()
		var m: int = 18
		var ang: float = d.angle()
		for i in m:
			var a: float = TAU * float(i) / float(m)
			var fwd: float = cos(a)                       # 1 = 迎风面
			var longi: float = 0.92 if fwd >= 0.0 else 0.92 + 0.56 * (-fwd)
			var w: float = 1.0 + 0.11 * sin(a * 4.0 + t * 31.0 + seed)
			hot.append(p + Vector2(fwd * longi, sin(a) * 0.66).rotated(ang) * rr * w * gs)
		ci.draw_colored_polygon(hot, Color(1.0, 0.99, 0.90, 1.0))
		# 核心里再压一层更白的亮心，火焰才有"芯"
		ci.draw_circle(p + d * rr * 0.10, rr * 0.46 * gs, Color(1.0, 1.0, 0.98, 0.90))

		# ── 迎风面那道白色月牙（原素材最具辨识度的特征）
		ci.draw_arc(p, rr * 1.02 * gs, ang - 0.82, ang + 0.82, 14,
			Color(1.0, 1.0, 0.98, 0.94), maxf(2.0, rr * 0.16))


# 拖尾：沿历史采样点连成一条「越远越细越暗、还会左右摆」的火带。
# ⚠ 两个坑都踩过：
#   ① 直接拿每帧位置画圆 → 一串糖葫芦（帧间距 11px、圆却只有 3px）
#   ② 把圆加密到 6px 一段 → 台阶更细了但还在：相邻两段半径不同，
#      重叠处就是一排同心弧，放大看像"摞起来的盘子"
#   所以要一次画成【顶点带渐变的四边形带】：左边界从头到尾 + 右边界从尾到头
#   拼成一个简单多边形，一个 draw_polygon 出来，边缘天然平滑
func _draw_flame_trail(ci: CanvasItem, trail: Array, perp: Vector2,
		rr: float, gs: float, seed: float, t: float) -> void:
	var pts: Array = []
	for i in range(1, trail.size()):
		var a: Vector2 = trail[i - 1]
		var b: Vector2 = trail[i]
		var seg: int = maxi(1, int(a.distance_to(b) / 9.0))
		for k in seg:
			pts.append(a.lerp(b, float(k) / float(seg)))
	pts.append(trail[trail.size() - 1])

	var tot: int = pts.size()
	if tot < 2:
		return

	# 两侧边界 + 每点的进度 u（0 = 尾端，1 = 本体）
	var lp := PackedVector2Array()
	var rp := PackedVector2Array()
	var us := PackedFloat32Array()
	var last: float = float(tot - 1)
	for i in tot:
		var u: float = float(i) / last
		var tp: Vector2 = pts[i]
		# 摆动用低频、小幅度：高频大摆会扭成章鱼触手
		tp += perp * ((1.0 - u) * rr * 0.26 * sin(u * 4.2 - t * 7.0 + seed))
		# 毛边：边缘一抖才像火。光滑边是液体，不是火
		var jag: float = 1.0 + 0.42 * sin(float(i) * 1.9 + seed * 3.0) * (1.0 - u * 0.4)
		# 「一坨一坨」的节律：均匀收细的带子看着像刀片，火是分段窜的
		var lump: float = 0.74 + 0.26 * sin(u * 11.0 - t * 8.0 + seed)
		var rad: float = rr * (0.12 + 1.18 * pow(u, 1.70)) * gs * jag * lump
		lp.append(tp - perp * maxf(rad, 0.5))
		rp.append(tp + perp * maxf(rad, 0.5))
		us.append(u)

	_band(ci, lp, rp, us, 0)     # 外层：暗红 → 橙
	_band(ci, lp, rp, us, 1)     # 内芯：更窄、更亮


# 画一条从尾到头的火带。kind=0 用整条宽度，kind=1 收到 35%
func _band(ci: CanvasItem, lp: PackedVector2Array, rp: PackedVector2Array,
		us: PackedFloat32Array, kind: int) -> void:
	var n: int = us.size()
	var verts := PackedVector2Array()
	var cols := PackedColorArray()
	verts.resize(n * 2)
	cols.resize(n * 2)
	for i in n:
		var u: float = us[i]
		var a: Vector2 = lp[i]
		var b: Vector2 = rp[i]
		if kind == 1:
			var m: Vector2 = (a + b) * 0.5
			a = m.lerp(a, 0.45)
			b = m.lerp(b, 0.45)
		var c: Color = _trail_col(u, kind)
		verts[i] = a
		cols[i] = c
		verts[n * 2 - 1 - i] = b
		cols[n * 2 - 1 - i] = c
	ci.draw_polygon(verts, cols)


func _trail_col(u: float, kind: int) -> Color:
	# 尾端 alpha 必须真降到 0，不然末梢会挂一个死方块；
	# 靠近本体要高亮黄白，火才有"芯"，否则跟暗红叠成土黄
	if kind == 1:
		return Color(1.0, 0.96, 0.68, 0.02 + 0.72 * pow(u, 1.30))
	return Color(1.0, 0.26, 0.03, 0.03 + 0.46 * pow(u, 1.00))


func _draw_ember(ci: CanvasItem) -> void:
	if not fx_on:
		return
	for e in _ember:
		var k: float = 1.0 - float(e["t"]) / maxf(float(e["life"]), 0.001)
		var p: Vector2 = e["pos"]
		ci.draw_circle(p, 3.4 * k + 0.8, Color(1.0, 0.42, 0.06, 0.30 * k))
		ci.draw_circle(p, 1.7 * k + 0.5, Color(1.0, 0.94, 0.70, 0.90 * k))


func phase_text() -> String:
	if _prep_t > 0.0:
		return "蓄力 %.0fs" % ceil(_prep_t)
	if _burst_t > 0.0:
		return "火雨中 %.0fs" % ceil(_burst_t)
	if _rest_t > 0.0:
		return "收火 %.0fs" % ceil(_rest_t)
	if skill_blocked():
		return "被封技"
	if _target == null:
		return "搜寻中"
	return "蓄火"


# 数据栏的「当前 buff」：基类那套只认 shield_charges（宇宙球的次数盾），
# 塔露拉用的是自己那套「层数 + 按比例吸伤」的火焰水晶，所以这里补一条。
# ⚠ 加在 super 后面：基类已经处理了灼烧 / 脆弱 / 禁锢这些通用状态
func hud_buffs() -> Array:
	var out: Array = super.hud_buffs()
	if alive and _guard_t > 0.0 and sh_guard_cut > 0.0:
		# 余波是「正在往下掉」的东西：胶囊上直接写此刻还剩多少免伤，
		# 人一眼能看出它什么时候没用（不用去记 90% → 0 的曲线）
		var k: float = clampf(_guard_t / maxf(sh_guard_sec, 0.01), 0.0, 1.0)
		out.push_front(["免伤 %d%%" % int(round(clampf(sh_guard_cut * k, 0.0, 0.95) * 100.0)),
			Color(1.0, 0.86, 0.42)])
	if alive and _sh_layers > 0:
		# 插到最前面：护盾是她最要紧的状态，应该第一个被看到
		out.push_front(["火盾 %d/%d" % [_sh_layers, maxi(1, int(sh_max))],
			Color(1.0, 0.55, 0.35)])
	return out


# 数据栏的「技能冷却」三条（用户 2026-11-15：右侧要看得到自己的 CD 在转）。
# 火雨是一个状态机：蓄力(prep) → 火雨(burst) → 收火(rest)，三段都归到「火雨」这一条上，
# 只是把总时长换成对应那一段的，进度条才不会跳。
func hud_skills() -> Array:
	if not alive:
		return []
	var fire_left := 0.0
	var fire_total := 1.0
	if _prep_t > 0.0:
		fire_left = _prep_t
		fire_total = maxf(prep_len, 0.1)
	elif _burst_t > 0.0:
		fire_left = _burst_t
		fire_total = maxf(burst_len, 0.1)
	else:
		fire_left = _rest_t
		fire_total = maxf(burst_cd, 0.1)

	var out: Array = [{"name": "火雨", "left": fire_left, "total": fire_total}]

	# 用户 2026-11-15：「塔露拉球下方不用显示太刀反击的 cd，而是刷盾的 cd，
	# 你想想是不是，有盾才能反击」
	# 对，反击真正的闸门不是那 1 秒，是【有没有盾】—— `on_damage_taken` 一进门
	# 就判 `_sh_layers <= 0` 直接返回，没盾既不还刀也不吸伤。那 1 秒冷却只是
	# 「刚花掉一层之后的余韵」，看它没有意义；该看的是下一层什么时候攒回来。
	# 所以这一条改成刷盾：left = 下一层还要攒多久，进度条 = 攒了多少。
	var cap: int = maxi(1, int(sh_max))
	var gain: float = maxf(sh_gain, 0.05)
	if _sh_layers >= cap:
		# 满层就别再倒数了，写「满层」——比一个永远 0.0 秒的「就绪」好读
		out.append({"name": "刷盾", "left": 0.0, "total": gain, "note": "满层"})
	else:
		out.append({"name": "刷盾", "left": clampf(gain - _sh_t, 0.0, gain),
			"total": gain})

	if atk_on:
		out.append({"name": "近身斩", "left": _atk_cd_t, "total": maxf(atk_cd, 0.05)})
	return out


func codex_intro() -> String:
	var guard := ""
	if sh_guard_on and sh_guard_cut > 0.0:
		guard = "挡完还会残留一段免伤（%.0f%% 起、%.1f 秒内线性降到 0），" % [
			clampf(sh_guard_cut, 0.0, 0.95) * 100.0, maxf(sh_guard_sec, 0.0)]
	return ("开局蓄力 10 秒后放火雨大招，之后每 15 秒一轮；开场就带着三层火焰水晶护盾，"
		+ "之后每 3 秒再攒一层，每层替她挡下六成伤害，" + guard
		+ "被打中还会无视距离回一刀（每秒最多一刀）：太刀下劈、对手脚下窜火并挂上灼烧。")


func codex_points() -> Array:
	return [
		"开局蓄力 %.1f 秒，之后每轮「%.1f 秒火雨 + %.1f 秒冷却」" % [prep_len, burst_len, burst_cd],
		"前 %.1f 秒：一排 %d 颗、每 %.2f 秒一排" % [phase2_at, int(wave_n_a), wave_gap_a],
		"之后加压：一排 %d 颗、每 %.2f 秒一排" % [int(wave_n_b), wave_gap_b],
		"火雨永远水平从左往右扫，整排以塔露拉的高度为中线下压",
		"纵向间距 %.0f，中间那颗和球始终齐平" % wave_spacing,
		"每颗 %.1f 伤害，命中挂 %d 层灼烧" % [fire_damage, int(burn_add)],
		"火球速度 %.0f px/s，能飞 %.0f px" % [fire_speed, fire_range],
		"护盾每 %.1f 秒攒一层、最多 %d 层，每层挡下 %.0f%% 伤害；开局就带着 %d 层"
			% [sh_gain, int(sh_max), sh_cut * 100.0, clampi(int(round(sh_start)), 0, maxi(1, int(sh_max)))],
		"每挡下一次，还额外获得 %.0f%% 免伤、在 %.1f 秒内线性降到 0"
			% [0.0 if not sh_guard_on else sh_guard_cut * 100.0, maxf(sh_guard_sec, 0.0)],
		"被打中回一刀（每 %.1f 秒最多一次，冷却里只挡不还）：%.0f 伤害 + %d 层灼烧，无视距离"
			% [counter_cd, slash_dmg, int(slash_burn)],
		"敌人进 %.0f px 就出一刀（每 %.1f 秒一刀）：横斩 / V 字斩 / 刺 随机，%.0f 伤害都一样"
			% [atk_range, atk_cd, atk_dmg],
		"灼烧每层每跳 %.2f 伤害，最多 %d 层，每层烧 %.1f 秒" % [burn_dmg, int(burn_cap), burn_life],
		"释放时响火雨呼啸，火球真打到人才响爆炸声",
		"火球、护盾、太刀全是画出来的，不吃贴图，窗口缩放不会糊",
	]
