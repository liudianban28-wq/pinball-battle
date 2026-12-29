extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  防空球
#  · 自己不打架，靠「划一片方形防空区 + 呼叫炮火覆盖」干活
#  · 节奏：空闲倒计时 → 预警（红色警戒线滑动 + 警报）→ 多轮轰炸 → 回去倒计时
#  · 防空区每轮在地图【随机位置】重开一块，宽高分别可调，会自动夹进场地
#  · 炮火每轮在区内随机落点，每发都先有落点标记（incoming）再炸
#  · 音效全部用主人自己录的（警报 / 轰炸铺底 / 单发爆炸），合成音一个都不留
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

# ── 阶段
const PH_IDLE := 0        # 倒计时，等下一次警报
const PH_WARN := 1        # 警报期：区域亮着，还不炸
const PH_BOMB := 2        # 轰炸期：多轮炮火

const STRIPE_P := 46.0    # 警戒条纹间距（px）
const BOOM_LIFE := 0.46   # 爆炸特效活多久
const MARK_LIFE := 0.30   # 落点标记从出现到炸开的时间（几何用）

# ── 可调参数：防空区
#   ⚠ 2026-12-10 用户要求：长宽不是定值，每次开区在 [最短, 最长] 里随机摇
var zone_min := 260.0        # 边长下限
var zone_max := 620.0        # 边长上限
var interval := 7.0          # 上一轮炸完到下一次开警报（秒）
var warn_time := 2.4         # 警报持续多久才开始炸

# ── 可调参数：炮火
var waves := 3.0             # 炸几轮
var wave_gap := 0.44         # 每轮隔多久
var shells := 3.0            # 每轮几发
var shell_gap := 0.14        # 同一轮里每一发错开多少
var shell_damage := 9.0      # 每发爆炸的伤害
var blast_r := 95.0          # 每发爆炸半径
var lead_time := 0.26        # 落点标记亮多久才落弹

# ── 可调参数：手感
var shake_amp := 5.0         # 每次爆炸屏幕抖多少像素（0 = 不抖）

# ── 运行时
var phase := PH_IDLE
var cool_t := 0.0            # 空闲已经数了多久
var phase_t := 0.0           # 当前阶段已经跑了多久
var t_acc := 0.0             # 累计时间（画旋转/滑动用，不受冻结影响）
var _hold_t := 0.0           # 这轮空袭已经占着魔术师多久（兜底用，见 holds_form）
var zone_c := Vector2.ZERO   # 防空区中心
var zone_w := 540.0          # 这一次摇到的宽（运行时，不是参数）
var zone_h := 540.0          # 这一次摇到的高（运行时，不是参数）
var zone_hw := 270.0         # 实际用上的半宽（夹过场地）
var zone_hh := 270.0         # 实际用上的半高
var wave_i := 0              # 炸到第几轮
var shot_i := 0              # 本轮已经放了几发
var wave_t := 0.0            # 本轮已经跑了多久
var bombs: Array = []        # 在飞的落点标记 {p, t, left}
var booms: Array = []        # 爆炸特效 {p, t}
var raid_hits := 0           # 这一轮空袭打中了几发（算技能命中用）

# ── 命中率统计（口径：一次空袭 = 一次发起；这一轮至少炸到一次 = 一次命中）
var _raid_open := false


func _init() -> void:
	display_name = "防空球"
	color = Color("#b0442c")
	radius = 62.0
	hp = 150.0
	max_hp = 150.0
	mass = 130.0
	travel_speed = 260.0
	contact_damage = 1.0


func on_spawn() -> void:
	phase = PH_IDLE
	cool_t = 0.0
	phase_t = 0.0
	t_acc = 0.0
	wave_i = 0
	shot_i = 0
	wave_t = 0.0
	bombs.clear()
	booms.clear()
	raid_hits = 0
	_raid_open = false


