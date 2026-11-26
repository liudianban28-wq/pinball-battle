extends Node2D

# ═══════════════════════════════════════════════════════════════
#  太阳舞（Sun Dance）· 光之女皇二创特效 —— 弹球对战适配版
#
#  原版 demo：一个全屏 ColorRect + 一个 shader，三组光刃依次辐射、顺时针加速转。
#  纯视觉，不造成伤害、不做命中判定、不碰任何战斗逻辑。
#
#  ── 相对 demo 改了哪三处（都是弹球对战里会直接翻车的）──
#  ① 弹球对战【没有 Camera2D】，整个世界是靠 main._draw() 里的
#     draw_set_transform(world_off, 0, world_zoom) 画出来的。
#     demo 那句 get_canvas_transform() * global_position 在这里恒等于原坐标，
#     光刃中心会跑到屏幕左上角去。所以这里直接吃 host 的 world_off / world_zoom。
#  ② 场地只占屏幕中间一块（竖屏 1080×1920，场地 820² 左右），
#     不裁剪的话光刃会糊到 HUD 和场外墙上 —— 加了 arena_uv 裁剪。
#  ③ 弹球对战里球【一刻不停地动】，demo 那种「play 时定死一个坐标」不够用，
#     这里每帧跟着 follow.pos 走。
#
#  ── 用法（在球里）──
#    const SUN := preload("res://特效/sun_dance/sun_dance.gd")
#    var fx = SUN.new()
#    fx.host = world          # main，提供 world_off / world_zoom / view_size / arena_screen
#    fx.follow = self         # 跟着这颗球跑；也可以不设，用 fx.fixed_pos
#    world.add_child(fx)      # ⚠ 挂在 main 下面，才会画在所有球和血条之上
#    fx.play()
#
#  ⚠ 节点留着复用，播完只是 visible = false。反复 new 会白造 Viewport 资源。
#  ⚠ 不要在外面再套 CanvasLayer / ColorRect，会亮度翻倍。
#  ⚠ 这是 blend_add 叠加混合：场地底色是 #1c222c（很深），效果会很好看；
#    换成浅底场景会被冲淡，那时要降 intensity。
# ═══════════════════════════════════════════════════════════════

signal cast_started
signal cast_finished

const SHADER_PATH := "res://特效/sun_dance/sun_dance.gdshader"

# ── 宿主与跟随 ──
var host = null                 # main；为 null 时退化成整屏、坐标按全局
var follow = null               # 有 .pos 的东西（球）；为 null 用 fixed_pos
var fixed_pos := Vector2.ZERO   # follow 为空时的世界坐标

# ── 形态 ──
var ray_count := 6              # 每组光刃数
var set_count := 3              # 组数（1~3）
var set_angle_offset_deg := 15.0
var max_radius := 780.0         # 光刃长度（**屏幕像素**；球里一般按场地边长算）
var thickness := 0.0042         # 半宽，占屏幕高度的比例
var taper_amount := 0.28        # 末端宽度倍数（刀尖）
var root_width := 1.35          # 根部宽度倍数（越大「粗→细」越明显）
var edge_soft := 0.65           # 边缘光晕化 0 = 硬刀锋 / 1 = 柔光带
var tip_fade := 0.32            # 末端在最后百分之几的长度里淡出（收长度）
var core_size := 0.014          # 中心核心半径（屏幕高的比例）
var core_radius_px := 0.0       # > 0 时用像素直接指定核心半径，覆盖 core_size
var root_gap := 0.0             # 根部让位（占刃长比例）：刀锋从中心外多远处才开始亮

# ── 节奏 ──
var set_delay := 0.16
var grow_time := 0.14
var spin_duration := 2.15
var fade_time := 0.55

# ── 转速 ──
var spin_speed_start := 0.42
var spin_speed_end := 0.62
var spin_dir := 1.0             # 1 顺时针 / -1 逆时针

# ── 外观 ──
var enraged := false
var pure_mix := 0.0             # 1 = 低血狂暴：彩与金全收掉，只剩太阳般的纯白光
var intensity := 1.0
var quality := 2                # 0 省电 / 1 标准 / 2 完整
var clip_to_arena := true
var ray_shader: Shader = null

