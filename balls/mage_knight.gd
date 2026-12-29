extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  法战球 —— 两个攻击模组，互斥
#
#  ① 连续刺拳（主要攻击方式）
#     敌人靠近、进入攻击范围就发动。随机从四张图里挑招式，前三个播得很快，
#     招与招之间只隔 0.1 秒左右 —— 前一下还没播完下一拳已经出去了，
#     所以画面是「叠着打」的连击感。每一拳按自己那套形状各自结算伤害，
#     打中就在目标身上放一朵打击特效（parry / hit-spark 随机）。
#     触发：`punch_range`（球面到球面）
#
#  ② 屏障斩（防御反应）
#     **只在「名单里的可阻挡物」靠近并进入格挡范围时才挥**，
#     不再「有人贴脸就砍」（用户 2026-10-31 明确改的）。
#     挥剑打身前一片 + 立一道弧形屏障，屏障跟随并自动转向最近的威胁。
#     触发：`trigger_range` 内出现朝自己飞来的火球 / 霰弹 / 巨石
#
#  ③ 互斥：屏障在场 → 不出拳；连击没打完 → 不立屏障。同一时间只跑一个模组。
#
#  ④ 屏障斩生效期间自带免伤（`barrier_dr`，默认 50%）：张着屏障的时候被打，
#     伤害打折；屏障一收立刻恢复原样。走基类 `damage_mult()` 的统一口径。
#
#  ⚠⚠ 两个模组的「生效范围」都和「贴图大小」绑在同一个数上：
#     屏障 = `barrier_scale`（锚点取月牙弧的曲率中心，压在球心上）
#     刺拳 = `punch_scale`（锚点取各招「手」的位置，判定 = 贴图量出来的 reach/half）
#     调一个数，贴图和真正打得到的范围一起变，不会错位。
# ═══════════════════════════════════════════════════════════════

# ── 屏障特效
const FX_SHEET := "res://特效/sheets/melee/096_scythe-reap.png"
# ⚠⚠ 所有贴图都必须 preload，不能等到 _draw() 里再 load()：
#   运行期第一次 load 出来的 CompressedTexture2D，在【同一帧】的绘制里
#   GPU 还没传完数据，采样会返回纯白 —— 表现就是第一帧炸出一块白方块。
#   preload 是脚本编译期完成的，等真开始画时早就准备好了。
const TEX_FX := preload("res://特效/sheets/melee/096_scythe-reap.png")
const TEX_SPARK := preload("res://特效/sheets/impacts/075_hit-spark.png")
const TEX_PARRY := preload("res://特效/sheets/impacts/077_parry.png")
const FX_FW := 184.0
const FX_FH := 116.0
const FX_COLS := 7
const FX_FORM := 18
const FX_END := 45
const FX_FORM_FPS := 70.0       # 形成段：快（斩出来的，0.26 秒成形）
const FX_FADE_FPS := 14.0       # 散场段：慢（1.93 秒化掉）
# ⚠ 锚点 = 月牙弧的【曲率中心】（帧 18 最小二乘拟合圆）+ 弧半径。
#   这两个数决定「贴图大小 = 生效范围」，别凭感觉改
const FX_CX := 90.3
const FX_CY := 45.4
const FX_R0 := 49.1             # 贴图缩放 1.0 时，月牙中线弧的半径
const FX_TILT := -PI * 0.5      # 贴图月牙凸面朝下，转 -90° 让它朝屏障方向

# ── 格挡火花 / 打击特效
const SPARK_SHEET := "res://特效/sheets/impacts/075_hit-spark.png"
const SPARK_FW := 136.0
const SPARK_FH := 80.0
const SPARK_COLS := 4
const SPARK_FRAMES := 16
const SPARK_FPS := 22.0         # 30fps 时整朵 0.1 秒就烧完，看不清；压到 22fps = 0.73 秒
const SPARK_AX := 45.3
const SPARK_AY := 47.0
const SPARK_GATE := 0.07        # 连续命中（激光）时的最小间隔

const PARRY_SHEET := "res://特效/sheets/impacts/077_parry.png"
const PARRY_FW := 200.0
const PARRY_FH := 112.0
const PARRY_COLS := 5
const PARRY_FRAMES := 26        # 27 帧以后全空
const PARRY_AX := 99.5          # 帧 0 的几何中心（这个素材非常对称）
const PARRY_AY := 65.5
const IMPACT_FPS := 42.0        # 打击特效用原速 1.4 倍，才够「脆」

# ── 刺拳四招
# ⚠ 每个数字都是量出来的（`_工具/量拳素材.py`），别凭感觉改：
#   fw/fh/cols   单帧尺寸与列数（读自 json）
#   frames       可见帧数（图集尾部那些全空帧不算）
#   ax/ay        「手」的位置（= 招式从哪儿甩出去）。绘制时把这个点压在球心上
#   tilt         贴图默认朝向要补的角度（突刺本来就朝右=0；上勾朝上，要补 +90°）
#   reach/half   判定：够多远（贴图像素）、半角多少度
#                ⚠ reach 的口径（2026-10-31 定）：**面积峰值那一帧**里，
#                  离锚点最远的可见像素（alpha>8）。不是全程最远 —— 全程最远
#                  基本都出现在快消失的收尾帧（突刺 f10 只剩 400px 还伸到 141），
#                  拿它当判定会有「隔空打人」的感觉。伤害就在峰值帧结算，
#                  判定就该等于那一帧看得见的范围。
#                  逐帧数据见 `_工具/量拳素材.py`。
#   impact       打中的那一帧 = 可见面积峰值帧
const M_THRUST := 0
const M_UPPER := 1
const M_SPIN := 2
const M_FLURRY := 3

