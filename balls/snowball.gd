extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  雪球（2026-12-17）
#  · 初始体积很小，向前滚动，顺着滚动路径越滚越大
#    （按【真实走过的路程】算，被冻住/被墙挡住没挪窝就不会长）
#  · ⚠ 2026-12-17 用户调整：没碰到敌人就【一直变大、无上限】
#    （滚得越远半径越大，不会自己缩回去）
#  · 碰到半径比自己小的球：直接卷进自己体内，跟自己一起朝滚动方向走，
#    每过一段时扣它一点血；被卷住期间它不可攻击、也没有碰撞伤害
#  · 卷住的人掉血按体积放大：每跳 = swallow_damage × (当前半径 / 初始半径)（初始体积时就是基础值）
#  · 滚动感（⚠ 用户 2026-12-17/20 两次明确：向前滚动，【不是顺时针也不是逆时针】）：
#    表面雪纹【沿行进方向平移】，位移量 = 球实际挪过的位移（速率与速度一致），绝不绕圆心转任何角度
#  · 卷着敌人时再滚满 roll_dist 的路程：放开体内所有敌人，
#    自身缩回初始体积重新滚大（没卷人时不触发、继续无限长大）
#  · 碰到半径不小于自己的球：什么都不发生，照常相撞
#  · 半径成长是老套路：base_r 是参数页/存档里的那个值，radius 运行时才变，
#    存盘走 radius_for_save()，打完回名单自动收回初始值
#  · 外观走【现成开源素材】（用户 2026-12-20 铁律：不许再手画特效/外观）：
#    球体 = pixel_snowball.png（OpenGameArt「snowball-pixel-art」by alf0186，CC0）
#    雪尘/雪雾 = Kenney Particle Pack circle_05.png（CC0，见 特效/kenney_particle/README.md）
#    表面流动纹 = Poly Haven「Snow 02」diffuse（CC0，https://polyhaven.com/a/snow_02）
#    滚动方向感靠【雪纹顺行进方向前流 + 雪尘往后甩】，没有任何手画的弧线/渐变球/绕圈转
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

const TEX_BODY := preload("res://textures/snowball_body.png")
const TEX_PUFF := preload("res://textures/snow_puff.png")
const TEX_SNOW := preload("res://textures/snow_surface.jpg")   # Poly Haven snow_02 漫反射（可平铺）
const PUFF_MAX := 30
const SNOW_TILE := 360.0     # 雪纹平铺一次占多少世界像素（固定；大球铺 1~2 次不显重复，小球只取一小块仍有流动）

# ── 可调参数
var radius_gain := 2.0       # 每滚过 roll_dist 路程长这么多倍初始半径（2 = 半径增 2 倍）
var roll_dist := 1200.0      # 卷住敌人后滚多远放开并缩回（px）；没卷人时一直滚大无上限
var swallow_damage := 1.0    # 卷住敌人后每跳扣多少血
var swallow_interval := 0.5  # 每跳间隔（秒）

# ── 运行时状态
var base_r := 30.0           # 玩家设定的初始半径（成长只在这个数上乘倍数）
var rolled := 0.0            # 自上次缩回以来累计滚过的路程（没卷人时一直累加，无上限）
var hold_rolled := 0.0       # 这一趟「卷着人」滚过的路程；到 roll_dist 就放开并缩回
var _last_dir := Vector2.RIGHT   # 纯视觉：最近一次的行进方向（冻结时保持原方向）
var _flow := Vector2.ZERO       # 纯视觉：表面雪纹累计位移（= 球实际挪过的净位移，方向自然跟着走，无旋转角）
var held: Array = []         # 被卷在体内的敌人：[{v, t, ang, spin, dir, sil, hit}]
var _immune: Dictionary = {} # 刚放开的敌人 → 还剩多久才允许再卷（防原地秒吞）
var _puffs: Array = []       # 纯视觉雪尘：[{p, v, r0, r1, age, life, a}]（贴图 circle_05）
var _puff_acc := 0.0         # 攒够一个间距就甩出一团雪尘
var _vfx_rng := RandomNumberGenerator.new()   # ⚠ 独立随机源，不许动全局随机（回放/做局搜索要确定性）


func _init() -> void:
	display_name = "雪球"
	color = Color("#eaf4ff")
	radius = 30.0
	base_r = 30.0
	hp = 100.0
	max_hp = 100.0
	mass = 30.0
	travel_speed = 250.0
	contact_damage = 1.5
	_vfx_rng.seed = 20261220


