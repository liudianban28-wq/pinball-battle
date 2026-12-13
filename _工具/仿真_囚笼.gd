extends SceneTree

# ═══════════════════════════════════════════════════════════════
#  囚笼球自检
#     "...godot.exe" --headless --path "D:\我的项目\弹球对战" \
#         --script "res://_工具/仿真_囚笼.gd"
#
#  ⚠ 用沙盘存档，真名单一个字节都不碰
# ═══════════════════════════════════════════════════════════════

const CAGE := preload("res://balls/cage.gd")
const SANDBOX := "user://_仿真_囚笼_roster.json"

var main = null
var ok_n := 0
var bad_n := 0
var a = null          # 囚笼球
var e = null          # 沙包（敌人）


func _ok(cond: bool, msg: String) -> void:
	if cond:
		ok_n += 1
		print("  ✅ ", msg)
	else:
		bad_n += 1
		print("  ❌ ", msg)


func _initialize() -> void:
	var dst := ProjectSettings.globalize_path(SANDBOX)
	if FileAccess.file_exists(SANDBOX):
		DirAccess.remove_absolute(dst)
	var src := ProjectSettings.globalize_path("user://roster.json")
	if FileAccess.file_exists("user://roster.json"):
		DirAccess.copy_absolute(src, dst)
	main = load("res://main.tscn").instantiate()
	main.save_path = SANDBOX          # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _adv(frames: int) -> void:
	for _i in frames:
		main._physics_process(1.0 / 60.0)
		# 每帧清掉「长时间无接触就随机转个方向」的兜底，否则测到一半球自己拐弯
		main.no_hit = 0.0


func _field():
	if a == null or a.field_ref == null:
		return null
	return a.field_ref.get_ref()


# 把一颗球挪到角落里定住：测另一边的时候最怕两颗球自己撞上，
# 掉的接触伤害会混进血量断言里（上一轮就是这么误判的）
func _park(b, at: Vector2) -> void:
	b.pos = at
	b.vel = Vector2.ZERO
	b.travel_speed = 0.0
	if float(b.max_hp) > 9000.0:
		b.hp = 99999.0
	else:
		b.hp = float(b.max_hp)