const MOVES := [
	{"sheet": "res://特效/sheets/melee/100_thrust.png", "fw": 196.0, "fh": 76.0, "cols": 4,
		"frames": 19, "fps": 30.0, "ax": 30.0, "ay": 41.0, "tilt": 0.0,
		"reach": 111.0, "half": 16.0, "impact": 3, "fast": true},
	{"sheet": "res://特效/sheets/melee/101_uppercut.png", "fw": 132.0, "fh": 128.0, "cols": 6,
		"frames": 19, "fps": 30.0, "ax": 62.0, "ay": 108.0, "tilt": PI * 0.5,
		"reach": 91.0, "half": 42.0, "impact": 3, "fast": true},
	{"sheet": "res://特效/sheets/melee/098_spin-slash.png", "fw": 208.0, "fh": 104.0, "cols": 4,
		"frames": 22, "fps": 30.0, "ax": 104.0, "ay": 62.0, "tilt": 0.0,
		"reach": 64.0, "half": 180.0, "impact": 6, "fast": true, "center": true},
	{"sheet": "res://特效/sheets/melee/092_dagger-flurry.png", "fw": 148.0, "fh": 104.0, "cols": 5,
		"frames": 28, "fps": 30.0, "ax": 32.0, "ay": 63.0, "tilt": 0.0,
		"reach": 93.0, "half": 30.0, "impact": 13, "fast": false},
]

# 四招的贴图，顺序与 MOVES 一一对应（preload 的原因见上面 TEX_FX 那段注释）
const MOVE_TEX := [
	preload("res://特效/sheets/melee/100_thrust.png"),
	preload("res://特效/sheets/melee/101_uppercut.png"),
	preload("res://特效/sheets/melee/098_spin-slash.png"),
	preload("res://特效/sheets/melee/092_dagger-flurry.png"),
]

# 四招各自的挥拳声（跟 MOVES 顺序一一对应）+ 播放增益 dB
# ⚠ 长度按默认速度裁在特效寿命内（swing_a/b 0.244s、c 0.286s、d 0.389s），
#   用户调 punch_speed 时靠 _strike_speed_k() 同步改 pitch，音效跟着特效一起变快变慢
const SWING_KEYS := ["mage_swing_a", "mage_swing_b", "mage_swing_c", "mage_swing_d"]
const SWING_DB := [4.0, 1.0, 5.0, 2.0]

# ── 屏障「活着」的那点流动感
const FLOW_COL := Color("#cfe4ff")
const FLOW_BANDS := 40                  # 段数少了会变成一圈虚线
const FLOW_DOTS := 7
const FLOW_SPIN := 0.22
# ⚠ 流动层必须画在【月牙亮边外面】：月牙本体占 0.71R ~ 1.22R，
#   画在 R 上等于白点落在白边上，肉眼看不见
const FLOW_R_K := 1.28

# ── 球体配色
const BODY_DARK := Color("#241d47")
const BODY_MID := Color("#3a2f6d")
const BODY_LIT := Color("#54449c")
const BODY_HI := Color("#7a68cc")
const RUNE := Color("#e8c66a")
const CRYSTAL := Color("#e6ecff")

# ── 可调参数
var slash_damage := 2.0        # 屏障斩 · 斩击伤害
var swing_range := 240.0       # 屏障斩 · 最低够到多远
var barrier_arc := 150.0       # 屏障斩 · 张角，度
var barrier_life := 2.0        # 屏障存在几秒
var barrier_cd := 8.0          # 屏障斩冷却
var barrier_scale := 2.8       # ★ 屏障大小（贴图 + 生效半径同一个数）
var barrier_track := 300.0     # 屏障跟随转向速度，度/秒
var trigger_range := 420.0     # 格挡 · 可阻挡物多近算「进入格挡范围」
var barrier_dr := 0.5          # 屏障斩生效期间的免伤比例（0.5 = 免伤 50%）
var spark_size := 2.2          # 格挡火花大小
var flow_strength := 1.0       # 屏障流动感强度（0 = 关掉）

var punch_damage := 0.6        # 连续刺拳 · 每拳伤害
var punch_count := 6           # 连续刺拳 · 一套几拳
var punch_gap := 0.13          # 连续刺拳 · 拳与拳之间隔几秒
var punch_combo_gap := 0.8     # 连续刺拳 · 两套之间歇几秒
var punch_range := 260.0       # 连续刺拳 · 多近的敌人算「进入攻击范围」
var punch_scale := 1.5         # ★ 刺拳大小（贴图 + 判定范围同一个数）
var sfx_speed := 0.85          # 音效播放速度倍率（2026-12-15 用户要的「倍速条」，<1 更慢更沉）
var punch_speed := 2.6         # 前三招的播放速度倍率
var flurry_speed := 2.4        # 连刺那一招的速度倍率

# ── 运行态（屏障模组）
var cd_t := 0.0
var barrier_t := 0.0
var barrier_ang := 0.0
var fx_t := -1.0
var swings := 0
var sparks: Array = []
var spark_gate := 0.0

# ── 运行态（刺拳模组）
var punching := 0              # 这一套还剩几拳没出
var strike_t := 0.0            # 距下一拳还有多久
var combo_t := 0.0             # 距下一套还有多久
var strikes: Array = []        # 正在播的招式 {mi, t, ang, hit}
var hits: Array = []           # 打击特效 {p, t, ang, parry}
var last_mi := -1
var aim_ang := 0.0
var lunge := Vector2.ZERO      # 出拳那一下的视觉前冲（只动画面，碰撞位置不动）
var combos := 0

# ⚠ 上一帧「物理移动之前」的位置。屏障拦弹时要算球自己这一帧挪了多远：
#   球迎着一颗慢子弹冲过去时，屏障圆心会被自己带着往前推，
#   弹体明明还在圆外、下一帧就已经在圆里了 —— 不补这个余量就会漏。
var prev_pos := Vector2.ZERO


func _init() -> void:
	display_name = "法战球"
	color = Color("#5b4bb8")
	radius = 48.0
	hp = 90.0
	max_hp = 90.0
	mass = 45.0
	travel_speed = 480.0
	contact_damage = 0.0


func on_spawn() -> void:
	cd_t = 0.0
	barrier_t = 0.0
	barrier_ang = 0.0
	fx_t = -1.0
	swings = 0
	sparks.clear()
	spark_gate = 0.0
	punching = 0
	strike_t = 0.0
	combo_t = 0.0
	strikes.clear()
	hits.clear()
	last_mi = -1
	aim_ang = 0.0
	lunge = Vector2.ZERO
	combos = 0
	prev_pos = pos


func on_battle_reset() -> void:
	on_spawn()


func has_custom_body() -> bool:
	return true


# ═══════════ 主循环 ═══════════

