extends SceneTree
# 海皇（原三叉戟球）自检
#   2026-11-24 第二轮改版后要验的东西：
#     掷优先（CD 好了就扔，不等近身）、钉住 + 挣扎（戟有血条）、
#     钉住期间回血/掉血、钉住冻结对方技能 CD、两条技能条
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_三叉戟.gd"
#
# ⚠ 只写 user://_仿真_三叉戟_roster.json，不碰玩家真存档

const TRIDENT := preload("res://balls/trident.gd")
const BB := preload("res://ball_base.gd")
const MK := preload("res://balls/mage_knight.gd")
const SAVE := "user://_仿真_三叉戟_roster.json"

var main = null
var tri = null
var foe = null
var fails := 0
var total := 0


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = SAVE
	root.add_child(main)
	_run.call_deferred()


func _build(tri_at: Vector2, foe_at: Vector2, foe_atk: float = 0.0) -> void:
	for b in main.balls:
		b.alive = false
	main.balls = []
	main.state = "battle"
	main.game_time = 0.0
	main.time_limit = 0.0
	main.over_time = 0.0

	tri = TRIDENT.new()
	tri.world = main
	tri.team = 1
	tri.pos = tri_at
	tri.travel_speed = 0.0          # 钉住，场景才可复现
	tri.alive = true
	main.balls = [tri]
	tri.on_spawn()
	tri.hp = tri.max_hp
	# 2026-11-25 起「开局掷的冷却」是参数（默认 3 秒，用户要开局不投掷）。
	# 仿真要验的是「掷好了就该优先扔」，所以这里把它清零，别让开局冷却挡着。
	tri.cd_throw = 0.0

	foe = BB.new()
	foe.display_name = "靶子"
	foe.world = main
	foe.team = 2
	foe.pos = foe_at
	foe.radius = 55.0
	foe.hp = 9999.0
	foe.max_hp = 9999.0
	foe.travel_speed = 0.0
	foe.mass = 10.0
	foe.contact_damage = foe_atk
	foe.alive = true
	foe.on_spawn()
	main.balls.append(foe)


# 把靶子换成【真的法战球】：只有它会挥拳，「优先索敌」才验得出来
#   （纯基类靶子不会出招，戟血只会被「每秒一次的碰撞磨损」磨掉，验不到那一条）
func _build_mk(tri_at: Vector2, foe_at: Vector2) -> void:
	_build(tri_at, foe_at, 0.0)
	main.balls.erase(foe)
	var mk = MK.new()
	mk.world = main
	mk.team = 2
	mk.pos = foe_at
	mk.travel_speed = 0.0
	mk.alive = true
	mk.on_spawn()
	mk.hp = 9999.0          # 靶子不许死，不然钉不到时间
	mk.max_hp = 9999.0
	foe = mk
	main.balls.append(mk)


# 跑 secs 秒，返回采样
func _probe(secs: float) -> Dictionary:
	var n: int = int(secs * 60.0)
	var max_stun := 0.0
	var min_wall := 1.0e9
	var pinned_once := false
	var saw_throw := false
	var saw_spin := false
	var saw_stuck := false
	var pin_hp_low := 1.0e9
	var tri_hp_min := 1.0e9
	var stun_frames := 0
	var floats_max := 0
	for _i in n:
		await physics_frame
		max_stun = maxf(max_stun, foe.stun_t)
		if tri.mode == 1:      # SPIN
			saw_spin = true
		if tri.mode == 2:      # THROW
			saw_throw = true
		if tri.mode == 3:      # STUCK
			saw_stuck = true
			if tri.pin_hp_max > 0.0:
				pin_hp_low = minf(pin_hp_low, tri.pin_hp_cur)
		if foe.stun_t > 0.0:
			stun_frames += 1
			pinned_once = true
			min_wall = minf(min_wall, _wall_gap(foe.pos, foe.radius))
		if main.floats.size() > floats_max:
			floats_max = main.floats.size()
		tri_hp_min = minf(tri_hp_min, tri.hp)
	return {
		"hp": foe.max_hp - foe.hp,
		"dmg_taken": foe.dmg_taken,
		"stun": max_stun,
		"stun_dur": float(stun_frames) / 60.0,
		"floats_max": floats_max,
		"wall": min_wall,
		"pinned": pinned_once,
		"throw": saw_throw,
		"spin": saw_spin,
		"stuck": saw_stuck,
		"pin_hp_low": pin_hp_low,
		"tri_hp_min": tri_hp_min,
		"cast": tri.skill_cast,
		"hits": tri.hits_dealt,
		"mode": tri.mode,
	}


# 一帧最多能挪多远（按 30fps 的宽松上限算）
func throw_speed_max() -> float:
	return float(tri.throw_speed)


# 球心到场地内壁的距离（已经扣掉自己半径）
func _wall_gap(p: Vector2, r: float) -> float:
	var a: Rect2 = main.ARENA
	return minf(minf(p.x - a.position.x - r, a.end.x - p.x - r),
		minf(p.y - a.position.y - r, a.end.y - p.y - r))


