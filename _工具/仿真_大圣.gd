extends SceneTree

# 大圣球回归：蓄力扔棒 / 撞墙反弹 / 砸人转圈 / 持续伤害与减速 / 亡语毛猴
#
# 覆盖：
#   ① 蓄力满 → 扔出棒子（记一次技能发动），扔完立刻重新蓄力
#   ② 棒子飞行中撞墙会反弹，且一直待在场地里
#   ③ 棒子砸到人 → 留在原地转圈，造成一次伤害（记一次技能命中）
#   ④ 转圈期间：范围内敌人持续掉血 + 被减速（rate_mult 变小）
#   ⑤ 转圈不打自己人（队友不掉血、不被减速）
#   ⑥ 亡语：致命一击当场接管 —— 本体 0 血但不结算（不进顺位、不记人头）
#   ⑦ 亡语变出 6 只毛猴，各 5 滴血，从本体向四周弹射
#   ⑧ 毛猴不算参赛者（players() 里没有它们）
#   ⑨ 打死一只毛猴 → 只推进亡语进度，大圣还没结算
#   ⑩ 毛猴全灭 → 大圣才正式结算（alive = false、有死亡顺位）
#   ⑪ 亡语中的本体不再吃伤害
#   ⑫ 战斗结束时强制结算还在亡语中的球
#
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_大圣.gd"

const SAVE := "user://_仿真_大圣_roster.json"

var fails := 0
var total := 0
var main = null

const DT := 1.0 / 60.0

const PH_FLY := 1
const PH_SPIN := 2


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = SAVE          # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _ball(path: String, at: Vector2):
	var b = load(path).new()
	b.world = main
	b.pos = at
	b.vel = Vector2.ZERO
	b.hp = b.max_hp
	b.alive = true
	b.on_spawn()
	return b


func _stage(list: Array) -> void:
	main.balls = list
	for b in list:
		b.world = main


func _step(balls: Array, sec: float) -> void:
	var n: int = int(round(sec / DT))
	for _i in n:
		for b in balls:
			if b.alive:
				b.update(DT)