func update(dt: float) -> void:
	# ⚠ 先记下移动前的位置，再让 super 做物理积分（super 里有 pos += vel*dt）
	var p0: Vector2 = pos
	super.update(dt)
	prev_pos = p0

	# ⚠ 动作频率受冰霜影响：被初雪叠了层就慢一拍，跟别的球一个口径
	var rt: float = rate_mult()

	# ⚠ cd_t 在封技期间【冻住】（用户 2026-12-03）：以前沉默照样往下读，
	#   解封瞬间就可能直接出手。屏障/火花/动画计时不冻，那是已经生效的东西。
	if not skill_blocked():
		cd_t = maxf(0.0, cd_t - dt * rt)
	barrier_t = maxf(0.0, barrier_t - dt)
	spark_gate = maxf(0.0, spark_gate - dt)
	_update_sparks(dt)
	_update_strikes(dt * rt)
	_update_hits(dt * rt)
	lunge = lunge.lerp(Vector2.ZERO, clampf(dt * 14.0, 0.0, 1.0))

	if fx_t >= 0.0:
		fx_t += dt * rt
		var fade_time: float = float(FX_END - FX_FORM) / FX_FADE_FPS
		if fx_t > _hold_until() + fade_time:
			fx_t = -1.0

	# 被压制：连斩 / 屏障斩都不许起，也不推进出招节拍。
	#   ⚠ 放在 _update_strikes 之后：已经挥出去的那几拳该播完、该结算就结算，
	#     _abort_combo() 的注释里也是这个口径，半路抹掉会「打到一半凭空消失」
	if skill_blocked():
		return
	if captured_by != null:
		# 被卷：上面 already 照常更新在途的拳劲/火花/屏障计时；这里保留屏障转向，不再起新招
		if barrier_t > 0.0 and barrier_track > 0.0:
			var aim_c = _guard_dir()
			if aim_c != null:
				var diff_c: float = wrapf(float(aim_c) - barrier_ang, -PI, PI)
				var step_c: float = deg_to_rad(barrier_track) * dt * rt
				barrier_ang = wrapf(barrier_ang + clampf(diff_c, -step_c, step_c), -PI, PI)
		return

	# ═══════ 模组互斥：同一时间只跑一个 ═══════
	if barrier_t > 0.0:
		# ── 屏障占用中：只跟踪朝向，不出拳也不挥剑
		#   （用户 2026-10-31：屏障斩期间不能连斩）
		if barrier_track > 0.0:
			var aim = _guard_dir()
			if aim != null:
				var diff: float = wrapf(float(aim) - barrier_ang, -PI, PI)
				var step: float = deg_to_rad(barrier_track) * dt * rt
				barrier_ang = wrapf(barrier_ang + clampf(diff, -step, step), -PI, PI)
		return

	if punching > 0:
		# ── 连斩进行中：先看有没有可阻挡物要来了。有就【立刻收招切屏障斩】。
		#   ⚠ 用户 2026-10-31：这个是防御优先 —— 宁可少打几拳，不能挨打。
		#   ⚠ 只有 CD 好了才切；CD 没好切了也挡不住，还不如把这一套打完。
		if cd_t <= 0.0:
			var th = _scan_threat()
			if th != null:
				_abort_combo()
				_do_barrier_swing((Vector2(th) - pos).angle())
				return
		# 没有威胁（或屏障还在冷却）→ 按间隔一拳一拳往外打，期间不会去立屏障
		strike_t -= dt * rt
		if strike_t <= 0.0:
			_throw_strike()
		return

	# ── 空闲：先看有没有可阻挡物要挡，没有再考虑出拳
	combo_t = maxf(0.0, combo_t - dt * rt)
	if not alive or world == null:
		return

	if cd_t <= 0.0:
		var threat = _scan_threat()
		if threat != null:
			_do_barrier_swing((Vector2(threat) - pos).angle())
			return

	if combo_t <= 0.0 and _nearest_foe(punch_range) != null:
		_begin_combo()


# 被压制时收招：连斩当场停、屏障当场撤（屏障挂着就等于免伤，不清压了也白压）。
# 已经挥出去的拳（strikes）留着播完 —— 人被打断，拳头收不回来
# ⚠⚠⚠ 这里【只许】清运行态，绝不许碰参数！以前多写了一行 `barrier_track = 0.0`，
#   那是「屏障跟随转向速度」这个参数本身 —— 被沉默/压制一次就把玩家的数值打成 0，
#   而且会顺着存档写回去，从此盾立起来只朝斩出去那个方向、再也不转
#   （用户 2026-12-13 报的「格挡盾不会转向，斩出来只朝一个方向」就是它）。
#   「压制期间别转」这件事由 update() 里 `if skill_blocked(): return` 负责，不需要动参数
func interrupt_skill() -> void:
	_abort_combo()
	barrier_t = 0.0
	fx_t = -1.0
	combo_t = 0.0


# ═══════════ 连续刺拳 ═══════════

func _begin_combo() -> void:
	punching = maxi(1, punch_count)
	strike_t = 0.0          # 第一拳立刻出，不拖
	combos += 1


# 中途收招去挡刀。⚠ 不去清 strikes：已经挥出去的拳该播完、该结算就结算，
# 半路抹掉会让玩家看到「打到一半凭空消失」。
func _abort_combo() -> void:
	punching = 0
	strike_t = 0.0
	combo_t = 0.0           # 屏障散了立刻能接着打，不额外罚停顿


# 打出去一拳：随机挑招式（不连着重样），朝最近的敌人，记下这一拳的朝向
func _throw_strike() -> void:
	var n: int = MOVES.size()
	var mi: int = randi() % n
	if mi == last_mi and n > 1:
		# 连着两下同一个招式看着像卡带，换一个
		mi = (mi + 1 + randi() % (n - 1)) % n
	last_mi = mi
	var foe = _nearest_foe(punch_range + 80.0)
	if foe != null:
		aim_ang = (foe.pos - pos).angle()
	strikes.append({"mi": mi, "t": 0.0, "ang": aim_ang, "hit": false})
	note_skill_cast()       # 一拳 = 一次机会（命中率分母）
	log_skill_dir(aim_ang, "刺拳")
	# 出拳就响挥拳声（每招不一样）；音高跟着播放速度倍率走，音效寿命跟特效长度同步
	if world != null:
		var kv: float = _strike_speed_k(MOVES[mi])
		world.play_sfx(SWING_KEYS[mi], pos, SWING_DB[mi], kv * sfx_speed * fx_randf_range(0.94, 1.08))
	punching -= 1
	strike_t = maxf(punch_gap, 0.01)
	if punching <= 0:
		combo_t = maxf(punch_combo_gap, 0.0)
	# 视觉前冲：只动画面，不动碰撞位置。一下 7px，最多叠到 14px
	lunge += Vector2(cos(aim_ang), sin(aim_ang)) * 7.0
	if lunge.length() > 14.0:
		lunge = lunge.normalized() * 14.0