func _run() -> void:
	await process_frame
	await process_frame

	# ─────────────────────────────────────────── ① 造球
	print("\n── ① 造球 ──")
	a = CAGE.new()
	a.team = 1
	# 沙包也用囚笼球：它没有自己的速度状态机（石头球 run_speed 一停就再也滚不起来，
	# 那样测出来的"球不动"是沙包的问题，不是笼子的问题）。cage_count = 0 让它一个笼子都不砸。
	e = CAGE.new()
	e.team = 2
	e.cage_count = 0.0
	e.max_hp = 99999.0
	e.hp = 99999.0
	e.travel_speed = 0.0
	main.balls = [a, e]
	main.start_battle()
	await process_frame

	_ok(a != null and is_instance_valid(a) and a.alive, "囚笼球造出来了")
	_ok(String(a.display_name) == "囚笼球", "名字 = 囚笼球（实际 %s）" % a.display_name)
	_ok(absf(float(a.radius) - 60.0) < 0.01, "半径 60（实际 %.0f）" % a.radius)
	_ok(float(a.max_hp) == 110.0, "满血 110（实际 %.0f）" % a.max_hp)
	var f = _field()
	_ok(f != null, "开局就挂上了笼子阵地道具")
	_ok(f != null and f.cages.is_empty(), "开局场上一只笼子都没有")

	# ─────────────────────────────────────────── ② 第一轮砸笼
	print("\n── ② 开局按 spawn_delay 砸第一轮 ──")
	a.cage_count = 3.0
	a.cage_min_radius = 120.0
	a.cage_max_radius = 170.0
	a.spawn_interval = 5.0
	a.spawn_delay = 0.5
	a.cage_lifetime = 20.0
	a.slam_time = 0.3
	a.min_impact = 20.0
	a.wall_damage = 8.0
	a.wall_heal = 4.0
	a.on_spawn()
	f = _field()              # on_spawn 清了 field_ref，_field() 按 owner 找回来
	f.cages.clear()
	a.cool_t = 5.0 - 0.5      # 差 0.5 秒起手

	_adv(20)                   # 0.33 秒，还没到
	_ok(f.cages.size() == 0, "0.33 秒时还没砸（实际 %d 只）" % f.cages.size())
	_adv(20)                   # 累计 0.66 秒 > 0.5
	var first_n: int = f.cages.size()
	_ok(first_n >= 1 and first_n <= 3, "过了 0.5 秒砸下 1~3 只（实际 %d 只）" % first_n)
	_ok(a.skill_cast == 1, "砸一轮 = skill_cast 1（实际 %d）" % a.skill_cast)
	_ok(absf(float(a.cool_t)) < 0.2, "砸完冷却归零（实际 %.2f）" % a.cool_t)

	# ─────────────────────────────────────────── ②b 半径随机
	print("\n── ②b 半径在 [下限, 上限] 里随机 ──")
	var rs: Array = []
	var inrange := true
	for _k in 6:
		f.cages.clear()
		a.cool_t = 5.0
		_adv(2)
		for cg in f.cages:
			rs.append(snappedf(float(cg["r"]), 0.1))
			if float(cg["r"]) < 119.5 or float(cg["r"]) > 170.5:
				inrange = false
	_ok(rs.size() >= 6, "六轮都砸出了笼子（实际 %d 只）" % rs.size())
	_ok(inrange, "半径全部落在 [120, 170] 里 %s" % str(rs))
	var spread: bool = false
	for i in range(1, rs.size()):
		if absf(float(rs[i]) - float(rs[0])) > 1.0:
			spread = true
	_ok(spread, "半径确实在摇，不是每只都一样")

	# 上下限填成同一个数 → 正好就是那个数
	a.cage_min_radius = 155.0
	a.cage_max_radius = 155.0
	f.cages.clear()
	a.cool_t = 5.0
	_adv(2)
	var all_eq := true
	for cg in f.cages:
		if absf(float(cg["r"]) - 155.0) > 0.01:
			all_eq = false
	_ok(all_eq and f.cages.size() > 0, "上下限填同一个数时半径正好 = 155")

	# ─────────────────────────────────────────── ②c 每轮数量随机
	print("\n── ②c 每轮落几只：随机 1 ~ 上限 ──")
	a.spawn_interval = 0.3
	a.cage_count = 4.0
	a.cage_lifetime = 20.0
	a.cage_min_radius = 90.0
	a.cage_max_radius = 110.0
	var got: Array = []
	var all_in := true
	for _k in 24:
		f.cages.clear()
		a.cool_t = 0.3
		_adv(2)
		var nn: int = f.cages.size()
		got.append(nn)
		if nn < 1 or nn > 4:
			all_in = false
	_ok(all_in, "24 轮数量全在 [1, 4] 里 %s" % str(got))
	var has1: bool = got.has(1)
	var has3: bool = false
	for v in got:
		if int(v) >= 3:
			has3 = true
	_ok(has1 and has3, "既出过 1 只也出过 3 只以上（真随机，不是每轮都砸满）")

	# 上限 = 1 → 每轮正好 1 只
	a.cage_count = 1.0
	var all_one := true
	for _k in 8:
		f.cages.clear()
		a.cool_t = 0.3
		_adv(2)
		if f.cages.size() != 1:
			all_one = false
	_ok(all_one, "上限填 1 时每轮正好 1 只")

	# 上限 = 0 → 一只都不砸，也不记施法
	a.cage_count = 0.0
	f.cages.clear()
	a.skill_cast = 0
	a.cool_t = 0.3
	_adv(2)
	_ok(f.cages.size() == 0 and a.skill_cast == 0, "上限填 0 时一只都不砸、也不记施法")
	a.cage_count = 3.0
	a.spawn_interval = 5.0        # 还原，③ 靠 cool_t = 5.0 手动触发，别自动连砸
	f.cages.clear()

	# ─────────────────────────────────────────── ③ 整只笼子在场地里
	print("\n── ③ 笼子整只落在场地里，且互不重叠 ──")
	a.cage_min_radius = 120.0
	a.cage_max_radius = 260.0
	a.cage_count = 4.0
	var all_inside := true
	var no_overlap := true
	for _k in 8:
		f.cages.clear()
		a.cool_t = 5.0
		_adv(2)
		var ar: Rect2 = main.ARENA
		for cg in f.cages:
			var c: Vector2 = cg["c"]
			var r: float = float(cg["r"])
			if c.x - r < ar.position.x - 0.5 or c.x + r > ar.end.x + 0.5 \
					or c.y - r < ar.position.y - 0.5 or c.y + r > ar.end.y + 0.5:
				all_inside = false
		for i in range(f.cages.size()):
			for j in range(i + 1, f.cages.size()):
				var ci: Vector2 = f.cages[i]["c"]
				var cj: Vector2 = f.cages[j]["c"]
				# 一次都不许叠：圆心距必须 ≥ 两个半径之和 + 26px 间隙
				var need: float = float(f.cages[i]["r"]) + float(f.cages[j]["r"]) + 25.0
				if ci.distance_to(cj) < need:
					no_overlap = false
	_ok(all_inside, "八轮砸下来没有一只是半个身子在场地外的")
	_ok(no_overlap, "笼子之间一次都没叠过（含 18px 间隙）")

	# ─────────────────────────────────────────── ③b 叠了就随机消失一个
	print("\n── ③b 硬把叠在一起的笼子塞进去：随机消失一个 ──")
	var cc := Vector2(380.0, 380.0)
	var bad := 0
	var new_alive := 0
	var old_alive := 0
	for _k in 40:
		f.cages.clear()
		f.add_cage(cc, 120.0, 0.0, 20.0, main)
		f.add_cage(cc + Vector2(40.0, 0.0), 120.0, 0.0, 20.0, main)
		if f.cages.size() != 1:
			bad += 1
		elif Vector2(f.cages[0]["c"]) == cc + Vector2(40.0, 0.0):
			new_alive += 1
		else:
			old_alive += 1
	_ok(bad == 0, "40 次硬塞重叠的，一次都没剩下两只（违规 %d 次）" % bad)
	_ok(new_alive > 0 and old_alive > 0, "消失的是随机那一只（新的活 %d 次 / 旧的活 %d 次）" % [new_alive, old_alive])
	# 离得远的两只不该被误杀
	f.cages.clear()
	f.add_cage(cc, 120.0, 0.0, 20.0, main)
	f.add_cage(cc + Vector2(400.0, 0.0), 120.0, 0.0, 20.0, main)
	_ok(f.cages.size() == 2, "隔得远的两只都留着（实际 %d 只）" % f.cages.size())
	f.cages.clear()

	# ─────────────────────────────────────────── ③c 两颗囚笼球之间也不许叠
	# ⚠ 上一版只查自己那条阵地，4 颗囚笼球各砸各的 → 叠成一坨（用户截图抓到）
	print("\n── ③c 两颗囚笼球的笼子也不许叠 ──")
	var err_self := 0
	var both_count := 0
	var own_alive := 0
	var foe_alive := 0
	for _k in 30:
		f.cages.clear()
		if e.field_ref != null and e.field_ref.get_ref() != null:
			e.field_ref.get_ref().cages.clear()
		var ef = e.field_ref.get_ref() if e.field_ref != null else null
		if ef == null:
			continue
		# a 先摆一只，e 再摆一只几乎重合的
		f.add_cage(cc, 120.0, 0.0, 20.0, main)
		ef.add_cage(cc + Vector2(35.0, 0.0), 120.0, 0.0, 20.0, main)
		var total: int = f.cages.size() + ef.cages.size()
		both_count += total
		if total > 1:
			err_self += 1
		elif f.cages.size() == 1:
			own_alive += 1
		else:
			foe_alive += 1
	_ok(err_self == 0, "30 次跨球硬塞重叠，一次都没剩下两只（违规 %d 次）" % err_self)
	_ok(own_alive > 0 and foe_alive > 0, "谁留下是随机的（我的活 %d 次 / 对面的活 %d 次）" % [own_alive, foe_alive])
	f.cages.clear()
	if e.field_ref != null and e.field_ref.get_ref() != null:
		e.field_ref.get_ref().cages.clear()
	# ④~⑧ 全用手动摆的笼子测单条逻辑，别让球自己每 0.3 秒又砸一批来捣乱
	a.cage_count = 0.0

	# ─────────────────────────────────────────── ④ 外来球撞笼壁
	print("\n── ④ 外面的球撞笼壁：挡住 + 掉血 ──")
	f.cages.clear()
	var center := Vector2(380.0, 380.0)
	var big_r := 120.0
	f.add_cage(center, big_r, 0.0, 20.0)
	_park(a, Vector2(740.0, 740.0))
	e.travel_speed = 320.0
	e.pos = center + Vector2(big_r + e.radius + 80.0, 0.0)
	e.vel = Vector2(-1.0, 0.0) * 320.0
	var ehp0: float = e.hp
	var min_gap := 9999.0
	for _i in 70:
		main._physics_process(1.0 / 60.0)
		main.no_hit = 0.0
		min_gap = minf(min_gap, e.pos.distance_to(center) - (big_r + e.radius))
	_ok(e.hp < ehp0, "撞笼壁掉血了（-%.1f）" % (ehp0 - e.hp))
	_ok(min_gap > -2.0, "球没穿进笼壁（最近时差 %.2f 像素）" % min_gap)
	_ok(a.skill_hit >= 1, "笼子伤人记了一次技能命中（实际 %d）" % a.skill_hit)

	# 撞上之后往反方向飞出去了
	_ok(e.pos.distance_to(center) > big_r + e.radius, "撞完被弹回外侧")

	# ─────────────────────────────────────────── ⑤ 被困住
	print("\n── ⑤ 砸下来时球正好在里面 → 关住 ──")
	f.cages.clear()
	a.skill_hit = 0
	_park(a, Vector2(740.0, 740.0))
	f.add_cage(center, big_r, 0.0, 20.0)
	e.pos = center + Vector2(20.0, 10.0)      # 笼心附近
	e.vel = Vector2.RIGHT * 300.0
	e.travel_speed = 300.0
	e.hp = 99999.0
	var ehp1: float = e.hp
	var max_dist := 0.0
	var inside_all := true
	for _i in 120:
		main._physics_process(1.0 / 60.0)
		main.no_hit = 0.0
		var dd: float = e.pos.distance_to(center)
		max_dist = maxf(max_dist, dd)
		if dd > big_r - e.radius + 1.5:
			inside_all = false
	_ok(inside_all, "两秒里一次都没跑出笼子（最远 %.1f / 上限 %.1f）" % [max_dist, big_r - e.radius])
	_ok(e.hp < ehp1, "在笼里来回撞内壁一直掉血（-%.1f）" % (ehp1 - e.hp))
	_ok(e.hp < ehp1 - 8.0, "掉的不止一次（-%.1f）" % (ehp1 - e.hp))
	_ok(f.cages[0]["prisoners"] >= 1, "笼子知道自己关着人（%d）" % int(f.cages[0]["prisoners"]))

	# 砸落动画期间，里面的球也已经关住了（外侧才不挡）
	f.cages.clear()
	f.add_cage(center, big_r, 0.30, 20.0)
	e.pos = center
	e.vel = Vector2.RIGHT * 300.0
	e.travel_speed = 300.0
	_adv(10)                                  # 0.16 秒，还在砸落动画里
	_ok(e.pos.distance_to(center) <= big_r - e.radius + 1.5,
		"砸落动画没走完，球已经出不去了（%.1f）" % e.pos.distance_to(center))

	# ─────────────────────────────────────────── ⑥ 别的球从外面进不来
	print("\n── ⑥ 笼子外的人进不去 ──")
	f.cages.clear()
	f.add_cage(center, big_r, 0.0, 20.0)
	e.pos = center + Vector2(big_r + e.radius + 40.0, 0.0)
	e.vel = Vector2.LEFT * 400.0
	e.travel_speed = 400.0
	var entered := false
	for _i in 90:
		main._physics_process(1.0 / 60.0)
		main.no_hit = 0.0
		if e.pos.distance_to(center) < big_r:
			entered = true
	_ok(not entered, "撞了 1.5 秒也没挤进去")

	# ─────────────────────────────────────────── ⑦ 自己在笼里回血
	print("\n── ⑦ 自己被关在笼里：撞内壁回血 ──")
	_park(e, Vector2(740.0, 740.0))
	f.cages.clear()
	f.add_cage(center, big_r, 0.0, 20.0)
	a.pos = center + Vector2(0.0, 0.0)
	a.vel = Vector2.RIGHT * 320.0
	a.travel_speed = 320.0
	a.hp = a.max_hp - 60.0
	var ahp0: float = a.hp
	var heal0: float = a.heal_done
	_adv(70)
	_ok(a.hp > ahp0, "自己在笼里撞内壁回血了（+%.1f）" % (a.hp - ahp0))
	_ok(a.heal_done > heal0, "heal_done 也记上了（+%.1f）" % (a.heal_done - heal0))
	_ok(_field().cages[0]["prisoners"] >= 1, "自己被算作笼中囚徒")

	# ─────────────────────────────────────────── ⑦b 自己在笼外：不回血也不掉血
	print("\n── ⑦b 自己在笼外撞自己的笼子：不扣血、不回血 ──")
	_park(e, Vector2(740.0, 740.0))
	f.cages.clear()
	f.add_cage(center, big_r, 0.0, 20.0)
	a.pos = center + Vector2(big_r + a.radius + 80.0, 0.0)
	a.vel = Vector2.LEFT * 320.0
	a.travel_speed = 320.0
	a.hp = a.max_hp - 60.0
	var ahp1: float = a.hp
	_adv(70)
	_ok(absf(a.hp - ahp1) < 0.01, "血量一点没变（%.1f → %.1f）" % [ahp1, a.hp])
	_ok(a.pos.distance_to(center) >= big_r + a.radius - 1.5, "还是被挡在笼外")

	# ─────────────────────────────────────────── ⑧ 笼子到期 → 放出来
	print("\n── ⑧ 笼子到期消失，球恢复自由 ──")
	_park(a, Vector2(740.0, 740.0))
	f.cages.clear()
	f.add_cage(center, big_r, 0.0, 0.6)       # 0.6 秒后消失
	e.pos = center
	e.vel = Vector2.RIGHT * 300.0
	e.travel_speed = 300.0
	_adv(30)                                   # 0.5 秒，还在笼里
	var still_in: bool = e.pos.distance_to(center) <= big_r - e.radius + 1.5
	_ok(still_in, "0.5 秒时还被关着")
	_adv(50)                                   # 累计 1.33 秒，笼子没了
	_ok(f.cages.is_empty(), "笼子已消失（剩 %d 只）" % f.cages.size())
	var out_r: float = e.pos.distance_to(center)
	_ok(out_r > big_r - e.radius + 5.0, "球已经飞出去了（距心 %.1f）" % out_r)

	# ─────────────────────────────────────────── ⑨ 封技口径
	print("\n── ⑨ 封技：只压下一轮，落地的照旧 ──")
	_park(e, Vector2(740.0, 740.0))
	f.cages.clear()
	a.spawn_interval = 1.0
	a.spawn_delay = 0.0
	a.cage_lifetime = 20.0
	a.cage_count = 3.0
	a.on_spawn()
	f = _field()          # on_spawn 会清 field_ref，_field() 会从场上按 owner 找回来
	f.cages.clear()
	a.cool_t = 0.0
	a.skill_cast = 0
	a.silence(3.0)
	_adv(90)                                   # 1.5 秒，全程沉默
	_ok(f.cages.is_empty(), "沉默期间一只都砸不出来（实际 %d）" % f.cages.size())
	_ok(a.skill_cast == 0, "也没记施法次数（实际 %d）" % a.skill_cast)
	_adv(180)                                  # 沉默结束，接上继续攒
	_ok(f.cages.size() > 0, "沉默结束后照常砸（%d 只）" % f.cages.size())

	# 已经落地的笼子在沉默中照常困人
	f.cages.clear()
	f.add_cage(center, big_r, 0.0, 20.0)
	e.pos = center
	e.vel = Vector2.RIGHT * 300.0
	e.travel_speed = 300.0
	e.hp = 99999.0
	a.silence(3.0)
	var ehp2: float = e.hp
	_adv(60)
	_ok(e.hp < ehp2, "沉默中笼子照样扣血（-%.1f）" % (ehp2 - e.hp))
	_ok(e.pos.distance_to(center) <= big_r - e.radius + 1.5, "沉默中照样关得住")

	# ─────────────────────────────────────────── ⑩ 随机源：每次摇的位置不一样
	print("\n── ⑩ 砸的位置走战局随机（不是每次同一块）──")
	a.unsilence()                              # 上一段封了 3 秒，这里得先解开
	a.cage_count = 1.0
	a.cage_min_radius = 100.0
	a.cage_max_radius = 100.0
	var spots: Array = []
	for _k in 6:
		f.cages.clear()
		main.rng.seed = 1000 + _k * 77            # 模拟不同对局
		a.cool_t = 1.0
		_adv(2)
		if f.cages.size() > 0:
			spots.append(f.cages[0]["c"])
	var vary := false
	for i in range(1, spots.size()):
		if spots[i].distance_to(spots[0]) > 5.0:
			vary = true
	_ok(spots.size() >= 5 and vary, "六次砸在不同位置 %s" % str(spots))
	# 同一个 seed 摇同一个数（回放一致的前提）；连续两次摇不同（不是写死的序列）
	main.rng.seed = 4242
	var v1: float = a._rand(0.0, 1000.0)
	main.rng.seed = 4242
	var v2: float = a._rand(0.0, 1000.0)
	_ok(absf(v1 - v2) < 0.0001, "同一个 seed 摇出同一个数（%.4f / %.4f）" % [v1, v2])
	_ok(absf(a._rand(0.0, 1000.0) - a._rand(0.0, 1000.0)) > 0.0001, "连着摇两次不是同一个数（不是 fx_rng 那条写死种子的路）")

	# ─────────────────────────────────────────── ⑪ 球主死了 → 道具被摘
	print("\n── ⑪ 球主一死，笼子全撤 ──")
	f.cages.clear()
	f.add_cage(center, big_r, 0.0, 20.0)
	var before_props: int = main.contact_props.size()
	a.hp = 0.0
	a.alive = false
	_adv(2)
	_ok(main.contact_props.size() < before_props,
		"球主死后道具从 contact_props 摘掉了（%d → %d）" % [before_props, main.contact_props.size()])

	print("\n══════════════════════════════════════")
	print("  囚笼球自检：%d 过 / %d 挂" % [ok_n, bad_n])
	print("══════════════════════════════════════\n")
	quit()