var _rect: ColorRect = null
var _mat: ShaderMaterial = null

var _spin := 0.0
var _t := 0.0
var _total := 0.0
var _playing := false

var _offsets := [0.0, 0.0, 0.0]
var _alphas := [0.0, 0.0, 0.0]
var _lens := [0.0, 0.0, 0.0]


func _ready() -> void:
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.color = Color(1, 1, 1, 1)
	_rect.visible = false

	_mat = ShaderMaterial.new()
	_mat.shader = ray_shader if ray_shader != null else (load(SHADER_PATH) as Shader)
	_rect.material = _mat

	add_child(_rect)
	set_physics_process(false)


# 播一次。返回这次演出总秒数，方便球的冷却直接排
func play() -> float:
	_spin = 0.0
	_t = 0.0
	for i in range(3):
		_offsets[i] = deg_to_rad(set_angle_offset_deg) * float(i) if i < set_count else 0.0
		_alphas[i] = 0.0
		_lens[i] = 0.0

	_total = total_duration()
	_playing = true
	if _rect != null:
		_rect.visible = true
	set_physics_process(true)
	_push_uniforms()
	cast_started.emit()
	return _total


func stop() -> void:
	_playing = false
	if _rect != null:
		_rect.visible = false
	set_physics_process(false)
	_alphas = [0.0, 0.0, 0.0]
	_lens = [0.0, 0.0, 0.0]
	_push_uniforms()


func is_casting() -> bool:
	return _playing


func total_duration() -> float:
	"""从第一组出现到全部淡出的总秒数（排冷却用这个）。"""
	var n: int = clampi(set_count, 1, 3)
	return float(n - 1) * set_delay + grow_time + spin_duration


# ⚠⚠ 必须走【物理帧】而不是 _process：这个特效的坐标会被游戏逻辑读去做命中判定
#   （女皇的 _rainbow_hit 每帧拿 star_world_pos 判伤害）。_process 的 delta 是真实耗时，
#   60fps 和 144fps 下「同一个 tick」取到的位置不一样 → 同一个种子跑不出同一局。
#   2026-11-15 同种子复现排查的结论。
func _physics_process(delta: float) -> void:
	if not _playing:
		return

	_t += delta

	# 顺时针加速段（屏幕 y 向下，角度递增即顺时针）
	var progress: float = clampf(_t / maxf(_total, 0.001), 0.0, 1.0)
	_spin += lerpf(spin_speed_start, spin_speed_end, progress) * delta

	var fade_start: float = _total - fade_time

	for i in range(3):
		if i >= set_count:
			continue
		var local: float = _t - float(i) * set_delay
		if local <= 0.0:
			_alphas[i] = 0.0
			_lens[i] = 0.0
			continue
		# 生长
		# ⚠ 曲线 0.35 会把「憋半天然后嗖一下窜出去」做出来 —— 太快太突兀，
		#   换成 0.8（接近线性、略慢起），伸出速度就完全由 grow_time 一个旋钮说了算
		var g: float = clampf(local / maxf(grow_time, 0.001), 0.0, 1.0)
		_lens[i] = ease(g, 0.8)
		# 透明度：快速淡入 + 尾部整体淡出
		var alpha: float = clampf(local / 0.07, 0.0, 1.0)
		if _t > fade_start:
			alpha *= clampf(1.0 - (_t - fade_start) / maxf(fade_time, 0.001), 0.0, 1.0)
		_alphas[i] = alpha

	_push_uniforms()

	if _t >= _total:
		stop()
		cast_finished.emit()


# 世界坐标 → 屏幕（canvas）坐标。
# ⚠ 弹球对战没有 Camera2D，这条换算必须自己写死，跟 main._draw() 里
#   draw_set_transform(world_off, 0, world_zoom) 用的是同一套。
func _world_to_screen(wp: Vector2) -> Vector2:
	if host == null:
		return get_global_transform_with_canvas() * wp
	return host.world_off + wp * host.world_zoom


# ═══════════════════════════════════════════════════════════════
#  给「要拿它做伤害判定」的球读的接口
#  ⚠ 判定必须跟 shader 里画的完全一致，所以这两个换算写死在这里，
#    球那边不许自己拍脑袋用「角度差 < 某个值」——那是扇形，不是等宽刀锋。
# ═══════════════════════════════════════════════════════════════