func strike_speed(m: Dictionary) -> float:
	return punch_speed if bool(m["fast"]) else flurry_speed


# 当前速度 / 默认速度（默认 2.6 / 2.4）：给音效 pitch 用，让声音跟特效一起变快变慢
func _strike_speed_k(m: Dictionary) -> float:
	var base: float = 2.6 if bool(m["fast"]) else 2.4
	return clampf(strike_speed(m) / base, 0.5, 2.2)


func strike_life(m: Dictionary) -> float:
	return float(m["frames"]) / maxf(float(m["fps"]) * strike_speed(m), 0.01)


# 打中的那一刻 = 可见面积峰值那一帧的【中间】
# ⚠ 别写成 impact / fps：那样算出来正好卡在帧边界上，int(t*fps) 会因浮点误差
#   掉回上一帧（3/78*78 = 2.9999999999999996 → 2），看着像「还没打到就结算了」
func strike_impact_time(m: Dictionary) -> float:
	return (float(m["impact"]) + 0.5) / maxf(float(m["fps"]) * strike_speed(m), 0.01)


# 到点就结算这一拳的伤害；播完就丢掉
func _update_strikes(dt: float) -> void:
	if strikes.is_empty():
		return
	var keep: Array = []
	for s in strikes:
		var m: Dictionary = MOVES[int(s["mi"])]
		s["t"] = float(s["t"]) + dt
		var t: float = float(s["t"])
		# ── 命中判定只做一次，就在「可见面积峰值」那一帧
		if not bool(s["hit"]) and t >= strike_impact_time(m):
			s["hit"] = true
			_strike_damage(s, m)
		if t < strike_life(m):
			keep.append(s)
	strikes = keep


# 一拳的伤害范围：从【球面】往这一拳的方向算够多远 + 半角，全部由 punch_scale 缩放
func _strike_damage(s: Dictionary, m: Dictionary) -> void:
	if world == null:
		return
	var reach: float = float(m["reach"]) * punch_scale
	var half: float = deg_to_rad(float(m["half"]))
	var ang: float = float(s["ang"])
	# ⚠ 起点跟绘制原点保持一致：朝前放的招从【球面】起算，整圈扫的招从【球心】起算
	var near: float = 0.0 if bool(m.get("center", false)) else radius
	var landed := false
	# foe_pool() = 场上所有球 +（被戟钉住时）那把戟：拳头要真能落在戟身上
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		var d: Vector2 = b.pos - pos
		var dist: float = d.length()
		if dist - b.hit_radius() > near + reach or dist < 0.001:
			continue
		if half < PI - 0.001 and absf(wrapf(d.angle() - ang, -PI, PI)) > half:
			continue
		if world.damage(b, punch_damage, self):
			landed = true
			_spawn_impact(b.pos, ang, _strike_speed_k(m))
	# 一拳扫到几个都只算一次命中（跟圣剑/龙卷/音符一个口径）
	if landed:
		note_skill_hit()


# 打击特效：parry 和 hit-spark 随机混着放，命中点就是被打的那个人身上
func _spawn_impact(at: Vector2, ang: float, spd: float = 1.0) -> void:
	# 刺拳命中那一下：贴在被击中的位置上响，音高略带随机免得六连拳听成机关枪
	if world != null:
		world.play_sfx("mage_punch", at, -2.0, spd * sfx_speed * fx_randf_range(0.92, 1.10))
	hits.append({
		"p": at,
		"t": 0.0,
		"ang": ang,
		"parry": randi() % 2 == 0,
	})


func _update_hits(dt: float) -> void:
	if hits.is_empty():
		return
	var keep: Array = []
	for h in hits:
		h["t"] = float(h["t"]) + dt
		var life: float = (float(PARRY_FRAMES) if bool(h["parry"])
			else float(SPARK_FRAMES)) / IMPACT_FPS
		if float(h["t"]) < life:
			keep.append(h)
	hits = keep


# ═══════════ 屏障斩（只在可阻挡物进入范围时） ═══════════

# 屏障该朝哪：优先朝「正在飞来、最先够到我」的那一发，否则朝最近的敌人
func _guard_dir():
	var threat = _scan_threat()
	if threat != null:
		return (Vector2(threat) - pos).angle()
	var foe = _nearest_foe(1.0e9)
	if foe != null:
		return (foe.pos - pos).angle()
	return null


# 扫场上所有敌人的【弹药类】飞行物，看有没有朝我飞来的。
# ⚠ 用户 2026-11-07：「法战球可抵挡的技能类型都属于弹药类，把以前就可以格挡的
#   都归属到弹药类，包括女皇的永恒彩虹也属于弹药」——
#   所以这里【不再】硬记 bolts/pellets/rocks 这些字段名，统一走基类的
#   `ammo_list()`：火球 / 霰弹 / 巨石 / 奇点弹 / 金箍棒 / 彩虹流星全在里面，
#   以后新做的球只要覆盖 ammo_list() 就自动能被挡。
#   激光是【持续光柱】不是弹药，仍然单独问 beam_threat()。
func _scan_threat():
	if world == null:
		return null
	var best = null
	var best_d: float = trigger_range
	for b in world.balls:
		if b == self or b.is_gone() or is_ally(b):
			continue

		# ── 弹药类（统一入口）
		if not b.has_method("ammo_list"):
			continue
		for am in b.ammo_list():
			var sp = am.get("pos")
			if sp == null:
				continue
			var d: float = (sp as Vector2).distance_to(pos)
			if d > best_d or d < 1.0:
				continue
			# 有 vel 的才判朝向；没有 vel 的（彩虹流星那种绕圈的）只按距离算
			var sv = am.get("vel")
			if sv != null:
				var to_me: Vector2 = (pos - (sp as Vector2))
				if to_me.length() < 0.001:
					continue
				# 是不是朝我这边来的：方向和「它→我」的夹角小于 ~70°
				if (sv as Vector2).normalized().dot(to_me.normalized()) < 0.35:
					continue
			best_d = d
			best = sp

		# ── 激光：不是弹药，是持续的光柱，问一句「你现在是不是对着我开火」
		#   ⚠⚠ 它返回的是 Dictionary（2026-12-13）：
		#     at  = 光柱上离我最近的点 → 只用来排「哪一发更近」
		#     aim = 炮口 → 盾朝它举
		#   以前拿 at 定朝向，那个点是【垂足】，永远落在垂直于光柱的方向上，
		#   于是盾就横着对光柱、走着走着还背过去 —— 用户报的就是这个
		if b.has_method("beam_threat"):
			var th = b.beam_threat(pos)
			if th != null:
				var b_at: Vector2 = th["at"] if th is Dictionary else Vector2(th)
				var b_aim: Vector2 = th["aim"] if th is Dictionary else Vector2(th)
				var d3: float = b_at.distance_to(pos)
				if d3 <= best_d:
					best_d = d3
					best = b_aim
	return best


