extends SceneTree

# 雪球回归（2026-12-17）
#  ① 滚动路径越长半径越大；按真实位移算
#  ② 碰到更小的球：卷进体内、跟着走、周期掉血；期间对方不可攻击 / 无碰撞伤害
#  ③ 滚满一圈：放开敌人、缩回初始体积再重新滚大；刚放开的不会原地秒吞
#  ④ 敌人半径不小于雪球：只正常相撞（不卷）
#  ⑤ 雪球死亡：当场放开体内敌人
#  ⑥ start_battle 复位：清空体内、半径收回初始值
#  ⑦ 球库能按名字造出「雪球」
#
# 用法：
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_雪球.gd"

const BASE := preload("res://ball_base.gd")
const DT := 1.0 / 60.0

var main = null
var total := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(cond: bool, label: String) -> void:
	total += 1
	failed += int(not cond)
	print("%s %s" % ["PASS" if cond else "FAIL", label])


func _near(a: float, b: float, eps := 0.05) -> bool:
	return absf(a - b) <= eps


func _tick(n := 1) -> void:
	for _i in n:
		main._physics_process(DT)
		# ⚠ 特效节点（太阳舞等）靠引擎主循环推时钟；这里 main 没进场景树、又是手动推帧，
		#   不亲手推它 _fx._t 永远停在 0 → 透明度 0 → 光刃一下都判不中（假「雪球无伤」）
		for b in main.balls:
			if b == null or not is_instance_valid(b):
				continue
			var fx = b.get("_fx")
			if fx != null and is_instance_valid(fx) and fx.has_method("_physics_process"):
				fx._physics_process(DT)


func _start() -> void:
	main.next_seed = 12345
	main.start_battle()
	main.rec_on = false


func _make_snow() -> Variant:
	var s = main._make_ball_by_name("雪球")
	s.travel_speed = 200.0
	s.contact_damage = 1.5
	s.roll_dist = 1200.0
	s.radius_gain = 2.0
	s.swallow_damage = 1.0
	s.swallow_interval = 0.5
	return s


func _make_foe(rad: float, speed: float, cd := 0.0) -> Variant:
	var f = BASE.new()
	f.radius = rad
	f.hp = 100.0
	f.max_hp = 100.0
	f.travel_speed = speed
	f.mass = 30.0
	f.contact_damage = cd
	return f


func _run() -> void:
	var scene := load("res://main.tscn") as PackedScene
	if scene == null:
		_check(false, "main.tscn 加载失败")
		quit(1)
		return
	main = scene.instantiate()
	main.embed_mode = true
	main.time_limit = 0.0

	# ⑦ 球库
	var probe = main._make_ball_by_name("雪球")
	_check(probe != null and str(probe.display_name) == "雪球", "球库按「雪球」造得出新球")
	_check(main._ball_pool_names().has("雪球"), "球库名单里有「雪球」")
	probe = null

	_growth_case()
	_swallow_case()
	_size_damage_case()
	_capture_rule_case()
	_seed_leak_case()
	_unbounded_case()
	_late_capture_case()
	_big_foe_case()
	_equal_foe_case()
	_death_case()
	_reset_case()

	main.balls.clear()
	main.free()
	print("\n═══ 雪球 %d/%d ═══" % [total - failed, total])
	quit(0 if failed == 0 else 1)