func on_battle_reset() -> void:
	on_spawn()


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "zone_min", "label": "防空区 · 最短边长", "type": "num", "min": 80.0, "max": 2400.0, "step": 10.0, "group": "防空区"},
		{"key": "zone_max", "label": "防空区 · 最长边长", "type": "num", "min": 80.0, "max": 2400.0, "step": 10.0, "group": "防空区"},
		{"key": "interval", "label": "间隔 · 炸完到下次警报（秒）", "type": "num", "min": 1.0, "max": 60.0, "step": 0.1, "group": "防空区"},
		{"key": "warn_time", "label": "警报持续（秒）", "type": "num", "min": 0.3, "max": 20.0, "step": 0.1, "group": "防空区"},
		{"key": "waves", "label": "炮火 · 炸几轮", "type": "num", "min": 1.0, "max": 20.0, "step": 1.0, "group": "炮火"},
		{"key": "wave_gap", "label": "炮火 · 每轮间隔（秒）", "type": "num", "min": 0.05, "max": 5.0, "step": 0.01, "group": "炮火"},
		{"key": "shells", "label": "炮火 · 每轮几发", "type": "num", "min": 1.0, "max": 24.0, "step": 1.0, "group": "炮火"},
		{"key": "shell_gap", "label": "炮火 · 同轮每发错开（秒）", "type": "num", "min": 0.0, "max": 1.0, "step": 0.01, "group": "炮火"},
		{"key": "shell_damage", "label": "炮火 · 每发伤害", "type": "num", "min": 0.0, "max": 200.0, "step": 0.5, "group": "炮火"},
		{"key": "blast_r", "label": "炮火 · 爆炸半径", "type": "num", "min": 10.0, "max": 600.0, "step": 5.0, "group": "炮火"},
		{"key": "lead_time", "label": "炮火 · 落点标记亮多久", "type": "num", "min": 0.02, "max": 2.0, "step": 0.02, "group": "炮火"},
		{"key": "shake_amp", "label": "手感 · 爆炸抖动（像素，0=不抖）", "type": "num", "min": 0.0, "max": 40.0, "step": 0.5, "group": "手感"},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		bombs.clear()
		booms.clear()
		if world != null:
			world.stop_sfx_named("aa_raid_alarm")
			world.stop_sfx_named("aa_raid_bomb")
		return

	t_acc += dt
	# 兜底计时：空袭期间算「占着魔术师」。被冻住时 phase 会卡在警报里一直不动，
	# 万一永远不结束，别把魔术师永久卡死 —— 40 秒后放它走
	if phase != PH_IDLE:
		_hold_t += dt
	else:
		_hold_t = 0.0

	# 被冻住 / 被按停的时候整套流程一起停（不然警报还在响、炮还在落）
	var d := 0.0
	if freeze_t <= 0.0:
		d = dt * rate_mult()

	_update_booms(dt)

	# ── 沉默只压「蓄力」：进度【保留不清零】，沉默结束接着攒
	#   ⚠⚠ 2026-12-10 用户口径（第二次纠正，别搞反）：
	#     · 蓄力没完成时吃沉默 → 蓄力暂停，已攒的进度一点不丢
	#     · 蓄力已经完成（警报 / 轰炸开出去了）→ 沉默【不影响】，照常打完
	if (skill_blocked() or captured_by != null) and phase == PH_IDLE:
		return

	match phase:
		PH_IDLE:
			cool_t += d
			if cool_t >= maxf(interval, 0.05) and world != null:
				_open_zone()
		PH_WARN:
			phase_t += d
			if phase_t >= warn_time:
				_begin_bomb()
		PH_BOMB:
			_tick_bomb(d)


func _tick_bomb(d: float) -> void:
	wave_t += d

	# 本轮的发数按 shell_gap 一发放一发地放
	var want: int = int(shells)
	var due: int = mini(want, int(floor(wave_t / maxf(shell_gap, 0.001))) + 1)
	while shot_i < due:
		_drop_marker()
		shot_i += 1

	_update_bombs(d)

	var last_wave: bool = wave_i >= int(waves) - 1
	if last_wave and shot_i >= want and bombs.is_empty():
		_close_raid()
		return

	# 下一轮：本轮发完 + 隔够 wave_gap
	if shot_i >= want and wave_t >= maxf(shell_gap, 0.001) * want + wave_gap:
		if not last_wave:
			wave_i += 1
			shot_i = 0
			wave_t = 0.0