# 最近的活着的敌人（限 dist 以内；dist 是球面到球面）
func _nearest_foe(dist: float):
	if world == null:
		return null
	# 被海皇的戟钉在墙上时：第一目标就是那把戟（用户 2026-11-25：
	# 「比如法战球就应该不停的砍三叉戟」）。这里有这一句，连斩/屏障斩就全都朝戟去
	var pf = pin_foe()
	if pf != null:
		return pf
	var best = null
	var best_d := dist
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		var d: float = pos.distance_to(b.pos) - b.hit_radius() - radius
		if d < best_d:
			best_d = d
			best = b
	return best


func _do_barrier_swing(ang: float) -> void:
	barrier_ang = ang
	barrier_t = maxf(barrier_life, 0.01)
	cd_t = maxf(barrier_cd, 0.0)
	fx_t = 0.0
	swings += 1
	note_skill_cast()
	log_skill_dir(ang, "屏障斩")
	if world != null:
		world.play_sfx("mage_slash", pos, 2.0, sfx_speed)
	_hit_fan(ang)


# 身前扇形里的敌人各吃一下（张角 barrier_arc、够到 max(swing_range, 屏障半径)）
func _hit_fan(ang: float) -> void:
	if world == null:
		return
	var half: float = clampf(barrier_arc, 5.0, 350.0) * 0.5 * PI / 180.0
	var reach: float = fan_reach()
	var landed := false
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		var d: Vector2 = b.pos - pos
		var dist: float = d.length()
		if dist > reach + b.hit_radius() or dist < 0.001:
			continue
		if absf(wrapf(d.angle() - ang, -PI, PI)) > half:
			continue
		if world.damage(b, slash_damage, self):
			landed = true
	# 一道扇形斩到几个人都只算一次命中
	if landed:
		note_skill_hit()


# 扇形够到多远：屏障比 swing_range 大的时候，剑风跟着屏障那道弧走
func fan_reach() -> float:
	return maxf(swing_range, barrier_radius_now())


# ═══════════ 屏障：被弹体问到「有没有挡住」 ═══════════

func barrier_hit(from: Vector2, to: Vector2):
	if barrier_t <= 0.0:
		return null
	var r: float = barrier_radius_now()
	if r <= 1.0:
		return null
	var d: Vector2 = to - from
	var f: Vector2 = from - pos
	var a: float = d.dot(d)
	if a < 0.000001:
		return null
	# ── 只拦「朝我这边飞」的：已经在圆里、正往外走的弹体不该再被吃一次
	if d.dot(f) >= 0.0:
		return null
	var half: float = clampf(barrier_arc, 5.0, 350.0) * 0.5 * PI / 180.0

	# ── ① 起点已经落在屏障【内侧】：直接在起点挡掉。
	#   ⚠⚠ 这是「漏子弹」的主因（2026-10-31 修）：线段求交解出的「进入点」在过去，
	#      两个根都落在 [0,1] 之外 → 判不出碰撞 → 屏障明明在却眼睁睁看它打进来。
	#   ⚠⚠ 门槛要加上「球自己这一帧挪了多远」：球迎着子弹冲的时候，屏障圆心被自己
	#      推着往前移，弹体上一帧明明还在圈外、这一帧就已经在圈里了。用户原话
	#      「包括慢的，自己迎着子弹就会受到伤害」—— 补了这个余量才算真的堵住。
	var mv: float = pos.distance_to(prev_pos)
	if mv > 64.0:
		mv = 0.0            # 首帧 / 被摆位过：别把屏障当成一张大网
	var reach_in: float = r + mv
	if f.length_squared() <= reach_in * reach_in:
		if absf(wrapf(f.angle() - barrier_ang, -PI, PI)) <= half:
			_flash_spark(from)
			return from
		return null

	# ── ② 正常情况：线段穿圆，取第一个落在弧张角内的交点
	var bb: float = 2.0 * f.dot(d)
	var c: float = f.dot(f) - r * r
	var disc: float = bb * bb - 4.0 * a * c
	if disc < 0.0:
		return null
	var sq: float = sqrt(disc)
	for t in [(-bb - sq) / (2.0 * a), (-bb + sq) / (2.0 * a)]:
		if t < 0.0 or t > 1.0:
			continue
		var p: Vector2 = from + d * t
		var pa: float = wrapf((p - pos).angle() - barrier_ang, -PI, PI)
		if absf(pa) <= half:
			_flash_spark(p)
			return p
	return null


# ⚠⚠ 这一行就是「生效范围和贴图大小绑定」：半径完全由 barrier_scale 决定
func barrier_radius_now() -> float:
	return maxf(FX_R0 * maxf(barrier_scale, 0.2), radius + 6.0)


func barrier_up() -> bool:
	return barrier_t > 0.0


# ── 减伤：屏障斩生效期间自带免伤 ──────────────────────────
# 口径（用户 2026-11-01 拍板）：张着屏障的那段时间里挨打，伤害打折；
#   屏障一收（barrier_t 归零）立刻恢复原样。
# ⚠ 走基类 damage_mult() 这条统一口径：main.damage() 在【无敌判断之后】乘这个系数，
#   减伤前的原始值照样记「等效抗伤」（跟钢卷、初雪完全一个口径，不另开一套）。
# ⚠ barrier_t 按真实时间走（不乘冰霜减速的 rt）——「冻住反而更硬」是故意的，
#   别在这里补乘，那会让免伤窗口在冰霜下变短。
func damage_mult() -> float:
	if barrier_t > 0.0:
		return clampf(1.0 - clampf(barrier_dr, 0.0, 0.95), 0.05, 1.0)
	return 1.0


