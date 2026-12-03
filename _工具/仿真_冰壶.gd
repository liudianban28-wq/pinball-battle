extends SceneTree

# 用法：Godot --headless --path . --script res://_工具/仿真_冰壶.gd
# Main 从不进场景树：不触发 _ready() 读档或 EXIT_TREE 存档。
# 每次 start_battle() 只在内存建立回放初始帧，随后立刻关录制再手动推进，
# 防止战斗结束时落盘回放、更新战绩或间接保存名单。
const BASE := preload("res://ball_base.gd")
const DT := 1.0 / 60.0
const EPS := 0.02

var main
var owner
var foe
var ally
var stone
var total := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	total += 1
	failed += int(not ok)
	print("%s %s" % ["PASS" if ok else "FAIL", label])


func _near(a: float, b: float) -> bool:
	return absf(a - b) <= EPS


func _motion(ball, at: Vector2, velocity: Vector2) -> void:
	ball.pos = at
	ball.vel = velocity
	if ball != owner:
		ball.travel_speed = velocity.length()


func _tick(dt := DT) -> void:
	main._physics_process(dt)


func _start() -> void:
	main.next_seed = 12913
	main.start_battle()
	main.rec_on = false


func _spawn_case() -> bool:
	_check(main.state == "battle", "从真实 Main.start_battle 开局")
	_check(main.contact_props.size() == 1, "一颗大冰壶生成一个独立道具")
	if main.contact_props.size() != 1:
		return false
	stone = main.contact_props[0]
	_check(stone.get_owner_ball() == owner, "小冰壶关联自己的主人")
	_check(not main.balls.has(stone) and main.players().size() == 3 and main.start_sides == 2,
		"小冰壶不是参赛球，也不占阵营")
	_check(not ("hp" in stone) and not ("max_hp" in stone), "小冰壶没有血量")
	_check(_near(stone.mass, owner.small_mass) and _near(stone.radius, owner.small_radius), "小冰壶使用设定质量与半径")
	_check(stone.vel == Vector2.ZERO and stone.hits_since_launch == 0, "开局静止且无命中记录")
	var offset: Vector2 = stone.pos - owner.pos
	_check(offset.normalized().dot(owner.vel.normalized()) > 0.999 and
		offset.length() + EPS >= owner.radius + stone.radius, "静止于主人移动方向正前方且不重叠")
	return true


func _owner_contact() -> void:
	_motion(owner, Vector2(200, 400), Vector2.RIGHT * float(owner.speed_now()))
	stone.pos = owner.pos + Vector2.RIGHT * (owner.radius + stone.radius + 4.0)
	_tick()  # 与实战同为 60 Hz，避免放大离散积分的接触帧重叠。


func _stationary_and_launch() -> void:
	# 敌球撞上静止小壶：反弹但不启动小壶。
	_motion(owner, Vector2(650, 620), Vector2.ZERO)
	_motion(foe, Vector2(160, 250), Vector2(240, 0))
	_motion(ally, Vector2(650, 150), Vector2.ZERO)
	stone.pos = Vector2(260, 250)
	var foe_hp: float = foe.hp
	_tick(0.20)
	_check(stone.vel == Vector2.ZERO and stone.pos == Vector2(260, 250) and _near(foe.hp, foe_hp) and stone.hits_since_launch == 0,
		"静止小壶被撞后保持静止，不造成伤害或刷次数")
	_check(foe.vel.x < 0.0 and _near(foe.vel.length(), 240.0), "敌球撞上静止小壶会转向，但速率不变")
	stone.vel = Vector2.ZERO
	# 本段走真实物理帧：不是直接调用推壶函数，能抓出 Main 漏接入的问题。
	_motion(foe, Vector2(700, 200), Vector2.ZERO)
	owner.hp = 50.0
	var incoming: float = owner.speed_now()
	var transfer: float = incoming * owner.transfer_ratio
	_owner_contact()
	_check(_near(owner.vel.length(), incoming) and _near(owner.speed_now(), incoming), "第一次相撞大壶保持速率")
	_check(stone.vel.distance_to(Vector2.RIGHT * transfer * owner.speed_exchange_rate) <= EPS,
		"小冰壶按独立兑换倍率加速，沿主人到小冰壶方向推出")
	_check(_near(owner.travel_speed, incoming) and _near(owner.hp, 50.0), "初次 0 命中不回血；出场移速配置不变")
	for _i in range(6):
		_tick()
	_check(_near(owner.vel.length(), incoming) and _near(stone.vel.length(), transfer * owner.speed_exchange_rate),
		"后续帧既不会被固定移速恢复，也不会因持续重叠反复转速")
	_check(stone.pos.distance_to(owner.pos) > owner.radius + stone.radius + EPS,
		"默认交接让小冰壶自然滑到大冰壶前方，而不是穿过或被瞬移")


