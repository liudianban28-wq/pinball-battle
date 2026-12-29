extends "res://ball_base.gd"

const IMPACT_TEX := preload("res://特效/sheets/shadow/161_shadow-tendrils.png")
const IMPACT_INDEX := "res://特效/sheets/shadow/161_shadow-tendrils.json"
static var impact_frames: Array[Rect2] = []

var thread_interval := 4.0
var thread_speed := 740.0
var thread_range := 900.0
var thread_radius := 5.0
var thread_damage := 1.0
var silence_duration := 1.8
var impact_size := 240.0
var trail_length := 105.0
var trail_width := 15.0
var lead_factor := 0.76
var aim_spread := 12.0
var shock_scale := 1.45
var morph_interval := 9.0
var morph_windup := 0.65
var morph_duration := 8.0
var morph_left := 0.0
var morph_wind := 0.0
var _muzzle := 0.0
var _muzzle_dir := Vector2.RIGHT
var impact_duration := 0.55
var _cd := 0.0
var _threads: Array = []
var _impacts: Array = []


func _init() -> void:
	display_name = "魔术球"
	color = Color("#444052")
	radius = 43.0
	max_hp = 100.0
	hp = max_hp
	mass = 24.0
	travel_speed = 450.0
	contact_damage = 1.0


func param_defs() -> Array:
	var defs := super.param_defs()
	for v in [
		["thread_interval", "施放间隔（秒）", 0.1, 120.0, 0.1],
		["thread_speed", "飞行速度", 10.0, 5000.0, 10.0],
		["thread_range", "射程与索敌距离", 50.0, 4000.0, 10.0],
		["thread_radius", "命中半径", 0.0, 100.0, 0.5],
		["thread_damage", "命中伤害（0 = 只封技）", 0.0, 200.0, 0.1],
		["silence_duration", "封技时长（秒）", 0.0, 30.0, 0.1],
		["impact_size", "命中特效宽度", 0.0, 500.0, 5.0],
		["impact_duration", "命中特效时长（秒）", 0.0, 5.0, 0.05],
		["shock_scale", "电弧覆盖范围（目标半径倍数）", 0.2, 5.0, 0.05],
	]:
		defs.append({"key": v[0], "label": v[1], "group": "暗丝", "type": "num", "min": v[2], "max": v[3], "step": v[4]})
	for v in [["trail_length", "黑丝长度", 4.0, 400.0], ["trail_width", "黑气宽度", 1.0, 100.0], ["lead_factor", "预判力度（1 = 完整预判）", 0.0, 1.5], ["aim_spread", "瞄准偏差（度）", 0.0, 30.0]]:
		defs.append({"key":v[0], "label":v[1], "group":"暗丝", "type":"num", "min":v[2], "max":v[3], "step":0.01})
	for v in [["morph_interval", "变身间隔", 0.1, 120.0], ["morph_windup", "旋风蓄势时长", 0.0, 5.0], ["morph_duration", "模仿持续时间", 0.1, 120.0]]:
		defs.append({"key":v[0], "label":v[1], "group":"模仿", "type":"num", "min":v[2], "max":v[3], "step":0.1})
	return defs


func on_spawn() -> void:
	on_battle_reset()
	if impact_frames.is_empty():
		var data = JSON.parse_string(FileAccess.get_file_as_string(IMPACT_INDEX))
		if data is Dictionary:
			for entry in data.get("frames", []):
				var f: Dictionary = entry["frame"]
				impact_frames.append(Rect2(f["x"], f["y"], f["w"], f["h"]))


func on_battle_reset() -> void:
	_cd = thread_interval
	morph_left = morph_interval
	morph_wind = 0.0
	_muzzle = 0.0
	_threads.clear()
	_impacts.clear()