# ═══════════ 格挡火花 ═══════════

func _flash_spark(at: Vector2) -> void:
	if spark_gate > 0.0:
		return
	spark_gate = SPARK_GATE
	# 格挡火花：挂在闸门后面 —— 一串子弹连打只响一次，不叠成噪音
	if world != null:
		world.play_sfx("mage_parry", at, -3.0, sfx_speed * fx_randf_range(0.95, 1.08))
	sparks.append({"p": at, "t": 0.0, "ang": barrier_ang})


func _update_sparks(dt: float) -> void:
	if sparks.is_empty():
		return
	var life: float = float(SPARK_FRAMES) / SPARK_FPS
	var keep: Array = []
	for s in sparks:
		s["t"] = float(s["t"]) + dt
		if float(s["t"]) < life:
			keep.append(s)
	sparks = keep


# 「完全形成」那一帧要撑到什么时候（取 max 防止 life 调太短时没成形就散）
func _hold_until() -> float:
	return maxf(barrier_life, float(FX_FORM) / FX_FORM_FPS)


# ═══════════ 屏障持续期间的流动感 ═══════════

func _flow_gain() -> float:
	if fx_t < 0.0:
		return 0.0
	if flow_strength <= 0.0:
		return 0.0
	var form_time: float = float(FX_FORM) / FX_FORM_FPS
	var hold_until: float = _hold_until()
	var fade_time: float = float(FX_END - FX_FORM) / FX_FADE_FPS
	var base := 1.0
	if fx_t < form_time:
		base = clampf(fx_t / maxf(form_time, 0.01), 0.0, 1.0)
	elif fx_t >= hold_until:
		base = clampf(1.0 - (fx_t - hold_until) / maxf(fade_time, 0.01), 0.0, 1.0)
	return base * flow_strength


# ═══════════ 绘制 ═══════════

func _game_time() -> float:
	if world != null:
		var gt = world.get("game_time")
		if gt != null:
			return float(gt)
	return 0.0


# 世界变换参数：⚠ draw_set_transform 是【替换】不是【相乘】，
# main 在 _draw_world 里铺过一层 (world_off, world_zoom)，这里必须自己叠回去
func _world_params() -> Array:
	if world != null:
		return [float(world.world_zoom), world.world_off]
	return [1.0, Vector2.ZERO]


func draw_extra(ci, _font) -> void:
	if not alive:
		return
	_draw_barrier(ci)
	_draw_flow(ci)
	_draw_strikes(ci)
	_draw_body(ci)
	_draw_impacts(ci)
	_draw_sparks(ci)


func _draw_barrier(ci) -> void:
	if fx_t < 0.0:
		return
	var tex: Texture2D = TEX_FX
	if tex == null:
		return
	# 当前该播第几帧：形成（快）→ 定格 → 散场（慢）
	var fi: float
	var form_time: float = float(FX_FORM) / FX_FORM_FPS
	var fade_time: float = float(FX_END - FX_FORM) / FX_FADE_FPS
	var hold_until: float = _hold_until()
	if fx_t < form_time:
		fi = fx_t * FX_FORM_FPS
	elif fx_t < hold_until:
		fi = float(FX_FORM)                       # ← 定格，把画面撑满屏障存活期
	elif fx_t < hold_until + fade_time:
		fi = float(FX_FORM) + (fx_t - hold_until) * FX_FADE_FPS
	else:
		return
	var frame: int = clampi(int(fi), 0, FX_END)
	var col: int = frame % FX_COLS
	var row: int = int(floor(float(frame) / float(FX_COLS)))

	var wp := _world_params()
	var wz: float = wp[0]
	var wo: Vector2 = wp[1]
	var sc: float = barrier_scale * wz
	# ⚠⚠ 绘制原点就是【球心】：锚点选的是月牙弧的曲率中心，把它压在球心上，
	#   贴图那道弧的半径自然等于 barrier_radius_now()。别再往屏障方向推一格
	ci.draw_set_transform(wo + pos * wz, barrier_ang + FX_TILT, Vector2(sc, sc))
	ci.draw_texture_rect_region(tex,
		Rect2(-FX_CX, -FX_CY, FX_FW, FX_FH),
		Rect2(float(col) * FX_FW, float(row) * FX_FH, FX_FW, FX_FH))
	ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))


func _draw_flow(ci) -> void:
	var k: float = _flow_gain()
	if k <= 0.01:
		return
	var r: float = barrier_radius_now()
	var half: float = clampf(barrier_arc, 5.0, 350.0) * 0.5 * PI / 180.0
	var gt := _game_time()
	var fr: float = r * FLOW_R_K

	# ── ① 沿弧滚动的高光带（画在月牙亮边外侧，压在月牙上看不见）
	for i in FLOW_BANDS:
		var u0: float = float(i) / float(FLOW_BANDS)
		var u1: float = float(i + 1) / float(FLOW_BANDS)
		var a0: float = barrier_ang - half + 2.0 * half * u0
		var a1: float = barrier_ang - half + 2.0 * half * u1
		var wave: float = 0.5 + 0.5 * sin(TAU * (u0 * 2.0 - gt * 0.55))
		var al: float = (0.06 + 0.26 * wave) * k * sin(PI * u0)
		if al <= 0.004:
			continue
		ci.draw_arc(pos, fr, a0, a1, 3, Color(FLOW_COL, al), 5.0)

	# ── ② 顺弧流动的粒子
	for i in FLOW_DOTS:
		var u: float = fposmod(gt * FLOW_SPIN + float(i) / float(FLOW_DOTS), 1.0)
		var a: float = barrier_ang - half + 2.0 * half * u
		var wob: float = sin(gt * 3.1 + float(i) * 1.7) * 2.5
		var p: Vector2 = pos + Vector2(cos(a), sin(a)) * (fr + wob)
		var al2: float = 0.75 * k * sin(PI * u)
		if al2 <= 0.01:
			continue
		ci.draw_circle(p, 4.4, Color(FLOW_COL, al2 * 0.40))
		ci.draw_circle(p, 2.0, Color(1.0, 1.0, 1.0, al2))


