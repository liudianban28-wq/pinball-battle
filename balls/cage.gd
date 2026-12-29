extends "res://ball_base.gd"

# 囚笼球（第 26 种）
#
# 用户 2026-12-11 需求原文：
#   「随机在场上砸下 x 个圆形的铁笼子，大小可调，存在一段时间，固定物，
#    被视为墙壁，但是其他球碰到囚笼会扣血，如果笼子砸到球后正好球就在笼子里面，
#    则会让球被困在这个笼子里（会不停的撞到笼子然后扣血，嗯你懂的）。
#    如果是囚笼球自己被困在笼子里，则碰到笼子壁回血，但在外面不会」
#
# 实现分两块：
#   · 笼子本体 → entities/cage_field.gd（一条 contact_prop 管全部笼子，圆形墙约束都在那边）
#   · 这颗球 → 只管「什么时候砸、砸在哪、多大」

const FIELD := preload("res://entities/cage_field.gd")

# ── 砸笼（group: 囚笼）──
var cage_count := 2.0          # 每一轮【最多】砸几个；实际每次在 1 ~ 这个数里随机（0 = 一只都不砸）
var cage_min_radius := 150.0   # 一个笼子的半径下限
var cage_max_radius := 260.0   # 半径上限（每轮每个笼子独立在 [下限, 上限] 里摇）
var spawn_interval := 6.0      # 上一轮砸完之后再过多久砸下一轮
var spawn_delay := 1.2         # 开局多久砸第一轮
var cage_lifetime := 5.0       # 每个笼子存在多久
var slam_time := 0.30          # 砸落动画时长（这期间外侧不挡人，里面已经关住了）

# ── 笼壁（group: 笼壁）──
var wall_damage := 8.0         # 别的球撞一次笼壁掉多少血
var wall_heal := 4.0           # 自己被关在里面时，撞一次内壁回多少血
var hit_cooldown := 0.30       # 同一颗球两次撞壁至少隔这么久（防按帧刷血）
var min_impact := 20.0         # 撞击速度低于这个不算撞（防贴壁滑行掉血）

# ── 表现（group: 表现）──
var shake_amp := 4.0           # 砸下来时的屏幕抖动（像素，0 = 不抖）

var field_ref: WeakRef
var cool_t := 0.0              # 距下一轮砸笼还差多少（负数表示还要等多久才起手）
var _round_hit := false        # 这一轮有没有借着笼子伤到过人


func _init() -> void:
	display_name = "囚笼球"
	color = Color("#8d98a3")
	radius = 60.0
	max_hp = 110.0
	hp = max_hp
	mass = 22.0
	travel_speed = 320.0
	contact_damage = 2.0


func param_defs() -> Array:
	var defs := super.param_defs()
	defs.append_array([
		_num("cage_count", "最多放几个（每次随机 1~N 个）", "囚笼", 0.0, 10.0, 1.0),
		_num("cage_min_radius", "半径下限", "囚笼", 40.0, 600.0, 5.0),
		_num("cage_max_radius", "半径上限", "囚笼", 40.0, 600.0, 5.0),
		_num("spawn_interval", "上一轮之后隔多久再砸", "囚笼", 0.5, 60.0, 0.1),
		_num("spawn_delay", "开局多久砸第一轮", "囚笼", 0.0, 60.0, 0.1),
		_num("cage_lifetime", "笼子存在时间", "囚笼", 0.5, 60.0, 0.1),
		_num("slam_time", "砸落动画时长", "囚笼", 0.0, 2.0, 0.05),
		_num("wall_damage", "撞笼壁掉血（其他球）", "笼壁", 0.0, 500.0, 0.5),
		_num("wall_heal", "撞笼壁回血（自己在笼里）", "笼壁", 0.0, 500.0, 0.5),
		_num("hit_cooldown", "同一颗球撞壁间隔", "笼壁", 0.05, 5.0, 0.05),
		_num("min_impact", "判定为撞击的最低速度", "笼壁", 0.0, 500.0, 1.0),
		_num("shake_amp", "砸下时屏幕抖动", "表现", 0.0, 30.0, 0.5),
	])
	return defs


func _num(key: String, label: String, group: String, lo: float, hi: float, step: float) -> Dictionary:
	return {"key": key, "label": label, "group": group, "type": "num", "min": lo, "max": hi, "step": step}


# 上下限填反了也不出错；两个填成同一个数就正好是那个数
# （⚠ 别用 maxf(hi, lo + 1) 兜底 —— 那会在 min == max 时摇出 [min, min+1]）
func on_param_changed(key: String, v) -> void:
	if key == "cage_min_radius" and float(v) > cage_max_radius:
		cage_max_radius = float(v)
	elif key == "cage_max_radius" and float(v) < cage_min_radius:
		cage_min_radius = float(v)


