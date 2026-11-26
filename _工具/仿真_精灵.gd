extends SceneTree
# 精灵自检（2026-11-12 用户拍板：是「精灵」，不是「精灵球」）
#   godot --headless --path <项目> --script "res://_工具/仿真_精灵.gd"
# 验：登记 / 自动射箭 / 命中出伤 / 分裂 2 支 / 最多裂 3 次 / 子箭免判定窗口 /
#     撞墙反弹 / 反弹次数上限 / 关掉反弹就碎 / 不伤队友 / 到寿自己散 /
#     命中率分子 ≤ 分母 / 封技收箭 / 参数面板

var main = null
var g = null
var tg = null
var fails := 0
var total := 0


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_精灵_roster.json"
	root.add_child(main)
	_run.call_deferred()


func _plain(at: Vector2, team_i: int, r := 50.0):
	var b = load("res://ball_base.gd").new()
	b.world = main
	b.pos = at
	b.team = team_i
	b.radius = r
	b.hp = 4000.0
	b.max_hp = 4000.0
	b.mass = 50.0
	b.travel_speed = 0.0
	b.contact_damage = 0.0
	return b


func _tick(n: int) -> void:
	for _i in n:
		main._physics_process(1.0 / 60.0)


func _setup(target_at: Vector2, prep := 0.0) -> void:
	g = load("res://balls/elf.gd").new()
	g.world = main
	g.team = 1
	g.travel_speed = 0.0
	g.on_spawn()
	g.alive = true
	g.hp = g.max_hp
	g.pos = Vector2(300, 500)

	tg = _plain(target_at, 2)
	tg.on_spawn()
	main.balls = [g, tg]
	# ⚠ 默认把冷却按住：这一套测试大量 tick 推进，不按住的话她自己会射箭，
	#   把「现在场上有几支」这类计数全冲乱。② 里单独放开
	g._cd_t = 9999.0


# 直接塞一支箭进去（跳过索敌，好控制初始位置和方向）
func _put(pos: Vector2, vel: Vector2, depth := 0, ignore := 0.0, bounce := 0) -> void:
	g._bolts.append({
		"pos": pos, "vel": vel, "rot": vel.angle(),
		"depth": depth, "bounce": bounce,
		"life": maxf(g.bolt_life, 0.2), "ignore": ignore, "trail": [],
	})