func _run() -> void:
	await process_frame
	main._recalc_layout()
	print("=== 大圣球 · 无头仿真 ===")

	var mid: Vector2 = main.ARENA.get_center()

	# ═══════════ ① 蓄力 → 扔出 → 立刻重新蓄力 ═══════════
	print("\n[1] 蓄力与扔出")
	var d = _ball("res://balls/dasheng.gd", mid)
	var foe = _ball("res://balls/steel_coil.gd", mid + Vector2(600, 0))
	d.charge_time = 0.5
	d.throw_speed = 900.0
	_stage([d, foe])
	_check(is_equal_approx(d.collision_radius(), d.radius),
		"活着时碰撞半径就是本体半径（%.1f）" % d.collision_radius())
	d.update(DT)
	_check(d.staffs.is_empty() and d.charge_t > 0.0, "刚上场时在蓄力（还没扔）")
	var guard := 0
	while d.staffs.is_empty() and guard < 300:
		d.update(DT)
		guard += 1
	_check(d.staffs.size() == 1, "蓄满之后扔出了一根棒子（实 %d）" % d.staffs.size())
	_check(d.skill_cast == 1, "扔出去记了一次技能发动（实 %d）" % d.skill_cast)
	_check(d.charge_t < 0.05, "扔完立刻重新蓄力（进度 %.3f）" % d.charge_t)

	# 再等一个蓄力周期 → 第二根
	guard = 0
	while d.staffs.size() < 2 and guard < 300:
		d.update(DT)
		guard += 1
	_check(d.staffs.size() == 2, "不等着也能接着扔第二根（实 %d）" % d.staffs.size())

	# ═══════════ ② 撞墙反弹 ═══════════
	print("\n[2] 棒子撞墙反弹")
	d.staffs.clear()
	d.charge_t = 0.0
	# 手动放一根贴着左墙、往左飞的棒子
	d.staffs.append({
		"pos": Vector2(main.ARENA.position.x + 30.0, mid.y),
		"vel": Vector2(-900.0, 0.0),
		"ang": 0.0, "spin": 10.0, "state": PH_FLY, "t": 0.0, "tick": 0.0,
	})
	_step([d], 0.2)
	var st0 = d.staffs[0] if not d.staffs.is_empty() else null
	_check(st0 != null and float(st0["vel"].x) > 0.0,
		"往左飞撞到墙之后被弹了回来（vx = %.0f）" % (float(st0["vel"].x) if st0 != null else 0.0))
	if st0 != null:
		var sp: Vector2 = st0["pos"]
		_check(sp.x >= main.ARENA.position.x - 1.0 and sp.x <= main.ARENA.end.x + 1.0
			and sp.y >= main.ARENA.position.y - 1.0 and sp.y <= main.ARENA.end.y + 1.0,
			"棒子一直待在场地里（%.0f, %.0f）" % [sp.x, sp.y])

	# ═══════════ ③ 砸到人 → 原地转圈 ═══════════
	print("\n[3] 砸到人")
	d.staffs.clear()
	foe.pos = mid + Vector2(260, 0)
	foe.hp = foe.max_hp
	foe.slows.clear()
	d.impact_damage = 6.0
	d.spin_time = 2.0
	d.spin_dps = 12.0
	d.staff_len = 360.0     # 手持棒长不再影响扔出后的转圈半径
	d.spin_arena_ratio = 0.1
	d.spin_tick = 0.25
	d.spin_slow_cut = 0.3
	d.spin_slow_dur = 1.0
	d.spin_slow_max = 2
	d.spin_slow_rate = 0.15
	d.charge_t = d.charge_time    # 蓄满
	d.update(DT)          # 立刻扔出去
	_check(d.staffs.size() == 1, "棒子已经飞出去了")
	guard = 0
	while not d.staffs.is_empty() and guard < 600:
		var cur = d.staffs[0]
		d.update(DT)
		foe.update(DT)
		guard += 1
		if int(cur["state"]) == PH_SPIN:
			break           # 砸中了就停，别等它转完
	var st1 = d.staffs[0] if not d.staffs.is_empty() else null
	_check(st1 != null and int(st1["state"]) == PH_SPIN,
		"砸中之后棒子留在原地转圈（状态 %d）" % (int(st1["state"]) if st1 != null else -1))
	_check(absf(foe.max_hp - foe.hp - 6.0) < 0.06,
		"砸中那一下造成 6 点伤害（实扣 %.3f）" % (foe.max_hp - foe.hp))
	_check(d.skill_hit == 1, "砸中记了一次技能命中（实 %d）" % d.skill_hit)

	# ═══════════ ④ 转圈：持续掉血 + 被减速 ═══════════
	print("\n[4] 转圈的持续伤害与减速")
	var original_arena: Rect2 = main.ARENA
	for side in [560.0, 820.0, 1400.0, 1130.0]:
		main.ARENA = Rect2(Vector2.ZERO, Vector2.ONE * side)
		_check(absf(d.spin_radius() - side * 0.1) < 0.001,
			"场地 %.0f 的转圈半径 = %.0f（边长的 10%%）" % [side, d.spin_radius()])
	d.spin_arena_ratio = 0.2
	_check(absf(d.spin_radius() - 226.0) < 0.001, "调到 20%% 后，自定义场地半径同步改变")
	d.spin_arena_ratio = 0.1
	main.ARENA = original_arena
	var hp_before: float = foe.hp
	_step([d, foe], 1.0)
	_check(foe.hp < hp_before, "转圈期间敌人持续掉血（%.3f → %.3f）" % [hp_before, foe.hp])
	_check(not foe.slows.is_empty(), "转圈期间敌人被叠上了减速（%d 层）" % foe.slows.size())
	_check(foe.rate_mult() < 1.0, "被冻住之后动作变慢（rate_mult = %.2f）" % foe.rate_mult())

	# ═══════════ ⑤ 不打自己人 ═══════════
	print("\n[5] 转圈不打队友")
	var mate = _ball("res://balls/steel_coil.gd", mid + Vector2(60, 0))
	mate.team = d.team
	d.team = 1
	mate.team = 1
	foe.team = 2
	_stage([d, mate, foe])
	mate.hp = mate.max_hp
	mate.slows.clear()
	var hp_mate: float = mate.hp
	_step([d, mate, foe], 0.6)
	_check(absf(mate.hp - hp_mate) < 0.001, "队友一滴血都没掉（%.3f）" % mate.hp)
	_check(mate.slows.is_empty(), "队友没有被减速（%d 层）" % mate.slows.size())

	# ═══════════ ⑥⑦⑧ 亡语 ═══════════
	print("\n[6] 亡语 → 毛猴")
	d.team = 0
	foe.team = 0
	mate.team = 0
	_stage([d, foe])
	d.minion_count = 6
	d.minion_hp = 5.0
	var n_before: int = main.balls.size()
	var killed_before: int = foe.kills
	main.damage(d, 9999.0, foe)
	_check(d.hp <= 0.0, "本体被打到 0 血（%.2f）" % d.hp)
	_check(d.pending_death, "本体进了亡语状态（死亡结算延后）")
	_check(d.death_order == 0, "本体还没进死亡顺位（death_order = %d）" % d.death_order)
	_check(d.alive, "本体还没被判定为阵亡（还占着自己那一方）")
	_check(is_equal_approx(d.collision_radius(), 0.0),
		"亡语残躯没有碰撞体积（collision_radius = %.1f）" % d.collision_radius())
	_check(foe.kills == killed_before, "这一下没给人头（foe.kills = %d）" % foe.kills)
	_check(main.balls.size() == n_before + 6,
		"亡语变出 6 只毛猴（场上从 %d 变成 %d）" % [n_before, main.balls.size()])
	var minions: Array = []
	for b in main.balls:
		if b.is_minion:
			minions.append(b)
	_check(minions.size() == 6, "毛猴一共 6 只（实 %d）" % minions.size())
	var all5 := true
	var all_team := true
	var all_scattered := true
	for m in minions:
		if not is_equal_approx(m.max_hp, 5.0):
			all5 = false
		if m.team != d.team:
			all_team = false
		if m.pos.distance_to(d.pos) < 1.0:
			all_scattered = false
	_check(all5, "每只毛猴都是 5 滴血")
	_check(all_team, "毛猴跟本体同队（不会被自己人打）")
	_check(all_scattered, "毛猴是从本体身上弹出去的（离本体都有距离）")
	_check(minions[0].minion_master == d, "毛猴认得出自己的本体")
	_check(is_equal_approx(minions[0].contact_damage, d.minion_contact),
		"毛猴的碰撞伤害由本体下发（%.1f）" % minions[0].contact_damage)

	# 毛猴撞人会造成碰撞伤害：把一只毛猴放到敌人身边推一帧
	d.minion_contact = 2.0
	for m in minions:
		if m.alive:
			m.contact_damage = 2.0
	var m_hit = null
	for m in minions:
		if m.alive:
			m_hit = m
			break
	var foe_hp0: float = foe.hp
	m_hit.pos = foe.pos + Vector2(foe.collision_radius() + m_hit.radius - 1.0, 0.0)
	m_hit.vel = Vector2(60.0, 0.0)
	# 直接调一帧碰撞（不走 _physics_process：这里 state 不是 battle，
	# 而且推整帧会让大圣自己的棒子也砸到人，断言就不纯了）
	main._collide(m_hit, foe)
	_check(foe.hp < foe_hp0 - 0.001,
		"毛猴撞到敌人造成了碰撞伤害（%.2f → %.2f）" % [foe_hp0, foe.hp])
	d.minion_contact = 1.0

	# ⚠⚠ 毛猴之间绝不互相伤害（用户 2026-11-07：「小猴子互相之间疑似又友伤」）。
	#   这一段大圣是【散人 team = 0】：队内互打靠 team 判，散人之间 team 都是 0 →
	#   以前 6 只毛猴在自己人堆里互撞是真掉血。现在靠 maohou.is_ally() 的同源判定拦住。
	var mk_a = minions[1]
	var mk_b = minions[2]
	var mk_hp: float = mk_a.hp
	main.damage(mk_a, 2.0, mk_b)
	_check(is_equal_approx(mk_a.hp, mk_hp), "毛猴打毛猴：一滴血都不掉（%.2f）" % mk_a.hp)
	_check(mk_b.is_ally(mk_a) and mk_a.is_ally(d), "毛猴互认友军、也认本体是友军")

	# 毛猴不算参赛者
	var pl: Array = main.players()
	_check(pl.size() == 2, "毛猴不进参赛者名单（参赛者 %d 个）" % pl.size())

	# ⑪ 亡语中的本体不再吃伤害
	var hp_d: float = d.hp
	main.damage(d, 50.0, foe)
	_check(absf(d.hp - hp_d) < 0.001, "亡语中的本体不再吃伤害（%.2f）" % d.hp)

	# ⑪b 亡语 = 消失：别人眼里它已经不在了
	print("\n[6b] 亡语之后 = 消失（不再被索敌 / 不吃任何效果）")
	_check(d.is_gone(), "亡语中的本体 is_gone() = true")
	_check(not foe.is_gone(), "同场的正常球 is_gone() = false（对照组）")
	var n_slow: int = d.slows.size()
	d.add_slow(0.5, 3.0, 4)
	_check(d.slows.size() == n_slow, "亡语本体不吃减速（层数还是 %d）" % d.slows.size())
	d.apply_stun(1.0, Vector2.RIGHT)
	_check(d.stun_t <= 0.0, "亡语本体不吃禁锢（stun_t = %.2f）" % d.stun_t)
	d.add_freeze(2.0)
	_check(d.freeze_t <= 0.0, "亡语本体不吃冻结（freeze_t = %.2f）" % d.freeze_t)
	d.add_burn(3, 2.0, 3.0)
	_check(d.burn_stacks == 0, "亡语本体不吃点燃（层数 %d）" % d.burn_stacks)

	# ═══════════ ⑨ 打死一只毛猴 ═══════════
	print("\n[7] 毛猴要一只一只打死")
	var m0 = minions[0]
	main.damage(m0, 99.0, foe)
	_check(not m0.alive, "毛猴被打死了")
	_check(d.alive and d.death_order == 0, "还有毛猴活着，大圣还没结算")
	_check(d.minions_left == 5, "亡语进度推进到剩 5 只（实 %d）" % d.minions_left)
	_check(foe.kills == killed_before, "打死毛猴不算人头（foe.kills = %d）" % foe.kills)

	# ═══════════ ⑩ 全灭才结算 ═══════════
	print("\n[8] 毛猴全灭 → 大圣才阵亡")
	for m in minions:
		if m.alive:
			main.damage(m, 99.0, foe)
	_check(d.minions_left == 0, "毛猴全灭（剩 %d）" % d.minions_left)
	_check(not d.alive, "毛猴全灭之后大圣才阵亡")
	_check(d.death_order > 0, "大圣这时候才有死亡顺位（%d）" % d.death_order)
	_check(foe.kills == killed_before + 1, "人头还是记在最后那一下上（foe.kills = %d）" % foe.kills)

	# ═══════════ ⑫ 战斗结束强制结算 ═══════════
	print("\n[9] 战斗结束的强制结算")
	var d2 = _ball("res://balls/dasheng.gd", mid)
	var foe2 = _ball("res://balls/steel_coil.gd", mid + Vector2(200, 0))
	_stage([d2, foe2])
	main.damage(d2, 9999.0, foe2)
	_check(d2.pending_death, "新的本体又进了亡语")
	main._force_finish_pending()
	_check(not d2.pending_death, "强制结算把亡语状态清掉了")
	_check(not d2.alive and d2.death_order > 0, "强制结算补上了死亡顺位（%d）" % d2.death_order)

	# ═══════════ ⑬ 索敌：亡语本体不该抢仇恨 ═══════════
	print("\n[9b] 索敌：亡语本体不该被锁")
	var d3 = _ball("res://balls/dasheng.gd", mid)
	var live = _ball("res://balls/stone.gd", mid + Vector2(500, 0))
	var cn = _ball("res://balls/cannon.gd", mid + Vector2(300, 0))
	_stage([d3, live, cn])
	main.damage(d3, 9999.0, cn)
	_check(d3.pending_death, "第二局：本体进了亡语")
	# ⚠ minion_count 下限是 1，场上一定还有一只毛猴 —— 它正好当「活靶子」对照
	_check(d3.hp < live.hp and d3.hp < 10.0,
		"（前提）亡语本体血量最低，按老逻辑必被锁（本体 %.0f / 石头 %.0f）" % [d3.hp, live.hp])
	_step([d3, live, cn], 2.0)
	_check(cn.target != d3, "激光球不锁亡语本体（锁定 = %s）"
		% ("无" if cn.target == null else cn.target.display_name))
	_check(cn.target != null and not cn.target.is_gone(),
		"索敌本身没坏：照样锁到了场上的活物（锁定 = %s）"
		% ("无" if cn.target == null else cn.target.display_name))
	_check(cn.fire_target != d3, "开火那一刻咬住的目标也绕开亡语本体")

	# ═══════════ ⑬ 画一帧不炸 ═══════════
	print("\n[10] 绘制自检")
	main.balls = [d2, foe2]
	main.state = "battle"
	main.game_time = 1.0
	var drew := [false]
	main.draw.connect(func() -> void: drew[0] = true)
	main.queue_redraw()
	await process_frame
	await process_frame
	await process_frame
	_check(drew[0], "引擎真的画了一帧（大圣本体 + 棒子 + 毛猴都在场上）")

	print("\n—— 共 %d 项，失败 %d 项 ——" % [total, fails])
	if fails > 0:
		print("❌ 有 %d 项没过" % fails)
	else:
		print("✅ 全过")
	quit(1 if fails > 0 else 0)