# ① 滚动路径 → 越长越大
func _growth_case() -> void:
	var snow = _make_snow()
	var foe = _make_foe(120.0, 0.0)     # 比雪球最大还大：不参与吞噬，只摆在远处
	main.balls = [snow, foe]
	_start()
	snow.pos = Vector2(150, 410)
	snow.vel = Vector2(200, 0)
	foe.pos = Vector2(680, 680)
	foe.vel = Vector2.ZERO
	var start_r: float = snow.radius
	_tick(60)
	# 1 秒 × 200 = 约 200px 路程
	_check(snow.rolled > 190.0 and snow.rolled < 210.0,
		"滚 1 秒累计约 200px 路程（rolled=%.1f）" % snow.rolled)
	var want_r: float = 30.0 * (1.0 + 2.0 * snow.rolled / 1200.0)
	_check(_near(snow.radius, want_r, 0.1) and snow.radius > start_r,
		"半径随路程变大（%.2f → %.2f，理论 %.2f）" % [start_r, snow.radius, want_r])
	_check(snow.held.is_empty(), "没有小敌人时谁也没卷")
	# 表面雪纹位移 = 球实际挪过的位移（顺行进方向平移，速率与速度一致；不是绕圆心转）
	var flow_before: Vector2 = snow._flow
	_tick(1)
	var df: Vector2 = snow._flow - flow_before
	var want_fx: float = 200.0 * DT
	_check(_near(df.x, want_fx, 0.02) and _near(df.y, 0.0, 0.02),
		"雪纹一帧前移 = 一帧位移 %.3fpx（理论 %.3f，无旋转角）" % [df.x, want_fx])
	# 被冻住不挪窝 → 不长（本帧先冻住把它速度归零，下一帧起不再走）
	snow.add_freeze(1.0)
	_tick(1)
	var r0: float = snow.radius
	var rolled0: float = snow.rolled
	var flow_f: Vector2 = snow._flow
	_tick(30)
	_check(_near(snow.rolled, rolled0, 0.01) and _near(snow.radius, r0, 0.01),
		"被冻住原地不动 → 路程与半径都不涨（%.2f → %.2f）" % [rolled0, snow.rolled])
	_check(snow._flow.distance_to(flow_f) < 0.0001, "被冻住不滚（雪纹位移停住）")


# ②c 体积越大 → 卷住的人每跳掉血越多（当前半径 / 初始半径 倍）
func _size_damage_case() -> void:
	var snow = _make_snow()
	var foe = _make_foe(12.0, 0.0, 0.0)
	main.balls = [snow, foe]
	_start()
	snow.travel_speed = 0.0
	snow.vel = Vector2.ZERO
	snow.roll_dist = 1200.0
	snow.radius_gain = 2.0
	snow.rolled = 1200.0          # 理论半径 30 × (1 + 2×1200/1200) = 90（初始 30 的 3 倍）
	snow.swallow_damage = 1.0
	snow.swallow_interval = 0.5
	snow.pos = Vector2(300, 400)
	foe.pos = Vector2(360, 400)
	_tick(2)
	_check(foe.captured_by == snow, "90 半径的大雪球卷住 12 半径小球")
	_check(_near(snow.radius, 90.0, 0.5), "雪球半径停在 90（实测 %.1f）" % snow.radius)
	_tick(31)
	var drop: float = 100.0 - foe.hp
	_check(_near(drop, 3.0, 0.08),
		"半径 3 倍 → 每跳掉血 3 倍（掉血 %.2f，理论 3.00）" % drop)
	_check(_near(snow.radius, 90.0, 0.5), "掉血期间半径仍为 90（%.1f）" % snow.radius)


