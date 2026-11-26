extends SceneTree

# 芙芙球回归自检：三只召唤物的六条硬承诺，一条一条验。
#
#   ① 开局自带 3 只，各带血条，链水侍血更厚
#   ② 链水侍永远出不了链长范围，而且真的在绕芙芙转
#   ③ 水弹侍一轮 5 连，打得出伤害
#   ④ 疗水侍能把芙芙奶回来
#   ⑤ 链水侍阵亡 → 蓄力到点炸一发范围伤害
#   ⑥ 召唤物阵亡 → 到点在芙芙身边复活；芙芙阵亡 → 三只当场跟着死
#
# 用法：
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_芙芙.gd"
#
# ⚠ 只改 main.save_path 到临时文件，不碰玩家真存档。

const T := preload("res://_工具/测试取值.gd")
const FUFU := preload("res://balls/fufu.gd")
const BALL_BASE := preload("res://ball_base.gd")

var fails := 0
var total := 0
var main = null
var fufu = null
var tank = null


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_芙芙_roster.json"   # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _frames(n: int) -> void:
	for _i in n:
		await physics_frame


func _servants() -> Array:
	var out: Array = []
	for b in main.balls:
		if b.is_minion and b.minion_master == fufu:
			out.append(b)
	return out


# ⚠ 死掉的召唤物仍然留在 main.balls 里（要等 _purge_minions 才清），
#   所以「场上还剩几只」必须只数活的
func _alive_servants() -> Array:
	var out: Array = []
	for b in _servants():
		if b.alive:
			out.append(b)
	return out