func _run() -> void:
	await process_frame
	await process_frame
	main._set_arena(820.0, false)
	# ⚠ 必须把 state 拨到 battle：main._physics_process 在别的状态下第一行就 return，
	#   不拨的话 tick 一帧 = 什么都没发生（整套测试会全红，还看不出原因）
	main.state = "battle"

	# ═══════════ ① 登记 ═══════════
	print("\n[①] 球种登记")
	var found := false
	for s in main.BALL_TYPES:
		if s != null and s.resource_path == "res://balls/elf.gd":
			found = true
	_check(found, "main.BALL_TYPES 里登记了 res://balls/elf.gd")
	var probe = load("res://balls/elf.gd").new()
	_check(probe.display_name == "精灵", "名字 = %s" % probe.display_name)
	_check(probe.radius > 10.0 and probe.max_hp > 0.0, "本体参数齐（半径 %.0f / 血 %.0f）" % [probe.radius, probe.max_hp])
	probe = null

	# ═══════════ ② 自动射箭 ═══════════
	print("\n[②] 到点自己射一支")
	_setup(Vector2(700, 500))
	g._cd_t = 0.0
	_tick(1)
	_check(g._bolts.size() == 1, "冷却归零 → 射出一支（实 %d）" % g._bolts.size())
	_check(g.skill_cast == 1, "记了一次「发起」（%d）" % g.skill_cast)
	if g._bolts.size() > 0:
		var v: Vector2 = g._bolts[0]["vel"]
		var to_tg: Vector2 = (tg.pos - g.pos).normalized()
		_check(v.normalized().dot(to_tg) > 0.99, "朝着目标飞（夹角 %.1f°）"
			% rad_to_deg(v.normalized().angle_to(to_tg)))
		_check(absf(v.length() - g.bolt_speed) < 1.0, "速度 = %.0f" % v.length())
	_check(g._cd_t > 0.0, "射完进冷却（%.2f 秒）" % g._cd_t)

	# ═══════════ ③ 命中 → 出伤 + 分裂成两支 ═══════════
	print("\n[③] 命中敌人：出伤 + 当场裂成两支")
	_setup(Vector2(700, 500))
	g._bolts.clear()
	g.skill_cast = 0
	g.skill_hit = 0
	_put(Vector2(500, 500), Vector2(690, 0))
	var hp0: float = tg.hp
	_tick(16)
	_check(tg.hp < hp0, "目标掉血了（%.1f → %.1f）" % [hp0, tg.hp])
	_check(absf((hp0 - tg.hp) - g.bolt_damage) < 0.01,
		"正好掉一支箭的伤害（%.1f）" % (hp0 - tg.hp))
	_check(g._bolts.size() == 2, "一支裂成两支（实 %d）" % g._bolts.size())
	if g._bolts.size() == 2:
		_check(int(g._bolts[0]["depth"]) == 1 and int(g._bolts[1]["depth"]) == 1,
			"两支的代数都是 1")
		var a0: float = (g._bolts[0]["vel"] as Vector2).angle()
		var a1: float = (g._bolts[1]["vel"] as Vector2).angle()
		var gap: float = rad_to_deg(absf(angle_difference(a0, a1)))
		_check(absf(gap - g.split_angle * 2.0) < 0.01, "两支张开 %.1f°（= 17° × 2）" % gap)
		var sp0: float = (g._bolts[0]["vel"] as Vector2).length()
		_check(absf(sp0 - g.bolt_speed * g.split_speed_k) < 1.0,
			"子箭速度 = 母箭 × %.2f（%.0f）" % [g.split_speed_k, sp0])
	_check(g.skill_hit == 1, "记了一次命中（%d）" % g.skill_hit)
	_check(g.skill_hit <= g.skill_cast, "命中数 ≤ 发起数（%d/%d）" % [g.skill_hit, g.skill_cast])

	# ═══════════ ④ 子箭免判定窗口 ═══════════
	print("\n[④] 子箭刚生出来有一小段不判定的窗口")
	_setup(Vector2(700, 500))
	g._bolts.clear()
	_put(Vector2(600, 500), Vector2(690, 0))
	# ⚠ 只推到「刚裂完」那一刻：再多几帧，子箭的免判定窗口就到期、
	#   它们会各再裂一次，场上是 4 支而不是 2 支
	_tick(7)
	var has_ignore := false
	for b in g._bolts:
		if float(b["ignore"]) > 0.0:
			has_ignore = true
	_check(g._bolts.size() == 2, "已经裂成两支（实 %d）" % g._bolts.size())
	_check(has_ignore, "子箭带着免判定窗口（%.2f 秒）" % g.child_ignore)
	# 窗口内：把子箭原样摆在敌人身上，tick 一帧，不该判定命中
	_setup(Vector2(700, 500))
	g._bolts.clear()
	var hp_b: float = tg.hp
	_put(tg.pos, Vector2(10, 0), 1, g.child_ignore)
	_tick(2)
	_check(absf(tg.hp - hp_b) < 0.001, "窗口内贴在敌人身上也不出伤（%.1f）" % tg.hp)
	_check(g._bolts.size() == 1, "窗口内不会被销毁（实 %d）" % g._bolts.size())
	# 窗口一过就该判定了
	_tick(12)
	_check(tg.hp < hp_b, "窗口过后立刻判定命中（%.1f → %.1f）" % [hp_b, tg.hp])

	# ═══════════ ④b 大球上不许「一发裂成四支」 ═══════════
	#   用户 2026-11-12 报的 bug：「第一次分裂一根变成了 4 根」，和钢卷打才出现。
	#   根因：命中点落在敌人皮上，子箭继续朝原方向飞 = 从球里往外穿，
	#   0.16 秒的免判定窗口根本不够穿出去（钢卷半径 92，长满 147），
	#   窗口一过它还在敌人肚子里 → 当场再命中一次 → 2 支变 4 支。
	#   修法：子箭记一个「禁令」，趴在出生目标身上期间禁打它，飞出去才解禁
	print("\n[④b] 大球（钢卷）上不会一发裂成四支")
	for rad in [92.0, 147.0]:
		_setup(Vector2(560, 500))
		tg.radius = rad
		g._bolts.clear()
		g.skill_cast = 0
		g.skill_hit = 0
		_put(Vector2(300, 500), Vector2(690, 0))
		var deep := 0
		for _i in 60:
			_tick(1)
			for b in g._bolts:
				deep = maxi(deep, int(b["depth"]))
		_check(g.skill_hit == 1, "半径 %.0f：只命中 1 次（实 %d）" % [rad, g.skill_hit])
		_check(absf((4000.0 - tg.hp) - g.bolt_damage) < 0.01,
			"半径 %.0f：只掉一支箭的血（%.0f）" % [rad, 4000.0 - tg.hp])
		_check(g._bolts.size() == 2, "半径 %.0f：场上正好 2 支（实 %d）" % [rad, g._bolts.size()])
		_check(deep <= 1, "半径 %.0f：代数没超过 1（实 %d）" % [rad, deep])
	# 禁令是「按距离解除」的：穿出去以后照样能再打它（不然等于永久免疫）
	_setup(Vector2(560, 500))
	tg.radius = 92.0
	g._bolts.clear()
	g.skill_hit = 0
	_put(Vector2(300, 500), Vector2(690, 0))
	_tick(30)
	var n1: int = g.skill_hit
	# 把剩下的箭搬到敌人左边、朝右甩回去：它已经飞出去过，禁令应该没了
	for b in g._bolts:
		b["pos"] = Vector2(420, 500)
		b["vel"] = Vector2(690, 0)
		b["ignore"] = 0.0
	_tick(20)
	_check(g.skill_hit > n1, "离开之后禁令解除，回来还能打（%d → %d）" % [n1, g.skill_hit])

	# ═══════════ ⑤ 至多裂三次 → 最多 8 支 ═══════════
	print("\n[⑤] 至多分裂 3 次（1 → 2 → 4 → 8）")
	_setup(Vector2(500, 500))
	# 靶子做得极大：所有箭都落在它体内，一出生就能一直裂下去，好数代数
	tg.radius = 380.0
	tg.pos = Vector2(410, 410)
	g.pos = Vector2(410, 410)
	g._bolts.clear()
	_put(Vector2(410, 410), Vector2(690, 0), 0, 0.0)
	var max_depth := 0
	var max_n := 0
	for _i in 240:
		_tick(1)
		for b in g._bolts:
			max_depth = maxi(max_depth, int(b["depth"]))
		max_n = maxi(max_n, g._bolts.size())
		if g._bolts.is_empty():
			break
	print("   最大代数 %d，同屏最多 %d 支，剩余 %d 支" % [max_depth, max_n, g._bolts.size()])
	_check(max_depth == int(round(g.split_times)), "代数最多到 %d（= split_times）" % int(round(g.split_times)))
	_check(max_n <= 8, "同屏不超过 8 支（实 %d）" % max_n)
	_check(tg.hp < tg.max_hp, "一路上打掉了血（剩 %.0f）" % tg.hp)

	# split_times = 0：命中就散，不分裂
	_setup(Vector2(700, 500))
	g.split_times = 0
	g._bolts.clear()
	_put(Vector2(600, 500), Vector2(690, 0))
	# ⚠ 只推到「刚裂完」那一刻：再多几帧，子箭的免判定窗口就到期、
	#   它们会各再裂一次，场上是 4 支而不是 2 支
	_tick(7)
	_check(g._bolts.is_empty(), "split_times = 0 → 命中后直接消失（实 %d 支）" % g._bolts.size())

	# ═══════════ ⑥ 撞墙反弹 ═══════════
	print("\n[⑥] 分裂前 / 分裂后都能在墙上反弹")
	_setup(Vector2(700, 500))
	g._bolts.clear()
	# 朝左墙射：从 x=60 开始，一帧 11.5px，跑几帧就该撞上 x=7 那道线
	_put(Vector2(60, 400), Vector2(-690, 0))
	_tick(10)
	var bounced := false
	var in_arena := true
	for b in g._bolts:
		if float((b["vel"] as Vector2).x) > 0.0 and int(b["bounce"]) >= 1:
			bounced = true
		var p: Vector2 = b["pos"]
		if p.x < -1.0 or p.x > main.ARENA.size.x + 1.0:
			in_arena = false
	_check(bounced, "箭撞左墙后朝右弹回来了")
	_check(in_arena, "反弹之后还在场地里")

	# 子箭（depth 1）照样能弹
	_setup(Vector2(700, 500))
	g._bolts.clear()
	_put(Vector2(60, 700), Vector2(-690, 0), 1, 0.0)
	_tick(10)
	var child_bounced := false
	for b in g._bolts:
		if int(b["depth"]) == 1 and int(b["bounce"]) >= 1 and float((b["vel"] as Vector2).x) > 0.0:
			child_bounced = true
	_check(child_bounced, "分裂出来的子箭一样会反弹")

	# ═══════════ ⑦ 反弹次数上限 ═══════════
	print("\n[⑦] 弹够了就散（bounce_max）")
	_setup(Vector2(700, 500))
	g.bounce_max = 1.0
	g._bolts.clear()
	_put(Vector2(60, 400), Vector2(-690, 0))
	var guard := 0
	while not g._bolts.is_empty() and guard < 400:
		_tick(1)
		guard += 1
	_check(g._bolts.is_empty(), "弹满上限后自己消失了（跑了 %d 帧）" % guard)
	_check(guard < 300, "不是在场上赖到天荒地老（%.2f 秒）" % (float(guard) / 60.0))

	# ═══════════ ⑧ 关掉反弹就撞墙即碎 ═══════════
	print("\n[⑧] 关掉反弹：撞墙就碎")
	_setup(Vector2(700, 500))
	g.bounce_on = false
	g._bolts.clear()
	_put(Vector2(60, 400), Vector2(-690, 0))
	_tick(10)
	_check(g._bolts.is_empty(), "撞一次就没了（实 %d 支）" % g._bolts.size())

	# ═══════════ ⑨ 不伤队友 ═══════════
	print("\n[⑨] 不打自己人")
	_setup(Vector2(700, 500))
	var mate = _plain(Vector2(500, 500), 1)
	mate.on_spawn()
	main.balls = [g, tg, mate]
	g._bolts.clear()
	var mhp: float = mate.hp
	_put(Vector2(420, 500), Vector2(690, 0))
	_tick(30)
	_check(absf(mate.hp - mhp) < 0.001, "穿过了队友没掉血（%.1f）" % mate.hp)
	_check(tg.hp < tg.max_hp, "后面的敌人照样挨打（%.1f）" % tg.hp)

	# ═══════════ ⑩ 到寿自己散 ═══════════
	print("\n[⑩] 活够了就散（bolt_life）")
	_setup(Vector2(700, 500))
	g.bounce_max = 999.0          # 让它一直弹，光靠寿命清掉
	g.bolt_life = 0.5
	g._bolts.clear()
	_put(Vector2(60, 700), Vector2(0, -690))     # 上下弹，不会撞到人
	var guard2 := 0
	while not g._bolts.is_empty() and guard2 < 200:
		_tick(1)
		guard2 += 1
	_check(g._bolts.is_empty(), "0.5 秒到寿自己清掉（%.2f 秒）" % (float(guard2) / 60.0))

	# ═══════════ ⑪ 封技收箭 ═══════════
	print("\n[⑪] 被封技：不再射，飞的也收掉")
	_setup(Vector2(700, 500))
	g._bolts.clear()
	_put(Vector2(60, 400), Vector2(-690, 0))
	g.silence(3.0)          # ⚠ 走基类入口：它会顺手调 interrupt_skill()
	_tick(2)
	_check(g._bolts.is_empty(), "封技后正在飞的箭被收掉（实 %d）" % g._bolts.size())
	g._cd_t = 0.0
	_tick(10)
	_check(g._bolts.is_empty(), "封技期间不射新的（实 %d）" % g._bolts.size())

	# ═══════════ ⑫ 参数面板 ═══════════
	print("\n[⑫] 参数面板")
	var keys := {}
	for d in g.param_defs():
		keys[str(d["key"])] = true
	for k in ["shot_cd", "bolt_speed", "bolt_damage", "split_times", "split_angle",
			"child_ignore", "bounce_on", "bounce_max", "bolt_life"]:
		_check(keys.has(k), "面板里有 %s" % k)
	var groups := {}
	for d in g.param_defs():
		if d.has("group"):
			groups[str(d["group"])] = true
	_check(groups.has("弩箭") and groups.has("分裂"), "分组齐（%s）" % str(groups.keys()))

	# ═══════════ ⑬ 贴图资源 ═══════════
	print("\n[⑬] 四张贴图都在，且是美术给的那套")
	for nm in ["fx_splitbolt_core_v1", "fx_splitbolt_trail_v1",
			"fx_splitbolt_impact_v1", "fx_splitbolt_split_v1"]:
		_check(ResourceLoader.exists("res://fx/splitbolt/%s.png" % nm), "贴图在：%s" % nm)
	_check(g._tex.get("fx_splitbolt_core_v1") != null, "core 贴图能 load（长大 %s）"
		% str((g._tex.get("fx_splitbolt_core_v1") as Texture2D).get_size() if g._tex.get("fx_splitbolt_core_v1") != null else "null"))

	print("\n" + ("✅ 精灵自检全绿：%d/%d" % [total, total] if fails == 0
		else "❌ 有 %d 项没过（共 %d 项）" % [fails, total]))
	quit()