func has_custom_body() -> bool:
	return true


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "radius_gain", "label": "雪球 · 每滚过 roll_dist 涨几倍初始半径（2=+200%）", "type": "num", "min": 0.0, "max": 12.0, "step": 0.1},
		{"key": "roll_dist", "label": "雪球 · 卷住后滚多远放开（px；没卷人时无限长大）", "type": "num", "min": 100.0, "max": 6000.0, "step": 10.0},
		{"key": "swallow_damage", "label": "雪球 · 卷住每跳掉血（初始体积；体积越大按半径倍率增伤）", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1},
		{"key": "swallow_interval", "label": "雪球 · 每跳间隔（秒）", "type": "num", "min": 0.1, "max": 10.0, "step": 0.1},
	])
	return d


# 参数页 / 存档改半径：基准半径跟着走，滚过的进度归零
func on_param_changed(key: String, v) -> void:
	if key == "radius":
		base_r = float(v)
		rolled = 0.0
		hold_rolled = 0.0
		radius = base_r


# 存盘记初始半径，别把滚大之后的尺寸写进存档
func radius_for_save() -> float:
	return base_r


func on_spawn() -> void:
	_reset_state()


func on_battle_reset() -> void:
	_reset_state()


func _reset_state() -> void:
	for hd in held:
		var v = hd.get("v")
		if v != null and is_instance_valid(v):
			v.captured_by = null
			v.capture_off = Vector2.ZERO
	held.clear()
	_immune.clear()
	rolled = 0.0
	hold_rolled = 0.0
	_last_dir = Vector2.RIGHT
	radius = base_r
	_puffs.clear()
	_puff_acc = 0.0
	_flow = Vector2.ZERO
	# ⚠ 2026-12-21：这个随机源同时决定「卷进来的敌人初始角度/自转速度」（影响被卷球的位置 →
	#   影响战局），必须每局钉回同一个种子。不重置的话它跟着球实例跨局累加 ——
	#   做局搜索反复 start_battle 复用同一批实例，第 N 次尝试拿到的序列跟实战/回放完全不同
	_vfx_rng.seed = 20261220


# 被别的球封技：不收正在卷的人，只是不再吞新的；解封后照旧
func interrupt_skill() -> void:
	pass


func update(dt: float) -> void:
	var p0: Vector2 = pos
	super.update(dt)
	if not alive:
		_release_all(false)
		return
	if world == null:
		return

	# 自己被更大的雪球卷住了：放掉自己体内的，老老实实跟着走
	if captured_by != null:
		if not held.is_empty():
			_release_all(true)
		_puffs.clear()
		return

	_tick_held(dt)
	_tick_puffs(dt)

	# 滚过的路程（纯视觉的向前流动也用 rolled 当相位）
	var moved: float = pos.distance_to(p0)
	if vel.length_squared() > 0.01:
		_last_dir = vel.normalized()
	if moved > 0.0:
		rolled += moved
		if not held.is_empty():
			hold_rolled += moved
		# 向前滚 = 表面雪纹顺行进方向平移：位移量就是这一帧球挪过的位移（多快滚多快走）；
		# ⚠ 不是绕圆心转（用户 2026-12-17/20 两次明确否定顺/逆时针）
		_flow += pos - p0
		# 甩雪尘：每滚过一小段就在身后丢一团（纯贴图，方向 = 行进方向的反向）
		_puff_acc += moved
		var pstep: float = maxf(radius * 0.22, 8.0)
		while _puff_acc >= pstep:
			_puff_acc -= pstep
			_spawn_trail_puff()

	# ⚠ 只有【卷着敌人】滚满 roll_dist 才放开并缩回初始体积；
	#   一个敌人都没碰到时一直累加路程、一直变大，没有上限（用户 2026-12-17 明确要求）
	var span: float = maxf(roll_dist, 1.0)
	if not held.is_empty() and hold_rolled >= span:
		_release_all(true)
		rolled = 0.0
		hold_rolled = 0.0
		radius = base_r

	# 无上限成长：滚得越远越大
	radius = base_r * (1.0 + maxf(radius_gain, 0.0) * rolled / span)

	# 碰到比自己小的敌人就卷进来（被自己封技时不吞新的）
	if not skill_blocked():
		_scan_swallow()


# ── 吞 / 放 ───────────────────────────────────────────────────

func _scan_swallow() -> void:
	for o in world.balls:
		if o == self or o == null or not is_instance_valid(o):
			continue
		if o.is_gone() or o.captured_by != null:
			continue
		if o.get("is_pin_proxy") == true:
			continue
		if is_ally(o) or o.is_friendly(self):
			continue
		if _immune.has(o.get_instance_id()):
			continue
		# 只吞严格比自己小的；一样大或更大只正常相撞
		if float(o.radius) >= radius:
			continue
		if pos.distance_to(o.pos) <= radius + float(o.radius):
			_swallow(o)


