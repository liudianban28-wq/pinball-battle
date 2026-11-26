extends SceneTree

# 曼巴球回归自检：蓄力节奏与上限、颤抖状态、肘击触发距离、
# 两段击退的公式（100 固定 + 1000×50/质量）、撞墙/撞球反弹与伤害、
# 撞到别的球时【按质量算】（轻的顶飞、一样重或更重的把被肘球弹回来）、
# 不许重复肘击、击退期间自己的碰撞伤害不生效、禁技收招、放人后速度恢复。
#
#   godot --headless --path <项目> --script "res://_工具/仿真_曼巴.gd"
#
# ⚠ 只造球、跑真实 main._physics_process；不写用户真存档，跑完删掉本次产生的回放。

var fails := 0
var total := 0
var main = null
var mm = null
var tg = null
var _replays_before := {}


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_曼巴_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _snap_replays() -> void:
	var d := DirAccess.open("user://replays")
	if d == null:
		return
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if not d.current_is_dir():
			_replays_before[f] = true
		f = d.get_next()
	d.list_dir_end()


func _clean_replays() -> void:
	var d := DirAccess.open("user://replays")
	if d == null:
		return
	var kill: Array = []
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if not d.current_is_dir() and not _replays_before.has(f):
			kill.append(f)
		f = d.get_next()
	d.list_dir_end()
	for ff in kill:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://replays/" + str(ff)))


# 不动的木桩
func _plain(at: Vector2, team_i: int, mass_val := 50.0, r := 50.0, h := 4000.0):
	var b = load("res://ball_base.gd").new()
	b.world = main
	b.pos = at
	b.team = team_i
	b.radius = r
	b.hp = h
	b.max_hp = h
	b.mass = mass_val
	b.travel_speed = 0.0          # 站着不动，量的距离才干净
	b.contact_damage = 0.0
	return b


# 摆一颗曼巴 + 一颗木桩。dist = 两球【中心】距离
func _setup(dist: float, mass_val := 50.0) -> void:
	mm = load("res://balls/mamba.gd").new()
	mm.world = main
	mm.team = 1
	mm.travel_speed = 0.0
	mm.on_spawn()
	mm.alive = true
	mm.hp = mm.max_hp
	mm.pos = Vector2(300, 400)

	tg = _plain(Vector2(300 + dist, 400), 2, mass_val)
	tg.on_spawn()

	main.balls = [mm, tg]
	main.next_seed = 7
	main.start_battle()

	# start_battle 会重新摆位 / 复位，上面那套得再盖一次
	mm.pos = Vector2(300, 400)
	mm.vel = Vector2.ZERO
	mm.travel_speed = 0.0
	mm._charges = 0
	mm._charge_t = 0.0
	mm._hit = null
	mm._hit_left = 0.0
	mm.silence_t = 0.0
	tg.pos = Vector2(300 + dist, 400)
	tg.vel = Vector2.ZERO
	tg.travel_speed = 0.0
	tg.hp = tg.max_hp


# 推 n 帧真实物理
func _tick(n: int) -> void:
	for _i in n:
		main._physics_process(1.0 / 60.0)