func _run() -> void:
	await process_frame
	print("\n════════ 芙芙球 ════════")
	print("  %s" % T.info())

	# ── 造球。芙芙还没进过玩家存档，测试取值会退回脚本默认值（新球的正常情况）
	fufu = T.spawn(FUFU)
	fufu.world = main
	fufu.team = 1
	fufu.pos = Vector2(700, 700)
	fufu.travel_speed = 0.0      # 钉住，位置全都可复现
	fufu.alive = true
	fufu.hp = fufu.max_hp

	tank = BALL_BASE.new()
	tank.display_name = "靶"
	tank.world = main
	tank.team = 2
	tank.pos = Vector2(980, 700)
	tank.radius = 44.0
	tank.travel_speed = 0.0
	tank.hp = 1000000.0
	tank.max_hp = 1000000.0
	tank.alive = true

	main.balls = [fufu, tank]
	main.state = "battle"

	# ⚠ 这里故意用 main.start_battle 里那种写法（边遍历 balls 边往里塞召唤物），
	#   验证「生成过程中数组变长」不会崩、也不会漏调/重调
	for b in main.balls:
		b.on_spawn()

	print("\n[A] 开局三只")
	var sv := _servants()
	_check(sv.size() == 3, "开局自带 %d 只召唤物（应 3）" % sv.size())
	_check(main.balls.size() == 5, "场上共 %d 个实体（芙芙 + 靶 + 3 只）" % main.balls.size())
	var kinds := {}
	var all_master := true
	var all_minion := true
	for m in sv:
		kinds[int(m.kind)] = true
		all_master = all_master and m.minion_master == fufu
		all_minion = all_minion and m.is_minion
	_check(kinds.size() == 3 and kinds.has(0) and kinds.has(1) and kinds.has(2),
		"三种各一只（0 水弹 / 1 链 / 2 疗），实 %d 种" % kinds.size())
	_check(all_master and all_minion, "三只都挂着 is_minion、都认芙芙当主人")
	var chain = null
	var shot = null
	for m in sv:
		if int(m.kind) == 1:
			chain = m
		elif int(m.kind) == 0:
			shot = m
	_check(chain != null and shot != null, "找到链水侍与水弹侍")
	if chain != null:
		var want: float = fufu.servant_hp * fufu.chain_hp_mult
		_check(absf(chain.max_hp - want) < 0.01,
			"链水侍血更厚：%.0f（%.0f × %.1f）" % [chain.max_hp, fufu.servant_hp, fufu.chain_hp_mult])
		_check(chain.mass > fufu.servant_mass * 1.5,
			"链水侍质量更大：%.0f（普通 %.0f）" % [chain.mass, fufu.servant_mass])

	print("\n[B] 链子约束 + 绕圈")
	var max_dist := 0.0
	var a0: float = chain.orbit_a if chain != null else 0.0
	for _i in 90:
		await physics_frame
		if chain != null and chain.alive:
			max_dist = maxf(max_dist, chain.pos.distance_to(fufu.pos))
	_check(chain != null and max_dist <= fufu.rope_len + 0.5,
		"90 帧里最远 %.1f，从没超过链长 %.1f" % [max_dist, fufu.rope_len])
	_check(chain != null and absf(chain.orbit_a - a0) > 0.3,
		"确实在绕着转（角度走了 %.2f 弧度）" % (absf(chain.orbit_a - a0) if chain != null else 0.0))

	print("\n[C] 水弹侍 5 连")
	fufu.shot_interval = 0.25
	fufu.shot_count = 5
	fufu.shot_delay = 0.02
	if shot != null:
		shot.shot_interval = fufu.shot_interval
		shot.shot_count = 5
		shot.shot_delay = 0.02
		shot.cool_t = 0.0
	var hp0: float = tank.hp
	await _frames(120)
	_check(tank.hp < hp0, "靶子被打掉了 %.1f 血" % (hp0 - tank.hp))
	_check(fufu.skill_cast >= 5, "记了 %d 次发射（5 连至少 5 次）" % fufu.skill_cast)

	print("\n[D] 疗水侍奶人")
	fufu.hp = 25.0
	for m in _servants():
		if int(m.kind) == 2:
			m.cool_t = 0.0
	await _frames(150)
	_check(fufu.hp > 25.0, "芙芙被奶回到 %.1f（从 25）" % fufu.hp)
	_check(fufu.heal_done > 0.0, "回血量记在芙芙头上：%.1f" % fufu.heal_done)

	print("\n[E] 链水侍阵亡 → 蓄力爆炸")
	fufu.boom_delay = 0.15
	fufu.boom_damage = 500.0
	fufu.boom_radius = 900.0    # 拉大，保证靶子在圈里
	if chain != null and chain.alive:
		main.damage(chain, chain.hp + 1.0, null)
	_check(fufu._booms.size() == 1, "阵亡后挂了一个待爆（%d 个）" % fufu._booms.size())
	var hp1: float = tank.hp
	await _frames(30)
	_check(tank.hp < hp1 - 400.0, "炸掉了 %.1f（应 500）" % (hp1 - tank.hp))
	_check(fufu._booms.is_empty(), "炸完自己清掉")

	print("\n[F] 召唤物 30 秒复活（这里把时间压到 0.2 秒）")
	fufu.revive_delay = 0.2
	var victim = null
	for m in _servants():
		if int(m.kind) == 0:
			victim = m
	if victim != null:
		var slot_v: int = int(victim.slot)
		main.damage(victim, victim.hp + 1.0, null)
		_check(_alive_servants().size() == 1, "死掉一只后场上还剩 %d 只活着（应 1）" % _alive_servants().size())
		await _frames(40)
		var back = fufu._slots.get(slot_v, null)
		_check(back != null and back.alive, "第 %d 号位复活了（hp %.0f）" % [
			slot_v, back.max_hp if back != null else 0.0])

	print("\n[G] 芙芙阵亡 → 三只当场跟着死")
	var before: int = _alive_servants().size()
	main.damage(fufu, fufu.hp + 9999.0, null)
	await _frames(3)
	_check(not fufu.alive, "芙芙已阵亡")
	var alive_left := 0
	for m in _servants():
		if m.alive:
			alive_left += 1
	_check(before > 0 and alive_left == 0,
		"阵亡前 %d 只活着，阵亡后还活着 %d 只（应 0）" % [before, alive_left])

	print("──────────────────────────")
	if fails == 0:
		print("  全部 %d 项通过\n" % total)
	else:
		print("  %d / %d 项失败\n" % [fails, total])
	quit(1 if fails > 0 else 0)
