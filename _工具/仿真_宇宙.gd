extends SceneTree

# 宇宙球回归：奇点炸弹 / 奇点持续伤害 / 爆炸 / 次数护盾 / 护盾碰撞体积
#
# 覆盖：
#   ① 发射周期就是 bomb_cd（不会变成 bomb_cd + charge_time）
#   ② 命中：先直接伤害 → 命中点原地落奇点（位置不许随机挪）
#   ③ 奇点：按 dot_tick 跳伤，dot_time 到点爆炸，炸完自己消失
#   ④ 撞墙 / 撞屏障：不留奇点，当场爆
#   ⑤ 护盾：shield_cd 后张、吞 shield_hits 次、不叠加、碎了才重新攒
#   ⑥ 没伤害的碰撞不消耗次数；有伤害的才掉
#   ⑦ 护盾有碰撞体积：别的球被盾顶在体外，进不到本体半径里
#   ⑧ 冰霜：蓄力/张盾计时器要减半，奇点寿命不减速
#
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_宇宙.gd"

const SAVE := "user://_仿真_宇宙_roster.json"

var fails := 0
var total := 0
var main = null

const DT := 1.0 / 60.0


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = SAVE          # ⚠ 必须在 add_child 之前，否则退出时会重写真存档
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


# 让 main.balls 里只有这两颗，别的不参与（AoE 遍历的就是这个世界）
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
	print("=== 宇宙球 · 无头仿真 ===")

	# ── ① 发射周期 = bomb_cd ────────────────────────────────
	print("\n[1] 发射周期")
	var c = _ball("res://balls/cosmos.gd", main.ARENA.get_center())
	var foe = _ball("res://balls/steel_coil.gd", main.ARENA.get_center() + Vector2(300, 0))
	c.bomb_cd = 2.0
	c.charge_time = 0.5
	c.bomb_speed = 600.0
	_stage([c, foe])
	var t_used := 0.0
	while c.bombs.is_empty() and t_used < 5.0:
		c.update(DT)
		foe.update(DT)
		t_used += DT
	_check(absf(t_used - 2.0) < 0.06, "第 1 发在 %.2fs 发出（bomb_cd = 2.0）" % t_used)
	_check(c.skill_cast == 1, "发射记了一次技能发动（实 %d）" % c.skill_cast)
	_check(c.bombs.size() == 1, "天上正好一枚炸弹")

	# ── ② 命中：直接伤害 + 落奇点 ──────────────────────────
	print("\n[2] 命中 → 落奇点")
	c.bomb_hit_damage = 4.0
	c.dot_damage = 1.0
	c.dot_tick = 0.5
	c.dot_time = 2.0
	c.dot_radius = 130.0
	c.blast_damage = 6.0
	c.blast_radius = 190.0
	foe.hp = foe.max_hp
	var hit_pos := Vector2.ZERO
	var guard := 0
	while not c.bombs.is_empty() and guard < 600:
		hit_pos = c.bombs[0]["p"]
		c.update(DT)
		foe.update(DT)
		guard += 1
	_check(c.bombs.is_empty(), "炸弹飞出去之后没了")
	_check(absf(foe.max_hp - foe.hp - 4.0) < 0.06,
		"命中直接伤害 4 点（实扣 %.3f）" % (foe.max_hp - foe.hp))
	_check(c.dots.size() == 1, "命中点留下了一个奇点（实 %d）" % c.dots.size())
	if c.dots.size() == 1:
		var dp: Vector2 = c.dots[0]["p"]
		_check(dp.distance_to(foe.pos) <= c.bomb_radius() + foe.radius + 2.0,
			"奇点就落在命中点（离目标 %.1f，不超过两者半径和）" % dp.distance_to(foe.pos))
		_check(dp.distance_to(hit_pos) < c.bomb_speed * DT * 2.0 + 1.0,
			"奇点位置没有随机偏移（离最后那个位置 %.2f）" % dp.distance_to(hit_pos))
	_check(c.skill_hit == 1, "命中记了一次技能命中（实 %d）" % c.skill_hit)

	# ── ③ 奇点跳伤 + 到点爆炸 ──────────────────────────────
	print("\n[3] 奇点持续伤害 → 爆炸")
	foe.hp = foe.max_hp
	c.bomb_cd = 99.0          # 这一段别再发新弹，免得第二颗污染计数
	c.charge_t = 0.0
	_step([c, foe], 1.0)
	var dot_taken: float = foe.max_hp - foe.hp
	_check(dot_taken > 1.4 and dot_taken < 2.6,
		"1 秒内跳了 2 跳 = 2 点（实 %.2f）" % dot_taken)
	_check(c.dots.size() == 1 and c.blasts.is_empty(), "1 秒时奇点还在、还没炸")
	# ⚠ 这里只推 1.1 秒：爆炸特效本身只活 FX_END/blast_fx_fps ≈ 0.6 秒，
	#   推太久特效已经播完消失，就抓不到「播出来了」
	_step([c, foe], 1.1)
	_check(c.dots.is_empty(), "到点之后奇点消失")
	_check(c.blasts.size() >= 1, "爆炸特效播出来了")
	var all_taken: float = foe.max_hp - foe.hp
	_check(all_taken >= 4.0 + 6.0 - 0.1,
		"一共吃了 4 跳持续 + 6 点爆炸（实 %.2f）" % all_taken)

	# ── ③b 拉扯：力度由质量决定 ──────────────────────────
	print("\n[3b] 奇点拉扯（按质量）")
	var pc = _ball("res://balls/cosmos.gd", Vector2(160, 160))
	pc.dot_damage = 0.0          # 只看位移，别让伤害/飘字干扰
	pc.dot_time = 9999.0
	pc.bomb_cd = 9999.0
	pc.charge_t = 0.0
	pc.dot_radius = 130.0
	pc.escape_mass = 80.0
	pc.pull_scale = 1.0
	pc.pull_stop_r = 45.0
	pc.dots.append({"p": Vector2(160, 160), "t": 0.0, "tick": 9999.0})
	# ⚠ 把宇宙球自己挪远：奇点是在别处落下的，不该和它自己的球体重合。
	#   留在中心的话，被拽的球会先撞到宇宙球本体上，量出来的位移全是 4px 的假数据
	pc.pos = Vector2(160, 700)

	# 找两颗「没有 infinite_mass」的球来量（钢卷本身是无限质量，压根不参与拉扯，量不出东西）。
	# ⚠ 把 travel_speed 压到 120 是为了 15 帧内不撞到内圈饱和，能干净地量出「拽了多少」
	var light = _ball("res://balls/assassin.gd", Vector2(160 + 120, 160))
	var heavy = _ball("res://balls/assassin.gd", Vector2(160, 160 - 120))
	light.mass = 40.0
	heavy.mass = 160.0
	for t in [light, heavy]:
		t.travel_speed = 120.0
		t.vel = Vector2.ZERO
	_stage([pc, light, heavy])

	var l0: float = light.pos.distance_to(Vector2(160, 160))
	var h0: float = heavy.pos.distance_to(Vector2(160, 160))
	for _i in 15:
		pc.update(DT)
		light.vel = Vector2.ZERO
		heavy.vel = Vector2.ZERO
	var l1: float = light.pos.distance_to(Vector2(160, 160))
	var h1: float = heavy.pos.distance_to(Vector2(160, 160))
	# 质量 40：倍率 80/40 = 2.0 → 120×2.0×0.25 秒 = 60 px
	_check(absf((l0 - l1) - 60.0) < 8.0,
		"轻球（质量 40）0.25 秒被拽近 %.1f（2.0 倍率 → 应 ≈60）" % (l0 - l1))
	# 质量 160：倍率 80/160 = 0.5 → 120×0.5×0.25 秒 = 15 px
	_check(absf((h0 - h1) - 15.0) < 4.0,
		"重球（质量 160）0.25 秒被拽近 %.1f（0.5 倍率 → 应 ≈15）" % (h0 - h1))
	_check((l0 - l1) > (h0 - h1) * 2.0,
		"越轻被拽得越多（轻 %.1f > 重 %.1f 的两倍）" % [l0 - l1, h0 - h1])

	# 质量正好等于平衡点：拽速 = 自身速度 → 两边抵消，朝外跑也站着不动
	light.pos = Vector2(160, 400)      # 挪出作用范围，别来挡路
	heavy.mass = 80.0
	heavy.travel_speed = 120.0
	heavy.pos = Vector2(160 + 120, 160)
	for _i in 15:
		heavy.pos += Vector2(120.0, 0.0) * DT     # 拼命往外跑
		pc.update(DT)                             # 奇点往里拽
	var hb1: float = heavy.pos.distance_to(Vector2(160, 160))
	_check(absf(hb1 - 120.0) < 8.0,
		"质量 80 朝外跑时刚好走不动（120.0 → %.1f，拽速 = 自身速度）" % hb1)

	# pull_scale = 0 就不拽
	pc.pull_scale = 0.0
	light.pos = Vector2(280, 160)
	var d2: float = light.pos.distance_to(Vector2(160, 160))
	for _i in 30:
		pc.update(DT)
		light.vel = Vector2.ZERO
	var d3: float = light.pos.distance_to(Vector2(160, 160))
	_check(absf(d3 - d2) < 0.6, "pull_scale=0 时一动不动（%.2f → %.2f）" % [d2, d3])
	pc.pull_scale = 1.0
	pc.escape_mass = 80.0

	# 队友不拽
	pc.team = 1
	light.team = 1
	light.pos = Vector2(280, 160)
	var d4: float = light.pos.distance_to(Vector2(160, 160))
	for _i in 30:
		pc.update(DT)
		light.vel = Vector2.ZERO
	var d5: float = light.pos.distance_to(Vector2(160, 160))
	_check(absf(d5 - d4) < 0.6, "同队的不被拽（%.2f → %.2f）" % [d4, d5])
	pc.team = 0
	light.team = 0

	# 超出作用半径的不拽
	light.pos = Vector2(160 + 400, 160)
	var d6: float = light.pos.distance_to(Vector2(160, 160))
	for _i in 30:
		pc.update(DT)
		light.vel = Vector2.ZERO
	var d7: float = light.pos.distance_to(Vector2(160, 160))
	_check(absf(d7 - d6) < 0.6, "作用半径外的不被拽（%.2f → %.2f）" % [d6, d7])

	# ── ③c 防挤压：球被拽到一起时不会互相压进去 ──────────
	print("\n[3c] 拉扯不会把球挤成一坨")
	pc.pull_scale = 1.0
	pc.escape_mass = 80.0
	var e1 = _ball("res://balls/assassin.gd", Vector2(160 - 110, 160))
	var e2 = _ball("res://balls/assassin.gd", Vector2(160 + 110, 160))
	var e3 = _ball("res://balls/assassin.gd", Vector2(160, 160 + 110))
	for t in [e1, e2, e3]:
		t.mass = 20.0              # 全都轻，拼命往中间拽
		t.travel_speed = 400.0
		t.vel = Vector2.ZERO
	_stage([pc, e1, e2, e3])
	for _i in 120:
		pc.update(DT)
		for t in [e1, e2, e3]:
			t.vel = Vector2.ZERO
	var tight := 1e9
	var pairs: Array = [[e1, e2], [e2, e3], [e1, e3]]
	for pr in pairs:
		var gap: float = pr[0].pos.distance_to(pr[1].pos) - (pr[0].radius + pr[1].radius)
		tight = minf(tight, gap)
	_check(tight >= -0.5, "三个球被拽 2 秒后最小间隙 %.2f（≥0 = 没压进去）" % tight)
	var nearest: float = minf(minf(e1.pos.distance_to(Vector2(160, 160)),
		e2.pos.distance_to(Vector2(160, 160))), e3.pos.distance_to(Vector2(160, 160)))
	_check(nearest < 100.0, "确实被拽进来了（最近的离中心 %.1f，起点 110）" % nearest)

	# ── ③d 重复碰撞的伤害衰减 ────────────────────────────
	print("\n[3d] 同一对球反复碰，伤害递减（钢卷除外）")
	# ⚠ 这里必须用【不吃免疫】的球：2026-11-01 起钢卷 contact_decay_immune = true，
	#   拿它当被试这段会全量返回 1.00（钢卷自己的用例在下面 ③e）
	var c1 = _ball("res://balls/assassin.gd", Vector2(300, 300))
	var c2 = _ball("res://balls/assassin.gd", Vector2(500, 300))
	_stage([c1, c2])
	c1.contact_chain.clear()
	var s1: float = c1.note_contact(c2)
	var s2: float = c1.note_contact(c2)
	var s3: float = c1.note_contact(c2)
	var s4: float = c1.note_contact(c2)
	var s5: float = c1.note_contact(c2)
	var s6: float = c1.note_contact(c2)
	_check(absf(s1 - 1.0) < 0.01, "第 1 次不打折（%.2f）" % s1)
	_check(absf(s2 - 0.5) < 0.01, "第 2 次打五折（%.2f）" % s2)
	_check(absf(s3 - 0.25) < 0.01, "第 3 次 0.25（%.2f）" % s3)
	_check(absf(s4 - 0.125) < 0.01, "第 4 次 0.125（%.2f）" % s4)
	_check(absf(s5 - 0.10) < 0.01, "第 5 次撞到下限 0.10（%.2f）" % s5)
	_check(absf(s6 - 0.10) < 0.01, "再碰还是 0.10，不会归零（%.2f）" % s6)

	# 真打一下：连着碰，第二次的伤害应该只有一半
	c1.contact_chain.clear()
	c2.hp = c2.max_hp
	var before_hp: float = c2.hp
	c1.contact_scale = c1.note_contact(c2)
	c1.on_contact(c2)
	var first_hit: float = before_hp - c2.hp
	before_hp = c2.hp
	c1.contact_scale = c1.note_contact(c2)
	c1.on_contact(c2)
	var second_hit: float = before_hp - c2.hp
	_check(first_hit > 0.0 and absf(second_hit - first_hit * 0.5) < 0.06,
		"第一次 %.2f，第二次 %.2f（应为一半）" % [first_hit, second_hit])

	# 继续碰还是继续打折（0.25）
	var s7: float = c1.note_contact(c2)
	_check(absf(s7 - 0.25) < 0.01, "两次真打之后接着碰还是打折（%.2f）" % s7)

	# ── ③e 钢卷例外：它打出去的不打折 ─────────────────────
	# 口径（用户 2026-11-01 拍板）：钢卷把别人按在身上是「一直碾」，不是「反复擦」，
	#   所以它打出去的接触伤害永远满额；**但反过来它挨打照常折**（记在打它的人身上）。
	print("\n[3e] 钢卷：打出去的不打折，挨打照常折")
	var k1 = _ball("res://balls/steel_coil.gd", Vector2(300, 700))
	var k2 = _ball("res://balls/steel_coil.gd", Vector2(520, 700))
	_stage([k1, k2])
	var ks: Array = []
	for _i in 6:
		ks.append(k1.note_contact(k2))
	_check(absf(float(ks[0]) - 1.0) < 0.001 and absf(float(ks[5]) - 1.0) < 0.001,
		"钢卷连碰 6 次每次都是 1.00（第 1 次 %.2f / 第 6 次 %.2f）" % [float(ks[0]), float(ks[5])])
	_check(k1.contact_chain.is_empty(), "钢卷压根不记 chain（连历史都不留）")

	k2.hp = k2.max_hp
	var k_before: float = k2.hp
	k1.contact_scale = k1.note_contact(k2)
	k1.on_contact(k2)
	var k_hit1: float = k_before - k2.hp
	k_before = k2.hp
	k1.contact_scale = k1.note_contact(k2)
	k1.on_contact(k2)
	var k_hit2: float = k_before - k2.hp
	_check(k_hit1 > 0.0 and absf(k_hit2 - k_hit1) < 0.001,
		"真打两下都是满额（%.2f / %.2f）" % [k_hit1, k_hit2])

	# 反过来：剑客打钢卷，第 2 下照样减半（chain 记在攻击方身上）
	var k3 = _ball("res://balls/assassin.gd", Vector2(300, 700))
	_stage([k3, k1])
	k3.contact_chain.clear()
	var a1: float = k3.note_contact(k1)
	var a2: float = k3.note_contact(k1)
	_check(absf(a1 - 1.0) < 0.01 and absf(a2 - 0.5) < 0.01,
		"钢卷挨打照常折：剑客打它第 1 下 %.2f、第 2 下 %.2f" % [a1, a2])

	# ── ④ 撞墙：不留奇点，当场爆 ───────────────────────────
	print("\n[4] 撞墙直接爆")
	c.bombs.clear()
	c.dots.clear()
	c.blasts.clear()
	c.charge_t = 0.0
	c.bomb_cd = 0.5
	c.charge_time = 0.1
	foe.pos = Vector2(main.ARENA.end.x + 900.0, main.ARENA.get_center().y)   # 目标在墙外
	_stage([c, foe])
	var g2 := 0
	while c.bombs.is_empty() and g2 < 600:
		c.update(DT)
		g2 += 1
	_check(not c.bombs.is_empty(), "又射了一发（撞墙用例的前提）")
	while not c.bombs.is_empty() and g2 < 1800:
		c.update(DT)
		g2 += 1
	_check(c.dots.is_empty(), "撞墙不留奇点（实 %d 个）" % c.dots.size())
	_check(c.blasts.size() >= 1, "撞墙当场炸了一个特效")

	# ── ⑤ 护盾：生成 / 吸收 / 不叠加 / 碎了重攒 ────────────
	print("\n[5] 次数护盾")
	var s = _ball("res://balls/cosmos.gd", Vector2(200, 200))
	var dummy = _ball("res://balls/steel_coil.gd", Vector2(700, 700))
	dummy.contact_damage = 0.0
	s.shield_cd = 1.0
	s.shield_hits = 5.0
	s.shield_scale = 1.65
	s.on_spawn()
	_stage([s, dummy])
	_check(not s.shield_up(), "开战那一刻还没盾")
	_step([s, dummy], 1.05)
	_check(s.shield_up() and s.shield_charges == 5,
		"shield_cd 秒之后张盾、正好 5 次（实 %d）" % s.shield_charges)

	# 不叠加：再过一整个 cd，次数不该涨
	_step([s, dummy], 1.2)
	_check(s.shield_charges == 5, "盾还在的时候不叠加（实 %d）" % s.shield_charges)

	# 吞 5 次：血量不许掉
	var hp0: float = s.hp
	var swallowed := 0
	for i in 5:
		if not main.damage(s, 12.0, dummy):
			swallowed += 1
	_check(swallowed == 5, "连挨 5 下全被盾吞掉（%d/5）" % swallowed)
	_check(absf(s.hp - hp0) < 0.001, "盾扛着的时候血量一点没掉（%.2f → %.2f）" % [hp0, s.hp])
	_check(not s.shield_up(), "5 次吃完盾碎了")
	_check(s.shield_max == 0, "碎了之后剩余格数清零")

	# 第 6 下开始真掉血
	_check(main.damage(s, 12.0, dummy), "第 6 下真的扣血了")
	_check(s.hp < hp0 - 11.0, "血量掉了 12（实掉 %.2f）" % (hp0 - s.hp))

	# 碎了重新攒
	_step([s, dummy], 1.05)
	_check(s.shield_up() and s.shield_charges == 5, "碎了之后重新攒满一层")

	# ── ⑥ 没伤害的碰撞不消耗次数 ───────────────────────────
	print("\n[6] 无伤害碰撞不消耗次数")
	s.hp = s.max_hp
	var before: int = s.shield_charges
	dummy.contact_damage = 0.0
	dummy.pos = s.pos + Vector2(10, 0)   # 硬贴着，肯定触发碰撞
	s.contacts_prev = {}
	dummy.contacts_prev = {}
	main._collide(s, dummy)
	_check(s.shield_charges == before,
		"本体碰撞伤害为 0 的球撞上来不掉次数（%d → %d）" % [before, s.shield_charges])
	dummy.contact_damage = 3.0
	dummy.pos = s.pos + Vector2(10, 0)   # ⚠ 上一次 _collide 已经把它顶开了，得重新贴上去
	s.contacts_prev = {}
	dummy.contacts_prev = {}
	main._collide(s, dummy)
	_check(s.shield_charges == before - 1,
		"有碰撞伤害的球撞上来掉一次（%d → %d）" % [before, s.shield_charges])

	# ── ⑦ 护盾有碰撞体积 ──────────────────────────────────
	print("\n[7] 护盾的碰撞体积")
	var probe = _ball("res://balls/steel_coil.gd", Vector2.ZERO)
	probe.radius = 20.0
	s.shield_charges = 5
	s.shield_max = 5
	var sh_r: float = s.collision_radius()
	_check(sh_r > s.radius + 0.1, "有盾时碰撞半径 %.1f 大于本体 %.1f" % [sh_r, s.radius])
	# 放在「只和本体重叠、离盾还没碰到」的距离上
	probe.pos = s.pos + Vector2(s.radius + probe.radius - 10.0, 0)
	s.contacts_prev = {}
	probe.contacts_prev = {}
	main._collide(s, probe)
	var gap: float = s.pos.distance_to(probe.pos)
	_check(gap >= sh_r + probe.radius - 0.5,
		"被盾顶在体外：间距 %.1f ≥ 盾半径 %.1f + 对方 %.1f" % [gap, sh_r, probe.radius])
	# 盾碎了之后碰撞半径收回本体
	s.shield_charges = 0
	_check(absf(s.collision_radius() - s.radius) < 0.001, "没盾时碰撞半径就是本体半径")

	# ── ⑧ 冰霜减速 ────────────────────────────────────────
	print("\n[8] 冰霜减速")
	var z = _ball("res://balls/cosmos.gd", Vector2(300, 300))
	z.bomb_cd = 10.0
	z.charge_time = 1.0
	z.shield_cd = 10.0
	z.on_spawn()
	_stage([z])
	_step([z], 1.0)
	var fast: float = z.charge_t
	z.on_spawn()
	for i in 5:
		z.add_slow(10.0, 999.0, 64, null, 0.10)   # 5 层 × 10% → rate_mult 0.50
	_step([z], 1.0)
	var slow: float = z.charge_t
	_check(absf(z.rate_mult() - 0.5) < 0.001, "叠 5 层后 rate_mult = 0.50")
	_check(absf(slow / maxf(fast, 0.001) - 0.5) < 0.05,
		"蓄力计时器被削一半（%.2fs → %.2fs）" % [fast, slow])
	# 张盾的计时器同理
	z.on_spawn()
	z.slows.clear()
	z.shield_t = 0.0
	for i in 5:
		z.add_slow(10.0, 999.0, 64, null, 0.10)
	_step([z], 1.0)
	_check(absf(z.shield_t - 0.5) < 0.05, "张盾计时器也被削一半（%.2f）" % z.shield_t)
	# 奇点寿命不减速
	z.on_spawn()
	z.dots.append({"p": z.pos, "t": 0.0, "tick": 99.0})
	_step([z], 1.0)
	_check(absf(float(z.dots[0]["t"]) - 1.0) < 0.02,
		"奇点寿命按真实时间走（%.2f 秒），不减速" % float(z.dots[0]["t"]))

	# ── 静态：源码必须接减速 ──────────────────────────────
	var src := FileAccess.get_file_as_string("res://balls/cosmos.gd")
	_check(src.contains("rate_mult"), "源码里接了 rate_mult（新球防漏）")

	# ── 存档没被写脏 ──────────────────────────────────────
	_check(main.save_path == SAVE, "仿真走的是临时存档 %s" % SAVE)

	# ══ [9] 有队友时：自己的盾降到 3 次，队友同步套上 3 次 ══
	#   需求（用户 2026-11-01）：
	#     · 有队友 → 自己的盾可抗次数降到 3
	#     · 刷盾时队友也同步套上可抗 3 次的盾
	#     · 没有队友 → 恢复 5 次
	#     · 盾的半径始终略大于队友球的半径（跟着队友自己的半径走）
	#     · 盾直接刷到队友身上，不考虑他能不能接住
	print("\n[9] 队友同步套盾")

	# ① 没有队友 → 自己的盾是 5 次
	var t_solo = _ball("res://balls/cosmos.gd", Vector2(200, 200))
	t_solo.team = 1
	t_solo.shield_cd = 0.2
	t_solo.bomb_cd = 9999.0
	_stage([t_solo])
	_step([t_solo], 0.3)
	_check(t_solo.shield_up() and t_solo.shield_charges == 5,
		"没队友时自己的盾是 5 次（实 %d）" % t_solo.shield_charges)

	# ② 有队友 → 自己降到 3 次，队友也套上 3 次
	var t_cm = _ball("res://balls/cosmos.gd", Vector2(200, 200))
	t_cm.team = 1
	t_cm.shield_cd = 0.2
	t_cm.bomb_cd = 9999.0
	var t_mate = _ball("res://balls/steel_coil.gd", Vector2(420, 200))
	t_mate.team = 1
	t_mate.contact_damage = 0.0
	var t_foe = _ball("res://balls/steel_coil.gd", Vector2(700, 200))
	t_foe.team = 2
	t_foe.contact_damage = 0.0
	_stage([t_cm, t_mate, t_foe])
	_step([t_cm, t_mate, t_foe], 0.3)
	_check(t_cm.shield_up() and t_cm.shield_charges == 3,
		"有队友时自己的盾降到 3 次（实 %d）" % t_cm.shield_charges)
	_check(t_mate.shield_up() and t_mate.shield_charges == 3,
		"队友也同步套上了 3 次盾（实 %d）" % t_mate.shield_charges)
	_check(t_mate.shield_max == 3, "队友那层盾总次数是 3（实 %d）" % t_mate.shield_max)

	# ③ 盾的半径：队友原本半径的 1.65 倍，且跟着队友自己的半径走
	_check(t_mate.shield_radius() > t_mate.radius,
		"队友的盾比队友本体大（%.1f > %.1f）" % [t_mate.shield_radius(), t_mate.radius])
	_check(absf(t_mate.shield_radius() / t_mate.radius - 1.65) < 0.01,
		"队友的盾是本体半径的 1.65 倍（%.3f）" % (t_mate.shield_radius() / t_mate.radius))
	var mr: float = t_mate.radius
	t_mate.radius = mr * 2.0
	_check(absf(t_mate.shield_radius() / t_mate.radius - 1.65) < 0.01,
		"队友变胖后盾跟着变大，仍然是 1.65 倍（%.3f）" % (t_mate.shield_radius() / t_mate.radius))
	t_mate.radius = mr

	# ④ 队友的盾真的能吞伤害（用敌人打，同队之间不结算伤害）
	var mhp: float = t_mate.hp
	var got: bool = main.damage(t_mate, 10.0, t_foe)
	_check(not got and t_mate.hp == mhp,
		"队友的盾把这一下整吞了（血 %.2f → %.2f）" % [mhp, t_mate.hp])
	_check(t_mate.shield_charges == 2, "队友的盾次数减 1（实 %d）" % t_mate.shield_charges)

	# ⑤ 队友的盾也占碰撞体积
	_check(t_mate.collision_radius() > t_mate.radius,
		"队友的盾也占碰撞体积（%.1f > %.1f）" % [t_mate.collision_radius(), t_mate.radius])

	# ⑥ 队友身上已经有盾时，再刷是【直接盖上去】
	t_mate.shield_charges = 1
	t_mate.shield_max = 5
	t_cm.shield_charges = 0
	t_cm.shield_t = 99.0
	_step([t_cm, t_mate, t_foe], 0.2)
	_check(t_mate.shield_charges == 3 and t_mate.shield_max == 3,
		"直接盖上去：队友身上剩 1 次的盾被刷成 3 次（实 %d/%d）" % [t_mate.shield_charges, t_mate.shield_max])

	# ⑦ 队友死了 → 下次刷盾不再给他刷
	t_mate.shield_charges = 0
	t_mate.alive = false
	t_cm.shield_charges = 0
	t_cm.shield_t = 99.0
	_step([t_cm, t_mate, t_foe], 0.2)
	_check(not t_mate.shield_up(), "队友死了就不再被刷盾")

	# ⑧ 散人（team = 0）谁都不是队友 → 还是 5 次，也不给散人套盾
	var t_s1 = _ball("res://balls/cosmos.gd", Vector2(200, 200))
	t_s1.team = 0
	t_s1.shield_cd = 0.2
	t_s1.bomb_cd = 9999.0
	var t_s2 = _ball("res://balls/steel_coil.gd", Vector2(420, 200))
	t_s2.team = 0
	t_s2.contact_damage = 0.0
	_stage([t_s1, t_s2])
	_step([t_s1, t_s2], 0.3)
	_check(t_s1.shield_up() and t_s1.shield_charges == 5,
		"散人（team=0）不算队友，还是 5 次（实 %d）" % t_s1.shield_charges)
	_check(not t_s2.shield_up(), "散人不会被套上盾")

	# ⑨ 队友那层盾是【基类】画的，不是宇宙球画的
	_check(t_mate.has_method("draw_shield"), "护盾绘制挪到了基类，队友也有 draw_shield")
	_check(t_cm.has_method("draw_shield"), "宇宙球也走基类那套 draw_shield")

	# ③b 队友自己也是个宇宙球（他有自己的 shield_scale = 1.65）→ 盾还是 1.65 倍，不叠成 3.3
	var cm2 = _ball("res://balls/cosmos.gd", Vector2(200, 200))
	cm2.team = 1
	cm2.shield_cd = 0.2
	cm2.bomb_cd = 9999.0
	var mate2 = _ball("res://balls/cosmos.gd", Vector2(420, 200))
	mate2.team = 1
	mate2.bomb_cd = 9999.0
	_stage([cm2, mate2])
	_step([cm2, mate2], 0.3)
	_check(absf(mate2.shield_radius() / mate2.radius - 1.65) < 0.01,
		"队友也是宇宙球时盾还是 1.65 倍，不会叠成 3.3（%.3f）" % (mate2.shield_radius() / mate2.radius))

	print("\n—— 共 %d 条，失败 %d 条 ——" % [total, fails])
	quit()