# ②d 被卷口径（2026-12-20 用户）：不封技、不收招；已起手的技能/在途的弹继续，新起手被拦
func _capture_rule_case() -> void:
	# ① 精灵：已射出的箭留在场上继续飞；被卷期间不放新箭；放开后恢复
	var snow = _make_snow()
	snow.travel_speed = 0.0
	var elf = main._make_ball_by_name("精灵")
	_check(elf != null, "球库按「精灵」造得出球")
	if elf == null:
		return
	elf.travel_speed = 0.0
	main.balls = [snow, elf]
	_start()
	snow.base_r = 220.0
	snow.radius = 220.0
	snow.pos = Vector2(300, 500)
	elf.pos = Vector2(650, 500)
	elf._cd_t = 0.0
	_tick(2)
	_check(elf._bolts.size() >= 1, "精灵开出一支箭（%d）" % elf._bolts.size())
	if elf._bolts.is_empty():
		return
	var bolt0 = elf._bolts[0]
	var bp0: Vector2 = bolt0["pos"]
	elf.pos = snow.pos + Vector2(180.0, 0.0)
	_tick(2)
	_check(elf.captured_by == snow, "精灵被雪球卷住")
	_check(not elf.skill_blocked(), "被卷不封技（skill_blocked=false）")
	var has0: bool = false
	for bb in elf._bolts:
		if bb == bolt0:
			has0 = true
	_check(has0 and bolt0["pos"].distance_to(bp0) > 1.0, "已射出的箭仍在场上并继续飞")
	elf._cd_t = 0.0
	_tick(10)
	_check(_near(elf._cd_t, 0.0, 0.0001), "被卷期间冷却归零也不放新箭（cd 仍为 %.2f）" % elf._cd_t)
	elf._cd_t = 0.0
	snow._release_all(true)
	_tick(2)
	_check(elf.captured_by == null, "放开后不再是 captured")
	_check(elf._cd_t > 0.2, "放开后恢复开火（cd 被重置为 %.2f）" % elf._cd_t)

	# ② 光女：太阳舞起手后被卷 → 演出照常继续，不被打断
	var snow2 = _make_snow()
	snow2.travel_speed = 0.0
	var q = main._make_ball_by_name("光之女皇球")
	_check(q != null, "球库按「光之女皇球」造得出球")
	if q == null:
		return
	main.balls = [snow2, q]
	_start()
	snow2.base_r = 220.0
	snow2.radius = 220.0
	snow2.hp = 1000.0
	snow2.max_hp = 1000.0
	snow2.pos = Vector2(300, 500)
	q.pos = Vector2(800, 500)
	q.ult_energy = maxf(q.ult_need, 1.0)
	_tick(2)
	_check(q.is_ult_casting(), "光女条满起手太阳舞")
	q.pos = snow2.pos + Vector2(200.0, 0.0)
	_tick(2)
	_check(q.captured_by == snow2, "太阳舞中被雪球卷住")
	_check(not q.skill_blocked(), "被卷不封技（东皇式 silence 不挂在身上）")
	_tick(30)
	_check(q.captured_by == snow2 and q.is_ult_casting(), "被卷后太阳舞演出照常继续（未被打断）")
	# 吞着自己的雪球必须被太阳舞扫到（之前目标圆心≈光女圆心 → 掉进根部留白判不中 = 无伤）
	var done := 0
	while done < 150 and _near(snow2.hp, 1000.0, 0.001) and q.is_ult_casting():
		_tick(1)
		done += 1
	_check(snow2.hp < 1000.0 - 3.99,
		"被吞的光女放太阳舞要打得到雪球（血 1000 → %.2f，%d 帧内）" % [snow2.hp, done])


# ⑧ 种子确定性：同一种子，复用实例重开一局（做局搜索口径）必须与全新实例打出同一结果
#   ⚠ 2026-12-21 用户：「种子的确定性对雪球球和初雪球没用，做局搜索出来的结果和实际打完全不同」
#     根因：_swallow 用基类 fx_randf()（跨局不重置的共享视觉随机源）定被卷球的初始角度/自转，
#     球实例复用时序列接着上一次跑，同种子每次都不一样。修后改走每局重置的 _vfx_rng
func _seed_leak_case() -> void:
	var snow = _make_snow()
	var foe = _make_foe(20.0, 0.0, 0.0)
	main.balls = [snow, foe]
	var a: Array = _seed_battle(snow, foe)
	var b: Array = _seed_battle(snow, foe)   # 同一批实例再来一局
	var snow2 = _make_snow()
	var foe2 = _make_foe(20.0, 0.0, 0.0)
	main.balls = [snow2, foe2]
	var c: Array = _seed_battle(snow2, foe2)  # 全新实例
	_check(a == b, "复用实例同种子结果一致（%s vs %s）" % [str(a), str(b)])
	_check(a == c, "复用实例与全新实例同种子结果一致（%s vs %s）" % [str(a), str(c)])
	_check(float(a[1]) > 30.0 and float(a[3]) >= 1.5,
		"用例本身确实卷住了人并滚大（半径 %.2f · spin %.2f）" % [float(a[1]), float(a[3])])