func on_battle_reset() -> void:
	# ⚠ 这里【不要】把 field_ref 清掉：笼子阵地的生杀归 main 管（开局造、重开清），
	#   清了以后球就找不到自己那条了。重开时 main 会 contact_props.clear()，
	#   那时 WeakRef 自己就空了，用不着我手动清。
	_round_hit = false
	cool_t = _first_cool()


func on_spawn() -> void:
	on_battle_reset()


# 第一次砸笼要等 spawn_delay。
# ⚠ cool_t 是「攒到 interval 就砸」的正数计时器，所以起点是 interval - delay，
#   不是负数 —— 起点写 -iv + delay 的话要多等整整一个 interval 才砸第一轮。
func _first_cool() -> float:
	var iv: float = maxf(spawn_interval, 0.05)
	return iv - clampf(spawn_delay, 0.0, iv)


# ── 战局随机（不是视觉随机）──
# ⚠ 千万别用 fx_randf_range：fx_rng 的种子在基类里写死 20260101，
#   同一个球每次摇出来的序列一模一样 —— 防空球栽过一次（笼子每次都同一块地方）。
#   world.rng 按 battle_seed 每局重种，回放同 seed 仍然完全一致。
func _rand(a: float, b: float) -> float:
	if world != null:
		return world.rng.randf_range(a, b)
	return fx_randf_range(a, b)


func _rand_range(a: float, b: float) -> float:
	var lo: float = minf(a, b)
	var hi: float = maxf(a, b)
	if hi <= lo:
		return lo
	return _rand(lo, hi)


# 整数随机（含两端）。同样走战局 rng
func _randi(a: int, b: int) -> int:
	if b <= a:
		return a
	if world != null:
		return world.rng.randi_range(a, b)
	return randi_range(a, b)


func make_contact_prop(_arena):
	var f = FIELD.new(self)
	field_ref = weakref(f)
	cool_t = _first_cool()
	return f


func _field():
	if field_ref != null:
		var f = field_ref.get_ref()
		if f != null and is_instance_valid(f):
			return f
	# field_ref 被清掉的时候（on_spawn / 重开）从场上找回【自己那一条】。
	#   ⚠ 场上可能不止一条笼子阵地 —— 对面也有一颗囚笼球的话就有两条。
	#   直接取 contact_props[0] 会抢到别人的，结果「扣别人的血」和「给自己回血」
	#   在同一个笼子上互相抵消，看着就是完全不掉血。
	if world == null:
		return null
	for p in world.contact_props:
		if p != null and p.has_method("get_owner_ball") and p.get_owner_ball() == self:
			field_ref = weakref(p)
			return p
	return null


func update(dt: float) -> void:
	super.update(dt)
	if world == null:
		return
	var f = _field()
	if f == null:
		return
	# 冻住 = 时间不走；减速按 rate_mult 缩（⚠ 计时器必须自己乘 rt，漏了不报错只是冻不住）
	if frozen_now():
		return
	var d: float = dt * rate_mult()
	if d <= 0.0:
		return
	# 封技只压「还没砸出去的那一轮」，已经落地的笼子照常计时、照常困人
	if skill_blocked() or captured_by != null:
		return   # 被卷：已落地的笼子照常；不再起新一轮砸笼
	cool_t += d
	if cool_t >= maxf(spawn_interval, 0.05):
		cool_t = 0.0
		_slam(f)


func _slam(f) -> void:
	var arena: Rect2 = world.ARENA
	if arena.size.x <= 1.0 or arena.size.y <= 1.0:
		return
	# 2026-12-11 用户：「把这个参数改成『最大放几个笼子』，机制改为每次随机降落 1 到 x 个」
	#   → cage_count 现在只是【上限】，实际每次在 [1, x] 里摇一个整数。
	#   ⚠ 摇数量也走 world.rng，回放同 seed 仍然是同一次数量。
	var mx: int = int(maxf(cage_count, 0.0))
	if mx <= 0:
		return
	var n: int = 1 if mx == 1 else _randi(1, mx)

	skill_cast += 1
	_round_hit = false
	var shorten: float = minf(arena.size.x, arena.size.y) * 0.42

	for _i in n:
		var r: float = minf(_rand_range(cage_min_radius, cage_max_radius), shorten)
		if r < 20.0:
			continue
		var at: Vector2 = _pick_spot(arena, r)
		if at == Vector2.INF:
			# 场地真被占满了：随便砸一处，交给 add_cage 抛硬币决定谁消失。
			#   ⚠ 不能在这里 continue —— 那样多颗囚笼球同场时，先砸的那颗把地方占光，
			#     后来的球就【一只都砸不出来】了。用户的优先级是「不叠」，不是「空着不砸」；
			#     「叠了就随机消失一个」本来就是他自己给的口径。
			var lo: Vector2 = arena.position + Vector2(r, r)
			var hi: Vector2 = arena.end - Vector2(r, r)
			if lo.x > hi.x or lo.y > hi.y:
				at = arena.position + arena.size * 0.5
			else:
				at = Vector2(_rand(lo.x, hi.x), _rand(lo.y, hi.y))
		f.add_cage(at, r, slam_time, cage_lifetime, world)

	if shake_amp > 0.0:
		world.shake(shake_amp, 0.18)