func _damage_and_heal() -> void:
	_start()
	stone = main.contact_props[0]
	_motion(owner, Vector2(700, 650), Vector2.ZERO)
	_motion(ally, Vector2(660, 150), Vector2.ZERO)
	_motion(foe, Vector2(360, 300), Vector2(100, 0))
	stone.pos = Vector2(160, 300)
	stone.vel = Vector2(600, 0)
	var hp_foe: float = foe.hp
	_tick(0.55)
	var fast_damage: float = hp_foe - foe.hp
	_check(_near(fast_damage, 6.0 * owner.impact_damage_per_100) and stone.hits_since_launch == 1,
		"高速扫掠不中漏，伤害按撞前速度结算")
	_check(stone.vel.x < 0.0 and _near(stone.vel.length(), 600.0) and _near(foe.vel.length(), 100.0), "小壶碰敌反弹，普通球保留设定速率")

	_motion(foe, Vector2(410, 300), Vector2.ZERO)
	stone.pos = foe.pos - Vector2.RIGHT * (foe.radius + stone.radius + 2.0)
	stone.vel = Vector2(300, 0)
	hp_foe = foe.hp
	_tick()
	var slow_damage: float = hp_foe - foe.hp
	_check(_near(slow_damage, 3.0 * owner.impact_damage_per_100) and _near(fast_damage, 2.0 * slow_damage) and
		stone.hits_since_launch == 2, "重新碰到同一敌人可再计一次；速度减半、伤害减半")
	for _i in range(4):
		_tick()
	_check(stone.hits_since_launch == 2, "反弹后不会反复刷计数")

	stone.pos = Vector2(180, 300)
	_tick()
	foe.invulnerable = true
	hp_foe = foe.hp
	stone.pos = foe.pos - Vector2.RIGHT * (foe.radius + stone.radius + 2.0)
	stone.vel = Vector2(300, 0)
	_tick()
	_check(_near(foe.hp, hp_foe) and stone.hits_since_launch == 3, "免伤挡掉扣血，物理碰撞仍计一次")
	foe.invulnerable = false

	_motion(foe, Vector2(650, 150), Vector2.ZERO)
	_motion(ally, Vector2(650, 700), Vector2.ZERO)
	owner.hp = 40.0
	var speed_before: float = owner.speed_now()
	var new_transfer: float = speed_before * owner.transfer_ratio
	stone.vel = Vector2.LEFT * 180.0
	_owner_contact()
	_check(_near(owner.hp, 40.0 + 3.0 * owner.heal_per_hit), "再次接触大壶，按 3 次命中回血")
	_check(stone.hits_since_launch == 0, "回血后清空命中次数")
	_check(_near(owner.speed_now(), speed_before) and _near(owner.vel.length(), speed_before), "反复相撞仍不扣大壶速率")
	_check(stone.vel.distance_to(Vector2.RIGHT * (180.0 + new_transfer * owner.speed_exchange_rate)) <= EPS,
		"回壶按兑换倍率继续获得速度")