func interrupt_skill() -> void:
	# ⚠ 被沉默时【不重置冷却】（用户 2026-12-03 立规）：
	#   封技只是「这一发不能放、计时原地冻住」，解封后接着原来的进度读。
	#   以前这里把 _cd / morph_left 直接写回满值，等于沉默一次多罚一整个 cd。
	morph_wind = 0.0
	_muzzle = 0.0
	_threads.clear()


func _target(source):
	var best = null
	var distance := thread_range * thread_range
	for b in source.foe_pool():
		if b == source or b.is_gone() or source.is_friendly(b) or b.get("is_pin_proxy") == true:
			continue
		var d: float = source.pos.distance_squared_to(b.pos)
		if d < distance:
			distance = d
			best = b
	return best


func update(dt: float) -> void:
	super.update(dt)
	if world == null or not alive:
		return
	tick_needles(self, dt)
	if skill_blocked():
		return
	if captured_by != null:
		return   # 被卷：暗丝已在 tick_needles 里续飞；不化形、不吐新暗丝
	if world.state == "battle":
		morph_left -= dt * rate_mult()
		if morph_left <= 0.0:
			morph_wind += dt * rate_mult()
			if morph_wind >= morph_windup:
				world.request_mimic(self)
				morph_left = morph_interval
				morph_wind = 0.0
			return


func tick_needles(source, dt: float) -> void:
	for i in range(_impacts.size() - 1, -1, -1):
		_impacts[i].age += dt
		if _impacts[i].age >= maxf(impact_duration, silence_duration):
			_impacts.remove_at(i)
	_muzzle = maxf(_muzzle - dt, 0.0)
	if source.skill_blocked():
		_threads.clear()
		_muzzle = 0.0
		# ⚠ 冷却不归零、也不写回满值 —— 冻结在原地（用户 2026-12-03）
		return
	if source.captured_by != null:
		# 被卷：已经吐出去的暗丝照常飞完；不再吐新的（冷却冻结）
		_tick_threads(dt, source)
		return
	_tick_threads(dt, source)
	_cd = maxf(_cd - dt * source.rate_mult(), 0.0)
	if _cd > 0.0:
		return
	var target = _target(source)
	if target == null:
		return
	var dir := aim_thread(target, world.rng.randf_range(-aim_spread, aim_spread), source)
	_muzzle = 0.22
	_muzzle_dir = dir
	_threads.append({"pos": source.pos + dir * source.radius * 0.9, "dir": dir, "left": thread_range})
	_cd = maxf(thread_interval, 0.1)
	source.note_skill_cast()
	source.log_skill_dir(dir.angle(), "暗丝")


# 预测反弹场地内的落点，限制提前量并留少量偏差，不做锁头。
func aim_thread(target, degrees: float, source = null) -> Vector2:
	if source == null:
		source = self
	var origin: Vector2 = source.pos
	var predicted: Vector2 = target.pos
	var velocity: Vector2 = target.vel
	var bounds: Rect2 = world._body_bounds(target)
	for _i in range(3):
		var t := clampf((origin.distance_to(predicted) - float(source.radius) * 0.9) / maxf(thread_speed, 1.0), 0.0, 1.2)
		var p: Vector2 = target.pos + velocity * t * lead_factor
		for axis in range(2):
			var width: float = bounds.size[axis]
			p[axis] = bounds.position[axis] + (width - absf(fposmod(p[axis] - bounds.position[axis], 2.0 * width) - width) if width > 0.0 else 0.0)
		predicted = p
	var dir := origin.direction_to(predicted)
	return (Vector2.RIGHT if dir.is_zero_approx() else dir).rotated(deg_to_rad(degrees))