# 战局随机（不是视觉随机）
#   ⚠⚠ 2026-12-10 用户报：魔术师模仿的防空区每次都定在同一块地方。
#   根因是原来用 fx_randf_range()，而 fx_rng 的种子在基类里写死 20260101 ——
#   同一个球每次开区摇出的序列完全一样。
#   改用 world.rng（每局按 battle_seed 重新种，回放同 seed 仍然一致）。
func _rand(a: float, b: float) -> float:
	if world != null:
		return world.rng.randf_range(a, b)
	return fx_randf_range(a, b)


# ── 场地缩放（2026-12-10 用户）──
#   「我平衡了中等区域大小的范围，你帮我适配一下不同大小的地图，
#     就按中等大小的地图对应现在参数的大小等比例放缩防空范围」
#
# 参数页里 zone_min / zone_max 那一套，是用户在【中档场地 820】上一点点调出来的手感。
# 换场地时按边长比例放大缩小，保证防空区占场地的比例始终一样：
#   小 560 → ×0.683   中 820 → ×1.000   大 1400 → ×1.707
#
# ⚠ 只缩【几何尺寸】。interval / warn_time / wave_gap / shell_gap 这些是时间，
#   跟场地多大毫无关系，一个数都不许动。
# ⚠ blast_r（炮火杀伤圈）也跟着缩 —— 用户 2026-12-10 追加：「炮弹范围也跟着放缩」。
#   判定、落点圈、爆炸特效全走 blast_eff()，三处一定一致。
const BASE_ARENA := 820.0     # 参数页「中」档的边长，也是这套数值的标定场地

func arena_scale() -> float:
	if world == null:
		return 1.0
	var side: float = minf(world.ARENA.size.x, world.ARENA.size.y)
	if side <= 1.0:
		return 1.0
	return side / BASE_ARENA


# 这一轮实际生效的爆炸半径 = 参数 × 场地缩放
func blast_eff() -> float:
	return blast_r * arena_scale()


func _open_zone() -> void:
	phase = PH_WARN
	phase_t = 0.0
	raid_hits = 0
	_raid_open = true
	_hold_t = 0.0
	skill_cast += 1

	# 场地边界（world 一定有 ARENA；拿不到就退回 900 见方的老场地）
	var arena: Rect2 = world.ARENA
	if arena.size.x <= 1.0 or arena.size.y <= 1.0:
		arena = Rect2(Vector2.ZERO, Vector2(900, 900))

	# 这一次的长宽：下限 / 上限各摇一个数（宽高独立摇，所以可能是矩形也可能是方形）
	# ⚠ 上下限填成同一个数时【必须正好就是这个数】，别拿 maxf 兜底 —— 那会变成 [200,201]
	# ⚠⚠ 再乘场地缩放系数：参数页那套数是【中场地（820）】下调出来的手感，
	#    换小场/大场要按边长比例放大缩小，不然 560 场地上区比场地还大、
	#    1400 场地上又缩成一个小方块。
	var k: float = arena_scale()
	var lo: float = minf(zone_min, zone_max)
	var hi: float = maxf(zone_min, zone_max)
	zone_w = (lo if hi <= lo else _rand(lo, hi)) * k
	zone_h = (lo if hi <= lo else _rand(lo, hi)) * k

	# 夹进场地（单个方向最多占 94%，别正好贴住墙）
	zone_hw = clampf(zone_w * 0.5, 40.0, arena.size.x * 0.47)
	zone_hh = clampf(zone_h * 0.5, 40.0, arena.size.y * 0.47)

	var lx: float = arena.position.x + zone_hw
	var hx: float = arena.position.x + arena.size.x - zone_hw
	var ly: float = arena.position.y + zone_hh
	var hy: float = arena.position.y + arena.size.y - zone_hh
	if hx < lx:
		lx = arena.position.x + arena.size.x * 0.5
		hx = lx
	if hy < ly:
		ly = arena.position.y + arena.size.y * 0.5
		hy = ly
	zone_c = Vector2(_rand(lx, hx), _rand(ly, hy))
	# ⚠ 2026-12-10 用户给的警报录音（2 倍速），一开区就起，循环着放到警报结束
	if world != null:
		world.play_sfx_named("aa_raid_alarm", "aa_raid_alarm", -4.0, 1.0, true)