func _physical_cases() -> void:
	# 相同条件下轻壶被弹回、重壶能继续前进；队友同样实体碰撞，但不掉血。
	for test_mass in [1.0, 60.0]:
		BASE.apply_saved_params(owner, {"small_mass": test_mass})
		_start()
		stone = main.contact_props[0]
		ally.mass = 10.0
		_motion(owner, Vector2(700, 650), Vector2.ZERO)
		_motion(foe, Vector2(700, 200), Vector2.ZERO)
		_motion(ally, Vector2(410, 300), Vector2(-100, 0))
		stone.pos = ally.pos - Vector2.RIGHT * (ally.radius + stone.radius + 2.0)
		stone.vel = Vector2(300, 0)
		var hp: float = ally.hp
		_tick()
		_check(_near(stone.mass, test_mass) and stone.vel.x * (-1.0 if test_mass == 1.0 else 1.0) > 0.0,
			"小壶质量 %s 实际改变碰撞结果" % test_mass)
		_check(_near(stone.vel.length(), 300.0) and _near(ally.vel.length(), 100.0), "不同质量下碰撞只转向，两壶外的碰撞不改变速率")
		_check(_near(ally.hp, hp) and stone.hits_since_launch == 0, "有实体碰撞，但不伤队友、不计治疗次数")
	owner.small_mass = 1.0
	owner.small_speed_cap = 180.0
	_start()
	stone = main.contact_props[0]
	_motion(foe, Vector2(700, 200), Vector2.ZERO)
	_motion(ally, Vector2(700, 650), Vector2.ZERO)
	owner.hp = 40.0
	stone.hits_since_launch = 2
	stone.vel = Vector2.LEFT * 180.0
	_owner_contact()
	_check(_near(stone.vel.length(), 180.0) and _near(owner.vel.length(), 400.0), "小壶达到上限，两个速率都不改")
	_check(_near(owner.hp, 40.0 + 2.0 * owner.heal_per_hit) and stone.hits_since_launch == 0,
		"没有交换速度也照常回血")
	for _i in range(8):
		_tick()
	_check(stone.pos.x - owner.pos.x >= stone.radius + owner.radius - EPS,
		"满速相撞后自然分开，不穿到另一侧")
	owner.small_speed_cap = 0.0

func _wall_case() -> void:
	_motion(owner, Vector2(700, 400), Vector2.ZERO)
	var start: Vector2 = main.ARENA.position + Vector2.ONE * (stone.radius + 1.0)
	var incoming := Vector2(-120, -120)
	stone.pos = start
	stone.vel = incoming
	main.rng.seed = 123
	_tick()
	var after: Vector2 = stone.pos
	var reflected: Vector2 = stone.vel
	_check(reflected.is_equal_approx(-incoming) and after.x >= stone.radius - EPS and after.y >= stone.radius - EPS,
		"小冰壶撞角时两轴反射，保持速率且不出界")
	stone.pos = start
	stone.vel = incoming
	main.rng.seed = 456
	_tick()
	_check(stone.pos.distance_to(after) <= EPS and stone.vel.distance_to(reflected) <= EPS,
		"不同随机轨道不改变小冰壶墙面反射")


func _tuning_case() -> void:
	# 走和游戏读档相同的入口，验证参数键不只是面板上的文字。
	BASE.apply_saved_params(owner, {
		"small_radius": 36.0, "small_spawn_gap": 15.0, "small_initial_speed": 80.0,
		"transfer_ratio": 0.5, "speed_exchange_rate": 3.0, "large_min_speed": 220.0,
		"small_speed_cap": 560.0, "wall_speed_ratio": 0.5,
		"impact_damage_per_100": 2.5, "impact_base_damage": 1.5, "impact_damage_cap": 8.25,
		"heal_per_hit": 4.0, "return_heal_base": 1.0, "return_heal_cap": 7.0,
	})
	_start()
	stone = main.contact_props[0]
	var spawn_gap: float = owner.pos.distance_to(stone.pos) - owner.radius - stone.radius
	_check(_near(stone.radius, 36.0) and _near(spawn_gap, 15.0) and _near(stone.vel.length(), 80.0), "可保存的小壶半径、出场间距和初速生效")
	owner.hp = 50.0
	stone.hits_since_launch = 3
	owner.transfer_to_stone(stone, Vector2.RIGHT)
	_check(_near(owner.speed_now(), 400.0) and _near(owner.vel.length(), 400.0) and _near(stone.vel.length(), 560.0), "小壶加速截到 560，大壶保持 400；旧保底字段不再影响")
	_check(_near(owner.hp, 57.0) and stone.hits_since_launch == 0, "基础治疗、按次治疗和治疗上限共同生效")
	owner.small_speed_cap = 0.0
	owner.transfer_to_stone(stone, Vector2.RIGHT)
	_check(_near(owner.speed_now(), 400.0) and _near(stone.vel.length(), 1000.0), "旧存档上限为 0 时回退到默认 1000，大壶保持 400")
	_check(_near(owner.hp, 58.0), "没有撞敌记录时，只结算可选的交接基础治疗")
	_check(_near(owner.stone_damage(0.0), 0.0) and _near(owner.stone_damage(200.0), 6.5) and _near(owner.stone_damage(400.0), 8.25), "伤害底数、速度伤害系数与可选上限生效，静止不伤人")
	_motion(owner, Vector2(650, 650), Vector2.ZERO)
	_motion(foe, Vector2(700, 300), Vector2.ZERO)
	_motion(ally, Vector2(700, 150), Vector2.ZERO)
	stone.pos = Vector2.ONE * (stone.radius + 1.0)
	stone.vel = Vector2(-120, -120)
	_tick()
	_check(stone.vel.distance_to(Vector2(60, 60)) <= EPS, "正撞墙角只结算一次 50% 速度保留")