# 正在播的拳招：锚点（手）压在球心上，整体绕球心转到这一拳的朝向
func _draw_strikes(ci) -> void:
	if strikes.is_empty():
		return
	var wp := _world_params()
	var wz: float = wp[0]
	var wo: Vector2 = wp[1]
	var sc: float = punch_scale * wz
	for s in strikes:
		var m: Dictionary = MOVES[int(s["mi"])]
		var tex: Texture2D = MOVE_TEX[int(s["mi"])]
		if tex == null:
			continue
		var fi: int = int(float(s["t"]) * float(m["fps"]) * strike_speed(m))
		if fi >= int(m["frames"]):
			continue
		var cols: int = int(m["cols"])
		var col: int = fi % cols
		var row: int = int(floor(float(fi) / float(cols)))
		var fw: float = float(m["fw"])
		var fh: float = float(m["fh"])
		# ⚠⚠ 绘制原点：朝前放的招放在【球面】上、朝着这一拳的方向，不在球心。
		#   压在球心上会变成「特效从身体里长出来」—— 用户 2026-10-31 打回重做的正是这个。
		#   但整圈扫的招（center）反过来：它本来就该套在球身上，推出去反而只扫一边。
		#   跟着 lunge 一起走，球往前顿一下的时候拳头也从新的位置出。
		var dir := Vector2(cos(float(s["ang"])), sin(float(s["ang"])))
		var origin: Vector2 = pos + lunge
		if not bool(m.get("center", false)):
			origin += dir * radius
		# ⚠ rect 给原始尺寸，缩放只写在 transform 里
		ci.draw_set_transform(wo + origin * wz, float(s["ang"]) + float(m["tilt"]),
			Vector2(sc, sc))
		ci.draw_texture_rect_region(tex,
			Rect2(-float(m["ax"]), -float(m["ay"]), fw, fh),
			Rect2(float(col) * fw, float(row) * fh, fw, fh))
	ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))


# 打击特效：parry（对称爆开）/ hit-spark（带方向的火星）
func _draw_impacts(ci) -> void:
	if hits.is_empty():
		return
	var wp := _world_params()
	var wz: float = wp[0]
	var wo: Vector2 = wp[1]
	var sc: float = punch_scale * wz
	for h in hits:
		var fi: int = int(float(h["t"]) * IMPACT_FPS)
		var fw: float
		var fh: float
		var cols: int
		var frames: int
		var ax: float
		var ay: float
		var tex: Texture2D
		if bool(h["parry"]):
			tex = TEX_PARRY
			fw = PARRY_FW
			fh = PARRY_FH
			cols = PARRY_COLS
			frames = PARRY_FRAMES
			ax = PARRY_AX
			ay = PARRY_AY
		else:
			tex = TEX_SPARK
			fw = SPARK_FW
			fh = SPARK_FH
			cols = SPARK_COLS
			frames = SPARK_FRAMES
			ax = SPARK_AX
			ay = SPARK_AY
		if tex == null or fi >= frames:
			continue
		var col: int = fi % cols
		var row: int = int(floor(float(fi) / float(cols)))
		var rot: float = 0.0 if bool(h["parry"]) else float(h["ang"])
		ci.draw_set_transform(wo + (h["p"] as Vector2) * wz, rot, Vector2(sc, sc))
		ci.draw_texture_rect_region(tex,
			Rect2(-ax, -ay, fw, fh),
			Rect2(float(col) * fw, float(row) * fh, fw, fh))
	ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))


func _draw_sparks(ci) -> void:
	if sparks.is_empty():
		return
	var tex: Texture2D = TEX_SPARK
	if tex == null:
		return
	var wp := _world_params()
	var wz: float = wp[0]
	var wo: Vector2 = wp[1]
	var sc: float = maxf(spark_size, 0.05) * wz
	for s in sparks:
		var frame: int = clampi(int(float(s["t"]) * SPARK_FPS), 0, SPARK_FRAMES - 1)
		var col: int = frame % SPARK_COLS
		var row: int = int(floor(float(frame) / float(SPARK_COLS)))
		ci.draw_set_transform(wo + (s["p"] as Vector2) * wz, float(s["ang"]), Vector2(sc, sc))
		ci.draw_texture_rect_region(tex,
			Rect2(-SPARK_AX, -SPARK_AY, SPARK_FW, SPARK_FH),
			Rect2(float(col) * SPARK_FW, float(row) * SPARK_FH, SPARK_FW, SPARK_FH))
	ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))


# 球体造型：平滑渐变球身 + 金色法阵环 + 中心四角星水晶（出拳时整体往前一顿）
func _draw_body(ci) -> void:
	var r := radius
	var gt := _game_time()
	var p: Vector2 = pos + lunge

	# ── 外层柔光
	for i in range(3, 0, -1):
		ci.draw_circle(p, r * (1.0 + 0.10 * float(i)), Color(0.42, 0.32, 0.92, 0.055))

	# ── 球身：十几圈平滑渐变（边缘深紫 → 中心亮紫），圆心往左上偏一点做立体感。
	#   ⚠ 圈数不能少：三圈的时候一眼就看得出是同心圆叠的，不像球
	var steps := 14
	for i in steps:
		var k: float = float(i) / float(steps - 1)
		var rr: float = r * (1.0 - 0.92 * k)
		var cc: Color = BODY_DARK.lerp(BODY_HI, pow(k, 0.80))
		ci.draw_circle(p + Vector2(-0.20, -0.26) * r * k, rr, cc)

	# ── 边缘
	ci.draw_arc(p, r - 0.8, 0.0, TAU, 56, Color(0.62, 0.55, 1.0, 0.62), 2.4)
	ci.draw_arc(p, r - 2.4, 0.0, TAU, 56, Color(0.05, 0.03, 0.12, 0.45), 1.6)

	# ── 金色法阵：六段短弧，缓慢自转
	var spin: float = gt * 0.75
	for i in 6:
		var a0: float = spin + TAU * float(i) / 6.0
		ci.draw_arc(p, r * 0.74, a0, a0 + 0.42, 9, Color(RUNE, 0.62), 3.0)

	# ── 绕转的金色小星
	var orb: float = gt * 1.9
	for i in 2:
		var a: float = orb + PI * float(i)
		ci.draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.60, r * 0.075, Color(RUNE, 0.95))

	# ── 中心水晶：四角星 + 呼吸光晕
	var ca: float = -gt * 1.15
	var sp: float = r * 0.38
	var pulse: float = 0.5 + 0.5 * sin(gt * 3.4)
	ci.draw_circle(p, sp * 1.55, Color(CRYSTAL, 0.09 + 0.09 * pulse))
	for q in 2:
		var aq: float = ca + PI * 0.5 * float(q)
		ci.draw_colored_polygon(PackedVector2Array([
			p + Vector2(0.0, -sp * 1.15).rotated(aq),
			p + Vector2(sp * 0.26, 0.0).rotated(aq),
			p + Vector2(0.0, sp * 1.15).rotated(aq),
			p + Vector2(-sp * 0.26, 0.0).rotated(aq),
		]), Color(CRYSTAL, 0.88))
	ci.draw_circle(p, sp * 0.24, Color(1.0, 1.0, 1.0, 0.98))

	# ── 受击闪白（main 那边因为 has_custom_body 不画了）
	if flash > 0.02:
		ci.draw_circle(p, r, Color(1.0, 1.0, 1.0, flash * 0.3))


