extends SceneTree

# 钢铁侠球回归（2026-12-25）
#  ① 球库按「钢铁侠球」造得出、在球库名单里
#  ② 左右激光：左右各射一道、同一行两个敌人都挨打（贯穿不消失）、不同行不打到
#  ③ 浮游装置：攒够开火时间弹出 6 个、全锁同一目标、偏角各不相同、持续掉血、到点收回、能再来一轮
#  ④ 被雪球卷住：已射出的激光/已展开的装置照常打完，但不起新的
#  ⑤ 被禁技：当场收掉激光与装置，蓄能进度保留，解封后恢复
#
# 用法：
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_钢铁侠.gd"

const BASE := preload("res://ball_base.gd")
const DT := 1.0 / 60.0

# 被动穿透测试用靶子：可调免伤倍率 / 无敌 / 整份挡掉
class MultiFoe extends "res://ball_base.gd":
	var m := 1.0
	var imm := false
	var armor_block := false
	func damage_mult() -> float:
		return m
	func immune_now() -> bool:
		return imm or super.immune_now()
	func armor_absorb(_amount: float) -> float:
		return 0.0 if armor_block else _amount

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


func _start() -> void:
	main.next_seed = 12345
	main.start_battle()
	main.rec_on = false


func _make_iron() -> Variant:
	var b = main._make_ball_by_name("钢铁侠球")
	b.travel_speed = 0.0
	b.vel = Vector2.ZERO
	b.contact_damage = 0.0
	b.hp = 5000.0
	b.max_hp = 5000.0
	b._slots_override = []           # 回归不读标点文件，默认走旧均匀排布
	return b


# 测试用：把蓄力条②直接攒满（并冻结时间/命中蓄能），下一帧满足释放条件
func _arm_ult(iron, bar1 := 0.0) -> void:
	iron.charge_rate = 0.0
	iron.laser_hit_charge_min = 0.0
	iron.laser_hit_charge_max = 0.0
	iron._bar1 = bar1
	iron._bar2 = 1000.0


func _make_foe(rad: float, hp := 5000.0) -> Variant:
	var f = BASE.new()
	f.radius = rad
	f.hp = hp
	f.max_hp = hp
	f.travel_speed = 0.0
	f.vel = Vector2.ZERO
	f.mass = 10000.0
	f.contact_damage = 0.0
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

	var probe = main._make_ball_by_name("钢铁侠球")
	_check(probe != null and str(probe.display_name) == "钢铁侠球", "球库按「钢铁侠球」造得出球")
	_check(main._ball_pool_names().has("钢铁侠球"), "球库名单里有「钢铁侠球」")
	probe = null

	_laser_case()
	_drone_case()
	_slot_case()
	_multi_case()
	_turn_case()
	_charge_case()
	_lead_case()
	_jitter_case()
	_capture_case()
	_silence_case()
	_missile_case()
	_bar2_missile_case()
	_pierce_case()

	main.balls.clear()
	main.free()
	print("\n═══ 钢铁侠 %d/%d ═══" % [total - failed, total])
	quit(0 if failed == 0 else 1)


# ② 左右激光：出射点往前靠、左右分开、各自瞄准敌人；贯穿不消失
func _laser_case() -> void:
	var iron = _make_iron()
	iron.laser_interval = 0.5
	iron.laser_speed = 1600.0
	iron.laser_width = 16.0
	iron.laser_damage = 5.0
	iron.laser_forward = 0.55
	iron.laser_side = 0.90
	iron.laser_aim_jitter = 0.0      # 本用例只看精准瞄准
	iron.charge_rate = 0.0           # 本用例不攒蓄力条、不弹浮游装置
	iron.laser_hit_charge_min = 0.0
	iron.laser_hit_charge_max = 0.0
	var fa = _make_foe(30.0)         # 最近（前方偏上）
	var fb = _make_foe(30.0)         # 第二近（前方偏下）
	var fc = _make_foe(30.0)         # 最远（两条瞄准线都够不着）
	main.balls = [iron, fa, fb, fc]
	_start()
	iron.pos = Vector2(300, 400)
	iron.vel = Vector2.ZERO
	fa.pos = Vector2(560, 300)
	fb.pos = Vector2(560, 520)
	fc.pos = Vector2(700, 700)
	iron._fire_lasers()
	_check(iron._bolts.size() == 2, "左右各射出一道光弹（%d）" % iron._bolts.size())
	var bl: Dictionary = iron._bolts[0]
	var br: Dictionary = iron._bolts[1]
	_check(bl["pos"].x - iron.pos.x > iron.radius * 0.4 and br["pos"].x - iron.pos.x > iron.radius * 0.4,
		"两道激光出射点都往身前靠（Δx=%.1f / %.1f）" % [bl["pos"].x - iron.pos.x, br["pos"].x - iron.pos.x])
	var dy_l: float = bl["pos"].y - iron.pos.y
	var dy_r: float = br["pos"].y - iron.pos.y
	_check(dy_l * dy_r < 0.0 and absf(dy_l) > iron.radius * 0.5 and absf(dy_r) > iron.radius * 0.5,
		"左右两侧分开（Δy=%.1f / %.1f）" % [dy_l, dy_r])
	var want_l: Vector2 = (fa.pos - bl["pos"]).normalized()
	var want_r: Vector2 = (fb.pos - br["pos"]).normalized()
	_check((bl["dir"] as Vector2).dot(want_l) > 0.999, "左激光瞄准最近的敌人（dot=%.4f）" % (bl["dir"] as Vector2).dot(want_l))
	_check((br["dir"] as Vector2).dot(want_r) > 0.999, "右激光瞄准第二近的敌人（dot=%.4f）" % (br["dir"] as Vector2).dot(want_r))
	_tick(25)                        # ~0.42s，不触发第二轮自动齐射；光弹飞 ≈667px
	_check(_near(5000.0 - fa.hp, 5.0, 0.05) and _near(5000.0 - fb.hp, 5.0, 0.05),
		"被瞄准的两个敌人都挨打（掉 %.2f / %.2f）" % [5000.0 - fa.hp, 5000.0 - fb.hp])
	_check(_near(fc.hp, 5000.0, 0.001), "没落在瞄准线上的敌人不挨打（掉 %.2f）" % (5000.0 - fc.hp))
	_check(iron.skill_cast >= 2 and iron.skill_hit >= 2,
		"左右各记一次发起+命中（cast=%d hit=%d）" % [iron.skill_cast, iron.skill_hit])

	# 贯穿：同一瞄准线上前后两个敌人，光弹打完第一个继续飞把第二个也打了
	var iron2 = _make_iron()
	iron2.laser_speed = 1600.0
	iron2.laser_width = 16.0
	iron2.laser_damage = 5.0
	iron2.laser_forward = 0.55
	iron2.laser_side = 0.0
	iron2.laser_aim_jitter = 0.0
	iron2.charge_rate = 0.0
	iron2.laser_hit_charge_min = 0.0
	iron2.laser_hit_charge_max = 0.0
	var a = _make_foe(30.0)
	var b = _make_foe(30.0)
	main.balls = [iron2, a, b]
	_start()
	iron2.pos = Vector2(300, 400)
	iron2.vel = Vector2.ZERO
	a.pos = Vector2(520, 400)
	b.pos = Vector2(700, 400)
	iron2._fire_lasers()
	iron2._bolts = [iron2._bolts[0]]   # 只留左弹
	_tick(25)
	_check(_near(5000.0 - a.hp, 5.0, 0.05) and _near(5000.0 - b.hp, 5.0, 0.05),
		"激光贯穿不消失：同一条线上的后一个也挨打（掉 %.2f / %.2f）" % [5000.0 - a.hp, 5000.0 - b.hp])