func _tick_threads(dt: float, source = null) -> void:
	if source == null:
		source = self
	for i in range(_threads.size() - 1, -1, -1):
		var shot: Dictionary = _threads[i]
		var a: Vector2 = shot.pos
		var dir: Vector2 = shot.dir
		var reach := minf(maxf(thread_speed, 0.0) * dt, shot.left)
		var z := a + dir * reach
		var hit = null
		var best := INF
		for b in source.foe_pool():
			if b == source or b.is_gone() or source.is_friendly(b) or b.get("is_pin_proxy") == true:
				continue
			var rel: Vector2 = b.pos - a
			var along := rel.dot(dir)
			var rr: float = b.hit_radius() + thread_radius
			var disc := rr * rr - (rel.length_squared() - along * along)
			if disc < 0.0:
				continue
			var enter := maxf(along - sqrt(disc), 0.0)
			if along + sqrt(disc) < 0.0 or enter > reach or enter >= best:
				continue
			best = enter
			hit = b
		if hit != null:
			if thread_damage > 0.0:
				world.damage(hit, thread_damage, source)
			if not hit.is_gone():
				hit.silence(silence_duration)
			source.note_skill_hit()
			_impacts.append({"pos": a + dir * best, "age": 0.0, "target": weakref(hit), "phase": float(i) * 2.1})
			_threads.remove_at(i)
		else:
			# 囚笼壁也是墙（2026-12-12）：线撞上去就断，别穿过去
			#   ⚠ 只问 contact_props，不碰法战屏障的名单（那是 barrier_block 的活）
			if source.blocked_by_props(a, z):
				_threads.remove_at(i)
				continue
			shot.pos = z
			shot.left -= reach
			var arena: Rect2 = world.ARENA
			if shot.left <= 0.0 or not arena.grow(thread_radius).has_point(z):
				_threads.remove_at(i)


func draw_under(ci, _font) -> void:
	draw_needles(ci, self)


func draw_needles(ci, source) -> void:
	if _muzzle > 0.0:
		var alpha := _muzzle / 0.22
		var center: Vector2 = source.pos + _muzzle_dir * source.radius
		for j in range(3):
			var r := (float(j) * 0.25 + 0.5 + 1.0 - alpha) * trail_width * 2.5
			ci.draw_arc(center, r, _muzzle_dir.angle() - 1.1, _muzzle_dir.angle() + 1.1, 22, Color(0.055, 0.036, 0.08, alpha * 0.75), 4.0, true)
	if source == self and morph_wind > 0.0:
		for j in range(5):
			var angle := morph_wind * 29.0 + float(j) * TAU / 5.0
			ci.draw_arc(pos, radius * (1.25 + j * 0.17), angle, angle + 2.35, 28, Color(0.73, 0.74, 0.83, 0.68 - j * 0.09), 9.0 - j, true)
	for shot in _threads:
		var p: Vector2 = shot.pos
		var dir: Vector2 = shot.dir
		var tail := PackedVector2Array()
		for j in range(12):
			var t := float(j) / 11.0
			tail.append(p - dir * (t * trail_length) + dir.orthogonal() * sin(t * 11.0 + p.dot(dir) * 0.07) * t * 5.0)
		ci.draw_polyline(tail, Color(0.02, 0.013, 0.03, 0.9), trail_width, true)
		ci.draw_line(p - dir * 26.0, p, Color("#b9aacb"), 1.6, true)


func draw_overlay(ci, _font) -> void:
	draw_needle_impacts(ci)