# 固定剧本打一段：雪球在左往右滚、小球贴脸被吞 → 返回可比较的结果指纹
func _seed_battle(snow, foe) -> Array:
	_start()
	snow.travel_speed = 200.0
	snow.pos = Vector2(200, 400)
	snow.vel = Vector2(220, 0)
	snow.radius = 30.0
	foe.pos = Vector2(260, 400)
	foe.vel = Vector2.ZERO
	_tick(90)
	var spin: float = 0.0
	var off: Vector2 = Vector2.ZERO
	if not snow.held.is_empty():
		spin = float(snow.held[0].get("spin", 0.0))
		off = foe.capture_off
	return [snappedf(foe.hp, 0.0001), snappedf(snow.radius, 0.0001),
		snappedf(snow.rolled, 0.0001), snappedf(spin, 0.0001),
		snappedf(off.x, 0.0001), snappedf(off.y, 0.0001)]


# ② 卷更小的球 + ③ 滚满放开
func _swallow_case() -> void:
	var snow = _make_snow()
	snow.roll_dist = 420.0
	var foe = _make_foe(12.0, 150.0, 20.0)
	main.balls = [snow, foe]
	_start()
	snow.pos = Vector2(200, 400)
	snow.vel = Vector2(200, 0)
	foe.pos = Vector2(244, 400)
	foe.vel = Vector2(-150, 0)
	_tick(3)
	_check(foe.captured_by == snow, "更小的敌人被卷进雪球体内")
	_check(snow.held.size() == 1, "雪球身上挂着 1 个被卷的敌人")
	_check(not foe.skill_blocked(), "被卷不再封技（不是 silence，只是不许起新攻击）")
	_check(foe.vel == Vector2.ZERO, "被卷期间对方速度归零、不自己跑")
	var inside: bool = foe.pos.distance_to(snow.pos) < snow.radius - 3.0
	_check(inside and foe.pos.distance_to(snow.pos + foe.capture_off) < 0.01,
		"被卷的球被压在雪球体内（距 %.1f < 半径 %.1f）" % [foe.pos.distance_to(snow.pos), snow.radius])
	var snow_hp0: float = snow.hp
	var snow_x0: float = snow.pos.x
	_check(_near(snow.vel.length(), 200.0, 0.5), "卷了人雪球自己的速度不变（%.1f）" % snow.vel.length())

	# 直接调对方的接触回调：被卷期间也不许打出碰撞伤害
	foe.on_contact(snow)
	_check(_near(snow.hp, snow_hp0, 0.001), "被卷期间对方 on_contact 打不出伤害（hp=%.2f）" % snow.hp)

	# 等第一跳伤害（0.5s）
	_tick(32)   # 合计约 0.58s
	_check(snow.pos.x > snow_x0 + 50.0, "雪球带着人继续朝原方向滚（x %.1f → %.1f）" % [snow_x0, snow.pos.x])
	_check(foe.hp < 99.0 and foe.hp > 96.0,
		"被卷期间周期掉血、并按当前体积放大（foe.hp=%.2f，半径 %.1f → 倍率 %.2f）"
		% [foe.hp, snow.radius, snow.radius / 30.0])
	_check(_near(snow.hp, snow_hp0, 0.001), "期间雪球没吃到对方的碰撞伤害（hp=%.2f）" % snow.hp)
	_check(foe.captured_by == snow and snow.held.size() == 1, "0.58s 还没到放开路程，仍卷着")
	_check(snow.skill_cast >= 1, "卷人记了一次技能发动（cast=%d）" % snow.skill_cast)
	_check(snow.skill_hit >= 1, "磨到血记了技能命中（hit=%d）" % snow.skill_hit)

	# 等滚满 420px 放开（约 2.1s 总）
	var released := false
	var guard := 0
	while guard < 200 and not released:
		_tick()
		guard += 1
		if snow.held.is_empty():
			released = true
	_check(released, "滚满路程后放开了敌人（用了 %d 帧）" % guard)
	_check(foe.captured_by == null, "放开后对方不再挂 captured_by")
	_check(snow.radius <= 30.5, "放开的同时缩回初始体积（半径 %.2f）" % snow.radius)
	_check(not foe.skill_blocked(), "放开后对方技能解封（silence=%.2f）" % foe.silence_t)
	_check(foe.vel.length() > 1.0 and foe.vel.normalized().dot(Vector2.LEFT) > 0.9,
		"放开后沿被捕前的方向重新起步（vel=%s）" % str(foe.vel))
	# 放开后 0.6s 免疫期内不原地再吞
	var recaptured := false
	var r_before: float = snow.rolled
	var rad_before: float = snow.radius
	for _i in range(12):
		_tick()
		if foe.captured_by != null:
			recaptured = true
	_check(not recaptured, "刚放开的 0.6s 免疫期内不会被原地秒吞")
	_check(snow.rolled > r_before and snow.radius > rad_before,
		"放开后重新从小体积慢慢滚大（%.2f → %.2f）" % [rad_before, snow.radius])


