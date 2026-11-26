extends ColorRect

# ============================================================
#  光矢的 shader 载体（光之女皇球 · 技能二）
#
#  一个铺满屏幕的 ColorRect，全屏算最多 6 道光柱。
#  为什么不像别的球那样在 _draw() 里画：见 light_arrow.gdshader 文件头 ——
#  用户要的是太阳舞光刃那套质感（锥形刀锋 + 流动能量脉冲 + 彩虹边 + 加性），
#  这些必须逐像素算，polyline 逐层糊不出来。
#
#  ⚠⚠ 这个项目【没有 Camera2D】：世界坐标 → 屏幕坐标必须手算
#      screen = host.world_off + world_pos * host.world_zoom
#  ⚠ 场地只占屏幕中间一块，所以要给 shader 传 arena_uv 把场地外裁掉，
#    不然光柱会糊到 HUD 和场外墙上。
# ============================================================

const SHADER := preload("res://特效/light_arrow/light_arrow.gdshader")
const MAX_LINE := 6
const TAIL := 0.16          # 跟 queen_of_light.gd 的 BEAM_TAIL 一致

var host = null             # main（拿 world_off / world_zoom / view_size / ARENA）
var _mat: ShaderMaterial = null
var _la := PackedVector2Array()
var _lb := PackedVector2Array()
var _lit := PackedFloat32Array()
var _kk := PackedFloat32Array()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# ⚠⚠⚠ 别用 set_anchors_preset(PRESET_FULL_RECT)：
	#   父节点是 Node2D，anchors 铺满之后再设 size 会互相打架，
	#   实测出来的 rect 比屏幕大一圈 → UV→像素换算全错 →
	#   光柱又粗又跑出场地边框（2026-11-07 用户实机截图逮到的）。
	#   这里锚死左上角，尺寸完全由 sync() 里的 size = view_size 决定。
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 0.0
	anchor_bottom = 0.0
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	color = Color(1, 1, 1, 1)

	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	material = _mat

	_la.resize(MAX_LINE)
	_lb.resize(MAX_LINE)
	_lit.resize(MAX_LINE)
	_kk.resize(MAX_LINE)
	wipe()


# 一道光都不画（也顺便把节点藏起来，省掉整屏的 fragment 开销）
func wipe() -> void:
	for i in MAX_LINE:
		_la[i] = Vector2.ZERO
		_lb[i] = Vector2.ZERO
		_lit[i] = 0.0
		_kk[i] = 0.0
	if _mat != null:
		_mat.set_shader_parameter("line_n", 0)
	visible = false


# 把 queen_of_light 的 _beams 同步进 shader
#
#   beams = [{t, wind, travel, life, lines:[{a, b}, ...]}, ...]
#   golden = 亮金形态 0/1
#   looks  = {thickness, root_width, taper, edge_soft, tip_fade,
#             flow_freq, flow_speed, intensity}
func sync(beams: Array, golden: float, looks: Dictionary) -> void:
	if host == null or _mat == null:
		return

	var vp: Vector2 = host.view_size
	if vp.x < 1.0 or vp.y < 1.0:
		wipe()
		return
	size = vp
	position = Vector2.ZERO
	_mat.set_shader_parameter("view_size", vp)

	# 场地裁剪矩形 → UV
	var ar: Rect2 = host.ARENA
	var z: float = maxf(host.world_zoom, 0.0001)
	var s0: Vector2 = host.world_off + ar.position * z
	var s1: Vector2 = host.world_off + ar.end * z
	_mat.set_shader_parameter("arena_uv",
		Vector4(s0.x / vp.x, s0.y / vp.y, (s1.x - s0.x) / vp.x, (s1.y - s0.y) / vp.y))

	# 形状参数
	#   ⚠ thickness 传进来的是【世界像素】，要乘 zoom 换成屏幕像素 ——
	#     不乘的话场地缩放一变，光柱的视觉宽度就跟伤害判定宽度对不上了
	_mat.set_shader_parameter("thickness", float(looks.get("thickness", 7.0)) * z)
	_mat.set_shader_parameter("root_width", float(looks.get("root_width", 1.55)))
	_mat.set_shader_parameter("taper", float(looks.get("taper", 0.52)))
	_mat.set_shader_parameter("edge_soft", float(looks.get("edge_soft", 0.72)))
	_mat.set_shader_parameter("tip_fade", float(looks.get("tip_fade", 0.28)))
	_mat.set_shader_parameter("flow_freq", float(looks.get("flow_freq", 7.0)))
	_mat.set_shader_parameter("flow_speed", float(looks.get("flow_speed", 7.0)))
	_mat.set_shader_parameter("intensity", float(looks.get("intensity", 1.0)))
	_mat.set_shader_parameter("hue_turn", float(looks.get("hue_turn", 0.20)))
	_mat.set_shader_parameter("enraged_mix", clampf(golden, 0.0, 1.0))
	# 低血狂暴：彩/金全收掉，只剩太阳般的纯白光（太阳舞同款观感）
	_mat.set_shader_parameter("pure_mix", clampf(float(looks.get("pure_mix", 0.0)), 0.0, 1.0))

	var n: int = 0
	for grp in beams:
		if n >= MAX_LINE:
			break
		var tot: float = float(grp["t"])
		var wind: float = float(grp["wind"])
		var travel: float = float(grp["travel"])
		var life: float = float(grp["life"])

		# 起手淡入 → 传导中全亮 → 尾巴淡出（跟原来 canvas 版同一套公式）
		var fade: float = 1.0
		if tot < wind:
			fade = 0.55 + 0.45 * clampf(tot / maxf(wind, 0.001), 0.0, 1.0)
		elif tot > wind + travel + life:
			fade = clampf(1.0 - (tot - wind - travel - life) / TAIL, 0.0, 1.0)
		if fade <= 0.005:
			continue

		# 「点亮到哪儿了」：传导开始前，起点先自己亮一小截
		var lit: float = 0.0
		if tot > wind:
			lit = clampf((tot - wind) / maxf(travel, 0.001), 0.0, 1.0)
		else:
			lit = 0.07 * clampf(tot / maxf(wind, 0.001), 0.0, 1.0)

		for ln in grp["lines"]:
			if n >= MAX_LINE:
				break
			_la[n] = host.world_off + (ln["a"] as Vector2) * z
			_lb[n] = host.world_off + (ln["b"] as Vector2) * z
			_lit[n] = lit
			_kk[n] = fade
			n += 1

	if n == 0:
		wipe()
		return

	for i in range(n, MAX_LINE):
		_lit[i] = 0.0
		_kk[i] = 0.0
	_mat.set_shader_parameter("la", _la)
	_mat.set_shader_parameter("lb", _lb)
	_mat.set_shader_parameter("line_lit", _lit)
	_mat.set_shader_parameter("line_k", _kk)
	_mat.set_shader_parameter("line_n", n)
	visible = true


func is_drawing() -> bool:
	return visible