# 正常碰上的那一刻（main 的碰撞回调）：先按正常碰撞打一下，再轮到吞
func on_contact(other) -> void:
	if other == null or other == self or captured_by != null:
		return
	if other.get("is_pin_proxy") == true:
		return
	super.on_contact(other)
	if world == null or skill_blocked():
		return
	if other.is_gone() or other.captured_by != null:
		return
	if is_ally(other) or other.is_friendly(self):
		return
	if _immune.has(other.get_instance_id()):
		return
	if float(other.radius) < radius:
		_swallow(other)


func _swallow(o) -> void:
	var dp: Vector2 = o.pos - pos
	# ⚠ 随机走 _vfx_rng（每局在 _reset_state 里重置种子），绝不用基类的 fx_randf ——
	#   那是给绘制抖动用、跨局不重置的共享视觉随机源，拿它定被卷球的位置 =
	#   同一种子换个球的 RNG 状态就打出不同结果（2026-12-21 用户报「种子确定性对雪球没用」）
	var ang0: float = dp.angle() if dp.length() > 0.01 else _vfx_rng.randf() * TAU
	var aim: Vector2 = o.vel
	if aim.length_squared() <= 0.0001:
		aim = dp
	if aim.length_squared() <= 0.0001:
		aim = Vector2.RIGHT

	var room: float = maxf(radius - float(o.radius) - 4.0, 0.0)
	var off: Vector2 = Vector2(cos(ang0), sin(ang0)) * minf(dp.length(), room * 0.42)

	var entry := {
		"v": o,
		"t": 0.0,
		"ang": ang0,
		"spin": 1.5 + _vfx_rng.randf() * 0.9,
		"dir": aim.normalized(),
		"sil": float(o.silence_t),
		"hit": false,
	}
	o.captured_by = self
	o.capture_off = off
	o.vel = Vector2.ZERO
	# ⚠ 2026-12-20 用户口径：被卷住只是「不能发起新的攻击」，【不封技、不收招】——
	#   已经起手的技能（太阳舞/光矢…）和在途的弹体/场地物照常继续；新起手由各球在 captured 分支里拦
	# 这一趟「卷着人」的路程从吞进第一个起算（没卷人之前滚了多远都不算）
	if held.is_empty():
		hold_rolled = 0.0
	held.append(entry)
	note_skill_cast()


func _tick_held(dt: float) -> void:
	# 刚放开的免吞计时
	if not _immune.is_empty():
		for id in _immune.keys():
			var left: float = float(_immune[id]) - dt
			if left <= 0.0:
				_immune.erase(id)
			else:
				_immune[id] = left

	var iv: float = maxf(swallow_interval, 0.05)
	# 体积越大卷住的人掉血越多：按「当前半径 / 初始半径」倍率放大（初始体积时就是 swallow_damage）
	var size_mul: float = maxf(radius / maxf(base_r, 0.001), 1.0)
	var i := 0
	while i < held.size():
		var hd: Dictionary = held[i]
		var v = hd["v"]
		if v == null or not is_instance_valid(v) or not v.alive or v.is_gone():
			held.remove_at(i)
			continue

		# 周期掉血
		hd["t"] = float(hd["t"]) + dt
		var guard := 0
		while float(hd["t"]) >= iv and guard < 64:
			hd["t"] = float(hd["t"]) - iv
			guard += 1
			if world.damage(v, swallow_damage * size_mul, self, "dot"):
				if not bool(hd["hit"]):
					hd["hit"] = true
					note_skill_hit()
		if not v.alive or v.is_gone():
			held.remove_at(i)
			continue

		# 在雪球体内打转：偏移永远小于雪球半径 - 对方半径，不会露到球体外面
		hd["ang"] = float(hd["ang"]) + float(hd["spin"]) * dt
		var room: float = maxf(radius - float(v.radius) - 4.0, 0.0)
		var ang: float = float(hd["ang"])
		v.capture_off = Vector2(cos(ang), sin(ang)) * room * 0.42
		v.vel = Vector2.ZERO
		i += 1


func _release_one(hd: Dictionary, immune: bool) -> void:
	var v = hd["v"]
	if v == null or not is_instance_valid(v):
		return
	v.captured_by = null
	v.capture_off = Vector2.ZERO
	if v.alive and not v.is_gone():
		var d: Vector2 = hd.get("dir", Vector2.RIGHT)
		if d.length() < 0.001:
			d = Vector2.RIGHT
		v.vel = d.normalized() * maxf(v.speed_now(), 1.0)
	if immune:
		_immune[v.get_instance_id()] = 0.6