# ③ 浮游装置：弹出 / 初速与弹簧停稳 / 锁定 / 偏角 / 收回 / 再来一轮
func _drone_case() -> void:
	var iron = _make_iron()
	iron.laser_damage = 0.0          # 只测装置
	iron.laser_interval = 0.2
	iron.drone_count = 6.0
	iron.drone_life = 3.0
	iron.drone_tick = 0.25
	iron.drone_damage = 2.0
	iron.drone_multi_bonus = 0.0
	iron.drone_spread_deg = 6.0
	iron.drone_beam_width = 10.0
	var foe = _make_foe(40.0, 5000.0)
	main.balls = [iron, foe]
	_start()
	_arm_ult(iron)                   # 蓄力条②满 1000 → 下一帧释放浮游射击
	iron.pos = Vector2(300, 400)
	iron.vel = Vector2.ZERO
	foe.pos = Vector2(700, 400)
	_tick(1)
	_check(iron._drones.size() == 6, "蓄力条②满 1000 → 释放浮游射击弹出 6 个（%d）" % iron._drones.size())
	_check(iron._drone_target == foe, "6 个装置锁定同一个目标")
	var offs := {}
	for dr in iron._drones:
		offs[snappedf(float(dr["off"]), 0.00001)] = true
	_check(offs.size() == 6, "每个装置的瞄准偏角各不相同（%d 种）" % offs.size())
	_check(iron.skill_cast >= 1, "部署一轮记一次技能发起（cast=%d）" % iron.skill_cast)
	# 刚弹出：全从身上（锚点）出发、带着朝槽位的初速度往外飞 → 不是瞬移到位
	var v_sum := 0.0
	var d_anchor := 0.0
	var anchor_now: Vector2 = iron._anchor_pos()
	for dr in iron._drones:
		v_sum += (dr["vel"] as Vector2).length()
		d_anchor = maxf(d_anchor, (dr["pos"] as Vector2).distance_to(anchor_now))
	_check(v_sum > 0.0 and d_anchor < iron.radius,
		"刚弹出：6 个都在身上带初速射出（合速 %.0f，离身最大 %.1f）" % [v_sum, d_anchor])
	# 飞行途中：位置在推进、速度在变（弹簧加速/减速过）→ 有加速度感
	var p0: Vector2 = iron._drones[0]["pos"]
	var v0: float = (iron._drones[0]["vel"] as Vector2).length()
	_tick(4)
	var p1: Vector2 = iron._drones[0]["pos"]
	var v1: float = (iron._drones[0]["vel"] as Vector2).length()
	_check(p1.distance_to(p0) > 1.0 and absf(v1 - v0) > 1.0,
		"弹出过程在加速/减速（位移 %.1f，速度 %.0f → %.0f）" % [p1.distance_to(p0), v0, v1])
	# 1 秒内（兜底超时 0.9s 前必 lock）全部停稳
	var gw := 0
	var locked := 0
	while gw < 70:
		_tick(1)
		gw += 1
		locked = 0
		for dr in iron._drones:
			if dr["state"] == "lock":
				locked += 1
		if locked == 6:
			break
	_check(locked == 6, "弹簧弹出后在 1 秒内全部停稳 lock（%d/6）" % locked)
	# 停留 3 秒后收回消失
	var t_empty := 0
	while not iron._drones.is_empty() and t_empty < 400:
		_tick(1)
		t_empty += 1
	_check(iron._drones.is_empty(), "停留时间到 → 浮游装置收回消失")
	_check(iron._drone_target == null, "收回后目标清空")
	_check(_near(iron._bar1, 0.0, 0.001) and _near(iron._bar2, 0.0, 0.001),
		"释放时两条蓄力条已归零（b1=%.2f b2=%.2f）" % [iron._bar1, iron._bar2])
	# 再攒满一轮 → 再弹 6 个
	_arm_ult(iron)
	_tick(1)
	_check(iron._drones.size() == 6, "重新蓄满后再弹出 6 个（%d）" % iron._drones.size())


# ③b 标点槽位：装置停在标出的相对位置，且整张布局随朝向旋转到行进方向后方
func _slot_case() -> void:
	# 手标数据（跟 _工具/浮游装置标点.txt 同形：球正向朝下时画在身后，y ≤ 0 的半弧）
	var slots: Array = [
		Vector2(-2.0, 0.0), Vector2(-2.5, -1.3), Vector2(-0.95, -1.95),
		Vector2(0.95, -1.95), Vector2(2.5, -1.3), Vector2(2.0, 0.0),
	]
	var iron = _make_iron()
	iron._slots_override = slots
	iron.laser_damage = 0.0
	iron.drone_life = 4.0
	iron.drone_tick = 0.5
	iron.drone_damage = 0.0
	var foe = _make_foe(40.0, 1000.0)
	main.balls = [iron, foe]
	_start()
	_arm_ult(iron)
	iron.pos = Vector2(300, 400)
	iron.vel = Vector2.ZERO
	foe.pos = Vector2(700, 400)
	_tick(1)                         # 释放条件满足 → 当帧弹出
	_check(iron._drones.size() == 6, "标点模式也弹出 6 个装置（%d）" % iron._drones.size())
	var all_lock := false
	var wing := 0
	while wing < 80 and not all_lock:
		_tick(1)
		wing += 1
		all_lock = true
		for dr in iron._drones:
			if dr["state"] != "lock":
				all_lock = false
				break
	_check(all_lock, "标点槽位：弹簧弹出后在兜底时间内全部停稳（%d 帧）" % wing)
	var rot: float = iron._front.angle() - PI * 0.5
	var ok := true
	for k in mini(6, iron._drones.size()):
		var dr: Dictionary = iron._drones[k]
		var want: Vector2 = iron.pos + (slots[k] as Vector2).rotated(rot) * iron.radius
		var got: Vector2 = dr["pos"]
		if got.distance_to(want) > 0.6:
			ok = false
			print("  [slot %d] got=%s want=%s" % [k, str(got), str(want)])
	_check(ok, "浮游装置停在标出的槽位上（布局按朝向旋转，相对球心 × 半径）")
	# 旋转方向：标点里画在身后（y<0）的槽位，实战里必须落在当前行进方向的后方
	var behind_ok := true
	for k in mini(6, iron._drones.size()):
		if (slots[k] as Vector2).y < -0.01:
			var rel: Vector2 = (iron._drones[k]["pos"] as Vector2) - iron.pos
			if rel.dot(-iron._front) <= 0.0:
				behind_ok = false
				print("  [slot %d] not behind: rel=%s front=%s" % [k, str(rel), str(iron._front)])
	_check(behind_ok, "槽位随朝向旋转：标在身后的槽位落在行进方向的后方")
	# 换个朝向（球朝上）→ 同一个槽位转到球的正下方（正后方）
	iron._front = Vector2(0.0, -1.0)
	var dr_mid: Dictionary = iron._drones[2]
	var sd: Vector2 = iron._slot_target(dr_mid) - iron.pos
	_check(sd.y > iron.radius and sd.dot(-iron._front) > iron.radius,
		"球朝上时槽位转到球的正后方（Δ=%s，dot(后)=%.1f）" % [str(sd), sd.dot(-iron._front)])
	iron._front = Vector2.RIGHT


