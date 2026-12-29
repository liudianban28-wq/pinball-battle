extends Node2D

# ═══════════════════════════════════════════════════════════════
#  弹球对战 · 战斗场
#
#  每个球是独立脚本（balls/ 目录），自己的特殊规则写在球里。
#  这里只负责：场地、运动、碰撞解算、绘制、判定。
# ═══════════════════════════════════════════════════════════════

const VIEW_SIZE := Vector2(1080, 1920)   # 版面设计尺寸（9:16，抖音竖屏）

# UI 视觉令牌 + 板体/角标工厂（规范见 _工具/设计规范_视觉.md）
#   ⚠ 所有界面颜色只能从 UIS 取，不许就地写死 hex
const UIS := preload("res://ui_style.gd")

# 场地是正方形，边长可以自己设。ARENA 永远从 (0,0) 开始，
# 屏幕上放哪儿由 world_off / arena_screen 决定，这样换大小不用改任何碰撞代码
const ARENA_MIN := 400.0
const ARENA_MAX := 2000.0
# 三档差距拉得比较开：小号挤成贴身肉搏，大号能拉开距离跑位（中号保持原来的 820）
const ARENA_PRESETS := [560.0, 820.0, 1400.0]      # 小 / 中 / 大
const ARENA_PRESET_NAMES := ["小", "中", "大"]
var arena_side := 820.0            # 当前场地边长（设计单位）
var arena_custom := false          # 是不是「自定义」那一档
var ARENA := Rect2(0, 0, 820, 820)

# 实际可用尺寸。窄屏时版面横向居中；宽屏时场地放大、右边留出数据栏
var view_size := Vector2(1080, 1920)
var origin := Vector2.ZERO        # 竖屏页面的居中偏移
var page_wide := false            # 名单页铺满整个窗口（参数页/图鉴页仍按 1080 居中）
var wide := false                 # 是否宽屏布局（全屏一般就是）
var codex_page = null             # 当前图鉴页对象（codex.gd 的实例）。main 得攥着它，
                                  # 不然 RefCounted 没人引用就被回收，按钮回调全变野指针
var rogue_page = null             # 当前肉鸽页对象（rogue.gd 的实例）。同上，得攥着
var world_zoom := 1.0             # 场地的绘制缩放（不影响物理）
var world_off := Vector2.ZERO     # 场地的绘制偏移
var arena_screen := Rect2()       # 场地在屏幕上的位置
# ── 屏幕震动（太阳舞开大那一下）
#   ⚠ 只歪【画面】：走 Viewport.canvas_transform 整体平移，
#     world_off / arena_screen 一个像素都不动 —— 那两个是物理和裁剪的基准，
#     一抖全场判定、光效裁剪都跟着歪，那才叫 bug
var shake_amp := 0.0              # 这一震的振幅（像素）
var shake_t := 0.0                # 还剩几秒
var shake_dur := 0.0              # 一共几秒（算衰减用）
var _shake_on := false            # 现在是不是歪着（收尾要精确复位一次）
var panel_rect := Rect2()         # 宽屏右侧数据栏区域
var hud_scroll := 0.0             # 数据栏往下翻了多少
var hud_max_scroll := 0.0         # 最多能翻多少（球卡总高 - 可视高度）

const HUD_SCROLL_STEP := 300.0    # 滚一格走多少像素（一格大约滚半张卡，滚到底不用拧十几下）

# ── 残影血条（ghost bar / damage delay bar）
#   用户 2026-11-15：「血条会降低，降低部分变成另一个颜色，伤害断了以后这个颜色再快速降落」，
#   要的是《绝区零》《黑神话》那种。业界叫 ghost health bar。
#   机制：主条（真血）立刻掉；掉掉的那一截用深红留在原地，
#        伤害一断 0.35 秒后，残影按固定速度快速追到真血位置。
#   ⚠ 连打时残影会一直挂着（每挨一下就把计时归零），不会一下一下地闪
const GHOST_HOLD := 0.5          # 伤害停掉多久之后残影才开始追（秒，用户 2026-11-15 改 0.5）
const GHOST_RATE := 0.6           # 追得多快：每秒追掉「最大血量的百分之几」
const GHOST_MIN_RATE := 12.0      # 但是每秒至少追这么多点，免得小血量的球追半天
const GHOST_COLOR := Color("#8f2b2f")   # 残影颜色（深红）
const GHOST_COLOR_LIGHT := Color("#d9695f")  # 主条本身就很暗的球用这个（见绘制处注释）
var _ghost: Dictionary = {}       # ball -> Vector2(残影血量, 已经停伤多久)

# ── 调试用：按类别屏蔽绘制，只给性能采样脚本（性能.gd）临时打开用。
# 正常运行恒为 0，所有 if 都不成立，画面和行为与原来一字不差
const MUTE_UNDER := 1     # 球底下那层：冰雾、火路、霜痕、激光柱
const MUTE_BODY := 2      # 球体本身 + 队伍光环
const MUTE_EXTRA := 4     # 球的自定义特效（剑、爪、音符环、冰冻外壳…）
const MUTE_TEXT := 8      # 血量数字 + 名字
const MUTE_FLOAT := 16    # 飘字
const MUTE_BG := 32       # 背景网格 + 宽屏那圈全屏光晕
var dbg_mute := 0

const MIN_SPEED := 70.0        # 速度下限，防止越弹越慢最后停住
const NO_HIT_LIMIT := 7.0      # 长时间无接触就轻推一下方向
const TIME_LIMIT_DEFAULT := 90.0   # 默认单局上限，超时按剩余血量比例判胜
const SEP_GAP := 8.0           # 碰撞后两个球之间强制留出的缝隙

# 名单页上可选的对局时长，0 = 不限时
const TIME_CHOICES := [60.0, 90.0, 120.0, 180.0, 0.0]

# ── 队伍
# team = 0 表示没队伍（各自为战）；1..4 是四个队。
# 同队之间伤害全部不结算，但物理碰撞照旧
const TEAM_MAX := 4
const TEAM_COLORS := [
	Color("#3d8bff"),   # 1 蓝
	Color("#ff8a3c"),   # 2 橙
	Color("#46d98a"),   # 3 绿
	Color("#c46bff"),   # 4 紫
]
const TEAM_NAMES := ["蓝队", "橙队", "绿队", "紫队"]


# 队伍编号 → 颜色。0（没队伍）返回一个灰色，调用方自己判断要不要画
func team_color(t) -> Color:
	var i: int = int(t)
	if i >= 1 and i <= TEAM_MAX:
		return TEAM_COLORS[i - 1]
	return Color("#6b6b75")


# 队伍编号 → 名字。0 显示「无」
func team_name(t) -> String:
	var i: int = int(t)
	if i >= 1 and i <= TEAM_MAX:
		return TEAM_NAMES[i - 1]
	return "无"

# 战斗中右上角那个退出按钮的尺寸
const EXIT_W := 224.0
const EXIT_H := 64.0
const TOP_BAR := 96.0          # 宽屏时在顶部留出的一条，专门放退出按钮

# 碰撞后法向速度至少要占恒定速度的这个比例，保证能分开
# 1.0 就是完全不减速；这里只保证方向，速度大小始终恒定
const SEP_NORMAL_RATIO := 0.42

var wall_jitter := 0.14        # 撞墙随机偏角（弧度）
var time_limit := TIME_LIMIT_DEFAULT   # 本局时长上限，0 = 不限时

var balls: Array = []
var floats: Array = []
# 碎伤害飘字累计：挨打的球 → 还没攒到 0.1 的伤害（见 _dmg_float_push；2026-12-16）
var dmg_float_acc: Dictionary = {}

# ── 字体排版的省法（2026-11-13 混战掉帧排查留下的）─────────────────
# 掉帧的真凶不是球的特效，是【动态字体的字号种类】。
#   微软雅黑这类 SystemFont 是现场光栅化字形的，每一种字号都要在图集里
#   单独占一块；字号种类一多，图集就会反复扩容、整张重新上传，
#   表现出来就是一帧忽然多花十几毫秒（实测：同一场面
#   飘字字号 21 种 → 每帧 12.3ms；收敛成 1 种 → 2.7ms，GPU 始终只有 0.2ms）。
# 所以下面两件事要守住：
#   ① 飘字字号只能取 FLOAT_SIZES 里那几档，不许再 int(randf_range(30,50))；
#   ② 血量字号量化到偶数档，不许每颗球各算各的。
const FLOAT_SIZES := [30, 34, 38, 42, 46]


# 取一个飘字字号。只允许从 FLOAT_SIZES 里取 —— 所有飘字（掉血、回血）都必须走这里，
# 不许在球脚本里再写 int(randf_range(...))，那等于把字号种类又放出去了。
#   low_i / high_i 是下标范围，用来让回血字比掉血字小一点（档位还是同一批）
func float_size(low_i: int = 0, high_i: int = -1) -> int:
	var a: int = clampi(low_i, 0, FLOAT_SIZES.size() - 1)
	var b: int = (FLOAT_SIZES.size() - 1) if high_i < 0 else clampi(high_i, a, FLOAT_SIZES.size() - 1)
	return int(FLOAT_SIZES[randi_range(a, b)])


# 往屏幕上冒一个飘字。字形、漂移、字号档位全部跟掉血飘字同一套，
# 只是颜色和文字由调用方给 —— 回血要绿字（用户 2026-11-25：「海皇回血的数字呢」）。
#   at  = 世界坐标（球心就够，这里自己往上偏一个球身）
#   txt = 显示文字，自带符号（"-4.5" / "+4.5"）
#   col = 颜色；回血传绿，掉血缺省红
#   size_i = FLOAT_SIZES 的下标（回血字用小一档，别盖住满屏伤害数字）
func float_text(at: Vector2, txt: String, col: Color, size_i: int = 2) -> void:
	floats.append({
		"pos": at + Vector2(rng.randf_range(-56, 56), rng.randf_range(-40, 10)),
		"text": txt,
		"life": 0.9,
		"max": 0.9,
		"vx": rng.randf_range(-80, 80),
		"rise": rng.randf_range(64, 150),
		"size": float_size(size_i, size_i),
		"col": col,
	})


# 回血飘字：绿字带 + 号，字号比掉血小一档（回血一次能冒好几个，别盖住满屏伤害数字）
#   ⚠ 掉血走 damage() 里那一段（红字），回血走这里 —— 两条路唯一的区别就是颜色
func float_heal(at: Vector2, amount: float) -> void:
	if amount <= 0.0:
		return
	float_text(at, "+" + _fmt_hp(amount), Color(0.44, 0.96, 0.55), 2)


# ── 伤害飘字（2026-12-16 用户要求）：扣血一直是 0.01 精度（见 _q / damage()），
#   以前飘字对不足 0.1 的伤害被 _fmt_hp 的 0.1 下限兜成「-0.1」，0.02 打一下也显示 -0.1，
#   看着像减伤白挂了。现在：
#   · ≥0.1 的伤害照旧：一下一个数
#   · <0.1 的碎伤害按【挨打的球】攒着，每攒满 0.1 才冒一个「-0.1」，零头留着继续攒
#     （例：0.02 ×5 = 0.1 → 冒一个 -0.1）
const DMG_FLOAT_STEP := 0.1


func _dmg_float_push(target, amount: float) -> void:
	if amount <= 0.0:
		return
	# ⚠ 随机数先照常抽完（不管这次冒不冒字），保持和以前同一条随机序列 —— 老种子结果不乱
	var p: Vector2 = target.pos + Vector2(rng.randf_range(-80, 80), -target.radius - 6 + rng.randf_range(-44, 44))
	var vx: float = rng.randf_range(-92, 92)
	var rise: float = rng.randf_range(56, 168)
	var fsz: int = float_size()
	var show_amt: float = amount
	if amount < DMG_FLOAT_STEP - 0.0005:
		var acc: float = _q(float(dmg_float_acc.get(target, 0.0)) + amount)
		if acc < DMG_FLOAT_STEP - 0.0005:
			dmg_float_acc[target] = acc
			return
		dmg_float_acc[target] = _q(acc - DMG_FLOAT_STEP)
		show_amt = DMG_FLOAT_STEP
	floats.append({
		"pos": p,
		"text": "-" + _fmt_hp(show_amt),
		"life": 0.9,
		"max": 0.9,
		# 每个飘字自己飘自己的：水平漂移、上浮快慢、字号都随机一点，
		# 一次吃好几颗子弹的时候就是散开的一把红字，而不是压在同一个点上
		"vx": vx,
		"rise": rise,
		# ⚠ 字号只能取 FLOAT_SIZES 那几档（差 4px 肉眼看不出来），
		#   原来 int(randf_range(30, 50)) 会出 21 种字号，动态字体图集会被
		#   反复撑大重传 —— 每一档都是实打实的掉帧（见 FLOAT_SIZES 的注释）
		"size": fsz,
	})

# 球名宽度的缓存：名字不变、字号固定 26 → 一辈子量一次就够。
#   原来每帧每颗球都要 font.get_string_size 一遍，28 颗球就是 28 次文本排版
var _name_w: Dictionary = {}

# ── 参赛者 vs 场上实体 ──────────────────────────────────────────
# ⚠ balls 里现在可能有两种东西：
#   ① 参赛者 —— 名单上的球，进存档、进结算、算 Rating
#   ② 附属实体 —— 大圣亡语变出来的「毛猴」这种：它在场上是真的球
#      （能被 AoE 打到、能撞人、有自己的血），但它只是某个参赛者的一部分，
#      **不算参赛者**：不进名单、不算 Rating、不占命中率分母、
#      不出现在侧边数据卡、也不影响「还剩几方」。
# 所以凡是「把 balls 当参赛者集合」的地方，一律走 players()。
func players() -> Array:
	var out: Array = []
	for b in balls:
		if not b.is_minion:
			out.append(b)
	return out


# 把场上的附属实体（毛猴）清出去。
# 它们只在战斗中存在：一离开战斗就该消失，
# 不然会混进名单页、图鉴、结算这些「按 balls 当参赛者」的地方。
func _purge_minions() -> void:
	var keep: Array = []
	for b in balls:
		if b.is_minion:
			continue
		keep.append(b)
	if keep.size() != balls.size():
		balls = keep


# 生成一个附属实体（毛猴这种）。它在场上是真的球：能被 AoE 打到、能撞人、
# 有自己的血；但它不算参赛者（players() 会把它滤掉），也不进存档。
# ⚠ 只有大圣的亡语会调它。调用方负责把 team / hp / radius 都填好。
func spawn_minion(m) -> void:
	if m == null:
		return
	m.world = self
	balls.append(m)
	m.on_spawn()
	# 毛猴也要进回放：分配录制编号、进声明表
	if rec_on:
		_rec_alloc_id(m)

# 无血量、不可索敌的场上道具，不和参赛球共用碰撞或存档列表。
var contact_props: Array = []
const MIMIC := preload("res://entities/mimic.gd")
var mimic := MIMIC.new()

var state := "setup"
var winner_name := ""
# 胜方的 key（队伍是 int，散人是球本身；全灭时是 null）。收尾音乐靠它判断谁赢了
var winner_side = null
var over_time := 0.0
var game_time := 0.0
var death_count := 0             # 本局已经死了几个（给死亡顺位编号用）
var no_hit := 0.0

# ═══ 对局种子与回放录制（2026-11-04）═══
var battle_seed: int = 0         # 本局种子码（结果页显示、写进每场记录）
var next_seed: int = -1          # 名单页输入的下一局种子（-1 = 随机摇）
# 对局码里带的名单：[{name, team}]。空 = 老行为，用当前上场名单
var next_seed_names: Array = []
# 种子局临时换掉的上场名单：开打前那份存这儿，回准备页换回来。
#   ⚠ 同时 _save_roster() 也认它 —— 临时名单一个字节都不许写进存档
var _lineup_stash: Array = []
var _rec_last_file := ""         # 刚写出去的回放文件名（每场记录里指回去）
var match_history: Array = []    # 每场一条 {seed,code,dur,winner,time,players,replay}
var seed_input: LineEdit = null  # 名单页上的种子输入框（引用，开战时读取）

# ═══ 做局搜索（2026-12-15）═══
#   在游戏里找一个满足「指定名单 + 指定赢家 + 赢家剩余血量」的种子。
#   做法：拿本场景自己反复 start_battle() + 手动推帧，找出就停；期间 embed_mode=true
#   关掉音效/退出钮/结算面板，rec_on=false 不落回放和记录
var hunt_running := false
var hunt_paused := false         # 点了暂停：结果保留，再点按钮接着搜
var hunt_btn_lock := 0           # 暂停后短暂锁按钮：防手滑/连点又开新搜索把结果清掉
var hunt_last_copied := ""       # 最近一次复制的内容（测试读它，不依赖剪贴板）
var hunt_balls: Array = []       # 选中的参赛球名
var hunt_winner := ""            # 指定的赢家名
var hunt_units: Array = []       # 参战球实例（整场搜索复用）
var hunt_target_hp := 20.0
var hunt_tol := 5.0
var hunt_diff_on := false       # 「双方最大血量差」勾选（勾上才多这一条搜索条件，2026-12-16）
# ⚠ 2026-12-16 修正口径：是【整局过程中】双方血量的最大差（过程量），不是开局 max_hp 的差
var hunt_diff := 0.0            # 阈值：正=胜者曾领先到这么多血；负=败者曾领先到这么多血
var hunt_diff_bad := false      # 「双方最大血量差」输入框里不是数字
var hunt_lead0 := 0.0           # 本局过程 max(hunt_units[0].hp − hunt_units[1].hp)
var hunt_lead1 := 0.0           # 本局过程 max(hunt_units[1].hp − hunt_units[0].hp)
const HUNT_HARD_CAP_SEC := 120.0   # 内部兜底：打满 120 秒还没死人 = 这局打不出结果，跳过（不是用户选项）
const HUNT_MAX_RESULTS := 12       # 找到 12 局就自动收手，免得无限跑下去
var hunt_seed := 0               # 当前在试的种子
var hunt_frames := 0
var hunt_tries := 0
var hunt_results: Array = []     # [{seed, code, hp, time}]
var hunt_status: Label = null
var hunt_result_box: VBoxContainer = null
var hunt_win_box: GridContainer = null
var hunt_ball_box: GridContainer = null
var hunt_target_edit: LineEdit = null
var hunt_tol_edit: LineEdit = null
var hunt_diff_edit: LineEdit = null
var hunt_diff_btn: Button = null
var hunt_start_btn: Button = null
var hunt_prev_embed := false
var hunt_prev_time_limit := 0.0
var hunt_ui_ms := 0

# 回放录制：15fps 快照 + 事件（弹射角度 / 技能方向），存 user://replays/
var rec_on := false
var rec_units: Array = []        # [{id,name,color}] 声明表（毛猴中途出现会追加）
var rec_frames: Array = []       # [[t,[[id,x,y,r,hp,shield],...]], ...]
var rec_events: Array = []       # [[t,"wall"/"hit"/"skill",id,角度(度),标签], ...]
var rec_last_t := 0.0
var rec_ids: Dictionary = {}     # 球实例 -> 录制编号（每局清空）
var rec_next_id := 0             # 下一可分配的录制编号

# ═══ URL 回放模式（网页端嵌入，2026-11-04）═══
# ?replay=1&seed=<种子>&a=<球A名>&b=<球B名>&time=<秒>&field=<场地边长>
# replay=1 时：跳过菜单直接开打、不建任何按钮、不响应任何输入。
# 桌面版没有 URL，用命令行 --urlquery="?replay=1&..." 或逐项 --replay=1 --seed=... 模拟
var embed_mode := false          # 回放模式开关
var embed_a := ""                # 球 A 的显示名（对不上就兜底用第一个球种）
var embed_b := ""                # 球 B 的显示名
var start_sides := 0       # 开战时场上有几方（同队算一方，没队伍的各算一方）

var trace := false
var trace_t := 0.0

var rng := RandomNumberGenerator.new()
var font: Font           # 桌面 = SystemFont（微软雅黑），网页 = 打包的 Noto Sans SC（见 _make_ui_font）
var ui_theme: Theme

# 界面上的「符号字」。网页端只有打包进来的 Noto Sans SC，没有 Segoe UI Symbol
# 那类符号字体，而下面这三个字符在 Noto Sans SC 里【根本没有字形】：
#   ✕ U+2715 / ▸ U+25B8 / ▾ U+25BE
# 结果就是网页上删除按钮的叉号、参数页折叠组前面那个三角，全变成豆腐块
# （玩家 2026-11-16 报的「删除的叉号是乱码」）。桌面端保持原样一个字不动，
# 网页端换成字库里确实有的等价符号：× U+00D7 / ▶ U+25B6 / ▼ U+25BC。
var SYM_X := "✕"                 # 删除按钮
var SYM_ARROW_CLOSED := "▸"      # 折叠组：收起
var SYM_ARROW_OPEN := "▾"        # 折叠组：展开

var ui: Control = null
var result_ui: Control = null
var exit_btn: Button = null    # 战斗中右上角的退出按钮

# 可选的球种脚本。加新球种就在这里登记一行
const BALL_TYPES := [
	preload("res://balls/steel_coil.gd"),
	preload("res://balls/assassin.gd"),
	preload("res://balls/cannon.gd"),
	preload("res://balls/shotgun.gd"),
	preload("res://balls/music.gd"),
	preload("res://balls/sonic.gd"),
	preload("res://balls/stone.gd"),
	preload("res://balls/first_snow.gd"),
	preload("res://balls/maodie.gd"),
	preload("res://balls/fire.gd"),
	preload("res://balls/sword.gd"),
	preload("res://balls/tornado.gd"),
	preload("res://balls/bani.gd"),
	preload("res://balls/mage_knight.gd"),
	preload("res://balls/cosmos.gd"),
	preload("res://balls/dasheng.gd"),
	preload("res://balls/queen_of_light.gd"),
	preload("res://balls/donghuang.gd"),
	preload("res://balls/mamba.gd"),
	preload("res://balls/johnny.gd"),
	preload("res://balls/talulah.gd"),
	preload("res://balls/elf.gd"),
	preload("res://balls/trident.gd"),
	preload("res://balls/curling.gd"),
	preload("res://balls/magician.gd"),
	preload("res://balls/anti_air.gd"),
	preload("res://balls/cage.gd"),
	preload("res://balls/snowball.gd"),
	preload("res://balls/ironman.gd"),
]

# 2026-11-26 用户：「把芙芙球移除球库吧，但是在代码里留着」
#   所以它【不进 BALL_TYPES】—— 球库图标、图鉴、参数页统统看不到它；
#   但脚本没删、预加载也留着：回放 URL 按名字还能造出来，
#   老存档里已经有的芙芙照样能读（_try_load 是按路径加载的）。
#   想把它放回球库：把这一行搬回上面的 BALL_TYPES 就行。
const HIDDEN_BALL_TYPES := [
	preload("res://balls/fufu.gd"),
]

# ── 球库 / 图鉴的分类（用户 2026-11-07：光之女皇单独一类「特种球」，
#    其余全部收进「精英球」并默认折起来）
#   2026-11-12 用户：塔露拉也归到「特种球」
#   2026-11-14 用户：芙芙也弄进「特种球」
#   2026-11-26 用户：芙芙从球库拿掉了（见 HIDDEN_BALL_TYPES），海皇放进「特种球」
#   2026-12-28 用户：钢铁侠球归到「特种球」
#   ⚠ 新加的球不登记路径就自动落进「精英球」，加新类别只要改 _ball_group_of()
const BALL_GROUP_ELITE := "精英球"
const BALL_GROUP_SPECIAL := "特种球"
const SPECIAL_BALL_PATHS := [
	"res://balls/queen_of_light.gd",
	"res://balls/talulah.gd",
	"res://balls/trident.gd",
	"res://balls/ironman.gd",
]


# ═══════════════════════════════════════════════════════════════
#  URL 回放模式（网页端嵌入）
#
#  ?replay=1&seed=<种子>&a=<球A名>&b=<球B名>&time=<秒>&field=<场地边长>
#   · replay=1 才启用；其它参数都只在回放模式里生效
#   · 桌面上没有 URL：用 --urlquery="?replay=1&seed=1" 或逐项 --replay=1 --seed=1 模拟
# ═══════════════════════════════════════════════════════════════

func _read_query() -> Dictionary:
	var q := {}
	var qs := ""

	# ① 网页端：直接读 window.location.search
	#   ⚠ 用 Engine.has_singleton 判断，不要直接写 JavaScriptBridge —— 桌面版没有这个类，
	#     直接引用会连编译都过不去
	if Engine.has_singleton("JavaScriptBridge"):
		var js = Engine.get_singleton("JavaScriptBridge")
		if js != null:
			var w = js.get_interface("window")
			if w != null:
				qs = str(w.location.search)

	# ② 桌面版（本地验证用）：--urlquery="?..." 或逐项 --replay=1 --seed=... 都认
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--urlquery="):
			qs = a.split("=", true, 1)[1]
	for k in ["replay", "seed", "a", "b", "time", "field"]:
		for a in args:
			if a.begins_with("--%s=" % k):
				q[k] = a.split("=", true, 1)[1]

	if qs == "":
		return q
	for pair in qs.trim_prefix("?").split("&", false):
		var kv := pair.split("=", true, 1)
		var key: String = kv[0].uri_decode().strip_edges().to_lower()
		var val: String = kv[1].uri_decode().strip_edges() if kv.size() > 1 else ""
		if key != "":
			q[key] = val
	return q


func _apply_embed_query(q: Dictionary) -> void:
	embed_mode = str(q.get("replay", "0")).strip_edges() == "1"
	if not embed_mode:
		return

	# 种子：0 或空 → 什么都不设，保持现在的随机行为
	#   ⚠ 走 _parse_seed_code：URL 里可以塞对局码（812345@音速球,石头球），
	#     这样别人机器上名单是什么都不影响复现
	var sv := str(q.get("seed", "")).strip_edges()
	if sv != "":
		_parse_seed_code(sv)

	# 时长（秒）：给了才改；0 = 不限时
	var tv := str(q.get("time", "")).strip_edges()
	if tv != "" and tv.is_valid_float():
		time_limit = maxf(float(tv), 0.0)

	# 场地边长：给了才改，超范围夹回去
	var fv := str(q.get("field", "")).strip_edges()
	if fv != "" and fv.is_valid_float() and float(fv) > 0.0:
		arena_side = clampf(float(fv), ARENA_MIN, ARENA_MAX)

	embed_a = str(q.get("a", "")).strip_edges()
	embed_b = str(q.get("b", "")).strip_edges()


# 按显示名造球（「钢卷」「钢卷球」都认）
#   ⚠ 也要扫 HIDDEN_BALL_TYPES：芙芙虽然不在球库里，但回放 URL 按名字还得造得出来
func _make_ball_by_name(want: String) -> Variant:
	var key := want.strip_edges()
	if key == "":
		return null
	for pool in [BALL_TYPES, HIDDEN_BALL_TYPES]:
		for t in pool:
			var b = t.new()
			if b.display_name == key \
					or b.display_name.trim_suffix("球") == key.trim_suffix("球"):
				return b
			b = null
	return null


# 回放模式的名单：只按 URL 里给的名字造，不读存档（保证同一串 URL 在哪台机器都是同一场）
func _build_embed_roster() -> void:
	# 回放模式不需要菜单：已经建出来的就清掉（测试里手动切模式会先建一份）
	if ui != null and is_instance_valid(ui):
		ui.queue_free()
		ui = null
	var list: Array = []
	for want in [embed_a, embed_b]:
		var b = _make_ball_by_name(want)
		if b != null:
			list.append(b)
	# 名字没对上 / 两个写重了：用球库前几个补够两方，别让嵌入页白屏
	var i := 0
	while list.size() < 2 and i < BALL_TYPES.size():
		var cand = BALL_TYPES[i].new()
		var dup := false
		for ex in list:
			if ex.get_script() == cand.get_script():
				dup = true
				break
		if not dup:
			list.append(cand)
		i += 1
	balls = list
	for b in balls:
		b.world = self
		b.team = 0        # 散人：两边各算一方，互相对打
	if trace:
		var nm := ""
		for b in balls:
			nm += "[%s] " % b.display_name
		print("[embed] 回放模式 名单=%s seed=%d time=%.1f field=%.0f" %
			[nm, next_seed, time_limit, arena_side])


# 界面字体：桌面用系统字体，网页版必须用打包进来的字库。
#
# ⚠ 网页端 SystemFont 是【没有字库可用】的：浏览器不给引擎系统字体表，
#   font_names 里写「Microsoft YaHei」也解析不到任何东西 → 中文全部显示成
#   豆腐块 □□□。2026-11-16 搬到网页时实测：整个名单页、参数页全是方块。
#   所以网页版直接加载 res://fonts/NotoSansSC-Regular.otf
#   （Noto Sans SC，SIL OFL 1.1，可随作品自由分发，见 fonts/NOTICE.txt）。
#   桌面版仍然走 SystemFont —— 打包字体只有 Regular 一个字重，桌面换过去
#   会让现在的观感变样，而桌面本来就不缺字体。
func _make_ui_font() -> Font:
	if Engine.has_singleton("JavaScriptBridge"):
		# 网页端：符号字也得换成 Noto Sans SC 里有的（见 SYM_X 上面那段）
		SYM_X = "×"
		SYM_ARROW_CLOSED = "▶"
		SYM_ARROW_OPEN = "▼"
		var ff = load("res://fonts/NotoSansSC-Regular.otf")
		if ff is Font:
			return ff
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray([
		"Microsoft YaHei", "SimHei", "Noto Sans CJK SC", "sans-serif"
	])
	return sf


func _ready() -> void:
	rng.randomize()
	# 贴图采样用「线性 + mipmap」：球被缩到比原图小很多时（强尼的帽子、耄耋的脸）
	# 才会自动落到 mip 层，不会把细密的布纹采成一圈假网格（摩尔纹）。
	# ⚠ 只对【开了 mipmaps 的贴图】有影响；没开 mip 的贴图会落到 level 0，
	#   效果和原来的纯线性完全一样，所以别的球一个像素都不会变
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	# ⚠ 场地底图在这里就生成好，不要等到 _draw_arena 里第一次用的时候才造：
	#   运行期现造的贴图要等 GPU 传完，同一帧直接采样可能拿到纯白（踩过的坑）。
	#   在 _ready 里造，等真正开画的时候早就准备好了
	_make_floor_tex()
	_make_wall_tex()
	_make_vig_tex()

	font = _make_ui_font()
	# 界面统一挂这个主题，控件里的字就都是中文字体了
	ui_theme = Theme.new()
	ui_theme.default_font = font
	ui_theme.default_font_size = 28

	var args := OS.get_cmdline_user_args()

	# --save=user://xxx.json  指定存档文件（调试用，避免碰到正常存档）
	var save_given := false
	var dev_run := false
	var tool_run := false
	for a in args:
		if a.begins_with("--save="):
			save_path = a.split("=", true, 1)[1]
			save_given = true
		elif a == "--auto" or a == "--dumproster" or a.begins_with("--params="):
			dev_run = true

	# ⚠⚠ 只要这次是「用 --script 跑工具脚本」，一律强制走临时存档。
	#   工具脚本（自检、截图、性能基准）会直接实例化本场景，跑完退出时本场景会
	#   自动存档 —— 而它们场上的球往往是「一两颗现造的测试球」，
	#   一旦走真实存档，就把玩家调了半天的整份名单冲成默认值
	#   （2026-11-13 仿真_飘字 忘了设 save_path，塔露拉那一条就是这么被冲掉的）。
	#   ⚠ 判断必须用 OS.get_cmdline_args()（引擎级参数），
	#     --script 不会出现在 get_cmdline_user_args() 里。
	for a in OS.get_cmdline_args():
		if a == "--script" or a.begins_with("--script="):
			tool_run = true
			break

	# 带调试参数跑的时候一律用临时存档，绝不覆盖玩家的真实存档
	if dev_run and not save_given:
		save_path = "user://_dev_scratch.json"
	# ⚠ 只有「脚本压根没设过路径」（还停在默认值 SAVE_PATH）时才接管。
	#   自检脚本都是 add_child 之前自己设 save_path 的，那些要保留，
	#   否则几十套自检会挤到同一个文件上，互相串味
	if tool_run and not save_given and save_path == SAVE_PATH:
		save_path = "user://_tool_scratch.json"

	var win := get_window()
	win.size_changed.connect(_recalc_layout)

	if "--windowed" in args:
		win.mode = Window.MODE_WINDOWED
		# 调试截图时不带边框，保证窗口客户区尺寸和录制尺寸一致
		win.borderless = true
		win.size = Vector2i(
			int(ProjectSettings.get_setting("display/window/size/window_width_override", 540)),
			int(ProjectSettings.get_setting("display/window/size/window_height_override", 960)))
	else:
		win.mode = Window.MODE_FULLSCREEN

	_recalc_layout()
	trace = "--trace" in args

	# ── URL 回放模式：场地/种子/时长要在布局和开战之前定好
	var q := _read_query()
	_apply_embed_query(q)
	if embed_mode:
		ARENA = Rect2(Vector2.ZERO, Vector2(arena_side, arena_side))
		# 网页里画面大小由页面容器说了算，别抢全屏
		win.mode = Window.MODE_WINDOWED
		# ⚠ 绝不碰玩家的真实存档：回放模式全程用临时存档
		if not save_given:
			save_path = "user://_embed_scratch.json"
		# 保险：万一菜单 UI 已经建出来了（测试里手动切模式会这样），清干净
		_recalc_layout()
		_build_embed_roster()     # 里面会顺手清掉残留的菜单 UI
		await get_tree().process_frame
		start_battle()
		return

	_open_setup()

	# 截图参数先记下来，等页面切完、版面稳定了再拍
	var shot_target := ""
	for a in args:
		if a.begins_with("--shot="):
			shot_target = a.split("=", true, 1)[1]

	for a in args:
		# --params=N  直接打开第 N 个球的参数页（调试/截图用）
		if a.begins_with("--params="):
			await get_tree().process_frame
			_open_ball_params(int(a.split("=")[1]))
			break

	# --codex  直接打开图鉴（调试/截图用）
	if "--codex" in args:
		await get_tree().process_frame
		_open_codex()

	# --dumproster  把当前名单和全部参数打到控制台（调试用）
	if "--dumproster" in args:
		for b in balls:
			if b.is_minion:
				continue
			var line := "[%s]" % b.display_name
			for def in b.param_defs():
				line += "  %s=%s" % [def["key"], str(b.get(def["key"]))]
			print(line)
		return

	if "--auto" in args:
		await get_tree().process_frame
		start_battle()

	# --hudscroll=N  直接指定右侧数据栏的滚动量（调试/截图用）
	for a in args:
		if a.begins_with("--hudscroll="):
			hud_scroll = maxf(0.0, float(a.split("=")[1]))

	# --shot=user://x.png  版面稳定后存一张图再退出（调试/截图用）
	if shot_target != "":
		await get_tree().create_timer(0.8).timeout
		await RenderingServer.frame_post_draw
		var shot_img := get_viewport().get_texture().get_image()
		shot_img.save_png(shot_target)
		print("[shot] %s  %s" % [shot_target, str(shot_img.get_size())])
		get_tree().quit()


# 视口一变就重算。
# 窄屏：9:16 版面整体横向居中；宽屏：场地放大铺满左边，右边留给数据栏
func _recalc_layout() -> void:
	var vs: Vector2 = get_viewport_rect().size
	if vs.x < 1.0 or vs.y < 1.0:
		return
	view_size = vs

	# 竖屏页面（名单/参数）始终按 1080 宽居中
	origin.x = maxf(0.0, (view_size.x - VIEW_SIZE.x) * 0.5)
	origin.y = 0.0

	wide = view_size.x >= VIEW_SIZE.x + HUD_MIN_SIDE

	var m := 56.0
	if wide:
		var panel_w: float = minf(SIDE_PANEL_W, view_size.x * 0.34)
		var avail_h: float = view_size.y - m * 2.0 - TOP_BAR
		panel_rect = Rect2(view_size.x - m - panel_w, m + TOP_BAR, panel_w, avail_h)

		var left_w: float = panel_rect.position.x - m * 2.0
		# 场地外面还有一圈「墙 + 外投影」的装饰，宽屏按高度顶满时会被屏幕切边，
		# 所以先把装饰算进来再定边长（比例固定，任何场地尺寸都一样）
		var frame: float = 1.0 + (WALL_RATIO + WALL_SHADOW_RATIO) * 2.0
		# 场地正下方还要留出双方血条的位置（2026-12-15），一起参与等比定边长
		var bar_extra: float = (SIDE_BAR_GAP + SIDE_BAR_H) / 820.0
		var side: float = maxf(240.0, minf(left_w / frame, avail_h / (frame + bar_extra)))
		var block_h: float = side * (frame + bar_extra)
		var wt_px: float = side * (WALL_RATIO + WALL_SHADOW_RATIO)

		world_zoom = side / ARENA.size.x
		var ax: float = m + maxf(0.0, (left_w - side) * 0.5)
		var ay: float = m + TOP_BAR + maxf(0.0, (avail_h - block_h) * 0.5) + wt_px
		arena_screen = Rect2(ax, ay, side, side)
		# 把设计坐标里的场地左上角挪到 (ax, ay)
		world_off = Vector2(ax, ay) - ARENA.position * world_zoom
	else:
		panel_rect = Rect2()
		# 场地可用框：左右各留 56，纵向从 380 起、高 820。
		# 中号（820）时正好 1:1 不缩放，和以前完全一样；换大小就等比缩到框里
		var box := Rect2(56.0 + origin.x, 380.0, VIEW_SIZE.x - 112.0, 820.0)
		world_zoom = minf(1.0, minf(box.size.x / ARENA.size.x, box.size.y / ARENA.size.y))
		var side: float = ARENA.size.x * world_zoom
		arena_screen = Rect2(
			box.position.x + (box.size.x - side) * 0.5,
			box.position.y + (box.size.y - side) * 0.5,
			side, side)
		world_off = arena_screen.position - ARENA.position * world_zoom

	_place_exit_btn()

	if ui and is_instance_valid(ui):
		ui.position = origin
		ui.size = Vector2(VIEW_SIZE.x, view_size.y)
	if result_ui and is_instance_valid(result_ui):
		result_ui.position = origin
		result_ui.size = Vector2(VIEW_SIZE.x, view_size.y)
	_apply_ui_rect()

	if "--trace" in OS.get_cmdline_user_args():
		print("[layout] 视口=%s 宽屏=%s 缩放=%.2f 场地=%s 面板=%s 窗口模式=%d" %
			[str(view_size), str(wide), world_zoom, str(arena_screen), str(panel_rect), get_window().mode])

	queue_redraw()


# 震一下屏幕。amp = 振幅（像素），dur = 时长（秒）
#   ⚠ 走 canvas_transform 整体平移：球、光效、HUD 一起抖，看起来才是「屏幕在震」。
#     不碰 world_off —— 判定坐标、光效裁剪、回放快照全都还按原坐标走
func shake(amp: float, dur: float = 0.26) -> void:
	if amp <= 0.0:
		return
	shake_amp = amp
	shake_t = maxf(dur, 0.01)
	shake_dur = shake_t


# ═══════════════════════════════════════════════════════════════
#  音效（先把接口留出来，素材后补）
#
#  素材放 `res://audio/sfx/<key>.ogg`（wav 也一样，同名即可）。
#  代码里只管喊 `play_sfx("mamba_elbow")`：
#    · 文件存在 → 播；不存在 → 静默跳过，不刷错误、不影响逻辑
#    · 找过一次的 key 会记住结果，不会每帧去 disk 问
#  ⚠ 现在目录里还没有任何音频，所以这一版是「全程静音但接口齐全」。
#    以后加音效只做两件事：① 把文件丢进那个目录 ② 在下面的 SFX_KEYS 里登记一行。
#    想升级成「左右声道/远近衰减」，把 AudioStreamPlayer 换成 AudioStreamPlayer2D
#    再加一个 AudioListener2D（本工程没有 Camera2D，默认听者是视口中心，直接换会没声）。
# ═══════════════════════════════════════════════════════════════

const SFX_DIR := "res://audio/sfx/"
const SFX_VOICES := 24       # 同时最多响几个，超了顶掉最早那个
                             # ⚠ 塔露拉一排 13 颗火球可能同帧命中，每颗都要独立响，
                             #   12 路会被自己顶掉，所以加到 24

# 已登记的音效 key → 文件相对路径（目录统一是 SFX_DIR）。
# ⚠ 新增音效：把文件放好，在这里加一行，代码里直接 play_sfx("key") 就能响。
const SFX_KEYS := {
	"mamba_charge": "mamba_charge.ogg",     # 曼巴球攒满一发
	# ⚠ 肘击用 wav 不用 ogg：ogg 起播要先解一个 vorbis 包，有几百个采样的预热，
	#   听着就是「出伤了声音才来」（用户 2026-11-09 报）。wav 是裸 PCM，零预热。
	#   这段才 0.98 秒 48k 单声道，wav 也就 95KB，为「同帧响」值这个体积
	"mamba_elbow": "mamba_elbow.wav",
	"johnny_shot": "johnny_shot.wav",
	# 换弹 / 手炮爆炸：素材还没给，先登记好 —— 文件丢进 audio/sfx/ 就自动响
	# （缺文件时 play_sfx 静默跳过，不会报错，也不会影响逻辑）
	"johnny_reload": "johnny_reload.wav",
	"johnny_boom": "johnny_boom.wav",
	# 塔露拉球（2026-11-12 全部换掉）：五个音效都是 wav，零预热，当帧就响
	#   · cast     —— 火雨施法（跟开大同一帧，一起出来）
	#   · hit      —— 火球砸到人的爆炸（每颗独立触发，不节流到丢音）
	#   · overload —— 加压提示（第 phase2_at 秒开始加压时响一次）
	#   · slash    —— 近身斩出刀
	#   · parry    —— 有盾时的太刀弹反
	"talulah_cast": "talulah_cast.wav",
	"talulah_hit": "talulah_hit.wav",
	"talulah_overload": "talulah_overload.wav",
	"talulah_slash": "talulah_slash.wav",
	"talulah_parry": "talulah_parry.wav",
	# 台词「我是利剑，也是火焰。」—— 用户 2026-11-12 给的录屏（233238）里那句，
	# 开大火雨跟 cast 同一帧念。wav 裸 PCM，零预热，当帧就响
	"talulah_line": "talulah_line.wav",
	# 防空球（2026-12-10 用户给的录音）：警报 2 倍速 + 轰炸背景，都是 wav
	#   · aa_raid_alarm —— 用户在用的那条警报录音，2 倍速，警报期间循环
	#   · aa_raid_bomb  —— 开始轰炸时铺底，播一次，允许提前播完
	"aa_raid_alarm": "aa_raid_alarm.wav",
	"aa_raid_bomb": "aa_raid_bomb.wav",
	# 单发炮弹爆炸（用户 2026-12-10 给的第二段录音剪出来的），每次爆炸独立播一个
	"aa_shell": "aa_shell.wav",
	# 剑客球（原「剑士」）的金属碰撞：三把质感分开，命中时随机挑一把 + 抖一点音高，
	# 免得连击听成复读机。合成脚本 `_工具/_造剑客音效.py`，想换质感改那里重跑
	#   · a —— 清脆短鸣（高频、衰减快）
	#   · b —— 厚实重击（带一记低频闷底）
	#   · c —— 短促擦击（最亮最短，快速连击用）
	# ⚠ 用 wav 不用 ogg：wav 是裸 PCM 零预热，命中当帧就响（同 mamba_elbow 的理由）
	"sword_clash_a": "sword_clash_a.wav",
	"sword_clash_b": "sword_clash_b.wav",
	"sword_clash_c": "sword_clash_c.wav",
	# ── 石头球的两个音（2026-12-15 用户给的录屏，同一段素材处理成两版）
	#   用户分得很清：本体甩出一圈巨石那下要「厚重有力量感」，
	#   小石块砸到球/墙/屏障炸开那下要「清脆清晰」—— 一大一小两个音
	#
	#   · stone_burst     —— 本体重击（1.05s，mean ≈ -8.8 / peak -2.9dBFS）
	#        整段降速到 0.60 倍（比首版 0.74 更沉更长）→ 35Hz 高通留底、
	#        80Hz +6、180Hz +6、420Hz +4、1.2k +1、3k -5、6.5k 以上 -4（狠收脆），
	#        再叠 Python 三层：tanh 过驱动 DRIVE 2.3、95→38Hz 下滑冲击（0.8s）、
	#        一阶低通棕噪底（exp(-2.6t) 收尾）→ tanh 限幅 0.88 → 归一到峰值 0.72
	#   · stone_rock_boom —— 小石块炸裂（0.63s，mean -17.1 / peak -1.9dBFS）
	#        220Hz 高通×2、700Hz -2.5、3.3k +6、6k 以上 +7 → 清脆
	#
	#   ⚠ 两个都是 wav 裸 PCM：零预热，甩出去 / 炸开那一帧就响
	#   ⚠ 处理链见 `_工具/做音效_石头爆发.py`，想换音色改那里重跑（两版一起生成）
	"stone_burst": "stone_burst.wav",
	"stone_rock_boom": "stone_rock_boom.wav",
	# ── 法战球的三个音（2026-12-15 用户给的三集录屏 120641/120657/120624，各出一条）
	#   ⚠ 处理链见 `_工具/做音效_法战.py`（含变调倍率与裁切区间）
	#   · mage_slash —— 屏障斩（0.36s，mean -15.8 / peak -1.4dBFS）
	#        120641 取一记闷响 ×0.85 压沉 → 挥剑屏障立起来那一下
	#   · mage_parry —— 格挡火花（0.46s，mean -16.9 / peak -5.8dBFS）
	#        120657 的高频渐强 ×1.12 → 屏障挡下弹体（走 _flash_spark 的闸门，一串子弹只响一次）
	#   · mage_punch —— 刺拳命中（0.22s，mean -17.6 / peak -1.4dBFS）
	#        120624 取 8.00 那一下 ×1.20 → 六连拳每拳 0.13s，短促不糊
	"mage_slash": "mage_slash.wav",
	"mage_parry": "mage_parry.wav",
	"mage_punch": "mage_punch.wav",
	# 2026-12-15 18:11 补四招挥拳声（出拳就响，不再只靠命中；4 招 4 个不同素材/倍率）
	"mage_swing_a": "mage_swing_a.wav",
	"mage_swing_b": "mage_swing_b.wav",
	"mage_swing_c": "mage_swing_c.wav",
	"mage_swing_d": "mage_swing_d.wav",
	# ══ 2026-12-28 音频设计 v1 样板批：通用层（桌面物理族）+ 钢铁侠整套（玻璃电流族）
	#    全部为新合成样板件（48k/16bit/mono wav）；原 7 球素材与塔露拉全部原样保留
	"hit_light_a": "hit_light_a.wav",
	"hit_light_b": "hit_light_b.wav",
	"hit_light_c": "hit_light_c.wav",
	"hit_heavy_a": "hit_heavy_a.wav",
	"hit_heavy_b": "hit_heavy_b.wav",
	"ball_bump_a": "ball_bump_a.wav",
	"ball_wall_a": "ball_wall_a.wav",
	"ball_death_a": "ball_death_a.wav",
	"ball_death_b": "ball_death_b.wav",
	"match_start": "match_start.wav",
	"match_count_a": "match_count_a.wav",
	"match_count_b": "match_count_b.wav",
	"match_count_c": "match_count_c.wav",
	"charge_tip_a": "charge_tip_a.wav",
	"charge_tip_b": "charge_tip_b.wav",
	"charge_tip_c": "charge_tip_c.wav",
	"charge_ready": "charge_ready.wav",
	"result_win": "result_win.wav",
	"result_lose": "result_lose.wav",
	"ui_hover": "ui_hover.wav",
	"ui_click": "ui_click.wav",
	"ui_confirm": "ui_confirm.wav",
	"ui_back": "ui_back.wav",
	"ui_error": "ui_error.wav",
	"ui_drag_pick": "ui_drag_pick.wav",
	"ui_drag_drop": "ui_drag_drop.wav",
	"ironman_laser_fire_a": "ironman_laser_fire_a.wav",
	"ironman_laser_fire_b": "ironman_laser_fire_b.wav",
	"ironman_laser_hit_a": "ironman_laser_hit_a.wav",
	"ironman_laser_hit_b": "ironman_laser_hit_b.wav",
	"ironman_missile_fire_a": "ironman_missile_fire_a.wav",
	"ironman_missile_fire_b": "ironman_missile_fire_b.wav",
	"ironman_missile_boom_a": "ironman_missile_boom_a.wav",
	"ironman_missile_boom_b": "ironman_missile_boom_b.wav",
	"ironman_drone_deploy": "ironman_drone_deploy.wav",
	"ironman_drone_beam_a": "ironman_drone_beam_a.wav",
	"ironman_drone_beam_b": "ironman_drone_beam_b.wav",
	"ironman_charge_ready": "ironman_charge_ready.wav",
}

var _sfx_cache := {}         # key → AudioStream；null = 查过了，没有这个文件
                             # ⚠ 别用 false 当「没有」的哨兵：Godot 4 里
                             #   `Object == false` 是【运行时脚本错误】，不是返回 false，
                             #   第一次命中缓存就会刷一条 SCRIPT ERROR
var _sfx_pool: Array = []    # AudioStreamPlayer 池，复用，不每次 new
var _sfx_next := 0
var _named_sfx := {}         # 名字 → AudioStreamPlayer。需要「循环」「中途掐掉」的长期音用这个
                             # ⚠ 别塞进 _sfx_pool：池子是轮转复用的，会被别的音顶掉


# 播一个音效。at 先留着（以后换 2D 声源做定位用），现在不参与播放
# pitch：变调（1.0 = 原速）。强尼左右手轮流开枪靠它区分「两把枪」，
#        每发都一模一样会听成一挺机枪
func play_sfx(key: String, at: Vector2 = Vector2(-1.0, -1.0), vol_db: float = 0.0,
		pitch: float = 1.0) -> void:
	if key == "" or embed_mode:
		return
	var st: AudioStream = _sfx_stream(key)
	if st == null:
		return
	var p: AudioStreamPlayer = _sfx_player()
	p.stream = st
	p.volume_db = vol_db
	p.pitch_scale = clampf(pitch, 0.05, 4.0)
	p.play()
	if trace and at.x >= 0.0:
		pass          # 位置只用来调试打印，不影响播放


# ── 通用音效自动触发（2026-12-28 样板批）：纯反馈，不动数值、不吃战斗随机轨
#   ⚠ 音高抖动走独立的 _sfx_rng，绝不能用全局 randf（那是战斗种子轨，动了回放就不一致）
var _sfx_rng: RandomNumberGenerator = null
var _sfx_gate := {}          # key → 上次触发的 msec（限频）

func sfx_auto(key: String, vol_db: float, jitter: float = 0.0, gap_ms: int = 0) -> bool:
	if key == "" or embed_mode:
		return false
	var now: int = Time.get_ticks_msec()
	if gap_ms > 0 and now - int(_sfx_gate.get(key, -1000000)) < gap_ms:
		return false
	_sfx_gate[key] = now
	var pt: float = 1.0
	if jitter > 0.0:
		if _sfx_rng == null:
			_sfx_rng = RandomNumberGenerator.new()
			_sfx_rng.randomize()
		pt = 1.0 + _sfx_rng.randf_range(-jitter, jitter)
	play_sfx(key, Vector2(-1.0, -1.0), vol_db, pt)
	return true

func sfx_pick(keys: Array, vol_db: float, jitter: float = 0.0, gap_ms: int = 0) -> bool:
	if keys.is_empty():
		return false
	if _sfx_rng == null:
		_sfx_rng = RandomNumberGenerator.new()
		_sfx_rng.randomize()
	var k: String = str(keys[_sfx_rng.randi_range(0, keys.size() - 1)])
	return sfx_auto(k, vol_db, jitter, gap_ms)


# 命名通道：同一个名字只占一个播放器，可循环、可中途 stop。
#   loop=true 时会 duplicate 一份流再开循环 —— 绝不能直接改缓存里那份，
#   否则别的球播同一个 key 也会跟着循环。
func play_sfx_named(name: String, key: String, vol_db: float = 0.0,
		pitch: float = 1.0, loop: bool = false) -> void:
	if key == "" or embed_mode:
		return
	var st: AudioStream = _sfx_stream(key)
	if st == null:
		return
	var p: AudioStreamPlayer = _named_sfx.get(name)
	if p == null or not is_instance_valid(p):
		p = AudioStreamPlayer.new()
		p.name = "SFX_" + name
		add_child(p)
		_named_sfx[name] = p
	if loop:
		var dup = st.duplicate()
		if dup is AudioStreamWAV:
			dup.loop_mode = AudioStreamWAV.LOOP_FORWARD
			dup.loop_begin = 0
			dup.loop_end = int(dup.get_length() * float(dup.mix_rate))
		p.stream = dup
	else:
		p.stream = st
	p.volume_db = vol_db
	p.pitch_scale = clampf(pitch, 0.05, 4.0)
	p.play()


func stop_sfx_named(name: String) -> void:
	var p = _named_sfx.get(name)
	if p != null and is_instance_valid(p):
		p.stop()
		p.stream = null


func _sfx_stream(key: String):
	if _sfx_cache.has(key):
		return _sfx_cache[key]            # 可能是 AudioStream，也可能是 null（查过没有）
	var rel: String = str(SFX_KEYS.get(key, key + ".ogg"))
	var path: String = SFX_DIR + rel
	if not ResourceLoader.exists(path):
		_sfx_cache[key] = null
		if trace:
			print("[sfx] 缺素材：%s（放 %s 就会响）" % [key, path])
		return null
	var st = load(path)
	_sfx_cache[key] = st
	return st


func _sfx_player() -> AudioStreamPlayer:
	if _sfx_pool.is_empty():
		for _i in SFX_VOICES:
			var p := AudioStreamPlayer.new()
			p.bus = "Master"
			add_child(p)
			_sfx_pool.append(p)
	for p in _sfx_pool:
		if not p.playing:
			return p
	var q: AudioStreamPlayer = _sfx_pool[_sfx_next % _sfx_pool.size()]
	_sfx_next += 1
	return q


# ── 台词/念白：走【独立通道】，不跟音效池抢
#   ⚠ 为什么不能直接用 play_sfx：SFX_VOICES 个通道全忙时 play_sfx 会顶掉一个
#     还在响的。火雨一排十几颗火球，命中音效一密集，台词正好播到一半被顶掉，
#     听起来就是「后半句被吃了」（2026-11-12 用户报）。台词本来就长，必须让路
var _voice_player: AudioStreamPlayer = null

func play_voice(key: String, vol_db: float = 0.0, pitch: float = 1.0) -> void:
	if key == "" or embed_mode:
		return
	var st: AudioStream = _sfx_stream(key)
	if st == null:
		return
	if _voice_player == null:
		_voice_player = AudioStreamPlayer.new()
		_voice_player.bus = "Master"
		add_child(_voice_player)
	_voice_player.stream = st
	_voice_player.volume_db = vol_db
	_voice_player.pitch_scale = clampf(pitch, 0.05, 4.0)
	_voice_player.play()


# ═══════════════════════════════════════════════════════════════
#  音乐（球专属的「阵亡曲 / 获胜曲」）
#
#  ⚠ 和音效是两个通道：音乐只有一路、会被下一首顶掉，也不能被音效池抢走。
#  素材放 `res://audio/music/<key>.ogg`，在下面的 MUSIC_KEYS 里登记一行；
#  球自己用 `death_music()` / `win_music()` 报出 key（见 ball_base.gd），
#  没登记 / 文件不存在 → 静默跳过，不刷错误、不影响逻辑。
# ═══════════════════════════════════════════════════════════════

const MUSIC_DIR := "res://audio/music/"
const MUSIC_VOL_DB := -2.0

const MUSIC_KEYS := {
	"mamba_death": "mamba_death.ogg",   # 曼巴球阵亡（已裁掉首尾静音，5.4s）
	"mamba_win": "mamba_win.ogg",       # 曼巴球活到最后（6.5s）
}

var _music_player: AudioStreamPlayer = null
var _music_cache := {}          # key → AudioStream；null = 查过了，没有这个文件
var _music_key := ""            # 现在放的是哪首（同一首不重头再来）
var _end_music_done := false    # 收尾音乐只触发一次


func play_music(key: String, vol_db: float = MUSIC_VOL_DB) -> void:
	if key == "" or embed_mode:
		return
	if _music_key == key and _music_player != null and _music_player.playing:
		return
	var st: AudioStream = _music_stream(key)
	if st == null:
		return
	if _music_player == null:
		_music_player = AudioStreamPlayer.new()
		_music_player.bus = "Master"
		add_child(_music_player)
	_music_player.stream = st
	_music_player.volume_db = vol_db
	_music_player.play()
	_music_key = key


func stop_music() -> void:
	_music_key = ""
	if _music_player != null:
		_music_player.stop()


# ⚠⚠⚠ 对局结束 / 中途取消（ESC）/ 回准备页：【必须】把所有还挂着的音掐掉。
#
#   2026-12-14 用户报：「音乐异常无法停止，对局结束依旧唱个不停」；
#   「防空球的音效如果在中途取消对局就响个不停」；「其他球估计有类似的情况」。
#
#   病根不是某颗球写错，是【没人负责收尾】：
#   · 播放器全挂在 main 底下（不是球底下），球被 free 了它们还活着；
#   · 防空球的循环警报只在 `alive == false` 时自己停 —— 中途取消对局球还活着，
#     只是不再 update，那句 stop 永远走不到；
#   · `_open_setup()` 以前一行音频代码都没有。
#
#   keep_music=true 给结算页用：战斗音全收，但阵亡曲 / 获胜曲要留着继续放。
func stop_all_audio(keep_music: bool = false) -> void:
	# ① 命名通道：防空警报、轰炸铺底这种「一直循环」的长音
	#   ⚠ 只 stop + 清 stream，【不要】把字典清空 —— 节点还挂在树上，
	#     留着下次同名音直接复用；clear() 会让它们变成没人引用的孤儿节点
	for k in _named_sfx.keys():
		var p = _named_sfx[k]
		if p != null and is_instance_valid(p):
			p.stop()
			p.stream = null
	# ② 音效池（轮转复用的短音）
	for p in _sfx_pool:
		if is_instance_valid(p):
			p.stop()
	# ③ 台词通道
	if _voice_player != null and is_instance_valid(_voice_player):
		_voice_player.stop()
	# ④ 兜底：扫 main 底下【所有】AudioStreamPlayer。
	#   球是 RefCounted（不是 Node），自己没法持有播放器，只能全挂 main ——
	#   音符球的曲目 / 叮 / 碰撞闷响就属于这一类，它们不在上面三个容器里。
	#   ⚠ keep_music 时要跳过 _music_player，否则结算曲一进结算页就被掐
	for c in get_children():
		if c is AudioStreamPlayer:
			var ap := c as AudioStreamPlayer
			if keep_music and ap == _music_player:
				continue
			ap.stop()
	# ⑤ 收尾曲（阵亡 / 获胜）。结算页要放它，所以能被 keep_music 挡下
	if not keep_music:
		stop_music()


func _music_stream(key: String):
	if _music_cache.has(key):
		return _music_cache[key]
	var rel: String = str(MUSIC_KEYS.get(key, key + ".ogg"))
	var path: String = MUSIC_DIR + rel
	if not ResourceLoader.exists(path):
		_music_cache[key] = null
		if trace:
			print("[music] 缺素材：%s（放 %s 就会响）" % [key, path])
		return null
	var st = load(path)
	_music_cache[key] = st
	return st


func _tick_shake(dt: float) -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	if shake_t > 0.0:
		shake_t = maxf(shake_t - dt, 0.0)
		# 平方衰减：一开始最猛，收尾迅速贴回 0，不会「余震」拖半秒
		var k: float = shake_t / maxf(shake_dur, 0.001)
		var a: float = shake_amp * k * k
		var tt: float = game_time * 58.0
		vp.canvas_transform = Transform2D(
			0.0, Vector2(sin(tt * 2.3) * a, cos(tt * 3.1) * a * 0.75))
		_shake_on = true
	elif _shake_on:
		# ⚠ 收尾必须精确复位一次（不能「震完大概在 0 附近」）：
		#   漏了这一步，画面会永远歪几像素，出图和回放全跟着偏
		vp.canvas_transform = Transform2D.IDENTITY
		_shake_on = false


func _is_fullscreen() -> bool:
	var m: int = get_window().mode
	return m == Window.MODE_FULLSCREEN or m == Window.MODE_EXCLUSIVE_FULLSCREEN


# 退出全屏：开一个占屏幕高度六成、保持 9:16 的窗口并居中，带标题栏方便关
func _exit_fullscreen() -> void:
	var win := get_window()
	var screen: Vector2i = DisplayServer.screen_get_size()
	var h: int = int(screen.y * 0.62)
	win.mode = Window.MODE_WINDOWED
	win.borderless = false
	win.size = Vector2i(int(h * 9.0 / 16.0), h)
	win.move_to_center()
	if "--trace" in OS.get_cmdline_user_args():
		print("[window] Esc 退出全屏 → %s" % str(win.size))


func _toggle_fullscreen() -> void:
	if _is_fullscreen():
		_exit_fullscreen()
	else:
		get_window().mode = Window.MODE_FULLSCREEN


# ═══════════════════════════════════════════════════════════════
#  战斗中的「退出对局」按钮
#  只有开打的时候才存在，回名单就销毁
# ═══════════════════════════════════════════════════════════════

func _make_exit_btn() -> void:
	_remove_exit_btn()
	exit_btn = Button.new()
	exit_btn.text = SYM_X + "  退出对局"
	exit_btn.theme = ui_theme
	exit_btn.add_theme_font_size_override("font_size", 26)
	exit_btn.add_theme_color_override("font_color", Color(1, 1, 1, 0.74))
	exit_btn.add_theme_color_override("font_hover_color", Color(1, 1, 1, 0.96))
	exit_btn.add_theme_color_override("font_pressed_color", Color(1, 1, 1, 1))

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.07)
	sb.set_corner_radius_all(12)
	sb.set_border_width_all(2)
	sb.border_color = Color(1, 1, 1, 0.13)
	exit_btn.add_theme_stylebox_override("normal", sb)

	var hov := sb.duplicate()
	hov.bg_color = Color(1, 1, 1, 0.16)
	hov.border_color = Color(1, 1, 1, 0.26)
	exit_btn.add_theme_stylebox_override("hover", hov)

	var prs := sb.duplicate()
	prs.bg_color = Color(1, 1, 1, 0.26)
	exit_btn.add_theme_stylebox_override("pressed", prs)
	exit_btn.add_theme_stylebox_override("focus", hov)

	exit_btn.pressed.connect(_open_setup)
	add_child(exit_btn)
	_place_exit_btn()


func _remove_exit_btn() -> void:
	if exit_btn != null and is_instance_valid(exit_btn):
		exit_btn.queue_free()
	exit_btn = null


func _hide_exit_btn() -> void:
	if exit_btn != null and is_instance_valid(exit_btn):
		exit_btn.visible = false


func _place_exit_btn() -> void:
	if exit_btn == null or not is_instance_valid(exit_btn):
		return
	var x: float
	var y: float
	if wide:
		x = view_size.x - 56.0 - EXIT_W
		y = 56.0
	else:
		x = origin.x + VIEW_SIZE.x - 40.0 - EXIT_W
		y = 40.0
	exit_btn.position = Vector2(x, y)
	exit_btn.size = Vector2(EXIT_W, EXIT_H)


# ═══════════════════════════════════════════════════════════════
#  出场名单
#  每个球是一个独立对象，参数都存在对象里，界面上改了立刻生效
# ═══════════════════════════════════════════════════════════════

func build_match() -> Array:
	var list: Array = []
	for s in BALL_TYPES:
		list.append(s.new())
	return list


# ── 随包附带的作者数值 ──
# 首次运行（用户目录还没有 roster.json）时，把 默认数值.gd 里那套调好的参数
# 灌进默认阵容，让别人开箱就是作者手感，而不是代码写死的初始值。
#   ⚠ 只挂在「读不到存档」这一条路上。玩家自己有存档时一行都不碰。
#   ⚠⚠ 2026-12-03 用户立规：以后不管更新成什么样，别人下载打开后
#      用到的数值必须是作者调过的那一套 → 每次发版都要重新生成 默认数值.gd。
const AUTHOR_DEFAULTS := preload("res://默认数值.gd")

func _apply_author_defaults() -> void:
	for b in balls:
		var scr = b.get_script()
		if scr is Script:
			var tpl: Dictionary = AUTHOR_DEFAULTS.TEMPLATES.get(scr.resource_path, {})
			if not tpl.is_empty():
				_apply_saved(b, tpl)
		# apply_saved_params 只写 max_hp，当前血量得跟着一起抬
		b.hp = b.max_hp

	# 模板库也铺上：之后在球库里加新球，照抄的是这套数值而不是代码默认值
	templates = AUTHOR_DEFAULTS.TEMPLATES.duplicate(true)

	# 作者当前设置是「不限时」= 0，也照原样带上（0 是合法值，不能当"没设置"跳过）
	time_limit = AUTHOR_DEFAULTS.TIME_LIMIT
	arena_side = clampf(AUTHOR_DEFAULTS.ARENA_SIDE, ARENA_MIN, ARENA_MAX)
	arena_custom = AUTHOR_DEFAULTS.ARENA_CUSTOM
	ARENA = Rect2(Vector2.ZERO, Vector2(arena_side, arena_side))


# 开战前把打过的痕迹清掉，血量回到配置值
func _restore_roster() -> void:
	mimic.finish(self)
	contact_props.clear()
	# ⚠ 上一局留下的毛猴（大圣亡语分身）先清掉。
	#   它们只是场上实体，不是参赛者 —— 下一局不该带着它们，更不该被「复活」。
	_purge_minions()
	# 残影血条同理：回名单页时清空，不然新一局开打第一帧会闪一条上一局的残影
	_ghost.clear()
	_hud_hmax.clear()   # 新一局重新量卡高

	for b in balls:
		b.world = self
		b.hp = b.max_hp
		b.alive = true
		b.flash = 0.0
		b.hit_cd = 0.0
		# 上一局的「重复碰同一个对手」记录不能带到这一局
		b.contact_chain.clear()
		b.rear_contact_rounds.clear()
		b.contact_scale = 1.0
		# ── 所有负面状态一次清掉：禁锢 / 禁技 / 击退 / 减速 / 冻结 / 灼烧 / 脆弱
		#   ⚠ 这里以前是手写几行的，漏了灼烧和流血 → 一把打完回名单，
		#     球身上还点着火、还挂着流血，下一把开局直接就带着这些状态上场。
		#     现在收进 ball_base.clear_debuffs()，以后加新 debuff 只改那一处
		b.clear_debuffs()
		b.dmg_dealt = 0.0
		b.dmg_taken = 0.0
		b.hits_dealt = 0
		b.hits_taken = 0
		# 结算页的统计（跟上面那几个一起清，别让上一局的数字漏到这一局）
		b.dmg_raw_dealt = 0.0
		b.dmg_absorbed = 0.0
		b.kills = 0
		b.hp_max_gap = -INF
		b.dps_peak = 0.0
		b.dps_log.clear()
		b.skill_cast = 0
		b.skill_hit = 0
		b.death_order = 0
		b.pct_behind_max = 0.0
		b.pct_lead_max = 0.0
		b.dmg_bonus = 0.0
		b.buff_src = null
		b.heal_total = 0.0
		b.heal_done = 0.0
		b.buff_dealt = 0.0
		b.contacts_prev = {}
		b.contacts_now = {}
		# 次数护盾：回名单时全部清掉。
		#   ⚠ 得连【队友被宇宙球套上的那层】一起清 —— 队友是别的球的脚本，
		#     它们自己的 on_battle_reset 不知道有这回事，只能在这儿统一收
		b.shield_charges = 0
		b.shield_max = 0
		b.shield_floor = 0.0
		b.shield_flash = 0.0
		# 钢卷这类会临时变大的球，回名单时要收回设定的尺寸
		b.on_battle_reset()


# ═══════════════════════════════════════════════════════════════
#  存盘 / 读盘
#  名单和每个球的参数都写进存档，关掉游戏再打开还在
# ═══════════════════════════════════════════════════════════════

const SAVE_PATH := "user://roster.json"

# 参数灌入的唯一实现（读档 / 套模板 / 测试脚本共用同一段）
const BALL_BASE := preload("res://ball_base.gd")

# 名字统一过一次：老存档里存着旧名字，读进来的时候换成新的。
# 键是旧名，值是现在的正式名
const RENAMED := {
	"刺客": "剑客",
	"剑士": "剑客",
	"大炮球": "激光球",
	# 2026-11-12 用户：「是精灵！！！不是精灵球」——它本来就是一只精灵，
	# 名字别再往「球」上带。老存档读进来时自动迁移，不改玩家的文件
	"精灵球": "精灵",
	# 2026-11-24 用户把三叉戟球改名「海皇」。老存档 / 模板里还写着旧名，
	# 读档时迁移一次，名单和参数都不丢
	"三叉戟球": "海皇",
}

# 球脚本【改了文件名】的话，老存档的 balls / templates 里还写着旧路径 ——
# 读档时按这张表翻译一下，名字改了参数和名单一样不丢。
# （星系球 → 光之女皇球，2026-11-07 用户拍板改名）
const PATH_RENAMED := {
	"res://balls/galaxy.gd": "res://balls/queen_of_light.gd",
}

# 每种球的「最后一套参数」。新增同类球时照抄它，而不是代码里的初始值。
# 只在名单里出现过的类型会被刷新，删掉球也不清空——你调过的数永远留着
var templates := {}

# 每种球的「数值方案」：一种球可以存好几套强度，一键切。
#   { "res://balls/xxx.gd": { "active": "方案名", "items": [{"name":..,"params":{..}}] } }
#   ⚠ 按【球类型】存，跟 templates 同一个口径：同种球共享方案
#   ⚠ 队伍不进方案（跟 templates 一样）—— 切换强度不该顺手把你配好的队改了
var presets := {}
const PRESET_MAX := 12       # 一种球最多存几套，防 roster.json 无限膨胀

# 实际存档路径。正常跑用 SAVE_PATH；测试时用 -- --save=user://xxx.json 指到别处，
# 免得调试跑把玩家的存档冲掉
var save_path := SAVE_PATH
var _backed_up := false      # 本次运行是否已经备份过上一版存档
var saved_hint: Label = null # 参数页上的「已保存」提示

# 参数页里各个折叠组的展开状态（组名 → 开着没）。跨页面往返一直记着
var _group_open := {}

# 球库 / 图鉴里各分类的展开状态（类别名 → 开着没），同样跨页面往返记着
var _ball_group_open := {}


func _backup_path() -> String:
	return save_path.get_basename() + ".bak.json"


# ═══════════════ 存档快照（2026-12-13 用户立规：不许再出现数值被冲） ═══════════════
const SNAPSHOT_DIR := "user://快照"
const SNAPSHOT_KEEP := 40


func _snapshot_roster() -> void:
	# 每次真正写盘之前，先把上一版存一份到 user://快照/，按分钟去重、只留最近 40 份。
	# 出任何事都能按时间点倒退回去；临时存档（自检、出图）不占坑位。
	if rogue_mode or save_path != SAVE_PATH:
		return
	if not FileAccess.file_exists(save_path):
		return
	var abs_dir := ProjectSettings.globalize_path(SNAPSHOT_DIR)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var dt := Time.get_datetime_dict_from_system()
	var nm := "roster_%04d%02d%02d_%02d%02d.json" % [
		int(dt["year"]), int(dt["month"]), int(dt["day"]), int(dt["hour"]), int(dt["minute"])]
	var dst := SNAPSHOT_DIR.path_join(nm)
	if FileAccess.file_exists(dst):
		return                      # 同一分钟只留一份
	DirAccess.copy_absolute(ProjectSettings.globalize_path(save_path),
		ProjectSettings.globalize_path(dst))
	# 环形清理：文件名带时间戳，字典序＝时间序
	var names: Array = []
	for f in DirAccess.get_files_at(SNAPSHOT_DIR):
		if str(f).begins_with("roster_") and str(f).ends_with(".json"):
			names.append(str(f))
	if names.size() <= SNAPSHOT_KEEP:
		return
	names.sort()
	for i in names.size() - SNAPSHOT_KEEP:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SNAPSHOT_DIR.path_join(names[i])))


# 一颗球的全部参数（存档 / 数值方案 共用同一份口径，别写两份）
#   ⚠ hp 存的是「配置血量」不是当前血量，否则打一半关游戏会把残血当成满血
#   ⚠ radius 同理：钢卷打久了会变大，存盘要记它本来的尺寸
#   with_team=false 时剔掉队伍：数值方案不该顺手改配队（跟 templates 一样）
func _params_of(b, with_team: bool = true) -> Dictionary:
	var ps := {}
	for def in b.param_defs():
		var k: String = def["key"]
		if not with_team and k == "team":
			continue
		var v = b.get(k)
		if k == "hp":
			v = b.max_hp
		if k == "radius":
			v = b.radius_for_save()
		if v is Color:
			v = "#" + (v as Color).to_html(false)
		ps[k] = v
	return ps


func _save_roster() -> void:
	# ⚠⚠ 肉鸽战斗里【绝对不许】写名单（2026-12-05 用户明确要求数据隔离）
	#   肉鸽的玩家球和敌人是临时造出来的，这时候写盘会把名单、甚至 templates
	#   （玩家调了半天的数值）一起冲掉。这条闸门比任何优化都重要
	if rogue_mode:
		return
	# ⚠⚠⚠ 无头模式（--headless 自检 / CI）绝对不许碰玩家真实存档
	#   2026-12-13 栽过：跑编译自检漏传 --save=，main 用默认 roster.json 启动，
	#   退出时整份重写，把玩家调好的数值打回代码初始值。
	#   这条闸门【不许】删、不许改成只警告 —— 宁可自检不落盘，也不能碰真档
	if save_path == SAVE_PATH and DisplayServer.get_name() == "headless":
		push_warning("[存档] 无头模式禁止写真实存档，本次不落盘（要落盘请显式传 --save=）")
		return
	# 球被删光了也要写，写空表；下次读不到有效名单就用默认阵容
	# ⚠ 名单取自 _save_lineup()：按对局码临时换上的阵容不算「上场名单」，
	#   不然点一次记录，存档里的 6 人阵容就被换成那条记录的 2 人了
	var out: Array = []
	for active in _save_lineup():
		var b = mimic.identity(active)
		# ⚠ 毛猴（大圣的亡语分身）不进存档：它只是大圣的一部分，
		#   不该出现在名单里
		if b.is_minion:
			continue
		var scr = b.get_script()
		var path := ""
		if scr is Script:
			path = scr.resource_path

		var ps := _params_of(b)

		out.append({"type": path, "params": ps})
		if path != "":
			var tps: Dictionary = ps.duplicate()
			# 队伍不进模板：新加的球一律先「无」，由你自己配对。
			# 不然照抄参数时会把上一颗的队伍也抄过来，配队全乱套
			tps.erase("team")
			templates[path] = tps

	# 本次运行第一次存盘时，先把上一版存档拷一份，万一被盖了还能捞回来
	if not _backed_up and FileAccess.file_exists(save_path):
		_backed_up = true
		var old := FileAccess.get_file_as_string(save_path)
		if old.length() > 2:
			var bf := FileAccess.open(_backup_path(), FileAccess.WRITE)
			if bf != null:
				bf.store_string(old)
				bf.close()

	# ⚠ 写盘前留快照（user://快照/），任何事故都能按分钟退回去
	_snapshot_roster()

	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		push_warning("存档写入失败：" + save_path)
		return
	f.store_string(JSON.stringify({
		"balls": out,
		"time_limit": time_limit,
		"templates": templates,
		"arena": {"side": arena_side, "custom": arena_custom},
		"matches": match_history,
		"presets": presets,
	}, "\t"))
	f.close()

	_flash_saved()


# 读成功返回 true；没存档 / 存档坏了都返回 false，由调用方用默认阵容
func _load_roster() -> bool:
	if _try_load(save_path) and _roster_sane():
		return true

	# 主存档读不出来：留一份现场，再从备份捞
	if FileAccess.file_exists(save_path):
		push_warning("主存档读不出来，已另存为 .broken.json")
		DirAccess.copy_absolute(
			ProjectSettings.globalize_path(save_path),
			ProjectSettings.globalize_path(save_path.get_basename() + ".broken.json"))
		if _try_load(_backup_path()):
			push_warning("已从备份恢复：" + _backup_path())
			# ⚠ 这里必须把 _backed_up 提前置位。
			#   save_path 现在是那个读不出来的坏文件，如果第一次存盘还按
			#   「把旧存档拷一份到 bak」来做，就会拿这个坏文件把唯一的好备份
			#   覆盖掉——从此再也捞不回来，只能眼看着数值退回更早的版本
			_backed_up = true
			return true

	return false


# 存档「体检」（2026-12-13 加）：json 语法没毛病不代表数据没被冲。
# templates 是作者调过的那套参数的总仓库，正常有 20+ 套；被某次事故整体重建
# 就会塌到个位数、或者每颗球的血量/半径变成 0。这种档宁可当它坏了，
# 去捞备份，也不要拿它覆盖玩家的手感。
func _roster_sane() -> bool:
	if templates.is_empty():
		return true     # 老存档没有 templates，交给后面的「从名单补一份」逻辑
	var bad := 0
	for k in templates:
		var t = templates[k]
		if typeof(t) != TYPE_DICTIONARY:
			bad += 1
			continue
		if t.has("hp") and float(t["hp"]) <= 0.0:
			bad += 1
		elif t.has("radius") and float(t["radius"]) <= 0.0:
			bad += 1
	# 坏掉的占比不到 1/4 就算正常（个别球被删干净是玩家的自由）
	return bad * 4 < templates.size()


func _try_load(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false

	var txt := FileAccess.get_file_as_string(path)
	if txt.strip_edges() == "":
		return false

	var data = JSON.parse_string(txt)
	if typeof(data) != TYPE_DICTIONARY:
		return false
	var arr = data.get("balls", null)
	if typeof(arr) != TYPE_ARRAY:
		return false
	# 空数组是合法状态：玩家自己把球全删了，就该是一张空场。
	# 以前这里把空数组当成「读档失败」，于是删光之后每次都被 build_match()
	# 硬塞一套默认阵容回来，开战按钮永远灰不了

	# 对局时长跟着名单一起存；老存档没这个键就落回默认 90 秒
	time_limit = float(data.get("time_limit", TIME_LIMIT_DEFAULT))

	# 场地大小也跟着存；没有这个键（老存档）就保持当前的 820
	var ar = data.get("arena", null)
	if typeof(ar) == TYPE_DICTIONARY:
		arena_side = clampf(float(ar.get("side", 1400.0)), ARENA_MIN, ARENA_MAX)
		arena_custom = bool(ar.get("custom", false))
	ARENA = Rect2(Vector2.ZERO, Vector2(arena_side, arena_side))

	# 每种球最后用过的参数，新增同类球时照抄
	var tpl = data.get("templates", null)
	if typeof(tpl) == TYPE_DICTIONARY:
		for k in tpl:
			if typeof(tpl[k]) == TYPE_DICTIONARY:
				templates[str(k)] = (tpl[k] as Dictionary).duplicate()

	# 旧路径的模板搬到新路径名下（球脚本改过文件名），不然改名等于把调好的数丢了
	for old_p in PATH_RENAMED:
		if templates.has(old_p):
			var new_p: String = PATH_RENAMED[old_p]
			if not templates.has(new_p):
				templates[new_p] = templates[old_p]
			templates.erase(old_p)

	# 每种球的数值方案（2026-12-14）：老存档没这个键就是空表
	var pset = data.get("presets", null)
	if typeof(pset) == TYPE_DICTIONARY:
		presets = (pset as Dictionary).duplicate(true)
		# ⚠ 球脚本改过文件名的话，方案也得跟着搬，不然「光之女皇」的几套强度全丢
		for old_p in PATH_RENAMED:
			if presets.has(old_p):
				var np: String = PATH_RENAMED[old_p]
				if not presets.has(np):
					presets[np] = presets[old_p]
				presets.erase(old_p)

	# 每场对局记录（种子/时长/胜方）：老存档没这个键就是空表
	var mh = data.get("matches", null)
	if typeof(mh) == TYPE_ARRAY:
		match_history = mh.duplicate(true)

	var loaded: Array = []
	for rec in arr:
		if typeof(rec) != TYPE_DICTIONARY:
			continue
		var tpath: String = str(rec.get("type", ""))
		# 球脚本改过文件名 → 把旧路径翻成新路径，名单里的球不能因为改名就消失
		if PATH_RENAMED.has(tpath):
			tpath = PATH_RENAMED[tpath]
		# 球脚本被删了 / 改名了就跳过这个球，不至于整个存档作废
		if tpath == "" or not ResourceLoader.exists(tpath):
			continue
		var scr = load(tpath)
		if scr == null:
			continue
		var b = scr.new()
		b.world = self
		var ps = rec.get("params", {})
		if typeof(ps) == TYPE_DICTIONARY:
			_apply_saved(b, ps)
		loaded.append(b)

	if loaded.is_empty():
		# 存档里写着球、但一个都没加载出来（球脚本被删或改名了）：
		# 提醒一句，名单按空场处理——宁可空着，也别偷偷塞一套默认阵容
		if not (arr as Array).is_empty():
			push_warning("存档里的球全都加载不出来，名单按空场处理")
		balls = []
		return true
	balls = loaded

	# 老存档没有 templates 的话，就拿名单里现成的参数补一份，
	# 这样「加同种球」从第一次就不会跳回代码里的初始值
	for b in balls:
		if b.is_minion:
			continue
		var scr = b.get_script()
		if scr is Script and not templates.has(scr.resource_path):
			var ps := {}
			for def in b.param_defs():
				var k: String = def["key"]
				if k == "team":
					continue          # 队伍不进模板
				var v = b.get(k)
				if k == "hp":
					v = b.max_hp
				if v is Color:
					v = "#" + (v as Color).to_html(false)
				ps[k] = v
			templates[scr.resource_path] = ps

	# 场地换过大小的话，屏幕上的位置得重算一遍
	_recalc_layout()
	return true


# 参数页右下角闪一下「已保存」，让人看得见确实写进去了
func _flash_saved() -> void:
	if saved_hint == null or not is_instance_valid(saved_hint):
		return
	saved_hint.visible = true
	saved_hint.modulate = Color(1, 1, 1, 1)
	var tw := create_tween()
	tw.tween_interval(0.6)
	tw.tween_property(saved_hint, "modulate:a", 0.0, 0.4)


# 把存档里的值填回球对象，按 param_defs 的类型转一下
func _apply_saved(b, ps: Dictionary) -> void:
	# ⚠ 实现搬到 ball_base.apply_saved_params()：那份代码现在被自检/基准/出图脚本
	#   共用，测试才能拿到「玩家调好的数值」而不是代码默认值（见那边注释）。
	#   这里只留本场景特有的一步：老名字迁移。
	BALL_BASE.apply_saved_params(b, ps)

	# 名字统一过一轮：老存档、老模板里还写着旧名字，填完参数顺手换掉。
	# 不去改玩家的文件，只在读进来的时候迁移，存一次盘就自动写回新名字
	if RENAMED.has(b.display_name):
		b.display_name = RENAMED[b.display_name]


# 关窗口 / 退出时兜底再存一次
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		_save_roster()


# ═══════════════════════════════════════════════════════════════
#  第一级：球的列表
# ═══════════════════════════════════════════════════════════════

# ═══════════════════════════════════════════════════════════════
#  数值库（2026-12-13 用户立规）
#    一整套调好的参数 = 一个「版本」，存在 user://数值库/ 里。
#    游戏内列表直接看得到；双击 = 启用；「复制」把整版变成一段文本，
#    别人游戏里按「粘贴」就装上同一套。不用去翻电脑文件夹。
# ═══════════════════════════════════════════════════════════════
const LOADOUT_DIR := "user://数值库"

var _loadout_hint: Label = null
var _loadout_name: LineEdit = null


func _loadout_stamp() -> String:
	var dt := Time.get_datetime_dict_from_system()
	return "%04d%02d%02d_%02d%02d%02d" % [
		int(dt["year"]), int(dt["month"]), int(dt["day"]),
		int(dt["hour"]), int(dt["minute"]), int(dt["second"])]


func _loadout_files() -> Array:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LOADOUT_DIR))
	var out: Array = []
	for f in DirAccess.get_files_at(LOADOUT_DIR):
		var s := str(f)
		if s.begins_with("loadout_") and s.ends_with(".json"):
			out.append(s)
	out.sort()
	out.reverse()          # 时间戳新的排前面
	return out


func _loadout_apply(payload: Dictionary) -> bool:
	var tpl = payload.get("templates", null)
	if typeof(tpl) != TYPE_DICTIONARY or (tpl as Dictionary).is_empty():
		return false
	templates = (tpl as Dictionary).duplicate(true)
	for b in balls:
		var scr = b.get_script()
		if scr is Script:
			var t: Dictionary = templates.get(scr.resource_path, {})
			if not t.is_empty():
				_apply_saved(b, t)
		b.hp = b.max_hp          # _apply_saved 只写 max_hp，当前血得跟着抬
	if payload.has("time_limit"):
		time_limit = float(payload["time_limit"])
	var ar = payload.get("arena", null)
	if typeof(ar) == TYPE_DICTIONARY:
		arena_side = clampf(float(ar.get("side", arena_side)), ARENA_MIN, ARENA_MAX)
		arena_custom = bool(ar.get("custom", false))
		ARENA = Rect2(Vector2.ZERO, Vector2(arena_side, arena_side))
	_save_roster()
	return true


func _loadout_save() -> void:
	var nm := ""
	if _loadout_name != null and is_instance_valid(_loadout_name):
		nm = _loadout_name.text.strip_edges()
	if nm == "":
		nm = "版本 " + _loadout_stamp()
	var payload := {
		"name": nm,
		"saved_at": Time.get_datetime_string_from_system(false, false).replace("T", " "),
		"templates": templates.duplicate(true),
		"time_limit": time_limit,
		"arena": {"side": arena_side, "custom": arena_custom},
	}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LOADOUT_DIR))
	var fn := "loadout_%s.json" % _loadout_stamp()
	var f := FileAccess.open(LOADOUT_DIR.path_join(fn), FileAccess.WRITE)
	if f == null:
		_loadout_toast("保存失败，写不进去")
		return
	f.store_string(JSON.stringify(payload, "\t"))
	f.close()
	_open_data_library()          # 重进刷新列表，新版本就在最上面


func _loadout_paste() -> void:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		_loadout_toast("这个环境不支持剪贴板")
		return
	var txt := DisplayServer.clipboard_get().strip_edges()
	if txt == "":
		_loadout_toast("剪贴板是空的")
		return
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		_loadout_toast("剪贴板里不是数值文件的内容")
		return
	var tpl = (parsed as Dictionary).get("templates", null)
	if typeof(tpl) != TYPE_DICTIONARY or (tpl as Dictionary).is_empty():
		_loadout_toast("这段内容里没有数值表")
		return
	# 先落成一份版本，再启用 —— 以后随时能退回来
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LOADOUT_DIR))
	var fn := "loadout_%s_paste.json" % _loadout_stamp()
	var f := FileAccess.open(LOADOUT_DIR.path_join(fn), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(parsed, "\t"))
		f.close()
	_loadout_apply(parsed as Dictionary)
	_open_data_library()


func _loadout_toast(msg: String) -> void:
	if _loadout_hint != null and is_instance_valid(_loadout_hint):
		_loadout_hint.text = msg


func _loadout_row(fn: String) -> Control:
	var path := LOADOUT_DIR.path_join(fn)
	var payload: Dictionary = {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) == TYPE_DICTIONARY:
		payload = parsed

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.gui_input.connect(func(ev: InputEvent) -> void:
		var mb := ev as InputEventMouseButton
		if mb != null and mb.button_index == MOUSE_BUTTON_LEFT and mb.double_click:
			if _loadout_apply(payload):
				_open_data_library()
	)

	var title := str(payload.get("name", "")).strip_edges()
	if title == "":
		title = str(payload.get("saved_at", fn))
	var nm := _label(title, 26, UIS.T1)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nm.clip_text = true
	row.add_child(nm)

	var cnt := 0
	var tp = payload.get("templates", {})
	if typeof(tp) == TYPE_DICTIONARY:
		cnt = (tp as Dictionary).size()
	var meta := _label("%s · %d 套" % [str(payload.get("saved_at", "")), cnt], 20, UIS.T3)
	meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(meta)

	var use := _ghost_btn("启 用", 20)
	use.custom_minimum_size = Vector2(120, 56)
	use.pressed.connect(func() -> void:
		if _loadout_apply(payload):
			_open_data_library())
	row.add_child(use)

	var cp := _ghost_btn("复 制", 20)
	cp.custom_minimum_size = Vector2(120, 56)
	cp.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(FileAccess.get_file_as_string(path))
		_loadout_toast("已复制，发给别人即可"))
	row.add_child(cp)

	var del := _ghost_btn("删", 20)
	del.custom_minimum_size = Vector2(80, 56)
	del.pressed.connect(func() -> void:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		_open_data_library())
	row.add_child(del)
	return row


func _open_data_library() -> void:
	state = "setup"
	floats.clear()
	_close_result()
	_new_ui()
	_expand_ui(false)

	var margin := _page_margin(48)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 16)
	margin.add_child(root)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 20)
	root.add_child(head)

	var back := _ghost_btn("‹ 返回", 30)
	back.custom_minimum_size = Vector2(210, 84)
	back.pressed.connect(_open_setup)
	head.add_child(back)

	var t := _label("数 值 库", UIS.FS_HERO, UIS.T1)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(t)

	root.add_child(_line())

	var desc := _label("「保存当前」把你现在这一整套参数定成一个版本。双击任意一行（或点「启用」）直接换成那一版；「复制」把整版变成一段文本，别人在游戏里点「从剪贴板粘贴」就装上同一套，不用碰文件夹。每次启用/粘贴前都会自动留快照。", UIS.FS_LABEL, UIS.T3)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(desc)

	var ops := HBoxContainer.new()
	ops.add_theme_constant_override("separation", 14)
	root.add_child(ops)

	# 名字输入框（2026-12-14 用户要求：数据库要能命名）
	_loadout_name = LineEdit.new()
	_loadout_name.placeholder_text = "给这一版起个名字，留空就按时间命名"
	_loadout_name.custom_minimum_size = Vector2(0, 64)
	_loadout_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_loadout_name.add_theme_font_size_override("font_size", 24)
	_loadout_name.add_theme_constant_override("minimum_character_width", 8)
	_loadout_name.text_submitted.connect(func(_t: String) -> void: _loadout_save())
	ops.add_child(_loadout_name)

	var save := _ghost_btn("保 存 当 前", 24)
	save.custom_minimum_size = Vector2(240, 64)
	save.add_theme_color_override("font_color", UIS.ACC)
	save.pressed.connect(_loadout_save)
	ops.add_child(save)

	var ops2 := HBoxContainer.new()
	ops2.add_theme_constant_override("separation", 14)
	root.add_child(ops2)

	# 直接调出系统文件夹（用户要求：数据就存在这个文件夹里，点一下能看见）
	var opendir := _ghost_btn("打开数据文件夹", 24)
	opendir.custom_minimum_size = Vector2(260, 64)
	opendir.pressed.connect(func() -> void:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LOADOUT_DIR))
		OS.shell_open(ProjectSettings.globalize_path(LOADOUT_DIR)))
	ops2.add_child(opendir)

	var paste := _ghost_btn("从剪贴板粘贴", 24)
	paste.custom_minimum_size = Vector2(260, 64)
	paste.pressed.connect(_loadout_paste)
	ops2.add_child(paste)

	_loadout_hint = _label("", 22, UIS.ACC)
	_loadout_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_loadout_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ops2.add_child(_loadout_hint)

	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(sc)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)

	var names := _loadout_files()
	if names.is_empty():
		list.add_child(_label("（还没有版本）先点上面的「保存当前」", 24, UIS.T3))
	for fn in names:
		list.add_child(_loadout_row(str(fn)))
		list.add_child(_line())


func _open_setup() -> void:
	# ⚠⚠ 回准备页 = 结束对局 or ESC 中途取消，两种都得把音频收干净。
	#   放在最前面：下面会重建整套 UI，中间任何一步 return 都不能漏掉这一步
	stop_all_audio()
	state = "setup"
	floats.clear()
	_close_result()
	_remove_exit_btn()

	# ⚠ 从肉鸽战斗退回来：balls 里装的是临时造的玩家球和敌人，
	#   不清掉的话名单页会把敌人当成你的球摆出来，下一次动任何东西就会写进存档
	if rogue_mode:
		rogue_mode = false
		rogue_player = null
		balls = []          # 逼下面那条分支重新读 roster.json

	# ⚠ 种子局/记录复现局用的是对局码里带来的临时名单：回准备页必须换回来，
	#   不然「点一次记录」就等于把你现在的阵容永久换成那条记录的阵容
	if not _lineup_stash.is_empty():
		balls = _lineup_stash.duplicate()
		_lineup_stash.clear()

	_restore_roster()

	if balls.is_empty():
		if not _load_roster():
			balls = build_match()
			# ⚠ 首次运行也必须套作者数值 —— 用户 2026-12-03 立规：
			#   别人下载打开后用的必须是我调过的那一套，不是代码写死的初始值。
			_apply_author_defaults()

	_new_ui()
	_expand_ui(true)

	var margin := _page_margin(44)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 18)
	margin.add_child(page)

	# ══ 页头（全宽）══
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 20)
	page.add_child(head)

	var t := _label("弹球对战", UIS.FS_HERO, UIS.T1)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(t)

	if wide:
		var hint := _label("点名单里的球调参数", UIS.FS_LABEL, UIS.T3)
		hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		head.add_child(hint)

	var bk := _ghost_btn("图 鉴", 22)
	bk.custom_minimum_size = Vector2(140, 64)
	bk.pressed.connect(_open_codex)
	head.add_child(bk)

	# 数值库入口（2026-12-13 用户要求）：存/取/复制/粘贴一整套调好的数值
	var db := _ghost_btn("数 据", 22)
	db.custom_minimum_size = Vector2(140, 64)
	db.add_theme_color_override("font_color", UIS.ACC)
	db.pressed.connect(_open_data_library)
	head.add_child(db)

	# ⚠ 肉鸽入口【2026-12-08 按用户要求尘封】：按钮删掉，入口没了就是没了。
	#   _open_rogue() / rogue.gd / rogue_data.gd / start_rogue_battle() 全部原样保留，
	#   一行代码没删 —— 想重新放开，把下面五行取消注释就能回来。
	# var rg := _ghost_btn("肉 鸽", 22)
	# rg.custom_minimum_size = Vector2(140, 64)
	# rg.add_theme_color_override("font_color", UIS.ACC)
	# rg.pressed.connect(_open_rogue)
	# head.add_child(rg)

	page.add_child(_line())

	# ══ 主体：宽屏三栏 / 竖屏单列流 ══
	#   ⚠ 竖屏不能再有 300 宽的左栏 —— 1080 被吃掉三成，设置区必然溢出
	var body: BoxContainer
	if wide:
		body = HBoxContainer.new()
		body.add_theme_constant_override("separation", 24)
	else:
		body = VBoxContainer.new()
		body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(body)

	if wide:
		body.add_child(_ball_library())
	else:
		body.add_child(_ball_strip())

	# ── 中栏：上场名单 + 阵容分析
	var mid := VBoxContainer.new()
	mid.add_theme_constant_override("separation", 16)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(mid)

	# 中栏整块都能接住从左边拖过来的球：拖到列表上、拖到空白处都算上场
	mid.set_drag_forwarding(Callable(),
		func(_at: Vector2, data) -> bool: return _is_ball_drag(data),
		func(_at: Vector2, data) -> void: _on_drop_ball(data))

	var scroll := _register_scroll(ScrollContainer.new())
	# ⚠ 高度按名单条数封顶（最多 6 行），剩下的竖向空间留给下面的阵容分析板。
	#   以前这里是 EXPAND_FILL：名单短的时候把整块空间都吃了，
	#   中间留出一大块死黑，分析板被顶到最下面
	scroll.size_flags_vertical = Control.SIZE_FILL
	scroll.custom_minimum_size = Vector2(0, clampf(float(balls.size()) * 134.0 + 16.0, 240.0, 760.0))
	# ⚠ 横向必须允许滚动：行内有一堆定宽标签，不让横滚的话
	#   它会把自己的最小宽度顶到父容器上，把左右两栏一起压扁
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	mid.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 12)
	scroll.add_child(list)

	if balls.is_empty():
		# ⚠ 空态不许写方位词（体验规范 §9.8）：这个函数宽屏/竖屏共用，
		#   宽屏球库在左、竖屏球库在上，写死「上边」会有一边指错
		# ⚠ 字色下限 T2：这里没圆、没底、没按钮，颜色是唯一信息载体，
		#   降到 T3/T4 就从「这里还没有内容」变成「有内容但你不能碰」
		var empty := _label("名单是空的。点球库里任意一颗球，它就会上场。",
				UIS.FS_BODY, UIS.T2)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(empty)
	for i in balls.size():
		list.add_child(_ball_row(i))

	# 阵容分析板：接住名单下面那块半屏死黑（体验规范 §3.1 · P0）
	mid.add_child(_lineup_board())

	# 板子下面留一段可伸缩的空白：这里露的是页面背景（淡网格 + 光晕），
	# 比把卡片硬撑到整块屏高、里面空一片要好看
	var tail := Control.new()
	tail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_child(tail)

	# ── 右栏 / 底部：对局设置 + 开战
	body.add_child(_setup_settings_column())


# 竖屏用的球库横条：25 颗横着滚，比吃掉 300px 宽的左栏划算
func _ball_strip() -> Control:
	var s := ScrollContainer.new()
	_register_scroll(s)
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	s.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.custom_minimum_size = Vector2(0, 168)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	s.add_child(row)
	for pool in [BALL_GROUP_SPECIAL, BALL_GROUP_ELITE]:
		for type in BALL_TYPES:
			if _ball_group_of(type) != pool:
				continue
			row.add_child(_lib_cell(type))
	return s


# ═══════════════════════════════════════════════════════════════
#  设置栏：时长 / 场地 / 种子 / 开战
#  宽屏是右侧 400 竖栏（开战贴底），竖屏是全宽一组（开战在最下）
#  ⚠ 标签独立成行、选项进 Grid —— 旧版「76px 标签 + 5 个按钮横排」
#    最小宽度就要 596，一进 1080 宽必然溢出
# ═══════════════════════════════════════════════════════════════

func _setup_settings_column() -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	if wide:
		# ⚠ 宽度按视口比例取，不写死。实际画布常常是 3400+ 宽（窗口按高度铺满），
		#   写死 400 只占 12%，看着像一条窄缝
		col.custom_minimum_size = Vector2(clampf(view_size.x * 0.20, 380.0, 560.0), 0)

	# ── 时长
	col.add_child(_label("时长", UIS.FS_LABEL, UIS.T3))
	var tg := GridContainer.new()
	tg.columns = 3 if wide else 5
	tg.add_theme_constant_override("h_separation", 8)
	tg.add_theme_constant_override("v_separation", 8)
	col.add_child(tg)
	for v in TIME_CHOICES:
		var sel: bool = (v <= 0.0 and time_limit <= 0.0) or (v > 0.0 and is_equal_approx(v, time_limit))
		var tb := _ghost_btn("不限" if v <= 0.0 else "%d 秒" % int(v), 22)
		tb.custom_minimum_size = Vector2(108, 64)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_sel_look(tb, sel)
		tb.pressed.connect(_on_pick_time.bind(v))
		tg.add_child(tb)

	# ── 场地
	col.add_child(_label("场地", UIS.FS_LABEL, UIS.T3))
	var sg := GridContainer.new()
	sg.columns = 2 if wide else 4
	sg.add_theme_constant_override("h_separation", 8)
	sg.add_theme_constant_override("v_separation", 8)
	col.add_child(sg)
	for i in ARENA_PRESETS.size():
		var pv: float = ARENA_PRESETS[i]
		var psel: bool = (not arena_custom) and is_equal_approx(pv, arena_side)
		var pb := _ghost_btn("%s %d" % [ARENA_PRESET_NAMES[i], int(pv)], 22)
		pb.custom_minimum_size = Vector2(150, 64)
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_sel_look(pb, psel)
		pb.pressed.connect(_set_arena.bind(pv, false))
		sg.add_child(pb)

	var cbtn := _ghost_btn("自定义" if not arena_custom else "自定义 %d" % int(arena_side), 22)
	cbtn.custom_minimum_size = Vector2(150, 64)
	cbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sel_look(cbtn, arena_custom)
	cbtn.pressed.connect(_set_arena.bind(arena_side, true))
	sg.add_child(cbtn)

	# 自定义档才摆输入条，省得平时占一行
	if arena_custom:
		col.add_child(_arena_field())

	# ── 对局种子：填了同一颗种子 + 同一份名单，对局过程/结果就按同一条路走
	col.add_child(_label("种子", UIS.FS_LABEL, UIS.T3))

	seed_input = LineEdit.new()
	seed_input.placeholder_text = "留空 = 每局随机（结算页会给对局码）"
	seed_input.custom_minimum_size = Vector2(0, 64)
	seed_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_input.add_theme_font_override("font", font)
	seed_input.add_theme_font_size_override("font_size", 22)
	seed_input.add_theme_stylebox_override("normal", _field_style(UIS.BG_INSET))
	seed_input.add_theme_stylebox_override("focus", _field_style(UIS.BG_INSET))
	# 输入实时解析成 next_seed（+ 名单）：77 开头的长数字 = 带名单的对局码；
	# 其它纯数字 = 只用这个种子（名单不动）；清空/乱填 → 回到随机。
	# ⚠ 别把解析放到 start_battle —— 那会把程序里设好的 next_seed 冲掉
	# ⚠ 走 _parse_seed_code：纯数字对局码 / 老格式「812345@音速球,石头球」都吃
	seed_input.text_changed.connect(func(t: String) -> void:
		_parse_seed_code(t))
	col.add_child(seed_input)

	var seed_hint := _label("短数字 = 只换种子（名单不动）；77 开头的长数字对局码 = 连名单一起复现", 18, UIS.T3)
	seed_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# ⚠ 必须 EXPAND_FILL：不给宽度的话 Label 按整行文字撑开，autowrap 永远不触发，
	#   在窄栏里会直接顶出右边界
	seed_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_hint.custom_minimum_size = Vector2(0, 0)
	col.add_child(seed_hint)

	# ── 对局记录：最近 50 场，点一下就按那场的名单 + 种子重开
	#   ⚠ 空表时别用 disabled（这个主题下禁用态就是个灰字，认不出是按钮），
	#     照常可点，里面自己会写「还没有记录」
	var rec_btn := _ghost_btn("对局记录（%d）" % match_history.size(), 22)
	rec_btn.custom_minimum_size = Vector2(0, 64)
	rec_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rec_btn.pressed.connect(_open_records)
	col.add_child(rec_btn)

	# ── 做局搜索：指定名单 + 赢家 + 剩余血量，让游戏自己找一个能打出这个结果的种子
	var hunt_btn := _ghost_btn("做局搜索（指定赢家找种子）", 22)
	hunt_btn.custom_minimum_size = Vector2(0, 64)
	hunt_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hunt_btn.pressed.connect(_open_hunt)
	col.add_child(hunt_btn)

	# 所有球都在同一队时提醒一句：同队不掉血，这种局只能靠时长收场
	var pl_all := players()
	if pl_all.size() >= 2:
		var sides := {}
		var any_team := false
		for b in pl_all:
			if b.team != 0:
				any_team = true
				sides[b.team] = true
			else:
				sides[b] = true
		if any_team and sides.size() <= 1:
			var wl := _label("所有球都在同一队：互相打不掉血，只有设了时长才会结束",
					UIS.FS_LABEL, UIS.WARN)
			wl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			col.add_child(wl)

	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(sp)

	# ── 开战
	var go := _solid_btn("开　战", 36)
	go.custom_minimum_size = Vector2(0, 84)
	if balls.size() < 2:
		go.disabled = true
		go.text = "球库还是空的，先拖一个球进来" if balls.is_empty() else "至少要 2 个球"
		# 整个按钮一起灰下去。只改字色的话板体还在，看着像还能点
		var dead: StyleBoxFlat = UIS.plate(UIS.BG_CARD, UIS.R_M, Color("#ffffff", 0.04), 0.0, Vector2.ZERO)
		go.add_theme_stylebox_override("normal", dead)
		go.add_theme_stylebox_override("hover", dead)
		go.add_theme_stylebox_override("pressed", dead)
		go.add_theme_stylebox_override("disabled", dead)
		go.add_theme_color_override("font_color", UIS.T4)
		go.add_theme_color_override("font_disabled_color", UIS.T4)
	else:
		go.pressed.connect(start_battle)
	col.add_child(go)
	return col


# ═══════════════════════════════════════════════════════════════
#  球库 / 图鉴的分类折叠
#
#  用户 2026-11-07：把光之女皇单独开一类「特种球」，现在已有的球全部收进
#  「精英球」并默认折起来（左栏 18 个图标要滚三屏，分开之后一眼能选）。
#  ⚠ 展开状态按类别名记在 _ball_group_open 里，退出去再进来还是上次那个样子。
#  ⚠ 两个分类默认都折起来（用户 2026-11-08：「一进游戏特种球默认展开，把它弄成默认折叠」）。
#    点一下标题就展开，展开状态记在 _ball_group_open 里，退出去再进来还是上次那个样子。
# ═══════════════════════════════════════════════════════════════

func _ball_group_of(s) -> String:
	return BALL_GROUP_SPECIAL if SPECIAL_BALL_PATHS.has(str(s.resource_path)) else BALL_GROUP_ELITE


func _ball_group_count(title: String) -> int:
	var n := 0
	for s in BALL_TYPES:
		if _ball_group_of(s) == title:
			n += 1
	return n


# 造一个类别块：一行可点的标题（▾ 精英球　18 个）+ 一个空的 body，
# 调用方往 body 里塞图标网格（球库）或卡片（图鉴）
func _ball_cat(parent: Control, title: String) -> VBoxContainer:
	var holder := VBoxContainer.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.add_theme_constant_override("separation", 12)
	parent.add_child(holder)

	# 默认全部折叠：_ball_group_open 里没有记录时一律收着
	var open: bool = bool(_ball_group_open.get(title, false))

	var head := Button.new()
	head.toggle_mode = true
	head.button_pressed = open
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.custom_minimum_size = Vector2(0, 52)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_theme_font_size_override("font_size", 23)
	head.add_theme_color_override("font_color", Color("#d8f04a"))
	head.add_theme_color_override("font_hover_color", Color("#d8f04a"))
	head.add_theme_color_override("font_pressed_color", Color("#d8f04a"))
	head.add_theme_stylebox_override("normal", _field_style(UIS.BG_CARD, UIS.L_EDGE))
	head.add_theme_stylebox_override("hover", _field_style(UIS.BG_CARD_HI, UIS.ACC_SOFT))
	head.add_theme_stylebox_override("pressed", _field_style(UIS.BG_RAISE, UIS.L_EDGE))
	head.add_theme_stylebox_override("focus", _field_style(UIS.BG_CARD, UIS.ACC))
	holder.add_child(head)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	holder.add_child(body)

	var paint := func(is_open: bool) -> void:
		head.text = (SYM_ARROW_OPEN if is_open else SYM_ARROW_CLOSED) + "　" + title + "　%d 个" % _ball_group_count(title)
		body.visible = is_open
		_ball_group_open[title] = is_open

	head.pressed.connect(func() -> void: paint.call(head.button_pressed))
	paint.call(open)
	return body


# ═══════════════════════════════════════════════════════════════
#  左栏球库
#  每个球种一颗圆图标，下面挂名字；点一下上场，按住拖到右边也行
# ═══════════════════════════════════════════════════════════════

func _ball_library() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIS.plate(UIS.BG_RAISE, UIS.R_XL, UIS.L_EDGE, 16.0, Vector2(0, 6)))
	UIS.decorate(panel, Color(1, 1, 1, 0.16), 14.0)
	# ⚠ 宽度按视口比例取：实际画布常常 3400+ 宽，写死 300 只占 9%
	panel.custom_minimum_size = Vector2(clampf(view_size.x * 0.245, 380.0, 560.0), 0)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 20)
	panel.add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	pad.add_child(col)

	col.add_child(_label("球 库", UIS.FS_TITLE, UIS.T1))

	var hint := _label("点一下上场　拖到右边也行", UIS.FS_UNIT, UIS.T4)
	hint.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	col.add_child(hint)

	col.add_child(_line())

	var scroll := _register_scroll(ScrollContainer.new())
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	# 分类：特种球（光之女皇）→ 精英球（其余），两个都默认收起
	var host := VBoxContainer.new()
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.add_theme_constant_override("separation", 18)
	scroll.add_child(host)

	for gname in [BALL_GROUP_SPECIAL, BALL_GROUP_ELITE]:
		var body := _ball_cat(host, gname)
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 14)
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body.add_child(grid)
		for s in BALL_TYPES:
			if _ball_group_of(s) == gname:
				grid.add_child(_lib_cell(s))

	return panel


# ── 曼巴球的像素图标 ────────────────────────────────────────────────
# 这张图是用户自己在画板（_工具/画板_球图标.html）上画的，一格一个字符：
#   '-' = 空、'0' = 淡蓝、'1' = 深褐（号码牌）、'2' = 金。
# 想改图标就改这几行，代码不用动；号码会自动在「1 号色」的范围里居中缩放。
# ⚠ 外面那圈是【正圆】不是台阶：逐行按圆的弦长切，所以边是圆的，里面还是方块色块。
const MAMBA_ICON_ROWS := [
	"----0000----",
	"--00000000--",
	"-0001111000-",
	"-0001111000-",
	"000011110000",
	"000011110000",
	"022222222220",
	"022222222220",
	"-22222222220",
	"-2222222222-",
	"--22222222--",
	"----2222----",
]
const MAMBA_ICON_PALETTE := {
	"0": Color("#68c0e4"),
	"1": Color("#624109"),
	"2": Color("#d8f04a"),
}
const MAMBA_ICON_PLATE_CH := "1"   # 哪个色号算「号码牌」：号码按它的包围盒居中和缩放
const MAMBA_ICON_NUMBER := "24"
const MAMBA_ICON_NUM_DY := 1.6     # 号码相对牌子往下挪多少格（用户要它压到金色区上）
const MAMBA_ICON_LIGHT := Color("#f4f8f7")
const MAMBA_ICON_INK := Color("#2b1a3a")


func _is_mamba(x) -> bool:
	if x == null:
		return false
	var sc: Script = x if x is Script else x.get_script()
	return sc != null and String(sc.resource_path).ends_with("balls/mamba.gd")


# 给任意 Control 挂上「这颗球长什么样」的画法，尺寸跟着控件走：
# 球库格子、右边名单行、图鉴页头图用的都是这一个函数，三处长得一样。
func _paint_ball_icon(c: Control, b) -> void:
	c.clip_contents = true
	# 图标是 124×124，球的贴图（强尼的帽子 320px）要缩一半多 ——
	# 不开 mipmap 就会在帽檐上采出一圈假网格。只有开了 mip 的贴图受影响
	c.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if _is_mamba(b):
		c.draw.connect(func() -> void: _draw_mamba_icon(c))
	else:
		c.draw.connect(func() -> void: _draw_ball_icon(c, b))


# 把一个 Control 画成像素球 + 号码。尺寸跟着控件走，124 也好、放大也好都不糊。
func _draw_mamba_icon(c: Control) -> void:
	var rows: Array = MAMBA_ICON_ROWS
	var n: int = rows.size()
	var side: float = minf(c.size.x, c.size.y)
	if side < 24.0:
		return
	var cell: float = floorf(side / float(n))          # 取整格，方块才不会糊边
	var total: float = cell * float(n)
	var ox: float = roundf((c.size.x - total) * 0.5)
	var oy: float = roundf((c.size.y - total) * 0.5)

	# 点阵解成 n×n 字符表；圆边会把「没画的格子」露出来，
	# 所以空格子先向左右借最近的实心色填上，圆才不会有豁口
	var grid: Array = []
	for gy in n:
		var line: String = rows[gy]
		var cols: Array = []
		for gx in line.length():
			cols.append(line[gx])
		grid.append(cols)
	for gy in n:
		for gx in n:
			if grid[gy][gx] != "-":
				continue
			var pick: String = "-"
			var k: int = 1
			while k < n and pick == "-":
				if gx - k >= 0 and grid[gy][gx - k] != "-":
					pick = grid[gy][gx - k]
				elif gx + k < n and grid[gy][gx + k] != "-":
					pick = grid[gy][gx + k]
				k += 1
			grid[gy][gx] = pick

	var ctr := Vector2(ox + total * 0.5, oy + total * 0.5)
	var rad: float = total * 0.5

	# 号码牌包围盒先量出来（按整格算，不受圆边裁切影响）
	var box := Rect2()
	var has_box: bool = false
	var plate: Color = Color.MAGENTA
	for gy in n:
		for gx in n:
			if grid[gy][gx] != MAMBA_ICON_PLATE_CH:
				continue
			var r := Rect2(ox + float(gx) * cell, oy + float(gy) * cell, cell, cell)
			box = r if not has_box else box.merge(r)
			plate = MAMBA_ICON_PALETTE[MAMBA_ICON_PLATE_CH]
			has_box = true

	# 逐行铺：一行一像素，按圆的弦宽只画弦内那段，相邻同色合并成一条。
	# 这样边是正圆，里面的色块边界还压在格线上，两个味道都在。
	for gy in n:
		var y0: float = oy + float(gy) * cell
		for sub in int(cell):
			var py: float = y0 + float(sub) + 0.5
			var dy: float = py - ctr.y
			if absf(dy) >= rad:
				continue
			var half: float = sqrt(rad * rad - dy * dy)
			var x_lo: float = ctr.x - half
			var x_hi: float = ctr.x + half
			var run_ch: String = ""
			var run_x0: float = 0.0
			var run_x1: float = 0.0
			for gx in n:
				var ch: String = grid[gy][gx]
				if ch == "-" or not MAMBA_ICON_PALETTE.has(ch):
					continue
				var cx0: float = maxf(ox + float(gx) * cell, x_lo)
				var cx1: float = minf(ox + float(gx + 1) * cell, x_hi)
				if cx1 <= cx0:
					continue
				if ch == run_ch and absf(cx0 - run_x1) < 0.02:
					run_x1 = cx1
					continue
				if run_ch != "":
					c.draw_rect(Rect2(run_x0, y0 + float(sub), run_x1 - run_x0, 1.0),
						MAMBA_ICON_PALETTE[run_ch])
				run_ch = ch
				run_x0 = cx0
				run_x1 = cx1
			if run_ch != "":
				c.draw_rect(Rect2(run_x0, y0 + float(sub), run_x1 - run_x0, 1.0),
					MAMBA_ICON_PALETTE[run_ch])

	# 号码：牌子深就用浅字，牌子浅就用深字，不写死颜色，换配色也不会看不见。
	# 号码整体可以往下挪（MAMBA_ICON_NUM_DY），挪出去会压在金色区上，
	# 所以字外面永远描一圈反色的边——跨在棕/金两种底上都不糊。
	if has_box:
		var f: Font = ThemeDB.fallback_font
		var txt := MAMBA_ICON_NUMBER
		var fs: int = int(box.size.y * 0.88)
		var tsize: Vector2 = f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs)
		var maxw: float = box.size.x * 0.86
		while tsize.x > maxw and fs > 6:
			fs -= 1
			tsize = f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs)
		var dark_plate: bool = plate.get_luminance() < 0.45
		var fill: Color = MAMBA_ICON_LIGHT if dark_plate else MAMBA_ICON_INK
		var edge: Color = MAMBA_ICON_INK if dark_plate else MAMBA_ICON_LIGHT
		var cy: float = box.position.y + box.size.y * 0.5 + cell * MAMBA_ICON_NUM_DY
		var base := Vector2(
			roundf(box.position.x + (box.size.x - tsize.x) * 0.5),
			roundf(cy + (f.get_ascent(fs) - f.get_descent(fs)) * 0.5))
		c.draw_string_outline(f, base, txt, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs,
			maxi(int(roundf(fs * 0.16)), 2), edge)
		c.draw_string(f, base, txt, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs, fill)


# 普通球的图标：照战场上的画法来，跟 main._draw_world 用的是同一套图元，
# 所以球库里看到的和场上飞的是同一颗球（颜色、暗边、高光一模一样）。
# 自带身子的球（猫脸、贴图）整段交给它自己的 draw_extra——战场上也是它自己画。
# 球心的 pos 被搬到图标中心、半径缩到贴边，其余比例全按世界坐标走。
func _draw_ball_icon(c: Control, b) -> void:
	var side: float = minf(c.size.x, c.size.y)
	if b == null or side < 16.0:
		return
	var margin: float = 1.0
	if b.has_method("icon_margin"):
		margin = maxf(float(b.icon_margin()), 1.0)
	var s: float = maxf((side * 0.5 - maxf(side * 0.04, 3.0)) / maxf(float(b.radius) * margin, 1.0), 0.0001)
	var ctr := Vector2(c.size.x, c.size.y) * 0.5
	c.draw_set_transform(ctr - b.pos * s, 0.0, Vector2(s, s))
	# 缩略图模式：球自己知道「这一笔是画在格子里，不是战场」，好把剑/巨石收起来
	b.icon_mode = true
	if b.has_custom_body():
		b.draw_extra(c, ThemeDB.fallback_font)
	else:
		c.draw_circle(b.pos, b.radius, b.color)
		c.draw_arc(b.pos, b.radius - 1.5, 0.0, TAU, 48, Color(0, 0, 0, 0.28), 3.0)
		c.draw_circle(b.pos + Vector2(-b.radius * 0.32, -b.radius * 0.34), b.radius * 0.3,
			Color(1, 1, 1, 0.10))
		# 球体是圆球、但球面还有自己的部件要露出来的（钢铁侠球）：叠上 draw_extra / draw_overlay
		if b.has_method("icon_shows_decor") and b.icon_shows_decor():
			b.draw_extra(c, ThemeDB.fallback_font)
			if b.has_method("draw_overlay"):
				b.draw_overlay(c, ThemeDB.fallback_font)
	# 有些球的「家伙」是画在球后面的（三叉戟），战场上那一层图标里没有，
	# 所以留个口子让它自己补上。
	# ⚠ 这类球内部会 set_transform_matrix（贴精灵），会把上面这层图标变换覆盖掉，
	#   所以先把这层变换告诉它，让它自己去乘（否则戟会画到世界坐标上去，格子里看不到）
	if b.has_method("draw_icon"):
		if b.get("icon_xf") != null:
			b.icon_xf = Transform2D(0.0, Vector2(s, s), 0.0, ctr - b.pos * s)
		b.draw_icon(c)
	b.icon_mode = false
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# 这颗球在名单里出现了几份、第一份是哪一队（球库格子右上角那个点用）
#   n == 0 → 没上场，不画点
#   n == 1 → 点里写队伍号；队号 0 写「·」
#   n >  1 → 点里写份数（同一颗球可以上好几份，这时队号一个点表达不了）
func _lib_meta(s) -> Dictionary:
	var n := 0
	var team := 0
	var path: String = String(s.resource_path)
	for b in balls:
		var sc: Script = b.get_script()
		if sc != null and String(sc.resource_path) == path:
			n += 1
			if n == 1:
				team = int(b.team)
	return {"n": n, "team": team}


# 已上场圆点：28 直径 + 2px 底色外圈
#   ⚠ 外圈必须画。不画的话 28px 圆点贴在 124 的球图标上会糊成一坨，
#     分不清是「标记」还是「这颗球有第二个颜色」
func _draw_field_badge(c: Control, team: int, n: int) -> void:
	var d := 28.0
	var ctr := Vector2(c.size.x - d * 0.5 - 8.0, d * 0.5 + 8.0)
	c.draw_circle(ctr, d * 0.5 + 2.0, UIS.BG_RAISE)
	c.draw_circle(ctr, d * 0.5, UIS.team_color(team) if team > 0 else UIS.T3)

	var txt := str(n) if n > 1 else str(team)
	if n == 1 and team == 0:
		txt = "·"
	var fs := 18
	var f: Font = ThemeDB.fallback_font
	var ts: Vector2 = f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	# 队伍色都是亮的（#4fd0e6 / #f0b45a / #b98cf0 / 灰），所以字用深墨
	c.draw_string(f, ctr + Vector2(-ts.x * 0.5, f.get_ascent(fs) * 0.5 - 1.0), txt,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("#08110c"))


func _lib_cell(s) -> Control:
	var tmp = s.new()

	var cell := VBoxContainer.new()
	cell.add_theme_constant_override("separation", 6)

	# 球库图标：按钮只负责点击/拖拽，样子全交给上面那层自绘 Control。
	# 普通球画成战场上的样子（实心圆 + 暗边 + 高光，跟 main._draw_world 同一套图元），
	# 自带身子的球（猫脸、贴图那种）交给它自己的 draw_extra；
	# 曼巴球是用户自己画的像素球（见 _draw_mamba_icon）。都不再写球名头一个字。
	var icon := Button.new()
	icon.custom_minimum_size = Vector2(124, 124)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.text = ""
	icon.tooltip_text = "%s\n点一下上场　按住拖到右边也行" % tmp.display_name

	# 背景只留一层很淡的圆，用来给悬停/按下一点反馈；球本身由自绘那层画
	var nrm := StyleBoxFlat.new()
	nrm.bg_color = Color(1, 1, 1, 0.03)
	nrm.set_corner_radius_all(62)
	icon.add_theme_stylebox_override("normal", nrm)
	var hov: StyleBoxFlat = nrm.duplicate()
	hov.bg_color = Color(1, 1, 1, 0.22)
	icon.add_theme_stylebox_override("hover", hov)
	var prs: StyleBoxFlat = nrm.duplicate()
	prs.bg_color = Color(1, 1, 1, 0.02)
	icon.add_theme_stylebox_override("pressed", prs)

	var art := Control.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_paint_ball_icon(art, tmp)
	icon.add_child(art)

	# ── 已上场标记（2026-12-05 用户拍板换方案）
	#   旧方案是给格子加 10% 荧光描边，实测对比度 1.30:1 —— 等于没画。
	#   现在改双通道：28×28 队伍色圆点（内含队伍号/份数）+ 名字降一级。
	#   色弱也分得清，而且不跟荧光强调色抢。
	var meta: Dictionary = _lib_meta(s)
	var on_field: bool = int(meta["n"]) > 0
	if on_field:
		var badge := Control.new()
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var bteam: int = int(meta["team"])
		var bcount: int = int(meta["n"])
		badge.draw.connect(func() -> void: _draw_field_badge(badge, bteam, bcount))
		icon.add_child(badge)

	# 点一下 = 上场（call_deferred：_on_add_ball 会把整个界面重建一遍，
	# 包括这颗按钮自己，必须等这次点击事件走完再动手）
	icon.pressed.connect(func() -> void: _on_add_ball.call_deferred(s))

	# 拖拽：拖出去的时候手上带一个小圆片，看着像在搬这颗球
	_drag_pass.append(icon)     # 手机上从这儿按下去是要拖球，不是滚列表（见 _drag_owner）
	icon.set_drag_forwarding(
		func(_at: Vector2) -> Variant:
			var ghost := Panel.new()
			var gs := StyleBoxFlat.new()
			gs.bg_color = Color(tmp.color, 0.85)
			gs.set_corner_radius_all(30)
			ghost.add_theme_stylebox_override("panel", gs)
			ghost.custom_minimum_size = Vector2(60, 60)
			ghost.size = Vector2(60, 60)
			icon.set_drag_preview(ghost)
			return {"kind": "ball", "path": s.resource_path},
		func(_at: Vector2, data) -> bool: return _is_ball_drag(data),
		func(_at: Vector2, data) -> void: _on_drop_ball(data)
	)

	cell.add_child(icon)

	# 名字：已上场的降一级（UIS.T3），hover 时回到 T1
	#   ⚠ 不降级的话，色点就成了唯一信号，而格子本来就一屏十几个 —— 得有第二通道
	#   ⚠ hover 必须真的有变化，否则用户以为坏了
	var nm := _label(tmp.display_name, 21, UIS.T2)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if on_field:
		nm.add_theme_color_override("font_color", UIS.T3)
		icon.mouse_entered.connect(func() -> void:
			nm.add_theme_color_override("font_color", UIS.T1))
		icon.mouse_exited.connect(func() -> void:
			nm.add_theme_color_override("font_color", UIS.T3))
	cell.add_child(nm)

	return cell


func _is_ball_drag(data) -> bool:
	return data is Dictionary and str(data.get("kind", "")) == "ball"


# 拖到右栏松手 = 加进场上。用 call_deferred 是因为 _on_add_ball 会把整个
# 界面重建一遍（包括正在被拖的那个图标），必须等这次拖放事件走完再动手
func _on_drop_ball(data) -> void:
	if not _is_ball_drag(data):
		return
	var path: String = str(data.get("path", ""))
	for s in BALL_TYPES:
		if s.resource_path == path:
			sfx_auto("ui_drag_drop", -8.0, 0.0, 0)
			_on_add_ball.call_deferred(s)
			return


# ═══════════════════════════════════════════════════════════════
#  阵容分析板（名单页中部）
#  只干一件事：把「名单最后一行」到「时长」之间那块半屏死黑接住，
#  让视线有落点。数据全部现算，不进存档。
# ═══════════════════════════════════════════════════════════════

func _lineup_board() -> Control:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(0, 240)
	p.size_flags_vertical = Control.SIZE_FILL
	p.add_theme_stylebox_override("panel",
		UIS.plate(UIS.BG_RAISE, UIS.R_L, UIS.L_EDGE, 16.0, Vector2(0, 6)))
	UIS.decorate(p, Color(1, 1, 1, 0.16), 12.0)

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 24)
	p.add_child(pad)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	pad.add_child(vb)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	vb.add_child(head)
	var t := _label("阵容分析", UIS.FS_TITLE, UIS.T1)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	head.add_child(_label("点行尾的箭头进参数页", UIS.FS_LABEL, UIS.T3))

	vb.add_child(_line())

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	vb.add_child(row)

	# 左：按队伍分组
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(left)
	left.add_child(_label("对阵", UIS.FS_LABEL, UIS.T3))

	var groups: Array = _team_groups()
	if groups.is_empty():
		left.add_child(_label("名单还是空的，从左边的球库拖一颗上来", UIS.FS_BODY, UIS.T4))
	for g in groups:
		left.add_child(_group_row(g))
		# 每颗球单独一行：既是对阵细节，也把这个卡片撑满
		for mem in g["balls"]:
			left.add_child(_member_row(mem, int(g["team"])))

	# 右：合计
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 10)
	right.custom_minimum_size = Vector2(260, 0)
	row.add_child(right)
	right.add_child(_label("合计", UIS.FS_LABEL, UIS.T3))
	var agg: Dictionary = _lineup_agg()
	right.add_child(_stat_row("总生命", "%.0f" % float(agg["hp"])))
	right.add_child(_stat_row("最快速度", "%.0f" % float(agg["spd"])))
	right.add_child(_stat_row("平均半径", "%.0f" % float(agg["rad"])))
	return p


func _team_groups() -> Array:
	var idx := {}
	var out: Array = []
	for b in players():
		var key: int = int(b.team)
		if not idx.has(key):
			idx[key] = out.size()
			out.append({"team": key, "count": 0, "hp": 0.0, "spd": 0.0, "balls": []})
		var g: Dictionary = out[idx[key]]
		g["count"] = int(g["count"]) + 1
		g["hp"] = float(g["hp"]) + float(b.max_hp)
		g["spd"] = float(g["spd"]) + float(b.travel_speed)
		(g["balls"] as Array).append({
			"name": str(b.display_name),
			"hp": float(b.max_hp),
			"spd": float(b.travel_speed),
		})
	return out


# 阵容明细的一行：缩进 + 队伍色圆点 + 球名 + 血/速
func _member_row(mem: Dictionary, team: int) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var ind := Control.new()
	ind.custom_minimum_size = Vector2(20, 0)
	row.add_child(ind)

	var d := Panel.new()
	d.custom_minimum_size = Vector2(9, 9)
	d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = UIS.team_color(team)
	dsb.set_corner_radius_all(50)
	d.add_theme_stylebox_override("panel", dsb)
	row.add_child(d)

	var nm := _label(str(mem["name"]), UIS.FS_LABEL, UIS.T2)
	nm.custom_minimum_size = Vector2(150, 0)
	row.add_child(nm)

	var v := _label("血 %d　速 %d" % [int(mem["hp"]), int(mem["spd"])], UIS.FS_LABEL, UIS.T3)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	return row


func _group_row(g: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	# 队伍色竖条：4px，和徽章同色
	var bar := ColorRect.new()
	bar.color = UIS.team_color(int(g["team"]))
	bar.custom_minimum_size = Vector2(4, 0)
	row.add_child(bar)

	var nm := "散人" if int(g["team"]) == 0 else "%d 队" % int(g["team"])
	var a := _label("%s · %d 颗" % [nm, int(g["count"])], UIS.FS_BODY, UIS.T1)
	a.custom_minimum_size = Vector2(140, 0)
	row.add_child(a)

	var b := _label("血 %.0f" % float(g["hp"]), UIS.FS_BODY, UIS.T2)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(b)
	return row


func _lineup_agg() -> Dictionary:
	var hp := 0.0
	var spd := 0.0
	var rad := 0.0
	var n := 0
	for b in players():
		hp += float(b.max_hp)
		spd = maxf(spd, float(b.travel_speed))
		rad += float(b.radius)
		n += 1
	return {"hp": hp, "spd": spd, "rad": rad / float(maxi(n, 1))}


func _stat_row(k: String, v: String) -> Control:
	var row := HBoxContainer.new()
	var a := _label(k, UIS.FS_LABEL, UIS.T3)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	a.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	row.add_child(a)
	row.add_child(_label(v, UIS.FS_KEY, UIS.T1))
	return row


func _ball_row(i: int) -> Control:
	var b = balls[i]

	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 122)
	# 名单行是「一行数据」，描边走 L_HAIR（行内分隔档）
	btn.add_theme_stylebox_override("normal", _list_row_style(Color("#172028")))
	btn.add_theme_stylebox_override("hover", _list_row_style(Color("#1e2831")))
	btn.add_theme_stylebox_override("pressed", _list_row_style(Color("#243038")))
	btn.pressed.connect(_open_ball_params.bind(i))

	var pad := MarginContainer.new()
	pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 16)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(row)

	# 行首那颗球：跟球库格子用同一套画法，圆的就是圆的，
	# 不再是一个纯色方块（曼巴球在这里也是它自己的像素球）
	var sw := Control.new()
	sw.custom_minimum_size = Vector2(66, 66)
	sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_paint_ball_icon(sw, b)
	row.add_child(sw)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)

	var nm := _label(b.display_name, 34, Color("#f4f8f7"))
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(nm)

	var mass_txt := "无限大" if b.infinite_mass else _fmt(b.mass)
	var sub := "半径 %s　血 %s　速度 %s　质量 %s" % [
		_fmt(b.radius), _fmt(b.max_hp), _fmt(b.travel_speed), mass_txt
	]
	var sl := _label(sub, 22, Color("#8b99a0"))
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(sl)

	# 队伍按钮：点一下换一队（无 → 1 → 2 → 3 → 4 → 无）
	var tb := Button.new()
	tb.custom_minimum_size = Vector2(84, 76)
	tb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tb.add_theme_font_size_override("font_size", 26)
	tb.tooltip_text = "点击切换队伍"
	tb.add_theme_stylebox_override("normal", _row_style(Color(0, 0, 0, 0)))
	tb.add_theme_stylebox_override("hover", _row_style(Color("#1e2831")))
	tb.add_theme_stylebox_override("pressed", _row_style(Color("#243038")))
	_paint_team_btn(tb, int(b.team))
	tb.pressed.connect(_on_cycle_team.bind(b, tb))
	row.add_child(tb)

	var arrow := _label("›", 46, Color("#5c6668"))
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(arrow)

	# 删除按钮：直接摆在行上，不用点进参数页找
	var del := Button.new()
	del.text = SYM_X
	del.custom_minimum_size = Vector2(76, 76)
	del.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	del.add_theme_font_size_override("font_size", 34)
	del.add_theme_color_override("font_color", Color("#8b99a0"))
	del.add_theme_color_override("font_hover_color", Color("#ff5a4d"))
	del.add_theme_color_override("font_pressed_color", Color("#ff8a7e"))
	del.add_theme_stylebox_override("normal", _row_style(Color(0, 0, 0, 0)))
	del.add_theme_stylebox_override("hover", _row_style(Color("#33201d")))
	del.add_theme_stylebox_override("pressed", _row_style(Color("#3d2522")))
	del.tooltip_text = "删除「%s」" % b.display_name
	del.pressed.connect(_on_delete_ball.bind(b))
	row.add_child(del)

	return btn


func _team_btn_text(t: int) -> String:
	return "无" if t == 0 else ("%d队" % t)


func _paint_team_btn(btn: Button, t: int) -> void:
	btn.text = _team_btn_text(t)
	if t == 0:
		btn.add_theme_color_override("font_color", Color("#8b99a0"))
		btn.add_theme_color_override("font_hover_color", Color("#8b99a0"))
	else:
		var c: Color = team_color(t)
		btn.add_theme_color_override("font_color", c)
		btn.add_theme_color_override("font_hover_color", c.lightened(0.25))
		btn.add_theme_color_override("font_pressed_color", c.lightened(0.35))


# 名单行上的队伍按钮：循环切到下一队，改完立刻存档
func _on_cycle_team(b, btn: Button) -> void:
	var t: int = int(b.team) + 1
	if t > TEAM_MAX:
		t = 0
	b.team = t
	_paint_team_btn(btn, t)
	_save_roster()


# ═══════════════════════════════════════════════════════════════
#  球图鉴
#  每种球一张卡：长什么样、干什么用、你手上这套数值是多少
# ═══════════════════════════════════════════════════════════════

# ── 肉鸽模式：从关卡开战（2026-12-05 第二步）
#   ⚠⚠ 这里造的球全是【临时的】：玩家那颗来自 rogue.json 的 player 配置，
#      敌人来自关卡的覆盖值。它们照样走 start_battle()，但绝不写进 roster.json
#      （闸门在 _save_roster 开头，别挪）
var rogue_mode := false
var rogue_player = null        # 玩家亲手操控的那颗；手动转向只对它生效


func start_rogue_battle(li: int) -> void:
	if rogue_page == null:
		return
	var rd = rogue_page.data
	if li < 0 or li >= rd.levels.size():
		return
	var lv: Dictionary = rd.levels[li]
	var ens: Array = lv.get("enemies", [])
	if ens.is_empty():
		return                 # 一个敌人都没有：打不起来，按钮那边也已经是灰的

	# 场地边长用这一关自己的数，不动名单模式那份 arena_side
	arena_side = clampf(float(lv.get("arena", 520.0)), ARENA_MIN, ARENA_MAX)
	ARENA = Rect2(Vector2.ZERO, Vector2(arena_side, arena_side))
	_recalc_layout()

	# 造球：玩家固定 1 队，敌人全 2 队（同队不掉血，混一起就打不起来了）
	var list: Array = []
	var pb = rd.make_player()
	if pb == null:
		return
	pb.team = 1
	list.append(pb)
	for en in ens:
		var e = rd.make_enemy(en)
		if e != null:
			e.team = 2
			list.append(e)

	# ⚠ 顺序：先赋值 balls，再开 rogue_mode，最后 start_battle()
	#   start_battle 里会调 _restore_roster()，它只看已有的 balls，不会重建
	balls = list
	rogue_mode = true
	rogue_player = pb
	next_seed = -1        # 肉鸽每局现摇种子，不吃名单页那个输入框
	next_seed_names.clear()   # 肉鸽的名单是临时造的，绝不能被对局码顶掉
	start_battle()


# ── 肉鸽模式（2026-12-05 第一步：界面 + 独立关卡数据）
#   页面在 rogue.gd，数据走 rogue_data.gd 的 user://rogue.json，
#   ⚠⚠ 跟 roster.json 完全两条路，这里改敌人数值不会影响名单模式
func _open_rogue() -> void:
	state = "setup"
	floats.clear()
	_close_result()
	_remove_exit_btn()
	_restore_roster()

	_new_ui()
	_expand_ui(wide)
	var r = preload("res://rogue.gd").new(self)
	rogue_page = r
	r.build()


# ── 图鉴（2026-11-24 重做：列表 + 详情两级；页面代码在 codex.gd）
func _open_codex() -> void:
	state = "setup"
	floats.clear()
	_close_result()
	_remove_exit_btn()
	_restore_roster()
	_new_ui()
	# 宽屏铺满窗口排两栏；竖屏保持 1080 居中
	# --codex-narrow 强制走竖屏版式（调试/截图用，窗口拉不窄的时候靠它看竖版）
	var narrow := "--codex-narrow" in OS.get_cmdline_user_args()
	_expand_ui(wide and not narrow)
	var c = preload("res://codex.gd").new(self)
	codex_page = c
	# 调试/截图：--codex-ball=序号 或 --codex-ball=球名，直接进那个球的详情页
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--codex-ball="):
			var want := a.split("=", true, 1)[1]
			for i in BALL_TYPES.size():
				var s = BALL_TYPES[i]
				var nm: String = str(s.new().display_name)
				if str(i) == want or nm == want or (want != "" and nm.find(want) >= 0):
					c.cur_script = s
					break
			break
	c.build()


func _on_add_ball(script) -> void:
	var b = script.new()
	# 新球照抄「这个球种最后用过的那套参数」，而不是代码里写死的初始值。
	# 参数改一次就记一次，删掉球也不清，永远用你调过的那一版
	var tpl: Dictionary = templates.get(script.resource_path, {})
	if not tpl.is_empty():
		_apply_saved(b, tpl)
	else:
		# 还没有模板（比如刚加的新球种），就照抄场上已有的同种球
		for other in players():
			var oscr = other.get_script()
			if oscr is Script and oscr.resource_path == script.resource_path:
				var ps := {}
				for def in other.param_defs():
					var k: String = def["key"]
					if k == "team":
						continue          # 队伍不跟抄，新球一律「无」
					var v = other.get(k)
					if k == "hp":
						v = other.max_hp
					if v is Color:
						v = "#" + (v as Color).to_html(false)
					ps[k] = v
				_apply_saved(b, ps)
				break
	b.world = self
	balls.append(b)
	_save_roster()
	_open_setup()


# 选对局时长，0 = 不限时。跟着名单一起存盘
func _on_pick_time(v: float) -> void:
	if v <= 0.0:
		time_limit = 0.0
	else:
		time_limit = v
	_save_roster()
	_open_setup()


# 换场地大小。side 是正方形边长，custom 表示是不是「自定义」那一档；
# 两个都跟着名单一起存盘，下次打开还是这块地
func _set_arena(side: float, custom: bool) -> void:
	arena_side = clampf(snappedf(side, 10.0), ARENA_MIN, ARENA_MAX)
	arena_custom = custom
	ARENA = Rect2(Vector2.ZERO, Vector2(arena_side, arena_side))
	_save_roster()
	_recalc_layout()
	_open_setup()


# 选中态：暗橄榄底 + 1px 荧光边 + 2px 荧光底线 + 荧光字。
#   ⚠ 不再用整块荧光填充（那是旧版最廉价的一处）
func _sel_look(b: Button, sel: bool) -> void:
	if sel:
		b.add_theme_color_override("font_color", UIS.ACC_TEXT)
		b.add_theme_color_override("font_hover_color", Color("#f2ffc4"))
		b.add_theme_color_override("font_pressed_color", UIS.ACC_TEXT)
		b.add_theme_stylebox_override("normal", UIS.chip_selected())
		b.add_theme_stylebox_override("hover", UIS.chip_selected(UIS.BG_CARD_HI))
		b.add_theme_stylebox_override("pressed", UIS.chip_selected(UIS.BG_INSET))
	else:
		b.add_theme_color_override("font_color", UIS.T3)


# 自定义边长的输入条：［−］[输入框]［＋］，一次 20
func _arena_field() -> Control:
	var holder := HBoxContainer.new()
	holder.add_theme_constant_override("separation", 8)

	var edit := LineEdit.new()
	edit.text = "%d" % int(arena_side)
	edit.custom_minimum_size = Vector2(0, 74)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.add_theme_font_size_override("font_size", 30)
	edit.add_theme_color_override("font_color", Color("#f4f8f7"))
	edit.add_theme_color_override("caret_color", Color("#f2ffc4"))
	edit.add_theme_stylebox_override("normal", _field_style(Color("#172028")))
	edit.add_theme_stylebox_override("focus", _field_style(Color("#22222b")))

	var minus := _step_btn("−")
	minus.pressed.connect(func() -> void: _set_arena(arena_side - 20.0, true))
	holder.add_child(minus)

	edit.text_submitted.connect(func(_t: String) -> void:
		_set_arena(float(edit.text) if edit.text.is_valid_float() else arena_side, true))
	holder.add_child(edit)

	var plus := _step_btn("＋")
	plus.pressed.connect(func() -> void: _set_arena(arena_side + 20.0, true))
	holder.add_child(plus)
	return holder


# ═══════════════════════════════════════════════════════════════
#  第二级：单个球的参数页
#  所有控件都由 ball.param_defs() 自动生成，球脚本里加一条就多一行
# ═══════════════════════════════════════════════════════════════

func _open_ball_params(index: int) -> void:
	if index < 0 or index >= balls.size():
		return
	var b = balls[index]

	state = "setup"
	floats.clear()
	_close_result()
	_new_ui()
	_expand_ui(false)

	var margin := _page_margin(56)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 18)
	margin.add_child(root)

	# ── 顶栏
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 20)
	root.add_child(head)

	var back := _ghost_btn("‹ 返回", 30)
	back.custom_minimum_size = Vector2(210, 84)
	back.pressed.connect(_open_setup)
	head.add_child(back)

	saved_hint = _label("已保存 ✓", 22, UIS.ACC)
	saved_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	saved_hint.visible = false
	head.add_child(saved_hint)

	var hsp := Control.new()
	hsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hsp)

	# 球名不再右挂在顶栏上 —— 它现在属于下面那张身份卡，这一页才有「你在改哪一颗球」的锚点
	#   ⚠ title 这颗 Label 交给 _param_row 用（改名/改色时要实时改它），必须活在那张卡里
	var title := _label(b.display_name, 44, UIS.T1)
	root.add_child(_params_identity(b, title))

	# ── 数值方案：同一种球存好几套强度，点一下就整组换过去
	root.add_child(_preset_bar(b, index))

	root.add_child(_line())

	# ── 参数列表
	var scroll := _register_scroll(ScrollContainer.new())
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	# 先数一遍每个 group 有几项，折叠标题上要写「太阳舞　12 项」
	var group_n := {}
	for def in b.param_defs():
		var gk: String = str(def.get("group", ""))
		group_n[gk] = int(group_n.get(gk, 0)) + 1

	var cur_g := ""
	var box: Control = list
	for def in b.param_defs():
		var g: String = str(def.get("group", ""))
		if g != cur_g:
			cur_g = g
			box = list if g == "" else _param_group(list, g, int(group_n.get(g, 0)))
		# 队伍用专门的一排按钮，比数字框直观
		if str(def["key"]) == "team":
			box.add_child(_team_row(b, def))
		else:
			box.add_child(_param_row(b, def, title))

	# ⚠ 这里【绝对不要】再加「恢复默认」之类的按钮。
	#   玩家在参数界面调出来的数值就是他的最终设定，不是「临时试玩」，
	#   一键还原成代码里写死的默认值等于把他调了半天的东西全抹掉。
	#   删球统一走名单行上那个叉号，不在这里给第二个入口。


# ═══════════════════════════════════════════════════════════════
#  数值方案（2026-12-14 用户：「一个球可以有多种数值方案……三种不同强度，
#  我就可以一键切换，同时命名也可以不一样」）
#
#  · 一行方案按钮，点哪个就整组参数换过去（名字/颜色/血量/技能数全算）
#  · 下面一行：方案名输入框 + 存为方案 / 改名 / 删除
#  · 按【球类型】存在 roster.json 的 "presets" 里，跟着模板一起迁移改名
#  ⚠ 队伍不进方案：切强度不该顺手把你配好的队改了
#  ⚠ 切换后必须 _open_ball_params(index) 重画一遍，不然数字框还停在旧值上
# ═══════════════════════════════════════════════════════════════

func _preset_path(b) -> String:
	var scr = b.get_script()
	return scr.resource_path if scr is Script else ""


func _preset_items(path: String) -> Array:
	var rec = presets.get(path, null)
	if typeof(rec) != TYPE_DICTIONARY:
		return []
	var it = (rec as Dictionary).get("items", [])
	return it if typeof(it) == TYPE_ARRAY else []


func _preset_active(path: String) -> String:
	var rec = presets.get(path, null)
	if typeof(rec) != TYPE_DICTIONARY:
		return ""
	return str((rec as Dictionary).get("active", ""))


func _preset_bar(b, index: int) -> Control:
	var path := _preset_path(b)
	var items := _preset_items(path)
	var active := _preset_active(path)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.add_child(_label("数值方案（点一下整组换过去）", UIS.FS_LABEL, UIS.T3))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)

	if items.is_empty():
		var hint := _label("还没有方案 —— 在下面输入名字，点「存为方案」把现在这套存起来",
			20, UIS.T3)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(hint)
	for i in items.size():
		var it: Dictionary = items[i]
		var nm := str(it.get("name", "?"))
		var cb := _ghost_btn(("✓ " if nm == active else "") + nm, 22)
		cb.custom_minimum_size = Vector2(0, 56)
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_sel_look(cb, nm == active)
		cb.pressed.connect(_preset_apply.bind(b, index, path, i))
		row.add_child(cb)

	# 名字行：存 / 改名 / 删
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	box.add_child(row2)

	var ed := LineEdit.new()
	ed.text = active
	ed.placeholder_text = "方案名（切换强度时球名也可以不一样）"
	ed.custom_minimum_size = Vector2(0, 60)
	ed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ed.add_theme_font_override("font", font)
	ed.add_theme_font_size_override("font_size", 22)
	ed.add_theme_stylebox_override("normal", _field_style(UIS.BG_INSET))
	ed.add_theme_stylebox_override("focus", _field_style(UIS.BG_INSET))
	row2.add_child(ed)

	var save_btn := _ghost_btn("存为方案", 22)
	save_btn.custom_minimum_size = Vector2(200, 60)
	save_btn.pressed.connect(func() -> void: _preset_save(b, index, path, ed.text))
	row2.add_child(save_btn)

	# 没选中任何方案时，改名/删除直接不摆出来 —— 这个主题下禁用态就是一行灰字，
	# 摆个认不出来的按钮不如不摆（前面「对局记录」栽过一次）
	if active != "":
		var ren_btn := _ghost_btn("改名", 22)
		ren_btn.custom_minimum_size = Vector2(150, 60)
		ren_btn.pressed.connect(func() -> void: _preset_rename(index, path, active, ed.text))
		row2.add_child(ren_btn)

		var del_btn := _ghost_btn("删除", 22)
		del_btn.custom_minimum_size = Vector2(150, 60)
		del_btn.pressed.connect(func() -> void: _preset_delete(index, path, active))
		row2.add_child(del_btn)
	return box


# 点方案：整组参数换过去（走 _apply_saved，联动项会一起算）
func _preset_apply(b, index: int, path: String, i: int) -> void:
	var items := _preset_items(path)
	if i < 0 or i >= items.size():
		return
	var it: Dictionary = items[i]
	var rec: Dictionary = presets.get(path, {})
	_apply_saved(b, it.get("params", {}))
	rec["active"] = str(it.get("name", ""))
	presets[path] = rec
	_save_roster()
	_open_ball_params(index)


# 把此刻这套存成一个方案（同名就是覆盖）
func _preset_save(b, index: int, path: String, nm: String) -> void:
	if path == "":
		return
	var name2 := nm.strip_edges()
	if name2 == "":
		name2 = "%s 方案" % b.display_name
	var items := _preset_items(path).duplicate()
	var ps := _params_of(b, false)          # ⚠ 队伍不进方案
	var hit := -1
	for i in items.size():
		if str((items[i] as Dictionary).get("name", "")) == name2:
			hit = i
			break
	if hit >= 0:
		items[hit] = {"name": name2, "params": ps}
	else:
		items.append({"name": name2, "params": ps})
	while items.size() > PRESET_MAX:
		items.pop_front()
	presets[path] = {"active": name2, "items": items}
	_save_roster()
	_open_ball_params(index)


func _preset_rename(index: int, path: String, old: String, nm: String) -> void:
	var name2 := nm.strip_edges()
	if name2 == "" or name2 == old:
		return
	var items := _preset_items(path).duplicate()
	for it in items:
		if str((it as Dictionary).get("name", "")) == old:
			(it as Dictionary)["name"] = name2
			break
	var rec: Dictionary = presets.get(path, {})
	rec["items"] = items
	if str(rec.get("active", "")) == old:
		rec["active"] = name2
	presets[path] = rec
	_save_roster()
	_open_ball_params(index)


func _preset_delete(index: int, path: String, name2: String) -> void:
	var items := _preset_items(path).duplicate()
	for i in range(items.size() - 1, -1, -1):
		if str((items[i] as Dictionary).get("name", "")) == name2:
			items.remove_at(i)
	var rec: Dictionary = presets.get(path, {})
	rec["items"] = items
	rec["active"] = ""
	presets[path] = rec
	_save_roster()
	_open_ball_params(index)


# ═══════════════════════════════════════════════════════════════
#  可折叠的参数组
#
#  球脚本在 param_defs() 里给每一条加 "group": "太阳舞" 就能归到一个组里。
#  ⚠ 为什么要有：光之女皇球一个技能就十几个旋钮，再往后每加一个技能就多十几行，
#    参数页会变成一条看不到头的长条 —— 折叠起来一眼能看到「这个球有几个技能」。
#  ⚠ 没写 group 的（名字/颜色/队伍/血量这些基础项）照旧直接铺在页面上，不折叠。
#  ⚠ 展开状态按组名记在 _group_open 里，退出去再进来还是你上次那个样子，
#    不是每次都重新折回去。
# ═══════════════════════════════════════════════════════════════

# ═══════════════════════════════════════════════════════════════
#  参数页的身份卡
#  这一页原来是一堆裸行，球名只是顶栏右侧一个彩色字 —— 没有任何「你在改哪颗球」的落点。
#  现在换成一张卡：球本体 + 名字 + 三个读数（分类 / 队伍 / 本局几份）。
#  ⚠ title 这颗 Label 是外面传进来的，_param_row 改名改色时要直接改它，
#    所以它必须活在这张卡里，不能在这儿另建一个同名 Label。
# ═══════════════════════════════════════════════════════════════

func _params_identity(b, title: Label) -> Control:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel",
			UIS.plate(UIS.BG_RAISE, UIS.R_L, UIS.L_EDGE, 10.0, Vector2(0, 4)))
	UIS.decorate(card, Color(1, 1, 1, 0.16), 12.0)

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 20)
	card.add_child(pad)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	pad.add_child(row)

	# 球本体：跟球库格子、名单行用同一套画法，三处长得一样
	var icon := Control.new()
	icon.custom_minimum_size = Vector2(132, 132)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_paint_ball_icon(icon, b)
	row.add_child(icon)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(col)

	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(title)

	# 三个读数：分类 / 队伍 / 本局上了几份
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 10)
	col.add_child(chips)

	var sc: Script = b.get_script()
	var gname: String = _ball_group_of(sc) if sc != null else BALL_GROUP_ELITE
	chips.add_child(_id_chip(gname, UIS.T2))

	var t: int = int(b.team)
	chips.add_child(_id_chip(_team_btn_text(t), UIS.team_color(t) if t > 0 else UIS.T3))

	var cnt: int = int(_lib_meta(sc)["n"]) if sc != null else 0
	chips.add_child(_id_chip("本局 %d 份" % cnt, UIS.T2))

	var hint := _label("改完立刻存盘，回名单页就生效", UIS.FS_UNIT, UIS.T4)
	col.add_child(hint)

	return card


# 小徽章：暗底 + 同色描边 + 同色字（UIS.badge_style 已经算好那三层）
func _id_chip(txt: String, c: Color) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UIS.badge_style(c))
	var m2 := MarginContainer.new()
	m2.add_theme_constant_override("margin_left", 12)
	m2.add_theme_constant_override("margin_right", 12)
	m2.add_theme_constant_override("margin_top", 4)
	m2.add_theme_constant_override("margin_bottom", 4)
	p.add_child(m2)
	m2.add_child(_label(txt, UIS.FS_UNIT, c))
	return p


func _param_group(parent: Control, group_name: String, count: int) -> VBoxContainer:
	var holder := VBoxContainer.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.add_theme_constant_override("separation", 8)
	parent.add_child(holder)

	var open: bool = bool(_group_open.get(group_name, false))

	var head := Button.new()
	head.toggle_mode = true
	head.button_pressed = open
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.custom_minimum_size = Vector2(0, 78)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_theme_font_size_override("font_size", 30)
	head.add_theme_color_override("font_color", Color("#d8f04a"))
	head.add_theme_color_override("font_hover_color", Color("#d8f04a"))
	head.add_theme_color_override("font_pressed_color", Color("#d8f04a"))
	head.add_theme_stylebox_override("normal", _field_style(UIS.BG_CARD, UIS.L_EDGE))
	head.add_theme_stylebox_override("hover", _field_style(UIS.BG_CARD_HI, UIS.ACC_SOFT))
	head.add_theme_stylebox_override("pressed", _field_style(UIS.BG_RAISE, UIS.L_EDGE))
	head.add_theme_stylebox_override("focus", _field_style(UIS.BG_CARD, UIS.ACC))
	holder.add_child(head)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	holder.add_child(body)

	var paint := func(is_open: bool) -> void:
		head.text = (SYM_ARROW_OPEN if is_open else SYM_ARROW_CLOSED) + "　" + group_name + "　%d 项" % count
		body.visible = is_open
		_group_open[group_name] = is_open

	head.pressed.connect(func() -> void: paint.call(head.button_pressed))
	paint.call(open)
	return body


func _param_row(b, def: Dictionary, title: Label) -> Control:
	var key: String = def["key"]
	var kind: String = def.get("type", "num")

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	row.custom_minimum_size = Vector2(0, 82)

	var lab := _label(def.get("label", key), 26, UIS.T2)
	lab.custom_minimum_size = Vector2(322, 0)
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(lab)

	match kind:
		"text":
			var e := LineEdit.new()
			e.text = str(b.get(key))
			e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			e.custom_minimum_size = Vector2(0, 74)
			e.add_theme_font_size_override("font_size", 30)
			e.add_theme_color_override("font_color", Color("#f4f8f7"))
			e.add_theme_color_override("caret_color", Color("#f2ffc4"))
			e.add_theme_stylebox_override("normal", _field_style(Color("#172028")))
			e.add_theme_stylebox_override("focus", _field_style(Color("#22222b")))
			e.text_changed.connect(func(txt: String) -> void:
				_write(b, key, txt)
				if key == "display_name":
					title.text = txt
			)
			row.add_child(e)

		"bool":
			var tb := Button.new()
			tb.toggle_mode = true
			tb.button_pressed = bool(b.get(key))
			tb.custom_minimum_size = Vector2(220, 74)
			tb.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			tb.add_theme_font_size_override("font_size", 28)
			tb.add_theme_stylebox_override("normal", _field_style(Color("#172028")))
			tb.add_theme_stylebox_override("hover", _field_style(Color("#1e2831")))
			tb.add_theme_stylebox_override("focus", _field_style(Color("#172028")))
			var paint := func(on: bool) -> void:
				var c := Color("#d8f04a") if on else Color("#8b99a0")
				tb.text = "开　启" if on else "关　闭"
				tb.add_theme_stylebox_override("pressed",
					_field_style(Color("#2b3316")) if on else _field_style(Color("#1e2831")))
				for k in ["font_color", "font_pressed_color", "font_hover_color",
						"font_hover_pressed_color", "font_focus_color"]:
					tb.add_theme_color_override(k, c)
			paint.call(bool(b.get(key)))
			tb.toggled.connect(func(v: bool) -> void:
				_write(b, key, v)
				paint.call(v)
			)
			row.add_child(tb)

		"color":
			# ⚠ 原来是一条撑满半行的 ColorPickerButton，渲染出来是一整块纯白长条
			#   —— 参数页最廉价的一处。现在收成 132 宽色块 + 右边写 HEX
			var c0: Color = b.get(key)
			var cp := ColorPickerButton.new()
			cp.color = c0
			cp.edit_alpha = false
			cp.custom_minimum_size = Vector2(132, 74)
			cp.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			var hex := _label("#" + c0.to_html(false).to_upper(), 24, UIS.T3)
			hex.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			cp.color_changed.connect(func(c: Color) -> void:
				_write(b, key, c)
				title.add_theme_color_override("font_color", c)
				hex.text = "#" + c.to_html(false).to_upper()
			)
			row.add_child(cp)
			row.add_child(hex)

		"pick":
			# 左右翻页式选择器（参数页没有弹出菜单，列表再长也是 ◀ 当前项 ▶）
			# ⚠⚠ 状态放字典里：GDScript 的 lambda 捕获局部 int 是【按值】，
			#    两个箭头各改各的副本，翻页会失灵。字典是引用类型，改得动。
			# ⚠ 初次进页面只显示、不 _write —— 否则每开一次参数页就存一次盘
			var opts: Array = def.get("options", [])
			if opts.is_empty():
				opts = [{"label": "（没有可用选项）", "value": ""}]
			var cur: String = str(b.get(key))
			var st := {"i": 0}
			for i in opts.size():
				if str(opts[i].get("value", "")) == cur:
					st["i"] = i
					break

			var holder := HBoxContainer.new()
			holder.add_theme_constant_override("separation", 8)
			holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL

			var val := _label("", 26, UIS.T1)
			val.custom_minimum_size = Vector2(0, 74)
			val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			val.clip_text = true

			var show = func(apply: bool) -> void:
				var o: Dictionary = opts[int(st["i"])]
				val.text = "%d/%d　%s" % [int(st["i"]) + 1, opts.size(), str(o.get("label", ""))]
				if apply:
					_write(b, key, o.get("value", ""))

			show.call(false)
			var back := _step_btn("◀")
			back.pressed.connect(func() -> void:
				st["i"] = (int(st["i"]) - 1 + opts.size()) % opts.size()
				show.call(true)
			)
			var fwd := _step_btn("▶")
			fwd.pressed.connect(func() -> void:
				st["i"] = (int(st["i"]) + 1) % opts.size()
				show.call(true)
			)
			holder.add_child(back)
			holder.add_child(val)
			holder.add_child(fwd)
			row.add_child(holder)

		_:
			row.add_child(_num_field(b, def, key))

	return row


# 队伍：一排按钮直接点。0 = 无（各自为战），1..4 是四个队
func _team_row(b, def: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	row.custom_minimum_size = Vector2(0, 82)

	var lab := _label(def.get("label", "队伍"), 26, UIS.T2)
	lab.custom_minimum_size = Vector2(322, 0)
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(lab)

	var holder := HBoxContainer.new()
	holder.add_theme_constant_override("separation", 10)
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(holder)

	var btns: Array = []
	var paint := func() -> void:
		var cur: int = int(b.team)
		for i in btns.size():
			var bt: Button = btns[i]
			var on: bool = (i == cur)
			var c: Color = team_color(i) if i != 0 else Color("#c2cdd0")
			bt.add_theme_color_override("font_color", c if on else Color("#7c7c86"))
			bt.add_theme_color_override("font_hover_color", c)
			bt.add_theme_color_override("font_pressed_color", c)
			bt.add_theme_stylebox_override("normal",
				_field_style(team_color(i).darkened(0.60) if (on and i != 0) else Color("#1a1a20")))
			bt.add_theme_stylebox_override("hover", _field_style(Color("#23232c")))
			bt.add_theme_stylebox_override("pressed", _field_style(Color("#2a2a34")))

	for v in range(0, TEAM_MAX + 1):
		var bt := Button.new()
		bt.text = "无" if v == 0 else ("%d 队" % v)
		bt.custom_minimum_size = Vector2(0, 74)
		bt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bt.add_theme_font_size_override("font_size", 26)
		bt.pressed.connect(_on_pick_team.bind(b, v, paint))
		holder.add_child(bt)
		btns.append(bt)

	paint.call()
	return row


func _on_pick_team(b, v: int, paint: Callable) -> void:
	_write(b, "team", float(v))
	paint.call()


# 数字：［−］[输入框]［＋］，步长、上下限都来自 param_defs
func _num_field(b, def: Dictionary, key: String) -> Control:
	var mn := float(def.get("min", 0.0))
	var mx := float(def.get("max", 99999.0))
	var st := float(def.get("step", 1.0))
	if st <= 0.0:
		st = 1.0

	var holder := HBoxContainer.new()
	holder.add_theme_constant_override("separation", 8)
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var edit := LineEdit.new()
	edit.text = _fmt(float(b.get(key)))
	edit.custom_minimum_size = Vector2(0, 74)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.add_theme_font_size_override("font_size", 30)
	edit.add_theme_color_override("font_color", Color("#f4f8f7"))
	edit.add_theme_color_override("caret_color", Color("#f2ffc4"))
	edit.add_theme_stylebox_override("normal", _field_style(Color("#172028")))
	edit.add_theme_stylebox_override("focus", _field_style(Color("#22222b")))

	var commit := func() -> void:
		var v: float = float(edit.text) if edit.text.is_valid_float() else float(b.get(key))
		# ⚠ 手打进输入框的数【不吸附步长】（用户 2026-11-25：「我要填 1，
		#   你最低只能弄到 2」—— 步长 2 的项，输入 1 被 snappedf 吃成了 0 或 2）。
		#   步长只给下面的 ± 按钮用；手打多少就是多少，这里只做两件事：
		#   裁到 [min,max]、把浮点尾巴收到三位小数（不然 4.5 会显示成 4.4999995）
		v = clampf(snappedf(v, 0.001), mn, mx)
		_write(b, key, v)
		edit.text = _fmt(v)

	var step_by := func(dir: float) -> void:
		var v: float = clampf(snappedf(float(b.get(key)) + st * dir, st), mn, mx)
		_write(b, key, v)
		edit.text = _fmt(v)

	var minus := _step_btn("−")
	minus.pressed.connect(func() -> void: step_by.call(-1.0))
	holder.add_child(minus)

	edit.text_submitted.connect(func(_t: String) -> void: commit.call())
	edit.focus_exited.connect(func() -> void: commit.call())
	holder.add_child(edit)

	var plus := _step_btn("＋")
	plus.pressed.connect(func() -> void: step_by.call(1.0))
	holder.add_child(plus)

	return holder


func _step_btn(txt: String) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = Vector2(74, 74)
	b.add_theme_font_size_override("font_size", 32)
	b.add_theme_color_override("font_color", Color("#c6c6d0"))
	b.add_theme_stylebox_override("normal", _field_style(Color("#1a1a20")))
	b.add_theme_stylebox_override("hover", _field_style(Color("#282833")))
	b.add_theme_stylebox_override("pressed", _field_style(Color("#33131a")))
	b.add_theme_stylebox_override("focus", _field_style(Color("#1a1a20")))
	return b


# 去掉小数点后多余的 0：470 → "470"，2.80 → "2.8"，0.0670 → "0.067"
func _fmt(v: float) -> String:
	var s := "%.4f" % v
	while s.ends_with("0"):
		s = s.substr(0, s.length() - 1)
	if s.ends_with("."):
		s = s.substr(0, s.length() - 1)
	return s if s != "" else "0"


# 血量 / 伤害专用的显示格式：**只露 1 位小数**（跟改精度之前一模一样）。
# 后台已经精确到 0.01，但屏幕上不跟着变长——球面上本来就窄，
# 多一位小数会顶出球外，"96.93" 也不比 "96.9" 更有信息量。
# ⚠ 下面那些参数页 / 图鉴的数值（半径、速度、质量、0.067 这类）继续走 _fmt，
#   它们要看得出细微差别，不能跟着压成 1 位
func _fmt_hp(v: float) -> String:
	if v <= 0.0:
		return "0"
	var r: float = roundf(v * 10.0) / 10.0
	# 0.01~0.04 这种真伤会被四舍五入抹成 "0"，看着像没打中，兜到 0.1 显示。
	# 只有显示这么兜，扣血扣的还是真实值
	if r <= 0.0:
		r = 0.1
	var s := "%.1f" % r
	if s.ends_with(".0"):
		s = s.substr(0, s.length() - 2)
	return s


# ── 血量 / 伤害的量化精度 ────────────────────────────────────
# ⚠⚠ 这里是【后台】精度，不是显示精度（显示见 _fmt_hp），两件事别混。
# 以前是 0.1：减免率再低，0.1 的小伤害打完折四舍五入还是 0.1，
#   等于小伤害天然免伤无效（用户原话：「不然 0.1 的伤害就没办法免伤了」）。
# 现在 0.01：0.1 挨 20% 减伤 = 0.08，真的少扣那 0.02；
#   连击衰减也才咬得动——接触伤害本来就会被削到 0.1 档位以下。
# 仍然要量化（不能直接用 float 累加）：100 减 30 次 0.1 会攒出 96.99999
#   这种浮点尾巴，判胜和血条会跟着抖。
func _q(v: float) -> float:
	return roundf(v * 100.0) / 100.0


# 写回参数。血量特殊：配置值同时是满血值，开战时再拷到当前血量
func _write(b, key: String, v) -> void:
	b.set(key, v)
	if key == "hp":
		b.max_hp = v
	# 写完问一声球自己：有联动的参数（钢卷半径 → 基准半径）靠这个同步。
	# ⚠ 必须在 _save_roster 之前调，不然存盘存的还是没同步的旧值
	b.on_param_changed(key, b.get(key))
	_save_roster()


func _on_delete_ball(b) -> void:
	balls.erase(b)
	_save_roster()
	_open_setup()


# ⚠ 曾经这里有个 _on_reset_ball()：new 一个全新脚本实例把当前的替换掉，
#   等于把所有参数还原成代码里写死的默认值。已经砍掉，别再写回来。
#   玩家调过的数值就是他的设定，代码里的默认值只在「第一次出现这个球」时用一次。


# ═══════════════════════════════════════════════════════════════
#  界面小工具
# ═══════════════════════════════════════════════════════════════

func _new_ui() -> void:
	if ui:
		ui.queue_free()
		ui = null
	_scroll_boxes.clear()      # 旧页面的滚动区已经跟着 ui 一起没了，别留着悬空引用
	_drag_pass.clear()
	saved_hint = null
	# 名单/参数页和战斗画面是同一个 CanvasItem 画的，
	# 不主动重绘的话会残留上一帧的对战画面（打完回名单会看到场地还在）
	queue_redraw()

	# 版面：名单页铺满整个窗口（宽屏下才排得开左右两栏），
	# 参数页/图鉴页仍按 1080 宽居中，内容不会被拉成横贯全屏的长行
	ui = Control.new()
	ui.position = origin
	ui.size = Vector2(VIEW_SIZE.x, view_size.y)
	add_child(ui)
	ui.theme = ui_theme
	_apply_ui_rect()

	# 名单/参数页的背景由 _draw() 统一画（底色 + 网格 + 压暗层），
	# 铺的是整个视口而不是这 1080 宽的竖条，全屏下不会露出竖直接缝


# 名单页：UI 铺满窗口。其他页：回到 1080 宽居中
func _expand_ui(full: bool) -> void:
	page_wide = full
	_apply_ui_rect()


func _apply_ui_rect() -> void:
	if ui == null or not is_instance_valid(ui):
		return
	if page_wide:
		ui.position = Vector2.ZERO
		ui.size = view_size
	else:
		ui.position = origin
		ui.size = Vector2(VIEW_SIZE.x, view_size.y)


func _page_margin(m: int) -> MarginContainer:
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, m)
	ui.add_child(margin)
	# 用锚点铺满 ui，窗口尺寸变化时跟着走
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return margin


func _line() -> Control:
	# 1px hairline。规范里的「刻痕」双线由 UIS.groove() 手绘，这里只留给容器用
	var l := ColorRect.new()
	l.color = UIS.L_HAIR
	l.custom_minimum_size = Vector2(0, 1)
	return l


# 板体：底色 + 1px 描边 + 向下投影。全站卡片/行/按钮都过这里
func _row_style(c: Color, radius: int = UIS.R_M, shadow: float = 16.0) -> StyleBoxFlat:
	return UIS.plate(c, radius, UIS.L_EDGE, shadow, Vector2(0, 6))


# 行内卡片（名单行 / 图鉴行）：描边用 L_HAIR 而不是 L_EDGE
#   ⚠ 一行数据不是「一个控件」。全用 3.51:1 的控件边界，列表会变成一排抽屉
func _list_row_style(c: Color, radius: int = UIS.R_M, shadow: float = 16.0) -> StyleBoxFlat:
	return UIS.row_plate(c, radius, shadow)


# 凹槽：输入框、下拉、槽底。比背景更暗，制造「凹进去」
func _field_style(c: Color, border: Color = Color("#ffffff", 0.05)) -> StyleBoxFlat:
	var sb: StyleBoxFlat = UIS.plate(c, UIS.R_M, border, 0.0, Vector2.ZERO)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	return sb


# 主按钮：暗橄榄板 + 荧光描边 + 3px 底线。荧光面积从「整块」压到「两条线」
func _solid_btn(text: String, size: int) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", UIS.ACC_TEXT)
	b.add_theme_color_override("font_hover_color", Color("#f2ffc4"))
	b.add_theme_color_override("font_pressed_color", Color("#d6e88a"))
	b.add_theme_stylebox_override("normal", UIS.btn_primary())
	b.add_theme_stylebox_override("hover", UIS.btn_primary_hover())
	b.add_theme_stylebox_override("pressed", UIS.btn_primary_down())
	var f: StyleBoxFlat = UIS.btn_primary_hover()
	f.border_color = UIS.ACC
	b.add_theme_stylebox_override("focus", f)
	b.pressed.connect(func() -> void: sfx_auto("ui_click", -10.0, 0.04, 30))
	return b


# 次按钮：卡片底 + 顶光 + 外描边
func _ghost_btn(text: String, size: int) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", UIS.T2)
	b.add_theme_color_override("font_hover_color", UIS.T1)
	b.add_theme_color_override("font_pressed_color", UIS.T2)
	b.add_theme_color_override("font_disabled_color", UIS.T4)

	b.add_theme_stylebox_override("normal", UIS.btn_ghost())
	b.add_theme_stylebox_override("hover", UIS.btn_ghost_hover())
	b.add_theme_stylebox_override("pressed", UIS.plate(UIS.BG_RAISE, UIS.R_M, UIS.L_EDGE, 4.0, Vector2(0, 1)))
	var f: StyleBoxFlat = UIS.btn_ghost_hover()
	f.border_color = Color("#d8f04a", 0.55)
	b.add_theme_stylebox_override("focus", f)
	b.pressed.connect(func() -> void: sfx_auto("ui_click", -10.0, 0.04, 30))
	return b


# ═══════════════════════════════════════════════════════════════
#  开战
# ═══════════════════════════════════════════════════════════════

func start_battle() -> void:
	# ⚠ 对局码里带了名单就先换阵容 —— 必须排在下面那句 size 检查【之前】，
	#   否则「当前名单只有 1 颗球」时连开都开不了，码再对也没用
	_apply_seed_lineup()
	if balls.size() < 2:
		return

	# ── 对局种子：名单页给了就用，没给就现摇一个。
	#   ⚠ 必须放在一切随机之前：摆位的两个 randf_range 都要吃这个种子。
	#   rng 和全局 randf()（球里几十处）是两条独立的随机轨道，两条都要喂种子。
	#   ⚠ 输入框的解析在 _open_setup 的 text_changed 里实时做，这里只读 next_seed
	if next_seed > 0:
		battle_seed = next_seed
	else:
		battle_seed = int(rng.randi())   # 熵来自 _ready 里的 randomize()
	next_seed = -1
	rng.seed = battle_seed
	seed(battle_seed)
	# 帧号归零：_seed_tick() 靠它把每一帧的随机起点钉死（见那个函数的注释）
	_tick_no = 0

	# 血量回到配置值、状态清空，再让每个球按新参数复位自己
	_restore_roster()

	floats.clear()
	dmg_float_acc.clear()
	winner_name = ""
	winner_side = null
	over_time = 0.0
	game_time = 0.0
	death_count = 0
	no_hit = 0.0
	trace_t = 0.0
	hud_scroll = 0.0      # 开新一局回到数据栏顶上
	# 上一局的阵亡曲 / 庆祝曲不许漏到这一局
	_end_music_done = false
	stop_music()

	for b in balls:
		b.on_spawn()

	# 记下开战时一共有几方。同队算一方，没队伍的球各算一方。
	# 只有一方时（比如所有球都在同一队）不按「只剩一方」判负，否则一开战就结束了
	# ⚠ 只算参赛者：毛猴不占名额、不算一方
	var pl0 := players()
	var sides0 := {}
	for b in pl0:
		if b.team != 0:
			sides0[b.team] = true
		else:
			sides0[b] = true
	start_sides = sides0.size()

	var n := pl0.size()
	var center := ARENA.get_center()
	var ring: float = minf(ARENA.size.x, ARENA.size.y) * 0.3

	# 回放录制归零：每个参赛者分配一个录制编号
	_rec_reset()
	# 残影血条也归零：上一局的残影不能带进新一局
	_ghost.clear()
	_hud_hmax.clear()   # 新一局重新量卡高

	# 场地小、球又大的时候，光按场地比例算圈会一出生就叠在一起：
	# 先按最大半径兜个底，再保证别把球摆到墙外面去
	var max_r := 0.0
	for b in pl0:
		max_r = maxf(max_r, b.radius)
	ring = maxf(ring, max_r * 1.5)
	ring = minf(ring, maxf(40.0, minf(ARENA.size.x, ARENA.size.y) * 0.5 - max_r - 20.0))

	for i in n:
		var b = pl0[i]
		b.world = self
		_rec_alloc_id(b)

		var ang := TAU * float(i) / float(n) + rng.randf_range(-0.15, 0.15)
		b.pos = _clamp_body(center + Vector2(cos(ang), sin(ang)) * ring, _body_bounds(b))

		# 初速度：朝场地内侧随机偏转，再避开垂直/平行于墙的方向
		var sp: float = b.travel_speed
		var to_center: Vector2 = center - b.pos
		var base: float = to_center.normalized().angle()
		var va: float = base + rng.randf_range(-1.0, 1.0)
		va = _avoid_axes(va, 20.0)
		b.vel = Vector2(cos(va), sin(va)) * sp

	# 出生方向已经确定；道具留在球库、胜负和回放参赛者列表之外。
	for b in pl0:
		if b.has_method("make_contact_prop"):
			contact_props.append(b.make_contact_prop(ARENA))

	if ui:
		ui.visible = false
	_close_result()
	# 回放模式：一个按钮都不建（网页嵌入里没有可点的东西）
	if not embed_mode:
		_make_exit_btn()
	state = "battle"
	sfx_auto("match_start", -4.0, 0.0, 0)

	# 回放第 0 帧：摆位刚定、还没动过的样子
	_rec_sample()

	if trace:
		for b in balls:
			print("[ball] %s r=%s hp=%s mass=%s inf=%s speed=%.0f 初角=%.1f°" %
				[b.display_name, _fmt(b.radius), _fmt(b.hp), _fmt(b.mass), str(b.infinite_mass),
				 b.vel.length(), rad_to_deg(b.vel.angle())])

	queue_redraw()


# ═══════════════════════════════════════════════════════════════
#  每帧
# ═══════════════════════════════════════════════════════════════

# ═══════════════════════════════════════════════════════════════
#  触摸拖动滚动（手机端）
# ═══════════════════════════════════════════════════════════════
# 用户 2026-11-16：「手指滑动屏幕没有滑动反馈」。
#
# ⚠ 引擎的 ScrollContainer 不认触摸拖动。实测（_工具/_探_触摸滚动.gd）：
#   真窗口里模拟 200px 触摸拖动，scroll_vertical 还是 0。
#   emulate_mouse_from_touch 只负责「触摸→鼠标」，鼠标拖动它本来就不滚。
#   所以只能自己接 InputEventScreenTouch / ScreenDrag。
#
# ⚠ 参数页的滑条是 Range：手指从滑条上按下时不能抢，
#   否则手机上滑条就再也拖不动了（这是本方案唯一的「让行」判断）。
#
# ⚠ 这里的坐标不是窗口像素。stretch 之后 GUI 认的是「画布坐标」，
#   而 _input 拿到的是窗口像素 —— 必须过一遍 get_final_transform() 的逆
#   （手机 390 宽和桌面 1080 宽才换算得出同一个位置）。
var _scroll_boxes: Array[ScrollContainer] = []   # 当前页所有能拖的滚动区（换页自动作废）
var _drag_pass: Array[Control] = []              # 自己要用拖动的控件（球库图标：拖球上场）
var _touch_on := false
var _touch_last := Vector2.ZERO
var _touch_box: ScrollContainer = null
var _touch_hud := false          # 这次手势拖的是战斗中自绘的右侧数据栏
var _touch_blocked := false      # 这次手势属于滑条/输入框，我们全程让行


func _register_scroll(s: ScrollContainer) -> ScrollContainer:
	_scroll_boxes.append(s)
	return s


func _input(event: InputEvent) -> void:
	if embed_mode:
		return
	# ⚠ 这里的 event.position **已经是逻辑坐标**（stretch 之后）。
	#   实测：手机 390 宽点 x=195 → 收到 540，正好 195/390*1080。
	#   引擎在 push_input 里就做过 _make_input_local 了，这里再转一次会飞到屏幕外。
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touch_begin(st.position)
		else:
			_touch_end()
	elif event is InputEventScreenDrag:
		_touch_move((event as InputEventScreenDrag).position)


func _touch_begin(p: Vector2) -> void:
	_touch_on = true
	_touch_last = p
	_touch_box = null
	_touch_hud = false
	_touch_blocked = false
	# 手指按在滑条/输入框上：这次手势全让给它
	var hit := _hit_control(ui, p)
	if hit != null and _drag_owner(hit):
		_touch_blocked = true
		return
	# 按在哪个滚动区里就滚哪个
	for s in _scroll_boxes:
		if is_instance_valid(s) and s.is_visible_in_tree() and s.get_global_rect().has_point(p):
			_touch_box = s
			return
	# 对战中的数据栏是自绘的（不是 ScrollContainer），单独接
	if state == "battle" and wide and hud_max_scroll > 0.5 and panel_rect.has_point(p):
		_touch_hud = true


func _touch_move(p: Vector2) -> void:
	if not _touch_on:
		return
	var d: float = p.y - _touch_last.y
	_touch_last = p
	if _touch_blocked or absf(d) < 0.01:
		return
	if _touch_box != null:
		if is_instance_valid(_touch_box) and _touch_box.is_visible_in_tree():
			var sb: VScrollBar = _touch_box.get_v_scroll_bar()
			var lo: float = 0.0
			var hi: float = maxf(0.0, sb.max_value - sb.page)
			_touch_box.scroll_vertical = int(round(clampf(_touch_box.scroll_vertical - d, lo, hi)))
	elif _touch_hud:
		hud_scroll = clampf(hud_scroll - d, 0.0, hud_max_scroll)
		queue_redraw()


func _touch_end() -> void:
	_touch_on = false
	_touch_box = null
	_touch_hud = false
	_touch_blocked = false
	# 手机上没有「鼠标移开」这一步，按钮一吃焦点就永远亮着一圈高亮框（实测刺眼）。
	# 每次手指抬起顺手放掉焦点；键盘导航本来也不用
	var vp := get_viewport()
	if vp != null and vp.gui_get_focus_owner() != null:
		vp.gui_release_focus()


# 手指底下最上面那个能收输入的 Control（后加的兄弟在上层，所以倒着找）
func _hit_control(n: Node, p: Vector2) -> Control:
	if n is Control:
		var c := n as Control
		if not c.is_visible_in_tree() or c.mouse_filter == Control.MOUSE_FILTER_IGNORE:
			return null
		if not c.get_global_rect().has_point(p):
			return null
		var kids: Array[Node] = c.get_children()
		for i in range(kids.size() - 1, -1, -1):
			var r := _hit_control(kids[i], p)
			if r != null:
				return r
		return c
	for i in range(n.get_child_count() - 1, -1, -1):
		var r2 := _hit_control(n.get_child(i), p)
		if r2 != null:
			return r2
	return null


# 命中控件往上找：这个手势是不是该让给它（滑条/输入框/要拖球的图标）
func _drag_owner(c: Control) -> bool:
	var n: Node = c
	while n != null and n != ui:
		if n is Range or n is LineEdit or n is TextEdit:
			return true
		if _drag_pass.has(n):
			return true
		n = n.get_parent()
	return false


# 全屏时按 Esc 先退出全屏；窗口模式下按 Esc 回名单（对战途中不用等打完）
# F11 任何时候都能直接切全屏
func _unhandled_input(event: InputEvent) -> void:
	# 回放模式（网页嵌入）：任何点击/触摸/快捷键都不响应
	if embed_mode:
		return
	# 滚轮翻右侧数据栏。球一多卡片就排不下，翻着看比把字缩小强
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP
				or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			if wide and hud_max_scroll > 0.5 and state != "setup":
				var d: float = HUD_SCROLL_STEP * maxf(1.0, absf(mb.factor))
				hud_scroll += -d if mb.button_index == MOUSE_BUTTON_WHEEL_UP else d
				hud_scroll = clampf(hud_scroll, 0.0, hud_max_scroll)
				queue_redraw()
				get_viewport().set_input_as_handled()
				return

	if event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).keycode == KEY_F11:
		_toggle_fullscreen()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel"):
		if _is_fullscreen():
			_exit_fullscreen()
			get_viewport().set_input_as_handled()
			return
		if state == "battle":
			_open_setup()
			get_viewport().set_input_as_handled()


# ═══════════════════════════════════════════════════════════════
#  同种子复现：每个物理帧开头都把随机轨道钉回确定状态
# ═══════════════════════════════════════════════════════════════
# 用户 2026-11-15：「一场对局用同一个种子并不能复刻相同的场景」。
#
# 病根：全局 randf()/randi() 只有一条轨道，游戏逻辑和「画图」共用它。
#   画图（东皇的锁定电弧抖动、塔露拉刀根的火星、各种噪点）每帧都会调，
#   而绘制次数取决于帧率、窗口大小、有没有被遮挡、是不是在图鉴里画缩略图……
#   画图多吃了几个随机数，后面游戏逻辑拿到的就是另一串数：
#   同种子、同名单、同参数，跑两遍却是两场完全不同的仗。
#   ⚠ 实测：一口气跑（不渲染）两遍逐字节一致；一开窗口（真渲染）就分岔。
#
# 解法：每帧开头用「本局种子 ^ 帧号」重新播种。
#   绘制发生在两帧之间，它吃多少都无所谓 —— 下一帧一进来就重新钉死，
#   帧号又是确定的，所以「第 N 个物理帧的起点」永远一样。
#   ⚠ 必须放在 _physics_process 最开头，比这一帧任何一次随机都早。
#   ⚠ 球里的绘制抖动另有 fx_randf()（见 ball_base），那条路根本不碰全局随机。
var _tick_no := 0


func _seed_tick() -> void:
	_tick_no += 1
	var s: int = battle_seed ^ (_tick_no * 0x9E3779B1)   # 黄金比例常数，散得开
	seed(s)          # 全局轨道：球里上百处 randf()/randi()
	rng.seed = s     # main 自己那条轨道：摆位、撞墙抖动、飘字偏移


# ═══════════════════════════════════════════════════════════════
#  雪球：把被卷在体内的球贴到雪球身上（2026-12-17）
#  每帧在所有碰撞/道具约束之后跑一遍：
#    · 位置 = 雪球圆心 + capture_off（偏移由雪球 update 算好，始终在雪球体内）
#    · 速度归零：不自己走、不撞墙、不触发任何接触（碰撞对在 _collide 开头已跳过）
#    · 雪球要是没了（死了/被清出场），当场放人，别把人永远钉在半空
# ═══════════════════════════════════════════════════════════════
func _sync_swallowed() -> void:
	for b in balls:
		if b.captured_by == null:
			continue
		if not b.alive:
			b.captured_by = null
			b.capture_off = Vector2.ZERO
			continue
		var cap = b.captured_by
		if not is_instance_valid(cap) or not cap.alive or cap.is_gone():
			b.captured_by = null
			b.capture_off = Vector2.ZERO
			if not b.is_gone() and b.vel.length_squared() <= 0.0001:
				b.vel = Vector2.RIGHT * maxf(b.speed_now(), 1.0)
			continue
		b.pos = cap.pos + b.capture_off
		b.vel = Vector2.ZERO


func _physics_process(delta: float) -> void:
	# ⚠ 摆在最前面、且在 state 判断之外：震动要在「结算/暂停」时也能自己走完并复位
	_tick_shake(delta)
	if state != "battle":
		if state == "over":
			over_time += delta
			# 回放模式不弹结算面板：只在画面上显示「XX 胜」，没有任何按钮
			if over_time > 1.2 and result_ui == null and not embed_mode:
				_show_result()
			queue_redraw()
		return

	# 随机轨道复位：必须是开打之后、本帧任何一次随机之前的第一件事。
	# ⚠ 不能摆在 state 判断外面 —— 名单页那些「摇种子 / 随机选名单」也会吃 rng，
	#   每帧被重新播种的话它们就变成了「按帧号确定」的东西，不再是真随机。
	_seed_tick()

	game_time += delta
	no_hit += delta
	_update_ghost(delta)

	if no_hit > NO_HIT_LIMIT:
		no_hit = 0.0
		for b in balls:
			if b.alive and not b.infinite_mass and not b.stays_still():
				b.vel = b.vel.rotated(rng.randf_range(-0.5, 0.5))

	# ── 加伤标记每帧清零，谁给的就由谁在 update 里重新写。
	#   必须单独一圈跑完再进更新圈：混在一个循环里的话，
	#   排在前面的球写上的加成会被后面球的清零顺手抹掉
	for b in balls:
		b.dmg_bonus = 0.0
		# 加伤的来源也一起清：不清的话，球走出阵之后 buff_src 还指着班尼，
		# 后面打的伤害会继续算成班尼的贡献
		b.buff_src = null

	var prop_previous := {}
	if not contact_props.is_empty():
		for b in balls:
			if b.alive:
				prop_previous[b] = b.pos

	for b in balls:
		if not b.alive:
			continue
		b.contacts_now = {}
		b.update(delta)
		# 被雪球卷在体内的球：位置由 _sync_swallowed() 统一贴着雪球摆，
		# 不自己撞墙、不锁自己的速度、也不参与任何碰撞（见 _collide 开头）
		if b.captured_by != null:
			continue
		_bounce_walls(b)
		_hold_speed(b)
		# 肉鸽模式：玩家那颗球的【方向】由人接管。速度仍归 _hold_speed 管，
		# 所以放在它后面 —— 撞墙被弹开之后，这一帧立刻被掰回鼠标方向
		if rogue_mode and b == rogue_player:
			_steer_player(b)

	mimic.tick(self, delta)
	_solve_ball_contacts()
	# ⚠⚠ 笼壁必须是【最后一道约束】：curling_stone.step() 会把小壶从球堆里推开，
	#   如果笼子排在它前面跑，这一帧结束时壶就已经在笼外了 ——
	#   用户 2026-12-14 报的「小冰壶被挤出来」就是这个顺序问题。
	#   所以 contact_props 分两轮：普通实体先跑，笼壁（cage_late）最后跑。
	var late_props: Array = []
	for i in range(contact_props.size() - 1, -1, -1):
		var prop = contact_props[i]
		var owner = prop.get_owner_ball()
		if owner == null or owner.is_gone():
			contact_props.remove_at(i)
		elif prop.has_method("cage_late"):
			late_props.append(prop)
		else:
			prop.step(self, delta, prop_previous)
	for prop in late_props:
		prop.step(self, delta, prop_previous)

	# 被雪球卷住的球：位置/速度以雪球为准（放在最终约束之后，位置才是本帧最终值）
	_sync_swallowed()

	# 本帧接触状态存档，供下一帧判断「是不是新碰上」
	for b in balls:
		b.contacts_prev = b.contacts_now

	# ⚠ 回放采样点：碰撞与墙体约束求解之后、_update_hp_gap() 之前 ——
	#   这一刻所有球的位置、血量都是本帧最终值，抓了才准
	if rec_on and game_time - rec_last_t >= 0.0667 - 0.0005:
		_rec_sample()

	_update_hp_gap()

	var keep: Array = []
	for f in floats:
		f.life -= delta
		f.pos += Vector2(float(f.get("vx", 0.0)), -float(f.get("rise", 90.0))) * delta
		if f.life > 0:
			keep.append(f)
	floats = keep

	if trace:
		trace_t += delta
		if trace_t >= 1.0:
			trace_t = 0.0
			var s := ""
			for b in balls:
				s += "%s:%s v=%.0f | " % [b.display_name, _fmt(b.hp), b.vel.length()]
			if balls.size() >= 2:
				s += " dist=%.0f" % balls[0].pos.distance_to(balls[1].pos)
			for b in balls:
				if "sword_speed" in b:
					s += " sword=%.2f圈/s" % b.sword_speed
			for b in balls:
				if b.has_method("phase_text"):
					s += " %s:%s" % [b.display_name, b.phase_text()]
			print("[%5.1f] %s" % [game_time, s])

	var alive: Array = []
	for b in players():
		# ⚠ 亡语中的球（pending_death）还不算阵亡：本体已经死了，
		#   但要等分身全灭才算真死。所以它还占着「自己那一方」
		if b.alive or b.pending_death:
			alive.append(b)

	# 还站着的「一方」：有队伍的按队伍算一伙，没队伍的（0）各算一方
	var sides := {}
	for b in alive:
		if b.team != 0:
			sides[b.team] = true
		else:
			sides[b] = true

	# 只剩一方就结束。但开局本来就只有一方（比如所有球都在同一队）时不走这条，
	# 否则一开战就判负——那种局根本打不出伤害，靠时长上限收场
	if alive.is_empty():
		state = "over"
		over_time = 0.0
		winner_name = ""
		winner_side = null
		_hide_exit_btn()
	elif sides.size() <= 1 and start_sides >= 2:
		state = "over"
		over_time = 0.0
		winner_side = sides.keys()[0] if sides.size() == 1 else null
		winner_name = _side_name(winner_side)
		_hide_exit_btn()
	elif time_limit > 0.0 and game_time >= time_limit:
		# 超时：按剩余血量比例判定（time_limit = 0 表示不限时，永远不走这条）
		state = "over"
		over_time = 0.0
		var best_key = null
		var best_ratio := -1.0
		for k in sides.keys():
			var ratio: float = _side_ratio(k)
			if ratio > best_ratio:
				best_ratio = ratio
				best_key = k
		winner_side = best_key
		winner_name = _side_name(best_key) if best_key != null else ""
		_hide_exit_btn()

	if state == "over":
		# ⚠ 战斗收尾时，把还在「亡语中」的球强制结算掉（大圣本体 0 血、
		#   在等毛猴全灭那种）。不然结算页会多出一个既没死透、
		#   又没有死亡顺位的球。
		_force_finish_pending()
		mimic.finish(self)
		# 毛猴只在战斗里存在：对局一结束就把它们清出去
		_purge_minions()
		contact_props.clear()
		# 胜方的专属庆祝曲（目前只有曼巴球登记）。只触发一次：
		# state == "over" 之后每帧都会进这个块，不设闸会把曲子每帧重头开一遍
		if not _end_music_done:
			_end_music_done = true
			# ⚠⚠ 对局一结束【立刻】收战斗音，别等 1.2 秒后结算页弹出来才收 ——
			#   中间这段球已经不再 update，循环警报 / 音符球曲目就白响 1.2 秒，
			#   听起来就是「打完了还在唱」。keep_music=true 保住阵亡曲。
			stop_all_audio(true)
			_play_win_music()
		# 回放落盘 + 每场记录（只走一次；state == "over" 之后每帧都会到这）
		if rec_on:
			rec_on = false
			_rec_save()
			_record_match()

	if state == "over" and trace:
		print("[over] 对局结束 胜方=%s 用时=%.1fs" %
			[winner_name if winner_name != "" else "（同归于尽）", game_time])

	queue_redraw()


# 战斗收尾：把还在「亡语中」的球强制结算掉。
# 大圣本体 0 血、在等毛猴全灭 —— 到点还没死光的话，也得有个死亡顺位，
# 不然结算页会多出一个既没死透、又没有顺位的球。
func _force_finish_pending() -> void:
	for b in players():
		if b.pending_death:
			_finish_death(b, null)


# 一方有两种：一个队伍编号（1..4），或者一个没队伍的球（它自己就是一方）
func _is_team_side(side) -> bool:
	var t := typeof(side)
	return t == TYPE_INT or t == TYPE_FLOAT


func _side_name(side) -> String:
	if side == null:
		return ""
	if _is_team_side(side):
		return team_name(side)
	return str(side.display_name)


# 这一方还剩几成血。队伍按全队总血量算，散人按自己算
func _side_ratio(side) -> float:
	var hp := 0.0
	var mx := 0.0
	for b in players():
		if not b.alive and not b.pending_death:
			continue
		var same: bool = (b.team == int(side)) if _is_team_side(side) else (b == side)
		if not same:
			continue
		# ⚠ 亡语中的球（本体死了、在等分身全灭）还占着这一方，
		#   按满血算，不然它那一方会因为本体 0 血被判成输光
		hp += b.max_hp if b.pending_death else b.hp
		mx += b.max_hp
	return clampf(hp / maxf(mx, 0.001), 0.0, 1.0)


# 胜方的专属庆祝曲。⚠ 只认【赢了的那一方】里的球：
# 超时判定时别的方还站着，不能因为「场上有个曼巴」就把庆祝曲放给对手
func _play_win_music() -> void:
	if winner_side == null:
		return
	var team_side: bool = _is_team_side(winner_side)
	for b in players():
		if not (b.alive or b.pending_death):
			continue
		var same: bool = (b.team == int(winner_side)) if team_side else (b == winner_side)
		if not same:
			continue
		if b.has_method("win_music"):
			var k: String = b.win_music()
			if k != "":
				play_music(k)
				return


# ═══════════════════════════════════════════════════════════════
#  物理
# ═══════════════════════════════════════════════════════════════

# 把角度推离「垂直/平行于墙」的死方向
# 0° / 90° / 180° / 270° 附近 min_deg 度以内都算死方向，一律推出去
func _avoid_axes(a: float, min_deg: float) -> float:
	var q := PI * 0.5
	var m := fposmod(a, q)          # 落在 0 ~ 90° 之间的位置
	var base := a - m               # 该象限的起点
	var lim := deg_to_rad(min_deg)
	m = clampf(m, lim, q - lim)
	return base + m


# ═══════════════════════════════════════════════════════════════
#  对局码（2026-12-14）：种子 + 参战名单 打包成一段文本
#
#  格式：<种子>@<球名>[,<球名>...]        例：812345@音速球,石头球
#        球名后可带队伍号                   例：812345@音速球:1,石头球:2
#        只写纯数字 = 老行为（用此刻的上场名单）
#
#  ⚠ 为什么要有：以前种子只是个数字，能不能复现全看「此刻上场的正好是同几颗球」。
#    用户 2026-12-14 报：记了 1 号 2 号的种子，可现在上场的是 3 号 4 号 ——
#    种子直接失效，还得手动把名单换回去才能重放。名单必须跟种子绑在一起走。
#  ⚠ 生成的码会进结果页、记录页、URL（?seed=）三条路，三处都走同一个解析函数
# ═══════════════════════════════════════════════════════════════

func _parse_seed_code(txt: String) -> void:
	var s := txt.strip_edges()
	next_seed = -1
	next_seed_names.clear()
	if s == "":
		return

	# ① 纯数字对局码（2026-12-15 起，主格式）：77 + 球数(2) + 每颗球[类型索引(2)+队伍(1)] + 基础种子
	if _decode_numeric_code(s):
		return

	# ② 老格式「种子@名,名(:队)」：旧记录/旧链接继续吃
	var seed_part := s
	var rest := ""
	var at := s.find("@")
	if at >= 0:
		seed_part = s.substr(0, at).strip_edges()
		rest = s.substr(at + 1)
	if seed_part.is_valid_int() and int(seed_part) > 0:
		next_seed = int(seed_part)

	if rest.strip_edges() == "":
		return
	for raw in rest.split(",", false):
		var one := raw.strip_edges()
		if one == "":
			continue
		var team := 0
		var cp := one.rfind(":")
		if cp > 0:
			var t := one.substr(cp + 1).strip_edges()
			if t.is_valid_int():
				team = int(t)
				one = one.substr(0, cp).strip_edges()
		if one != "":
			next_seed_names.append({"name": one, "team": team})


# 球库里的全部球名（BALL_TYPES + 隐藏，顺序就是「类型索引」）
func _ball_pool_names() -> Array:
	var out: Array = []
	for pool in [BALL_TYPES, HIDDEN_BALL_TYPES]:
		for t in pool:
			var b = t.new()
			out.append(str(b.display_name))
			b = null
	return out


# 一颗球在球库里的类型索引（认不出返回 -1）
func _ball_type_index(b) -> int:
	var scr = b.get_script()
	var path := ""
	if scr is Script:
		path = scr.resource_path
	var idx := 0
	for pool in [BALL_TYPES, HIDDEN_BALL_TYPES]:
		for t in pool:
			var sc: Script = t
			if path != "" and sc.resource_path == path:
				return idx
			idx += 1
	if path == "":
		var nm := str(b.display_name)
		var names := _ball_pool_names()
		for i in names.size():
			if names[i] == nm:
				return i
	return -1


# 纯数字对局码 → next_seed + next_seed_names（不合法返回 false，调用方按普通数字种子处理）
#   ⚠ 格式不合法时别清 next_seed，兜底逻辑由 _parse_seed_code 后面的老流程接手
func _decode_numeric_code(s: String) -> bool:
	if not s.begins_with("77") or s.length() < 10:
		return false
	for i in s.length():
		var ch := s[i]
		if ch < "0" or ch > "9":
			return false
	var cnt: int = int(s.substr(2, 2))
	if cnt < 1 or cnt > 40:
		return false
	var need: int = 4 + cnt * 3
	if s.length() <= need:
		return false
	var names := _ball_pool_names()
	var out: Array = []
	for i in cnt:
		var off: int = 4 + i * 3
		var ti: int = int(s.substr(off, 2))
		if ti < 0 or ti >= names.size():
			return false
		var tm: int = int(s.substr(off + 2, 1))
		out.append({"name": names[ti], "team": tm})
	var tail: String = s.substr(need)
	if not tail.is_valid_int() or int(tail) <= 0:
		return false
	next_seed = int(tail)
	next_seed_names = out
	return true


# 本局的对局码。种子还没定（battle_seed == 0）时返回空串
#   ⚠ 2026-12-15 起是【纯数字】：77 + 球数(2) + 每颗球[类型索引(2)+队伍(1)] + 种子
#      例：2 颗球（音速球 idx5、石头球 idx6）种子 812345 → 7702050060812345
#      有认不出的球（外来的/临时造的）时退回纯种子数字
func _seed_code() -> String:
	if battle_seed <= 0:
		return ""
	var pl: Array = players()
	if pl.is_empty() or pl.size() > 99:
		return "%d" % battle_seed
	var idxs: Array = []
	for b in pl:
		var i: int = _ball_type_index(b)
		if i < 0:
			return "%d" % battle_seed
		idxs.append(i)
	var code: String = "77%02d" % pl.size()
	for i in pl.size():
		code += "%02d%d" % [int(idxs[i]), clampi(int(pl[i].team), 0, 9)]
	code += "%d" % battle_seed
	return code


# 按对局码里的名单重造上场阵容（数值走 templates —— 玩家调好的那一套）
#   ⚠ 一个名字都对不上就【原样不动】，宁可开当前这局，也别把人名单清空
func _apply_seed_lineup() -> void:
	if next_seed_names.is_empty():
		return
	var list: Array = []
	for spec in next_seed_names:
		var b = _make_ball_by_name(str(spec.get("name", "")))
		if b == null:
			continue
		b.world = self
		var path := ""
		var scr = b.get_script()
		if scr is Script:
			path = scr.resource_path
		if path != "" and templates.has(path):
			_apply_saved(b, templates[path])
		# 队伍最后落：_apply_saved 会把模板里的 team 一起带过来
		b.team = int(spec.get("team", 0))
		list.append(b)
	next_seed_names.clear()
	if list.size() < 2:
		push_warning("[对局码] 名单里的球一个都没认出来，这一局按当前名单开")
		return
	_lineup_stash = balls.duplicate()
	balls = list


# 存档该写哪份名单：种子局写【开打前】那份，临时名单一个字节都不落盘
func _save_lineup() -> Array:
	return balls if _lineup_stash.is_empty() else _lineup_stash


# ═══════════════════════════════════════════════════════════════
#  回放录制（15fps 快照 + 弹射/技能事件 → user://replays/）
# ═══════════════════════════════════════════════════════════════

func _rec_reset() -> void:
	rec_on = true
	rec_units.clear()
	rec_frames.clear()
	rec_events.clear()
	rec_ids.clear()
	rec_next_id = 0
	rec_last_t = 0.0


func _rec_alloc_id(b) -> int:
	var id: int = rec_next_id
	rec_next_id += 1
	rec_ids[b] = id
	var col: String = "#" + (b.color as Color).to_html(false)
	rec_units.append({"id": id, "name": b.display_name, "color": col})
	return id


# 抓一帧快照：只录 alive 的球；死了的球这帧之后不再出现（网页端据此判定消失）
func _rec_sample() -> void:
	if not rec_on:
		return
	rec_last_t = game_time
	var us: Array = []
	for b in balls:
		if not b.alive:
			continue
		var id: int = int(rec_ids.get(b, -1))
		if id < 0:
			continue
		us.append([
			id,
			snappedf(b.pos.x, 0.1),
			snappedf(b.pos.y, 0.1),
			snappedf(b.radius_for_save(), 0.1),
			snappedf(b.hp, 0.1),
			int(b.shield_charges),
		])
	rec_frames.append([snappedf(game_time, 0.001), us])


# 事件埋点：撞墙反弹 / 球间新碰撞。角度统一用「度」存
func _rec_event(kind: String, b, ang_deg: float, tag: String, other = null) -> void:
	if not rec_on:
		return
	var id: int = int(rec_ids.get(b, -1))
	if id < 0:
		return
	var arr: Array = [snappedf(game_time, 0.001), kind, id, snappedf(ang_deg, 0.1)]
	if tag != "":
		arr.append(tag)
	if other != null:
		arr.append(int(rec_ids.get(other, -1)))
	rec_events.append(arr)


# 各球技能「朝哪个方向发出去」走这里（ball_base.log_skill_dir 转发）
func rec_skill_dir(b, dir: float, tag: String) -> void:
	_rec_event("skill", b, rad_to_deg(dir), tag)


func _rec_save() -> void:
	if rec_frames.is_empty():
		return
	var seq: int = match_history.size()
	var match_id := "0:0:%d" % seq
	var out := {
		"v": 1,
		"match": match_id,
		"arena": [ARENA.size.x, ARENA.size.y],
		"fps": 15,
		"dur": snappedf(game_time, 0.001),
		"seed": battle_seed,
		"units": rec_units,
		"events": rec_events,
		"frames": rec_frames,
	}
	var dir_path := "user://replays"
	DirAccess.make_dir_recursive_absolute(dir_path)
	_rec_last_file = "replay_%s.json" % match_id.replace(":", "-")
	var f := FileAccess.open("%s/%s" % [dir_path, _rec_last_file], FileAccess.WRITE)
	if f == null:
		push_warning("回放写入失败：" + dir_path)
		return
	f.store_string(JSON.stringify(out))
	f.close()
	if trace:
		print("[replay] 已保存 %s（%d 帧 %d 事件 seed=%d）" %
			[match_id, rec_frames.size(), rec_events.size(), battle_seed])


# 每场一条记录，跟回放文件一起落进 roster.json（出问题能按种子重跑核对）
#   2026-12-14 扩充：带上参战名单 / 每颗球的 Rating / 胜败 / 可直接复现的对局码
#   ⚠ 老存档里的记录只有 {seed,dur,winner,time}，记录页要能容下那种缺项
func _record_match() -> void:
	var pl: Array = []
	for b in players():
		var side = b.team if int(b.team) != 0 else b
		pl.append({
			"name": b.display_name,
			"team": int(b.team),
			"rating": snappedf(_ball_rating(b), 0.001),
			"win": (winner_name != "" and _side_name(side) == winner_name),
			"alive": b.alive,
		})
	match_history.append({
		"seed": battle_seed,
		"code": _seed_code(),
		"dur": snappedf(game_time, 0.1),
		"winner": winner_name,
		"time": Time.get_datetime_string_from_system(false, true),
		"players": pl,
		"replay": _rec_last_file,
	})
	while match_history.size() > 50:
		match_history.pop_front()
	_save_roster()


# ═══════════════════════════════════════════════════════════════
#  对局记录页（2026-12-14）
#    最近 50 场，一行一场：时间 / 胜方 / 种子 / 参战球 + 各自 Rating。
#    点一行 = 按那场的名单和种子直接开一局（对局码自己带名单，不用先改上场名单）
#    ⚠ 记录里没有名单（2026-12-14 之前存的老记录）就退回「当前名单 + 那颗种子」
# ═══════════════════════════════════════════════════════════════

# ═══════════════════════════════════════════════════════════════
#  做局搜索（2026-12-15 用户：「设定哪几颗球 + 指定胜利者 + 指定剩余血量 →
#    给我找一个能打出这个结果的种子」）
#
#  实现要点：
#   · 用本场景自己反复 start_battle() + 手动推帧（_physics_process(1/60)），
#     每帧在 _process 里最多忙 12ms，界面不卡
#   · 搜索期间 embed_mode=true（关音效/退出钮/结算面板）、rec_on=false（不落盘）
#   · _lineup_stash 存住玩家原来的名单 → 搜索用的临时阵容绝不写进存档
#   · 种子从随机起点开始，每试一颗 +1；试到结果上限或者用户点停止为止
# ═══════════════════════════════════════════════════════════════

func _process(_delta: float) -> void:
	if not hunt_running:
		return
	var t0: int = Time.get_ticks_msec()
	while hunt_running and Time.get_ticks_msec() - t0 < 12:
		if not _hunt_work():
			break


# 推进当前这颗种子的对局：时间切片滚动推进，跑到结算或超时就换下一颗
func _hunt_work() -> bool:
	var cap: int = maxi(1, int(HUNT_HARD_CAP_SEC * 60.0))
	var t0: int = Time.get_ticks_msec()
	var dt: float = 1.0 / 60.0
	# ⚠ 按时间切片（每次最多 6ms）并且每帧都看 hunt_running：
	#   重阵容一帧物理很贵，按固定 180 帧跑会把界面卡住 -> 点暂停没反应
	while hunt_running and state == "battle" and hunt_frames < cap \
			and Time.get_ticks_msec() - t0 < 6:
		_hunt_step_children(dt)   # ⚠ 必须排在主循环【之前】，跟引擎「父先子后」同序
		_physics_process(dt)
		_hunt_track_lead()
		hunt_frames += 1
	if not hunt_running:
		return false
	if state == "battle" and hunt_frames < cap:
		return true
	if state == "over":
		_hunt_check()
	hunt_tries += 1
	hunt_seed += 1
	if hunt_running:
		_hunt_begin_seed()
	_hunt_refresh_status()
	return true


# ⚠⚠ 2026-12-15 钢卷必胜搜不到局的根因：
#   女皇的太阳舞（sun_dance.gd）/ 永恒彩虹（everlasting_rainbow.gd）的计时走的是
#   引擎的 `_physics_process`（真实帧），而做局搜索是 main 自己手动 `_physics_process(1/60)`
#   瞬间快进 —— 特效的帧率没跟着快进 → `is_casting()` 一直 true →
#   damage_cap() 把女皇的挨打额度扣光后永久免伤 → 女皇永远不死 → 每颗种子空转到 120 秒上限。
#   修法：搜索时把 main 底下带 `_physics_process` 的子节点（特效）接管过来：
#   关掉引擎自己的物理帧，改成每推一帧模拟就亲手喂它一帧 dt → 跟正常对局同一口径。
func _hunt_step_children(dt: float) -> void:
	for c in get_children():
		if not (c is Node) or not c.has_method("_physics_process"):
			continue
		if c.has_meta("hunt_drive"):
			c.call("_physics_process", dt)
		elif c.is_physics_processing():
			c.set_physics_process(false)
			c.set_meta("hunt_drive", true)
			c.call("_physics_process", dt)


# 记本局过程中的双方血量最大领先（只给「双方最大血量差」条件用；没勾选不干活）
#   lead0 / lead1 都从 0 起算、只涨不落 → 记录的是整局「曾经领先过多少」的峰值
func _hunt_track_lead() -> void:
	if not hunt_diff_on or hunt_units.size() != 2:
		return
	var a = null
	var b = null
	for p in players():
		if p == hunt_units[0]:
			a = p
		elif p == hunt_units[1]:
			b = p
	if a == null or b == null:
		return
	var d: float = float(a.hp) - float(b.hp)
	if d > hunt_lead0:
		hunt_lead0 = d
	if -d > hunt_lead1:
		hunt_lead1 = -d


# 停止搜索：把接管的特效还给引擎（还在演出的恢复物理帧，演完的不用管）
func _hunt_release_children() -> void:
	for c in get_children():
		if not (c is Node) or not c.has_meta("hunt_drive"):
			continue
		c.remove_meta("hunt_drive")
		var casting: bool = c.has_method("is_casting") and bool(c.call("is_casting"))
		c.set_physics_process(casting)


func _hunt_begin_seed() -> void:
	balls = hunt_units
	next_seed = hunt_seed
	hunt_frames = 0
	hunt_lead0 = 0.0
	hunt_lead1 = 0.0
	start_battle()
	_hunt_track_lead()           # 开局第一帧也记（这时差 = 双方 max_hp 之差）
	rec_on = false               # 不写回放、不进对局记录
	if ui != null and is_instance_valid(ui):
		ui.visible = true        # 搜索页盖在模拟对局上面


# 名字对比：候选片上的名字来自「新造的球」（剑客），模板套完可能被 RENAMED 成
# 新显示名（剑客球）—— 跟 _make_ball_by_name 一个口径，去掉末尾的「球」再比
func _hunt_name_eq(a: String, b: String) -> bool:
	return a == b or a.trim_suffix("球") == b.trim_suffix("球")


# 判定这一局是否命中目标：赢家名字对得上 + 人还活着 + 剩余血在容差里
func _hunt_check() -> void:
	if state != "over" or winner_name == "":
		return
	if not _hunt_name_eq(winner_name, hunt_winner):
		return
	var wb = null
	for b in players():
		if _hunt_name_eq(str(b.display_name), hunt_winner) and b.alive:
			wb = b
			break
	if wb == null:
		return
	var hp: float = float(wb.hp)
	if absf(hp - hunt_target_hp) > hunt_tol + 0.001:
		return
	# 勾了「双方最大血量差」才多这一条搜索条件（没勾永远放行）
	if not _hunt_diff_ok(wb):
		return
	var item := {"seed": battle_seed, "code": _seed_code(), "hp": hp, "time": game_time}
	if hunt_diff_on:
		item["diff"] = _hunt_diff_value(wb)
	hunt_results.append(item)
	_hunt_fill_results()
	# 找到够数就自动收手：state 必须离开 battle（否则物理恢复后底下会继续打完这局并落记录）
	if hunt_results.size() >= HUNT_MAX_RESULTS:
		_hunt_abort()
		state = "setup"
		hunt_paused = false
		hunt_btn_lock = Time.get_ticks_msec() + 400
		_update_hunt_btn()
		_hunt_set_status("已找到 %d 局，自动停止（点结果直接开打；种子可复制）" % hunt_results.size())


func _hunt_make_ball(nm: String):
	var b = _make_ball_by_name(nm)
	if b == null:
		return null
	b.world = self
	var scr = b.get_script()
	if scr is Script:
		var path: String = scr.resource_path
		if path != "" and templates.has(path):
			_apply_saved(b, templates[path])
	b.team = 0
	return b


func _hunt_read_fields() -> void:
	if hunt_target_edit != null and is_instance_valid(hunt_target_edit):
		var t := hunt_target_edit.text.strip_edges()
		if t.is_valid_float():
			hunt_target_hp = float(t)
	if hunt_tol_edit != null and is_instance_valid(hunt_tol_edit):
		var t2 := hunt_tol_edit.text.strip_edges()
		if t2.is_valid_float():
			hunt_tol = maxf(0.0, float(t2))
	# 「双方最大血量差」：正/负都吃，填的不是数字就记坏（开搜时报出来）
	hunt_diff_bad = false
	if hunt_diff_edit != null and is_instance_valid(hunt_diff_edit):
		var t3 := hunt_diff_edit.text.strip_edges()
		if t3.is_valid_float():
			hunt_diff = float(t3)
		else:
			hunt_diff_bad = true


# 双方最大血量差（过程量）：整局过程中双方血量差的最大值，按填的符号取方向
#   正数 = 胜者曾领先到这么多血；负数 = 败者曾领先到这么多血
#   返回带符号的峰值：正 = 胜者领先过最多这么多，负 = 败者领先过最多这么多；认不出谁是谁返回 NAN
func _hunt_diff_value(wb) -> float:
	if hunt_units.size() != 2:
		return NAN
	var wpeak := -1.0
	var lpeak := -1.0
	if wb == hunt_units[0]:
		wpeak = hunt_lead0
		lpeak = hunt_lead1
	elif wb == hunt_units[1]:
		wpeak = hunt_lead1
		lpeak = hunt_lead0
	else:
		return NAN
	if hunt_diff >= 0.0:
		return wpeak
	return -lpeak


# 条件判定：只要【达到/超过】填的领先量就算；没勾选 → 永远放行
func _hunt_diff_ok(wb) -> bool:
	if not hunt_diff_on:
		return true
	var pk: float = _hunt_diff_value(wb)
	if is_nan(pk):
		return false
	return absf(pk) >= absf(hunt_diff) - 0.001


func _hunt_start_search() -> void:
	_hunt_read_fields()
	if hunt_balls.size() < 2:
		_hunt_set_status("至少选 2 颗球")
		return
	if hunt_winner == "" or not hunt_balls.has(hunt_winner):
		_hunt_set_status("从上面点一颗球当胜利者")
		return
	hunt_units = []
	for nm in hunt_balls:
		var b = _hunt_make_ball(str(nm))
		if b != null:
			hunt_units.append(b)
	if hunt_units.size() < 2:
		_hunt_set_status("这些球认不出来，换一组")
		return
	# ── 离谱要求提前拦下：目标血必须在这颗球的 0~最大血量 之间，误差不许大过最大血量
	var wmax := -1.0
	var wball = null
	for b in hunt_units:
		if _hunt_name_eq(str(b.display_name), hunt_winner):
			wmax = float(b.max_hp)
			wball = b
	if wmax <= 0.0:
		_hunt_set_status("胜利者不在参赛球里，重新点一下")
		return
	# ── 双方最大血量差（勾选才有，过程量）：只对 2 颗球（一胜一败）有意义，
	#    先看数值能不能做到（领先量不可能超过那颗球自己的最大血量），做不到直接说清
	if hunt_diff_on:
		if hunt_diff_bad:
			_hunt_set_status("「双方最大血量差」填个数字（正数 = 胜者曾领先，负数 = 败者曾领先）")
			return
		if hunt_units.size() != 2:
			_hunt_set_status("「双方最大血量差」只管 2 颗球（一方胜者、一方败者），现在选了 %d 颗" % hunt_units.size())
			return
		var lb = null
		for b in hunt_units:
			if b != wball:
				lb = b
		if lb == null:
			_hunt_set_status("胜利者不在参赛球里，重新点一下")
			return
		var lmax: float = float(lb.max_hp)
		var lim: float = wmax if hunt_diff >= 0.0 else lmax
		if absf(hunt_diff) > lim + 0.001:
			var who: String = hunt_winner if hunt_diff >= 0.0 else str(lb.display_name)
			_hunt_set_status("「双方最大血量差」要得太大了：%s 最多只能领先 %.1f 血" % [who, lim])
			return
	if hunt_target_hp < 0.0 or hunt_target_hp > wmax:
		_hunt_set_status("目标血太离谱：%s 最大血量 %.1f，得填 0~%.1f" % [hunt_winner, wmax, wmax])
		return
	if hunt_tol > wmax:
		_hunt_set_status("误差太大（最多 %.1f），不然每一局都算中" % wmax)
		return
	hunt_results.clear()
	_hunt_fill_results()
	if _lineup_stash.is_empty():
		_lineup_stash = balls.duplicate()
	hunt_prev_embed = embed_mode
	hunt_prev_time_limit = time_limit
	embed_mode = true
	time_limit = 0.0
	set_physics_process(false)
	hunt_tries = 0
	hunt_seed = int(randi() % 900000) + 1
	hunt_running = true
	hunt_paused = false
	_hunt_begin_seed()
	_update_hunt_btn()
	_hunt_set_status("正在搜索……（画面下的对局是模拟，不会进记录）")


func _hunt_abort() -> void:
	hunt_running = false
	_hunt_release_children()
	embed_mode = hunt_prev_embed
	time_limit = hunt_prev_time_limit
	set_physics_process(true)
	stop_all_audio()
	_update_hunt_btn()


# 「暂停」：原地停手 —— 不重建页面、不动结果行，按钮原地变「继续搜索」
func _hunt_pause() -> void:
	if not hunt_running:
		return
	_hunt_abort()
	state = "setup"
	hunt_paused = true
	hunt_btn_lock = Time.get_ticks_msec() + 350     # 防手滑连点：刚暂停那一下点不回来
	_update_hunt_btn()
	_hunt_set_status("已暂停：试了 %d 个种子，找到 %d 局（点结果直接开打，再点按钮接着搜）" % [
		hunt_tries, hunt_results.size()])


# 继续：接着搜索，结果一条都不清
func _hunt_resume() -> void:
	if hunt_running:
		return
	embed_mode = true
	time_limit = 0.0
	rec_on = false
	set_physics_process(false)
	hunt_frames = 0
	hunt_running = true
	hunt_paused = false
	_hunt_begin_seed()
	_update_hunt_btn()
	_hunt_set_status("继续搜索……（画面下的对局是模拟，不会进记录）")


func _hunt_toggle() -> void:
	if Time.get_ticks_msec() < hunt_btn_lock:
		return
	if hunt_running:
		_hunt_pause()
	elif hunt_paused:
		_hunt_resume()
	else:
		_hunt_start_search()


func _hunt_leave() -> void:
	if hunt_running:
		_hunt_abort()
	hunt_paused = false
	_open_setup()


# 点结果行 → 用这条码直接开打（跟 _play_record 同一条路）
func _hunt_play(code: String) -> void:
	if code == "":
		return
	if hunt_running:
		_hunt_abort()
	hunt_paused = false
	_parse_seed_code(code)
	_open_setup()
	if seed_input != null and is_instance_valid(seed_input):
		seed_input.text = code
	if state == "setup":
		start_battle()


func _hunt_toggle_ball(nm: String) -> void:
	if hunt_running:
		return
	if hunt_balls.has(nm):
		hunt_balls.erase(nm)
		if hunt_winner == nm:
			hunt_winner = ""
	else:
		hunt_balls.append(nm)
	_hunt_fill_balls()
	_hunt_fill_winners()


func _hunt_pick_winner(nm: String) -> void:
	if hunt_running:
		return
	hunt_winner = nm
	_hunt_fill_winners()


func _hunt_chip(text: String, on: bool, cb: Callable) -> Button:
	var b := _ghost_btn(("● " if on else "○ ") + text, 20)
	b.custom_minimum_size = Vector2(0, 56)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if on:
		b.add_theme_color_override("font_color", UIS.T1)
		b.add_theme_color_override("font_pressed_color", UIS.T1)
		var sb: StyleBoxFlat = _field_style(UIS.BG_INSET, Color("#ffffff", 0.38))
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
	b.pressed.connect(cb)
	return b


func _hunt_fill_balls() -> void:
	if hunt_ball_box == null or not is_instance_valid(hunt_ball_box):
		return
	for c in hunt_ball_box.get_children():
		hunt_ball_box.remove_child(c)
		c.queue_free()
	for nm in _ball_pool_names():
		var s := str(nm)
		hunt_ball_box.add_child(_hunt_chip(s, hunt_balls.has(s),
			func() -> void: _hunt_toggle_ball(s)))


func _hunt_fill_winners() -> void:
	if hunt_win_box == null or not is_instance_valid(hunt_win_box):
		return
	for c in hunt_win_box.get_children():
		hunt_win_box.remove_child(c)
		c.queue_free()
	if hunt_balls.is_empty():
		hunt_win_box.add_child(_label("（先在上面选球）", 20, UIS.T4))
		return
	for nm in hunt_balls:
		var s := str(nm)
		hunt_win_box.add_child(_hunt_chip(s, hunt_winner == s,
			func() -> void: _hunt_pick_winner(s)))


func _hunt_fill_results() -> void:
	if hunt_result_box == null or not is_instance_valid(hunt_result_box):
		return
	for c in hunt_result_box.get_children():
		hunt_result_box.remove_child(c)
		c.queue_free()
	if hunt_results.is_empty():
		return
	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 8)
	hunt_result_box.add_child(hrow)
	var h := _label("找到 %d 局（点一行直接开打，右边按钮复制对局码）：" % hunt_results.size(), 22, UIS.T2)
	h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hrow.add_child(h)
	var cp_all := _ghost_btn("复制全部", 20)
	cp_all.custom_minimum_size = Vector2(150, 52)
	cp_all.pressed.connect(_hunt_copy_all)
	hrow.add_child(cp_all)
	for i in range(hunt_results.size() - 1, -1, -1):
		var it: Dictionary = hunt_results[i]
		hunt_result_box.add_child(_hunt_row(it))


func _hunt_row(it: Dictionary) -> Control:
	var code := str(it.get("code", ""))
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 8)

	var b := Button.new()
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 104)
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", 21)
	for st in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(st, _field_style(UIS.BG_INSET))
	b.text = "种子 %d　·　剩余血 %.1f　·　用时 %.1f 秒\n对局码：%s" % [
		int(it.get("seed", 0)), float(it.get("hp", 0.0)),
		float(it.get("time", 0.0)), code]
	if it.has("diff"):
		var dv: float = float(it.get("diff", 0.0))
		b.text += "\n最大血量差 %.1f（%s）" % [dv, "胜者领先" if dv >= 0.0 else "败者领先"]
	b.tooltip_text = "点一下直接用这条码开打"
	b.pressed.connect(func() -> void: _hunt_play(code))
	row.add_child(b)

	var cp := _ghost_btn("复制", 22)
	cp.custom_minimum_size = Vector2(120, 104)
	cp.tooltip_text = "复制这条对局码（纯数字，含名单）"
	cp.pressed.connect(func() -> void: _hunt_copy(code))
	row.add_child(cp)
	return row


func _hunt_copy(text: String) -> void:
	if text == "":
		return
	hunt_last_copied = text
	DisplayServer.clipboard_set(text)
	_hunt_set_status("已复制到剪贴板：%s" % text)


func _hunt_copy_all() -> void:
	var out: Array = []
	for r in hunt_results:
		out.append(str(r.get("code", "")))
	if out.is_empty():
		return
	var txt: String = "\n".join(out)
	hunt_last_copied = txt
	DisplayServer.clipboard_set(txt)
	_hunt_set_status("已复制全部 %d 条对局码到剪贴板" % out.size())


func _hunt_diff_txt() -> String:
	if is_equal_approx(hunt_diff, roundf(hunt_diff)):
		return str(int(roundf(hunt_diff)))
	return str(hunt_diff)


# 复选按钮重涂：选中照抄 _hunt_chip 的「实底」画法，取消恢复 _ghost_btn 原样
func _hunt_paint_diff_btn() -> void:
	if hunt_diff_btn == null or not is_instance_valid(hunt_diff_btn):
		return
	var b: Button = hunt_diff_btn
	b.text = ("● " if hunt_diff_on else "○ ") + "双方最大血量差（全程最大领先；正胜者 / 负败者）"
	b.tooltip_text = "整局过程中双方血量差的最大值：正数 = 胜者曾领先这么多血；负数 = 败者曾领先这么多血。填 -70 就是败者曾领先至少 70 血、最后胜者反杀"
	if hunt_diff_on:
		b.add_theme_color_override("font_color", UIS.T1)
		b.add_theme_color_override("font_hover_color", UIS.T1)
		b.add_theme_color_override("font_pressed_color", UIS.T1)
		var sb: StyleBoxFlat = _field_style(UIS.BG_INSET, Color("#ffffff", 0.38))
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
	else:
		b.add_theme_color_override("font_color", UIS.T2)
		b.add_theme_color_override("font_hover_color", UIS.T1)
		b.add_theme_color_override("font_pressed_color", UIS.T2)
		b.add_theme_stylebox_override("normal", UIS.btn_ghost())
		b.add_theme_stylebox_override("hover", UIS.btn_ghost_hover())


# 没勾选时数值框置灰不可改：勾了才参与搜索
func _hunt_sync_diff_enabled() -> void:
	if hunt_diff_edit != null and is_instance_valid(hunt_diff_edit):
		hunt_diff_edit.editable = hunt_diff_on
		hunt_diff_edit.modulate.a = 1.0 if hunt_diff_on else 0.45


func _hunt_toggle_diff() -> void:
	if hunt_running:
		return
	hunt_diff_on = not hunt_diff_on
	_hunt_paint_diff_btn()
	_hunt_sync_diff_enabled()


func _hunt_edit(txt: String) -> LineEdit:
	var e := LineEdit.new()
	e.text = txt
	e.custom_minimum_size = Vector2(0, 56)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.add_theme_font_override("font", font)
	e.add_theme_font_size_override("font_size", 22)
	e.add_theme_stylebox_override("normal", _field_style(UIS.BG_INSET))
	e.add_theme_stylebox_override("focus", _field_style(UIS.BG_INSET))
	return e


func _hunt_set_status(t: String) -> void:
	if hunt_status != null and is_instance_valid(hunt_status):
		hunt_status.text = t


func _hunt_refresh_status() -> void:
	var now: int = Time.get_ticks_msec()
	if now - hunt_ui_ms < 200:
		return
	hunt_ui_ms = now
	if hunt_status != null and is_instance_valid(hunt_status) and hunt_running:
		hunt_status.text = "已试 %d 个种子（当前 %d）· 找到 %d 局" % [
			hunt_tries, hunt_seed, hunt_results.size()]


func _update_hunt_btn() -> void:
	if hunt_start_btn != null and is_instance_valid(hunt_start_btn):
		if hunt_running:
			hunt_start_btn.text = "暂停搜索"
		elif hunt_paused:
			hunt_start_btn.text = "继续搜索"
		else:
			hunt_start_btn.text = "开始搜索"


func _open_hunt() -> void:
	if hunt_running:
		_hunt_abort()
	stop_all_audio()
	state = "setup"
	floats.clear()
	_close_result()
	_remove_exit_btn()
	_new_ui()
	_expand_ui(false)

	# 默认勾上当前上场的那几颗（只认球库里有的）
	var pool: Array = _ball_pool_names()
	if hunt_balls.is_empty():
		for b in players():
			var nm0 := str(b.display_name)
			if nm0 in pool and not (nm0 in hunt_balls):
				hunt_balls.append(nm0)
		if hunt_balls.size() > 4:
			hunt_balls = hunt_balls.slice(0, 4)

	var margin := _page_margin(56)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)

	# ── 顶栏
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 20)
	root.add_child(head)
	var back := _ghost_btn("‹ 返回", 30)
	back.custom_minimum_size = Vector2(210, 84)
	back.pressed.connect(_hunt_leave)
	head.add_child(back)
	head.add_child(_label("做局搜索", 40, UIS.T1))
	var hsp := Control.new()
	hsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hsp)
	var tip := _label("找一个种子，让它打出你要的结果", 22, UIS.T3)
	tip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(tip)

	root.add_child(_line())

	var scroll := _register_scroll(ScrollContainer.new())
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	scroll.add_child(body)

	# ① 参赛球
	var h1 := _label("① 选参赛球（至少 2 颗，点一下切换）", 24, UIS.T2)
	h1.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(h1)
	hunt_ball_box = GridContainer.new()
	hunt_ball_box.columns = 4
	hunt_ball_box.add_theme_constant_override("h_separation", 8)
	hunt_ball_box.add_theme_constant_override("v_separation", 8)
	hunt_ball_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(hunt_ball_box)

	# ② 指定胜利者
	var h2 := _label("② 指定胜利者（点一颗参赛球）", 24, UIS.T2)
	h2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(h2)
	hunt_win_box = GridContainer.new()
	hunt_win_box.columns = 4
	hunt_win_box.add_theme_constant_override("h_separation", 8)
	hunt_win_box.add_theme_constant_override("v_separation", 8)
	hunt_win_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(hunt_win_box)

	# ③ 数值（不限时：一直打到分出生死为止，只看谁先把谁打死）
	var h3 := _label("③ 要求：赢家剩余血量 / 允许误差", 24, UIS.T2)
	h3.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h3.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(h3)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	body.add_child(row)
	row.add_child(_label("目标血", 22, UIS.T3))
	hunt_target_edit = _hunt_edit("%.1f" % hunt_target_hp)
	row.add_child(hunt_target_edit)
	row.add_child(_label("±", 22, UIS.T3))
	hunt_tol_edit = _hunt_edit("%.1f" % hunt_tol)
	row.add_child(hunt_tol_edit)

	# ③-b 双方最大血量差（勾选才生效 → 多一条搜索条件，2026-12-16）
	var row_d := HBoxContainer.new()
	row_d.add_theme_constant_override("separation", 10)
	body.add_child(row_d)
	hunt_diff_btn = _ghost_btn("", 20)
	hunt_diff_btn.custom_minimum_size = Vector2(0, 56)
	hunt_diff_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hunt_diff_btn.pressed.connect(_hunt_toggle_diff)
	row_d.add_child(hunt_diff_btn)
	_hunt_paint_diff_btn()
	hunt_diff_edit = _hunt_edit(_hunt_diff_txt())
	hunt_diff_edit.size_flags_horizontal = Control.SIZE_SHRINK_END
	hunt_diff_edit.custom_minimum_size = Vector2(170, 56)
	row_d.add_child(hunt_diff_edit)
	_hunt_sync_diff_enabled()

	# ④ 开始/停止 + 状态
	hunt_start_btn = _solid_btn("开始搜索", 28)
	hunt_start_btn.custom_minimum_size = Vector2(0, 76)
	hunt_start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hunt_start_btn.pressed.connect(_hunt_toggle)
	body.add_child(hunt_start_btn)
	_update_hunt_btn()

	hunt_status = _label("选好球、点好胜利者，填上血量后点开始", 22, UIS.T3)
	hunt_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hunt_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(hunt_status)

	hunt_result_box = VBoxContainer.new()
	hunt_result_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hunt_result_box.add_theme_constant_override("separation", 10)
	body.add_child(hunt_result_box)

	_hunt_fill_balls()
	_hunt_fill_winners()
	_hunt_fill_results()


func _open_records() -> void:
	state = "setup"
	floats.clear()
	_close_result()
	_new_ui()
	_expand_ui(false)

	var margin := _page_margin(56)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 18)
	margin.add_child(root)

	# ── 顶栏
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 20)
	root.add_child(head)

	var back := _ghost_btn("‹ 返回", 30)
	back.custom_minimum_size = Vector2(210, 84)
	back.pressed.connect(_open_setup)
	head.add_child(back)

	head.add_child(_label("对局记录", 40, UIS.T1))

	var hsp := Control.new()
	hsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hsp)

	var cnt := _label("最近 %d 场 · 点一行直接重开" % match_history.size(), 22, UIS.T3)
	cnt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(cnt)

	root.add_child(_line())

	var scroll := _register_scroll(ScrollContainer.new())
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	if match_history.is_empty():
		list.add_child(_label("还没有记录。打一局，回来就有了。", 26, UIS.T3))
		return

	# 最新在最上面
	for i in range(match_history.size() - 1, -1, -1):
		var rec = match_history[i]
		if typeof(rec) == TYPE_DICTIONARY:
			list.add_child(_rec_row(rec))


func _rec_row(rec: Dictionary) -> Control:
	var b := Button.new()
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 124)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", 22)
	for st in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(st, _field_style(UIS.BG_INSET))

	# 第一行：时间 · 胜方 · 种子
	var t := str(rec.get("time", "")).replace("T", " ")
	if t.length() > 16:
		t = t.substr(0, 16)
	var w := str(rec.get("winner", ""))
	var line1 := "%s　·　%s　·　种子 %d" % [t, (w + " 胜") if w != "" else "同归于尽",
		int(rec.get("seed", 0))]

	# 第二行起：每颗球 + 胜/负 + Rating
	#   ⚠ Button 不会自动换行，一行塞 6 颗球就顶出边界 —— 手动每 4 个断一行
	var bits: Array = []
	var pl = rec.get("players", [])
	if typeof(pl) == TYPE_ARRAY:
		for p in pl:
			if typeof(p) != TYPE_DICTIONARY:
				continue
			var mk := "胜" if bool(p.get("win", false)) else "负"
			bits.append("%s %s %.2f" % [str(p.get("name", "?")), mk,
				float(p.get("rating", 0.0))])
	var lines: Array = [line1]
	if bits.is_empty():
		lines.append("—")
	else:
		var i := 0
		while i < bits.size():
			lines.append("　".join(bits.slice(i, mini(i + 4, bits.size()))))
			i += 4

	b.text = "\n".join(lines)
	b.custom_minimum_size = Vector2(0, 52 + 38 * lines.size())
	var code := str(rec.get("code", ""))
	b.tooltip_text = code if code != "" else "%d" % int(rec.get("seed", 0))
	b.pressed.connect(func() -> void: _play_record(rec))
	return b


# 点记录 → 直接开一局（名单也跟着那条走，不用先手动换上场名单）
func _play_record(rec: Dictionary) -> void:
	var code := str(rec.get("code", "")).strip_edges()
	if code == "":
		# 老记录只有种子：只能按当前名单重开
		var sd: int = int(rec.get("seed", 0))
		code = ("%d" % sd) if sd > 0 else ""
	_parse_seed_code(code)
	_open_setup()
	if seed_input != null and code != "":
		seed_input.text = code      # 让用户看到刚才用的是哪个码
	if state == "setup":
		start_battle()


func _bounce_walls(b) -> void:
	var bounds := _body_bounds(b)
	var l := bounds.position.x
	var rt := bounds.end.x
	var tp := bounds.position.y
	var bt := bounds.end.y

	var bounced := false
	var axis := Vector2.ZERO

	# 撞完以后，这个分量该朝哪一边（+1 / -1；0 = 这一轴没撞上）
	var dir_x := 0.0
	var dir_y := 0.0

	if l == rt:
		b.pos.x = l  # 球比场地还宽时只居中，不能反复当作撞墙
	elif b.pos.x < l:
		b.pos.x = l
		dir_x = 1.0
		axis.x = 1.0
		bounced = true
	elif b.pos.x > rt:
		b.pos.x = rt
		dir_x = -1.0
		axis.x = 1.0
		bounced = true

	if tp == bt:
		b.pos.y = tp
	elif b.pos.y < tp:
		b.pos.y = tp
		dir_y = 1.0
		axis.y = 1.0
		bounced = true
	elif b.pos.y > bt:
		b.pos.y = bt
		dir_y = -1.0
		axis.y = 1.0
		bounced = true

	if not bounced:
		return

	var speed: float = b.vel.length()

	# 撞墙轻响（纯反馈）：太慢不响，限频 70ms 防贴墙连响
	if speed >= 130.0:
		sfx_auto("ball_wall_a", -14.0, 0.10, 70)
	b.on_wall_hit(axis)

	# ⚠ 定向这一步必须在 on_wall_hit 【之后】做，而且两边都得照顾到。
	#   默认的 on_wall_hit 是「把分量翻个符号」——它只拿到 axis，不知道球撞的是哪一面墙，
	#   所以「该朝场内哪个方向」只有这里知道。
	#   放在它之前的话，紧跟着那次翻转正好又把这个方向翻回朝墙：
	#   球撞完墙一头又扎进墙里，下一帧再被夹回来，就这么贴在墙上每帧抖动——
	#   普通球看着像「沿墙滑一会儿」，耄耋球冲刺时则直接变成一直收不了招
	if dir_x != 0.0:
		b.vel.x = dir_x * absf(b.vel.x)
	if dir_y != 0.0:
		b.vel.y = dir_y * absf(b.vel.y)

	# 小幅度随机偏角
	b.vel = b.vel.rotated(rng.randf_range(-wall_jitter, wall_jitter))

	# 兜底：随机把速度转回墙外就强行掰回来
	if b.pos.x <= l + 1.0 and b.vel.x < 0.0:
		b.vel.x = absf(b.vel.x)
	if b.pos.x >= rt - 1.0 and b.vel.x > 0.0:
		b.vel.x = -absf(b.vel.x)
	if b.pos.y <= tp + 1.0 and b.vel.y < 0.0:
		b.vel.y = absf(b.vel.y)
	if b.pos.y >= bt - 1.0 and b.vel.y > 0.0:
		b.vel.y = -absf(b.vel.y)

	var after: float = b.vel.length()
	if after > 0.01:
		b.vel = b.vel / after * speed

	# 回放事件：撞墙反弹（记反弹后的速度方向）
	if rec_on:
		_rec_event("wall", b, rad_to_deg(b.vel.angle()), "")


# 墙只限制球本体，护盾体积仍然只参与球与球之间的碰撞。
func _body_bounds(b) -> Rect2:
	var size := ARENA.size
	var r: float = maxf(b.radius, 0.0)
	var pad := Vector2(minf(r, size.x * 0.5), minf(r, size.y * 0.5))
	return Rect2(ARENA.position + pad, size - pad * 2.0)


func _clamp_body(p: Vector2, bounds: Rect2) -> Vector2:
	return p.clamp(bounds.position, bounds.end)


func _solve_ball_contacts() -> void:
	# 后更新的球可能通过技能移动已更新过的球。这里只修位置，不伪造撞墙事件。
	for b in balls:
		if b.alive:
			b.pos = _clamp_body(b.pos, _body_bounds(b))
	var fixed_speed := {}
	for i in range(balls.size()):
		for j in range(i + 1, balls.size()):
			_collide(balls[i], balls[j], fixed_speed)
	# 保留这一帧的质量转向，但在下一次积分位移前恢复球各自的设定速度。
	for b in fixed_speed:
		if not b.alive or b.launched_now() or _is_anchor(b):
			continue
		if b.vel.length_squared() <= 0.000001 and not b.frozen_now() and b.speed_now() > b.speed_cut():
			# 弹性解恰好得出零向量（例如等质量撞上静止对手）时，没有方向可归一化。
			# 固定速度规则下沿离开接触的法线走，不把球永久停住。
			b.vel = fixed_speed[b]
		_hold_speed(b)
	# 接触回调也能移动球；最终可见位置不得越界。
	for b in balls:
		if b.alive:
			b.pos = _clamp_body(b.pos, _body_bounds(b))


# 沿指定方向还能走多少；用来识别墙支撑，分离不超过墙体边界。
func _room_along(p: Vector2, dir: Vector2, bounds: Rect2, limit: float) -> float:
	var room := limit
	if absf(dir.x) > 0.000001:
		var edge := bounds.end.x if dir.x > 0.0 else bounds.position.x
		room = minf(room, (edge - p.x) / dir.x)
	if absf(dir.y) > 0.000001:
		var edge := bounds.end.y if dir.y > 0.0 else bounds.position.y
		room = minf(room, (edge - p.y) / dir.y)
	return maxf(room, 0.0)


# 返回受墙阻挡的一侧（1 = a，2 = b）；无墙时沿用原来的质量分摊。
func _separate_bodies(a, b, n: Vector2, d: float, min_d: float, anchor_a: bool, anchor_b: bool) -> int:
	var share_a := 0.0
	var share_b := 0.0
	var gap := SEP_GAP
	if anchor_a and anchor_b:
		if a.infinite_mass != b.infinite_mass:
			share_a = 0.0 if a.infinite_mass else 1.0
			share_b = 1.0 - share_a
		else:
			share_a = 0.5
			share_b = 0.5
	elif anchor_a:
		share_b = 1.0
	elif anchor_b:
		share_a = 1.0
	else:
		var total_mass: float = a.mass + b.mass
		share_a = b.mass / total_mass
		share_b = a.mass / total_mass
		gap *= 0.5
	var distance := min_d - d + gap
	var bounds_a := _body_bounds(a)
	var bounds_b := _body_bounds(b)
	var room_a := _room_along(a.pos, -n, bounds_a, distance)
	var room_b := _room_along(b.pos, n, bounds_b, distance)
	var want_a := distance * share_a
	var want_b := distance * share_b
	var overlap := min_d - d
	var blocked := 0
	# 只剩预留间隙不够时，不算被墙挤死；按实心球重叠量判断。
	if room_a < overlap * share_a - 0.001 or (room_a < 0.001 and b.vel.dot(n) < -0.001):
		blocked |= 1
	if room_b < overlap * share_b - 0.001 or (room_b < 0.001 and a.vel.dot(n) > 0.001):
		blocked |= 2
	if blocked != 0:
		# 墙托住了被推的一侧。不沿墙找远处的落点，也不把位置修正转嫁给另一球；
		# 保留已有的少量重叠，让下面的反推和下一帧正常运动把它解开。
		return blocked
	if share_a > 0.0:
		a.pos = _clamp_body(a.pos - n * minf(want_a, room_a), bounds_a)
	if share_b > 0.0:
		b.pos = _clamp_body(b.pos + n * minf(want_b, room_b), bounds_b)
	return 0


# 在墙角反推只改方向，不触发撞墙技能。反射方向若又朝自己的墙，
# 从离开接触面的切线和场地轴向中选一个不再施压的方向。
func _turn_from_wall_contact(ball, away: Vector2) -> void:
	if ball.stays_still() or ball.launched_now() or ball.frozen_now():
		return
	var v: Vector2 = ball.vel
	var press := v.dot(away)
	if press >= -0.001:
		return
	var reflected := v - 2.0 * press * away
	var bounds := _body_bounds(ball)
	var p: Vector2 = ball.pos
	var best := Vector2.ZERO
	var score := -INF
	for dir: Vector2 in [reflected.normalized(), away, away.orthogonal(), -away.orthogonal(), Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		if dir.dot(away) < -0.00001:
			continue
		if _room_along(p, dir, bounds, 0.01) < 0.009:
			continue
		var similarity := dir.dot(reflected)
		if similarity > score:
			best = dir
			score = similarity
	ball.vel = (away if best.is_zero_approx() else best) * v.length()

# 从碰撞前的速度判断是谁从后面追上。两个球都朝接触方向跑，且后者要更快。
func _is_rear_contact(chaser, lead, toward: Vector2) -> bool:
	var angle: float = chaser.rear_contact_angle
	if angle <= 0.0:
		return false
	var c: Vector2 = chaser.vel
	var l: Vector2 = lead.vel
	if l.length_squared() <= 0.0001 or (c - l).dot(toward) <= 0.01:
		return false
	var alignment := cos(deg_to_rad(angle))
	return c.normalized().dot(toward) >= alignment and l.normalized().dot(toward) >= alignment


func _continue_rear_round(chaser, lead, toward: Vector2, surface_gap: float) -> bool:
	var id: int = lead.get_instance_id()
	if not chaser.rear_contact_rounds.has(id):
		return false
	var initial: Vector2 = chaser.rear_contact_rounds[id]
	# 换到另一侧相当于一次新撞击；小幅侧滑、以及分离 solver 留下的小缝不算。
	if surface_gap >= maxf(float(chaser.rear_contact_reset_gap), 0.001) or initial.dot(toward) <= 0.0:
		chaser.rear_contact_rounds.erase(id)
		return false
	return true


func _collide(a, b, fixed_speed: Dictionary = {}) -> void:
	if not a.alive or not b.alive:
		return
	# 被雪球卷在体内的球不参与任何碰撞：不碰撞伤害、不互相顶开、也不刷接触回调
	if a.captured_by != null or b.captured_by != null:
		return

	var d_vec: Vector2 = b.pos - a.pos
	var d: float = d_vec.length()
	# ⚠ 用 collision_radius() 而不是 radius：宇宙球的次数护盾比本体大一圈，
	#   而且要求「有碰撞体积」—— 别的球得被那层盾顶开，不能穿进去。
	#   其它球这两个函数返回的都是 radius，所以对它们来说行为一个字节都没变
	var min_d: float = a.collision_radius() + b.collision_radius()
	if min_d <= 0.0 or (d >= min_d and a.rear_contact_rounds.is_empty() and b.rear_contact_rounds.is_empty()):
		return

	var n: Vector2 = d_vec / d if d > 0.000001 else (a.vel - b.vel).normalized()
	if n.is_zero_approx():
		n = Vector2.RIGHT
	var rear_a := _continue_rear_round(a, b, n, d - min_d)
	var rear_b := _continue_rear_round(b, a, -n, d - min_d)
	if d >= min_d:
		return
	var starts_rear_a: bool = not a.is_friendly(b) and not b.is_friendly(a) and _is_rear_contact(a, b, n)
	var starts_rear_b: bool = not starts_rear_a and not a.is_friendly(b) and not b.is_friendly(a) and _is_rear_contact(b, a, -n)

	# 谁推不动：无限质量 或 正定身（大炮球蓄力/开火）
	var anchor_a := _is_anchor(a)
	var anchor_b := _is_anchor(b)

	# 临时锚点（耄耋球扑击中）优先级最高：它只推别人，谁也别想推它。
	# 不这么写的话，两个锚点会「各退一半」——猫每帧往前扑 33 又被顶回来，
	# 在钢卷面前原地打滑，永远到不了锁定点（还全程无敌，等于卡死在无敌态）
	if a.is_anchor():
		anchor_a = true
		anchor_b = false
	elif b.is_anchor():
		anchor_a = false
		anchor_b = true

	# 召唤物不许推自己的主人。
	# 用户 2026-11-14：「芙芙被自己的召唤物卡到墙角，这几个球就不动了」——
	# 水侍的速度每帧都被轨道代码重写成「朝目标点」，等于一直在推着芙芙；
	# 三只一围、再加两面墙，芙芙被夹在中间谁也走不了。
	# 所以这一对【整个跳过】：位置分离和速度解算都不做。
	# 水侍自己的「内圈约束」已经保证它不会钻进主人身体里，
	# 而只要还做位置分离，墙角那一侧就是「分离把水侍顶进墙 → 墙把它推回来」的死循环
	if (a.is_minion and a.minion_master == b) or (b.is_minion and b.minion_master == a):
		a.contacts_now[b] = true
		b.contacts_now[a] = true
		return

	var blocked := _separate_bodies(a, b, n, d, min_d, anchor_a, anchor_b)
	# 球互撞轻响（纯反馈）：相对速度够快才响，限频 60ms
	if (a.vel - b.vel).length() > 170.0:
		sfx_auto("ball_bump_a", -17.0, 0.12, 60)

	# ── 速度解算
	var sep: float = (b.vel - a.vel).dot(n)

	if blocked != 0:
		if blocked & 2:
			_turn_from_wall_contact(a, -n)
		if blocked & 1:
			_turn_from_wall_contact(b, n)
	elif sep < 0.0:
		if anchor_a and anchor_b:
			# 两边都推不动，就按等质量弹性碰撞处理：法向分量互换
			# 速度大小随后由 _hold_speed 各自锁回自己的 travel_speed
			var an: float = a.vel.dot(n)
			var bn: float = b.vel.dot(n)
			a.vel += n * (bn - an)
			b.vel += n * (an - bn)
		elif anchor_a:
			# a 不动，b 按法向反射
			b.vel = b.vel - 2.0 * sep * n
		elif anchor_b:
			a.vel = a.vel + 2.0 * sep * n
		else:
			var total_m2: float = a.mass + b.mass
			var v1n: float = a.vel.dot(n)
			var v2n: float = b.vel.dot(n)
			var v1n_new: float = (v1n * (a.mass - b.mass) + 2.0 * b.mass * v2n) / total_m2
			var v2n_new: float = (v2n * (b.mass - a.mass) + 2.0 * a.mass * v1n) / total_m2
			a.vel += n * (v1n_new - v1n)
			b.vel += n * (v2n_new - v2n)
			fixed_speed[a] = -n
			fixed_speed[b] = n

	# ── 接触行为：每碰上算一次，分开后重新撞才算新的一次（不设时间冷却）
	# 但被定住的球（禁锢、大炮开火）自己不会动，会和对面一直贴着分不开，
	# 靠「新碰上」只能打一次血 —— 所以定身时改成按小间隔持续结算，贴着磨也照样掉
	var pinned: bool = a.stays_still() or b.stays_still()
	var fire := false
	if pinned:
		if a.hit_cd <= 0.0 and b.hit_cd <= 0.0:
			fire = true
			a.hit_cd = 0.18
			b.hit_cd = 0.18
	else:
		fire = not a.contacts_prev.has(b)

	a.contacts_now[b] = true
	b.contacts_now[a] = true
	# 回放事件：新碰上才算一次（贴着磨不刷屏），角度记这一下的碰撞法线
	if fire and rec_on:
		_rec_event("hit", a, rad_to_deg(n.angle()), "", b)
	if fire:
		# 一轮追尾中，两边的本体伤害只结算首次；技能回调、轨迹和固定速率都不变。
		var suppress := not pinned and (rear_a or rear_b)
		if not suppress:
			a.contact_scale = a.note_contact(b)
			b.contact_scale = b.note_contact(a)
			if starts_rear_a:
				a.rear_contact_rounds[b.get_instance_id()] = n
			elif starts_rear_b:
				b.rear_contact_rounds[a.get_instance_id()] = -n
		a.suppress_body_contact = suppress
		b.suppress_body_contact = suppress
		a.on_contact(b)
		b.on_contact(a)
		a.suppress_body_contact = false
		b.suppress_body_contact = false

	# 受墙阻挡时不再给被挤的一方追加一个朝墙的速度。
	if blocked == 0:
		if anchor_a and anchor_b:
			_ensure_outward(a, -n)
			_ensure_outward(b, n)
		elif anchor_a:
			_ensure_outward(b, n)
		elif anchor_b:
			_ensure_outward(a, -n)

	no_hit = 0.0


# 把球的速度方向修到至少有一部分指向 dir，并把速度大小锁回 travel_speed
func _ensure_outward(ball, dir: Vector2) -> void:
	# ⚠ 「临时锚点」身份的球（耄耋球扑出去那一段）不走这个。
	#   它这一趟是沿 face 那条直线走的，这里一掰就把它的冲刺方向拧到了别的方向，
	#   而且 _hold_speed 会按 speed_now()（冲刺时是 2000）把它放大成全速倒着飞——
	#   两只猫同时扑的时候，被判定成「被顶开」的那只就会这么整脚飞机越来越大。
	#   别担心它会黏住：位置分离在更早的那一步已经做过了，这一步只是管速度朝向
	if ball.is_anchor():
		return
	var min_vn: float = ball.travel_speed * SEP_NORMAL_RATIO
	var vn: float = ball.vel.dot(dir)
	if vn < min_vn:
		ball.vel += dir * (min_vn - vn)
	_hold_speed(ball)


# ═══════════════════════════════════════════════════════════════
#  肉鸽模式：可控移动
#
#  用户 2026-12-05 原话：「球的移动方向可由人来操控……但是不能停，
#  始终按照原先的移动速度」。
#  所以这里只改【方向】，速度一律沿用 _hold_speed 的口径。
# ═══════════════════════════════════════════════════════════════

# 键盘方向（WASD）。返回单位向量；一个键都没按就返回 ZERO
#   ⚠ 用 is_physical_key_pressed 而不是 is_key_pressed：吃【物理键位】，
#     换了键盘布局（法语 AZERTY 之类）也不会错位
#   ⚠ 斜着按要归一化，否则右上方向会比正右快 1.41 倍
func _wasd_dir() -> Vector2:
	var d := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		d.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S):
		d.y += 1.0
	if Input.is_physical_key_pressed(KEY_A):
		d.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		d.x += 1.0
	if d == Vector2.ZERO:
		return d
	return d.normalized()


# 每帧把玩家那颗球的方向换成 WASD 的方向
#   ⚠ 没按键时【直接返回】，保持上一帧的方向 —— 用户要求「不能停」
func _steer_player(b) -> void:
	var d: Vector2 = _wasd_dir()
	if d == Vector2.ZERO:
		return
	_apply_steer(b, d)


# 真正改速度的地方：只换方向，速度仍走 _hold_speed 的口径
#   ⚠ 绝不写 travel_speed / speed_now —— 那是参数页和存档里的值，写进去就回不来了
#   ⚠ 被冻住、或被冰霜减速削到 0 时不接管：want<=0 直接退出，
#     让 _hold_speed 的冻住逻辑照常生效（不然减速对玩家就成了摆设）
#   ⚠ 单独拆出来是为了能测：仿真里直接喂方向，不用模拟键盘
func _apply_steer(b, dir: Vector2) -> void:
	if b.stays_still():
		return
	if dir.length() < 0.001:
		return
	var want: float = b.speed_now() - b.speed_cut()
	if want <= 0.001:
		return
	b.vel = dir.normalized() * want


func _hold_speed(ball) -> void:
	# 定身中的球（大炮球蓄力/开火）速度直接归零，别被锁回出场速度
	if ball.stays_still():
		ball.vel = Vector2.ZERO
		return

	# 用 speed_now() 而不是直接读 travel_speed：音速球冲刺时会临时改速度，
	# 这样它不用去动自己的配置值，参数页和存档看到的还是原来的数
	var want: float = ball.speed_now() - ball.speed_cut()
	# 问 frozen_now() 而不是直接读 freeze_t：有的球有那么一段冻不住的时候
	if ball.frozen_now():
		want = 0.0
	if want < 0.0:
		want = 0.0

	var sp: float = ball.vel.length()
	if want <= 0.001:
		# 被冻住（或被减速削到 0）：把方向存下来，解冻后照原方向重新起步，
		# 不然速度一归零就永远停在那儿了
		if sp > 0.001:
			ball.freeze_keep = ball.vel.normalized()
		ball.vel = Vector2.ZERO
		return

	if sp > 0.001:
		ball.vel = ball.vel / sp * want
	elif ball.freeze_keep.length() > 0.001:
		ball.vel = ball.freeze_keep.normalized() * want
		ball.freeze_keep = Vector2.ZERO


# 碰撞时谁「推不动」：无限质量、正定住不动，或者临时顶上了锚点身份（耄耋球扑击中）
func _is_anchor(ball) -> bool:
	# ⚠ 被曼巴球肘飞的人虽然也被 apply_stun 钉住速度，但它是在【飞】，不是在站着扛。
	#   不排除它的话，碰撞解算走「锚点」那条分支：对面不管多重的球都被 100% 顶开，
	#   轻球重球一个样 —— 用户 2026-11-09 抓到「其他球被撞开了」就是这个。
	return ball.infinite_mass or (ball.stays_still() and not ball.launched_now()) or ball.is_anchor()


# ── 屏障拦截：法战球的屏障是一堵「对特定弹体生效的墙」。
# 各弹体的运动代码在【这一帧要走到哪】之后问一句：
#     var hit = world.barrier_block(old_pos, new_pos)
# 返回 Vector2 = 被挡在那一点（弹体应该停在它上面然后消失）；返回 null = 没挡住，照常走。
#
# ⚠ 名单是硬的：只有实现了 barrier_hit() 的球才参与（目前只有法战球）。
#   名单外的弹体【不要】调这个函数 —— 需求原话「不在可阻挡名单上的视为无视屏障」。
func barrier_block(from: Vector2, to: Vector2):
	for b in balls:
		if b == null or not b.alive:
			continue
		if not b.has_method("barrier_hit"):
			continue
		var hit = b.barrier_hit(from, to)
		if hit != null:
			return hit
	# 囚笼壁（2026-12-11 用户：「囚笼壁被视为墙壁有那么难吗」）
	#   ⚠ 走同一条路而不是给每颗球的弹体各写一遍：
	#     上面这一串弹体（班尼火球 / 强尼炮弹 / 霰弹 / 巨石 / 塔露拉火球 /
	#     芙芙水弹 / 宇宙炸弹 / 女皇光矢 / 大圣棒子 / 火炮视线）本来就都在问
	#     barrier_block，笼壁在这条路上补一句，它们全部当场认它当墙。
	#   ⚠ 道具协议 segment_block(from, to)：null = 没穿，否则返回撞点。
	for pr in contact_props:
		if pr == null or not is_instance_valid(pr):
			continue
		if not pr.has_method("segment_block"):
			continue
		var ph = pr.segment_block(from, to)
		if ph != null:
			return ph
	return null


# 球、剑都通过这里结算伤害
# 返回 true = 这一下真的扣到血了（被打死/免疫/自己人都会被挡掉，返回 false）
# 各球的技能命中统计靠这个返回值判断「这一发到底有没有打到人」
func damage(target, amount: float, source = null, kind := "") -> bool:
	# ── 目标是一根「正插着的戟」（海皇钉人时挂出来的假目标，见 entities/pin_proxy.gd）：
	#   这一下交给海皇自己的戟血条结算，不进任何球的统计 ——
	#   假目标没有 dmg_taken / hits_taken 那套东西，走下面整条路会把数记歪。
	#   被钉住的人「优先索敌」打的就是它，见 ball_base.pin_foe()
	#
	# ⚠⚠ 判据只能问 is_pin_proxy 这个标记，【绝不能】问 has_method("pin_take_hit")：
	#   海皇本体自己也有 pin_take_hit()（它是收伤害的那一头），
	#   按方法名判会让【海皇自己挨打时】也拐进这里，pin_hp<=0 时直接 return false
	#   —— 海皇当场变成完全无敌。用户 2026-11-25 抓到的就是这个：
	#   「为什么海皇不扣血了，变成无敌得了」
	if target != null and target.get("is_pin_proxy") == true:
		return target.pin_take_hit(amount, source)
	# ⚠ 这两条守卫别删：死了的球还会被扫到（火球已经在路上的情况），
	#   不拦住就会继续扣血、继续记抗伤；负伤害更不能放进去（会变成回血）
	if not target.alive:
		return false
	if amount <= 0.0:
		return false
	# ⚠ 亡语中的球（大圣本体 0 血、还在等毛猴全灭）不再吃任何伤害：
	#   它已经「死」了，只是死亡结算被延后。再打下去会让它再走一遍 on_lethal。
	if target.pending_death:
		return false

	# 无友伤：打自己队友的一律不结算。
	# 所有伤害都从这里过（本体碰撞、剑、激光、霰弹、音符波、巨石、爆裂、音速冲刺），
	# 所以只要在这一处拦住就够了，不用每种球各写一遍
	# ⚠ 问 is_friendly() 而不是 is_ally()：召唤物要把「主人 + 同门」也算成自己人，
	#   而它们大多是 team = 0（1v1 / 自由混战），is_ally() 在那儿一律判敌人
	if source != null and source != target and source.is_friendly(target):
		return false

	# ── 免伤穿透（钢铁侠球被动，见 ball_base.damage_pierce()）：只认【进攻方 source】的值。
	#   0 = 不穿（默认，别的球行为一点不变）；0.2 = 穿 20%。
	#   口径：
	#     · 比例减伤（damage_mult < 1）：有效免伤 = (1-mult)×(1-pierce) → 50% 免伤只算 40%
	#     · 无敌 / 整份档掉（armor_absorb 返回 0、damage_cap 归零）：按 100% 免伤对待 → 只吃 pierce 那一份
	var pierce: float = 0.0
	if source != null and source != target and source.has_method("damage_pierce"):
		pierce = clampf(source.damage_pierce(), 0.0, 1.0)

	# ── 输出端加伤（班尼球的阵法）：只放大进攻方，跟防守方的减伤各算各的。
	#   放在这里是有讲究的——要在 raw 之前乘，这样对方的等效抗伤记的也是
	#   「加了成之后本该打多少」，口径才对得上
	#
	#   顺手把「多打出来的那一截」记到【给加成的那个人】头上（buff_dealt）。
	#   辅助球的 Rating 要靠这个数说话，所以必须是真实增量、不能估算：
	#   这里 amount 还没过减伤和抗伤封顶，多出来的就是纯加成部分，
	#   打空（无敌/免伤归零）的时候也不会虚记。
	if source != null and source != target:
		var om: float = source.out_damage_mult()
		if om > 1.0:
			var plain: float = amount
			amount = _q(amount * om)
			var bonus: float = amount - plain
			var granter = source.buff_src
			# ⚠ granter != source 这条别删：自己给自己加成时，多打出来的那截
			#   已经整份算进它自己的 dmg_dealt 了，再记一笔就是双份。
			#   这里只统计「我让【别人】多打出来的伤害」。
			if bonus > 0.0 and granter != null and granter != target and granter != source:
				granter.buff_dealt = _q(float(granter.buff_dealt) + bonus)

	# ── 防守端易伤（强尼的【脆弱】）：挂上之后挨的任何伤害 ×brittle_mult。
	#   跟上面「输出端加伤」是同一层语义（都是改「本该打多少」），所以后面的
	#   次数护盾 / 无敌 / 减伤 / 抗伤封顶口径全部照旧，不用各写一套。
	#   ⚠ 放在护盾和无敌判断【之前】：盾按次数吃、无敌整份吞，倍数对它们没意义，
	#     但「等效抗伤」记的应该是这个被放大的数，不然防御球的评分会偏低
	if target.brittle_t > 0.0 and target.brittle_mult > 1.0:
		amount = _q(amount * target.brittle_mult)

	# ── 次数护盾（宇宙球）：整下吞掉，不扣血、不给进攻方记账。
	#   放在无敌判断之前：有一个能吃伤害的盾，本来就轮不到免伤出场。
	#   ⚠ 口径是【次数】不是数值 —— 一下 0.1 和一下 50 都只算一次。
	#   ⚠ 反过来，本体碰撞伤害为 0 的球撞上来压根不会走到这儿（on_contact 里
	#     contact_damage > 0 才调 damage），所以「没伤害不消耗次数」是天然成立的
	if target.shield_absorb(amount):
		# 被盾吃掉的这一下，等效抗伤照记（跟无敌期挨打一个口径：按挨打前的血量封顶）
		target.dmg_absorbed = _q(target.dmg_absorbed + minf(amount, target.hp))
		return false

	# ── 无敌期挨的打不掉血，但这一下是实打实挨上的，等效抗伤照记。
	#   激光球开火那 3 秒、耄耋扑出去那一段都走这里。
	#   ⚠ 口径跟普通抗伤完全一致：按「挨打前还剩多少血」封顶，不搞两套标准。
	#   返回 false —— 没扣到血，所以各球的「这一发有没有打到人」照样是打空了
	if target.immune_now():
		if pierce <= 0.0:
			target.dmg_absorbed = _q(target.dmg_absorbed + minf(amount, target.hp))
			return false
		# 穿透：无敌按 100% 免伤对待，穿掉 pierce 那一份照常扣血
		amount = _q(amount * pierce)
		if amount <= 0.0:
			target.dmg_absorbed = _q(target.dmg_absorbed + minf(amount, target.hp))
			return false

	# 减伤【之前】本该打的数。等效抗伤按它算
	var raw: float = amount

	# ── 铠甲（重装球）：概率整份免掉 / 小伤害直接忽视 / 其余硬减一档。
	#   放在 raw 之后（等效抗伤仍按「本该打多少」记）、减伤之前（跟比例减伤各算各的）。
	#   没实现的球 has_method 为 false，这里一个像素都不影响
	if target.has_method("armor_absorb"):
		var armored: float = target.armor_absorb(amount)
		if armored <= 0.0:
			if pierce <= 0.0:
				# 整份被甲吃了：按挨打前的血量封顶记抗伤，这一发算打空
				target.dmg_absorbed = _q(target.dmg_absorbed + minf(raw, target.hp))
				return false
			# 穿透：整份挡掉按 100% 免伤对待，只吃 pierce 那一份
			amount = _q(raw * pierce)
			if amount <= 0.0:
				target.dmg_absorbed = _q(target.dmg_absorbed + minf(raw, target.hp))
				return false
		else:
			amount = armored

	# ── 挨打额度（光之女皇球开太阳舞时：整段演出最多吃 10 点）。
	#   放在减伤【之前】：额度按「本该打多少」扣，后面的减伤再在这上面打折。
	#   有额度的球自己实现 damage_cap()，默认实现原样放行 —— 别的球一行都不用改。
	if target.has_method("damage_cap"):
		var cap_in: float = amount
		var capped: float = target.damage_cap(amount)
		if capped < amount:
			amount = maxf(capped, 0.0)
			# 整份挡掉：等效抗伤照记（跟无敌期挨打一个口径），这一发算打空
			if amount <= 0.0:
				if pierce <= 0.0:
					target.dmg_absorbed = _q(target.dmg_absorbed + minf(raw, target.hp))
					return false
				# 穿透：额度归零按 100% 免伤对待，只吃 pierce 那一份
				amount = _q(cap_in * pierce)
				if amount <= 0.0:
					target.dmg_absorbed = _q(target.dmg_absorbed + minf(raw, target.hp))
					return false

	# 减伤打折（钢卷会随对局时间越来越抗揍）
	var mult: float = target.damage_mult()
	if mult < 1.0:
		if pierce > 0.0:
			# 有效免伤 = (1 - mult) × (1 - pierce)
			mult = 1.0 - (1.0 - clampf(mult, 0.0, 1.0)) * (1.0 - pierce)
		amount = _q(amount * clampf(mult, 0.0, 1.0))
		# 打折后别被四舍五入抹成 0。⚠ 兜底值跟着精度走：
		# 还是 0.1 的话，连击衰减削到 0.1 档的那一下又会被整份抬回去，
		# 减伤对它的作用等于白算——这正是当初要提精度的原因
		if amount <= 0.0:
			amount = 0.01
	if amount <= 0.0:
		return false

	# ── 等效抗伤：按【挨打前还剩多少血】封顶。
	#   满血 100 挨一记原始 150 的（免伤吃掉 50、自己扣 100 死了）→ 记 150；
	#   残血 5 挨同一记 → 只记 5，不然被一刀秒能刷出虚高的抗伤
	var hp_before: float = target.hp
	target.dmg_absorbed = _q(target.dmg_absorbed + minf(raw, hp_before))

	target.dmg_taken = _q(target.dmg_taken + amount)
	target.hits_taken += 1
	if source != null:
		source.dmg_dealt = _q(source.dmg_dealt + amount)
		source.dmg_raw_dealt = _q(source.dmg_raw_dealt + raw)
		source.hits_dealt += 1
		_record_dps(source, amount)

	# ── 血量下限：有的球在特定状态下「这一下打不死」（光之女皇球白光放太阳舞
	#   期间最低只到 0.1）。默认 0.0 = 照常会死，别的球一行都不用改。
	#   ⚠ 放在扣血这一刻才算得准：前面额度/减伤/四舍五入都可能把这个数改来改去。
	var hp_floor: float = 0.0
	if target.has_method("hp_floor"):
		hp_floor = maxf(target.hp_floor(), 0.0)
	target.hp = _q(maxf(hp_floor, maxf(0.0, target.hp - amount)))
	target.flash = 1.0
	# 受击音效（纯反馈）：小伤害=轻命中，大伤害=重击；DOT 跳伤不响（否则铺底会糊成一片）
	if kind != "dot":
		var _sd: float = hp_before - target.hp
		if _sd >= 9.0:
			sfx_pick(["hit_heavy_a", "hit_heavy_b"], -4.0, 0.04, 55)
		elif _sd > 0.0:
			sfx_pick(["hit_light_a", "hit_light_b", "hit_light_c"], -7.0, 0.08, 55)

	# ── 持续伤害（灼烧 / 火路 / 奇点磨血）不参与残影血条。
	#   用户 2026-11-15：「持续伤害，如现在的灼烧，不影响结算残影血条，
	#   不然的话和塔露拉焰苇球打基本上残影消失不了」。
	#   做法：DOT 掉掉的那一截让残影【同步下削】（残影长度不变），
	#        同时把「上一帧真血」一起改掉 —— _update_ghost 就看不出这一帧掉过血，
	#        停伤计时继续走，残影不会被 DOT 一直按在原地
	if kind == "dot" and _ghost.has(target):
		var grec: Dictionary = _ghost[target]
		grec["g"] = maxf(target.hp, float(grec["g"]) - maxf(0.0, hp_before - target.hp))
		grec["hp"] = target.hp
		_ghost[target] = grec

	# ── 挨打通知：扣血已经落地，回头告诉挨打的那一方一声（默认什么都不做）。
	#   东皇球靠它把挨到的伤害一比一压给被自己压制的敌人。
	#   ⚠ 必须排在死亡判定【之前】：这一下把人打死，转嫁也得照样落地
	if target.has_method("on_damage_taken"):
		target.on_damage_taken(amount, source)

	# 伤害飘字：≥0.1 照常一下一个；<0.1 的碎伤害攒到 0.1 才冒（见 _dmg_float_push）
	_dmg_float_push(target, amount)

	if target.hp <= 0.0:
		# ⚠ 亡语接管：大圣这类球在这一下拦住自己的死亡 ——
		#   本体死了但【不结算】（不进死亡顺序、不记人头），
		#   改成变出毛猴，等毛猴全灭了再回来调 _finish_death() 正式结算。
		#   返回 true = 这一下它接管了，main 什么都不用做。
		if target.on_lethal():
			return true
		_finish_death(target, source)
	return true


# 正式结算一颗球的死亡：死亡顺位 + 人头归属都在这里。
# ⚠ 亡语球走的是【延迟结算】：本体当场接管了死亡，
#   等分身全灭了再回来调这个函数补上正式死亡。
func _finish_death(b, source) -> void:
	if b.death_order > 0:
		return          # 已经结算过了，别重复记
	b.alive = false
	b.pending_death = false
	# ⚠ 毛猴（大圣亡语生出来的分身）不算参赛者：
	#   不进死亡顺位、不占顺位编号、也不给任何人记人头。
	#   打死毛猴只是把大圣的亡语推进了一步，等毛猴全灭才由大圣本体正式结算。
	if b.is_minion:
		var m = b.minion_master
		if m != null and m.has_method("on_minion_died"):
			m.on_minion_died(b, source)
		return
	# 阵亡音效（纯反馈）：专属阵亡曲照旧播，这个只是通用的那一下
	sfx_pick(["ball_death_a", "ball_death_b"], -2.0, 0.03, 40)
	# 死亡顺位：本局第几个倒下的。活到最后的没有这一步，靠 alive 判断
	b.death_order = death_count + 1
	death_count += 1
	# 人头算在最后一击头上。因为上面已经挡掉「不 alive 的目标」，
	# 一个球只会走到这里一次，不会重复记人头
	if source != null and source != b:
		source.kills += 1
	# 专属阵亡曲（目前只有曼巴球登记，见 mamba.gd 的 death_music）。
	# ⚠ 放在毛猴那句 return 之后：毛猴不算参赛者，它死了不该放任何人的人物曲
	if b.has_method("death_music"):
		var dm: String = b.death_music()
		if dm != "":
			play_music(dm)


# 秒伤统计：把最近 1 秒里打出的伤害加起来，记历史最高。
# ⚠ 用滑动窗口而不是「每秒结算一次再比」：后者会随着帧率/节拍把峰值切碎，
#   一波连击常常横跨两个整秒，按整秒切就永远量不到真实峰值
func _record_dps(b, amount: float) -> void:
	var log: Array = b.dps_log
	log.append([game_time, amount])
	# 清掉超过 1 秒的旧记录。从头 pop，剩下的都是新的
	while log.size() > 0 and game_time - float(log[0][0]) > 1.0:
		log.pop_front()
	var sum := 0.0
	for e in log:
		sum += float(e[1])
	if sum > b.dps_peak:
		b.dps_peak = _q(sum)


# 每帧算一次「最大与敌血量差距」。
# 口径：我的血 − 场上【血最多的那个对手】的血，取全程最大值。
# 有符号：一直被别人压着打，这里就是负数（用户明确不要绝对值）。
# 只跟活着的比——死球的血是 0，拿它比会白送一个巨大的「领先」
func _update_hp_gap() -> void:
	var live: Array = []
	for b in balls:
		# ⚠ 毛猴不算：它们只有 5 点血，混进来会把「血最多的对手」算成毛猴
		if b.is_minion:
			continue
		if b.alive:
			live.append(b)
	if live.size() < 2:
		return
	for b in live:
		var top: float = -INF       # 对手里血最多的
		for o in live:
			if o == b:
				continue
			if o.hp > top:
				top = o.hp
		if not is_finite(top):
			continue
		var gap: float = b.hp - top
		if gap > b.hp_max_gap:
			b.hp_max_gap = gap

	# 单挑（两个球）另外记一份【血量百分比】的极值，个人赛 r₁ 的翻盘系数 B 要用。
	# 绝对值没法比——两个球血量上限可能差很多，只有百分比才是「谁占上风」
	var pl_gap := players()
	if pl_gap.size() == 2:
		var a = pl_gap[0]
		var c = pl_gap[1]
		if a.alive and c.alive:
			var ap: float = clampf(float(a.hp) / maxf(float(a.max_hp), 1.0), 0.0, 1.0)
			var cp: float = clampf(float(c.hp) / maxf(float(c.max_hp), 1.0), 0.0, 1.0)
			if cp - ap > a.pct_behind_max:
				a.pct_behind_max = cp - ap
			if ap - cp > a.pct_lead_max:
				a.pct_lead_max = ap - cp
			if ap - cp > c.pct_behind_max:
				c.pct_behind_max = ap - cp
			if cp - ap > c.pct_lead_max:
				c.pct_lead_max = cp - ap


# ═══════════════════════════════════════════════════════════════
#  绘制
#  窄屏（9:16，录视频用）：场地 + 底部血条，和以前完全一样
#  宽屏（全屏）：场地放大铺满左边，右边竖排数据卡
# ═══════════════════════════════════════════════════════════════

const BG_COLOR := Color("#0b1014")
const BG_TOP := Color("#121b23")     # 背景渐变：左上
const BG_MID := Color("#0c1218")     # 背景渐变：中段
const BG_BOT := Color("#070a0d")     # 背景渐变：右下
const FLOOR_COLOR := Color("#151a1d")
const GRID_COLOR := Color(1, 1, 1, 0.062)
const SETUP_DIM := Color(0.02, 0.025, 0.035, 0.30)   # 名单/参数页压在背景上的暗层

const HUD_MIN_SIDE := 520.0    # 宽度超过 VIEW_SIZE.x + 这个值就走宽屏布局
const SIDE_PANEL_W := 760.0    # 右侧数据栏宽


# 整屏背景：底色 + 场地周围一圈柔光，避免边角空成死黑
# ⚠ 整屏那层 64px 底格已经删了：网格质感现在只由场地内的两级网格负责，
#   背景再铺一层等于两套格子各走各的节奏，边角还是一片碎线。底色留纯色更干净。
func _draw_background() -> void:
	# ① 三段渐变：32 条横向色带。比纯色多一层空间感，且任何尺寸都不会出接缝
	var bands := 32
	var hh := view_size.y
	var band_h := ceilf(hh / float(bands)) + 1.0
	for i in bands:
		var t0 := float(i) / float(bands)
		draw_rect(Rect2(0.0, floorf(hh * t0), view_size.x, band_h),
				UIS.grad3(t0, BG_TOP, BG_MID, BG_BOT))

	# ② 测距网格：每 4 格一条主线。只在空白处露出来，被面板盖住的部分自然不见
	var step: float = 96.0 if view_size.x > 1400.0 else 64.0
	var minor := Color(1, 1, 1, 0.030)
	var major := Color(1, 1, 1, 0.060)
	var n := 0
	var x := 0.0
	while x <= view_size.x + 1.0:
		draw_line(Vector2(x, 0), Vector2(x, view_size.y), major if n % 4 == 0 else minor, 1.0)
		x += step
		n += 1
	n = 0
	var y := 0.0
	while y <= view_size.y + 1.0:
		draw_line(Vector2(0, y), Vector2(view_size.x, y), major if n % 4 == 0 else minor, 1.0)
		y += step
		n += 1

	# ③ 偏心光晕：1~2 个，永远不放正中（正中光晕 = 廉价径向渐变按钮既视感）
	_halo(Vector2(view_size.x * 0.16, view_size.y * 0.08), view_size.x * 0.82)
	_halo(Vector2(view_size.x * 0.96, view_size.y * 0.90), view_size.x * 0.52)

	# ④ 暗角
	if _vig_tex != null:
		draw_texture_rect(_vig_tex, Rect2(Vector2.ZERO, view_size), false)


# 一层极淡的径向光：由外向内一圈圈叠，越靠中心越亮
func _halo(c: Vector2, r: float) -> void:
	var steps := 18
	for i in range(steps, 0, -1):
		var t := float(i) / float(steps)          # 1 = 最外圈
		var col: Color = Color("#4fd0e6").lerp(Color("#d8f04a"), 1.0 - t)
		var a := 0.006 + 0.030 * (1.0 - t)
		draw_circle(c, r * t, Color(col.r, col.g, col.b, a))


func _draw() -> void:
	if not (dbg_mute & MUTE_BG):
		_draw_background()

	if state == "setup":
		# 名单/参数页：整屏再压一层暗，保证文字清楚（背景已无底格，靠这层把页面沉下去）
		draw_rect(Rect2(Vector2.ZERO, view_size), SETUP_DIM)
		# 顶部状态线：3px 荧光 + 下面一条 hairline。
		# ⚠ 旧版是 14px 整条荧光，那是「大面积荧光填充」，规范里禁掉了
		draw_rect(Rect2(0.0, 0.0, view_size.x, 3.0), UIS.ACC)
		draw_rect(Rect2(0.0, 3.0, view_size.x, 1.0), Color(1, 1, 1, 0.10))
		return

	# 场地 / 球 / 剑 / 飘字 / 血条 统一按 world_zoom 缩放绘制
	draw_set_transform(world_off, 0.0, Vector2(world_zoom, world_zoom))
	_draw_world()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# ⚠ 必须在世界变换还原【之后】再画：署名用的是屏幕坐标，早一行就会被缩放带偏
	_draw_credit()
	_draw_side_bars()

	if wide:
		_draw_hud()

	if state == "over":
		var t: float = clampf(over_time / 0.4, 0.0, 1.0)
		draw_rect(arena_screen, Color(0.03, 0.03, 0.04, 0.7 * t))

		var word := (winner_name + " 胜") if winner_name != "" else "同归于尽"
		var fs2 := int(96.0 * world_zoom)
		var w2: float = font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x
		var p2: Vector2 = arena_screen.get_center() + Vector2(-w2 * 0.5, fs2 * 0.35)

		draw_string_outline(font, p2, word, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, 10, Color(0, 0, 0, 0.85 * t))
		draw_string(font, p2, word, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, Color(1, 1, 1, t))


# 场角致谢：哪个球写了 credit_text()，就把那行字挂在场地左下角。
#   为什么要有这个：三叉戟球的灵感来自别人的球，用户要求「进对局也能看到作者」，
#   而这类署名不适合塞进 HUD 面板（那是按钮区），挂场地角落最不挡事
func _draw_credit() -> void:
	var txt := ""
	for b in balls:
		if b.alive and b.has_method("credit_text"):
			var s: String = b.credit_text()
			if s != "":
				txt = s
				break
	if txt == "":
		return
	var fs: int = maxi(int(13.0 * world_zoom), 11)
	var p: Vector2 = arena_screen.position + Vector2(16.0, arena_screen.size.y - 14.0)
	draw_string_outline(font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4,
		Color(0.0, 0.0, 0.0, 0.5))
	draw_string(font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
		Color(0.88, 0.83, 0.64, 0.66))


# 一侧的血条颜色：队伍用队色，散人用球自己的颜色（跟右侧球卡顶条同一口径）
func _side_color(s) -> Color:
	if _is_team_side(s):
		return team_color(int(s))
	if s != null:
		return s.color
	return Color("#6b6b75")


# 场地正下方的一对「双方血条」（2026-12-15 用户要求）：
#   实心 = 剩余血量，空心 = 已损失；不带任何文字 / 数字 / 刻度
#   · 左条贴场地左边（从右往左掉血），右条贴场地右边（从左往右掉血），镜像对称
#   · 场上恰好两方（两队 / 两颗散人）才画；三方以上不画，免得张冠李戴
#   · 屏幕坐标绘制（已还原世界变换），粗细随场地大小等比缩放
func _draw_side_bars() -> void:
	var sides: Array = []
	for b in players():
		var key = b.team if b.team != 0 else b
		if not sides.has(key):
			sides.append(key)
	if sides.size() != 2:
		return
	var side_px: float = arena_screen.size.x
	var k: float = side_px / 820.0
	var h: float = clampf(round(SIDE_BAR_H * k), 8.0, 30.0)
	var gap: float = clampf(round(SIDE_BAR_GAP * k), 6.0, 22.0)
	var frame_ext: float = side_px * (WALL_RATIO + WALL_SHADOW_RATIO)
	var mid_gap: float = clampf(round(28.0 * k), 10.0, 40.0)
	var bw: float = floor((side_px - mid_gap) * 0.5)
	var y: float = floor(arena_screen.end.y + frame_ext + gap)
	for i in 2:
		var s = sides[i]
		var x: float = arena_screen.position.x if i == 0 else arena_screen.end.x - bw
		_draw_side_bar(Rect2(x, y, bw, h), _side_ratio(s), _side_color(s), i == 1)


# 单条血条：深色空槽 + 亮色实心 + 顶缘高光 / 底缘压暗 + 血量尽头 2px 亮帽 + 最后压一圈细描边
func _draw_side_bar(rc: Rect2, ratio: float, col: Color, from_right: bool) -> void:
	# 空槽（已损失）
	draw_rect(rc, Color(0.045, 0.065, 0.085, 0.90))
	draw_rect(Rect2(rc.position, Vector2(rc.size.x, 1.0)), Color(0.0, 0.0, 0.0, 0.45))
	# 实心（剩余血量）
	var r: float = clampf(ratio, 0.0, 1.0)
	if r > 0.0:
		var fw: float = rc.size.x if r >= 1.0 else maxf(1.0, floor(rc.size.x * r))
		var fx: float = rc.end.x - fw if from_right else rc.position.x
		var fr := Rect2(fx, rc.position.y, fw, rc.size.y)
		draw_rect(fr, col)
		draw_rect(Rect2(fr.position, Vector2(fw, 1.0)), Color(1, 1, 1, 0.24))
		draw_rect(Rect2(fr.position.x, fr.end.y - 1.0, fw, 1.0), Color(0, 0, 0, 0.22))
		# 血量尽头的亮帽：2px，扫一眼就知道现在剩到哪儿
		var cap_w: float = minf(fw, 2.0)
		var cap_x: float = fr.position.x if from_right else fr.end.x - cap_w
		draw_rect(Rect2(cap_x, fr.position.y, cap_w, fr.size.y), col.lightened(0.50))
	# 描边最后画：压住实心边沿，一圈细线才不断
	draw_rect(rc, Color(1.0, 1.0, 1.0, 0.12), false, 1.0)


# 世界坐标（设计尺寸）下的一切
# 整个球场的世界变换。
# draw_set_transform 是「改画布状态」，不是「压栈」——球的绘制代码里只要动过它
# 又没改回原样，后面画的所有球、血条、飘字都会按 1:1 掉到场地外面去（真实踩过的坑）。
# 所以每画完一个球就重申一遍，几次函数调用的代价，换这类 bug 不再复发
func _world_xform() -> void:
	draw_set_transform(world_off, 0.0, Vector2(world_zoom, world_zoom))


# ═══════════════════════════════════════════════════════════════
#  场地：整局游戏的门面
#  · 底图（渐变，一次性烘成贴图）→ 两级网格 → 中圈 → 墙根内阴影
#    → 多层边框 → 四角角标 → 四边中点刻度
#  ⚠ 纯绘制，绝不碰 ARENA 本身，判定范围一个像素都不改
#  ⚠ 所有尺寸按 u = side/820 等比走：换大场地（1400/2000）时线宽、角标
#    一起放大，否则大场地上一圈 3px 细线会细得像没画
#  ⚠ 地面渐变【必须】烘成贴图，不能靠叠几十条半透明条带凑 ——
#    条带每一档的 alpha 差一眼就看得出来，铺在地上就是一道道横纹
#    （2026-10-31 第一版就是这么翻车的）
# ═══════════════════════════════════════════════════════════════
const ARENA_FLOOR_A := Color("#16233a")   # 地面左上（偏蓝灰，受光）
const ARENA_FLOOR_B := Color("#0b1421")   # 地面中段（最暗）
const ARENA_FLOOR_C := Color("#101c2e")   # 地面右下（回一点蓝）
const ARENA_WALL_HI := Color("#3d5169")   # 墙左上受光
const ARENA_WALL_MID := Color("#1b2530")
const ARENA_WALL_LO := Color("#070b12")   # 墙右下背光
const ARENA_ACCENT := Color("#d8f04a")    # C 版主荧光：准星 / 刻度 / 霓虹内边
const ARENA_RIM := Color("#b9e1ff")       # 内壁亮边

# 墙厚 / 外投影 / 圆角全都按「场地边」的比例走：
# 换场地（560 / 820 / 1400 / 自定义）时比例不变，贴图只用烘一次
const WALL_RATIO := 26.0 / 820.0
const WALL_SHADOW_RATIO := 26.0 / 820.0
const WALL_CORNER_RATIO := 30.0 / 820.0

# 场地正下方「双方血条」（2026-12-15 用户要求）：粗细 / 与场地外框的间距
#   ⚠ 都按 820 场地边长设计的像素，换场地大小等比缩放（见 _draw_side_bars）
#   2026-12-17 用户要求「血条宽一些」：12 → 20（上界 clamp 跟着放宽到 30）
const SIDE_BAR_H := 20.0
const SIDE_BAR_GAP := 14.0

var _floor_tex: Texture2D = null
var _wall_tex: Texture2D = null
var _vig_tex: Texture2D = null


static func _mix3(a: Color, b: Color, c: Color, t: float) -> Color:
	var k: float = clampf(t, 0.0, 1.0)
	if k < 0.5:
		return a.lerp(b, k * 2.0)
	return b.lerp(c, (k - 0.5) * 2.0)


# 场地地面：一张 384² 的贴图，一次性烘好。
#   = 对角渐变 + 中心青色环境光 + 左右侧向渐隐 + 贴边阴影 + 角落暗角
#     + 颗粒噪点 + 发丝划痕（参考素材那层「被踩过」的金属地面）
# ⚠ 这些一律不能靠叠半透明条带来凑：条带每一档 alpha 差一眼能看出来，
#   在暗色地面上就是一道道横纹（2026-10-31 踩过）
func _make_floor_tex() -> void:
	var n := 384
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var fm := float(n - 1)
	var cc := fm * 0.5
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261109
	for y in n:
		var ty := float(y) / fm
		for x in n:
			var tx := float(x) / fm
			# ① 对角渐变：左上偏亮 → 中间最深 → 右下回一点蓝
			var col: Color = _mix3(ARENA_FLOOR_A, ARENA_FLOOR_B, ARENA_FLOOR_C,
				(tx + ty) * 0.5)

			# ② 中心环境光：一团青色，正圆衰减（别用切比雪夫，会出方角）
			var dx: float = (float(x) - cc) / cc
			var dy: float = (float(y) - cc) / cc
			var d: float = sqrt(dx * dx + dy * dy) * 0.70710678
			var amb: float = clampf(1.0 - d * 1.25, 0.0, 1.0)
			amb = pow(amb, 2.4) * 0.24
			col = Color(
				clampf(col.r + ARENA_ACCENT.r * amb, 0.0, 1.0),
				clampf(col.g + ARENA_ACCENT.g * amb, 0.0, 1.0),
				clampf(col.b + ARENA_ACCENT.b * amb, 0.0, 1.0), 1.0)

			# ③ 侧向渐隐：左右各压一道，地面才不会均匀发灰
			var side: float = absf(tx - 0.5) * 2.0
			col = col.darkened(0.26 * pow(side, 3.0))

			# ④ 贴边阴影：挨着墙根那一圈压暗（参考素材里那圈内壁凹槽）
			var edge: float = minf(minf(tx, 1.0 - tx), minf(ty, 1.0 - ty))
			var ek: float = clampf(1.0 - edge / 0.05, 0.0, 1.0)
			col = col.darkened(0.46 * pow(ek, 1.5))

			# ⑤ 角落暗角
			col = col.darkened(0.22 * pow(clampf(d, 0.0, 1.0), 2.4))

			# ⑥ 颗粒：±0.6% 的亮度抖动，近看才有，远看是一片匀净
			var g: float = (rng.randf() - 0.5) * 0.012
			col = Color(clampf(col.r + g, 0.0, 1.0), clampf(col.g + g, 0.0, 1.0),
				clampf(col.b + g, 0.0, 1.0), 1.0)
			img.set_pixel(x, y, col)

	# ⑦ 发丝划痕：浅色（反光）和深色（刻痕）各占一半
	for _i in 300:
		var x1 := rng.randf() * float(n)
		var y1 := rng.randf() * float(n)
		var ang := (rng.randf() - 0.5) * 0.7 + (0.9 if rng.randf() < 0.3 else 0.0)
		var ln := int(4.0 + rng.randf() * 26.0)
		var light := rng.randf() < 0.45
		var a: float = (0.03 + rng.randf() * 0.09) if light else (0.05 + rng.randf() * 0.13)
		var tgt := Color(0.78, 0.90, 1.0) if light else Color(0.0, 0.0, 0.0)
		var cdx: float = cos(ang)
		var cdy: float = sin(ang)
		for k in ln:
			var px := int(x1 + cdx * float(k))
			var py := int(y1 + cdy * float(k))
			if px < 0 or py < 0 or px >= n or py >= n:
				continue
			var old := img.get_pixel(px, py)
			img.set_pixel(px, py, Color(
				lerpf(old.r, tgt.r, a), lerpf(old.g, tgt.g, a),
				lerpf(old.b, tgt.b, a), 1.0))

	_floor_tex = ImageTexture.create_from_image(img)


# 金属墙体：一张 512² 的贴图，覆盖「外投影 + 墙 + 场地」整块。
#   透明中心（场地位置）由地面贴图接管；外圈圆角以外的像素 alpha=0
#   = 对角渐变（左上受光 → 右下背光）+ 拉丝 + 内壁凹槽 + 外圈柔阴影
func _make_wall_tex() -> void:
	var n := 512
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var tot: float = WALL_RATIO + WALL_SHADOW_RATIO
	var outer: float = 1.0 + tot * 2.0                # 整块 / 场地边
	var m: float = WALL_SHADOW_RATIO / outer          # 纹理里的外投影内缩
	var w: float = WALL_RATIO / outer                 # 纹理里的墙厚
	var rad: float = WALL_CORNER_RATIO / outer        # 外圈圆角
	var inner0: float = m + w                         # 场地左上角
	var inner1: float = 1.0 - m - w
	var fm := float(n - 1)
	for y in n:
		var ty := float(y) / fm
		for x in n:
			var tx := float(x) / fm

			# 外圈圆角：算出到圆角矩形的有符号距离，>0 在框外
			var qx: float = absf(tx - 0.5) - (0.5 - rad)
			var qy: float = absf(ty - 0.5) - (0.5 - rad)
			var sd: float = Vector2(maxf(qx, 0.0), maxf(qy, 0.0)).length() - rad
			var aa: float = clampf(-sd * fm, 0.0, 1.0)   # 1px 抗锯齿

			if tx > inner0 and tx < inner1 and ty > inner0 and ty < inner1:
				img.set_pixel(x, y, Color(0, 0, 0, 0))    # 场地内部留给地面贴图
				continue

			# 对角渐变：四档，左上亮、右下暗
			var dg: float = clampf((tx + ty) * 0.5, 0.0, 1.0)
			var col: Color
			if dg < 0.24:
				col = ARENA_WALL_HI.lerp(ARENA_WALL_MID, dg / 0.24)
			else:
				col = ARENA_WALL_MID.lerp(ARENA_WALL_LO, (dg - 0.24) / 0.76)

			if sd <= 0.0:
				# 拉丝：很宽的斜向明暗带，只做 ±2% 起伏，细纹在拉伸后反而会闪
				var brush: float = sin((tx - ty) * 42.0 + 1.3) * 0.02
				col = Color(clampf(col.r + brush, 0.0, 1.0),
					clampf(col.g + brush, 0.0, 1.0), clampf(col.b + brush, 0.0, 1.0))
				# 内壁凹槽：贴着场地那一侧压暗，墙才有厚度
				if tx > inner0 and tx < inner1 or ty > inner0 and ty < inner1:
					var di: float = minf(minf(absf(tx - inner0), absf(tx - inner1)),
						minf(absf(ty - inner0), absf(ty - inner1)))
					col = col.darkened(0.34 * clampf(1.0 - di / (w * 0.75), 0.0, 1.0))
				# 靠场地那一侧再压一道，做出「墙把场地围住」的阴影
				var din: float = maxf(inner0 - tx, tx - inner1)
				din = maxf(din, maxf(inner0 - ty, ty - inner1))
				col = col.darkened(clampf((1.0 - din / w) * 0.22, 0.0, 1.0))
				img.set_pixel(x, y, Color(col.r, col.g, col.b, aa))
			else:
				# 外投影：从墙外沿往外迅速衰减
				var k: float = clampf(1.0 - sd / (m + 0.0001), 0.0, 1.0)
				img.set_pixel(x, y, Color(0, 0, 0, aa * 0.42 * pow(k, 2.2)))
	_wall_tex = ImageTexture.create_from_image(img)


# 整屏暗角：一张 256² 的径向 alpha，盖在背景上把四角压下去
func _make_vig_tex() -> void:
	var n := 256
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var cc := float(n - 1) * 0.5
	for y in n:
		for x in n:
			var dx: float = (float(x) - cc) / cc
			var dy: float = (float(y) - cc) / cc
			var d: float = clampf(sqrt(dx * dx + dy * dy) * 0.70710678, 0.0, 1.0)
			var a: float = clampf((d - 0.45) / 0.55, 0.0, 1.0)
			img.set_pixel(x, y, Color(0, 0, 0, 0.46 * pow(a, 1.7)))
	_vig_tex = ImageTexture.create_from_image(img)


func _draw_arena() -> void:
	var s: float = ARENA.size.x
	var u: float = s / 820.0
	var org: Vector2 = ARENA.position
	var c: Vector2 = ARENA.get_center()
	var wt: float = s * WALL_RATIO            # 墙厚
	var sh: float = s * WALL_SHADOW_RATIO     # 外投影厚度
	var ext: float = s + (wt + sh) * 2.0      # 墙体贴图覆盖的整块边长
	var acc := ARENA_ACCENT

	# ① 墙体：一张贴图打包「外投影 + 金属墙 + 圆角 + 内壁凹槽」
	#    ⚠ 画在 ARENA 外面，不占任何判定空间；场地判定范围一个像素都没动
	if _wall_tex != null:
		draw_texture_rect(_wall_tex,
			Rect2(org - Vector2(wt + sh, wt + sh), Vector2(ext, ext)), false)
	else:
		draw_rect(Rect2(org - Vector2(wt, wt), Vector2(s + wt * 2.0, s + wt * 2.0)),
			Color("#1a2431"))

	# ② 地面（渐变 + 中心青光 + 磨损 + 暗角，全是烘好的）
	if _floor_tex != null:
		draw_texture_rect(_floor_tex, ARENA, false)

	# ③ 四角螺栓：三层小圆叠出金属球面，墙才像一块块拧上去的
	var br: float = wt * 0.34
	for k in 4:
		var bp := Vector2(
			(org.x - wt * 0.5) if k % 2 == 0 else (ARENA.end.x + wt * 0.5),
			(org.y - wt * 0.5) if k < 2 else (ARENA.end.y + wt * 0.5))
		draw_circle(bp, br, Color(0.09, 0.13, 0.18, 0.95))
		draw_circle(bp - Vector2(br * 0.20, br * 0.24), br * 0.78,
			Color(0.40, 0.50, 0.60))
		draw_circle(bp - Vector2(br * 0.30, br * 0.34), br * 0.32,
			Color(0.84, 0.92, 1.0, 0.55))
		draw_arc(bp, br, 0.0, TAU, 20, Color(0, 0, 0, 0.55), 1.0 * u)

	# ④ 墙顶接缝：贴着墙中线一道暗缝，内侧再补一条极淡亮线
	draw_rect(ARENA.grow(wt * 0.5), Color(0, 0, 0, 0.40), false, 1.6 * u)
	draw_rect(ARENA.grow(wt * 0.5 - 1.4 * u), Color(0.68, 0.85, 1.0, 0.12), false, 1.0 * u)

	# ⑤ 中心构图：外虚线圈 → 主圈 + 72 刻度 → 内圈 + 24 刻度 → 短准星 → 中心核
	var r_main: float = s * 0.131
	var r_in: float = s * 0.051
	var r_dash: float = s * 0.187

	for i in 36:
		var a0: float = TAU * float(i) / 36.0
		draw_arc(c, r_dash, a0, a0 + TAU / 36.0 * 0.40, 3,
			Color(acc.r, acc.g, acc.b, 0.30), 1.6 * u)

	draw_arc(c, r_main, 0.0, TAU, 96, Color(acc.r, acc.g, acc.b, 0.40), 1.8 * u)
	var ticks := PackedVector2Array()
	for i in 72:
		var a: float = TAU * float(i) / 72.0
		var dir := Vector2(cos(a), sin(a))
		var out: float = (12.0 if i % 6 == 0 else 5.5) * u
		ticks.push_back(c + dir * r_main)
		ticks.push_back(c + dir * (r_main + out))
	draw_multiline(ticks, Color(acc.r, acc.g, acc.b, 0.34), 1.1 * u)

	draw_arc(c, r_in, 0.0, TAU, 64, Color(acc.r, acc.g, acc.b, 0.24), 1.3 * u)
	var ticks2 := PackedVector2Array()
	for i in 24:
		var a: float = TAU * float(i) / 24.0
		var dir := Vector2(cos(a), sin(a))
		ticks2.push_back(c + dir * r_in)
		ticks2.push_back(c + dir * (r_in + ((8.0 if i % 6 == 0 else 4.0) * u)))
	draw_multiline(ticks2, Color(acc.r, acc.g, acc.b, 0.20), 1.0 * u)

	# 短准星：只在内圈和外虚线之间伸出四段，不贯穿全场（贯穿就成了十字网格）
	var cross := Color(0.47, 0.73, 1.0, 0.42)
	for d4 in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		draw_line(c + d4 * r_main, c + d4 * r_dash, cross, 1.5 * u)

	# 中心核：一颗亮点 + 一圈小环
	draw_circle(c, 5.0 * u, Color(0.59, 0.84, 1.0, 0.80))
	draw_arc(c, 14.0 * u, 0.0, TAU, 32, Color(0.59, 0.84, 1.0, 0.45), 1.0 * u)

	# 训练同心环：0.30 那圈正好是开局站位环，给亮一点；另两圈更淡，只当空间参照
	var rr: float = 0.30
	for k in 3:
		var rad: float = s * rr
		var al: float = 0.085 if k == 0 else 0.055
		draw_arc(c, rad, 0.0, TAU, 96, Color(acc.r, acc.g, acc.b, al), 1.0 * u)
		# 每圈四个方位点
		for i in 4:
			var a: float = TAU * float(i) / 4.0
			draw_circle(c + Vector2(cos(a), sin(a)) * rad, 1.8 * u,
				Color(acc.r, acc.g, acc.b, 0.20))
		rr += 0.08

	# 四角内向小三角：给四个角一点方向感
	for k in 4:
		var sx: float = 1.0 if k % 2 == 0 else -1.0
		var sy: float = 1.0 if k < 2 else -1.0
		var px: float = org.x if sx > 0 else ARENA.end.x
		var py: float = org.y if sy > 0 else ARENA.end.y
		px += sx * 58.0 * u
		py += sy * 58.0 * u
		draw_colored_polygon(PackedVector2Array([
			Vector2(px, py),
			Vector2(px - sx * 22.0 * u, py),
			Vector2(px, py - sy * 22.0 * u)]), Color(0.47, 0.73, 1.0, 0.12))

	# ⑥ 内壁刻度尺（2026-12-15 用户：「把像尺子的刻度一样的给删了」→ 整块删除，不留）

	# ⑦ 四角角标：L 形亮角 + 内侧小方点
	var m2: float = 30.0 * u
	var ccb := Color(0.47, 0.73, 1.0, 0.45)
	for k in 4:
		var sx: float = 1.0 if k % 2 == 0 else -1.0
		var sy: float = 1.0 if k < 2 else -1.0
		var px: float = org.x if sx > 0 else ARENA.end.x
		var py: float = org.y if sy > 0 else ARENA.end.y
		draw_line(Vector2(px + sx * m2, py), Vector2(px, py), ccb, 2.2 * u)
		draw_line(Vector2(px, py), Vector2(px, py + sy * m2), ccb, 2.2 * u)
		draw_circle(Vector2(px + sx * 12.0 * u, py + sy * 12.0 * u), 2.4 * u,
			Color(0.47, 0.73, 1.0, 0.28))

	# ⑧ 内壁霓虹亮边：由宽到窄三层，才像「发光」，单画一条就是死线
	draw_rect(ARENA.grow(-3.5 * u), Color(acc.r, acc.g, acc.b, 0.055), false, 7.0 * u)
	draw_rect(ARENA.grow(-1.5 * u), Color(acc.r, acc.g, acc.b, 0.12), false, 3.0 * u)
	draw_rect(ARENA, Color(0.55, 0.82, 1.0, 0.30), false, 1.3 * u)


func _draw_world() -> void:
	_draw_arena()
	mimic.redraw()

	# 激光柱之类要先铺在球体下面，否则会把别的球糊住
	# ⚠ 这里原来每画完一个球就 _world_xform() 一遍，10 个球就是 10 次 draw_set_transform。
	#   每次都会往绘制命令里插一条变换指令，把前后图元切成两批——白白多出一堆 draw call。
	#   所以整段画完再重申一次就够。
	# ⚠ 2026-10-31：激光球改用贴图光柱之后，它在自己的 _draw_beam 里会
	#   draw_set_transform 两次（旋转 + 缩放），画完必须自己还原成世界变换
	#   （cannon.gd `_restore_xform`）。这条循环末尾的 _world_xform() 只是兜底，
	#   别指望它 —— 同一个 ci 里排在激光球后面的球会先吃到那个没还原的变换。
	if not (dbg_mute & MUTE_UNDER):
		for b in balls:
			if b.alive:
				b.draw_under(self, font)
		_world_xform()
		mimic.draw_needles(self)

	# 先画球体。自带外形的球（耄耋球贴了猫脸）整段跳过，由它的 draw_extra 全权负责
	for b in balls:
		if not b.alive:
			continue
		if b.captured_by != null:
			continue   # 被雪球卷住：本体不在这画，雪球在自己图层里画它的虚像（雪球盖在上面）
		if dbg_mute & MUTE_BODY:
			continue
		if b.has_custom_body() or mimic.forms.has(b):
			continue
		var r: float = b.radius
		# 个别球可给「只偏绘制、不动 pos」的偏移（如钢铁侠球蓄满 100 时震一下；没这方法的球完全不受影响）
		var bp_body: Vector2 = b.pos
		if b.has_method("body_draw_offset"):
			bp_body += b.body_draw_offset()
		draw_circle(bp_body, r, b.color)
		draw_arc(bp_body, r - 1.5, 0.0, TAU, 48, Color(0, 0, 0, 0.28), 3.0)
		draw_circle(bp_body + Vector2(-r * 0.32, -r * 0.34), r * 0.3, Color(1, 1, 1, 0.10))
		if b.flash > 0.02:
			draw_circle(bp_body, r, Color(1, 1, 1, b.flash * 0.3))

	if not (dbg_mute & MUTE_BODY):
		for prop in contact_props:
			prop.draw(self)

	# 队伍标记：套一圈队色光环，右上角再挂一个小队徽写队号。
	# 没队伍的球（0）什么都不画，保持原来的样子。
	# ⚠ 用 is_gone()：大圣亡语期间本体不画，光环/队徽也不能浮在空气上
	for b in balls:
		if b.is_gone() or b.team == 0 or b.captured_by != null:
			continue
		if dbg_mute & MUTE_BODY:
			continue
		var tc: Color = team_color(b.team)
		var tr: float = b.radius + 9.0
		draw_arc(b.pos, tr, 0.0, TAU, 48, Color(tc, 0.28), 8.0)
		draw_arc(b.pos, tr, 0.0, TAU, 48, Color(tc, 0.85), 2.5)

		var bp: Vector2 = b.pos + Vector2(b.radius * 0.74, -b.radius * 0.74)
		var br: float = clampf(b.radius * 0.24, 13.0, 34.0)
		draw_circle(bp, br, Color(tc, 0.95))
		draw_arc(bp, br, 0.0, TAU, 24, Color(0, 0, 0, 0.45), 2.5)
		var num := str(b.team)
		# ⚠ 量化到偶数：字号每多一种，动态字体图集就多一份字形。
		#   队伍数字只有 1~4 几个值，但字号是连算出来的，不量化就会出十几种
		var nfs: int = int(clampf(br * 1.45, 14.0, 38.0))
		nfs -= nfs % 2
		var nw: float = font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, nfs).x
		draw_string(font, bp + Vector2(-nw * 0.5, nfs * 0.36), num,
			HORIZONTAL_ALIGNMENT_LEFT, -1, nfs, Color(0.06, 0.06, 0.08))

	# 肉鸽模式：给玩家那颗球套一圈荧光虚线环 + 一支指向鼠标的短箭头
	#   ⚠ 不给标记根本分不清哪颗是自己开的。
	#   ⚠ 环用三段弧而不是整圈：上面那圈队伍光环也是整圈的，两个整圈会糊成一坨
	#   ⚠ 普通混合不是加性 —— 这里不叠光，只用 0.8 的实色线，不会饱和成死白
	if rogue_mode and rogue_player != null and is_instance_valid(rogue_player) \
			and rogue_player.alive and not rogue_player.is_gone():
		var pr: float = rogue_player.radius + 26.0
		var spin: float = game_time * 1.2
		for k in 3:
			var a0: float = spin + TAU * float(k) / 3.0
			draw_arc(rogue_player.pos, pr, a0, a0 + 0.62, 20, Color(UIS.ACC, 0.80), 3.0)
		var dv: Vector2 = rogue_player.vel.normalized()
		if dv.length() > 0.5:
			var tail: Vector2 = rogue_player.pos + dv * (pr + 6.0)
			var tip: Vector2 = rogue_player.pos + dv * (pr + 52.0)
			draw_line(tail, tip, Color(UIS.ACC, 0.65), 3.0)
			draw_line(tip, tip - dv.rotated(0.55) * 14.0, Color(UIS.ACC, 0.65), 3.0)
			draw_line(tip, tip - dv.rotated(-0.55) * 14.0, Color(UIS.ACC, 0.65), 3.0)

	# 再画各自的额外部件（剑之类），盖在球上面
	for b in balls:
		if not b.alive:
			continue
		if b.captured_by != null:
			continue   # 被卷的球不画自己的外观/部件（虚像由雪球的 draw_extra 画在雪球内部、雪球之下）
		if dbg_mute & MUTE_EXTRA or mimic.forms.has(b):
			continue
		b.draw_extra(self, font)
	_world_xform()

	# 再画「必须压在所有球身上」的技能特效（弹幕、飞行道具这类）。
	#   ⚠ 各球默认没有 draw_overlay，不实现就完全不受影响。
	#   ⚠ 为什么不能塞进上面那个 draw_extra 循环：那里是「画一个球、顺手画它的
	#     特效」，排在后面的球的球体照样会盖住前面球画的东西 —— 精灵球的弩箭
	#     飞到敌人身上就被那颗敌球盖掉半截，「一变二」全被吃掉。
	for b in balls:
		if not b.alive:
			continue
		if dbg_mute & MUTE_EXTRA:
			continue
		if b.has_method("draw_overlay"):
			b.draw_overlay(self, font)
	_world_xform()
	if not dbg_mute & MUTE_EXTRA:
		mimic.draw_impacts(self)

	# 次数护盾：谁身上套着盾就画谁的。
	#   ⚠ 走基类统一画（ball_base.draw_shield），因为宇宙球会把盾【套给队友】，
	#     队友是别的球的脚本，不可能在各自文件里各画一遍。
	#   ⚠ 画在球体和队伍标记之后：护盾是最外面那一圈，但队伍标记更外。
	for b in balls:
		if b.is_gone() or not b.shield_up() or b.captured_by != null:
			continue
		if dbg_mute & MUTE_EXTRA:
			continue
		b.draw_shield(self)
	_world_xform()

	# 被音符波夹住的球：套一圈紫环，一眼看得出它被定在那儿了
	for b in balls:
		if b.is_gone() or b.stun_t <= 0.0 or b.captured_by != null:
			continue
		if dbg_mute & MUTE_EXTRA:
			continue
		var sr: float = b.radius + 11.0
		var pulse: float = 0.5 + 0.5 * sin(b.stun_t * 9.0)
		draw_arc(b.pos, sr, 0.0, TAU, 48, Color(0.72, 0.47, 1.0, 0.28 + 0.16 * pulse), 10.0)
		draw_arc(b.pos, sr, -PI * 0.5, -PI * 0.5 + TAU * 0.86, 48,
			Color(0.84, 0.66, 1.0, 0.95), 4.0)

	# 脆弱（强尼的手炮挂上来的）：球面上裂三道口子，琥珀色，从边上往圆心裂，带脉动。
	# ⚠ 别做成外圈 —— 队伍环(r+9) / 霜边(r+6) / 冰壳(r+10) / 禁锢(r+11) 已经把外面
	#   一圈占满了，再套一圈必然糊在一起（第一版放 r+7，直接被队环盖掉了）。
	#   裂纹画在球面【内侧】，跟那些环都不打架，而且"壳裂了"这个语义更正
	for b in balls:
		if b.is_gone() or not b.is_brittle() or b.captured_by != null:
			continue
		if dbg_mute & MUTE_EXTRA:
			continue
		var br3: float = b.radius
		var puls: float = 0.55 + 0.45 * (0.5 + 0.5 * sin(b.brittle_t * 8.0))
		# 球面蒙一层很淡的暖色，远处也能看出"这颗现在不对劲"
		draw_circle(b.pos, br3 * 0.98, Color(1.0, 0.50, 0.14, 0.09 + 0.09 * puls))
		for k in 3:
			var ba: float = TAU * float(k) / 3.0 + 0.7
			var bd := Vector2(cos(ba), sin(ba))
			var p0: Vector2 = b.pos + bd * (br3 * 0.98)
			var p1: Vector2 = b.pos + bd * (br3 * 0.42)
			var p2: Vector2 = p1 + bd.rotated(0.9) * br3 * 0.30
			# ⚠ 裂纹用【白热】不用琥珀：2 号队的队伍环本身就是橙的，
			#   琥珀色裂纹贴在橙环里等于隐身。白色在任何队色旁边都跳出来
			draw_line(p0, p1, Color(0.28, 0.10, 0.02, 0.62), 6.5)
			draw_line(p1, p2, Color(0.28, 0.10, 0.02, 0.60), 5.0)
			draw_line(p0, p1, Color(1.0, 0.96, 0.90, 0.96 * puls), 3.2)
			draw_line(p1, p2, Color(1.0, 0.90, 0.76, 0.88 * puls), 2.4)

	# 冰霜：被冻住的裹一层冰壳，被叠了减速层的结一圈霜边 + 冰刺
	for b in balls:
		if b.is_gone() or b.captured_by != null:
			continue
		if dbg_mute & MUTE_EXTRA:
			continue
		# 先画霜（层数/冰刺），再盖冰壳：冻住的时候两样都在，看不出层数会很难受
		if not b.slows.is_empty():
			_draw_frosted(b)
		if b.frozen_now():
			_draw_ice_shell(b)

	# 血量数字 + 名字
	# ⚠ 用 is_gone()：大圣亡语本体不画身子，但 alive 还是 true，
	#   继续用 alive 会有一个「0」和球名浮在空处
	for b in balls:
		if b.is_gone():
			continue
		if dbg_mute & MUTE_TEXT:
			continue
		var r2: float = b.radius
		var txt := _fmt_hp(b.hp)
		# ⚠ 字号量化到偶数档。每多一种字号，动态字体图集就多一份字形要光栅化，
		#   28 颗球各算各的会算出 28 种；取偶数后只剩十来种，肉眼看不出差别
		var fs: int = int(clampf(r2 * 0.72, 20.0, 64.0))
		fs -= fs % 2

		var w: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		# 带小数之后字变长了（96.5 比 96 多两位），小球上会戳出球外，超宽就缩字号。
		# ⚠ 一次换算到位，别 fs -= 1 逐级试：宽度基本跟字号成正比，等比一步就够。
		#   逐级试最多要量 50 次字宽，而且每降 1 号都可能撞出一个新字号档，
		#   又去撑大一次字体图集（掉帧的主因，见 FLOAT_SIZES 上面那段注释）
		if w > r2 * 1.55 and fs > 12:
			fs = maxi(12, int(float(fs) * (r2 * 1.55) / maxf(w, 0.001)))
			w = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var p: Vector2 = b.pos + Vector2(-w * 0.5, fs * 0.36)

		draw_string_outline(font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0, 0, 0, 0.72))
		draw_string(font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("#ffffff"))

		var ns := 26
		# 名字不变、字号固定 → 宽度查一次缓存就够，别每帧每颗球都重新排版
		var nw: float = _name_w.get(b.display_name, -1.0)
		if nw < 0.0:
			nw = font.get_string_size(b.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, ns).x
			_name_w[b.display_name] = nw
		var np: Vector2 = b.pos + Vector2(-nw * 0.5, r2 + 34)
		draw_string_outline(font, np, b.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, ns, 5, Color(0, 0, 0, 0.85))
		draw_string(font, np, b.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, ns, Color(0.78, 0.78, 0.82))

	for f in floats:
		if dbg_mute & MUTE_FLOAT:
			break
		var alpha: float = clampf(f.life / f.max * 1.5, 0.0, 1.0)
		var fs3: int = int(f.get("size", 40))
		# 字大一点看得清，所以给个描边，叠在一起也不至于糊成一团
		draw_string_outline(font, f.pos, f.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs3, 6,
			Color(0.06, 0.02, 0.03, 0.55 * alpha))
		# 颜色可以自选：回血飘字要绿，缺省还是伤害那种红
		var fc: Color = f.get("col", Color(0.94, 0.26, 0.28))
		fc.a *= alpha
		draw_string(font, f.pos, f.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs3, fc)

	# 底部血条只在窄屏画，宽屏的血量在右边卡片里；结算时让位给数据表
	if not wide and state != "over":
		_draw_bars()


# 被冻住：裹一层六边冰壳，带裂纹和挂下来的冰锥
func _draw_ice_shell(b) -> void:
	var r: float = b.radius
	var t: float = float(b.freeze_t)

	# 冰壳本体：半透明蓝白，套在球外面一圈
	var pts := PackedVector2Array()
	for i in 6:
		var a: float = TAU * float(i) / 6.0 - PI * 0.5
		pts.append(b.pos + Vector2(cos(a), sin(a)) * (r + 10.0))
	draw_colored_polygon(pts, Color(0.72, 0.90, 1.0, 0.26))
	draw_polyline(pts, Color(0.86, 0.96, 1.0, 0.85), 3.0, true)

	# 壳上的裂纹
	for i in 6:
		var a: float = TAU * float(i) / 6.0 - PI * 0.5 + 0.52
		var d := Vector2(cos(a), sin(a))
		var p0: Vector2 = b.pos + d * (r + 9.0)
		var p1: Vector2 = b.pos + d * (r * 0.34)
		draw_line(p0, p1, Color(1.0, 1.0, 1.0, 0.42), 2.0)
		draw_line(p1, p1 + d.rotated(0.6) * r * 0.22, Color(1.0, 1.0, 1.0, 0.28), 1.6)

	# 挂下来的冰锥，越接近解冻越短。
	# 下限不能到 0：长度归零时三角形三个点会共线，draw_colored_polygon 直接崩
	var melt: float = clampf(t / 2.0, 0.4, 1.0)
	for i in 5:
		var a: float = PI * 0.15 + PI * 0.70 * float(i) / 4.0
		var len: float = r * (0.34 + 0.22 * sin(float(i) * 2.1)) * melt
		var p0: Vector2 = b.pos + Vector2(cos(a), sin(a)) * (r + 8.0)
		var p1: Vector2 = p0 + Vector2(cos(a), sin(a)) * len
		var perp := Vector2(-sin(a), cos(a)) * maxf(2.0, r * 0.09)
		var tri := PackedVector2Array([p0 - perp, p0 + perp, p1])
		draw_colored_polygon(tri, Color(0.82, 0.94, 1.0, 0.55))

	# 外面再套一圈冷光 + 内层白雾
	draw_arc(b.pos, r + 13.0, 0.0, TAU, 44, Color(0.62, 0.86, 1.0, 0.30), 10.0)
	draw_circle(b.pos, r, Color(0.80, 0.93, 1.0, 0.20))


# 被叠了减速层：球边结出一圈霜，层数越多霜越厚、冰刺越长，头顶标出层数
func _draw_frosted(b) -> void:
	var r: float = b.radius
	var n: int = b.slows.size()
	var k: float = clampf(float(n) / 4.0, 0.0, 1.0)

	# 霜边：两层，外圈雾、内圈实线，层数越多越亮越厚
	draw_arc(b.pos, r + 6.0, 0.0, TAU, 44, Color(0.55, 0.84, 1.0, 0.20 + 0.26 * k), 10.0 + 6.0 * k)
	draw_arc(b.pos, r + 4.0, 0.0, TAU, 44, Color(0.80, 0.95, 1.0, 0.45 + 0.40 * k), 2.4 + 2.0 * k)
	# 球面上蒙一层冷雾，层数越多越白
	draw_circle(b.pos, r, Color(0.62, 0.86, 1.0, 0.13 + 0.20 * k))

	# 冰刺：每层往外戳一根，越往后越长，最后一根指向正上方
	for i in n:
		var a: float = -PI * 0.5 + TAU * float(i) / float(n)
		var len: float = r * (0.16 + 0.15 * float(i))
		var d := Vector2(cos(a), sin(a))
		var p0: Vector2 = b.pos + d * (r + 2.0)
		var p1: Vector2 = p0 + d * len
		var perp := Vector2(-d.y, d.x) * maxf(3.0, r * 0.095)
		var tri := PackedVector2Array([p0 - perp, p0 + perp, p1])
		# 先铺深蓝底当描边（浅灰球上不描一道根本看不见），再压一层亮的冰晶
		draw_colored_polygon(tri, Color(0.24, 0.50, 0.74, 0.90))
		var core := PackedVector2Array([
			p0.lerp(p1, 0.12) - perp * 0.52, p0.lerp(p1, 0.12) + perp * 0.52, p1])
		draw_colored_polygon(core, Color(0.88, 0.97, 1.0, 0.95))

	# 头顶的层数点：蓝底 + 白芯
	for i in n:
		var dp := Vector2(b.pos.x - float(n - 1) * 7.0 + float(i) * 14.0, b.pos.y - r - 14.0)
		draw_circle(dp, 5.0, Color(0.26, 0.54, 0.78, 0.85))
		draw_circle(dp, 3.0, Color(0.92, 0.99, 1.0, 0.95))


func _draw_bars() -> void:
	# ⚠ 只画参赛者：毛猴那种附属实体不进底部血条
	var pl := players()
	var n := pl.size()
	if n == 0:
		return

	# 先把「屏幕底」换算回世界坐标，再从底往上倒推整块高度。
	# 以前直接用 view_size.y / world_zoom，漏了 world_off.y：
	# 场地比中号小的时候整块会被顶到屏幕外，血条直接看不见
	var zoom: float = maxf(world_zoom, 0.001)
	var x: float = ARENA.position.x
	var w: float = ARENA.size.x
	var y1: float = (view_size.y - world_off.y) / zoom - 30.0
	var gap := 10.0
	var row_h: float = minf(58.0, (500.0 - gap * float(n - 1)) / float(n))
	var block_h: float = row_h * float(n) + gap * float(n - 1)
	var y0: float = y1 - block_h

	for i in n:
		var b = pl[i]
		var y: float = y0 + i * (row_h + gap)

		var name_col := Color(0.78, 0.78, 0.82) if b.alive else Color(0.35, 0.35, 0.38)
		# 有队伍的名前先画一小条队色，一眼分得清谁跟谁一伙
		var nx: float = x
		if b.team != 0:
			var tc: Color = team_color(b.team) if b.alive else Color("#3a3a40")
			draw_rect(Rect2(x, y + row_h * 0.5 - 9.0, 16.0, 18.0), tc)
			nx = x + 26.0
		draw_string(font, Vector2(nx, y + row_h * 0.74), b.display_name,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 26, name_col)

		var bx: float = x + 190.0
		var num_w := 66.0
		var bw: float = w - 190.0 - num_w
		var bh: float = maxf(6.0, row_h * 0.36)
		var by: float = y + (row_h - bh) * 0.5

		draw_rect(Rect2(bx, by, bw, bh), Color("#212126"))

		var ratio: float = clampf(b.hp / b.max_hp, 0.0, 1.0)
		if ratio > 0.0:
			draw_rect(Rect2(bx, by, bw * ratio, bh), b.color if b.alive else Color("#3a3a40"))

		var hp_txt := _fmt_hp(b.hp)
		draw_string(font, Vector2(bx + bw + 14.0, y + row_h * 0.72), hp_txt,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(0.62, 0.62, 0.68))


# ═══════════════════════════════════════════════════════════════
#  宽屏右侧数据栏：每个球一张卡 + 最后一张对局信息
# ═══════════════════════════════════════════════════════════════

# 球卡一律按原始字号画，塞不下就用滚轮翻——
# 以前是「塞不下就整体缩小」，球一多字就小得看不清，现在不再缩了

# 残影血条每帧推一步（机制见 GHOST_HOLD 那段注释）。
#   ⚠ 放在物理帧里而不是 _draw 里：绘制帧率跟着显示器走，
#     用 dt 推进才不会「帧率高就追得飞快」
func _update_ghost(dt: float) -> void:
	for b in balls:
		var rec = _ghost.get(b, null)
		var gh: float = b.hp          # 残影血量
		var hold: float = 0.0         # 已经多久没挨打了
		var last_hp: float = b.hp     # 上一帧的真血
		if rec != null:
			gh = float(rec["g"])
			hold = float(rec["hold"])
			last_hp = float(rec["hp"])

		if b.hp < last_hp - 0.0001:
			# 这一帧【真的掉了血】：残影留在原处，停伤计时归零。
			# ⚠ 判据必须是「比上一帧少」，不能写成「比残影少」——
			#   残影本来就在真血上方，那个条件会一直成立，
			#   于是每帧都当成「刚掉血」，残影永远不追（踩过）
			gh = maxf(gh, last_hp)
			hold = 0.0
		else:
			hold += dt
			if hold >= GHOST_HOLD:
				var rate: float = maxf(b.max_hp * GHOST_RATE, GHOST_MIN_RATE)
				gh = maxf(b.hp, gh - rate * dt)
			if b.hp >= gh:
				# 回血 / 已经追上了：残影立刻贴回真血，
				# 不然会出现「残影比血条还短」这种反过来的怪样子
				gh = b.hp
		_ghost[b] = {"g": gh, "hold": hold, "hp": b.hp}

	# 顺手把已经不在场上的球（毛猴消散、召唤物被清）从字典里摘掉。
	# ⚠ 字典拿着球对象就等于拿着引用，不清的话这些球永远不释放
	if _ghost.size() > balls.size():
		var stale: Array = []
		for k in _ghost:
			if not balls.has(k):
				stale.append(k)
		for k in stale:
			_ghost.erase(k)


func _draw_hud() -> void:
	# 回放模式（网页嵌入）：只留比分信息卡（时间 / 存活），球卡数据面板和滚动条都不画
	if embed_mode:
		hud_max_scroll = 0.0
		hud_scroll = 0.0
		_draw_card({"kind": "info"}, panel_rect.position.x, panel_rect.position.y,
			panel_rect.size.x, 1.0)
		return

	var gap := 24.0
	var px: float = panel_rect.position.x
	var pw: float = panel_rect.size.x

	# 对局信息钉在最顶上：打的时候随时要看时间和存活数，不能跟着滚走
	var info_h: float = _card_h({"kind": "info"}, pw)
	var band_top: float = panel_rect.position.y + info_h + gap
	var band_bot: float = panel_rect.end.y
	var avail: float = maxf(0.0, band_bot - band_top)

	var nat: Array = []
	var total := 0.0
	# ── 阵亡球排到最后（用户 2026-11-15：「阵亡球自动移到状态栏下方，
	#   把上面的让给还活着的球」）。组内保持原顺序，别让活球自己乱跳。
	var pl_hud: Array = []
	var dead_hud: Array = []
	for b in players():
		if b.alive:
			pl_hud.append(b)
		else:
			dead_hud.append(b)
	pl_hud.append_array(dead_hud)
	for b in pl_hud:
		var h: float = _card_h({"kind": "ball", "ball": b}, pw)
		nat.append(h)
		total += h
	if pl_hud.size() > 1:
		total += gap * float(pl_hud.size() - 1)

	hud_max_scroll = maxf(0.0, total - avail)
	hud_scroll = clampf(hud_scroll, 0.0, hud_max_scroll)

	# 卡片一律从顶上往下排。
	# ⚠ 改版前卡片固定 400 多高，一张卡就把可视区填满了，居中与否看不出来；
	#   现在卡片跟着内容缩短，居中会让三张卡飘在面板当中间，上下都是空的，
	#   看着像漏画了东西。所以改成贴顶排
	var y: float = band_top - hud_scroll

	for i in pl_hud.size():
		var h: float = float(nat[i])
		# 只画跟可视区有交集的，省得画一堆看不见的卡
		if y + h >= band_top - 1.0 and y <= band_bot + 1.0:
			var card := {"kind": "ball", "ball": pl_hud[i]}
			# ⚠ 宽度必须跟卡片实际宽度一致：胶囊按这个宽度折行，
			#   量高度和画图用的是同一份 parts，不然卡会忽高忽低
			card["parts"] = _hud_parts(pl_hud[i], pw)
			_draw_card(card, px, y, pw, 1.0)
		y += h + gap

	if hud_max_scroll > 0.5:
		_draw_hud_clip(panel_rect.position.y + info_h, band_top, band_bot, px, pw)
		_draw_hud_scrollbar(px, pw, band_top, avail, total)

	# 信息卡最后画，压在最上面，顺带盖住球卡滚过头的那截
	_draw_card({"kind": "info"}, px, panel_rect.position.y, pw, 1.0)


# 画布没法裁剪，那就盖：
#  · 底下溢出的一律用背景色盖掉，别糊到屏幕边距上
#  · 可视区上下各来一道贴边最实、往里渐淡的柔光，让人看得出这里不止这么点内容
func _draw_hud_clip(cover_top: float, top: float, bot: float, px: float, pw: float) -> void:
	# 信息卡下沿到卡片区之间那道 24px 缝隙也要盖：球卡往上滚会从缝里露出半截
	draw_rect(Rect2(px, cover_top, pw, maxf(0.0, top - cover_top) + 1.0), BG_COLOR)
	# 底下溢出的一律盖掉，别糊到屏幕边距上
	draw_rect(Rect2(px, bot, pw, maxf(0.0, view_size.y - bot)), BG_COLOR)

	# 柔化只做很短一段：太长了反而把卡糊成一片，看不出是切在哪儿
	var band := 20.0
	var steps := 5
	var seg: float = band / float(steps)
	for i in steps:
		var a: float = 0.96 * (1.0 - float(i) / float(steps))
		draw_rect(Rect2(px, top + seg * float(i), pw, seg + 1.0), Color(BG_COLOR, a))
		draw_rect(Rect2(px, bot - seg * float(i + 1), pw, seg + 1.0), Color(BG_COLOR, a))


# 右侧一条滚动条：让「还能往下翻」这件事看得见
func _draw_hud_scrollbar(px: float, pw: float, top: float, avail: float, total: float) -> void:
	var bw := 9.0
	var bx: float = px + pw - bw - 5.0
	var thumb_h: float = maxf(56.0, avail * (avail / maxf(total, 1.0)))
	var t: float = hud_scroll / maxf(total - avail, 0.001)
	var ty: float = top + (avail - thumb_h) * clampf(t, 0.0, 1.0)
	draw_rect(Rect2(bx, top, bw, avail), Color(1, 1, 1, 0.07))
	draw_rect(Rect2(bx, ty, bw, thumb_h), Color(1, 1, 1, 0.32))


# ── 球卡的排版常量（2026-11-15 重排，第二版：拉开呼吸）
#   用户原话：「右侧只显示血量 + 当前 buff + 技能 CD，无效信息都不要」，
#   第二版又补了一句「太挤了，空间利用合理些，血量条粗一些明显」。
#   所以纵向全部按字号放大后的行高给足：血条 22 高当视觉重心，
#   一行内容 38 高，胶囊 30 高 —— 一屏大概能站 6 张卡，够用。
const HUD_PAD := 24.0        # 卡片左右内边距
const HUD_HEAD_H := 100.0    # 顶部色条 + 名字 + 血量数字 + 血条，到第一行内容为止
const HUD_LINE_H := 38.0     # 一行内容（胶囊 / 状态 / 一条技能）占多高
const HUD_BOT := 24.0        # 卡片底部留白

# ── 技能行里捎带的「召唤物血条」（用户 2026-11-15：芙芙下方要显示召唤物血量，
#   厚度介于芙芙球血条和 CD 条之间）。
#   球本体血条 22 高、CD 条 5 高 → 这条取 13，一眼分出主次。
# 高度多占的 20 点由 _card_h 和 _draw_card 用同一套算法算，两边不能各算各的
const HUD_MINION_BAR_H := 13.0
const HUD_SKILL_HP_EXTRA := 20.0

# 每颗球「本局用过的最大卡高」：只涨不落，用来把卡片高度钉住
#   （ball → 高度）。混战里 buff / 召唤物来来去去，按当帧内容算高度会让
#   下面所有卡跟着上下抖 —— 用户 2026-11-15 报的就是这个。开局清空。
var _hud_hmax: Dictionary = {}


# 一条技能行占多高：普通行就是 HUD_LINE_H；带召唤物血条的多 20 点
func _skill_row_h(sk: Dictionary) -> float:
	return HUD_LINE_H + (HUD_SKILL_HP_EXTRA if sk.has("hp") else 0.0)


# 卡片高度。球卡的内容是活的（胶囊会折行、技能条数不定），
# 所以宽度也得传进来 —— 同一颗球在窄栏里可能多折一行。
func _card_h(card: Dictionary, w: float = 268.0) -> float:
	if str(card.get("kind", "")) != "ball":
		return 224.0 + 46.0 * float(_card_rows(card).size()) + 26.0
	var b = card["ball"]
	# 阵亡卡一律压成一条：名字 +「阵亡」，不再占 buff / 技能那一片
	#   （而且阵亡球会被排到队尾，见 _draw_hud）
	if not b.alive:
		return HUD_HEAD_H + HUD_BOT
	var parts: Dictionary = card.get("parts", _hud_parts(b, w))
	# ⚠ 胶囊最少按 1 行算：否则「突然中个灼烧」卡片就长高一截，
	#   下面所有卡跟着整体下移（用户 2026-11-15：「一个球的 ui 高低时常因为
	#   buff 的增减导致下面的 ui 跟着上下变动」）
	var lines: int = maxi(1, (parts["buff_lines"] as Array).size())
	if String(parts["state"]) != "":
		lines += 1
	# 技能行不再一律 HUD_LINE_H：带召唤物血条的那几条要多占一截
	var sk_h := 0.0
	for sk in (parts["skills"] as Array):
		sk_h += _skill_row_h(sk)
	var need: float = HUD_HEAD_H + HUD_LINE_H * float(lines) + sk_h + HUD_BOT
	# ⚠ 只涨不落：混战里 buff 来来去去、芙芙的水侍会死又复活，
	#   每帧按当时内容算高度的话，下面所有卡会一直上下抖。
	#   所以记住「本局这颗球用过的最大高度」，之后只用这个数 —— 一旦占住就不再缩。
	var h: float = maxf(float(_hud_hmax.get(b, 0.0)), need)
	_hud_hmax[b] = h
	return h


# 一颗球这一帧要显示的三样东西，一次算好，量高度和画图共用：
#   buff_lines —— 已经按栏宽折好行的胶囊 [[[文字,颜色,宽], ...], ...]
#   state      —— phase_text() 那一句（「火雨中 5s」「水侍 3/3」…），没有就是空串
#   skills     —— hud_skills() 原样，[{name,left,total}, ...]
func _hud_parts(b, w: float = 268.0) -> Dictionary:
	var buffs: Array = b.hud_buffs() if b.has_method("hud_buffs") else []
	var skills: Array = b.hud_skills() if b.has_method("hud_skills") else []
	# ⚠ 有技能条就不画那句状态了：塔露拉的 phase_text 讲的就是火雨状态机，
	#   底下三条技能里已经写得清清楚楚，两行都在就是同一件事说两遍
	var state := ""
	if b.alive and skills.is_empty() and b.has_method("phase_text"):
		state = String(b.phase_text())
	return {
		"buff_lines": _buff_lines(buffs, w - HUD_PAD * 2.0),
		"state": state,
		"skills": skills,
	}


# 把胶囊按栏宽折行。宽度先量出来存进第三项，画的时候就不用再量一次
func _buff_lines(tags: Array, inner_w: float) -> Array:
	var lines: Array = []
	var cur: Array = []
	var x := 0.0
	for t in tags:
		var tw: float = font.get_string_size(String(t[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x + 20.0
		tw = maxf(tw, 40.0)
		if not cur.is_empty() and x + tw > inner_w:
			lines.append(cur)
			cur = []
			x = 0.0
		cur.append([t[0], t[1], tw])
		x += tw + 9.0
	if not cur.is_empty():
		lines.append(cur)
	return lines


func _card_rows(card: Dictionary) -> Array:
	# 球卡不再走「文字清单」那一套（见 _draw_card / _hud_parts）。
	# ⚠ 返回空数组，别让它掉到下面信息卡那份 return 上 ——
	#   球卡高度是按内容算的，多画一行就会溢出到卡外面
	if str(card.get("kind", "")) == "ball":
		return []
	var alive := 0
	for b in players():
		if b.alive:
			alive += 1
	# 用户 2026-11-15：合计伤害、时间上限都是没人看的数，砍掉。
	# 时间已经是大字 + 「/ 上限」画在上面了，这里只补一项活着的球数
	return [
		["存活球数", "%d / %d" % [alive, players().size()]],
	]


func _draw_card(card: Dictionary, x: float, y: float, w: float, s: float) -> void:
	draw_set_transform(Vector2(x, y), 0.0, Vector2(s, s))
	var lw: float = w / s
	var rows := _card_rows(card)
	var h: float = _card_h(card, lw)
	var is_ball: bool = str(card.get("kind", "")) == "ball"

	draw_rect(Rect2(0, 0, lw, h), Color("#172028"))
	draw_rect(Rect2(0, 0, lw, h), Color(1, 1, 1, 0.08), false, 2.0)

	if is_ball:
		var b = card["ball"]
		var parts: Dictionary = card.get("parts", _hud_parts(b, lw))
		var accent: Color = (b.color if b.alive else Color("#4a5254"))
		var lit: bool = b.alive

		draw_rect(Rect2(0, 0, lw, 6.0), accent)

		# ── 名字 + 血量数字（同一行，省掉一整行的高度）
		draw_string(font, Vector2(HUD_PAD, 52), b.display_name,
			HORIZONTAL_ALIGNMENT_LEFT, int(lw - HUD_PAD * 2.0 - 120.0), 34,
			Color(0.93, 0.93, 0.96) if lit else Color(0.45, 0.45, 0.5))
		if lit:
			var hp_txt := "%s / %s" % [_fmt_hp(b.hp), _fmt_hp(b.max_hp)]
			var hw: float = font.get_string_size(hp_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
			draw_string(font, Vector2(lw - HUD_PAD - hw, 51), hp_txt,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 26,
				Color(0.9, 0.92, 0.95))
		else:
			# ── 阵亡：就画这一处。
			#   ⚠ 以前这里除了血量数字，还有【两段】重复的 if not b.alive 各画一遍
			#     「阵亡」（26 号在 (lw-20, 40)、28 号在 (lw-24, 52)），
			#     三串字叠在同一个角落，糊成一坨（用户 2026-11-15 的截图）。
			#     现在死了就不画血量数字，原位换成「阵亡」，只此一处。
			var dw: float = font.get_string_size("阵亡", HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
			draw_string(font, Vector2(lw - HUD_PAD - dw, 51), "阵亡",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(0.88, 0.3, 0.32))

		# ── 血条：22 高，是整张卡的视觉重心（用户：血量条粗一些明显）
		var bar := Rect2(HUD_PAD, 66, lw - HUD_PAD * 2.0, 22)
		draw_rect(bar, Color("#243038"))
		var ratio: float = clampf(b.hp / maxf(b.max_hp, 0.001), 0.0, 1.0)
		# 残影血条：真血之外、残影之内那一段（ghost bar，见 GHOST_HOLD 那段注释）
		# ⚠ 阵亡的球不画残影：它血是 0、残影还挂着一截深红，
		#   看着像「还有血没掉完」，跟右边的「阵亡」两个字自相矛盾
		if lit:
			var grec = _ghost.get(b, null)
			var ghp: float = b.hp if grec == null else float(grec["g"])
			var gratio: float = clampf(ghp / maxf(b.max_hp, 0.001), 0.0, 1.0)
			# 残影配色：球本身就是暗红的（塔露拉），深红残影会跟主条糊成一片，
			# 这种球改用一个更亮的红 —— 对比靠明度差，不靠色相差
			var gcol: Color = GHOST_COLOR
			if accent.get_luminance() < 0.34:
				gcol = GHOST_COLOR_LIGHT
			if gratio > ratio + 0.0005:
				draw_rect(Rect2(bar.position.x + bar.size.x * ratio, bar.position.y,
					bar.size.x * (gratio - ratio), bar.size.y), gcol)
				# 残影前沿一道浅色边：边界清楚，也像「血还在掉」的余温
				draw_rect(Rect2(bar.position.x + bar.size.x * gratio - 2.0, bar.position.y,
					2.0, bar.size.y), Color(1.0, 1.0, 1.0, 0.7))
			# 残血换成警示红：颜色本身就是信息，不用再读数字
			var bar_col: Color = accent
			if ratio <= 0.3:
				bar_col = Color(0.9, 0.27, 0.3)
			if ratio > 0.0:
				draw_rect(Rect2(bar.position.x, bar.position.y, bar.size.x * ratio, bar.size.y), bar_col)
			# 血条右端留一点点亮边，满血和差一点看着不一样
			if ratio > 0.0 and ratio < 1.0:
				draw_rect(Rect2(bar.position.x + bar.size.x * ratio - 2.0, bar.position.y, 2.0, bar.size.y),
					Color(1, 1, 1, 0.35))

		var ry := HUD_HEAD_H
		# ── 当前 buff：小胶囊，一个挨一个排，排不下折行
		for line in parts["buff_lines"]:
			var cx := HUD_PAD
			for t in line:
				var cw: float = float(t[2])
				var cc: Color = t[1]
				draw_rect(Rect2(cx, ry + 2, cw, 30), Color(cc, 0.15))
				draw_rect(Rect2(cx, ry + 2, 3.0, 30), cc)
				draw_string(font, Vector2(cx + 10, ry + 25), String(t[0]),
					HORIZONTAL_ALIGNMENT_LEFT, -1, 21, Color(cc, 0.95))
				cx += cw + 9.0
			ry += HUD_LINE_H

		# ── 状态：phase_text() 那一句（没有就不占行，也不画空白）
		var st: String = String(parts["state"])
		if st != "":
			draw_string(font, Vector2(HUD_PAD, ry + 24), st,
				HORIZONTAL_ALIGNMENT_LEFT, int(lw - HUD_PAD * 2.0), 22,
				Color(0.62, 0.66, 0.74) if lit else Color(0.4, 0.4, 0.45))
			ry += HUD_LINE_H

		# ── 技能冷却：名字 + 剩余秒数 + 一条回转进度条
		for sk in parts["skills"]:
			var nm := String(sk.get("name", ""))
			var left := float(sk.get("left", 0.0))
			var total := maxf(float(sk.get("total", 1.0)), 0.001)
			# 0.04 秒以下是「四舍五入会显示 0.0 秒」的那一档，直接算就绪，
			# 免得玩家看到「近身斩 0.0 秒」还以为卡住了
			var ready: bool = left <= 0.05
			var nx := HUD_PAD
			# 带 color 的（芙芙的三只水侍）先在名字前点一个小圆点，
			# 一眼能看出这条是谁的技能
			if sk.has("color"):
				draw_circle(Vector2(HUD_PAD + 5.0, ry + 15), 5.0, Color(sk["color"]))
				nx = HUD_PAD + 20.0
			draw_string(font, Vector2(nx, ry + 23), nm, HORIZONTAL_ALIGNMENT_LEFT,
				int(lw - HUD_PAD * 2.0 - 124.0 - (nx - HUD_PAD)), 23,
				Color(0.86, 0.88, 0.92) if lit else Color(0.42, 0.42, 0.47))
			var vt := "就绪" if ready else "%.1f 秒" % left
			var vc: Color = Color(0.5, 0.9, 0.62) if ready else Color(0.98, 0.76, 0.4)
			# 有的技能不是「等秒数」那么简单（太阳舞要能量 + 冷却两道闸门），
			# 球自己给一句 note 说明，右侧就照它写
			if sk.has("note"):
				vt = String(sk["note"])
				vc = Color(0.62, 0.8, 1.0)
			var vw: float = font.get_string_size(vt, HORIZONTAL_ALIGNMENT_LEFT, -1, 23).x
			draw_string(font, Vector2(lw - HUD_PAD - vw, ry + 23), vt,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 23, Color(vc, 0.95) if lit else Color(0.4, 0.4, 0.45))
			# 进度条画的是「已经转好多少」：满了就是接下来能放
			var k: float = 1.0 - clampf(left / total, 0.0, 1.0)
			var sbar := Rect2(HUD_PAD, ry + 29, lw - HUD_PAD * 2.0, 5)
			# no_bar：这条没有真正的冷却（芙芙的链水侍是纯被动），
			# 别画一条永远满着的假进度条骗人
			if not sk.has("no_bar"):
				draw_rect(sbar, Color(1, 1, 1, 0.07))
				if k > 0.0:
					draw_rect(Rect2(sbar.position.x, sbar.position.y, sbar.size.x * k, sbar.size.y),
						Color(vc, 0.85 if lit else 0.3))

			# ── 召唤物血条（只有带 hp 的条目才有）：排在 CD 条【下面】，
			#    紧贴名字那一组，厚度 13 —— 比球本体细、比 CD 条粗一档
			if sk.has("hp"):
				var mh: float = float(sk.get("max_hp", 1.0))
				var mr: float = clampf(float(sk.get("hp", 0.0)) / maxf(mh, 0.001), 0.0, 1.0)
				# 底色用召唤物自己的颜色（水弹侍蓝 / 疗水侍绿 / 链水侍橙），
				# 名字前面那个小圆点就是这个色，一眼对得上
				var mcol: Color = Color(sk.get("color", accent))
				if mr <= 0.3:
					mcol = Color(0.9, 0.27, 0.3)
				var mbar := Rect2(HUD_PAD, ry + HUD_LINE_H - 1.0, lw - HUD_PAD * 2.0,
					HUD_MINION_BAR_H)
				draw_rect(mbar, Color("#243038"))
				if mr > 0.0:
					draw_rect(Rect2(mbar.position.x, mbar.position.y, mbar.size.x * mr,
						mbar.size.y), mcol if lit else mcol.darkened(0.45))
					if mr < 1.0:
						draw_rect(Rect2(mbar.position.x + mbar.size.x * mr - 2.0,
							mbar.position.y, 2.0, mbar.size.y), Color(1, 1, 1, 0.35))

			ry += _skill_row_h(sk)

		# ⚠ 「阵亡」不在这里画：已经合并到上面名字那一行的 else 分支里，
		#   只画一处。原来这里有两段各画一遍（28 号 + 26 号），
		#   连同血量数字三串字叠在同一角落 —— 用户 2026-11-15 的截图就是它。
	else:
		draw_rect(Rect2(0, 0, lw, 6.0), Color("#5b6270"))
		draw_rect(Rect2(28, 30, 42, 42), Color("#49505f"))
		draw_string(font, Vector2(86, 62), "对局信息", HORIZONTAL_ALIGNMENT_LEFT, -1, 40,
			Color(0.93, 0.93, 0.96))
		draw_line(Vector2(28, 92), Vector2(lw - 28, 92), Color(1, 1, 1, 0.08), 2.0)

		var tt := "%.1f" % game_time
		draw_string(font, Vector2(28, 174), tt, HORIZONTAL_ALIGNMENT_LEFT, -1, 64,
			Color(0.95, 0.96, 0.98))
		var tw: float = font.get_string_size(tt, HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x
		draw_string(font, Vector2(28 + tw + 10, 172), "秒", HORIZONTAL_ALIGNMENT_LEFT, -1, 28,
			Color(0.58, 0.6, 0.66))
		var lim := "/ ∞" if time_limit <= 0.0 else ("/ %.0f" % time_limit)
		var lw2: float = font.get_string_size(lim, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
		draw_string(font, Vector2(lw - 28 - lw2, 170), lim, HORIZONTAL_ALIGNMENT_LEFT, -1, 30,
			Color(0.55, 0.57, 0.63))

		# ⚠ 这段只在信息卡上跑。球卡的内容在 is_ball 分支里各画各的，
		#   不能共用这段 —— 球卡高度是活的，这里按固定 254 起画会直接溢出到卡外
		var ry := 224.0 + 30.0
		for r in rows:
			draw_string(font, Vector2(28, ry), str(r[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 26,
				Color(0.58, 0.6, 0.66))
			var v: String = str(r[1])
			var vw: float = font.get_string_size(v, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
			draw_string(font, Vector2(lw - 28 - vw, ry), v, HORIZONTAL_ALIGNMENT_LEFT, -1, 30,
				Color(0.9, 0.92, 0.95))
			ry += 46.0

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ═══════════════════════════════════════════════════════════════
#  结算
# ═══════════════════════════════════════════════════════════════

# ═══════════════════════════════════════════════════════════════
#  结算：名单页 → 点一行看详情
# ═══════════════════════════════════════════════════════════════

# 名单摆「球结束后基础信息」：名次 / 球名 / 血条 / 剩余血量 / 阵亡顺位 /
# Rating / 箭头。八项详细数据点进去才有，一屏塞不下那么多列
const RES_COLS := [58.0, 244.0, 194.0, 116.0, 130.0, 94.0, 36.0]
const RES_ROW_H := 64.0

var res_wrap: Control = null    # 结算面板本体（换页时整个重建）
var res_open = null             # 正在看详情的那个球；null = 名单页


# ═══════════════════════════════════════════════════════════════
#  单局 Rating ——《球球赛事 Rating》文档
#
#  文档里是三套【互不相同】的公式，算哪一套看这一局是什么形态（用户拍的）：
#    · 只有两个球                        → 个人单挑 r₁
#    · 正好两方对打（见 _match_kind）    → 小组赛   r₂
#    · 其余（三方以上混战）              → 乱斗     r₃
#
#  ⚠ 2026-10-31 用户原话：「我明明上了队伍，为什么你用的是乱斗标准」。
#     起因是他排了「班尼 + 霰弹 同一队，钢卷没进队」，我旧规则看到有人 team=0
#     就直接退回乱斗，他觉得这叫「我们队打散人」，该按小组赛算。
#     现规则见 _match_kind()：散人整体算一方，凑够两方就走 r₂。
#  文档里的 R_total = 0.4R₁+0.3R₂+0.3R₃ 是【跨多局汇总】才用的那一步，
#  单局结算只出单局 r，不掺那步。
#
#  ⚠ 文档原话：「所有系数、分段逻辑、边界条件全部固定，
#     禁止 AI 自行修改参数、新增修正项、使用本局人均归一化」。
#     下面这些常量就是照抄文档的，改任何一个都是违规。
# ═══════════════════════════════════════════════════════════════

const MATCH_DUEL := 0
const MATCH_SQUAD := 1
const MATCH_BRAWL := 2

# ── 个人单挑 r₁
#    r₁ = Base × B × WinMult
#    Base = 0.40×伤害占比 + 0.12×多扛的命数 + 0.38×H_adj + 0.12×Time + 0.02×Hit
#
#  ⚠⚠ 这里【偏离了文档原值】，全是用户明确要求改的：
#      · Hit  0.04 → 0.02（命中率降权）
#      · Time 0.06 → 0.12、基准 80 秒 → 60 秒（60 秒当分水岭，速通更划算）
#      · 抗伤 0.30 → 0.12、剩余血量 0.20 → 0.38（2026-10-30）
#        （原公式惩罚「打得干净」：赢家挨打少 → 抗伤低 → 分低。
#         用户原话「他赢得那么精彩，分怎么这么低」，所以把重心从
#         「扛了多少」挪到「赢下来还剩多少」）
#      · 伤害项换成「占对手血池的百分比」、抗伤项换成「超出自身上限的命数」（2026-10-31）
#     别看到文档原值是 0.30/0.20/0.06/0.04/80 就当成抄错了再改回去。
#     另外：只把 Hit 省下的 0.02 匀给 Time 是【数学上无效】的
#     （0.06×80 和 0.08×60 都等于 4.8，曲线一模一样），所以 Time 是实打实加厚的。
#
#  ⚠ R1_SCALE（2026-10-30 用户定）：整体标定系数。
#     用户原话「他这个成绩在个人中应该是 1.3 到 1.4 之间」——指的是
#     「圣剑球赢下那一局、伤害 93 / 抗伤 34.5 / 剩 45.5 / 56.2 秒」这种
#     打得漂亮的对局。不加这个系数的话那局只有 0.827，看着像不及格。
#     ×1.65 之后：翻盘局 1.365、非翻盘局 1.327，都落在 1.3~1.4。
const R1_W_DMG := 0.40
# 抗伤权重 = 「多扛满一条血命值多少分」。扛不到自己血量上限 → 0 分。
const R1_W_ABSORB := 0.12
const R1_W_HP := 0.38
const R1_W_TIME := 0.12
const R1_W_HIT := 0.02
# ⚠ 伤害项现在乘的是 _dmg_norm（打掉对手血池的百分比），不再除这个常数。
#   留着它只是因为对账工具还在打印「D/100」那个旧口径给人对照。
const R1_DMG_BASE := 100.0
const R1_ABSORB_BASE := 100.0
const R1_TIME_BASE := 60.0       # Time = 60 ÷ max(t, 3)：60 秒整 = 1.0，快于它加分、慢于它扣分
const R1_TIME_FLOOR := 3.0       # 时长保底，别让 0.3 秒的局除出天量
const R1_WIN_MULT := 1.05
const R1_LOSE_MULT := 0.95
const R1_COMEBACK := 0.25        # 翻盘系数 B 的斜率
# 1.65 → 1.72（2026-10-31）：抗伤换成「多扛的命数」之后，基准局少拿了那 0.041，
# 圣剑球那局从 1.326 掉到 1.255。这里补回来，让它仍然落在用户要的 1.3~1.4。
const R1_SCALE := 1.72

# ── 小组赛 r₂
#    r₂ = 0.025×K + 1.0×伤害占比 + 0.35×多扛的命数 + 0.3×S
const R2_W_KILL := 0.025
# ⚠ 原来是 0.00415×D（直接乘原始伤害点数），2026-10-31 换成归一化口径。
#   现在乘的是「打掉对方血池的百分之几」，1.0 = 全清对面一队。
#   ⚠ 别再改回 0.00415×D —— 那个口径下 3v3 天生比 2v2 多拿分。
const R2_W_DMG_RATIO := 1.0
# ⚠ 原来是 0.00386×T（挨多少分多少），2026-10-31 换成「多扛的命数」：
#   扛满自己一条命是 0 分，超出去的部分才值钱。见 _absorb_extra。
const R2_W_ABSORB_RATIO := 0.35
# ⚠ 0.2 → 0.3（2026-10-31）：抗伤降下来之后，把分量还给「活下来还剩多少」，
#   不然「扣血少 = 操作好」这件事在公式里就没有正面体现，只剩被罚。
const R2_W_SURV := 0.3
const R2_SURV_ALIVE := 0.7       # 存活：S = 0.7 + 0.3×(剩余血量÷最大血量)
const R2_SURV_ALIVE_K := 0.3
const R2_SURV_DEAD := 0.5        # 阵亡：S = 0.5
# 整体标定（2026-10-31，第二版）。
#
#  第一版是 1.6，因为那时伤害项还是「占对面血池的百分比」：3 人队里啃掉 25%
#  只有 0.25 分，分低到用户连着三次说「分低」。
#  第二版伤害改成【份额】= 占比 × 我方人数之后，量纲已经对了：
#      份额 1.00 = 做到自己该做的那一份（3 人队打掉血池 33%、2 人队 50%）
#      份额 1.00 的人 + 活下来 ≈ 1.0 + 0.225 ≈ 1.2 分
#  正好落在用户要的「好的表现 1.3 左右」区间里，所以标定回落到 1.0，
#  不再额外乘。想再调就动这个数，别再动伤害权重（那会连带改公平性）。
#
# ⚠ 只乘公式本体，不乘辅助分：辅助分自己有独立的权重标定，
#   跟着一起乘等于把班尼的权重偷偷放大。
const R2_SCALE := 1.0

# ── 乱斗 r₃（2026-10-31 第三版，按「中位分 ≈ 1」重新标定）
#    r₃ = 0.02×K + 0.60×√(打空几个对手血条) + 0.30×多扛的命数
#         + 0.20×(SPD_peak/20) + F_ord(顺位 0~0.40 + 存活 0.20)
#
#  ⚠ 文档原文【没有伤害项】（乱斗只有 K / T / SPD_peak / F_ord）。
#     2026-10-31 用户要求加：「把总伤害加入权重，不低」。
#     接着又点出绝对值不公平：「2v2 再秀也难比 3v3 的总伤害」
#     —— 所以落地的是归一化后的伤害，不是原始伤害，见 _dmg_pool 那段。
#
#  ⚠⚠ 第二版（1.0×伤害占比 + 秒伤基准10 + 前8名一刀切）实测【整体偏低】：
#     14 球乱斗 6 局，中位分 0.49~0.65，一半以上球落在 0.1~0.5，
#     而且活到最后的赢家平均只排第 5.3 名 —— 用户原话「成绩普遍较低」。
#     拆开算过：秒伤项独吞 65.5% 的分数（dps_peak 动辄 30~42，除 10 就是 3~4），
#     名义权重 1.0 的伤害项只占 12.3%，因为大部分球只打掉血池的 3%~22%。
#     也就是「谁一秒内爆发高」压住了「谁真的打出了贡献」。
#     修法（用户拍板的目标：中位排名的球 ≈ 1.0，有波动正常）：
#       ① 伤害项换量纲：不再「占血池百分之几」，改「打空了对手几条命」，
#          再开方压缩长尾 —— 打空 0.5 条 → 0.71，打空 2.5 条 → 1.58，
#          头尾差从 5 倍压到 2.2 倍，既保留「谁打得更多」又不让一家爆表。
#       ② 秒伤基准 10 → 20，把这一项拉回「加成项」该有的体量。
#       ③ 顺位项改全程线性（第 1 个死 0 → 最后一个 0.40），
#          再给「活到最后」单独 0.20 —— 原来前 8 名一刀切给 0.05，
#          等于前八名谁先死谁后死完全没区别，赢家也拿不到额外的东西。
#     定标实测（6 局 × 14 球，全散人乱斗，`_工具/诊断_r3.gd`）：
#       中位分 1.052、赢家平均名次 3.0 / 14、最低 0.00（打空 0 伤害又第一个死的）、
#       最高 2.00、平均每局不到 1.5 个球低于 0.5 分；84 个分数里 3 个撞 2.0 硬顶。
#       撞顶是尾部现象，波动大（另一批 6 局是 0 个撞顶、中位 0.99），
#       用户已认可「有波动是正常的」。
const RAT_W_KILL := 0.02
# 伤害项权重，乘在 √(打空几个对手血条) 上 —— 1.0 条命 ≈ 0.60 分
const RAT_W_DMG_RATIO := 0.60
# 抗伤权重 = 「多扛满一条血命值多少分」。0.40 → 0.30（2026-10-31 用户：
# 「把个人和乱斗的抗伤比重调低，不能想象中这样猖狂」），
# 而且口径换成「只算超出自己血条的部分」，扛不满自己一条命 → 0 分。
const RAT_W_ABSORB_RATIO := 0.30
const RAT_W_DPS := 0.20          # ⚠ 文档原值 0.35，用户 2026-10-30 要求砍到 0.20
const RAT_DPS_BASE := 20.0       # ⚠ 10 → 20：10 的时候秒伤项一家独大，见上面那段
const RAT_ORD_SPAN := 0.40       # 顺位项全程线性：第 1 个死 = 0，最后一个 = 0.40
const RAT_ORD_ALIVE := 0.20      # 活到最后的额外奖励（叠在 0.40 之上 = 0.60）

# ⚠ 用户 2026-10-30：「乱斗分数我不希望见到高于 2」。
#   当时的手法是把秒伤项的权重砍下来（0.35 → 0.20），不是给秒伤加边际递减上限
#   —— 用户明确否掉了「按 40 封顶」那套，说「不要加边际收益，只把这个砍了」。
#
#   ⚠ 硬顶【真的会起作用】，不是纯保险：
#     13 球实测钢卷原始 2.60、音速 2.19 被夹到 2.000（第二版公式）；
#     第三版重标定之后 6 局 84 个分数里还有 3 个撞到 2.000（都是钢卷 / 音速
#     那种「又打得多又一秒爆得高」的球）。撞顶就是并列，看着不好看，
#     但用户这条是死命令，宁可并列也不许超过 2。
#     真想让头部几个球重新拉开，得再调权重（削 D 或再削秒伤），
#     但那是用户要拍板的事，AI 不自己动。这里只是兜住「不许超过 2」。
const RAT_MAX := 2.0

# ── 辅助贡献（治疗 / 增伤）── 用户 2026-10-31 要求单独加权
#
#  背景：班尼球是辅助球，但它打出来的伤害天然比输出球低（脉冲火伤害就那么点），
#  只按 D 算它永远垫底 —— 用户原话「赢得漂亮，但是分还是低」。
#  所以给它（以及以后任何会奶人 / 给加成的球）这两个产出单独记分。
#
#  口径（都是「实际产出」，不是估算）：
#    heal_done  = 我给别人（含自己）真奶上去的血，满血溢出的部分不算
#    buff_dealt = 别人靠我的加成【多打出来】的伤害（main.damage 里按增量归因）
#  两张都是「伤害/血量等价值」，所以权重量级要跟 D 项（r₂ 0.00415）挨着，
#  不能离太远 —— 离太远就是夸大，或者低到看不见。
#
#  ⚠ 为什么治疗给 0.006 比伤害的 0.00415 高一点：
#     伤害会打空、会溢出（残血 3 点挨 40 点伤害，39 点是白打），
#     治疗是 100% 落到有用处的，等效上比同点数的伤害更值钱。不是拍脑袋抬价。
#  ⚠ 增伤给 0.005 略高于伤害：那是实打实的伤害，但活儿是别人打的，
#     我只算「多出来的那一截」，按略高于 D 的单价给它刚好。
#  ⚠ 别拍着脑袋改大：这两个数一抬，班尼会立刻窜到第一，用户要的是
#     「明确看出作用」，不是「造一个必赢球」。
const SUP_W_HEAL := 0.006
const SUP_W_BUFF := 0.005



# 这一局该按哪套算
#
#  ⚠ 2026-10-31 改过一版。旧规则是「只要有一个球 team==0 就退回乱斗」，
#     结果用户排了「班尼 + 霰弹 一队、钢卷 散人」，3 个球被判成乱斗，
#     他的原话是「我明明上了队伍，为什么你用的是乱斗标准」。
#     现在的口径：把「没进队的散人」整体当成一方，数一数一共几方，
#     正好两方就是有组织的对打（小组赛），三方以上才是真混战。
#       · 全都没进队                → 1 方  → 乱斗
#       · 一队 + 散人               → 2 方  → 小组   ← 用户遇到的那种
#       · 两个队                    → 2 方  → 小组
#       · 两个队 + 散人 / 三个队     → 3 方  → 乱斗
func _match_kind() -> int:
	# ⚠ 只算参赛者：毛猴不占名额（它是大圣的一部分）
	var pl_mk := players()
	if pl_mk.size() <= 2:
		# 两个球就是单挑，哪怕顺手给某一方挂了个队
		return MATCH_DUEL
	var sides := {}
	var untagged := 0
	for b in pl_mk:
		var t: int = int(b.team)
		if t == 0:
			# team==0 = 没进队。散人之间也互相打（ball_base.is_ally 里 team!=0 才算队友），
			# 但在他自己眼里这就是「我们队 vs 那帮散人」，整体算一方
			untagged += 1
		else:
			sides[t] = true
	var n: int = sides.size() + (1 if untagged > 0 else 0)
	if n == 2:
		return MATCH_SQUAD
	return MATCH_BRAWL


func _match_kind_name() -> String:
	match _match_kind():
		MATCH_DUEL:
			return "单挑 r₁"
		MATCH_SQUAD:
			return "小组 r₂"
		_:
			return "乱斗 r₃"


func _res_width() -> float:
	var tw := 0.0
	for w in RES_COLS:
		tw += float(w)
	return tw


# 死亡顺位 Ord。
# 文档写的是 16 人局：第 1 个死的 Ord=1，活到最后的幸存者 Ord=16。
# 换成 N 个球就是：阵亡的按实际顺位，活到最后的一律按 N 算。
func _death_ord(b) -> int:
	if b.alive:
		return maxi(players().size(), 1)
	return maxi(int(b.death_order), 1)


# 顺位得分 F_ord —— 2026-10-31 改成【全程线性】。
#
# ⚠ 旧版是「前 8 名死亡一律 0.05，第 9 名起才往上爬」，两个毛病：
#   ① 前八名之间先死后死完全没区别 —— 7 球局里所有人都在前八，这一项等于常数；
#   ② 赢家最多也只能拿到 0.05 + 0.18 = 0.23，拉不开和早死者的差距，
#      实测赢家平均只排到第 5 名。
#   现在：第 1 个死的 = 0，第 N 个（也就是活到最后）= RAT_ORD_SPAN，
#   中间按名次线性铺开；活着再额外给 RAT_ORD_ALIVE。
#   这样「多活一会儿」在任何人数下都是同一件事，不用再写分界名次。
func _f_ord(b) -> float:
	var o: int = _death_ord(b)
	var v: float = RAT_ORD_SPAN * float(o - 1) / float(maxi(players().size() - 1, 1))
	if b.alive:
		v += RAT_ORD_ALIVE
	return v


# ── 单挑用的小工具 ─────────────────────────────────────────────

func _duel_foe(b):
	for o in players():
		if o != b:
			return o
	return null


# ── 伤害归一化（用户 2026-10-31 点出来的公平性漏洞）
#
#  问题原话：「总伤害或许有误差，就是 2v2，再秀，也难以比得过 3v3 的总伤害」。
#  原始伤害是个【绝对量】，跟着场上人数涨：2v2 对面一共 200 血，你再猛也就打 200；
#  3v3 对面 300 血，随便摸摸就超过你。拿绝对值直接乘权重，等于人数多的一方白赚。
#
#  口径：换成「我打掉了对方血池的百分之几」。
#     分母 = 我能打到的那些球（也就是「对手」）的血量上限之和
#     1.0 = 把对面的血池整个打空
#  这样 2v2 打掉 100/200 和 3v3 打掉 150/300 都是 0.50，拿一样的分。
#
#  ⚠ 对手怎么算，跟 is_ally 一个口径：team==0 是散人，对谁都是对手；
#    两个散人之间也互相打，所以他们互为对手。按这个走，乱斗和分队都统一，
#    不用写两套。
#  ⚠ 用【血量上限】不用当前血量：当前血量会随战况缩水，分母一变，
#    同一份伤害在不同时刻值不同的分，那才是真不公平。
func _is_foe_of(b, o) -> bool:
	if o == null or o == b:
		return false
	if int(b.team) == 0 or int(o.team) == 0:
		return true
	return int(o.team) != int(b.team)


# 对手血池总量（我能打的血一共有多少）
func _dmg_pool(b) -> float:
	var s := 0.0
	for o in players():
		if _is_foe_of(b, o):
			s += maxf(float(o.max_hp), 1.0)
	if s < 1.0:
		# 场上没有对手（单球局 / 全挤在一个队）—— 给个兜底，别让分母除出天量
		return 100.0
	return s


# 打掉对方血池的百分比。1.0 = 全清
func _dmg_norm(b) -> float:
	return float(b.dmg_dealt) / _dmg_pool(b)


# ── 我方人数（含自己）── 用户 2026-10-31 第二刀
#
#  原话：「你需要改变一个误区，你也要考虑到队伍里有几人，
#        你们有三人，那你的输出为 50 左右就是很棒的」
#
#  光看「占对面血池的百分比」还不够：对面 280 血是三个人一起在啃的，
#  一个人啃掉 40% 已经超过他该分的那一份（1/3 ≈ 33%）了。
#  所以伤害分要再除以「公平份额」= 血池 ÷ 我方人数：
#      伤害得分 = 伤害占比 × 我方人数
#  这样「刚好平分」在任何人数下都是 1.0 分：2v2 打 50%、3v3 打 33%、
#  4v4 打 25% 全是 1.0；打到 1.5 倍份额就是 1.5。
#
#  ⚠ 算的是【开局时的人数】，不按中途阵亡缩水：队友先死不该让活着的那个
#    突然背更重的分母，那会让分数随战况乱跳。
#  ⚠ 散人（team==0）自己算一方 = 1，乱斗里就是这个值，等于不放大。
func _side_count(b) -> int:
	var t: int = int(b.team)
	if t == 0:
		return 1
	var n := 0
	for o in players():
		if int(o.team) == t:
			n += 1
	return maxi(n, 1)


# 伤害得分：占对面血池的百分比 × 我方人数 = 「做到了自己那份的几倍」
func _dmg_share(b) -> float:
	return _dmg_norm(b) * float(_side_count(b))


# 打空了对手几条命：1.0 = 打掉了一个「平均对手」的整条血条。
# 用来把伤害换算成人类看得懂的量 —— 乱斗 r₃ 的伤害项走这个口径。
#
# ⚠ 为什么不直接用 _dmg_share：那个是「份额」，1.0 = 刚好吃掉自己那一份，
#   量纲是给 2v2 / 3v3 定的。乱斗里 14 个人互相打，`_side_count` 恒为 1，
#   大部分球只打掉血池的 3%~22%，分数全挤在 0.03~0.22 这一段，看着像没得分。
#   换成「打空了几条命」之后，分母小了一个量级，数字落到人类看得懂的区间。
func _dmg_heads(b) -> float:
	var cnt := 0
	for o in players():
		if _is_foe_of(b, o):
			cnt += 1
	if cnt <= 0:
		return 0.0
	return float(b.dmg_dealt) / (_dmg_pool(b) / float(cnt))


# 单挑里我赢没赢。
# 正常情况下这游戏不死人不结算，所以九成情况就是「我还活着 = 我赢」。
# 但要兜两个例外：
#   ① 同一帧互相打死 → 看谁死得晚（death_order 大的后死，后死的赢）
#   ② 限时局（time_limit > 0）到点双方都活着 → 按剩余血量百分比判
func _duel_won(b) -> bool:
	var foe = _duel_foe(b)
	if foe == null:
		return true
	if b.alive and not foe.alive:
		return true
	if not b.alive and foe.alive:
		return false
	if b.alive and foe.alive:
		var mine: float = float(b.hp) / maxf(float(b.max_hp), 1.0)
		var theirs: float = float(foe.hp) / maxf(float(foe.max_hp), 1.0)
		return mine >= theirs
	return int(b.death_order) > int(foe.death_order)


# ── 抗伤计分口径（用户 2026-10-31 拍板）
#
#  原话：「把个人和乱斗的抗伤比重调低，不能想象中这样猖狂，
#        不过要奖励承受大量伤害的球，可以换成把超过本体血条部分的伤害转为抗伤权重」
#
#  为什么这么改：抗伤原样计分有两个毛病 ——
#    ① 它跟「扣血少说明操作好」直接打架：打得干净 → 挨得少 → 抗伤分低，
#       等于同一件事被奖一次（剩余血量）又罚一次（抗伤）。
#    ② 有减伤的球能扛出 1.5~2.5 倍血量，数字大得能盖过输出项。
#  现在只看【超出自己一条血命的量】：扛满自己这条命是「本就该扛的」，不算功劳；
#  超过一条命的部分，是靠减伤 / 回血多续出来的，那才是真本事。
#
#  返回的是「多扛了几条命」：扛了 2 倍血量 → 1.0；扛不到自己血量 → 0。
#
#  ⚠ 死了的球这份【只算一半】。
#    不拦的话，2026-10-30 那个回归会从新口径溜回来：
#    龙卷球扛了 280.9（自己只有 110 血）然后输掉，靠 0.187 的过剩抗伤
#    反超赢家耄耋球（1.046 > 0.997）—— 用户当时的结论是「那不是扛得好，
#    是被打得只能挨」。扛完还站着才算承压，扛到自己没命了算被压垮。
func _absorb_extra(b) -> float:
	var cap: float = maxf(float(b.max_hp), 1.0)
	var extra: float = maxf(float(b.dmg_absorbed) - cap, 0.0) / cap
	if not b.alive:
		extra *= 0.5
	return extra


# H_adj：只有赢家算「这条命还剩多少」，输家这一项【直接不计，归零】。
#
# ⚠⚠ 文档原规定是【赢 → 自身剩余血% ; 输 → 1 − 敌方剩余血%】。
#    那条等于奖励输家：对手剩得越少，输家拿得越高。
#    2026-10-30 用户实测抓到「胜者 Rating 反而比败者低」，例子：
#    耄耋险胜剩 6.8/100，龙卷惜败，结果龙卷拿 H=0.932、耄耋只拿 H=0.068，
#    一项就拉开 0.328 分，把胜负彻底翻过来。
#    用户拍板：输家不从剩余血量里获利，这项归零（不是算成 0，是不参与）。
#    别再照文档原样改回去。
func _r1_hp_adj(b) -> float:
	if not _duel_won(b):
		return 0.0
	return clampf(float(b.hp) / maxf(float(b.max_hp), 1.0), 0.0, 1.0)


# Hit：技能命中率。钢卷 / 剑客 / 焰苇按约定不统计（skill_accuracy() 返回 -1），
# 用户拍板这三球这一项按满分 1.0 给 —— 「没有主动技能就算不扣分」
func _r1_hit(b) -> float:
	var acc: float = b.skill_accuracy()
	if acc < 0.0:
		return 1.0
	return clampf(acc, 0.0, 1.0)


# 翻盘系数 B。文档只认两种反转，其余一律 1.0
func _r1_b(b) -> float:
	if _duel_won(b):
		if b.pct_behind_max > 0.0:
			return 1.0 + R1_COMEBACK * float(b.pct_behind_max)
	elif b.pct_lead_max > 0.0:
		return 1.0 - R1_COMEBACK * float(b.pct_lead_max)
	return 1.0


func _r1_base(b) -> float:
	var tm: float = R1_TIME_BASE / maxf(game_time, R1_TIME_FLOOR)
	# 抗伤只按「超出自身上限的那部分」算，见 _absorb_extra 上面那段。
	# 以前是 min(T, max_hp) 封顶 —— 封顶之后「扛满一条命」照样拿满 0.12，
	# 等于奖励挨打。现在扛满一条命是 0 分。
	return R1_W_DMG * _dmg_share(b) \
		+ R1_W_ABSORB * _absorb_extra(b) \
		+ R1_W_HP * _r1_hp_adj(b) \
		+ R1_W_TIME * tm \
		+ R1_W_HIT * _r1_hit(b)


func _r1(b) -> float:
	var mult: float = R1_WIN_MULT if _duel_won(b) else R1_LOSE_MULT
	return _r1_base(b) * _r1_b(b) * mult * R1_SCALE


# ── 小组赛 ─────────────────────────────────────────────────────

func _r2_surv(b) -> float:
	if b.alive:
		return R2_SURV_ALIVE + R2_SURV_ALIVE_K * clampf(
			float(b.hp) / maxf(float(b.max_hp), 1.0), 0.0, 1.0)
	return R2_SURV_DEAD


func _r2(b) -> float:
	# ⚠ 这里【没有对局时长项】，以后也不要加。
	#   60 秒分水岭只属于单挑 r₁（用户 2026-10-30 明说「只有单挑会用到 60 秒这个，
	#   其他的不需要」）。小组赛按文档原文就只有 K / D / T / S 四项。
	# ⚠ D 这一项 2026-10-31 换成了归一化口径（打掉对方血池的百分比），
	#   不再直接乘原始伤害 —— 原因见 _dmg_pool 上面那段。
	var base: float = R2_W_KILL * float(b.kills) \
		+ R2_W_DMG_RATIO * _dmg_share(b) \
		+ R2_W_ABSORB_RATIO * _absorb_extra(b) \
		+ R2_W_SURV * _r2_surv(b)
	return base * R2_SCALE


# ── 乱斗 ───────────────────────────────────────────────────────

func _r3(b) -> float:
	# ⚠ 这里【没有对局时长项】，以后也不要加。
	#   60 秒分水岭只属于单挑 r₁（用户 2026-10-30 明说「只有单挑会用到 60 秒这个，
	#   其他的不需要」）。
	# ⚠ 但有 D 项 —— 用户 2026-10-31 亲自要求加的，文档原文没有，别删。
	# ⚠ 伤害项走「打空几条命 + 开方压缩」，不走 r₁/r₂ 那套份额，原因见常量那段。
	var v: float = RAT_W_KILL * float(b.kills) \
		+ RAT_W_DMG_RATIO * sqrt(maxf(_dmg_heads(b), 0.0)) \
		+ RAT_W_ABSORB_RATIO * _absorb_extra(b) \
		+ RAT_W_DPS * (float(b.dps_peak) / RAT_DPS_BASE) \
		+ _f_ord(b)
	return clampf(v, 0.0, RAT_MAX)


# ── 辅助分：治疗 + 增伤。三套公式都加，加在各自的公式外面
#   ⚠ 不统计辅助产出的球（绝大多数球）这两个字段恒为 0，加了个寂寞 —— 所以不用分支。
#   班尼球是第一个吃这条的球，但接口是通用的：以后哪个球会奶人 / 给加成都自动生效。
func _r_support(b) -> float:
	if b == null:
		return 0.0
	return SUP_W_HEAL * float(b.heal_done) + SUP_W_BUFF * float(b.buff_dealt)


# 结算排序和显示统一走这里，按这一局的形态自动挑公式
func _ball_rating(b) -> float:
	var sup: float = _r_support(b)
	match _match_kind():
		MATCH_DUEL:
			return _r1(b) + sup
		MATCH_SQUAD:
			return _r2(b) + sup
		_:
			# 乱斗有「不许超过 2」的死命令，加了辅助分之后要再过一次硬顶，
			# 不然辅助球能绕过 _r3 里那道夹子
			return minf(_r3(b) + sup, RAT_MAX)


# 「第 3 个阵亡」/「存活」——列表和详情共用
func _ord_text(b) -> String:
	if b.alive:
		return "存活"
	return "第 %d 个" % int(b.death_order)


# 名单按 Rating 从高到低（手写插入排序，名单一般就几个球，够用）
func _res_ranked() -> Array:
	var rank: Array = players().duplicate()
	var i := 1
	while i < rank.size():
		var cur = rank[i]
		var j := i - 1
		while j >= 0 and _ball_rating(rank[j]) < _ball_rating(cur):
			rank[j + 1] = rank[j]
			j -= 1
		rank[j + 1] = cur
		i += 1
	return rank


# 面板外壳：定位、缩放、底板。名单页和详情页共用，宽度一致所以翻页不会跳
func _res_frame(tw: float, h: float) -> Control:
	# 窄屏：居中摆在场地里，球多了往上挪，别压到底部的按钮
	# 宽屏：result_ui 只是中间那条 1080 宽的竖条，得按 world_zoom 把表放大并对准场地
	var s := 1.0
	var px: float = (VIEW_SIZE.x - tw) * 0.5
	var py := 1120.0
	if wide:
		s = clampf(world_zoom * 0.64, 1.0, 1.6)
		var c: Vector2 = arena_screen.get_center() - origin
		px = c.x - tw * s * 0.5
		py = c.y + 120.0
		# 别把「再来一局」那两个按钮压住
		py = minf(py, view_size.y - 250.0 - h * s - 24.0)
	elif py + h > 1628.0:
		py = maxf(676.0, 1628.0 - h)

	var wrap := Control.new()
	wrap.position = Vector2(px, py)
	wrap.scale = Vector2(s, s)
	wrap.size = Vector2(tw, h)
	result_ui.add_child(wrap)
	res_wrap = wrap

	var panel := Panel.new()
	panel.position = Vector2(-26.0, 0.0)
	panel.size = Vector2(tw + 52.0, h)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.065, 0.085, 0.95)
	sb.border_color = Color(1, 1, 1, 0.10)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(20)
	panel.add_theme_stylebox_override("panel", sb)
	wrap.add_child(panel)
	return wrap


# 一格文字。宽度写死，对齐方式自己指定——名单和详情都靠它拼
func _res_cell(text: String, w: float, fs: int, col: Color,
		align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := _label(text, fs, col)
	l.custom_minimum_size = Vector2(w, 0)
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


# 血量条：底槽 + 按比例撑开的填充。死了就是灰的
func _res_hpbar(b) -> Control:
	var host := Panel.new()
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.custom_minimum_size = Vector2(0, 26)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("#23262e")
	bg.set_corner_radius_all(8)
	host.add_theme_stylebox_override("panel", bg)

	var ratio: float = clampf(b.hp / maxf(b.max_hp, 0.001), 0.0, 1.0)
	if ratio > 0.001:
		var fill := Panel.new()
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fsb := StyleBoxFlat.new()
		fsb.bg_color = b.color if b.alive else Color("#5c5c66")
		fsb.set_corner_radius_all(8)
		fill.add_theme_stylebox_override("panel", fsb)
		fill.anchor_bottom = 1.0
		fill.anchor_right = ratio
		host.add_child(fill)
	return host


# 一个小圆点，给球名做颜色标识
func _res_dot(col: Color, d: float) -> Control:
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.custom_minimum_size = Vector2(d, d)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(d * 0.5))
	p.add_theme_stylebox_override("panel", sb)
	return p


func _make_result_table() -> void:
	if result_ui == null:
		return
	# 换页时把旧面板整个换掉。先 remove_child 再 queue_free，
	# 否则 queue_free 是延迟的，新旧两块会在同一位置叠一帧
	if res_wrap != null and is_instance_valid(res_wrap):
		result_ui.remove_child(res_wrap)
		res_wrap.queue_free()
	res_wrap = null
	if res_open != null and not is_instance_valid(res_open):
		res_open = null
	if res_open == null:
		_make_result_list()
	else:
		_make_result_detail(res_open)


# ── 名单页 ────────────────────────────────────────────────────
func _make_result_list() -> void:
	var tw := _res_width()
	var rank: Array = _res_ranked()
	var h: float = 28.0 + 62.0 + 48.0 + 4.0 + RES_ROW_H * float(rank.size()) + 24.0

	var wrap: Control = _res_frame(tw, h)

	var box := VBoxContainer.new()
	box.position = Vector2(0.0, 28.0)
	box.add_theme_constant_override("separation", 0)
	wrap.add_child(box)

	# 标题右边挂一个当前用的赛事标准，省得分不清这一局按哪套算
	var trow := HBoxContainer.new()
	trow.custom_minimum_size = Vector2(0, 62)
	trow.add_theme_constant_override("separation", 12)
	trow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(trow)

	var title := _label("对局数据", 34, Color("#ecedf2"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	trow.add_child(title)

	var kind := _label(_match_kind_name(), 24, Color("#8a8c96"))
	kind.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	kind.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	kind.mouse_filter = Control.MOUSE_FILTER_IGNORE
	trow.add_child(kind)

	var head := HBoxContainer.new()
	head.custom_minimum_size = Vector2(0, 48)
	head.add_theme_constant_override("separation", 0)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)
	var hc := Color("#71717c")
	head.add_child(_res_cell("名次", RES_COLS[0], 22, hc, HORIZONTAL_ALIGNMENT_CENTER))
	head.add_child(_res_cell("球", RES_COLS[1], 22, hc))
	head.add_child(_res_cell("剩余血量", RES_COLS[2] + RES_COLS[3], 22, hc))
	head.add_child(_res_cell("阵亡顺位", RES_COLS[4], 22, hc, HORIZONTAL_ALIGNMENT_CENTER))
	head.add_child(_res_cell("Rating", RES_COLS[5], 22, hc, HORIZONTAL_ALIGNMENT_RIGHT))
	head.add_child(_res_cell("", RES_COLS[6], 22, hc))

	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.10)
	line.custom_minimum_size = Vector2(0, 2)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(line)

	var place := 0
	for b in rank:
		place += 1
		box.add_child(_res_ball_row(b, place))


# 一行：整条都是按钮，点哪儿都能进详情
func _res_ball_row(b, place: int) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, RES_ROW_H)
	btn.focus_mode = Control.FOCUS_NONE

	var clear := StyleBoxFlat.new()
	clear.bg_color = Color(0, 0, 0, 0)
	clear.set_corner_radius_all(12)
	var hot := StyleBoxFlat.new()
	hot.bg_color = Color(1, 1, 1, 0.07)
	hot.set_corner_radius_all(12)
	btn.add_theme_stylebox_override("normal", clear)
	btn.add_theme_stylebox_override("hover", hot)
	btn.add_theme_stylebox_override("pressed", hot)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.pressed.connect(_open_result_detail.bind(b))

	# 内容放一层 HBox 铺满按钮，全部 IGNORE 掉鼠标，点击照旧落到按钮上
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 0)
	btn.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var is_dim: bool = not b.alive
	var num_col := Color("#5c5c66") if is_dim else Color("#dcdce4")
	var name_col: Color = Color("#5c5c66") if is_dim else b.color

	row.add_child(_res_cell("%d" % place, RES_COLS[0], 26, num_col,
		HORIZONTAL_ALIGNMENT_CENTER))

	var nmbox := HBoxContainer.new()
	nmbox.custom_minimum_size = Vector2(RES_COLS[1], 0)
	nmbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nmbox.add_theme_constant_override("separation", 14)
	nmbox.add_child(_res_dot(name_col, 18.0))
	var nm: String = str(b.display_name)
	if b.team != 0:
		nm += " · %d队" % b.team
	nmbox.add_child(_res_cell(nm, RES_COLS[1] - 18.0 - 14.0, 28, name_col))
	row.add_child(nmbox)

	var marg := MarginContainer.new()
	marg.custom_minimum_size = Vector2(RES_COLS[2], 0)
	marg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marg.add_theme_constant_override("margin_top", 19)
	marg.add_theme_constant_override("margin_bottom", 19)
	marg.add_theme_constant_override("margin_right", 16)
	marg.add_child(_res_hpbar(b))
	row.add_child(marg)

	row.add_child(_res_cell(_fmt_hp(b.hp), RES_COLS[3], 28, num_col,
		HORIZONTAL_ALIGNMENT_RIGHT))
	# 阵亡顺位：活到最后的写「存活」，其余写第几个倒下的
	var ord_col := Color("#8fa08f") if b.alive else Color("#8a7f7f")
	row.add_child(_res_cell(_ord_text(b), RES_COLS[4], 26, ord_col,
		HORIZONTAL_ALIGNMENT_CENTER))
	# 单局 Rating：越亮越高，一眼看出谁这局最猛
	row.add_child(_res_cell("%.3f" % _ball_rating(b), RES_COLS[5], 28,
		Color("#5c5c66") if is_dim else Color("#e8d9a8"),
		HORIZONTAL_ALIGNMENT_RIGHT))
	row.add_child(_res_cell("›", RES_COLS[6], 32, Color("#6a6c78"),
		HORIZONTAL_ALIGNMENT_RIGHT))
	return btn


# ── 详情页 ────────────────────────────────────────────────────
func _open_result_detail(b) -> void:
	res_open = b
	_make_result_table()


func _close_result_detail() -> void:
	res_open = null
	_make_result_table()


# 详情十一项（有辅助产出的球再多两项到三项）。口径：
#   对局时长 = 整局总时长（不是这个球活了多久）
#   等效抗伤 = 挨的伤害在减伤前是多少，每一下按挨打前剩余血量封顶
#   技能命中率 = 打到过人的发起次数 / 总发起次数，被动光环不算发起
#   最大与敌血量差距 = 全程「自己血量 - 场上最高血量」的最大值，有符号，被压着打就是负的
#   治疗量 / 增伤贡献 = 只有真产出过的球才显示（班尼球），见 _r_support
func _res_detail_rows(b) -> Array:
	var rows: Array = []
	rows.append(["造成伤害", _fmt_hp(b.dmg_dealt)])
	# 光是「造成伤害 123.4」看不出这份伤害有多重 —— 2v2 里 123 是打空了对面六成血，
	# 13 球乱斗里 123 只是刮了个零头。把占比摆出来，评分怎么来的就看得懂了。
	#   2v2 / 3v3 走「对面队伍血池」，乱斗走「全场的对手血池」，同一个算法
	rows.append(["伤害占对手血池", "%.1f%%（对手共 %s 血）" % [
		_dmg_norm(b) * 100.0, _fmt_hp(_dmg_pool(b))]])
	# 「占了多少血池」还是绝对数，看不出这份伤害对自己这队算多算少 ——
	# 3 人队里对面 292 血是三个人一起啃的，一个人啃掉 40% 已经是分内那一份的 1.2 倍了。
	# 所以再给一行「份额」= 占比 × 我方人数，1.00 份 = 刚好平分，评分里的伤害项就是它。
	var sc: int = _side_count(b)
	var share_txt: String = "%.2f 份" % _dmg_share(b)
	if sc > 1:
		share_txt += "（%d 人队，平分 1.00）" % sc
	rows.append(["伤害份额", share_txt])
	# 乱斗 r₃ 的伤害项走的是这一个量（份额 × 对手个数，开方压缩），不是上面那行份额。
	# 摆出来省得用户看乱斗分数时对不上账。
	rows.append(["折合打空对手血条", "%.2f 条" % _dmg_heads(b)])
	rows.append(["等效抗伤", _fmt_hp(b.dmg_absorbed)])
	rows.append(["击杀人头数", str(b.kills)])
	rows.append(["阵亡顺位", _ord_text(b)])
	rows.append(["对局时长", "%.1f 秒" % game_time])

	var acc: float = b.skill_accuracy()
	if acc < 0.0:
		# 钢卷（没主动技能）和焰苇（按约定不统计）都走这一条
		rows.append(["技能命中率", "—（不统计）"])
	else:
		rows.append(["技能命中率", "%.1f%%（%d / %d）" %
			[acc * 100.0, b.skill_hit, b.skill_cast]])

	if is_finite(b.hp_max_gap):
		var g: float = float(b.hp_max_gap)
		rows.append(["最大与敌血量差距", ("+%.1f" % g) if g > 0.0 else ("%.1f" % g)])
	else:
		rows.append(["最大与敌血量差距", "—"])

	rows.append(["最大秒伤", _fmt_hp(b.dps_peak)])
	rows.append(["自身剩余血量", "%s / %s" % [_fmt_hp(b.hp), _fmt_hp(b.max_hp)]])

	# 辅助产出：没产出过就整段不出现，别的球还是九项
	if float(b.heal_done) > 0.0:
		rows.append(["治疗量", _fmt_hp(b.heal_done)])
	if float(b.buff_dealt) > 0.0:
		rows.append(["增伤贡献", _fmt_hp(b.buff_dealt)])
	if float(b.heal_done) > 0.0 or float(b.buff_dealt) > 0.0:
		rows.append(["其中计入评分", "+%.3f" % _r_support(b)])
	return rows


func _make_result_detail(b) -> void:
	var tw := _res_width()
	var rows: Array = _res_detail_rows(b)
	var h: float = 24.0 + 96.0 + 2.0 + 56.0 * float(rows.size()) + 24.0

	var wrap: Control = _res_frame(tw, h)

	var box := VBoxContainer.new()
	box.position = Vector2(0.0, 24.0)
	box.add_theme_constant_override("separation", 0)
	wrap.add_child(box)

	var head := HBoxContainer.new()
	head.custom_minimum_size = Vector2(0, 96)
	head.add_theme_constant_override("separation", 20)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)

	var back := Button.new()
	back.text = "‹ 返回"
	back.focus_mode = Control.FOCUS_NONE
	back.custom_minimum_size = Vector2(150, 64)
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	back.add_theme_font_override("font", font)
	back.add_theme_font_size_override("font_size", 28)
	back.pressed.connect(_close_result_detail)
	head.add_child(back)

	var nmbox := VBoxContainer.new()
	nmbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nmbox.add_theme_constant_override("separation", 2)
	nmbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(nmbox)

	var nm := _label(str(b.display_name), 40,
		b.color if b.alive else Color("#6a6a74"))
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nmbox.add_child(nm)

	# 第二行：单局 Rating + 这一局按哪套公式算的
	var sub := _label("Rating %.3f　·　%s" % [_ball_rating(b), _match_kind_name()], 24,
		Color("#e8d9a8") if b.alive else Color("#8a7f7f"))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nmbox.add_child(sub)

	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.10)
	line.custom_minimum_size = Vector2(0, 2)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(line)

	for r in rows:
		var row := HBoxContainer.new()
		row.custom_minimum_size = Vector2(0, 56)
		row.add_theme_constant_override("separation", 0)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(row)
		row.add_child(_res_cell(str(r[0]), tw * 0.52, 26, Color("#8a8c96")))
		row.add_child(_res_cell(str(r[1]), tw * 0.48, 30, Color("#e9eaef"),
			HORIZONTAL_ALIGNMENT_RIGHT))


func _show_result() -> void:
	if result_ui:
		return
	# 战斗音到此为止（音符球的曲子、防空警报、循环铺底一律停），
	# 但 keep_music=true 保住 _play_win_music() 刚起的获胜曲 / 阵亡曲
	stop_all_audio(true)

	# 通用结算短句：只在没有专属曲在放时才响（不抢曼巴曲风头）
	if _music_player == null or not _music_player.playing:
		if winner_side != null:
			sfx_auto("result_win", -5.0, 0.0, 0)

	result_ui = Control.new()
	result_ui.position = origin
	result_ui.size = Vector2(VIEW_SIZE.x, view_size.y)
	result_ui.theme = ui_theme
	add_child(result_ui)

	_make_result_table()

	# ── 对局码：每把结束都给一个，想重放就在名单页填同一段
	#   ⚠ 2026-12-14 起码里带名单（812345@音速球,石头球）：
	#     别人机器上、或者你先换了上场名单，填进去照样能复现同一场
	var code: String = _seed_code()
	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 20)
	seed_row.position = Vector2(VIEW_SIZE.x * 0.5 - 380, view_size.y - 330)
	seed_row.custom_minimum_size = Vector2(760, 0)
	result_ui.add_child(seed_row)

	var seed_lab := _label("对局码：%s" % (code if code != "" else "—"), 22, Color("#d8f04a"))
	seed_lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seed_lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	seed_lab.clip_text = false
	seed_row.add_child(seed_lab)

	var copy_btn := _ghost_btn("复制对局码", 24)
	copy_btn.custom_minimum_size = Vector2(220, 64)
	copy_btn.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(code)
		copy_btn.text = "已复制")
	seed_row.add_child(copy_btn)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 20)
	bar.position = Vector2(VIEW_SIZE.x * 0.5 - 380, view_size.y - 250)
	bar.custom_minimum_size = Vector2(760, 0)
	result_ui.add_child(bar)

	var again := Button.new()
	again.text = "再来一局"
	again.custom_minimum_size = Vector2(0, 84)
	again.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	again.add_theme_font_override("font", font)
	again.add_theme_font_size_override("font_size", 32)
	again.pressed.connect(_restart_same)
	bar.add_child(again)

	var back := Button.new()
	back.text = "返回"
	back.custom_minimum_size = Vector2(0, 84)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.add_theme_font_override("font", font)
	back.add_theme_font_size_override("font_size", 32)
	back.pressed.connect(_open_setup)
	bar.add_child(back)


func _close_result() -> void:
	# 关掉结算页时把翻页状态一起清干净：下次开局还是从名单页进
	res_open = null
	res_wrap = null
	if result_ui:
		result_ui.queue_free()
		result_ui = null


func _restart_same() -> void:
	_close_result()
	start_battle()


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l




func request_mimic(owner) -> void:
	mimic.request(owner)