# ②b 没碰到敌人：滚过 roll_dist 不缩回、一直变大无上限
func _unbounded_case() -> void:
	var snow = _make_snow()
	snow.travel_speed = 150.0
	snow.roll_dist = 300.0
	snow.radius_gain = 2.0
	var foe = _make_foe(60.0, 0.0)    # 摆在场上但不挡路
	main.balls = [snow, foe]
	_start()
	snow.pos = Vector2(200, 600)
	snow.vel = Vector2(150, 0)
	foe.pos = Vector2(400, 100)
	foe.vel = Vector2.ZERO
	_tick(144)   # 2.4s ≈ 360px，超过 roll_dist(300)
	_check(snow.held.is_empty() and foe.captured_by == null, "没碰到敌人，谁也没卷")
	_check(snow.rolled > 300.0, "滚过 roll_dist 后路程继续累加（rolled=%.1f）" % snow.rolled)
	var want: float = 30.0 * (1.0 + 2.0 * snow.rolled / 300.0)
	_check(_near(snow.radius, want, 0.3) and snow.radius > 90.1,
		"没碰到敌人：不缩回、半径继续长大无上限（%.1f，理论 %.1f）" % [snow.radius, want])


# ②c 已经滚到很大才吞到人：不能当场放；要卷着再滚满 roll_dist 才放开并缩回
func _late_capture_case() -> void:
	var snow = _make_snow()
	snow.travel_speed = 150.0
	snow.roll_dist = 300.0
	snow.radius_gain = 2.0
	var foe = _make_foe(12.0, 0.0)
	main.balls = [snow, foe]
	_start()
	snow.pos = Vector2(200, 600)
	snow.vel = Vector2(150, 0)
	foe.pos = Vector2(700, 100)
	foe.vel = Vector2.ZERO
	_tick(142)   # ≈ 355px，比 roll_dist 还大
	_check(snow.rolled > 300.0 and snow.radius > 100.0,
		"先空滚到超过 roll_dist（rolled=%.1f 半径=%.1f）" % [snow.rolled, snow.radius])
	foe.pos = snow.pos + Vector2(snow.radius + foe.radius + 2.0, 0.0)
	foe.vel = Vector2.ZERO
	_tick(3)
	_check(foe.captured_by == snow, "滚大之后碰到小球照样卷进来")
	_check(snow.hold_rolled < 12.0, "卷住的路程从吞进那一刻重新算（hold_rolled=%.1f）" % snow.hold_rolled)
	_tick(30)    # 0.5s ≈ 75px，还远不到 300
	_check(foe.captured_by == snow, "滚过 roll_dist 之后再吞到人：不会当场放开")
	var frames := 0
	while frames < 300 and foe.captured_by != null:
		_tick()
		frames += 1
	_check(foe.captured_by == null and frames > 60,
		"卷着人再滚满 roll_dist 才放开（又滚了 %d 帧 ≈ %.1f 秒）" % [frames, float(frames) / 60.0])
	_check(snow.radius <= 30.05 and snow.rolled <= 0.01,
		"放开时缩回初始体积、路程清零（半径 %.2f · rolled=%.2f）" % [snow.radius, snow.rolled])