# ③c 浮游光束：贯穿整行 + 每个装置单独结算 + 同时命中越多每下越痛
func _make_beam_iron(count: float, slots_arr: Array) -> Variant:
	var iron = _make_iron()
	iron._slots_override = slots_arr
	iron.laser_damage = 0.0
	iron.charge_rate = 0.0
	iron.laser_hit_charge_min = 0.0
	iron.laser_hit_charge_max = 0.0
	iron.drone_count = count
	iron.drone_life = 4.0
	iron.drone_tick = 1.0            # 跳间隔拉长：lock 完成前不会开火，第 1 跳落在部署后 1.0s
	iron.drone_damage = 2.0
	iron.drone_multi_bonus = 0.5
	iron.drone_spread_deg = 0.0
	iron.drone_beam_width = 10.0
	return iron


func _wait_deploy_locked(iron) -> bool:
	var gw := 0
	while gw < 150:
		_tick(1)
		gw += 1
		if iron._drones.size() == int(round(iron.drone_count)):
			var lk := 0
			for dr in iron._drones:
				if dr["state"] == "lock":
					lk += 1
			if lk == iron._drones.size():
				return true
	return false


func _multi_case() -> void:
	# —— 6 装置同时命中同一目标：每装置每跳 2.0×(1+0.5×5)=7.0，一跳合计 42（不叠乘只会是 12）
	var iron = _make_beam_iron(6.0, [])
	var foe = _make_foe(40.0, 5000.0)
	main.balls = [iron, foe]
	_start()
	_arm_ult(iron)
	iron.pos = Vector2(300, 400)
	iron.vel = Vector2.ZERO
	foe.pos = Vector2(800, 400)
	_check(_wait_deploy_locked(iron), "六装置场景：6 个装置已停稳锁定")
	var hp0: float = foe.hp
	var gw := 0
	while foe.hp >= hp0 - 0.001 and gw < 120:
		_tick(1)
		gw += 1
	var drop6: float = hp0 - foe.hp
	_check(_near(drop6, 42.0, 0.02), "6 装置同跳命中：每装置 2.0×(1+0.5×5)=7.0，共 6 下 42（掉 %.2f）" % drop6)

	# —— 2 装置同时命中：每装置 2.0×(1+0.5×1)=3.0，两下 6
	var iron2 = _make_beam_iron(2.0, [Vector2(0.0, -2.0), Vector2(-2.0, 0.0)])
	var foe2 = _make_foe(40.0, 5000.0)
	main.balls = [iron2, foe2]
	_start()
	_arm_ult(iron2)
	iron2.pos = Vector2(300, 400)
	iron2.vel = Vector2.ZERO
	foe2.pos = Vector2(800, 400)
	_check(_wait_deploy_locked(iron2), "两装置场景：2 个装置已停稳锁定")
	var hp2: float = foe2.hp
	var gw2 := 0
	while foe2.hp >= hp2 - 0.001 and gw2 < 120:
		_tick(1)
		gw2 += 1
	var drop2: float = hp2 - foe2.hp
	_check(_near(drop2, 6.0, 0.02), "2 装置同跳命中：每装置 2.0×(1+0.5×1)=3.0，共 2 下 6（掉 %.2f）" % drop2)

	# —— 单装置光束贯穿整行：线上前后两个敌人各挨 2.0，偏出光束线的不挨
	var iron3 = _make_beam_iron(1.0, [Vector2(0.0, -2.0)])   # 该槽位旋转后正好在球正后方 → 光束水平向右
	var a = _make_foe(40.0, 5000.0)
	var b = _make_foe(40.0, 5000.0)
	var c = _make_foe(40.0, 5000.0)
	main.balls = [iron3, a, b, c]
	_start()
	_arm_ult(iron3)
	iron3.pos = Vector2(300, 400)
	iron3.vel = Vector2.ZERO
	a.pos = Vector2(600, 400)        # 最近 → 锁定目标
	b.pos = Vector2(800, 400)        # 同在一条水平光束线上（A 后方）
	c.pos = Vector2(600, 520)        # 偏出光束线 120px（> 半径 40 + 半宽 10）
	_check(_wait_deploy_locked(iron3), "贯穿场景：单装置已停稳锁定")
	var hpa0: float = a.hp
	var gw3 := 0
	while a.hp >= hpa0 - 0.001 and gw3 < 120:
		_tick(1)
		gw3 += 1
	_check(_near(5000.0 - a.hp, 2.0, 0.02) and _near(5000.0 - b.hp, 2.0, 0.02),
		"浮游光束贯穿整行：线上前后两个都挨打（掉 %.2f / %.2f）" % [5000.0 - a.hp, 5000.0 - b.hp])
	_check(_near(5000.0 - c.hp, 0.0, 0.001), "偏出光束线的敌人不挨打（掉 %.2f）" % (5000.0 - c.hp))
	_check(iron3.skill_hit == 1, "一轮浮游装置只记 1 次命中（hit=%d）" % iron3.skill_hit)