func draw_needle_impacts(ci) -> void:
	for hit in _impacts:
		var age: float = hit.age
		if not impact_frames.is_empty() and age < impact_duration:
			var idx := mini(int(age / impact_duration * impact_frames.size()), impact_frames.size() - 1)
			var frame := impact_frames[idx]
			var size := Vector2(impact_size, impact_size * frame.size.y / frame.size.x)
			ci.draw_texture_rect_region(IMPACT_TEX, Rect2(hit.pos - size * 0.5, size), frame)
		var target = hit.target.get_ref()
		# ⚠ 电弧持续时间 = 封技时长（用户 2026-12-03：「闪电特效持续时间改为与
		#   沉默时间一致」）。以前是独立的 shock_duration 参数，参数页已经删掉，
		#   直接读 silence_duration，不再有第二个数可以调歪。
		var shock_duration: float = maxf(silence_duration, 0.0)
		if target == null or target.is_gone() or age >= shock_duration:
			continue
		var center: Vector2 = target.pos
		var r: float = target.radius * shock_scale
		var alpha := 1.0 - age / maxf(shock_duration, 0.0001)
		var flicker := floorf(age * 28.0)
		for k in range(4):
			var phase: float = hit.phase + float(k) * TAU / 4.0 + flicker * 0.19
			var bolt := PackedVector2Array()
			for j in range(8):
				var t := float(j) / 7.0
				var angle := phase + (t - 0.5) * 1.5 + (sin(j * 9.7 + flicker * 6.1 + k) * 0.23 if j > 0 and j < 7 else 0.0)
				var reach := r * (0.79 + sin(j * 7.1 + flicker * 3.4) * 0.24)
				bolt.append(center + Vector2.from_angle(angle) * reach)
			ci.draw_polyline(bolt, Color(0.43, 0.23, 1.0, alpha * 0.42), 9.0, true)
			ci.draw_polyline(bolt, Color(0.84, 0.88, 1.0, alpha), 3.0, true)
		ci.draw_circle(center, r * 0.67, Color(0.73, 0.71, 1.0, alpha * 0.11 * (0.4 + 0.6 * sin(age * 85.0) ** 2)), true, -1.0, true)


func hud_skills() -> Array:
	return [{"name": "暗丝", "left": _cd, "total": thread_interval}]


# ═══════════════════════════════════════════════════════════════
#  外观：深紫球 + 一顶高筒礼帽（2026-12-04 用户点单：「要一个标志性的魔术帽子」）
#
#  ⚠ 走 has_custom_body / draw_extra —— 战场、球库图标、图鉴大图共用这一个函数，
#    所以【不许依赖 world】，也不许调 draw_set_transform（会把外层的图标缩放掀掉）
#  ⚠ 变身后的灰白化不在这里：那是 entities/mimic.gd 的屏幕取样着色器，一个字节没动
#  ⚠ 帽筒/帽檐从 `color` 派生明暗，参数页改球色时整体跟着变；
#    帽带固定魔术紫，那是「一眼认出这是魔术师」的记忆点，不跟球色走
# ═══════════════════════════════════════════════════════════════

func has_custom_body() -> bool:
	return true


# 帽子整个跨到球顶上方（帽筒顶 = 1.54r），球库/图鉴格子按 radius 贴边会把它裁掉
func icon_margin() -> float:
	return 1.60


func draw_extra(ci: CanvasItem, _font: Font) -> void:
	if radius <= 1.0:
		return
	_draw_body(ci)


# 椭圆点集：Godot 只有 draw_circle，压扁的圆得自己攒点
func _ellipse_pts(c: Vector2, rx: float, ry: float, n: int = 26) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a: float = TAU * float(i) / float(n)
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts


# 帽筒在某一段高度上的半宽：
#   基础是「筒底→筒顶」的线性收口，但**不能窄于球在该高度的轮廓** ——
#   窄了球顶就从筒子两侧鼓出来，看着就是帽子插在球顶上，不是戴着。
#   t = 0 在筒底（帽檐那一层），t = 1 在筒顶。
func _crown_w(t: float, w_bot: float, w_top: float, y_bot: float, y_top: float, r: float) -> float:
	var y: float = y_bot + (y_top - y_bot) * t
	var w: float = lerpf(w_bot, w_top, t)
	var ny: float = y / r
	if absf(ny) < 1.0:
		w = maxf(w, r * sqrt(1.0 - ny * ny))
	return w


# 球面花纹：0 = 暗金菱格，1 = 四花色，2 = 星月
#   2026-12-04 用户：「好看一点，有个性一点，不要太素和不显眼」
#   → 不再走低对比质感，改用暗金 + 扑克花色；球心被血量数字占着，
#     所以元素全部往四个角排，字压上去也不影响辨认
var pattern_kind := 0

const GOLD := Color("#c9a24e")
const CARD_RED := Color("#c8515c")