func _release_all(immune: bool) -> void:
	for hd in held:
		_release_one(hd, immune)
	held.clear()
	if immune:
		_burst_puffs(9)


# 雪球自己死了：体内的人当场放开（main.damage 在 confirm 死亡前调这里）
func on_lethal() -> bool:
	_release_all(true)
	return false


func phase_text() -> String:
	var s: String = "滚动 %.0fpx · 半径 %.0f" % [rolled, radius]
	if not held.is_empty():
		var prog: int = int(round(clampf(hold_rolled / maxf(roll_dist, 1.0), 0.0, 1.0) * 100.0))
		s += " · 卷住 %d（%d%% 后放开）" % [held.size(), prog]
	return s


# ═══════════════════════════════════════════════════════════════
#  绘制：外观全走现成开源素材（用户 2026-12-20 铁律：不许手画特效）
#  · 球体 = textures/snowball_body.png（alf0186「snowball-pixel-art」CC0，32×32 像素雪球）
#  · 雪尘 / 雪雾 = textures/snow_puff.png（Kenney Particle Pack circle_05，CC0）
#  · 「向前滚动」不靠转圈：雪尘从身后甩出去、往后飘散变大变淡，
#    方向永远 = -_last_dir（冻结时沿用最后一次行进方向）
# ═══════════════════════════════════════════════════════════════

func draw_extra(ci, _font) -> void:
	if not alive:
		return
	var r: float = maxf(radius, 1.0)

	# ① 雪尘（贴图，垫在球体下面、拖着一条尾）：越飘越大越淡
	for pf in _puffs:
		var t: float = clampf(float(pf["age"]) / maxf(float(pf["life"]), 0.001), 0.0, 1.0)
		var pr: float = lerpf(float(pf["r0"]), float(pf["r1"]), sqrt(t))
		var pa: float = float(pf["a"]) * (1.0 - t) * (1.0 - t)
		if pa <= 0.004:
			continue
		var pc: Vector2 = pf["p"]
		ci.draw_texture_rect(TEX_PUFF, Rect2(pc - Vector2(pr, pr), Vector2(pr * 2.0, pr * 2.0)),
			false, Color(0.88, 0.95, 1.0, pa))

	# ② 球体本体：CC0 像素雪球贴图铺满球面（最近邻采样，放大也保持雪粒硬边；不旋转）
	var prev_filter: int = -1
	if ci is CanvasItem:
		prev_filter = ci.texture_filter
		ci.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var tr: float = r * 1.03
	ci.draw_texture_rect(TEX_BODY, Rect2(pos - Vector2(tr, tr), Vector2(tr * 2.0, tr * 2.0)),
		false, Color(1.0, 1.0, 1.0, 0.93))
	if ci is CanvasItem and prev_filter >= 0:
		ci.texture_filter = prev_filter

	# ②b 表面雪纹（Poly Haven snow_02 漫反射，CC0，平铺）：圆内按 (局部坐标 - _flow)/SNOW_TILE 采样，
	#     _flow 累计球的净位移 → 纹样顺行进方向前流、流多快 = 球走多快；整个球没有任何旋转角
	# ⚠ texture_repeat 必须在【绘制时仍为 ENABLED】才生效（画完立刻改回去 = 等于没开，实测被 CLAMP 成竖条纹）；
	#   这里开了就不还原：其它球的贴图 UV 都在 0..1 内，不受影响
	if ci is CanvasItem:
		ci.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	var seg := 48
	var inner: float = r * 0.94
	var spts := PackedVector2Array()
	var suvs := PackedVector2Array()
	var scols := PackedColorArray()
	spts.resize(seg)
	suvs.resize(seg)
	scols.resize(seg)
	for k in seg:
		var a: float = TAU * float(k) / float(seg)
		var d: Vector2 = Vector2(cos(a), sin(a)) * inner
		spts[k] = pos + d
		suvs[k] = (d - _flow) / SNOW_TILE + Vector2(0.5, 0.5)
		scols[k] = Color(0.98, 0.99, 1.0, 0.52)
	ci.draw_polygon(spts, scols, suvs, TEX_SNOW)

	# ②c 被卷敌人的虚像：它自己的本体在 main 的绘制循环里已经跳过（雪球图层压在敌人之上），
	#     这里在雪球里面给它画一层半透明影（颜色取自它自己，看得出是谁、又明显是虚的）
	for hd in held:
		var v = hd.get("v")
		if v == null or not is_instance_valid(v) or not v.alive or v.is_gone():
			continue
		var vr: float = maxf(float(v.radius), 1.0)
		var vc: Color = v.color
		var gc := Color(
			lerpf(vc.r, 1.0, 0.30), lerpf(vc.g, 1.0, 0.30), lerpf(vc.b, 1.0, 0.30), 0.40)
		ci.draw_circle(v.pos, vr, gc)
		ci.draw_arc(v.pos, vr - 1.0, 0.0, TAU, 40, Color(1.0, 1.0, 1.0, 0.52), maxf(1.6, vr * 0.075))
		ci.draw_circle(v.pos + Vector2(-vr * 0.30, -vr * 0.32), vr * 0.30, Color(1.0, 1.0, 1.0, 0.22))

	if flash > 0.02:
		ci.draw_circle(pos, r, Color(1.0, 1.0, 1.0, flash * 0.30))

	# ③ 卷着人时：贴着外沿画「还要滚多久才放开」的进度弧（没卷人时不画）
	if not held.is_empty() and not icon_mode:
		var prog: float = clampf(hold_rolled / maxf(roll_dist, 1.0), 0.0, 1.0)
		ci.draw_arc(pos, r + maxf(4.0, r * 0.055), -PI * 0.5, -PI * 0.5 + TAU * prog, 40,
			Color(0.62, 0.84, 1.0, 0.60), maxf(2.2, r * 0.03))