# ③d 掉头/转向：装置平滑飞回新槽位（不瞬移）+ 瞄准方向限速转（不瞬间摆头）
func _turn_case() -> void:
	var slots: Array = [
		Vector2(-2.0, 0.0), Vector2(-2.5, -1.3), Vector2(-0.95, -1.95),
		Vector2(0.95, -1.95), Vector2(2.5, -1.3), Vector2(2.0, 0.0),
	]
	var iron = _make_iron()
	iron._slots_override = slots
	iron.laser_damage = 0.0
	iron.drone_life = 10.0
	iron.drone_tick = 1.0
	iron.drone_damage = 0.0
	iron.drone_spread_deg = 0.0
	var foe = _make_foe(40.0, 5000.0)
	main.balls = [iron, foe]
	_start()
	_arm_ult(iron)
	iron.pos = Vector2(300, 400)
	iron.vel = Vector2.ZERO
	foe.pos = Vector2(800, 400)
	_check(_wait_deploy_locked(iron), "掉头场景：6 个装置已停稳")
	var before: Array = []
	for dr in iron._drones:
		before.append(dr["pos"])
	# 掉头：朝向右 → 朝向左（槽位整张翻到对面）
	iron._front = Vector2.LEFT
	_tick(1)
	var max_jump := 0.0
	var min_gap := 1e9
	for k in iron._drones.size():
		var pos_now: Vector2 = iron._drones[k]["pos"]
		max_jump = maxf(max_jump, pos_now.distance_to(before[k]))
		var slot_now: Vector2 = iron._slot_target(iron._drones[k])
		min_gap = minf(min_gap, pos_now.distance_to(slot_now))
	_check(max_jump < iron.radius * 0.5, "掉头第一帧装置不瞬移（最大位移 %.1f px）" % max_jump)
	_check(min_gap > iron.radius * 0.5, "掉头第一帧装置还在飞向新槽位（最近离新槽位 %.1f px）" % min_gap)
	# 1 秒内应全部飞到新槽位
	var gw := 0
	var arrived := false
	while gw < 55 and not arrived:
		_tick(1)
		gw += 1
		arrived = true
		for dr in iron._drones:
			if (dr["pos"] as Vector2).distance_to(iron._slot_target(dr)) > 0.6:
				arrived = false
				break
	_check(arrived, "掉头后 1 秒内平滑归位（%d 帧）" % gw)

	# —— 瞄准方向平滑：把目标挪到装置侧面，光束应缓缓扫过去而不是一帧摆头
	var ang0: Array = []
	for dr in iron._drones:
		ang0.append((dr["aim"] as Vector2).angle())
	foe.pos = Vector2(300, 100)
	_tick(1)
	var max_turn := 0.0
	for k in iron._drones.size():
		var d: float = absf(angle_difference(ang0[k], (iron._drones[k]["aim"] as Vector2).angle()))
		max_turn = maxf(max_turn, d)
	_check(max_turn <= 4.5 / 60.0 + 0.0002 and max_turn > 0.001,
		"目标挪位后瞄准方向单帧最多转 %.3f rad（实测 %.3f）" % [4.5 / 60.0, max_turn])
	var gw2 := 0
	var aimed := false
	while gw2 < 90 and not aimed:
		_tick(1)
		gw2 += 1
		aimed = true
		for dr in iron._drones:
			var to_t: Vector2 = foe.pos - (dr["pos"] as Vector2)
			var want: float = to_t.normalized().angle()
			if absf(angle_difference((dr["aim"] as Vector2).angle(), want)) > 0.02:
				aimed = false
				break
	_check(aimed, "瞄准方向限速转过去，1.5s 内全部对准新位置（%d 帧）" % gw2)
	# —— 球平移（不转向）：装置直接搭车跟住，不被甩在后面
	iron.pos = Vector2(340, 400)
	_tick(1)
	var lag := 0.0
	for dr in iron._drones:
		lag = maxf(lag, (dr["pos"] as Vector2).distance_to(iron._slot_target(dr)))
	_check(lag < 3.0, "球平移时装置直接跟随（最大滞后 %.2f px）" % lag)