const DUST := [
	Vector2(-0.52, -0.30), Vector2(0.44, -0.48), Vector2(0.16, 0.10),
	Vector2(-0.30, 0.46), Vector2(0.62, 0.22), Vector2(-0.12, -0.62),
	Vector2(0.30, 0.54), Vector2(-0.60, 0.06), Vector2(0.68, -0.14),
	Vector2(-0.20, 0.24), Vector2(0.06, 0.62), Vector2(-0.44, -0.06),
]


func _draw_pattern(ci: CanvasItem, c: Vector2, r: float) -> void:
	match pattern_kind:
		0:
			_pat_flow(ci, c, r)
		1:
			_pat_runes(ci, c, r)
		2:
			_pat_threads(ci, c, r)


# 动画时间：球库/图鉴里 world 还没注入 → 退回 0，图标就是静止的一帧
func _anim_time() -> float:
	if world != null:
		var gt = world.get("game_time")
		if gt != null:
			return float(gt)
	return 0.0


# 奥术环流：三条椭圆光轨道，倾角随时间摆动，各有一颗粒流光沿轨道跑
#   发光靠「三层同色不同宽」叠出来：宽 7.5 / 3.2 / 1.3，alpha 逐层升高
func _pat_flow(ci: CanvasItem, c: Vector2, r: float) -> void:
	var t := _anim_time()
	var warm := GOLD.lerp(Color(1.0, 0.94, 0.72), 0.45)
	for k in 3:
		var base_ang: float = t * 0.50 + TAU * float(k) / 3.0
		var squash: float = 0.20 + 0.12 * sin(t * 0.9 + float(k) * 2.1)
		var n := 48
		var pts := PackedVector2Array()
		for i in n + 1:
			var a: float = TAU * float(i) / float(n)
			pts.append(c + Vector2(cos(a) * r * 0.86, sin(a) * r * squash).rotated(base_ang))
		ci.draw_polyline(pts, Color(warm.r, warm.g, warm.b, 0.045), 7.5, true)
		ci.draw_polyline(pts, Color(warm.r, warm.g, warm.b, 0.13), 3.2, true)
		ci.draw_polyline(pts, Color(1.0, 0.96, 0.80, 0.40 + 0.16 * sin(t * 2.2 + float(k))), 1.3, true)
		# 流光点：沿轨道跑，跑到头从另一点接上
		var head: float = fposmod(t * 0.55 + float(k) * 0.37, 1.0) * float(n)
		var hi: int = int(head)
		var hp: Vector2 = pts[hi].lerp(pts[(hi + 1) % n], head - float(hi))
		ci.draw_circle(hp, r * 0.085, Color(warm.r, warm.g, warm.b, 0.10))
		ci.draw_circle(hp, r * 0.032, Color(1.0, 0.97, 0.85, 0.88))


# 符文环：12 个发光菱形等距自转 + 内圈 8 段短弧反向转 + 中心光核呼吸
func _pat_runes(ci: CanvasItem, c: Vector2, r: float) -> void:
	var t := _anim_time()
	var spin: float = t * 0.42
	ci.draw_arc(c, r * 0.92, 0.0, TAU, 72, Color(GOLD.r, GOLD.g, GOLD.b, 0.16), 1.2, true)
	var n := 12
	for i in n:
		var a: float = spin + TAU * float(i) / float(n)
		var p: Vector2 = c + Vector2.from_angle(a) * r * 0.74
		var s: float = r * 0.075 * (1.0 + 0.14 * sin(t * 2.0 + float(i) * 0.7))
		ci.draw_circle(p, s * 2.7, Color(GOLD.r, GOLD.g, GOLD.b, 0.055))
		ci.draw_circle(p, s * 1.5, Color(GOLD.r, GOLD.g, GOLD.b, 0.12))
		ci.draw_colored_polygon(PackedVector2Array([
			p + Vector2(0, -s), p + Vector2(s * 0.62, 0),
			p + Vector2(0, s), p + Vector2(-s * 0.62, 0),
		]), Color(1.0, 0.95, 0.78, 0.82))
	var n2 := 8
	for i in n2:
		var a: float = -spin * 0.7 + TAU * float(i) / float(n2)
		ci.draw_arc(c, r * 0.46, a, a + 0.30, 8, Color(GOLD.r, GOLD.g, GOLD.b, 0.30), 1.6, true)
	var pr: float = 0.5 + 0.5 * sin(t * 3.1)
	ci.draw_circle(c, r * (0.17 + 0.03 * pr), Color(GOLD.r, GOLD.g, GOLD.b, 0.09 + 0.07 * pr))
	ci.draw_circle(c, r * 0.07, Color(1.0, 0.96, 0.84, 0.50 + 0.30 * pr))