# ═══════════ 参数页 ═══════════

func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "punch_damage", "label": "刺拳 · 每拳伤害", "type": "num", "min": 0.0, "max": 50.0, "step": 0.1},
		{"key": "punch_count", "label": "刺拳 · 一套几拳", "type": "num", "min": 1.0, "max": 30.0, "step": 1.0},
		{"key": "punch_gap", "label": "刺拳 · 拳间隔（秒）", "type": "num", "min": 0.02, "max": 1.0, "step": 0.01},
		{"key": "punch_combo_gap", "label": "刺拳 · 两套间停顿（秒）", "type": "num", "min": 0.0, "max": 5.0, "step": 0.1},
		{"key": "punch_range", "label": "刺拳 · 多近的敌人就开打", "type": "num", "min": 40.0, "max": 1200.0, "step": 10.0},
		{"key": "punch_scale", "label": "★ 刺拳大小（范围同步）", "type": "num", "min": 0.4, "max": 8.0, "step": 0.1},
		{"key": "punch_speed", "label": "刺拳 · 前三招播放速度", "type": "num", "min": 0.5, "max": 8.0, "step": 0.1},
		{"key": "flurry_speed", "label": "刺拳 · 连刺播放速度", "type": "num", "min": 0.5, "max": 8.0, "step": 0.1},
		{"key": "slash_damage", "label": "屏障斩 · 斩击伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1},
		{"key": "swing_range", "label": "屏障斩 · 最低够到多远", "type": "num", "min": 40.0, "max": 800.0, "step": 10.0},
		{"key": "barrier_arc", "label": "屏障斩 · 张角（度）", "type": "num", "min": 10.0, "max": 350.0, "step": 5.0},
		{"key": "barrier_life", "label": "屏障 · 存在几秒", "type": "num", "min": 0.1, "max": 30.0, "step": 0.1},
		{"key": "barrier_cd", "label": "屏障斩 · 冷却（秒）", "type": "num", "min": 0.0, "max": 60.0, "step": 0.5},
		{"key": "barrier_scale", "label": "★ 屏障大小（范围同步）", "type": "num", "min": 0.4, "max": 10.0, "step": 0.1},
		{"key": "barrier_track", "label": "屏障 · 跟随转向速度（度/秒）", "type": "num", "min": 0.0, "max": 1080.0, "step": 10.0},
		{"key": "trigger_range", "label": "格挡 · 可阻挡物多近算进入范围", "type": "num", "min": 60.0, "max": 1600.0, "step": 10.0},
		{"key": "barrier_dr", "label": "屏障斩 · 生效期间免伤（0.5=50%）", "type": "num", "min": 0.0, "max": 0.9, "step": 0.01},
		{"key": "spark_size", "label": "格挡火花大小", "type": "num", "min": 0.2, "max": 6.0, "step": 0.1},
		{"key": "flow_strength", "label": "屏障 · 流动感强度（0 关掉）", "type": "num", "min": 0.0, "max": 3.0, "step": 0.1},
		{"key": "sfx_speed", "label": "音效 · 播放速度倍率（<1 更慢更沉）", "type": "num", "min": 0.5, "max": 2.0, "step": 0.05},
	])
	return d


func codex_intro() -> String:
	return "把剑术和护盾魔法拧在一起打的近战法师。它的攻击方式分两套，同一时间只会用其中一套：敌人靠近了就贴上去打连续刺拳 —— 突刺、上勾、回旋斩、连刺四招随机混着来，快得几乎看不清招与招的间隙；而只有当有东西真的朝它飞来时，它才会退一步挥出屏障斩，在身侧立起一道弧形魔法屏障。屏障只认火球、激光、霰弹、巨石，其余攻击它一概当没看见。"


func codex_points() -> Array:
	return [
		"两套攻击模组：连续刺拳（主要输出）与屏障斩（防御反应），同一时间只能用一套",
		"刺拳在敌人进入攻击范围时自动发动，一套若干拳，拳与拳之间几乎没有间隙",
		"刺拳的四招随机混合：突刺、上勾拳、回旋斩播得很快，连刺慢一些、后劲更足",
		"每一招的伤害范围都按它特效的形状来：突刺窄长、上勾短而宽、回旋斩扫一圈",
		"打中的瞬间会在目标身上爆开打击特效，一眼看得出这一拳有没有吃到",
		"屏障斩只在『名单里的可阻挡物』进入格挡范围时才挥 —— 不是有人就砍",
		"屏障立起来会一直跟着自己走，并自动转向最近的威胁 / 正在飞来的那一发",
		"屏障能拦住：班尼球的火球、激光球的激光、霰弹球的霰弹、石头球的巨石",
		"两套模组互斥：屏障在场时打不出拳，连击没打完也立不起屏障",
		"屏障立着的那段时间自带 50% 免伤（可在参数里改），屏障一收就没了",
		"刺拳大小和屏障大小各是一个数，调大它，贴图和真正打得到 / 挡得住的范围一起变大",
	]