func _begin_bomb() -> void:
	phase = PH_BOMB
	phase_t = 0.0
	wave_i = 0
	shot_i = 0
	wave_t = 0.0
	# 警报停，换成轰炸铺底音（播一次；实际轰炸比它长也没关系，它先播完就算了）
	if world != null:
		world.stop_sfx_named("aa_raid_alarm")
		world.play_sfx_named("aa_raid_bomb", "aa_raid_bomb", -3.0)


func _close_raid() -> void:
	if world != null:
		world.stop_sfx_named("aa_raid_bomb")
	phase = PH_IDLE
	cool_t = 0.0
	phase_t = 0.0
	# 这一轮至少炸到一发的才算「命中」
	if _raid_open and raid_hits > 0:
		skill_hit += 1
	_raid_open = false


# 在区内随机点插一根落点标记
func _drop_marker() -> void:
	var jx: float = _rand(-zone_hw * 0.92, zone_hw * 0.92)
	var jy: float = _rand(-zone_hh * 0.92, zone_hh * 0.92)
	var bp: Vector2 = zone_c + Vector2(jx, jy)
	bombs.append({"p": bp, "left": maxf(lead_time, 0.02), "total": maxf(lead_time, 0.02)})


func _update_bombs(d: float) -> void:
	if bombs.is_empty():
		return
	var keep: Array = []
	for b in bombs:
		b["left"] = float(b["left"]) - d
		if float(b["left"]) <= 0.0:
			_explode(b["p"])
		else:
			keep.append(b)
	bombs = keep


func _update_booms(dt: float) -> void:
	if booms.is_empty():
		return
	var keep: Array = []
	for b in booms:
		b["t"] = float(b["t"]) + dt
		if float(b["t"]) < BOOM_LIFE:
			keep.append(b)
	booms = keep


func _explode(p: Vector2) -> void:
	booms.append({"p": p, "t": 0.0})
	if world == null:
		return

	# 屏幕抖一下
	if shake_amp > 0.0:
		world.shake(shake_amp, 0.20)

	# 音效：pitch 抖一点，免得听着像复读机
	# 单发炮弹爆炸（用户给的录音剪出来的），每发独立播一个，pitch 抖一下免得听成复读
	world.play_sfx("aa_shell", p, -2.0, fx_randf_range(0.88, 1.10))

	if shell_damage <= 0.0:
		return
	var hit := false
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		if p.distance_to(b.pos) <= blast_eff() + b.hit_radius():
			world.damage(b, shell_damage, self)
			hit = true
	if hit:
		raid_hits += 1


# ⚠⚠ 2026-12-10 用户口径：防空球被沉默【只压蓄力】，已经开出去的空袭不受影响。
#   基类 silence() 里会无条件调一次 interrupt_skill() 当场收招（那是给「放技能」的球准备的），
#   所以这里不能走 super —— 只要把沉默计时设上，让 skill_blocked() 生效就够了。
func silence(dur: float) -> void:
	if is_gone() or dur <= 0.0:
		return
	if dur > silence_t:
		silence_t = dur


# 魔术师模仿这球时用（见 entities/mimic.gd 的 _form_busy）：
#   空袭一旦放出去就是「脱手」的，变身时间到了也不许把 form 换走，
#   否则 end_form() 里那句 interrupt_skill() 会把正在打的炮火当场收掉。
func holds_form() -> bool:
	return phase != PH_IDLE and _hold_t < 40.0


# 被压制 / 强制封技（外部直接调，比如被禁锢打断）：警报和炮火一起收
func interrupt_skill() -> void:
	if world != null:
		world.stop_sfx_named("aa_raid_alarm")
		world.stop_sfx_named("aa_raid_bomb")
	bombs.clear()
	booms.clear()
	phase = PH_IDLE
	cool_t = 0.0
	phase_t = 0.0
	_raid_open = false


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

func draw_extra(ci, _font) -> void:
	if phase != PH_IDLE:
		_draw_zone(ci)
	for b in booms:
		_draw_boom(ci, b)
	for b in bombs:
		_draw_marker(ci, b)
	_draw_body(ci)
	# 挨打白闪：跳过默认球体绘制以后，这一下得自己补
	if flash > 0.02:
		ci.draw_circle(pos, radius, Color(1, 1, 1, flash * 0.3))