func _player_steel_case() -> void:
	var t := preload("res://_工具/测试取值.gd")
	var steel = t.spawn(preload("res://balls/steel_coil.gd"))
	var player_owner = t.spawn(load("res://balls/curling.gd"))
	_check(t.has_user_params("res://balls/steel_coil.gd") and t.has_user_params("res://balls/curling.gd"), "钢卷场景使用真实玩家存档副本")
	main.balls = [player_owner, steel]
	_start()
	var puck = main.contact_props[0]
	player_owner.pos = Vector2(650, 650)
	player_owner.vel = Vector2.ZERO
	steel.pos = Vector2(300, 400)
	steel.vel = Vector2.RIGHT * steel.travel_speed
	puck.pos = steel.pos + Vector2.RIGHT * (steel.radius + puck.radius + 2.0)
	puck.vel = Vector2.ZERO
	var steel_start: Vector2 = steel.pos
	var puck_start: Vector2 = puck.pos
	for _i in range(16):
		_tick()
	_check(_near(steel.pos.x - steel_start.x, 16.0 * DT * steel.travel_speed), "无限质量钢卷在空旷处连续推进，不被静止小壶钉在原地")
	_check(puck.pos.x > puck_start.x + 50.0 and puck.pos.distance_to(steel.pos) >= puck.radius + steel.radius - EPS and puck.vel == Vector2.ZERO, "小壶被顶开、无穿模，自身速率仍为 0")
	_check(puck.hits_since_launch == 0, "被顶的位移不会刷撞敌次数")
	puck.pos = Vector2(main.ARENA.end.x - puck.radius, 400)
	steel.pos = puck.pos - Vector2.RIGHT * (puck.radius + steel.radius + 2.0)
	steel.vel = Vector2.RIGHT * steel.travel_speed
	var wall_spot: Vector2 = puck.pos
	_tick()
	_check(puck.pos == wall_spot and puck.vel == Vector2.ZERO and steel.vel.x < 0.0 and _near(steel.vel.length(), steel.travel_speed), "小壶顶到墙后由钢卷改向，无瞬移或异常加速")


func _run() -> void:
	var scene := load("res://main.tscn") as PackedScene
	var curling := load("res://balls/curling.gd") as Script
	if scene == null or curling == null:
		_check(false, "Main 或冰壶球脚本加载失败")
		quit(1)
		return
	main = scene.instantiate()
	main.embed_mode = true
	main.time_limit = 0.0
	owner = curling.new()
	foe = BASE.new()
	ally = BASE.new()
	foe.radius = 35.0
	ally.radius = 35.0
	owner.team = 1
	ally.team = 1
	foe.team = 2
	owner.travel_speed = 400.0
	main.balls = [owner, foe, ally]
	_start()
	if _spawn_case():
		var spawn: Vector2 = stone.pos
		_stationary_and_launch()
		_damage_and_heal()
		_wall_case()
		var previous = stone
		_start()
		if _spawn_case():
			_check(stone != previous and stone.pos.distance_to(spawn) <= EPS and _near(owner.speed_now(), 400.0),
				"同种子重开生成新道具，位置可复现且速度和计数复位")
		_physical_cases()
		_tuning_case()
	if "--player-steel" in OS.get_cmdline_user_args():
		_player_steel_case()
	main.balls.clear()
	main.free()
	print("RESULT %d/%d passed" % [total - failed, total])
	quit(1 if failed else 0)