# 当前旋转角（已经把 spin_dir 算进去，直接跟 atan2 的角度比）
func current_spin() -> float:
	return _spin * spin_dir


# 第 i 组的角度偏移（同样已经算进 spin_dir）
func current_offset(i: int) -> float:
	return _offsets[clampi(i, 0, 2)] * spin_dir


func current_alpha(i: int) -> float:
	return _alphas[clampi(i, 0, 2)]


func current_len(i: int) -> float:
	return _lens[clampi(i, 0, 2)]


# 这一发现在还在动的组数
func playing_sets() -> int:
	return clampi(set_count, 1, 3)


# 光刃在「离圆心多远」处的半宽（屏幕像素）。
# rn = r / max_radius，跟 shader 里的 rn 是同一个数。
func half_width_at(rn: float) -> float:
	var rn_c: float = clampf(rn, 0.0, 1.0)
	var rn_t: float = lerpf(rn_c, sqrt(rn_c), 0.5)
	var vp: Vector2 = _vp()
	return thickness * vp.y * lerpf(root_width, taper_amount, rn_t)


func _vp() -> Vector2:
	if host != null:
		return host.view_size
	return get_viewport_rect().size


func _push_uniforms() -> void:
	if _rect == null or _mat == null:
		return
	var vp: Vector2
	if host != null:
		vp = host.view_size
	else:
		vp = get_viewport_rect().size
	if vp.y <= 0.0:
		return

	_rect.position = Vector2.ZERO
	_rect.size = vp

	var wp: Vector2 = fixed_pos
	if follow != null and is_instance_valid(follow):
		wp = follow.pos
	var sp: Vector2 = _world_to_screen(wp)

	_mat.set_shader_parameter("center_uv", sp / vp)
	_mat.set_shader_parameter("aspect_vec", Vector2(vp.x / vp.y, 1.0))
	_mat.set_shader_parameter("spin", _spin)
	_mat.set_shader_parameter("spin_dir", spin_dir)
	_mat.set_shader_parameter("ray_count", float(maxi(ray_count, 1)))
	_mat.set_shader_parameter("thickness", thickness)
	_mat.set_shader_parameter("length_ratio", max_radius / vp.y)
	_mat.set_shader_parameter("taper_amount", taper_amount)
	_mat.set_shader_parameter("root_width", maxf(root_width, 0.05))
	_mat.set_shader_parameter("edge_soft", clampf(edge_soft, 0.0, 1.0))
	_mat.set_shader_parameter("tip_fade", clampf(tip_fade, 0.02, 0.9))
	# ⚠ core_size 的口径是「屏幕高的比例」。球里想按像素算，就填 core_radius_px，
	#   这里换算一下 —— 不然换分辨率核心大小会跟着变，球会被白团吞掉
	var cs: float = core_size
	if core_radius_px > 0.0:
		cs = core_radius_px / vp.y
	_mat.set_shader_parameter("core_size", cs)
	_mat.set_shader_parameter("root_gap", clampf(root_gap, 0.0, 0.6))
	_mat.set_shader_parameter("enraged_mix", 1.0 if enraged else 0.0)
	_mat.set_shader_parameter("pure_mix", clampf(pure_mix, 0.0, 1.0))
	_mat.set_shader_parameter("intensity", intensity)
	_mat.set_shader_parameter("quality", clampi(quality, 0, 2))
	_mat.set_shader_parameter("set_offset", Vector3(_offsets[0], _offsets[1], _offsets[2]))
	_mat.set_shader_parameter("set_alpha", Vector3(_alphas[0], _alphas[1], _alphas[2]))
	_mat.set_shader_parameter("set_len", Vector3(_lens[0], _lens[1], _lens[2]))

	# 场地裁剪矩形（UV）
	if clip_to_arena and host != null:
		var ar: Rect2 = host.arena_screen
		_mat.set_shader_parameter("arena_uv", Vector4(
			ar.position.x / vp.x, ar.position.y / vp.y,
			ar.size.x / vp.x, ar.size.y / vp.y))
	else:
		_mat.set_shader_parameter("arena_uv", Vector4(0.0, 0.0, 1.0, 1.0))