func _run() -> void:
	await process_frame
	main._recalc_layout()
	_snap_replays()
	var gap: float = 50.0            # 木桩半径 + 曼巴半径 = 104，见下面各用例

	# ═══════════ ① 基础数值 ═══════════
	print("\n[①] 基础数值")
	_setup(0.0)
	_check(mm.display_name == "曼巴球", "球名 = 曼巴球")
	_check(absf(mm.radius - 54.0) < 0.001 and absf(mm.hp - 105.0) < 0.001, "半径 54 / 血量 105")
	_check(absf(mm.charge_cd - 5.0) < 0.001 and mm.charges_max_i() == 2, "默认 5 秒一发、最多存 2 发")
	_check(absf(mm.push_base - 100.0) < 0.001 and absf(mm.push_mass_ref - 50.0) < 0.001
		and absf(mm.push_extra - 1000.0) < 0.001, "默认击退：固定 100 + 基准 50 质量推 1000")

	# ═══════════ ② 蓄力节奏与上限 ═══════════
	print("\n[②] 蓄力：5 秒一发、最多 2 发，满了不再攒")
	_setup(2000.0)                    # 目标放得远远的，别被肘
	main.balls = [mm]
	mm._charges = 0
	mm._charge_t = 0.0
	for _i in 299:
		mm.update(1.0 / 60.0)
	_check(mm._charges == 0, "4.98 秒还没攒满（实 %d 发）" % mm._charges)
	for _i in 2:
		mm.update(1.0 / 60.0)
	_check(mm._charges == 1, "跨过 5.00 秒 → 攒满 1 发（实 %d）" % mm._charges)
	for _i in 300:
		mm.update(1.0 / 60.0)
	_check(mm._charges == 2, "再 5 秒 → 2 发（实 %d）" % mm._charges)
	for _i in 600:
		mm.update(1.0 / 60.0)
	_check(mm._charges == 2, "再 10 秒还是 2 发，不会超上限（实 %d）" % mm._charges)
	_check(absf(mm._charge_t) < 0.001, "攒满后计时不空转（%.3f）" % mm._charge_t)

	# 蓄力节奏跟全场统一：套 rate_mult（被减速就攒得慢）
	mm._charges = 0
	mm._charge_t = 0.0
	mm.add_slow(0.5, 99.0, 3, mm, 0.2)
	for _i in 301:
		mm.update(1.0 / 60.0)
	_check(mm._charges == 0, "被减速时 5 秒攒不满（实 %d，rate=%.2f）" % [mm._charges, mm.rate_mult()])
	for _i in 100:
		mm.update(1.0 / 60.0)
	_check(mm._charges == 1, "减速状态下多等一会儿还是攒到了（实 %d）" % mm._charges)
	mm.slows.clear()

	# ═══════════ ③ 肘击触发距离（从球面算 50） ═══════════
	print("\n[③] 触发距离：球面外 50 以内才肘")
	_setup(104.0 + gap - 5.0)          # gap = 45 → 肘
	mm._charges = 1
	_tick(2)
	_check(mm._hit != null, "球面外 45 → 肘了（gap=%.0f）" % 45.0)
	_check(tg.hp < tg.max_hp, "目标掉了血（%.1f）" % (tg.max_hp - tg.hp))

	_setup(104.0 + gap + 5.0)          # gap = 55 → 不肘
	mm._charges = 1
	_tick(2)
	_check(mm._hit == null, "球面外 55 → 不肘")
	_check(absf(tg.hp - tg.max_hp) < 0.001, "目标一点血都没掉")

	# ═══════════ ④ 两段击退的公式（含边际下限） ═══════════
	print("\n[④] 击退距离 = 固定 100 + 1000×50/质量，质量低于下限 35 按 35 算")
	for m in [50.0, 100.0, 25.0, 1.0]:
		_setup(104.0 + 30.0, m)
		mm._charges = 1
		_tick(1)                  # ⚠ 只推 1 帧：这一帧只肘、还没开始推，_hit_left 是完整总长
		var me: float = maxf(m, mm.push_mass_floor)
		var want: float = mm.push_base + mm.push_extra * mm.push_mass_ref / me
		_check(absf(mm._hit_left - want) < 0.01,
			"质量 %.0f → 总距离 %.0f（实 %.0f）" % [m, want, mm._hit_left])
	# 边际下限：1 和 25 都被压成 35，总距离必须一模一样，不能被 1/mass 拉爆
	_check(absf(mm._hit_left - (mm.push_base + mm.push_extra * mm.push_mass_ref / mm.push_mass_floor)) < 0.01,
		"质量 1 的音速球被压在 %.0f（不再是 5 万）" % mm._hit_left)
	# 50 和更重的一个字节都没变
	_setup(104.0 + 30.0, 50.0)
	mm._charges = 1
	_tick(1)
	_check(absf(mm._hit_left - 1100.0) < 0.01, "基准质量 50 仍是 1100（实 %.0f）" % mm._hit_left)
	_setup(104.0 + 30.0, 200.0)
	mm._charges = 1
	_tick(1)
	_check(absf(mm._hit_left - 350.0) < 0.01, "质量 200 仍是 350（实 %.0f）" % mm._hit_left)

	# 实际位移：参数缩到场地装得下，验「推出去的距离真的是这么多」
	print("\n[④b] 小参数实跑：位移量对得上公式")
	for m in [50.0, 100.0]:
		_setup(104.0 + 10.0, m)
		mm._charges = 1
		mm.push_base = 60.0
		mm.push_extra = 120.0
		mm.push_mass_ref = 50.0
		mm.push_speed = 3000.0
		var x0: float = tg.pos.x
		_tick(90)
		var moved: float = tg.pos.x - x0
		var want: float = 60.0 + 120.0 * 50.0 / m
		_check(absf(moved - want) < 6.0,
			"质量 %.0f：推了 %.1f（公式 %.0f）" % [m, moved, want])

	# ═══════════ ④c 音速球实跑：一定要停得下来 ═══════════
	# 用户 2026-11-09：「音速球太轻了，被肘一下就停不下来了」——
	# 音速球 mass=1，旧公式 100+1000×50/1 = 50100 像素，按 1100px/s 得飞 45 秒。
	print("\n[④c] 音速球（质量 1）实跑：默认参数下很快就停得下来")
	_setup(104.0 + 10.0, 1.0)
	mm._charges = 1
	_tick(1)
	_check(mm._hit_left < 2000.0, "总距离被压到 %.0f 像素（旧版是 50100）" % mm._hit_left)
	_tick(150)
	_check(mm._hit == null, "2.5 秒内推完了（剩 %.0f）" % mm._hit_left)
	_check(not tg.launched_now(), "击退标记已清掉")
	_check(tg.stun_t <= 0.01, "定身已解开（stun_t=%.3f）" % tg.stun_t)

	# ═══════════ ⑤ 撞墙 ═══════════
	print("\n[⑤] 被推着撞墙：掉血 + 反弹（不是撞一下就停）")
	_setup(104.0 + 10.0)
	mm._charges = 1
	mm.push_base = 600.0
	mm.push_extra = 0.0
	mm.push_speed = 3000.0
	var wall_x: float = main.ARENA.position.x + main.ARENA.size.x - tg.radius
	tg.pos = Vector2(wall_x - 120.0, 400)
	mm.pos = Vector2(tg.pos.x - 104.0 - 10.0, 400)
	_tick(1)                       # 先让肘击本身结算完（那 8 点不算在撞墙头上）
	var hp_before: float = tg.hp
	_tick(6)                       # 50px/帧，120 的距离 3 帧就撞上了
	_check(absf(tg.hp - (hp_before - mm.wall_damage)) < 0.05,
		"撞墙掉 %.1f（wall_damage = %.1f，只掉一次）" % [hp_before - tg.hp, mm.wall_damage])
	_check(tg.pos.x <= wall_x + 0.5, "位置被夹在墙内（x=%.1f，墙=%.1f）" % [tg.pos.x, wall_x])
	_check(mm._hit_dir.x < 0.0, "撞墙后方向反向（dir.x = %.2f）" % mm._hit_dir.x)
	var away_x: float = tg.pos.x
	_tick(30)
	_check(tg.pos.x < away_x - 20.0, "撞完继续往回飞（%.1f → %.1f）" % [away_x, tg.pos.x])
	_check(mm._hit == null, "距离走完才结束（剩 %.1f）" % mm._hit_left)

	# ═══════════ ⑥ 撞球 ═══════════
	print("\n[⑥] 被推着撞到别的球：掉血 + 弹开（不穿过去、也不停）")
	_setup(104.0 + 10.0)
	var third = _plain(Vector2(500, 400), 3)
	third.on_spawn()
	main.balls = [mm, tg, third]
	mm._charges = 1
	mm.push_base = 500.0
	mm.push_extra = 0.0
	mm.push_speed = 3000.0
	_tick(1)                       # 先让肘击结算完
	hp_before = tg.hp
	_tick(2)                       # 50px/帧，两帧就贴上 third 并弹开
	_check(absf(tg.hp - (hp_before - mm.ball_damage)) < 0.05,
		"撞球掉 %.1f（ball_damage = %.1f）" % [hp_before - tg.hp, mm.ball_damage])
	_check(tg.pos.distance_to(third.pos) >= tg.radius + third.radius - 1.0,
		"停在球外，没穿过去（中心距 %.1f）" % tg.pos.distance_to(third.pos))
	_check(mm._hit_dir.x < 0.0, "撞球后方向反向（dir.x = %.2f）" % mm._hit_dir.x)
	_tick(30)
	_check(tg.pos.distance_to(third.pos) >= tg.radius + third.radius - 1.0,
		"弹开之后一路飞，也没穿过去（中心距 %.1f）" % tg.pos.distance_to(third.pos))

	# ═══════════ ⑦ 不许重复肘击 ═══════════
	print("\n[⑦] 已经在被击退的敌人不会再被肘")
	_setup(104.0 + 10.0)
	mm._charges = 2
	tg.launched_t = 0.5           # 假装别人正在推它
	mm._hit = null
	mm._tick_elbow()
	_check(mm._hit == null and mm._charges == 2, "被标记击退中的目标跳过（剩 %d 发）" % mm._charges)
	tg.launched_t = 0.0
	mm._tick_elbow()
	_check(mm._hit == tg and mm._charges == 1, "标记清掉后立刻能肘（剩 %d 发）" % mm._charges)

	# ═══════════ ⑧ 击退期间自己的碰撞伤害不生效 ═══════════
	print("\n[⑧] 击退期间曼巴的本体碰撞伤害不生效")
	_setup(104.0 + 10.0)
	mm.contact_damage = 5.0
	mm._hit = tg                # 假装正在击退
	hp_before = tg.hp
	mm.on_contact(tg)
	_check(absf(tg.hp - hp_before) < 0.001, "击退中撞上去不掉血（%.2f）" % (hp_before - tg.hp))
	mm._hit = null
	mm.on_contact(tg)
	_check(tg.hp < hp_before, "击退结束后碰撞伤害恢复（掉了 %.2f）" % (hp_before - tg.hp))

	# ═══════════ ⑨ 禁技（被东皇压制） ═══════════
	print("\n[⑨] 被压制：肘击作废、手上推的人放开")
	_setup(104.0 + 10.0)
	mm._charges = 2
	mm._hit = tg
	mm._hit_left = 300.0
	tg.launched_t = 0.12
	tg.apply_stun(0.12, Vector2.LEFT)
	mm.silence(1.0)
	mm.update(1.0 / 60.0)
	_check(mm._hit == null, "禁技后不再推人")
	_check(not tg.launched_now(), "目标身上的击退标记清掉")
	_check(mm._charges == 2, "攒好的发数不清零（还剩 %d）" % mm._charges)

	# 解封后能重新肘
	mm.unsilence()
	mm.silence_t = 0.0
	tg.stun_t = 0.0
	mm._charges = 1
	mm._tick_elbow()
	_check(mm._hit == tg, "解封后马上能再肘")

	# ═══════════ ⑩ 放人之后目标恢复正常 ═══════════
	print("\n[⑩] 击退结束后目标能重新跑起来")
	_setup(104.0 + 10.0)
	tg.travel_speed = 300.0        # 这次让它会跑
	mm._charges = 1
	mm.push_base = 40.0
	mm.push_extra = 0.0
	_tick(6)
	_check(mm._hit == null, "短距离很快就推完")
	_check(tg.stun_t <= 0.01, "定身被解开（stun_t=%.3f）" % tg.stun_t)
	_tick(4)
	_check(tg.vel.length() > 1.0, "速度恢复了（%.1f）" % tg.vel.length())

	# ═══════════ ⑪ 击退途中撞到别的球：按质量算 ═══════════
	# 用户 2026-11-09 报的实际画面：「第二段途中撞到球，其他球被被肘击的球撞开了」——
	# 轻球重球一个样地被整块顶开。根因是被肘飞的人也被 apply_stun 钉住了速度，
	# _is_anchor() 就把它当成了「站着扛」的锚点，碰撞走「对面推不动」那条分支。
	print("\n[⑪] 击退途中撞到别的球：位移/速度都按质量算，不是硬顶开")
	_setup(104.0 + 10.0, 100.0)          # 被肘的是 100 质量
	mm._charges = 1
	_tick(1)
	_check(tg.launched_now() and tg.stays_still(), "被肘的人：既在飞、又被定住")
	_check(not main._is_anchor(tg), "被肘飞的人【不算】锚点（旧版这里 true，就是那个 bug）")
	tg.launched_t = 0.0
	_check(main._is_anchor(tg), "只是被定住（没在飞）仍算锚点：禁锢/蓄力那套照旧")

	var push := {}
	var vpush := {}
	for mc in [50.0, 200.0]:
		_setup(104.0 + 10.0, 100.0)
		mm._charges = 1
		_tick(1)                          # 肘击结算完，tg 进入击退态
		var c = _plain(tg.pos + Vector2(90.0, 0), 3, mc)   # 与 tg 重叠 10（min_d = 100）
		c.on_spawn()
		c.pos = tg.pos + Vector2(90.0, 0)
		c.vel = Vector2.ZERO
		var x0: float = c.pos.x
		tg.vel = Vector2(600.0, 0)        # 正朝它飞过去
		main._collide(tg, c)
		push[mc] = c.pos.x - x0
		vpush[mc] = c.vel.x
		# 分摊公式：重叠 + SEP_GAP 的一半，按「撞人者质量 / 两者质量和」加权
		var want: float = (10.0 + float(main.SEP_GAP) * 0.5) * 100.0 / (100.0 + mc)
		_check(absf(push[mc] - want) < 0.5,
			"质量 %.0f 的挡路球被推开 %.1f（按质量算应是 %.1f）" % [mc, push[mc], want])
		_check(c.vel.x > 1.0, "挡路球被弹开（v.x = %.0f）" % c.vel.x)
	_check(push[50.0] > push[200.0] * 1.8,
		"轻球被推得更远（50 质量 %.1f vs 200 质量 %.1f）" % [push[50.0], push[200.0]])
	_check(push[200.0] < 10.0,
		"重球没被整块顶开（%.1f < 重叠 10 + 缝 8）" % push[200.0])
	_check(vpush[50.0] > vpush[200.0],
		"轻球被弹得更快（%.0f vs %.0f）" % [vpush[50.0], vpush[200.0]])

	# ═══════════ ⑫ 实跑：迎面撞上来的球，轻重反应必须不一样 ═══════════
	# 旧版（被肘飞的人也算锚点）这里是：50 质量和 200 质量逐帧数值【一模一样】——
	# 都被整块顶开、都被弹回去。这条用例拿真实物理循环钉死「必须不一样」。
	print("\n[⑫] 实跑：一颗球迎头撞上来，50 质量被弹回、200 质量照样往前走")
	var mid_v := {}
	var adv := {}
	for mc in [50.0, 200.0]:
		_setup(104.0 + 10.0, 100.0)          # 被肘的是 100 质量
		mm.push_base = 500.0
		mm.push_extra = 0.0
		mm.push_speed = 600.0
		mm._charges = 1
		_tick(1)                             # 肘击结算，目标进入击退态
		var c = _plain(Vector2(560.0, 400.0), 3, mc)
		c.on_spawn()
		c.pos = Vector2(560.0, 400.0)
		c.travel_speed = 900.0
		c.vel = Vector2(-900.0, 0.0)         # 从右边迎头撞上来
		main.balls = [mm, tg, c]
		_tick(1)
		var x1: float = tg.pos.x
		_tick(1)                             # 这一帧撞上
		mid_v[mc] = c.vel.x
		adv[mc] = tg.pos.x - x1             # 被肘球这一帧净前进了多少（被顶就会变小）
	# 50 质量的挡路球：被弹回去（v.x 变正）；200 质量的：照样往前走，只被拖慢
	_check(mid_v[50.0] > 0.0, "50 质量的撞上来被弹回去（v.x = %.0f）" % mid_v[50.0])
	_check(mid_v[200.0] < 0.0, "200 质量的没被弹回，还在往前走（v.x = %.0f）" % mid_v[200.0])
	_check(adv[200.0] < adv[50.0] - 2.0,
		"200 质量把被肘球顶得更慢（净前进 %.1f vs %.1f）" % [adv[200.0], adv[50.0]])

	# ═══════════ ⑬ 撞【静止】的挡路球：质量决定谁被撞飞 ═══════════
	# 用户原话「第二段途中撞到球不应该按照正常的质量计算碰撞结果吗」：
	# 25 质量 → 顶飞它，自己接着往前飞；400 质量 → 自己被弹回来，它纹丝不动。
	print("\n[⑬] 撞静止的挡路球：25 质量被顶飞、400 质量把被肘球弹回来")
	var shoved := {}
	var tg_end := {}
	for mc in [25.0, 400.0]:
		_setup(104.0 + 10.0, 100.0)
		mm.push_base = 460.0
		mm.push_extra = 0.0
		mm.push_speed = 900.0
		mm._charges = 1
		var side: float = main.ARENA.size.x
		var c = _plain(Vector2(side * 0.64, 400.0), 3, mc)
		c.on_spawn()
		c.pos = Vector2(side * 0.64, 400.0)
		c.travel_speed = 0.0
		c.vel = Vector2.ZERO
		main.balls = [mm, tg, c]
		var c0: float = c.pos.x
		_tick(30)
		shoved[mc] = c.pos.x - c0
		tg_end[mc] = tg.pos.x
	_check(shoved[25.0] > 50.0, "25 质量的挡路球被顶开 %.0f 像素" % shoved[25.0])
	_check(tg_end[25.0] > 500.0, "被肘球照原方向继续飞（x=%.0f）" % tg_end[25.0])
	_check(absf(shoved[400.0]) < 1.0, "400 质量的挡路球一步没动（%.2f）" % shoved[400.0])
	_check(tg_end[400.0] < 400.0, "被肘球被 400 质量弹回来（x=%.0f）" % tg_end[400.0])
	_check(shoved[25.0] > shoved[400.0] + 50.0,
		"轻重差别明显（顶开 %.0f vs %.0f）" % [shoved[25.0], shoved[400.0]])

	# ═══════════ ⑭ HUD 文案 ═══════════
	print("\n[⑭] HUD 文案")
	_setup(2000.0)
	mm._charges = 0
	_check(mm.phase_text().contains("0/2"), "空能量显示 %s" % mm.phase_text())
	mm._charges = 2
	_check(mm.phase_text().contains("2/2"), "满能量显示 %s" % mm.phase_text())

	# ═══════════ ⑮ 出伤和出声必须同一帧 ═══════════
	# 用户 2026-11-09：「攻击音效有点滞后，要在出伤的一瞬间一起出来」。
	# 这里钉死两件事：① 素材是 wav（ogg 起播要解一个 vorbis 包，有预热）
	#                 ② 掉血和开播发生在同一次 _physics_process 里
	print("\n[⑮] 出伤和出声在同一帧")
	_setup(104.0 + 10.0)
	mm._charges = 1
	mm._hit = null
	for p in main._sfx_pool:
		p.stop()
	var hp0: float = tg.hp
	_tick(1)                        # 这一帧肘击
	_check(tg.hp < hp0, "这一帧掉了血（-%.1f）" % (hp0 - tg.hp))
	var playing := 0
	for p in main._sfx_pool:
		if p.playing:
			playing += 1
	_check(playing >= 1, "同一帧音效已经在播（%d 路）" % playing)
	var snd = main._sfx_stream("mamba_elbow")
	_check(snd is AudioStreamWAV, "肘击素材是 wav（无解码预热），实际 %s"
		% (snd.get_class() if snd != null else "null"))

	# ═══════════ ⑯ 毛猴也照肘 ═══════════
	# 用户 2026-11-10：「毛猴为啥曼巴不肘，你记住毛猴和正常球的特性一样，但是没有技能」。
	# 根因是 _tick_elbow 遍历的是 world.players()，那集合专门用来数参赛者，毛猴被滤掉了。
	# 这里钉死：场上只剩一只毛猴时，曼巴照样肘它、把它打掉血
	print("\n[⑯] 毛猴照肘")
	_setup(200.0)
	var mo = load("res://balls/maohou.gd").new()
	mo.world = main
	mo.team = 2
	mo.on_spawn()
	mo.alive = true
	# ⚠ 现实里的毛猴只有 5 血，一肘就没了；这里把它加厚，是为了让「肘到了谁」
	#   这个断言有意义（打死了的话 _hit 会被 _elbow 里的 is_gone() 提前清掉）
	mo.max_hp = 4000.0
	mo.hp = mo.max_hp
	mo.vel = Vector2.ZERO
	mo.travel_speed = 0.0
	mo.pos = mm.pos + Vector2(mm.radius + mo.radius + 20.0, 0.0)
	main.balls = [mm, mo]                 # 场上只剩毛猴，一个正常参赛者都没有
	mm.pos = Vector2(300, 400)
	mm.vel = Vector2.ZERO
	mm.travel_speed = 0.0
	mm._charges = 1
	mm._hit = null
	var mhp0: float = mo.hp
	# ⚠ 只推 1 帧：肘击是「出伤 + 记 _hit」同一次调用做的，多推几帧击退就走完了、
	#   _hit 会被清成 null，那时候再去比 _hit 只会得到假失败
	_tick(1)
	_check(mo.hp < mhp0, "曼巴肘到毛猴了（-%.1f）" % (mhp0 - mo.hp))
	_check(mm._hit == mo, "被肘的目标就是那只毛猴")

	# 收尾
	print("")
	if fails == 0:
		print("✅ 曼巴球自检全绿：%d/%d" % [total - fails, total])
	else:
		print("❌ 曼巴球自检失败 %d 条（共 %d 条）" % [fails, total])
	_clean_replays()
	quit(0 if fails == 0 else 1)