# ── 纯视觉雪尘（贴图）────────────────────────────────────────────

func _spawn_trail_puff() -> void:
	if _puffs.size() >= PUFF_MAX:
		return
	var r: float = maxf(radius, 1.0)
	var dir: Vector2 = _last_dir
	if dir.length_squared() < 0.0001:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	var side := Vector2(-dir.y, dir.x)
	var lat: float = _vfx_rng.randf_range(-0.70, 0.70)
	_puffs.append({
		"p": pos - dir * (r * _vfx_rng.randf_range(0.80, 1.02)) + side * (lat * r),
		"v": -dir * (r * _vfx_rng.randf_range(0.45, 1.15)) + side * (lat * r * 0.55) - Vector2(0.0, r * 0.12),
		"r0": r * _vfx_rng.randf_range(0.16, 0.30),
		"r1": r * _vfx_rng.randf_range(0.46, 0.70),
		"age": 0.0,
		"life": _vfx_rng.randf_range(0.40, 0.68),
		"a": _vfx_rng.randf_range(0.46, 0.78),
	})


func _burst_puffs(n: int) -> void:
	# 放开人 / 缩回那一下：围着自己炸开一圈雪雾
	var r: float = maxf(radius, 1.0)
	for i in n:
		if _puffs.size() >= PUFF_MAX:
			break
		var a: float = TAU * (float(i) + _vfx_rng.randf_range(0.0, 0.6)) / float(n)
		var d := Vector2(cos(a), sin(a))
		_puffs.append({
			"p": pos + d * (r * 0.92),
			"v": d * (r * _vfx_rng.randf_range(0.9, 1.6)),
			"r0": r * _vfx_rng.randf_range(0.14, 0.24),
			"r1": r * _vfx_rng.randf_range(0.42, 0.66),
			"age": 0.0,
			"life": _vfx_rng.randf_range(0.30, 0.50),
			"a": _vfx_rng.randf_range(0.40, 0.68),
		})


func _tick_puffs(dt: float) -> void:
	for i in range(_puffs.size() - 1, -1, -1):
		var pf: Dictionary = _puffs[i]
		pf["age"] = float(pf["age"]) + dt
		if float(pf["age"]) >= float(pf["life"]):
			_puffs.remove_at(i)
			continue
		pf["p"] = pf["p"] + pf["v"] * dt
		pf["v"] = pf["v"] * exp(-3.2 * dt)


func codex_intro() -> String:
	return "一小团越滚越大的雪球。没碰到敌人时它就一直滚一直胖下去，没有上限；路上碰到比它小的球，就顺手卷进肚子里带着走、一路磨血，卷着人滚满一段路才把人吐出来、缩回原样重新长。"


func codex_points() -> Array:
	return [
		"初始体积很小，顺着走过的路程越滚越大；没碰到敌人时一直变大、没有上限（被冻住不挪窝就不长）",
		"碰到半径比自己小的球：直接卷进体内，跟着一起朝自己的滚动方向走",
		"被卷住的敌人不可攻击、也没有碰撞伤害；雪球每隔一段时间扣它一点血，雪球越大每跳扣得越多（当前半径 ÷ 初始半径 倍）",
		"卷着敌人再滚满 roll_dist 路程后放开体内所有敌人，自身缩回初始体积重新滚大",
		"碰到半径不小于自己的球：照常相撞，不会被卷",
	]