# ③e 两条蓄力条：时间蓄能（0→100 正常速、100→200 半速、200 停）+ 溢出×10 转第二条
func _charge_case() -> void:
	var iron = _make_iron()
	iron.team = 1
	iron.charge_rate = 100.0
	iron.laser_interval = 999.0      # 本用例不放激光
	iron.laser_damage = 0.0
	var ally = _make_foe(40.0, 5000.0)
	ally.team = 1                    # 同队 → 不算敌人：蓄力条②满 1000 也不触发释放（不干扰读数）
	main.balls = [iron, ally]
	_start()
	iron.pos = Vector2(300, 400)
	iron.vel = Vector2.ZERO
	_check(_near(iron._bar1, 0.0, 0.001) and _near(iron._bar2, 0.0, 0.001), "开局两条蓄力条都是 0")
	_tick(30)                        # 0.5s → 50
	_check(_near(iron._bar1, 50.0, 0.6) and _near(iron._bar2, 0.0, 0.001),
		"一阶段：0→100 按设定速度攒（0.5s 后 b1=%.2f b2=%.2f）" % [iron._bar1, iron._bar2])
	_tick(29)                        # 接近 100（还差一点）
	_check(iron._bar1 < 100.0, "未满 100 还没进速射（b1=%.2f）" % iron._bar1)
	var gw0 := 0
	while iron._bar1 < 100.0 and gw0 < 30:
		_tick(1)
		gw0 += 1
	_check(iron._bar1 >= 100.0, "蓄力条①到 100（b1=%.2f）" % iron._bar1)
	_check(iron._shake_t > 0.0, "到 100 时触发球震动（剩余 %.2f s）" % iron._shake_t)
	var sh_len := 0.0
	for _i in 4:
		sh_len = maxf(sh_len, iron.body_draw_offset().length())
	_check(sh_len > 0.5 and iron.vel == Vector2.ZERO,
		"震动只偏绘制（最大偏移 %.1f px），球位置不动" % sh_len)
	_check(_near(iron._fire_rate_mult(), 0.5, 0.005), "到 100 进入速射模式：攻速 ×2（攻击间隔 ×%.2f）" % iron._fire_rate_mult())
	var b1_at100: float = iron._bar1
	_tick(30)                        # 0.5s 半速（charge_rate×0.5 = 50/s）→ +25
	_check(_near(iron._bar1, b1_at100 + 25.0, 1.0), "二段半速：100 后 0.5s 涨 ~25（b1=%.2f）" % iron._bar1)
	_check(_near(iron._fire_rate_mult(), 0.75, 0.02), "速射攻速随蓄力衰减中（攻击间隔 ×%.2f）" % iron._fire_rate_mult())
	_check(_near(iron._bar2, 0.0, 0.001), "蓄力条① 不给蓄力条②攒条（b2=%.2f）" % iron._bar2)
	_tick(30)                        # 再 0.5s → 150 封顶
	_check(_near(iron._bar1, 150.0, 0.01), "蓄力条①上限 150 封顶（b1=%.2f）" % iron._bar1)
	_check(_near(iron._fire_rate_mult(), 1.0, 0.001), "到 150 攻速回归原本射速（攻击间隔 ×%.2f）" % iron._fire_rate_mult())
	_tick(60)                        # 再 1s，两条都不动
	_check(_near(iron._bar1, 150.0, 0.01) and _near(iron._bar2, 0.0, 0.001),
		"到顶后停止蓄能且不转条②（b1=%.2f b2=%.2f）" % [iron._bar1, iron._bar2])
	_check(iron._drones.is_empty(), "没目标时不释放浮游射击（蓄满也等着）")

	# 速射实测：b1=100 时激光发射频率翻倍（interval 0.5 → 0.25）
	var iron5 = _make_iron()
	iron5.laser_interval = 0.5
	iron5.laser_damage = 0.0
	iron5.charge_rate = 0.0
	iron5.laser_hit_charge_min = 0.0
	iron5.laser_hit_charge_max = 0.0
	main.balls = [iron5, _make_foe(40.0, 5000.0)]
	_start()
	iron5.pos = Vector2(300, 400)
	iron5.vel = Vector2.ZERO
	var cast_p0: int = iron5.skill_cast
	_tick(300)                       # 5s 普通射速（0.5s 一轮）
	var cast_normal: int = iron5.skill_cast - cast_p0
	iron5._bar1 = 100.0              # 速射：间隔 0.25s
	iron5._laser_t = 0.0
	var cast_r0: int = iron5.skill_cast
	_tick(300)
	var cast_rapid: int = iron5.skill_cast - cast_r0
	_check(cast_rapid >= cast_normal * 1.9 and cast_rapid <= cast_normal * 2.1 + 2,
		"速射模式攻速翻倍：5s 内激光 %d 轮 → %d 轮（每轮 2 发）" % [cast_normal / 2, cast_rapid / 2])

	# 倍率：蓄力条① 0→100 的进度决定浮游伤害倍率（100 = ×2.0；50 = ×1.5）
	var iron2 = _make_beam_iron(1.0, [Vector2(0.0, -2.0)])
	var foe = _make_foe(40.0, 5000.0)
	main.balls = [iron2, foe]
	_start()
	_arm_ult(iron2, 100.0)           # 释放瞬间 b1=100 → 倍率 ×2.0
	iron2.pos = Vector2(300, 400)
	iron2.vel = Vector2.ZERO
	foe.pos = Vector2(600, 400)
	_check(_wait_deploy_locked(iron2), "倍率场景：装置已停稳锁定")
	_check(_near(iron2._drone_dmg_scale, 2.0, 0.001), "释放时 b1=100 → 整轮伤害 ×2.0（实测 %.2f）" % iron2._drone_dmg_scale)
	var hp0: float = foe.hp
	var gw := 0
	while foe.hp >= hp0 - 0.001 and gw < 120:
		_tick(1)
		gw += 1
	_check(_near(hp0 - foe.hp, 4.0, 0.05), "1 装置每跳 2.0 × 2.0 = 4.0（掉 %.2f）" % (hp0 - foe.hp))

	var iron3 = _make_beam_iron(1.0, [Vector2(0.0, -2.0)])
	var foe3 = _make_foe(40.0, 5000.0)
	main.balls = [iron3, foe3]
	_start()
	_arm_ult(iron3, 50.0)            # b1=50 → 倍率 ×1.5
	iron3.pos = Vector2(300, 400)
	iron3.vel = Vector2.ZERO
	foe3.pos = Vector2(600, 400)
	_check(_wait_deploy_locked(iron3), "倍率场景 2：装置已停稳锁定")
	var hp3: float = foe3.hp
	var gw3 := 0
	while foe3.hp >= hp3 - 0.001 and gw3 < 120:
		_tick(1)
		gw3 += 1
	_check(_near(hp3 - foe3.hp, 3.0, 0.05), "b1=50 → 1 装置每跳 2.0 × 1.5 = 3.0（掉 %.2f）" % (hp3 - foe3.hp))

	# 左右激光命中攒蓄力条②：左右各命中一次各算一份
	var iron4 = _make_iron()
	iron4.laser_interval = 0.5
	iron4.laser_damage = 0.0         # 不看伤害，只看命中攒条
	iron4.laser_speed = 1600.0
	iron4.laser_lead = 0.0
	iron4.laser_aim_jitter = 0.0     # 本用例要稳中
	iron4.charge_rate = 0.0
	iron4.laser_hit_charge_min = 25.0
	iron4.laser_hit_charge_max = 25.0
	var foe4 = _make_foe(40.0, 5000.0)
	main.balls = [iron4, foe4]
	_start()
	iron4.pos = Vector2(300, 400)
	iron4.vel = Vector2.ZERO
	foe4.pos = Vector2(700, 400)
	iron4._fire_lasers()             # 只有 1 个敌人 → 左右两颗都瞄它
	_tick(25)
	_check(_near(iron4._bar2, 50.0, 0.01), "左右激光各命中一次各攒一份（b2=%.2f，期望 25×2=50）" % iron4._bar2)
	# 浮动蓄能：每次命中在 [下限, 上限] 之间随机取
	iron4.laser_hit_charge_min = 10.0
	iron4.laser_hit_charge_max = 30.0
	var rlo: float = 1e9
	var rhi: float = -1e9
	for _k in 200:
		var rv: float = iron4._roll_hit_charge()
		rlo = minf(rlo, rv)
		rhi = maxf(rhi, rv)
	_check(rlo >= 10.0 and rhi <= 30.0, "浮动蓄能落在 [下限,上限] 内（实测 %.2f ~ %.2f）" % [rlo, rhi])
	_check(rhi - rlo > 5.0, "浮动蓄能确实是随机的（200 次极差 %.2f）" % (rhi - rlo))
	# 抽奖分布：峰值 30 最常出，两边递减（三角分布）
	iron4.laser_hit_charge_min = 0.0
	iron4.laser_hit_charge_max = 60.0
	iron4.laser_hit_charge_peak = 30.0
	var sum_v: float = 0.0
	var n_mid: int = 0
	var n_low: int = 0
	var n_high: int = 0
	for _k2 in 3000:
		var v2: float = iron4._roll_hit_charge()
		sum_v += v2
		if v2 >= 24.0 and v2 <= 36.0:
			n_mid += 1
		elif v2 < 12.0:
			n_low += 1
		elif v2 > 48.0:
			n_high += 1
	var mean_v: float = sum_v / 3000.0
	_check(absf(mean_v - 30.0) < 1.2, "抽奖峰值 30：3000 次均值 %.2f ≈ 30" % mean_v)
	_check(n_mid > n_low * 3 and n_mid > n_high * 3, "抽奖集中在峰值附近（近峰 %d · 低尾 %d · 高尾 %d）" % [n_mid, n_low, n_high])
	_check(absf(n_low - n_high) <= 90, "抽奖两边大致对称（低尾 %d / 高尾 %d）" % [n_low, n_high])
	iron4.laser_hit_charge_min = 25.0
	iron4.laser_hit_charge_max = 25.0