func _run() -> void:
	for _i in 10:
		await physics_frame

	print("=== ① 掷优先：近身（150）只要掷的 CD 好了就该先扔，不是先转圈 ===")
	_build(Vector2(300, 300), Vector2(450, 300))
	var r1 := await _probe(1.2)
	print("   出手 %d 次  掷过=%s  转过=%s" % [
		int(r1["cast"]), str(bool(r1["throw"])), str(bool(r1["spin"]))])
	_check(int(r1["cast"]) >= 1, "近身也出手了")
	_check(bool(r1["throw"]), "近身第一招是【掷】（掷优先）")
	_check(not bool(r1["spin"]), "掷还没进 CD 之前不该改用旋")

	print("=== ② 远距离（500）照样掷，扎中后钉在墙上 ===")
	_build(Vector2(150, 150), Vector2(650, 150))
	var r2 := await _probe(3.0)
	print("   掉血 %.1f  钉住持续 %.2fs  贴墙余量 %.1f" % [
		float(r2["hp"]), float(r2["stun_dur"]), float(r2["wall"])])
	_check(float(r2["hp"]) > 0.0, "刺出能打到人（掉血 %.1f）" % float(r2["hp"]))
	_check(bool(r2["pinned"]), "命中了就该把人钉在墙上")
	_check(float(r2["wall"]) < 6.0, "被钉住时贴着墙（余量 %.1f）" % float(r2["wall"]))

	print("=== ③ 太远（> thrust_range）不该出手 ===")
	_build(Vector2(120, 120), Vector2(1000, 900))
	var r3 := await _probe(1.2)
	print("   出手 %d 次" % int(r3["cast"]))
	_check(int(r3["cast"]) == 0, "射程外不该出手")

	print("=== ④ 禁锢只锁移动：不封技、不拖 CD；到点自己解开 ===")
	_build(Vector2(150, 150), Vector2(650, 150))
	var r4 := await _probe(4.2)
	_check(bool(r4["pinned"]), "这一发确实钉过")
	_check(foe.silence_t <= 0.0, "钉住期间完全没有封技（silence_t=%.2f）" % foe.silence_t)
	_check(is_equal_approx(foe.rate_mult(), 1.0),
		"技能计时没被拖慢（rate_mult=%.2f）" % foe.rate_mult())
	_check(foe.stun_t <= 0.01, "钉到时间自己解开了（残留 %.2f）" % foe.stun_t)
	_check(tri.pin_hp_cur <= 0.01, "放开后戟血清空")

	print("=== ⑤ 没有人真的打到戟，戟血一滴都不许掉 ===")
	# 用户 2026-11-25：「三叉戟自己不会掉磨损，这个是你自作主张了，
	# 把这个每秒自动掉血条删了」「为什么哪怕球没有碰撞伤害三叉戟也会扣血」
	#   → 现在只有 pin_take_hit()（真有招式打上来了）才扣血。
	#   这里的靶子是纯基类、没碰撞伤害也不会出招，它碰不着戟，戟就该一直是满的。
	_build(Vector2(150, 150), Vector2(650, 150), 0.0)
	var r5 := await _probe(2.4)
	print("   戟血最低到 %.1f / %.1f" % [float(r5["pin_hp_low"]), tri.pin_hp])
	_check(bool(r5["stuck"]), "确实钉住过")
	_check(float(r5["pin_hp_low"]) >= tri.pin_hp - 0.01,
		"没人打它 → 戟血没掉（最低 %.1f，满血 %.1f）" % [
			float(r5["pin_hp_low"]), tri.pin_hp])

	print("=== ⑥ 被钉的人真把戟砸断 → 提前自由（不用等钉满）===")
	# 换成真的法战球，把拳头调狠：一拳 40、间隔 0.06 秒 ≈ 600/秒，
	# 100 血的戟半秒就砸开，而钉满要 2.2 秒
	_build_mk(Vector2(150, 150), Vector2(650, 150))
	tri.pin_hp = 100.0
	tri.pin_drain_times = 0.0
	foe.punch_damage = 40.0
	foe.punch_gap = 0.06
	var r6 := await _probe(2.4)
	print("   钉住持续 %.2fs（钉满要 %.1fs）  戟血剩 %.0f" % [
		float(r6["stun_dur"]), tri.pin_time, tri.pin_hp_cur])
	_check(bool(r6["pinned"]), "确实钉住过")
	_check(float(r6["stun_dur"]) < tri.pin_time - 0.3,
		"被提前挣脱了（%.2fs < 钉满 %.1fs）" % [float(r6["stun_dur"]), tri.pin_time])

	print("=== ⑦ 抽血是【按次】结算，不再每帧刷红字 ===")
	_build(Vector2(150, 150), Vector2(650, 150), 0.0)
	tri.pin_drain_times = 1.0       # 一秒只结算 1 次
	tri.pin_drain_dmg = 12.0
	main.floats.clear()
	var r7 := await _probe(2.0)
	print("   同时存在的飘字最多 %d 个（每秒 1 次时应该是 1~3 个）" % int(r7["floats_max"]))
	_check(int(r7["floats_max"]) <= 6,
		"飘字没有刷屏（最多 %d 个）" % int(r7["floats_max"]))

	print("=== ⑧ 抽血次数 / 每次几滴都是分开调的 ===")
	_build(Vector2(150, 150), Vector2(650, 150), 0.0)
	tri.pin_drain_times = 6.0       # 一秒 6 次
	tri.pin_drain_dmg = 3.0         # 每次 3 滴（= 18/秒）
	main.floats.clear()
	var r8b := await _probe(2.0)
	print("   同时存在的飘字最多 %d 个（每秒 6 次时应该明显更多）" % int(r8b["floats_max"]))
	_check(int(r8b["floats_max"]) > int(r7["floats_max"]),
		"调高次数后飘字确实变密（%d > %d）" % [int(r8b["floats_max"]), int(r7["floats_max"])])

	print("=== ⑨ 海皇的回血来自抽血（抽多少回多少） ===")
	_build(Vector2(150, 150), Vector2(650, 150), 0.0)
	tri.hp = tri.max_hp * 0.4       # 先残血，才看得出回血
	tri.pin_drain_times = 4.0
	tri.pin_drain_dmg = 5.0
	tri.pin_leech = 1.0
	var hp0: float = tri.hp
	var r9 := await _probe(2.2)
	print("   海皇 %.0f → %.0f（上限 %.0f）  对方总共挨 %.1f" % [
		hp0, tri.hp, tri.max_hp, float(r9["dmg_taken"])])
	_check(tri.hp > hp0, "钉住期间海皇在回血（%.0f → %.0f）" % [hp0, tri.hp])
	_check(float(r9["dmg_taken"]) > float(tri.thrust_damage) + 1.0,
		"被钉的人被持续抽血（总共 %.1f > 单次 %.1f）" % [
			float(r9["dmg_taken"]), tri.thrust_damage])

	print("=== ⑩ 掷进 CD 之后，近身才改用旋，且三圈打三次 ===")
	_build(Vector2(300, 300), Vector2(450, 300))
	tri.cd_throw = 99.0             # 把掷钉死，逼它只能用旋
	var r8 := await _probe(1.5)
	print("   转过=%s  第一轮命中 %d 次" % [str(bool(r8["spin"])), int(r8["hits"])])
	_check(bool(r8["spin"]), "掷冷却中 → 改用旋")
	_check(int(r8["hits"]) == 3, "三圈应该打三次（实际 %d）" % int(r8["hits"]))

	print("=== ⑪ 技能条：旋 / 掷 各一根，外加一根决战技 ===")
	_build(Vector2(300, 300), Vector2(450, 300))
	await physics_frame
	var bars: Array = tri.hud_skills()
	print("   技能条 %d 根：%s" % [bars.size(), str(bars)])
	_check(bars.size() == 3, "应该有 3 根技能条（旋/掷/决战技，实际 %d）" % bars.size())
	_check(str(bars[0].get("name", "")) == "旋", "第一条是旋")
	_check(str(bars[1].get("name", "")) == "掷", "第二条是掷")
	_check(str(bars[2].get("name", "")) == "决", "第三条是决战技的脱手计时")

	print("=== ⑫ 名字叫海皇 ===")
	_check(tri.display_name == "海皇", "display_name = %s" % tri.display_name)

	print("=== ⑬ 回血必须冒【绿色】数字（用户：你妈的海皇回血的数字呢）===")
	_build(Vector2(150, 150), Vector2(650, 150), 0.0)
	tri.hp = tri.max_hp * 0.4       # 残血才回得动
	tri.pin_drain_times = 2.0
	tri.pin_drain_dmg = 5.0
	tri.pin_leech = 1.0
	main.floats.clear()
	var green_n := 0
	var green_txt := ""
	for _i in 160:
		await physics_frame
		for f in main.floats:
			var c: Color = f.get("col", Color(0.94, 0.26, 0.28))
			var txt := str(f.get("text", ""))
			if txt.begins_with("+") and c.g > c.r + 0.2:
				green_n += 1
				green_txt = txt
	_check(green_n > 0, "回血冒的是绿字（扫到 %d 帧，例：%s）" % [green_n, green_txt])

	print("=== ⑭ 优先索敌：被钉的人的第一个目标变成那把戟 ===")
	_build(Vector2(150, 150), Vector2(650, 150), 0.0)
	var saw_proxy := false
	var proxy_on_weapon := false
	for _i in 260:                  # 跑过 pin_time（2.2s），顺便看放开后有没有摘干净
		await physics_frame
		var pf = foe.pin_foe()
		if tri.mode == 3 and pf != null:
			saw_proxy = true
			var tip: Vector2 = tri.spear_pos + tri.spear_dir * tri._tip_len()
			# 假目标要贴在戟身上（不是海皇球心、也不是场地另一头）
			if pf.pos.distance_to(tip) < 130.0:
				proxy_on_weapon = true
	_check(saw_proxy, "钉住期间挂上了「戟」这个假目标")
	_check(proxy_on_weapon, "假目标就贴在戟身上（挨打的是戟，不是空气）")
	_check(foe.pin_foe() == null, "戟收回去以后假目标自动摘掉")
	_check(foe.pin_by == null, "pin_by 也清干净了")

	print("=== ⑮ 法战球会一直砍戟，戟血因此真的掉 ===")
	_build_mk(Vector2(150, 150), Vector2(650, 150))
	tri.pin_drain_times = 0.0   # 抽血停掉：掉的血只可能来自它真的挥拳打在戟上
	var mk_low := 1.0e9
	var mk_aimed := false
	for _i in 160:
		await physics_frame
		if tri.mode == 3 and tri.pin_hp_max > 0.0:
			mk_low = minf(mk_low, tri.pin_hp_cur)
			var mf = foe._nearest_foe(1.0e9)
			if mf != null and mf == foe.pin_foe():
				mk_aimed = true
	print("   戟血最低 %.1f / %.1f" % [mk_low, tri.pin_hp])
	_check(mk_aimed, "法战球的寻敌结果就是那把戟（优先索敌生效）")
	_check(mk_low < tri.pin_hp - 2.0,
		"挥拳真的打在戟上，戟血掉了 %.1f" % (tri.pin_hp - mk_low))

	print("=== ⑰ 插中之后是被「顶」到墙上的，不是瞬移 ===")
	# 用户 2026-11-25：「应该顺着三叉戟的速度插到墙面，我看你现在做的
	# 像是碰到球直接瞬移到墙上去了」——这条就是钉那个回归的
	_build(Vector2(150, 410), Vector2(620, 410), 0.0)
	var gaps: Array = []
	var max_step := 0.0
	var prev: Vector2 = foe.pos
	var saw_drag := false
	for _i in 300:
		await physics_frame
		if tri.drag_hit != null:
			saw_drag = true
			gaps.append(_wall_gap(foe.pos, foe.radius))
			max_step = maxf(max_step, foe.pos.distance_to(prev))
		prev = foe.pos
	print("   拖行采样 %d 帧  离墙 %s  单帧最大位移 %.1f" % [
		gaps.size(),
		("%.0f → %.0f" % [float(gaps[0]), float(gaps[gaps.size() - 1])]) if gaps.size() >= 2 else "—",
		max_step])
	_check(saw_drag, "命中之后确实进了一段「拖行」")
	_check(gaps.size() >= 3, "拖行至少跨了几帧（不是一帧到位）")
	if gaps.size() >= 2:
		_check(float(gaps[0]) > 80.0, "拖行起点离墙还有 %.0f，不是已经贴上了" % float(gaps[0]))
		_check(float(gaps[gaps.size() - 1]) < 4.0, "拖行终点贴到墙上（余量 %.1f）" % float(gaps[gaps.size() - 1]))
	# 一帧最多走 throw_speed * dt（留 2 倍余量：物理帧可能掉帧）
	var cap: float = throw_speed_max() / 30.0
	_check(max_step > 0.0 and max_step <= cap,
		"单帧位移 %.1f ≤ 上限 %.0f（没有瞬移）" % [max_step, cap])

	print("=== ⑱ 海皇自己照样会挨打（不许无敌）===")
	# 用户 2026-11-25：「为什么海皇不扣血了，变成无敌得了」
	# 根因：main.damage 开头用 has_method("pin_take_hit") 认「戟的假目标」，
	# 可海皇本体自己也实现了 pin_take_hit()（它是收伤害的那一头），
	# 于是海皇挨的每一下都被拐进戟血条，本体一滴血不掉 = 无敌。
	_build(Vector2(300, 400), Vector2(700, 400), 0.0)
	var h0: float = tri.hp
	main.damage(tri, 10.0, foe)
	_check(is_equal_approx(tri.hp, h0 - 10.0),
		"直接打海皇：%.1f → %.1f（应该掉 10）" % [h0, tri.hp])
	# 没钉人的时候挨打也一样，别只在 IDLE 里对
	for _i in 260:
		await physics_frame
		# 让它钉上
		if tri.mode == 3:
			break
	var h1: float = tri.hp
	var pin_before: float = tri.pin_hp_cur
	main.damage(tri, 10.0, foe)
	_check(is_equal_approx(tri.hp, h1 - 10.0),
		"钉着人的时候打海皇：%.1f → %.1f（应该掉 10）" % [h1, tri.hp])
	_check(is_equal_approx(tri.pin_hp_cur, pin_before),
		"打海皇本体【不该】扣戟的血（戟血 %.1f 没动）" % tri.pin_hp_cur)
	# 反过来：打假目标，扣的是戟血，不是海皇本体
	if tri.pin_victim_proxy != null:
		var h2: float = tri.hp
		var p2: float = tri.pin_hp_cur
		main.damage(tri.pin_victim_proxy, 10.0, foe)
		_check(is_equal_approx(tri.hp, h2),
			"打戟不扣海皇的血（海皇 %.1f 没动）" % tri.hp)
		_check(tri.pin_hp_cur < p2,
			"打戟扣的是戟血（%.1f → %.1f）" % [p2, tri.pin_hp_cur])

	print("=== ⑯ 参数不再卡人：填 1 就是 1 ===")
	var stuck: Array = []
	for d in tri.param_defs():
		if str(d.get("type", "")) != "num":
			continue
		var mn := float(d.get("min", 0.0))
		var mx := float(d.get("max", 99999.0))
		if mn <= 1.0 and mx >= 1.0:
			# main._num_field 现在只做「裁上下限 + 收三位小数」，不再吸附步长
			if not is_equal_approx(clampf(snappedf(1.0, 0.001), mn, mx), 1.0):
				stuck.append(str(d.get("key")))
	_check(stuck.is_empty(), "所有覆盖 1 的数字项都填得进 1（卡住的：%s）" % str(stuck))
	# 用户点名的那两项：± 按钮也得能走到 1（步长不能还是 2）
	var step_ok := true
	for d in tri.param_defs():
		if str(d.get("key", "")) in ["ult_cost", "ult_need", "pin_hp"]:
			if float(d.get("step", 1.0)) > 1.0:
				step_ok = false
	_check(step_ok, "戟的血/抽血次数这几项的步长 ≤ 1（点 + 也能到 1）")

	print("=== ⑲ 决战技：戟脱手累计够秒数 → 一次扣一大管血、进嗜血 ===")
	# 用户 2026-11-25：「决战技由三叉戟插到人身上的时间、海皇手上没有三叉戟的
	# 时间为依据，一旦累计脱手时间达到 40 秒就释放」+「一次性扣一大管血」
	_build(Vector2(150, 150), Vector2(650, 150))
	tri.pin_drain_times = 0.0
	tri.ult_need = 1.0             # 缩到 1 秒，仿真才跑得动
	tri.ult_cost = 25.0
	tri.ult_time = 5.0
	# ⚠ 2026-11-25 新增了「回程切人」和「大招里命中回血」：这两条会在这条用例里
	#   悄悄把血补回去，把「扣了多少」这笔账搅浑。只验扣血，所以先关掉。
	tri.back_damage = 0.0
	tri.ult_spin_heal = 0.0
	var hp_u: float = tri.hp
	var saw_ult := false
	var off_at_ult := -1.0
	for _i in 240:
		await physics_frame
		if tri.ult_active and not saw_ult:
			saw_ult = true
			off_at_ult = tri.ult_off
			break
	print("   海皇 %.0f → %.0f（应扣 %.0f）  触发时脱手计时 %.2f" % [
		hp_u, tri.hp, tri.ult_cost, off_at_ult])
	_check(saw_ult, "脱手攒够 %.0f 秒就放出了决战技" % tri.ult_need)
	_check(absf((hp_u - tri.hp) - tri.ult_cost) < 0.6,
		"一次扣了一大管血（掉了 %.0f，应 %.0f）" % [hp_u - tri.hp, tri.ult_cost])
	_check(tri.blood_puffs.size() > 0, "起手冒血雾")

	print("=== ⑳ 嗜血：伤害线性衰减、回血翻倍、期间不投掷 ===")
	var mult_full: float = tri._ult_mult()
	tri.ult_t = tri.ult_len * 0.5
	var mult_half: float = tri._ult_mult()
	tri.ult_t = 0.0
	var mult_end: float = tri._ult_mult()
	print("   伤害倍率：开场 %.2f → 中段 %.2f → 结束 %.2f" % [
		mult_full, mult_half, mult_end])
	_check(absf(mult_full - (1.0 + tri.ult_boost)) < 0.02,
		"开场就是 +%.0f%%" % (tri.ult_boost * 100.0))
	_check(absf(mult_half - (1.0 + tri.ult_boost * 0.5)) < 0.05,
		"中段正好掉到一半（线性衰减）")
	_check(absf(mult_end - 1.0) < 0.02, "结束时加成归零")
	# 回血倍率：嗜血里 heal 一个定量，应该按 ult_heal_mul 放大
	tri.ult_active = true
	tri.ult_t = tri.ult_len
	tri.ult_heal_mul = 3.0
	tri.hp = 20.0
	var got_ult: float = tri.heal(10.0)
	tri.ult_active = false
	tri.hp = 20.0
	var got_norm: float = tri.heal(10.0)
	print("   回 10 点血：嗜血里 %.0f，平时 %.0f" % [got_ult, got_norm])
	_check(absf(got_ult - got_norm * tri.ult_heal_mul) < 0.6,
		"嗜血期间回血 ×%.1f" % tri.ult_heal_mul)

	# 2026-11-25 用户：「在大招期间变为可投掷」——大招里掷照扔
	#   （命中之后先钉一下再自旋收回，细节在 ㉜ 单独验）
	_build(Vector2(300, 300), Vector2(450, 300))
	tri.cd_throw = 0.0
	tri.cd_spin = 0.0
	tri.ult_active = true
	tri.ult_time = 30.0
	tri.ult_t = 30.0
	tri.ult_len = 30.0
	tri.ult_need = 999.0           # 别在测试里又触发一次
	tri.back_damage = 0.0          # 回程切人先关，只看投掷这一发
	var r20 := await _probe(1.6)
	print("   嗜血中：掷过=%s" % str(bool(r20["throw"])))
	_check(bool(r20["throw"]), "嗜血期间照常投掷（不再是禁用）")

	print("=== ㉑ 嗜血结束那一瞬间立刻补一记投掷 ===")
	_build(Vector2(150, 150), Vector2(650, 150))
	tri.pin_drain_times = 0.0
	tri.ult_active = true
	tri.ult_time = 0.4
	tri.ult_t = 0.4
	tri.ult_len = 0.4
	tri.ult_need = 999.0
	var threw_after := false
	for _i in 120:
		await physics_frame
		if not tri.ult_active and tri.mode == 2:   # THROW
			threw_after = true
			break
	print("   嗜血结束 → 掷出中=%s（结束那一帧加成已清：%.2f）" % [
		str(threw_after), tri._ult_mult()])
	_check(threw_after, "结束的瞬间立刻补了一记投掷")
	_check(absf(tri._ult_mult() - 1.0) < 0.02, "补的那一记已经是常态伤害（加成已清）")

	print("=== ㉒ 旧「血祭」已拆：出招不再自扣血、也不再靠命中回血 ===")
	_build(Vector2(300, 300), Vector2(450, 300))
	tri.cd_throw = 99.0            # 只让它用旋
	tri.pin_drain_times = 0.0
	tri.ult_need = 999.0           # 别让决战技掺进来
	tri.hp = 40.0
	var hp_f: float = tri.hp
	var r22 := await _probe(1.8)
	print("   海皇 %.0f → %.0f；对方挨了 %.1f" % [hp_f, tri.hp, foe.dmg_taken])
	_check(absf(tri.hp - hp_f) < 0.6, "出招不再自扣血、命中也不再回血（血量没动）")
	_check(absf(foe.dmg_taken - 3.0 * tri.spin_damage) < 0.6,
		"伤害就是原值，没有额外增伤（挨了 %.1f，应 %.1f）" % [
			foe.dmg_taken, 3.0 * tri.spin_damage])

	print("=== ㉓ 开局投掷在 CD 里（用户：默认开局投掷处于 cd）===")
	_build(Vector2(300, 300), Vector2(450, 300))
	tri.start_throw_cd = 5.0
	tri.on_spawn()
	print("   开局 cd_throw = %.2f（start_throw_cd = %.1f）" % [tri.cd_throw, tri.start_throw_cd])
	_check(is_equal_approx(tri.cd_throw, tri.start_throw_cd),
		"开局掷的冷却 = start_throw_cd（%.2f）" % tri.cd_throw)
	tri.start_throw_cd = 0.0
	tri.on_spawn()
	_check(is_equal_approx(tri.cd_throw, 0.0), "把它调 0 → 开局就能扔")

	print("=== ㉔ 大招期间：旋会自扣血、命中会回血；常态不扣不回 ===")
	_build(Vector2(300, 300), Vector2(450, 300))
	tri.cd_throw = 99.0            # 只用旋
	tri.pin_drain_times = 0.0
	tri.ult_need = 999.0           # 别让决战技自己触发
	tri.ult_active = true
	tri.ult_time = 30.0
	tri.ult_t = 30.0
	tri.ult_len = 30.0
	tri.ult_spin_cost = 10.0
	tri.ult_spin_heal = 5.0
	tri.ult_heal_mul = 1.0         # 只看「扣多少、回多少」，倍率单独验
	tri.ult_boost = 0.0            # 也不掺增伤
	# ⚠ 攻速先归 1：大招默认翻倍，100 帧里会转两轮，扣/回的次数就不止「一轮三圈」了。
	#   攻速单独在 ㉖ 里验，这里只验「扣一次、每圈回一次」这笔账
	tri.ult_speed_mul = 1.0
	tri.hp = 40.0
	var hp_g: float = tri.hp
	for _i in 100:                 # 等三圈转完
		await physics_frame
	print("   海皇 %.0f → %.0f（扣 10、三圈各回 5 → 应该 45）" % [hp_g, tri.hp])
	_check(absf(tri.hp - (hp_g - 10.0 + 3.0 * 5.0)) < 0.6,
		"大招旋：扣血与三次命中回血都对得上（%.0f）" % tri.hp)

	print("=== ㉕ 常态旋不扣血、也不回血 ===")
	_build(Vector2(300, 300), Vector2(450, 300))
	tri.cd_throw = 99.0
	tri.pin_drain_times = 0.0
	tri.ult_need = 999.0
	tri.ult_spin_cost = 10.0
	tri.ult_spin_heal = 5.0
	tri.ult_speed_mul = 1.0        # 同上：这里只看常态速度下的一轮
	tri.hp = 40.0
	var hp_h: float = tri.hp
	for _i in 100:
		await physics_frame
	print("   海皇 %.0f → %.0f（常态应该一动不动）" % [hp_h, tri.hp])
	_check(absf(tri.hp - hp_h) < 0.6, "常态旋不扣血也不回血（%.0f）" % tri.hp)

	print("=== ㉖ 大招期间 CD 减半 ===")
	_build(Vector2(300, 300), Vector2(450, 300))
	var cm_norm: float = tri.cd_mul()
	tri.ult_active = true
	tri.ult_t = 30.0
	tri.ult_len = 30.0
	tri.ult_need = 999.0
	var cm_ult: float = tri.cd_mul()
	tri.ult_speed_mul = 3.0
	var cm_ult3: float = tri.cd_mul()
	print("   CD 倍率：常态 %.2f → 大招 %.2f（参数改 3 时 %.2f）" % [
		cm_norm, cm_ult, cm_ult3])
	_check(is_equal_approx(cm_norm, 1.0), "常态 CD 照常")
	_check(is_equal_approx(cm_ult, 0.5), "大招期间 CD 减半（×0.5）")
	_check(is_equal_approx(cm_ult3, 1.0 / 3.0), "参数改成 3 → CD ×1/3（可调）")

	# 真的接一次：大招里转完一轮，cd_spin 应该是 spin_cd 的一半
	_build(Vector2(300, 300), Vector2(450, 300))
	tri.cd_throw = 99.0
	tri.pin_drain_times = 0.0
	tri.ult_need = 999.0
	tri.ult_active = true
	tri.ult_time = 60.0
	tri.ult_t = 60.0
	tri.ult_len = 60.0
	tri.ult_speed_mul = 2.0
	var cd_seen := -1.0
	var prev_cd := 0.0
	var saw_spin := false
	for _i in 200:
		await physics_frame
		if tri.mode == 1:      # SPIN
			saw_spin = true
		# 必须【先进过旋】再抓 cd_spin 的跳变，否则会抓到开局那 0.4 秒缓冲
		if saw_spin and tri.cd_spin > prev_cd + 0.05:
			cd_seen = tri.cd_spin
			break
		prev_cd = tri.cd_spin
	print("   大招里旋完 → cd_spin = %.2f（spin_cd %.2f 的一半）" % [cd_seen, tri.spin_cd])
	_check(absf(cd_seen - tri.spin_cd * 0.5) < 0.15,
		"冷却真的是减半（%.2f）" % cd_seen)

	print("=== ㉗ 开大招那一瞬间先把戟收回来 ===")
	_build(Vector2(150, 150), Vector2(650, 150))
	tri.pin_drain_times = 0.0
	tri.ult_need = 999.0
	# 手动把它推进「飞出去」状态
	tri.mode = 2                 # THROW
	tri.mode_t = 0.0
	tri.spear_pos = tri.pos
	tri.spear_dir = Vector2.RIGHT
	var mode_before: int = tri.mode
	tri._begin_ult()
	print("   放大招前 mode=%d（THROW）→ 放大招后 mode=%d（BACK 才是收回）" % [
		mode_before, tri.mode])
	_check(tri.mode == 4, "开大招时戟立刻进入收回（BACK）")
	_check(tri.ult_active, "大招也确实开了")

	print("=== ㉘ 血不够付大招：不扣血、没有增伤，其它效果照常 ===")
	_build(Vector2(300, 300), Vector2(450, 300))
	tri.pin_drain_times = 0.0
	tri.ult_need = 0.01
	tri.ult_cost = 50.0
	tri.ult_boost = 2.0
	tri.ult_heal_mul = 3.0
	tri.hp = 20.0                # 20 < 50，付不起
	# 同上：回程切人的吸血会把血补回来，这条只验「付不起就别扣」
	tri.back_damage = 0.0
	tri.ult_spin_heal = 0.0
	var hp_i: float = tri.hp
	for _i in 30:
		await physics_frame
		if tri.ult_active:
			break
	print("   海皇 %.0f → %.0f（付不起 → 应该一点不扣）  增伤倍率 %.2f" % [
		hp_i, tri.hp, tri._ult_mult()])
	_check(tri.ult_active, "照样进了大招")
	_check(absf(tri.hp - hp_i) < 0.6, "血不够 → 一滴都不扣（%.0f）" % tri.hp)
	_check(absf(tri._ult_mult() - 1.0) < 0.02, "没有增伤（倍率 %.2f）" % tri._ult_mult())
	# 其它效果照常：回血倍率还在
	tri.hp = 20.0
	var got_ult2: float = tri.heal(10.0)
	print("   回 10 点血 → 实际 %.0f（应 30，倍率照常）" % got_ult2)
	_check(absf(got_ult2 - 30.0) < 0.6, "回血倍率照常生效")
	_check(is_equal_approx(tri.cd_mul(), 0.5), "CD 减半照常生效")

	print("=== ㉙ 收回那一段：自旋回家、路上切人、末端正好落在待机角 ===")
	# 用户 2026-11-25：「三叉戟回来时，以自旋的样子回到海皇手中，
	# 在旋转路上碰到敌人造成一次伤害，从钉在墙上到戟回来到手里整个过程流畅」
	_build(Vector2(150, 400), Vector2(650, 400))
	tri.pin_drain_times = 0.0
	tri.ult_need = 999.0
	tri.thrust_cd = 2.4
	tri.back_speed = 700.0
	tri.back_damage = 6.0
	# 手动钉住，然后召回，让它在回程里从【靶子身上】穿过去
	tri.thrust_hit = foe
	var d0 := Vector2.RIGHT
	var tip0: Vector2 = tri._pin_to_wall(foe, d0)
	tri._lodge(tip0, 30.0, true)
	tri.spear_dir = d0
	tri.spear_pos = tip0 - d0 * tri._tip_now()
	tri.mode = 3
	tri.mode_t = 0.0
	var dmg_before: float = foe.dmg_taken
	var dist0: float = tri.spear_pos.distance_to(tri.pos)
	tri._recall()
	print("   距离 %.0f，按 %.0f 像素/秒收 → 预计 %.2f 秒，实际 %.2f 秒" % [
		dist0, tri.back_speed, dist0 / tri.back_speed, tri.spear_back_dur])
	_check(absf(tri.spear_back_dur - clampf(dist0 / tri.back_speed, 0.08, 4.0)) < 0.001,
		"回程时长 = 距离 / 圆心移动速度")
	_check(tri.mode == 4, "进入了收回（BACK）")
	# 回程的朝向必须一直在变（不能是平移），而且角速度要和近战一样
	var angs: Array = []
	var times: Array = []
	var saw_hit := false
	for _i in 400:
		await physics_frame
		if tri.mode == 4:
			angs.append(tri.back_ang)
			times.append(tri.spear_back_t)
		if foe.dmg_taken > dmg_before + 0.01:
			saw_hit = true
		if tri.mode == 0:
			break
	var swept: float = 0.0
	for i in range(1, angs.size()):
		swept += absf(wrapf(float(angs[i]) - float(angs[i - 1]), -PI, PI))
	# 实测角速度 = 总转角 / 总时长，和 _spin_rate() 比
	var dur_seen: float = float(times[times.size() - 1]) - float(times[0]) if times.size() >= 2 else 0.0
	var rate_seen: float = swept / maxf(dur_seen, 0.001)
	var rate_want: float = tri._spin_rate()
	print("   回程采样 %d 帧，转过 %.2f rad，实测角速度 %.1f（近战 %.1f）" % [
		angs.size(), swept, rate_seen, rate_want])
	_check(absf(rate_seen - rate_want) / maxf(rate_want, 0.01) < 0.10,
		"回程转速和近战旋转一致（%.1f vs %.1f）" % [rate_seen, rate_want])
	_check(saw_hit, "回程路上切到了人（掉了 %.1f）" % (foe.dmg_taken - dmg_before))
	_check(tri.mode == 0, "已经回到待机（IDLE）")
	_check(is_equal_approx(tri.cd_throw, tri.thrust_cd), "掷的冷却照常开始走")

	print("=== ㉚ 回程切人：整段只算一次 + 大招里能回血 ===")
	_build(Vector2(150, 400), Vector2(650, 400))
	tri.pin_drain_times = 0.0
	tri.ult_need = 999.0
	tri.back_speed = 900.0
	tri.back_damage = 7.0
	tri.thrust_hit = foe
	var d1 := Vector2.RIGHT
	var tip1: Vector2 = tri._pin_to_wall(foe, d1)
	tri._lodge(tip1, 30.0, true)
	tri.spear_dir = d1
	tri.spear_pos = tip1 - d1 * tri._tip_now()
	tri.mode = 3
	tri.mode_t = 0.0
	var dmg1: float = foe.dmg_taken
	tri._recall()
	for _i in 200:
		await physics_frame
		if tri.mode == 0:
			break
	var got_dmg: float = foe.dmg_taken - dmg1
	print("   回程总共切掉 %.1f（单次 %.1f，应该只算一次）" % [got_dmg, tri.back_damage])
	_check(absf(got_dmg - tri.back_damage) < 0.6,
		"同一个人整段回程只吃一下（%.1f）" % got_dmg)

	# 大招里回程切人 → 回血
	_build(Vector2(150, 400), Vector2(650, 400))
	tri.pin_drain_times = 0.0
	tri.ult_need = 999.0
	tri.ult_time = 60.0
	tri.ult_t = 60.0
	tri.ult_len = 60.0
	tri.ult_active = true
	tri.ult_heal_mul = 1.0
	tri.back_speed = 900.0
	tri.back_damage = 7.0
	tri.ult_spin_heal = 5.0
	tri.hp = 40.0
	tri.thrust_hit = foe
	var d2 := Vector2.RIGHT
	var tip2: Vector2 = tri._pin_to_wall(foe, d2)
	tri._lodge(tip2, 30.0, true)
	tri.spear_dir = d2
	tri.spear_pos = tip2 - d2 * tri._tip_now()
	tri.mode = 3
	tri.mode_t = 0.0
	var hp_b4: float = tri.hp
	tri._recall()
	for _i in 200:
		await physics_frame
		if tri.mode == 0 or tri.mode == 1:
			break
	print("   大招里回程切人：海皇 %.0f → %.0f（应回 %.1f）" % [
		hp_b4, tri.hp, tri.ult_spin_heal])
	_check(tri.hp > hp_b4 + 0.5, "回程切人的伤害在大招期间能回血（%.0f → %.0f）" % [
		hp_b4, tri.hp])

	print("=== ㉛ 掷命中：常态当场回一大口血 ===")
	# 用户 2026-11-25：「投掷：击中人立刻回大量血」
	_build(Vector2(150, 400), Vector2(650, 400))
	tri.pin_drain_times = 0.0
	tri.ult_need = 999.0
	tri.back_damage = 0.0
	tri.thrust_heal = 15.0
	tri.hp = 40.0
	tri.cd_throw = 0.0
	var hp_t: float = tri.hp
	var hp_peak: float = hp_t
	for _i in 200:
		await physics_frame
		# 等它真的扎进去（STUCK）：THROW 只是「正在飞」，那时还没命中
		if tri.mode == 3:
			hp_peak = maxf(hp_peak, tri.hp)
			break
	hp_peak = maxf(hp_peak, tri.hp)
	print("   海皇 %.0f → %.0f（应回 %.1f）" % [hp_t, hp_peak, tri.thrust_heal])
	_check(absf(hp_peak - (hp_t + tri.thrust_heal)) < 0.6,
		"掷中当场回了 %.1f 血" % tri.thrust_heal)

	print("=== ㉜ 大招里的掷：先死死钉在墙上 → 延迟 → 再自旋收回 ===")
	# 2026-11-26 用户：「大招状态，应该是插到人死死的把人定在墙上，
	#   然后短暂的延迟再旋转收回来」
	_build(Vector2(150, 400), Vector2(650, 400))
	tri.pin_drain_times = 0.0
	tri.ult_need = 999.0
	tri.ult_active = true
	tri.ult_time = 60.0
	tri.ult_t = 60.0
	tri.ult_len = 60.0
	tri.ult_heal_mul = 1.0         # 只看「回了几口」，倍率单独验
	tri.back_damage = 0.0
	tri.thrust_heal = 12.0
	tri.ult_pin_delay = 0.5
	tri.pin_time = 2.2             # 常态钉 2.2，大招里应该只钉 0.5
	tri.cd_throw = 0.0
	tri.hp = 30.0
	var hp_u2: float = tri.hp
	var saw_stuck := false
	var saw_back := false
	var stuck_span := 0.0          # 实测钉了多少秒
	for _i in 300:
		await physics_frame
		if tri.mode == 3:          # STUCK = 死死钉在墙上
			saw_stuck = true
			stuck_span += 1.0 / 60.0
		if tri.mode == 4:          # BACK = 自旋收回
			saw_back = true
		if saw_back and tri.mode == 0:
			break
	print("   海皇 %.0f → %.0f  钉了 %.2f 秒（应为 %.2f）  钉过=%s  随后自旋回=%s" % [
		hp_u2, tri.hp, stuck_span, tri.ult_pin_delay, str(saw_stuck), str(saw_back)])
	_check(saw_stuck, "大招里掷中之后先把人死死钉在墙上")
	_check(saw_back, "钉完之后再自旋收回来")
	_check(absf(stuck_span - tri.ult_pin_delay) < 0.18,
		"钉住的时长走的是大招那一条（%.2f ≈ %.2f，不是 pin_time %.1f）" % [
			stuck_span, tri.ult_pin_delay, tri.pin_time])
	_check(tri.hp > hp_u2 + 0.5, "命中当场回了血（%.0f → %.0f）" % [hp_u2, tri.hp])

	print("")
	if fails == 0:
		print("全部 %d 项通过" % total)
	else:
		print("❌ %d / %d 项失败" % [fails, total])
	quit()