# 花色统一用「两个圆 + 一个三角」拼：心形参数方程在尖点处会自交，
#   draw_colored_polygon 直接报 triangulation failed，别踩这个坑
func _spade_icon(ci: CanvasItem, c: Vector2, s: float, col: Color) -> void:
	var rr: float = s * 0.30
	ci.draw_circle(c + Vector2(-0.24, 0.14) * s, rr, col)
	ci.draw_circle(c + Vector2(0.24, 0.14) * s, rr, col)
	ci.draw_colored_polygon(PackedVector2Array([
		c + Vector2(-0.50, 0.02) * s,
		c + Vector2(0.50, 0.02) * s,
		c + Vector2(0, -0.66) * s,
	]), col)
	ci.draw_line(c + Vector2(0, 0.30 * s), c + Vector2(0, 0.62 * s), col, s * 0.15, true)


func _heart_icon(ci: CanvasItem, c: Vector2, s: float, col: Color) -> void:
	var rr: float = s * 0.30
	ci.draw_circle(c + Vector2(-0.26, -0.20) * s, rr, col)
	ci.draw_circle(c + Vector2(0.26, -0.20) * s, rr, col)
	ci.draw_colored_polygon(PackedVector2Array([
		c + Vector2(-0.52, -0.06) * s,
		c + Vector2(0.52, -0.06) * s,
		c + Vector2(0, 0.62) * s,
	]), col)


func _club_icon(ci: CanvasItem, c: Vector2, s: float, col: Color) -> void:
	var rr: float = s * 0.25
	ci.draw_line(c + Vector2(0, 0.18 * s), c + Vector2(0, 0.62 * s), col, s * 0.15, true)
	ci.draw_circle(c + Vector2(0, -0.40 * s), rr, col)
	ci.draw_circle(c + Vector2(-0.36 * s, 0.08 * s), rr, col)
	ci.draw_circle(c + Vector2(0.36 * s, 0.08 * s), rr, col)


func _diamond_icon(ci: CanvasItem, c: Vector2, s: float, col: Color) -> void:
	ci.draw_colored_polygon(PackedVector2Array([
		c + Vector2(0, -0.62 * s), c + Vector2(0.40 * s, 0.0),
		c + Vector2(0, 0.62 * s), c + Vector2(-0.40 * s, 0.0),
	]), col)