# ③f 激光预判瞄准（女皇同款提前量）：按目标速度 × 飞行时间瞄未来位置；强度 0 = 只看当前位置
func _lead_case() -> void:
	var iron = _make_iron()
	iron.charge_rate = 0.0
	iron.laser_hit_charge_min = 0.0
	iron.laser_hit_charge_max = 0.0
	iron.laser_speed = 1000.0
	iron.laser_lead = 1.0
	iron.laser_aim_jitter = 0.0      # 本用例只看预判
	iron.laser_forward = 0.0
	iron.laser_side = 0.0
	var foe = _make_foe(30.0, 5000.0)
	main.balls = [iron, foe]
	_start()
	iron.pos = Vector2(300, 400)
	iron.vel = Vector2.ZERO
	foe.pos = Vector2(800, 400)
	foe.vel = Vector2(0, 400)        # 垂直横穿
	iron._fire_lasers()
	var bl: Dictionary = iron._bolts[0]
	var mz: Vector2 = bl["pos"]
	# 与实现同口径：按光弹飞到目标的时刻迭代两次算出预判点
	var pp: Vector2 = foe.pos
	for _i in 2:
		var t_arr: float = (pp - mz).length() / iron.laser_speed
		pp = foe.pos + foe.vel * (t_arr * 1.0)
	var want: Vector2 = (pp - mz).normalized()
	var aim_now: Vector2 = (foe.pos - mz).normalized()
	_check((bl["dir"] as Vector2).dot(want) > 0.9999,
		"激光朝提前量瞄：打到目标将要去的位置（dot=%.4f）" % (bl["dir"] as Vector2).dot(want))
	_check((bl["dir"] as Vector2).dot(aim_now) < 0.99,
		"不是直瞄目标当前位置（dot=%.4f）" % (bl["dir"] as Vector2).dot(aim_now))
	# 预判强度 0 → 退回只看当前位置
	iron.laser_lead = 0.0
	iron._bolts.clear()
	iron._fire_lasers()
	var bl0: Dictionary = iron._bolts[0]
	_check((bl0["dir"] as Vector2).dot(aim_now) > 0.9999,
		"预判强度 0 → 只看目标当前位置（dot=%.4f）" % (bl0["dir"] as Vector2).dot(aim_now))


# ③g 索敌随机偏移（女皇同款）：0 = 必中正中；> 0 时瞄准点沿横排方向随机平移（按判定半宽计）
func _jitter_case() -> void:
	var iron = _make_iron()
	iron.charge_rate = 0.0
	iron.laser_hit_charge_min = 0.0
	iron.laser_hit_charge_max = 0.0
	iron.laser_speed = 1000.0
	iron.laser_lead = 0.0
	iron.laser_forward = 0.0
	iron.laser_side = 0.0
	var foe = _make_foe(40.0, 5000.0)
	main.balls = [iron, foe]
	_start()
	iron.pos = Vector2(300, 400)
	iron.vel = Vector2.ZERO
	foe.pos = Vector2(800, 400)
	var mz: Vector2 = iron._laser_muzzle(-1.0)
	var want: Vector2 = (foe.pos - mz).normalized()
	var half_w: float = iron.laser_width + foe.hit_radius()
	# 偏移 = 0 → 必中正中
	iron.laser_aim_jitter = 0.0
	iron._fire_lasers()
	var d0: Vector2 = iron._bolts[0]["dir"]
	_check((d0 as Vector2).dot(want) > 0.9999, "索敌随机偏移 = 0 → 必中正中（dot=%.4f）" % (d0 as Vector2).dot(want))
	# 偏移 = 2 → 连续开火方向有随机偏移，且单次偏移量不超过 2 × 判定半宽
	iron.laser_aim_jitter = 2.0
	var max_off := 0.0
	var ok_range := true
	for i in 8:
		iron._bolts.clear()
		iron._fire_lasers()
		var d: Vector2 = iron._bolts[0]["dir"]
		var ang: float = absf(angle_difference(d.angle(), want.angle()))
		max_off = maxf(max_off, ang)
		var perp: float = absf((foe.pos - mz).cross(d))
		if perp > 2.0 * half_w + 0.5:
			ok_range = false
	_check(max_off > 0.01, "偏移 = 2 时连续开火方向有随机偏移（最大偏 %.3f rad）" % max_off)
	_check(ok_range, "单次偏移量不超过 偏移值 × 判定半宽（%.1f px）" % (2.0 * half_w))


# ④ 被雪球卷住：在途的照常跑完，不起新的
func _capture_case() -> void:
	var iron = _make_iron()
	iron.team = 1
	iron.laser_interval = 0.2
	iron.laser_speed = 1200.0
	iron.laser_damage = 2.0
	iron.drone_count = 6.0
	iron.drone_life = 3.0
	iron.drone_tick = 0.2
	iron.drone_damage = 1.0
	iron.drone_spread_deg = 3.0
	var cap = _make_foe(90.0)
	cap.team = 1                     # 同队：不是敌人，不抢锁定目标
	var foe = _make_foe(40.0, 1000.0)
	main.balls = [iron, cap, foe]
	_start()
	_arm_ult(iron)
	iron.pos = Vector2(300, 400)
	iron.vel = Vector2.ZERO
	cap.pos = Vector2(300, 400)
	cap.vel = Vector2.ZERO
	foe.pos = Vector2(650, 400)
	_check(_wait_deploy_locked(iron), "被卷前浮游装置已展开并停稳（%d）" % iron._drones.size())
	var cast0: int = iron.skill_cast
	var foe_hp0: float = foe.hp
	iron.captured_by = cap
	iron.capture_off = Vector2.ZERO
	_tick(40)                        # 被卷期间 ~0.67s
	_check(iron.skill_cast == cast0, "被卷期间不再起新技能（cast=%d）" % iron.skill_cast)
	_check(foe.hp < foe_hp0 - 5.0, "被卷期间已展开的装置照常持续掉血（掉 %.1f）" % (foe_hp0 - foe.hp))
	iron.captured_by = null
	iron.capture_off = Vector2.ZERO
	foe_hp0 = foe.hp
	_tick(30)
	_check(iron.skill_cast > cast0, "放开后恢复起新技能（cast=%d → %d）" % [cast0, iron.skill_cast])


# ⑤ 禁技：收招 + 蓄能进度保留
func _silence_case() -> void:
	var iron = _make_iron()
	iron.laser_interval = 0.2
	iron.laser_damage = 1.0
	iron.charge_rate = 20.0
	iron.drone_count = 6.0
	var foe = _make_foe(40.0, 1000.0)
	main.balls = [iron, foe]
	_start()
	iron.pos = Vector2(300, 400)
	iron.vel = Vector2.ZERO
	foe.pos = Vector2(700, 400)
	_tick(20)                        # 已经射出过激光、蓄能也攒了一点
	_check(not iron._bolts.is_empty() or iron.skill_cast > 0, "封技前已经在放激光")
	var charge0: float = iron._bar1
	var cast0: int = iron.skill_cast
	iron.silence(0.5)
	_check(iron._bolts.is_empty(), "被禁技当场收掉在飞的激光")
	_check(iron._drones.is_empty(), "被禁技当场收掉浮游装置")
	_tick(20)                        # 还在封技中（0.33s）
	_check(iron.skill_cast == cast0, "禁技期间不再起新技能（cast=%d）" % iron.skill_cast)
	_check(_near(iron._bar1, charge0, 0.001), "禁技期间蓄能进度原地冻结（%.3f vs %.3f）" % [iron._bar1, charge0])
	_tick(25)                        # 解封后再跑一会
	_check(iron.skill_cast > cast0, "解封后恢复发射（cast=%d → %d）" % [cast0, iron.skill_cast])
	_check(iron._bar1 > charge0, "解封后蓄能接着攒（%.3f → %.3f）" % [charge0, iron._bar1])