# ⚠⚠ 2026-12-11 用户：「防空球实际外貌和球库不一致，球库里的是纯色的橙球」。
#   根因就是这个函数没写：main._draw_ball_icon() 先问 has_custom_body()，
#   答 false 就直接 `draw_circle(b.pos, b.radius, b.color)` 画一颗纯色圆 ——
#   球库里那颗橙球就是 color = #b0442c 的默认圆，跟场上那颗雷达球半点关系没有。
#   战场上没露馅，是因为 _draw_body 的底盘 92% 不透明，正好盖住了下面那个圆。
func has_custom_body() -> bool:
	return true


# 天线的红点顶到 1.18r、充能环画在 r+12（r=60 时是 1.2r），
# 图标不整体缩一点会被格子边裁掉半截
func icon_margin() -> float:
	return 1.28


func _draw_body(ci) -> void:
	var r := radius

	# 底盘：深铁灰 + 一圈冷亮边（跟球库其它球放一起不至于糊成一团黑）
	ci.draw_circle(pos, r, Color(0.16, 0.19, 0.21, 0.92))
	ci.draw_arc(pos, r, 0.0, TAU, 56, Color(0.70, 0.76, 0.80, 0.50), 2.6, true)

	# 内凹的雷达屏
	var sr: float = r * 0.74
	ci.draw_circle(pos, sr, Color(0.05, 0.08, 0.08, 0.95))
	ci.draw_arc(pos, sr, 0.0, TAU, 44, Color(0.42, 0.52, 0.50, 0.40), 1.6, true)

	# 雷达同心圈 + 十字
	for k in [0.36, 0.68]:
		ci.draw_arc(pos, sr * float(k), 0.0, TAU, 32, Color(0.45, 0.85, 0.62, 0.14), 1.2, true)
	ci.draw_line(pos + Vector2(-sr * 0.92, 0), pos + Vector2(sr * 0.92, 0), Color(0.45, 0.85, 0.62, 0.12), 1.2)
	ci.draw_line(pos + Vector2(0, -sr * 0.92), pos + Vector2(0, sr * 0.92), Color(0.45, 0.85, 0.62, 0.12), 1.2)

	# 扫掠扇区
	var sweep: float = fmod(t_acc * 1.7, TAU)
	var pts := PackedVector2Array()
	pts.append(pos)
	for i in 11:
		var a: float = sweep + 0.62 * float(i) / 10.0
		pts.append(pos + Vector2(cos(a), sin(a)) * sr * 0.94)
	ci.draw_colored_polygon(pts, Color(0.45, 0.95, 0.68, 0.17))
	ci.draw_line(pos, pos + Vector2(cos(sweep), sin(sweep)) * sr * 0.94,
		Color(0.60, 1.0, 0.78, 0.75), 2.8)

	# 顶部小天线 + 呼吸红点
	var top: Vector2 = pos + Vector2(0, -r * 1.06)
	ci.draw_line(pos + Vector2(0, -r * 0.86), top, Color(0.62, 0.68, 0.72, 0.75), 2.4)
	var blink: float = 0.35 + 0.65 * (0.5 + 0.5 * sin(t_acc * (6.0 if phase == PH_WARN else 2.2)))
	ci.draw_circle(top, r * 0.12, Color(1.0, 0.32, 0.24, 0.30 + 0.55 * blink))
	ci.draw_circle(top, r * 0.06, Color(1.0, 0.72, 0.62, 0.85 * blink))

	# 充能环：到下一次警报还剩多少
	var prog: float = 1.0
	if phase == PH_IDLE:
		prog = clampf(cool_t / maxf(interval, 0.05), 0.0, 1.0)
	ci.draw_arc(pos, r + 12.0, 0.0, TAU, 56, Color(1, 1, 1, 0.06), 6.0)
	if prog > 0.001:
		ci.draw_arc(pos, r + 12.0, -PI * 0.5, -PI * 0.5 + TAU * prog, 56,
			Color(1.0, 0.42, 0.30, 0.35 + 0.35 * prog), 6.0)