# ④ 更大的敌人：只正常相撞
func _big_foe_case() -> void:
	var snow = _make_snow()
	var foe = _make_foe(60.0, 200.0, 10.0)
	main.balls = [snow, foe]
	_start()
	snow.pos = Vector2(330, 400)
	snow.vel = Vector2(200, 0)
	foe.pos = Vector2(450, 400)
	foe.vel = Vector2(-200, 0)
	var snow_hp0: float = snow.hp
	var foe_hp0: float = foe.hp
	_tick(20)
	_check(snow.held.is_empty() and foe.captured_by == null and snow.captured_by == null,
		"半径更大的敌人只正常相撞，谁也没卷谁")
	_check(snow.hp < snow_hp0 - 0.1, "正常相撞：雪球吃了对方接触伤害（%.2f → %.2f）" % [snow_hp0, snow.hp])
	_check(foe.hp < foe_hp0 - 0.1, "正常相撞：对方吃了雪球接触伤害（%.2f → %.2f）" % [foe_hp0, foe.hp])
	_check((snow.vel.x < 0.0 or foe.vel.x > 0.0), "正常相撞后双方弹开/改向")


# ④b 一样大：也走正常相撞
func _equal_foe_case() -> void:
	var snow = _make_snow()
	snow.radius_gain = 0.0
	var foe = _make_foe(30.0, 200.0, 4.0)
	main.balls = [snow, foe]
	_start()
	snow.pos = Vector2(330, 400)
	snow.vel = Vector2(200, 0)
	foe.pos = Vector2(420, 400)   # 间距 90 > 30+30
	foe.vel = Vector2(-200, 0)
	var foe_hp0: float = foe.hp
	_tick(20)
	_check(snow.held.is_empty() and foe.captured_by == null, "半径相等只正常相撞、不吞")
	_check(foe.hp < foe_hp0 - 0.1, "半径相等时撞上照常掉血（%.2f → %.2f）" % [foe_hp0, foe.hp])


# ⑤ 雪球死了：放开体内敌人
func _death_case() -> void:
	var snow = _make_snow()
	var foe = _make_foe(12.0, 150.0)
	main.balls = [snow, foe]
	_start()
	snow.pos = Vector2(200, 400)
	snow.vel = Vector2(200, 0)
	foe.pos = Vector2(244, 400)
	foe.vel = Vector2(-150, 0)
	_tick(3)
	_check(foe.captured_by == snow, "先卷住敌人")
	main.damage(snow, 9999.0)
	_check(not snow.alive, "雪球被打死")
	_check(foe.captured_by == null and snow.held.is_empty(), "雪球死亡当场放开体内敌人")
	_check(not foe.skill_blocked(), "放开后对方解封（silence=%.2f）" % foe.silence_t)
	_check(foe.vel.length() > 1.0, "放开后对方恢复移动（vel=%s）" % str(foe.vel))


# ⑥ 开新一局复位
func _reset_case() -> void:
	var snow = _make_snow()
	var foe = _make_foe(12.0, 150.0)
	main.balls = [snow, foe]
	_start()
	snow.pos = Vector2(200, 400)
	snow.vel = Vector2(200, 0)
	foe.pos = Vector2(244, 400)
	foe.vel = Vector2(-150, 0)
	_tick(40)
	_check(foe.captured_by == snow and snow.radius > 30.5, "先滚大并卷住人（半径 %.2f）" % snow.radius)
	_start()
	_check(snow.held.is_empty() and _near(snow.radius, snow.base_r, 0.001) and _near(snow.rolled, 0.0, 0.001),
		"开新一局：清空体内、半径滚回初始（%.2f）、路程清零" % snow.radius)
	_check(foe.captured_by == null, "开新一局：被卷的球也摘掉标记")