# ⑥ 追踪导弹：蓄力条① 跨 100 从背后甩出；蛇形跟踪；命中范围爆炸
func _missile_case() -> void:
	var iron = _make_iron()
	_check(_near(iron.missile_count, 5.0, 0.001) and iron.missile_interval > 0.0,
		"默认一次连发 5 枚、带连发间隔（%.2f 秒）" % iron.missile_interval)
	iron.laser_interval = 999.0
	iron.laser_hit_charge_min = 0.0
	iron.laser_hit_charge_max = 0.0
	iron.charge_rate = 30.0
	iron.missile_count = 2.0
	iron.missile_interval = 0.12
	iron.missile_damage = 6.0
	iron.missile_blast_radius = 90.0
	iron.missile_speed = 520.0
	iron.missile_life = 4.0
	var fa = _make_foe(40.0)
	var fb = _make_foe(40.0)
	var fc = _make_foe(40.0)
	main.balls = [iron, fa, fb, fc]
	_start()
	iron.pos = Vector2(400, 400)
	iron.vel = Vector2.ZERO
	iron._front = Vector2.RIGHT
	iron._vis_front = Vector2.RIGHT
	fa.pos = Vector2(900, 400)
	fb.pos = Vector2(900, 470)
	fc.pos = Vector2(200, 800)
	# 不到 100 不发
	iron._bar1 = 60.0
	_tick(10)
	_check(iron._missiles.is_empty(), "蓄力条① 没到 100 不发射导弹（b1=%.1f）" % iron._bar1)
	# 跨过 100：先甩第 1 枚，其余按间隔一枚一枚跟上（不同时发）
	iron._bar1 = 99.9
	_tick(1)
	_check(iron._missiles.size() == 1 and iron._missile_pending == 1,
		"到 100 先甩第 1 枚、第 2 枚排着队（在场 %d，待发 %d）" % [iron._missiles.size(), iron._missile_pending])
	_tick(9)                         # 再过 0.15s > 间隔 0.12s
	_check(iron._missiles.size() == 2 and iron._missile_pending == 0,
		"间隔后才发第 2 枚（在场 %d，待发 %d）" % [iron._missiles.size(), iron._missile_pending])
	var back_ok: bool = true
	for m in iron._missiles:
		if (m["pos"] as Vector2).x >= iron.pos.x:
			back_ok = false
	_check(back_ok, "导弹从背后（-朝向）喷出")
	# 单枚：背对目标起飞 → 转过弯来蛇形追上去炸中
	iron._missiles.clear()
	iron.charge_rate = 0.0
	iron.pos = Vector2(400, 400)
	iron._front = Vector2.RIGHT
	iron._vis_front = Vector2.RIGHT
	fa.pos = Vector2(900, 400)
	fa.hp = 5000.0
	fa.max_hp = 5000.0
	var hp0: float = fa.hp
	iron._missiles.append({"pos": Vector2(300, 400), "a": PI, "t": 0.0, "phase": 0.0, "tgt": fa, "ids": {}})
	var max_dev := 0.0
	for _i in 240:
		_tick(1)
		if iron._missiles.is_empty():
			break
		max_dev = maxf(max_dev, absf((iron._missiles[0]["pos"] as Vector2).y - 400.0))
	_check(iron._missiles.is_empty(), "导弹追上目标后爆炸（剩余 %d 枚）" % iron._missiles.size())
	_check(hp0 - fa.hp > 0.0, "导弹爆炸命中目标并扣血（掉 %.2f）" % (hp0 - fa.hp))
	_check(max_dev > 20.0, "导弹走蛇形曲线而不是直线（最大横向偏移 %.1f px）" % max_dev)
	_check(not iron._sparks.is_empty(), "导弹爆炸有火花特效（%d 个）" % iron._sparks.size())
	# 范围伤害：爆点旁边两个都掉血，远处的没事
	fa.pos = Vector2(900, 400)
	fb.pos = Vector2(900, 470)
	fc.pos = Vector2(200, 800)
	fa.hp = 5000.0
	fb.hp = 5000.0
	fc.hp = 5000.0
	iron._booms.clear()
	iron._explode_missile(Vector2(900, 435), null)
	_check(_near(5000.0 - fa.hp, 6.0, 0.011) and _near(5000.0 - fb.hp, 6.0, 0.011),
		"爆炸范围内每个敌人都吃 missile_damage（掉 %.2f / %.2f）" % [5000.0 - fa.hp, 5000.0 - fb.hp])
	_check(_near(fc.hp, 5000.0, 0.0001), "爆炸范围外的敌人不挨打（掉 %.2f）" % (5000.0 - fc.hp))
	_check(iron._booms.size() == 1, "导弹爆炸播放 035 爆炸图集动画（%d 个）" % iron._booms.size())
	_tick(95)                        # 1.58s > 动画时长 1.45s
	_check(iron._booms.is_empty(), "爆炸动画放完自动清理（剩 %d 个）" % iron._booms.size())
	# 超寿命消失
	iron.missile_life = 0.1
	iron._missiles.clear()
	iron._missiles.append({"pos": Vector2(400, 400), "a": 0.0, "t": 0.0, "phase": 0.0, "tgt": null, "ids": {}})
	_tick(10)
	_check(iron._missiles.is_empty(), "导弹超寿命自动消失（剩余 %d 枚）" % iron._missiles.size())
	# 碰墙不爆炸：朝左墙飞过去 → 反弹拐回场内继续飞
	iron._missiles.clear()
	iron._missile_pending = 0
	iron.missile_life = 4.0
	fb.alive = false
	fc.alive = false
	fa.alive = true
	fa.hp = 5000.0
	fa.max_hp = 5000.0
	var ar: Rect2 = iron._arena_rect()
	var cy: float = ar.position.y + ar.size.y * 0.5
	fa.pos = Vector2(ar.end.x - 150.0, cy)     # 靶子在右边：导弹撞左墙弹回来后往右追
	var sx: float = ar.position.x + 60.0
	iron._missiles.append({"pos": Vector2(sx, cy), "a": PI, "t": 0.0, "phase": 0.0, "tgt": null, "ids": {}})
	_tick(30)                        # 0.5s × 520 = 260px：不反弹早撞穿墙/炸掉了
	_check(iron._missiles.size() == 1, "导弹碰墙不爆炸（还在飞：%d 枚）" % iron._missiles.size())
	if not iron._missiles.is_empty():
		var mm: Dictionary = iron._missiles[0]
		var mp: Vector2 = mm["pos"]
		var ma: float = float(mm["a"])
		_check(mp.x >= ar.position.x - 1.0 and mp.x <= ar.end.x + 1.0 \
			and mp.y >= ar.position.y - 1.0 and mp.y <= ar.end.y + 1.0,
			"导弹被墙弹回场内（x=%.1f 墙=%.1f）" % [mp.x, ar.position.x])
		_check(mp.x > sx + 20.0, "反弹后往右折回来了（%.1f → %.1f）" % [sx, mp.x])
		_check(absf(angle_difference(ma, 0.0)) < 1.0, "反弹后航向朝右（a=%.2f）" % ma)