# 场上的【所有】笼子 —— 包括别的囚笼球摆下的。
#   ⚠⚠ 2026-12-10 用户截图抓到一堆叠在一起的笼子：每颗球只认自己那条阵地，
#   4 颗囚笼球各砸各的，全叠成一坨。避让和查重都必须跨球。
func _all_cages() -> Array:
	var out: Array = []
	if world == null:
		return out
	for p in world.contact_props:
		if p == null:
			continue
		var cs = p.get("cages")
		if cs is Array:
			out.append_array(cs)
	return out


# 找个能放下这个笼子的地方：整只笼子必须落在场地里，且【绝不和场上任何一只笼子叠】。
# 场地挤到放不下，这一只就不砸了 —— 宁可少砸一只，也不让两只叠着出来。
#   ⚠ 用户 2026-12-10：「多个笼子叠在一起的话随机消失一个确保不会重叠」。
#     生成端一律避让，叠的兜底由 cage_field.add_cage() 抛硬币处理。
func _pick_spot(arena: Rect2, r: float) -> Vector2:
	var lo: Vector2 = arena.position + Vector2(r, r)
	var hi: Vector2 = arena.end - Vector2(r, r)
	if lo.x > hi.x or lo.y > hi.y:
		# 笼子比场地还大：居中，让它就卡在中间
		return arena.position + arena.size * 0.5
	var existing: Array = _all_cages()
	for _k in 120:
		var p: Vector2 = Vector2(_rand(lo.x, hi.x), _rand(lo.y, hi.y))
		var clear := true
		for cg in existing:
			if p.distance_to(cg["c"]) < r + float(cg["r"]) + FIELD.GAP:
				clear = false
				break
		if clear:
			return p
	return Vector2.INF


# 技能命中走「一轮一次」：这一轮砸下的任何一个笼子第一次伤到人，就记一次
func note_cage_hit() -> void:
	if _round_hit:
		return
	_round_hit = true
	skill_hit += 1


func hud_buffs() -> Array:
	var out := super.hud_buffs()
	var f = _field()
	if f != null and f.count() > 0:
		var caught: int = f.total_prisoners()
		var col := Color("#c9d2da") if caught == 0 else Color("#ff8a72")
		out.append(["笼 x%d · 困 %d" % [f.count(), caught], col])
	return out


func hud_skills() -> Array:
	var iv: float = maxf(spawn_interval, 0.05)
	var left: float = clampf(iv - cool_t, 0.0, iv)
	return [{"name": "砸笼", "left": left, "total": iv}]


func codex_intro() -> String:
	return "在场上砸下圆形的铁笼子，笼子是固定不动的墙。别人撞上去掉血；刚好被扣在笼里的，只能来回撞笼壁，一直掉血。自己被关进笼里时，撞笼壁反而是回血。"


func codex_points() -> Array:
	return [
		"每隔一段时间在场地里随机砸下笼子，每一轮落几只也是随机的（1 到设定上限之间）；每个笼子的半径在设定区间里各摇一次，砸落后固定不动，存在一段时间后自行消失。",
		"笼壁对场上的球是一堵圆形墙：从外面撞不进去，撞上就掉血。",
		"笼子砸下的一瞬间，球心正好在笼内的球会被关在里面，直到笼子消失为止；来回撞内壁会反复掉血。",
		"囚笼球自己被关在笼里时，撞内壁回血；它在笼外撞自己的笼子既不掉血也不回血。",
		"封技只拦下一轮还没砸出去的笼子，已经落地的笼子照常计时、照常困人。",
	]


func has_custom_body() -> bool:
	return true


# 本体：一颗带竖栅的铁球
func draw_extra(ci, _font) -> void:
	var r: float = radius
	ci.draw_circle(pos, r, color.darkened(0.62))
	ci.draw_circle(pos, r * 0.93, color)
	ci.draw_circle(pos, r * 0.64, color.darkened(0.16))
	# 竖栅
	for i in 6:
		var a0: float = TAU * float(i) / 6.0 + PI / 6.0
		var dir := Vector2(cos(a0), sin(a0))
		ci.draw_line(pos + dir * r * 0.14, pos + dir * r * 0.90,
			color.darkened(0.58), maxf(2.0, r * 0.075))
	# 中心铆盘
	ci.draw_circle(pos, r * 0.24, color.darkened(0.04))
	ci.draw_arc(pos, r * 0.24, 0.0, TAU, 24, Color(0, 0, 0, 0.38), 2.0)
	# 高光
	ci.draw_circle(pos + Vector2(-r * 0.30, -r * 0.34), r * 0.19, Color(1, 1, 1, 0.16))
	if flash > 0.02:
		ci.draw_circle(pos, r, Color(1.0, 1.0, 1.0, flash * 0.3))
