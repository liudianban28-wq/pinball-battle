extends "res://ball_base.gd"

const STONE := preload("res://entities/curling_stone.gd")

var small_radius := 24.0
var small_mass := 1.0
var small_restitution := 1.0  # 与其他球碰撞时的法向反弹系数
var small_spawn_gap := 6.0
var small_initial_speed := 0.0
var transfer_ratio := 0.55
var speed_exchange_rate := 2.0  # 小壶碰撞加速倍率，沿用原存档字段。
const DEFAULT_SMALL_SPEED_CAP := 1000.0
var small_speed_cap := DEFAULT_SMALL_SPEED_CAP
var wall_speed_ratio := 1.0
var impact_damage_per_100 := 1.5
var impact_base_damage := 0.0
var impact_damage_cap := 0.0  # 0 = 不限
var heal_per_hit := 2.0
var return_heal_base := 0.0
var return_heal_cap := 0.0  # 0 = 不限
var stone_ref: WeakRef


func _init() -> void:
	display_name = "冰壶球"
	color = Color("#89d7e7")
	radius = 60.0
	max_hp = 110.0
	hp = max_hp
	mass = 35.0
	travel_speed = 400.0
	contact_damage = 2.0


func param_defs() -> Array:
	var defs := super.param_defs()
	defs.append_array([
		_num("small_radius", "半径（受场地尺寸限制）", "小冰壶", 1.0, 1000.0, 1.0),
		_num("small_mass", "质量", "小冰壶", 0.1, 5000.0, 0.1),
		_num("small_restitution", "与其他球碰撞的反弹系数", "小冰壶", 0.0, 1.0, 0.01),
		_num("small_spawn_gap", "开场距大壶边缘", "小冰壶", 0.0, 2000.0, 1.0),
		_num("small_initial_speed", "初始速度（0 = 静止）", "小冰壶", 0.0, 12000.0, 10.0),
		_num("transfer_ratio", "小壶加速比例（以大壶当前速度为基准）", "速度交接", 0.0, 1.0, 0.01),
		_num("speed_exchange_rate", "小壶碰撞加速倍率", "速度交接", 0.0, 100.0, 0.1),
		_num("small_speed_cap", "小壶速度上限", "速度交接", 1.0, 12000.0, 10.0),
		_num("wall_speed_ratio", "撞墙后保留速度比例", "速度交接", 0.0, 1.0, 0.01),
		_num("impact_damage_per_100", "每 100 速度的额外伤害", "撞击伤害", 0.0, 500.0, 0.1),
		_num("impact_base_damage", "移动时单次基础伤害", "撞击伤害", 0.0, 1000.0, 0.1),
		_num("impact_damage_cap", "单次伤害上限（0 = 不限）", "撞击伤害", 0.0, 10000.0, 1.0),
		_num("heal_per_hit", "每撞敌一次折算治疗", "回壶治疗", 0.0, 500.0, 0.1),
		_num("return_heal_base", "每次交接额外治疗", "回壶治疗", 0.0, 500.0, 0.1),
		_num("return_heal_cap", "单次治疗上限（0 = 不限）", "回壶治疗", 0.0, 10000.0, 1.0),
	])
	return defs


func _num(key: String, label: String, group: String, lo: float, hi: float, step: float) -> Dictionary:
	return {"key": key, "label": label, "group": group, "type": "num", "min": lo, "max": hi, "step": step}


func on_battle_reset() -> void:
	stone_ref = null


func on_spawn() -> void:
	on_battle_reset()


func stone_speed_limit() -> float:
	# 老存档中的 0 曾代表不限；现在统一回退到默认上限。
	return small_speed_cap if small_speed_cap > 0.0 else DEFAULT_SMALL_SPEED_CAP


func make_contact_prop(arena: Rect2):
	var stone := STONE.new(self)
	stone.radius = clampf(small_radius, 1.0, minf(arena.size.x, arena.size.y) * 0.5)
	stone.mass = maxf(small_mass, 0.1)
	var forward := vel.normalized()
	if forward.is_zero_approx():
		forward = Vector2.RIGHT
	var pad := Vector2.ONE * stone.radius
	var low := arena.position + pad
	var high := arena.end - pad
	var offset := radius + stone.radius + maxf(small_spawn_gap, 0.0)
	stone.pos = (pos + forward * offset).clamp(low, high)
	# 若正前方被墙挡住，选最接近正前、又能放下小壶的出生角度。
	if stone.pos.distance_to(pos) < radius + stone.radius:
		for turn in [15.0, 30.0, 45.0, 60.0, 90.0, 120.0, 150.0, 180.0]:
			var found := false
			for sign_i in [1.0, -1.0]:
				var candidate := (pos + forward.rotated(deg_to_rad(turn * sign_i)) * offset).clamp(low, high)
				if candidate.distance_to(pos) >= radius + stone.radius:
					stone.pos = candidate
					found = true
					break
			if found:
				break
	stone.vel = forward * _cap_positive(small_initial_speed, stone_speed_limit())
	stone_ref = weakref(stone)
	return stone


# 只负责速度交接与治疗；实体反弹由小壶的碰撞求解独立处理。
func transfer_to_stone(stone, direction: Vector2) -> void:
	if not stays_still() and not frozen_now() and not launched_now():
		var basis := minf(vel.length(), maxf(speed_now() - speed_cut(), 0.0))
		var boost := basis * clampf(transfer_ratio, 0.0, 1.0) * maxf(speed_exchange_rate, 0.0)
		var current: float = stone.vel.length()
		var next := minf(current + boost, stone_speed_limit())
		if next > current:
			stone.vel = direction * next
	var got := heal(_cap_positive(return_heal_base + float(stone.hits_since_launch) * maxf(heal_per_hit, 0.0), return_heal_cap))
	stone.hits_since_launch = 0
	if got > 0.0:
		heal_done += got
		if world != null:
			world.float_heal(pos, got)


func _cap_positive(value: float, upper: float) -> float:
	return clampf(value, 0.0, upper) if upper > 0.0 else maxf(value, 0.0)


func stone_damage(speed: float) -> float:
	if speed <= 0.0:
		return 0.0
	return _cap_positive(impact_base_damage + speed * maxf(impact_damage_per_100, 0.0) / 100.0, impact_damage_cap)


func codex_intro() -> String:
	return "双壶组合。小壶碰大壶会加速，大壶不减速；小壶越快，撞人越疼，回来时把这一趟的撞击变成治疗。"


func codex_points() -> Array:
	return ["开场在身前放一枚小壶：有实体、质量可调，没有血量，不参与胜负；默认静止。", "碰到大壶时，小壶按比例加速，最多到设定上限；大壶始终不因交接减速。满速也能正常反弹。", "小壶和其他球按质量碰撞，只改变方向，不改变各自的速率；静止小壶不会被撞启动。分开后再撞才算一次。", "每次碰回大壶仍按这一趟撞敌次数结算治疗，并清空计数。"]


func hud_buffs() -> Array:
	var out := super.hud_buffs()
	if stone_ref != null:
		var stone = stone_ref.get_ref()
		if stone != null:
			out.append(["小壶 %.0f 速 · %d 撞" % [stone.vel.length(), stone.hits_since_launch], Color("#9defff")])
	return out


func has_custom_body() -> bool:
	return true


func draw_extra(ci, _font) -> void:
	STONE.draw_body(ci, pos, radius, Color("#49bed5"), flash)
