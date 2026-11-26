extends Node2D

## 光之女皇「永恒彩虹」（扩散版）特效 —— 弹球对战适配版
##
## 13 个星弹沿螺旋向外盘开，到最远处停住并淡出，不往回卷。
## 纯视觉，不造成任何伤害。
##
## 用法跟太阳舞完全一致：
##   var fx = preload("res://特效/everlasting_rainbow/everlasting_rainbow.gd").new()
##   fx.host = world        # main，提供 world_off / world_zoom / view_size / arena_screen
##   fx.follow = self       # 跟着这颗球跑；不设就用 fixed_pos
##   world.add_child(fx)    # ⚠ 挂在 main 下面
##   fx.play(fixed_pos)     # at 是【世界坐标】
##
## ── 相对原包改了三处，每一处都是弹球对战必须的 ──
##
## 1. **去掉 CanvasLayer**。原包自己建了一层 CanvasLayer + ColorRect。
##    弹球对战的太阳舞注释里写得很清楚：「⚠ 不要在外面再套 CanvasLayer / ColorRect，
##    会亮度翻倍」—— 我们的做法是 fx 自己就是 Node2D，ColorRect 直接当它的子节点。
##    这个节点要挂在 main 下面，才会画在所有球和血条之上。
##
## 2. **坐标换算**。原包用 `get_viewport().get_canvas_transform() * global_position`，
##    那是「有 Camera2D」的世界。**弹球对战没有 Camera2D**，屏幕坐标必须手写：
##    `world_off + pos * world_zoom`（和太阳舞一模一样）。
##
## 3. **场地裁剪 + 不开全局 glow**。见 .gdshader 文件头的说明。

signal cast_started
signal cast_finished

# ── 形态 ──
var star_count := 13              # 星数 = 花瓣数
var track_spin := 0.0             # 轨迹整体额外旋转圈数
var radius_mult := 0.88           # 轨迹最大半径 = 基准 × 这个倍数
var base_radius := 0.0            # 基准半径（世界单位）。> 0 时优先用它（球的自身半径），
                                  # 让技能范围跟着球体积走；= 0 时退回「场地半边长」
var stagger := 0.0               # 每颗弹药错开多久出发（秒）。⚠ 默认 0 = 13 颗【一起冲出去】
var spiral_p := 1.70              # 螺旋间隔递增指数（>1 = 越往外间隔越大）
var max_radius_px := 520.0        # 没有 host 时的兜底半径（像素）
var trail_len := 0.32             # 拖尾长度（占整条轨迹参数的比例）
var trail_width := 0.0055         # 拖尾线宽（占屏幕高度的比例）
var star_size := 0.013            # 星头大小（占屏幕高度的比例）

# ── 节奏 ──
var duration := 1.6               # 从出现到收工的总时长（秒）
var fade_time := 0.45             # 收尾淡出时间（秒）
var spread_ratio := 0.5           # 进度上限。0.5 = 只扩散不回收；1.0 = 来回一趟

# ── 外观 ──
var enraged := false            # 暴怒形态：转亮金色
var pure_mix := 0.0             # 1 = 低血狂暴：彩与金全收掉，只剩太阳般的纯白光
var intensity := 1.0
var quality := 1                  # 0 只画星和尾 / 1 加整体柔光
var glow_strength := 0.16         # 整体柔光强度（代替原包要求的全局 glow）
var hue_shift := 0.0              # 彩虹相位，每次播放错开一点

# ── 坐标来源 ──
var host = null                   # main
var follow = null                 # 有 .pos 的东西（球）；为 null 用 fixed_pos
var fixed_pos := Vector2.ZERO     # follow 为空时的世界坐标
var clip_to_arena := true         # 场地外一个像素都不许亮

var _rect: ColorRect = null
var _mat: ShaderMaterial = null
var _t := 0.0
var _playing := false

# 每颗弹药一份状态。
#   star_t[i]    这颗星当前走到轨迹的哪个参数（0..1）
#   star_alive[i] 1 = 还在飞 / 0 = 撞到人消失了
# ⚠ 这两串是「弹药」的真相，特效只管画；碰撞判定由球那边做（它才知道谁在哪）。
var star_t := PackedFloat32Array()
var star_alive := PackedFloat32Array()
var star_dead := PackedFloat32Array()
const MAX_STARS := 24