func _draw_zone(ci) -> void:
	var r := Rect2(zone_c - Vector2(zone_hw, zone_hh), Vector2(zone_hw, zone_hh) * 2.0)
	var pulse: float = 0.5 + 0.5 * sin(t_acc * (9.0 if phase == PH_WARN else 5.0))

	# 底色：一层薄红
	ci.draw_rect(r, Color(0.86, 0.16, 0.11, 0.075 + 0.050 * pulse))

	# 45° 危险条纹，随时间沿对角滑动（电影里那种警戒带）
	var spd: float = 110.0 if phase == PH_WARN else 55.0
	var off: float = fmod(t_acc * spd, STRIPE_P)
	var stripe_a: float = (0.20 + 0.09 * pulse) if phase == PH_WARN else 0.12
	var u := Vector2(1.0, 1.0).normalized()
	var span: float = zone_hw * 2.0 + zone_hh * 2.0
	var k: float = -zone_hh * 2.0 + off
	while k < zone_hw * 2.0:
		var p0: Vector2 = r.position + Vector2(k, 0.0)
		var seg: Array = _clip_seg(p0, u, span, r)
		if seg.size() == 2:
			ci.draw_line(seg[0], seg[1], Color(0.95, 0.22, 0.16, stripe_a), 4.5)
		k += STRIPE_P

	# 扫描线（警报期横扫，轰炸期慢扫）
	var scan_y: float = r.position.y + fmod(t_acc * (260.0 if phase == PH_WARN else 120.0), r.size.y)
	ci.draw_line(Vector2(r.position.x, scan_y), Vector2(r.end.x, scan_y),
		Color(1.0, 0.48, 0.36, 0.34 + 0.22 * pulse), 3.0)
	ci.draw_line(Vector2(r.position.x, scan_y - 4.0), Vector2(r.end.x, scan_y - 4.0),
		Color(1.0, 0.30, 0.22, 0.14), 7.0)

	# 边框：外粗内细
	ci.draw_rect(r, Color(1.0, 0.32, 0.24, 0.62 + 0.30 * pulse), false, 3.5)
	ci.draw_rect(r.grow(-7.0), Color(1.0, 0.62, 0.52, 0.16 + 0.10 * pulse), false, 1.0)

	# 警报期：边框四角小刻度，像被钉住的警戒框
	if phase == PH_WARN:
		var tick: float = 26.0
		var c := Color(1.0, 0.42, 0.32, 0.55 + 0.30 * pulse)
		for corner in [Vector2(r.position.x, r.position.y), Vector2(r.end.x, r.position.y),
				Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.end.y)]:
			var sx: float = 1.0 if corner.x <= r.position.x + 1.0 else -1.0
			var sy: float = 1.0 if corner.y <= r.position.y + 1.0 else -1.0
			ci.draw_line(corner, corner + Vector2(tick * sx, 0), c, 3.0)
			ci.draw_line(corner, corner + Vector2(0, tick * sy), c, 3.0)


func _draw_marker(ci, b: Dictionary) -> void:
	var p: Vector2 = b["p"]
	var total: float = maxf(float(b["total"]), 0.001)
	var k: float = clampf(float(b["left"]) / total, 0.0, 1.0)   # 1 → 0
	var br: float = blast_eff()          # 落点圈跟着场地缩放，不然大场上圈比实际杀伤小一圈
	# 收缩圈 + 快速旋转的十字
	var rr: float = br * (0.45 + 0.55 * k)
	ci.draw_arc(p, rr, 0.0, TAU, 36, Color(1.0, 0.42, 0.32, 0.35 + 0.50 * (1.0 - k)), 3.2)
	ci.draw_arc(p, br * 0.30, 0.0, TAU, 26, Color(1.0, 0.66, 0.54, 0.55), 2.2)
	var a: float = t_acc * 7.0
	for i in 4:
		var d: Vector2 = Vector2(cos(a + TAU * float(i) / 4.0), sin(a + TAU * float(i) / 4.0))
		ci.draw_line(p + d * br * 0.55, p + d * br * 0.85,
			Color(1.0, 0.58, 0.45, 0.72), 2.6)
	ci.draw_circle(p, 4.5, Color(1.0, 0.88, 0.78, 0.95))