# ⑦ 蓄力条② 到 400 / 800 各触发一轮导弹连发（每档每轮只一次；条②清零后重新计）
func _bar2_missile_case() -> void:
	var iron = _make_iron()
	iron.laser_interval = 999.0
	iron.charge_rate = 0.0
	iron.missile_count = 2.0
	iron.missile_interval = 0.12
	var fa = _make_foe(40.0)
	var fb = _make_foe(40.0)
	main.balls = [iron, fa, fb]
	_start()
	iron.pos = Vector2(400, 400)
	iron._front = Vector2.RIGHT
	iron._vis_front = Vector2.RIGHT
	fa.pos = Vector2(1000, 400)
	fb.pos = Vector2(1000, 600)
	# 380 → 415：跨过 400 触发一轮（2 枚进队列）
	iron._bar2 = 380.0
	iron._bar2_mark_400 = false
	iron._bar2_mark_800 = false
	iron._add_bar2(35.0)
	_check(iron._bar2_mark_400 and not iron._bar2_mark_800, "蓄力条② 到 400 触发（bar2=%.1f）" % iron._bar2)
	_check(iron._missiles.size() + iron._missile_pending == 2,
		"条② 到 400 触发一轮 2 枚连发（在场 %d + 待发 %d）" % [iron._missiles.size(), iron._missile_pending])
	# 继续加但没过 800：不重复触发
	iron._add_bar2(20.0)
	_check(iron._missiles.size() + iron._missile_pending == 2, "400 之后继续攒不重复触发（%d）" % (iron._missiles.size() + iron._missile_pending))
	# 760 → 835：跨过 800 再触发一轮
	iron._missiles.clear()
	iron._missile_pending = 0
	iron._bar2 = 760.0
	iron._add_bar2(75.0)
	_check(iron._bar2_mark_800, "蓄力条② 到 800 触发（bar2=%.1f）" % iron._bar2)
	_check(iron._missiles.size() + iron._missile_pending == 2,
		"条② 到 800 又触发一轮 2 枚（在场 %d + 待发 %d）" % [iron._missiles.size(), iron._missile_pending])
	iron._add_bar2(10.0)
	_check(iron._missiles.size() + iron._missile_pending == 2, "800 之后不重复触发")
	# 条②清零（释放浮游）后重新计：再到 400 还能触发
	iron._missiles.clear()
	iron._missile_pending = 0
	iron._bar1 = 0.0
	iron._bar2 = 1000.0
	iron._deploy_drones()
	_check(iron._bar2 <= 0.001 and not iron._bar2_mark_400 and not iron._bar2_mark_800,
		"释放浮游后条② 清零、400/800 标记重置（bar2=%.1f）" % iron._bar2)
	iron._bar2 = 380.0
	iron._add_bar2(30.0)
	_check(iron._missiles.size() + iron._missile_pending == 2, "新一轮条② 再到 400 重新触发")
	# 发射动画：每发都带尾部喷焰 + 火花
	_check(not iron._flashes.is_empty() and not iron._sparks.is_empty(),
		"导弹发射有喷焰/火花动画（flash %d · spark %d）" % [iron._flashes.size(), iron._sparks.size()])


# ⑧ 被动：免伤穿透 20%（50% 免伤 → 40%；无敌 / 整份挡掉按 100% 免伤再穿 20%）
func _pierce_case() -> void:
	var iron = _make_iron()
	iron.charge_rate = 0.0
	iron.armor_pierce = 0.2
	var tf = MultiFoe.new()
	tf.radius = 40.0
	tf.hp = 1000.0
	tf.max_hp = 1000.0
	tf.travel_speed = 0.0
	tf.contact_damage = 0.0
	main.balls = [iron, tf]
	_start()
	iron.pos = Vector2(300, 400)
	tf.pos = Vector2(900, 400)
	var plain = _make_foe(40.0, 1000.0)
	plain.pos = Vector2(1500, 400)
	main.balls.append(plain)
	_check(_near(iron.damage_pierce(), 0.2, 0.0001), "钢铁侠被动穿透 = 0.2")
	# 50% 免伤 → 只算 40% 免伤（吃 0.6 倍）
	tf.m = 0.5
	tf.hp = 1000.0
	main.damage(tf, 10.0, iron, "test")
	_check(_near(1000.0 - tf.hp, 6.0, 0.011), "打 50%% 免伤的球：只算 40%% 免伤（掉 %.2f，期望 6.00）" % (1000.0 - tf.hp))
	# 对照：没穿透的球打同一个目标 → 掉 5
	tf.hp = 1000.0
	main.damage(tf, 10.0, plain, "test")
	_check(_near(1000.0 - tf.hp, 5.0, 0.011), "对照：无穿透的球打 50%% 免伤掉 %.2f（期望 5.00）" % (1000.0 - tf.hp))
	# 无敌 → 按 100% 免伤再穿 20% → 掉 2
	tf.m = 1.0
	tf.imm = true
	tf.hp = 1000.0
	main.damage(tf, 10.0, iron, "test")
	_check(_near(1000.0 - tf.hp, 2.0, 0.011), "打无敌球：穿 20%% 掉 %.2f（期望 2.00）" % (1000.0 - tf.hp))
	# 对照：无穿透打无敌 → 不掉血
	tf.hp = 1000.0
	var r_plain: bool = main.damage(tf, 10.0, plain, "test")
	_check((not r_plain) and _near(tf.hp, 1000.0, 0.0001), "对照：无穿透的球打无敌球不掉血（%.2f）" % tf.hp)
	# damage_mult = 0（100% 比例免伤）→ 同样只吃 20%
	tf.imm = false
	tf.m = 0.0
	tf.hp = 1000.0
	main.damage(tf, 10.0, iron, "test")
	_check(_near(1000.0 - tf.hp, 2.0, 0.011), "打 100%% 免伤（damage_mult 0）掉 %.2f（期望 2.00）" % (1000.0 - tf.hp))
	# 整份挡掉（armor_absorb 返回 0）→ 同样按 100% 免伤穿 20%
	tf.m = 1.0
	tf.armor_block = true
	tf.hp = 1000.0
	main.damage(tf, 10.0, iron, "test")
	_check(_near(1000.0 - tf.hp, 2.0, 0.011), "打整份挡掉的球：穿 20%% 掉 %.2f（期望 2.00）" % (1000.0 - tf.hp))
	# 穿透 = 0 → 完全按原规则
	tf.armor_block = false
	tf.m = 0.5
	tf.hp = 1000.0
	iron.armor_pierce = 0.0
	main.damage(tf, 10.0, iron, "test")
	_check(_near(1000.0 - tf.hp, 5.0, 0.011), "穿透 = 0 时按原规则（掉 %.2f，期望 5.00）" % (1000.0 - tf.hp))
	iron.armor_pierce = 0.2