func _ready() -> void:
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.color = Color(1, 1, 1, 1)
	_rect.visible = false

	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://特效/everlasting_rainbow/everlasting_rainbow.gdshader")
	_rect.material = _mat

	# ⚠⚠ ColorRect 挂在 Node2D 下，**不能用 set_anchors_preset(PRESET_FULL_RECT)**：
	#   anchors 铺满之后再设 size 会互相打架，实测 rect 比屏幕大一圈 →
	#   UV→像素换算全错 → 光柱又粗又跑出场地边框（2026-11-07 光矢栽过一次）。
	#   这里跟太阳舞一样：anchors 保持默认（全是 0），只靠 position/size。
	add_child(_rect)
	_reset_stars()
	set_physics_process(false)


## 从世界坐标 `at` 处展开一次永恒彩虹。
func play(at: Vector2) -> void:
	fixed_pos = at
	_t = 0.0
	_playing = true
	_reset_stars()
	if _rect != null:
		_rect.visible = true
	set_physics_process(true)
	cast_started.emit()


func stop() -> void:
	_playing = false
	if _rect != null:
		_rect.visible = false
	set_physics_process(false)


func is_casting() -> bool:
	return _playing


func total_duration() -> float:
	return duration


# ⚠⚠ 必须走【物理帧】而不是 _process：这个特效的坐标会被游戏逻辑读去做命中判定
#   （女皇的 _rainbow_hit 每帧拿 star_world_pos 判伤害）。_process 的 delta 是真实耗时，
#   60fps 和 144fps 下「同一个 tick」取到的位置不一样 → 同一个种子跑不出同一局。
#   2026-11-15 同种子复现排查的结论。
func _physics_process(delta: float) -> void:
	if not _playing:
		return

	_t += delta

	# 扩散阶段走完就停住，之后只做淡出，不再往回卷
	var spread_end := maxf(duration - fade_time, 0.001)
	var spread_t := clampf(_t / spread_end, 0.0, 1.0)
	var p := spread_t * spread_ratio

	# 收尾淡出
	var a := 1.0
	if _t > spread_end:
		a = clampf(1.0 - (_t - spread_end) / maxf(fade_time, 0.001), 0.0, 1.0)

	# 每颗弹药【错峰出发】：第 i 颗晚 i×stagger 秒才飞，各自跑自己的完整轨迹。
	#   ⚠⚠⚠ 默认 stagger = 0 → 13 颗【一起冲出去】（用户 2026-11-07 明确要求）。
	#     stagger > 0 时第 i 颗晚 i×stagger 秒才飞，每颗的出发时刻都错开。
	#   ⚠ 之前这里默认 0.03（错峰），效果是「一颗一颗往外爬」——
	#     用户看着像一圈一圈地出，不是他要的。现在默认 0，参数仍留着让他自己调。
	#   ⚠⚠⚠ 错峰还有一个副作用要记住：13 颗同时出发时 t_now 全相同 → 半径相同、
	#     角度各差 360/13 度 → 是【一个整齐的圆环】一起往外扩（这才是对的）。
	#     错峰时每颗半径不同 → 看起来像一条螺旋在爬（不对）。
	for i in star_count:
		if i >= star_t.size():
			break
		if star_dead[i] > 0.5:
			star_alive[i] = 0.0
			star_t[i] = -1.0
			continue
		var st: float = _t - float(i) * maxf(stagger, 0.0)
		if st <= 0.0:
			star_alive[i] = 0.0
			star_t[i] = -1.0
			continue
		star_alive[i] = 1.0
		star_t[i] = clampf(st / spread_end, 0.0, 1.0) * spread_ratio

	_push_uniforms(p, a)

	if _t >= duration:
		stop()
		cast_finished.emit()


func _reset_stars() -> void:
	star_t.resize(MAX_STARS)
	star_alive.resize(MAX_STARS)
	star_dead.resize(MAX_STARS)
	for i in MAX_STARS:
		star_t[i] = -1.0                 # -1 = 还没出发，不画
		star_alive[i] = 0.0
		star_dead[i] = 0.0


## 这颗弹药还活着吗
func star_is_alive(i: int) -> bool:
	return i >= 0 and i < star_alive.size() and star_alive[i] > 0.5 and star_dead[i] < 0.5


## 让这颗弹药消失（撞到人了）
func kill_star(i: int) -> void:
	if i >= 0 and i < star_alive.size():
		star_alive[i] = 0.0
		star_dead[i] = 1.0


## 这颗弹药当前的世界坐标（球那边拿它做碰撞判定）
func star_world_pos(i: int) -> Vector2:
	if i < 0 or i >= star_count:
		return Vector2.ZERO
	var t: float = clampf(star_t[i], 0.0, 1.0)
	var base: float = float(i) * (TAU / maxf(float(star_count), 1.0))
	var ang: float = spin_now() + base + TAU * t
	var r_world: float = radius_world() * pow(clampf(t / maxf(spread_ratio, 0.001), 0.0, 1.0), maxf(spiral_p, 0.05))
	return _center_world() + Vector2(cos(ang), sin(ang)) * r_world