# 暗丝流：三条发光丝在球面上游动，相位随时间流动 —— 呼应「暗丝」这个本事
#   丝线只在球内走：横向 ±0.84r，纵向摆幅 0.20r，整体倾斜不超过 0.55 rad
func _pat_threads(ci: CanvasItem, c: Vector2, r: float) -> void:
	var t := _anim_time()
	var cool := Color("#b9aacb").lerp(Color(1.0, 0.92, 0.78), 0.35)
	for k in 3:
		var phase: float = t * 1.05 + float(k) * 2.4
		var tilt: float = 0.55 * sin(t * 0.55 + float(k) * 1.7)
		var n := 44
		var pts := PackedVector2Array()
		for i in n + 1:
			var u: float = float(i) / float(n)
			var x: float = lerpf(-0.84, 0.84, u) * r
			var y: float = sin(u * TAU * 1.25 + phase) * r * 0.20
			pts.append(c + Vector2(x, y).rotated(tilt))
		ci.draw_polyline(pts, Color(cool.r, cool.g, cool.b, 0.05), 6.5, true)
		ci.draw_polyline(pts, Color(cool.r, cool.g, cool.b, 0.15), 2.8, true)
		ci.draw_polyline(pts, Color(1.0, 0.97, 0.90, 0.34 + 0.22 * sin(t * 2.4 + float(k) * 1.3)), 1.2, true)
		var head: float = fposmod(t * 0.8 + float(k) * 0.29, 1.0) * float(n)
		var hi: int = int(head)
		var hp: Vector2 = pts[hi].lerp(pts[(hi + 1) % n], head - float(hi))
		ci.draw_circle(hp, r * 0.07, Color(cool.r, cool.g, cool.b, 0.12))
		ci.draw_circle(hp, r * 0.028, Color(1.0, 0.98, 0.92, 0.90))
	var pr: float = 0.5 + 0.5 * sin(t * 2.7)
	ci.draw_arc(c, r * 0.93, 0.0, TAU, 72,
		Color(GOLD.r, GOLD.g, GOLD.b, 0.10 + 0.08 * pr), 1.2, true)