func _draw_boom(ci, b: Dictionary) -> void:
	var t: float = clampf(float(b["t"]) / BOOM_LIFE, 0.0, 1.0)
	var fade: float = 1.0 - t
	var p: Vector2 = b["p"]
	var br: float = blast_eff()

	# 冲击波：两圈不同速度
	ci.draw_arc(p, br * (0.20 + 1.05 * t), 0.0, TAU, 40,
		Color(1.0, 0.55, 0.35, 0.62 * fade), 15.0 * fade + 2.0)
	ci.draw_arc(p, br * (0.10 + 0.66 * t), 0.0, TAU, 34,
		Color(1.0, 0.96, 0.86, 0.85 * fade), 4.5 * fade + 1.2)

	# 火球心
	var core: float = br * 0.62 * (1.0 - t * 0.50)
	ci.draw_circle(p, core, Color(1.0, 0.46, 0.16, 0.62 * fade))
	ci.draw_circle(p, core * 0.70, Color(1.0, 0.76, 0.38, 0.72 * fade))
	ci.draw_circle(p, core * 0.40, Color(1.0, 0.96, 0.82, 0.80 * fade))

	# 碎片：八条朝外的短线
	var a0: float = float(int(p.x * 7.0) % 8) * 0.4
	for i in 11:
		var ang: float = a0 + TAU * float(i) / 11.0
		var d0: float = br * (0.34 + 0.62 * t)
		var d1: float = d0 + br * 0.40 * fade
		ci.draw_line(p + Vector2(cos(ang), sin(ang)) * d0,
			p + Vector2(cos(ang), sin(ang)) * d1,
			Color(1.0, 0.74, 0.42, 0.65 * fade), 3.2 * fade + 0.9)


# 线段裁到轴对齐矩形里（警戒条纹要贴着区框，不能漏到场地上去）
func _clip_seg(p0: Vector2, u: Vector2, ln: float, r: Rect2) -> Array:
	var t0 := 0.0
	var t1 := ln
	for axis in 2:
		var o: float = p0[axis]
		var dv: float = u[axis]
		var lo: float = r.position[axis]
		var hi: float = r.position[axis] + r.size[axis]
		if absf(dv) < 0.000001:
			if o < lo or o > hi:
				return []
			continue
		var ta: float = (lo - o) / dv
		var tb: float = (hi - o) / dv
		if ta > tb:
			var tmp: float = ta
			ta = tb
			tb = tmp
		t0 = maxf(t0, ta)
		t1 = minf(t1, tb)
	if t1 <= t0:
		return []
	return [p0 + u * t0, p0 + u * t1]


# ═══════════════════════════════════════════════════════════════
#  说明文字（参数页 / 图鉴用）
# ═══════════════════════════════════════════════════════════════

func phase_text() -> String:
	match phase:
		PH_WARN:
			return "警报中 %.1fs 后开炸" % maxf(0.0, warn_time - phase_t)
		PH_BOMB:
			return "轰炸 第%d/%d轮" % [wave_i + 1, int(waves)]
		_:
			return "待命 %.1fs" % maxf(0.0, interval - cool_t)


func codex_intro() -> String:
	return "背着一台小雷达的防空指挥球。它不追人，只划地盘——每隔一阵在地图上圈出一块方形防空区，拉响警报，然后让炮火把那一块犁一遍。"


func codex_points() -> Array:
	return [
		"每隔一段时间在地图随机位置开一块防空区，边长在「最短边长」到「最长边长」之间随机，宽高各摇一次，所以可能是方的也可能是长的",
		"防空区先响警报：红色警戒条纹滑动 + 扫描线来回扫，持续「警报持续」秒",
		"警报结束后开始轰炸：分多轮，每轮多发出击，落点在区内随机",
		"每发落弹前有落点标记，圈会收缩到爆炸半径，看见就能闪",
		"每发爆炸对半径内每个敌人造成伤害，同时屏幕轻微抖一下",
		"只炸敌人，不打队友，自己也不会被自己的炮火伤到",
		"被冻住 / 被按停的时候整套流程一起暂停，解冻后接着走",
		"被沉默只压住蓄力（进度不清零）；已经拉响警报的空袭照常打完，沉默拦不住",
		"防空区在场地边角时会自动往里收，不会有一半落在线外",
	]