## 当前的整体旋转角（弧度）
func spin_now() -> float:
	return track_spin * TAU * clampf(star_progress(), 0.0, 1.0)


## 当前进度（0..1，对应轨迹参数 0..spread_ratio）
func star_progress() -> float:
	var spread_end := maxf(duration - fade_time, 0.001)
	return clampf(_t / spread_end, 0.0, 1.0) * spread_ratio


## 轨迹最大半径（世界单位）
##   base_radius > 0 → 按【自身半径】算（2026-11-07 用户：「范围变成根据自身半径」）
##   否则退回老行为 = 场地半边长 × radius_mult
func radius_world() -> float:
	if base_radius > 0.0:
		return base_radius * maxf(radius_mult, 0.02)
	if host != null:
		return host.ARENA.size.x * 0.5 * maxf(radius_mult, 0.02)
	return max_radius_px


# 中心的世界坐标：跟着球就跟着球，否则用 fixed_pos
func _center_world() -> Vector2:
	if follow != null and is_instance_valid(follow):
		return follow.pos
	return fixed_pos


func _push_uniforms(p: float, a: float) -> void:
	if _rect == null or _mat == null:
		return
	var vp := _view_size()
	if vp.y <= 0.0:
		return

	_rect.position = Vector2.ZERO
	_rect.size = vp

	# 世界坐标 → 屏幕像素（弹球对战没有 Camera2D，只能手算）
	var sp := _world_to_screen(_center_world())

	# 轨迹最大半径（世界单位）→ 屏幕像素。
	#   ⚠ base_radius > 0 时按球的自身半径算；否则按【场地半边长】算 ——
	#     轨迹是从球心甩出去的，球心到场地边缘最多只有半边长。
	#     按整边长算的话，13 颗星头全落在场地外面 → 被 arena_uv 裁掉，
	#     「每条弧线末端一个亮白点」这个特效的招牌就没了（实拍翻车一次）。
	var r_px: float = radius_world()
	if host != null:
		r_px *= host.world_zoom

	_mat.set_shader_parameter("center_uv", sp / vp)
	_mat.set_shader_parameter("aspect_vec", Vector2(vp.x / vp.y, 1.0))
	_mat.set_shader_parameter("progress", p)
	_mat.set_shader_parameter("spin", track_spin * TAU * p)
	_mat.set_shader_parameter("star_count", float(star_count))
	# 每条轨迹一份状态：进度 + 生死
	var lt := PackedFloat32Array()
	var la := PackedFloat32Array()
	lt.resize(MAX_STARS)
	la.resize(MAX_STARS)
	for i in MAX_STARS:
		lt[i] = star_t[i] if i < star_t.size() else 0.0
		la[i] = star_alive[i] if i < star_alive.size() else 0.0
	_mat.set_shader_parameter("line_t", lt)
	_mat.set_shader_parameter("line_alive", la)
	_mat.set_shader_parameter("max_radius", r_px / vp.y)
	_mat.set_shader_parameter("trail_len", trail_len)
	_mat.set_shader_parameter("trail_width", trail_width)
	_mat.set_shader_parameter("star_size", star_size)
	_mat.set_shader_parameter("alpha", a * intensity)
	_mat.set_shader_parameter("hue_shift", hue_shift)
	_mat.set_shader_parameter("enraged_mix", 1.0 if enraged else 0.0)
	_mat.set_shader_parameter("pure_mix", clampf(pure_mix, 0.0, 1.0))
	_mat.set_shader_parameter("quality", quality)
	_mat.set_shader_parameter("glow_strength", glow_strength)
	_mat.set_shader_parameter("spread_ratio", clampf(spread_ratio, 0.05, 1.0))
	_mat.set_shader_parameter("spiral_p", maxf(spiral_p, 0.05))

	# 场地裁剪矩形（UV）
	if clip_to_arena and host != null:
		var ar: Rect2 = host.arena_screen
		_mat.set_shader_parameter("arena_uv", Vector4(
			ar.position.x / vp.x, ar.position.y / vp.y,
			ar.size.x / vp.x, ar.size.y / vp.y))
	else:
		_mat.set_shader_parameter("arena_uv", Vector4(0.0, 0.0, 1.0, 1.0))


func _view_size() -> Vector2:
	if host != null:
		return host.view_size
	return get_viewport_rect().size


func _world_to_screen(wp: Vector2) -> Vector2:
	if host != null:
		return host.world_off + wp * host.world_zoom
	return wp