func _draw_body(ci: CanvasItem) -> void:
	var r: float = radius
	var c: Vector2 = pos

	# ① 球身：10 层同心圆往左上渐亮，丝绒感
	#    ⚠ 别用纯色填充 —— 这个尺寸下单色像一张贴纸，分层才有体积
	var bands := 10
	for i in bands:
		var k: float = float(i) / float(bands - 1)
		ci.draw_circle(c + Vector2(-0.22, -0.26) * r * k, r * lerpf(1.0, 0.12, k),
			color.darkened(0.44).lerp(color.lightened(0.22), pow(k, 0.85)))

	# ①.2 球面花纹：画在球身上、帽子投影之前 —— 投影要能压暗帽子底下的花纹
	_draw_pattern(ci, c, r)

	# ①.5 帽子扣在球顶，往球身上压一片影 ——「戴上去」这件事全靠这一笔。
	#     三层由大到小叠出来，别用单层，单层会露出一个硬椭圆边
	ci.draw_colored_polygon(_ellipse_pts(c + Vector2(0, -0.40 * r), 0.82 * r, 0.30 * r), Color(0, 0, 0, 0.09))
	ci.draw_colored_polygon(_ellipse_pts(c + Vector2(0, -0.40 * r), 0.64 * r, 0.22 * r), Color(0, 0, 0, 0.11))
	ci.draw_colored_polygon(_ellipse_pts(c + Vector2(0, -0.40 * r), 0.44 * r, 0.15 * r), Color(0, 0, 0, 0.13))

	# ② 帽筒：上宽下窄的梯形，左侧一道受光面
	#    ⚠ 筒底伸到球心上方 0.58r、筒顶到 1.45r —— 帽子要【跨过球顶】才是戴着，
	#      贴着球面上画永远像一张贴纸
	var y_bot: float = -0.72 * r
	var y_top: float = -1.45 * r
	var w_bot: float = 0.36 * r
	var w_top: float = 0.42 * r
	var hat_dark: Color = color.darkened(0.72)
	var hat_lit: Color = color.darkened(0.44)
	# ②.5 帽筒：底→顶采样，半宽取 max(线性收口, 球轮廓)
	#    ⚠ 筒底必须张到贴住球 —— 固定宽度的梯形永远会漏出球顶两侧
	var seg := 20
	var ys := PackedFloat32Array()
	var ws := PackedFloat32Array()
	for i in seg + 1:
		var t: float = float(i) / float(seg)
		ys.append(y_bot + (y_top - y_bot) * t)
		ws.append(_crown_w(t, w_bot, w_top, y_bot, y_top, r))
	var face := PackedVector2Array()
	for i in seg + 1:
		face.append(c + Vector2(-ws[i], ys[i]))
	for i in range(seg, -1, -1):
		face.append(c + Vector2(ws[i], ys[i]))
	ci.draw_colored_polygon(face, hat_dark)
	var lit := PackedVector2Array()
	for i in seg + 1:
		lit.append(c + Vector2(-ws[i], ys[i]))
	for i in range(seg, -1, -1):
		lit.append(c + Vector2(-ws[i] * 0.12, ys[i]))
	ci.draw_colored_polygon(lit, hat_lit)

	# ③ 帽带：魔术紫 + 一条亮边
	var band_bot: float = -0.82 * r
	var band_top: float = -0.96 * r
	var t0: float = (band_bot - y_bot) / (y_top - y_bot)
	var t1: float = (band_top - y_bot) / (y_top - y_bot)
	var b0: float = _crown_w(t0, w_bot, w_top, y_bot, y_top, r)
	var b1: float = _crown_w(t1, w_bot, w_top, y_bot, y_top, r)
	ci.draw_colored_polygon(PackedVector2Array([
		c + Vector2(-b0, band_bot), c + Vector2(b0, band_bot),
		c + Vector2(b1, band_top), c + Vector2(-b1, band_top),
	]), Color("#4b3f96"))
	ci.draw_line(c + Vector2(-b1, band_top), c + Vector2(b1, band_top),
		Color(0.74, 0.68, 0.88, 0.70), 1.2, true)

	# ④ 帽檐：压扁椭圆，下沿垫一层更深的当厚度
	#    ⚠ 檐要【超出球轮廓】（1.9r 宽 vs 球 2r，但檐本身坐在 y=-0.64r 那一层，
	#      那里球的截面只有 1.53r 宽）—— 两侧各探出球外一截，才是「帽子扣在头上」。
	#      早先版本把檐压在球心附近、跟球等宽，看着就是一张贴在球面的图
	var brim_c: Vector2 = c + Vector2(0, -0.74 * r)
	var brim_rx: float = 0.98 * r
	var brim_ry: float = 0.17 * r
	# 厚度：同尺寸往下错开一点点，边缘露出一条深色就是「檐有厚度」，别做第二圈碟子
	ci.draw_colored_polygon(_ellipse_pts(brim_c + Vector2(0, 0.050 * r), brim_rx, brim_ry * 1.06),
		hat_dark.darkened(0.35))
	ci.draw_colored_polygon(_ellipse_pts(brim_c, brim_rx, brim_ry), hat_dark)
	var shine := _ellipse_pts(brim_c, brim_rx * 0.78, brim_ry * 0.62, 26)
	var shine_open := PackedVector2Array()
	for i in range(13, 20):
		shine_open.append(shine[i])
	ci.draw_polyline(shine_open, Color(1, 1, 1, 0.09), 1.6, true)

	# ⑤ 帽顶：露出一点顶面，帽子才有厚度
	var top_pts := _ellipse_pts(c + Vector2(0, y_top), w_top, 0.090 * r, 26)
	# ⚠ 顶面别比筒身亮太多 —— 亮一档是「受光」，亮三档看着就是一块金属盖
	ci.draw_colored_polygon(top_pts, hat_lit.darkened(0.30))
	var top_edge := PackedVector2Array()
	for i in range(13, 26):
		top_edge.append(top_pts[i])
	ci.draw_polyline(top_edge, Color(1, 1, 1, 0.10), 1.0, true)

	# ⑥ 轮廓：球体一圈极细亮边，把它从暗背景里切出来
	ci.draw_arc(c, r, 0.0, TAU, 56, Color(0.62, 0.56, 0.78, 0.30), 1.6)


func codex_intro() -> String:
	return "卷起旋风后随机模仿一名友方或敌方，保留自己的血量和队伍。未变身时发射带预判的黑色细丝，命中封技，不定身。"
