extends SceneTree

# 东皇球回归自检：三颗穿透小球的伤害/回血、低血加血、挨打间隔、友军免伤、
# 回血蓄能攒大招、撞人压制（双方定身）、转速翻倍、挨打一比一转嫁、自动解除。
#
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_东皇.gd"
#
# ⚠ 只造球、不走 main.start_battle()，不写用户真存档。

var fails := 0
var total := 0
var main = null
var d = null


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_东皇_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


# 木桩：没有技能、不会动的球，用来量伤害/回血
func _plain(at: Vector2, team_i: int, r := 50.0, h := 400.0):
	var b = load("res://ball_base.gd").new()
	b.world = main
	b.pos = at
	b.team = team_i
	b.radius = r
	b.hp = h
	b.max_hp = h
	return b


# 造一颗干净的东皇（不走开局流程，状态全清）
func _fresh() -> void:
	d = load("res://balls/donghuang.gd").new()
	d.world = main
	d.on_spawn()
	d.alive = true
	d.hp = d.max_hp
	d.pos = Vector2(400, 400)
	d.vel = Vector2.ZERO
	main.balls = [d]


# 一帧：跟 main._physics_process 同序（要加伤 → update → 速度锁 → 碰撞 → 存量接触）
func _tick(dt: float) -> void:
	main.game_time += dt
	for b in main.balls:
		b.dmg_bonus = 0.0
		b.buff_src = null
	for b in main.balls:
		if b.alive:
			b.contacts_now = {}
			b.update(dt)
			main._hold_speed(b)
	for i in range(main.balls.size()):
		for j in range(i + 1, main.balls.size()):
			main._collide(main.balls[i], main.balls[j])
	for b in main.balls:
		b.contacts_prev = b.contacts_now


func _run() -> void:
	await process_frame

	# ═══════════ ① 本体与轨道几何 ═══════════
	print("\n[①] 本体与三颗小球的几何")
	_fresh()
	_check(d.display_name == "东皇球", "球名 = 东皇球")
	_check(d.orb_count_i() == 3, "默认转 3 颗（实 %d）" % d.orb_count_i())
	_check(absf(d.orbit_radius() - d.radius * d.orbit_radii) < 0.001,
		"轨道半径 = 自身半径 × %.2f = %.1f" % [d.orbit_radii, d.orbit_radius()])
	_check(absf(d.orb_radius() - d.radius * d.orb_radius_k) < 0.001,
		"小球半径 = 自身半径 × %.2f = %.1f" % [d.orb_radius_k, d.orb_radius()])

	# 三颗之间三等分（角度是【递减】排的，所以用 a0 - a1 量间隔）
	var a0: float = d.orb_angle(0)
	var a1: float = d.orb_angle(1)
	_check(absf(fposmod(a0 - a1, TAU) - TAU / 3.0) < 0.001,
		"相邻两颗差 120°（%.1f°）" % rad_to_deg(fposmod(a0 - a1, TAU)))

	# 逆时针：屏幕坐标 y 朝下，角度【递减】才是逆时针
	var ph0: float = d._phase
	var before: float = d.orb_angle(0)
	d.update(1.0 / 60.0)
	var step: float = fposmod(before - d.orb_angle(0), TAU)
	_check(step > 0.0, "推一帧后轨道角【减小】了 %.4f 弧度 = 逆时针" % step)
	_check(absf(step - TAU * d.orbit_turns / 60.0) < 0.002,
		"一帧转 %.5f 弧度（应 = TAU×%.2f/60）" % [step, d.orbit_turns])
	_check(absf(d._phase - ph0) > 0.0, "相位确实在走")

	# 轨道半径 / 转速改参数立刻生效
	d.orbit_radii = 3.0
	_check(absf(d.orbit_radius() - d.radius * 3.0) < 0.001, "改轨道倍数 → 半径跟着变")
	d.orbit_radii = 1.75
	d.orbit_turns = 0.0
	_check(absf(d.orb_angle(0) - d._phase) < 0.0001, "转速调 0 → 小球停在原地")

	# ═══════════ ② 小球撞人：伤害 + 回血 ═══════════
	print("\n[②] 小球撞到敌人：掉血 + 给自己回血")
	_fresh()
	d.orbit_turns = 0.0                 # 定住小球，好精确对准
	d._phase = 0.0
	d.hp = 60.0                         # 半血：回血公式 pct = 0.5
	var foe = _plain(d.orb_pos(0), 2)
	foe.hp = 400.0
	main.balls = [d, foe]
	var f0: float = foe.hp
	var h0: float = d.hp
	var want_heal: float = d.orb_heal_amount()      # ⚠ 必须在推帧【之前】取：回完血 pct 就变了
	_tick(1.0 / 60.0)
	_check(absf((f0 - foe.hp) - d.orb_damage) < 0.01,
		"敌人掉了 %.2f（应 = orb_damage %.1f）" % [f0 - foe.hp, d.orb_damage])
	_check(absf((d.hp - h0) - want_heal) < 0.01,
		"自己回了 %.2f（应 = %.2f）" % [d.hp - h0, want_heal])
	_check(d.skill_hit > 0, "技能命中记了一笔（%d）" % d.skill_hit)

	# 小球是穿透的：它不在 balls 里，也不会把敌人推开
	_check(main.balls.size() == 2, "小球不占 world.balls（场上还是 2 个）")

	# ═══════════ ③ 血越少回得越多 ═══════════
	print("\n[③] 血量越低，回血越多")
	_fresh()
	d.hp = d.max_hp * 0.95
	var hi: float = d.orb_heal_amount()
	d.hp = d.max_hp * 0.05
	var lo: float = d.orb_heal_amount()
	_check(hi > 0.0 and lo > hi, "满血侧 %.2f → 濒死侧 %.2f（更少血回更多）" % [hi, lo])
	_check(absf(hi - d.orb_heal * (1.0 + d.orb_heal_low * 0.05)) < 0.01,
		"血 95%% 时 = 基准 ×(1+%.1f×0.05) = %.2f" % [d.orb_heal_low, hi])
	_check(absf(lo - d.orb_heal * (1.0 + d.orb_heal_low * 0.95)) < 0.01,
		"濒死时 = 基准 ×(1+%.1f×%.2f) = %.2f" % [d.orb_heal_low, 0.95, lo])
	d.orb_heal_low = 0.0
	_check(absf(d.orb_heal_amount() - d.orb_heal) < 0.01,
		"额外倍数调 0 → 回血量固定不看血量（%.2f）" % d.orb_heal_amount())
	d.orb_heal_low = 2.0

	# 满血时回不上血（heal 上限），但不该报错
	_fresh()
	d.hp = d.max_hp
	_check(absf(d.heal(d.orb_heal_amount()) - 0.0) < 0.001, "满血时回血 = 0（不溢出）")

	# ═══════════ ④ 同一颗小球对同一个敌人的挨打间隔 ═══════════
	print("\n[④] 挨打间隔：同一颗小球 + 同一个敌人")
	_fresh()
	d.orbit_turns = 0.0
	d._phase = 0.0
	d.hp = 60.0
	var foe2 = _plain(d.orb_pos(0), 2)
	foe2.hp = 400.0
	main.balls = [d, foe2]
	_tick(1.0 / 60.0)
	var after1: float = foe2.hp
	_tick(1.0 / 60.0)
	_check(absf(foe2.hp - after1) < 0.0001, "冷却内第二帧不再掉血（还是 %.1f）" % foe2.hp)
	# 熬过冷却 → 又打一次
	var frames: int = int(ceil(d.orb_hit_cd * 60.0)) + 2
	for _i in frames:
		_tick(1.0 / 60.0)
	_check(foe2.hp < after1 - 0.1, "冷却过了又打一下（%.1f → %.1f）" % [after1, foe2.hp])

	# ═══════════ ⑤ 友军免伤 ═══════════
	print("\n[⑤] 队友身上不结算")
	_fresh()
	d.orbit_turns = 0.0
	d._phase = 0.0
	d.team = 1
	var mate = _plain(d.orb_pos(0), 1)
	main.balls = [d, mate]
	var m0: float = mate.hp
	d.hp = 60.0
	_tick(1.0 / 60.0)
	_check(absf(mate.hp - m0) < 0.0001, "队友一点血没掉（%.1f）" % mate.hp)
	d.team = 0

	# ═══════════ ⑥ 回血蓄能：攒满就「就绪」 ═══════════
	print("\n[⑥] 回血蓄能攒大招")
	_fresh()
	d.ult_heal_need = 50.0
	d._add_heal_charge(49.0)
	_check(not d._ult_armed, "攒 49 还不够（%.1f/50）" % d._heal_charge)
	d._add_heal_charge(1.0)
	_check(d._ult_armed, "再攒 1 点 → 攒好一发（就绪）")
	_check(absf(d._heal_charge) < 0.001, "攒量清零（实 %.2f）" % d._heal_charge)
	# 就绪期间继续回血：憋着，不叠层
	d._add_heal_charge(80.0)
	_check(absf(d._heal_charge - 50.0) < 0.001,
		"已经就绪 → 多余的憋在上限（%.1f）" % d._heal_charge)
	_check(d._ult_armed, "没有叠成两发")
	# 关掉这个机制
	_fresh()
	d.ult_heal_need = 0.0
	d._add_heal_charge(999.0)
	_check(not d._ult_armed, "ult_heal_need = 0 → 怎么回都不攒")

	# ── 压制期间回的血不记（用户 2026-11-07：「大招期间回的血不记录」）
	#    不然压制那 3 秒小球贴脸狂吸、边吸边攒，大招等于自己养自己
	_fresh()
	d.ult_heal_need = 50.0
	d._heal_charge = 10.0
	d._pin = _plain(Vector2(2000, 2000), 2)
	d._pin_t = 3.0
	d._add_heal_charge(30.0)
	_check(absf(d._heal_charge - 10.0) < 0.001,
		"压制期间回血不进蓄能（还是 %.1f，没涨到 40）" % d._heal_charge)
	d._add_heal_charge(999.0)
	_check(not d._ult_armed and absf(d._heal_charge - 10.0) < 0.001,
		"压制期间怎么回都不会就绪（%.1f）" % d._heal_charge)
	d._pin_t = 0.0
	d._end_pin()
	d._add_heal_charge(30.0)
	_check(absf(d._heal_charge - 40.0) < 0.001,
		"压制结束后照常记（%.1f）" % d._heal_charge)

	# 回血本身不受影响：压制期间照样能被打残了回上来
	_fresh()
	d.hp = 40.0
	d._pin = _plain(Vector2(2000, 2000), 2)
	d._pin_t = 3.0
	var hpin: float = d.hp
	var got_pin: float = d.heal(d.orb_heal_amount())
	_check(got_pin > 0.0 and d.hp > hpin,
		"压制期间回血本身照常生效（%.1f → %.1f），只是不记账" % [hpin, d.hp])
	_check(absf(d._heal_charge) < 0.001, "…但蓄能一条没记（%.1f）" % d._heal_charge)
	d._pin_t = 0.0
	d._end_pin()

	# ═══════════ ⑦ 攒好之后撞人 → 双人定住 ═══════════
	print("\n[⑦] 就绪时撞人：两个人一起钉住")
	_fresh()
	main.shake_t = 0.0
	d._ult_armed = true
	d.vel = Vector2(300, 0)
	var pin_foe = _plain(d.pos + Vector2(d.radius + 50.0 - 6.0, 0), 2)
	main.balls = [d, pin_foe]
	_tick(1.0 / 60.0)
	_check(d.is_pinning(), "撞上了 → 进入压制")
	_check(not d._ult_armed, "那发消耗掉了")
	_check(is_instance_valid(d._pin) and d._pin == pin_foe, "被压制的就是撞到的那一个")
	_check(absf(d._pin_t - d.ult_duration) < 0.05,
		"计时从 %.2f 秒开始" % d._pin_t)
	_check(pin_foe.stun_t > d.ult_duration - 0.05,
		"敌人被定住 %.2f 秒（要 = 压制时长）" % pin_foe.stun_t)
	_check(d.stays_still(), "自己也被钉住了")
	_check(absf(float(main.shake_t)) > 0.0, "锁住那一下震屏了（剩 %.2f 秒）" % main.shake_t)
	_check(absf(float(main.shake_amp) - d.ult_shake) < 0.5,
		"震动幅度 = ult_shake（%.1f）" % main.shake_amp)

	# 两个人都真的不动。
	#   ⚠ 刚撞上那一两帧会先把重叠的部分顶开（两边都是锚点，各退一半），
	#     所以先让它们「落位」，再量后面还动不动
	for _i in 12:
		_tick(1.0 / 60.0)
	var p0: Vector2 = d.pos
	var q0: Vector2 = pin_foe.pos
	var d0: float = pin_foe.pos.distance_to(d.pos)
	for _i in 30:
		_tick(1.0 / 60.0)
	_check(d.pos.distance_to(p0) < 0.6 and pin_foe.pos.distance_to(q0) < 0.6,
		"落位之后 30 帧没挪动（%.2f / %.2f px）" % [d.pos.distance_to(p0), pin_foe.pos.distance_to(q0)])
	_check(absf(pin_foe.pos.distance_to(d.pos) - d0) < 0.6, "两者之间距离稳住了（%.1f px）" % d0)

	# ═══════════ ⑧ 压制期间转速翻倍 ═══════════
	print("\n[⑧] 压制期间转速加快")
	var pin_step: float = 0.0
	var pa: float = d._phase
	d.update(1.0 / 60.0)
	pin_step = fposmod(pa - d._phase, TAU)
	d._end_pin()
	var idle_step: float = 0.0
	var ia: float = d._phase
	d.update(1.0 / 60.0)
	idle_step = fposmod(ia - d._phase, TAU)
	_check(idle_step > 0.0 and pin_step > 0.0, "两边都测到了（%.5f / %.5f）" % [pin_step, idle_step])
	_check(absf(pin_step / idle_step - d.ult_spin_mult) < 0.05,
		"压制期间快 %.2f 倍（应 = %.2f）" % [pin_step / idle_step, d.ult_spin_mult])

	# ═══════════ ⑨ 压制期间挨的伤害一比一转过去 ═══════════
	print("\n[⑨] 挨的伤害一比一压给被压制的人")
	_fresh()
	d._ult_armed = true
	d.vel = Vector2(300, 0)
	var mf = _plain(d.pos + Vector2(d.radius + 50.0 - 6.0, 0), 2)
	mf.hp = 400.0
	mf.max_hp = 400.0
	main.balls = [d, mf]
	_tick(1.0 / 60.0)
	_check(d.is_pinning(), "压制起手成功")

	var hitter = _plain(d.pos + Vector2(-500, 0), 3)
	main.balls.append(hitter)
	var mhp0: float = mf.hp
	var dhp0: float = d.hp
	main.damage(d, 10.0, hitter)
	_check(absf((dhp0 - d.hp) - 10.0) < 0.01, "自己掉了 10 点（实 %.2f）" % (dhp0 - d.hp))
	_check(absf((mhp0 - mf.hp) - 10.0) < 0.01,
		"被压制的人同步掉了 %.2f（要正好 10）" % (mhp0 - mf.hp))
	_check(absf(d._mirror_acc - 10.0) < 0.01, "这次压制累计转嫁 %.1f" % d._mirror_acc)
	# 一半一下也照转（不是只看整数）
	var mhp1: float = mf.hp
	main.damage(d, 2.5, hitter)
	_check(absf((mhp1 - mf.hp) - 2.5) < 0.01, "2.5 点也原样转过去（%.2f）" % (mhp1 - mf.hp))
	# 无敌/盾挡掉的那些不该转
	var mhp2: float = mf.hp
	d.invulnerable = true
	main.damage(d, 50.0, hitter)
	d.invulnerable = false
	_check(absf(mf.hp - mhp2) < 0.0001, "自己没掉血的那一下不转（对方还是 %.1f）" % mf.hp)

	# 没在压制时不转
	d._end_pin()
	var a3: float = mf.hp
	main.damage(d, 5.0, hitter)
	_check(absf(mf.hp - a3) < 0.0001, "解除压制后挨打不再转嫁")

	# ═══════════ ⑩ 3 秒后自动解除 ═══════════
	print("\n[⑩] 压制自己结束")
	_fresh()
	d._ult_armed = true
	d.vel = Vector2(300, 0)
	var ef = _plain(d.pos + Vector2(d.radius + 50.0 - 6.0, 0), 2)
	ef.hp = 9999.0
	ef.max_hp = 9999.0
	main.balls = [d, ef]
	_tick(1.0 / 60.0)
	_check(d.is_pinning(), "压制起手")
	var used: int = 0
	while d.is_pinning() and used < 400:
		_tick(1.0 / 60.0)
		used += 1
	_check(not d.is_pinning(), "自己结束了（%d 帧 ≈ %.2f 秒）" % [used, float(used) / 60.0])
	_check(absf(float(used) / 60.0 - d.ult_duration) < 0.15,
		"持续时间 ≈ %.1f 秒（实测 %.2f）" % [d.ult_duration, float(used) / 60.0])
	_check(ef.stun_t <= 0.001, "敌人也解开了（%.2f）" % ef.stun_t)
	_check(not d.stays_still(), "自己也能动了")
	_check(ef.vel.length() > 1.0 or d.vel.length() > 1.0, "两边都重新跑起来了")

	# ═══════════ ⑪ 被压制的人死了 → 立刻解除 ═══════════
	print("\n[⑪] 被压制的人死了")
	_fresh()
	d._ult_armed = true
	d.vel = Vector2(300, 0)
	var kf = _plain(d.pos + Vector2(d.radius + 50.0 - 6.0, 0), 2)
	kf.hp = 5.0
	kf.max_hp = 5.0
	main.balls = [d, kf]
	_tick(1.0 / 60.0)
	_check(d.is_pinning(), "压制起手")
	var k_hitter = _plain(d.pos + Vector2(-500, 0), 3)
	main.balls.append(k_hitter)
	main.damage(kf, 999.0, k_hitter)     # 先把他打死
	_check(not kf.alive, "被压制的人已经死了")
	_tick(1.0 / 60.0)
	_check(not d.is_pinning(), "压制立刻解除（不会拖着一具尸体）")
	_check(d.stun_t <= 0.0015, "自己也当场放开（剩 %.4f 秒定身）" % d.stun_t)
	_tick(1.0 / 60.0)
	_check(d.vel.length() > 1.0, "放开之后速度还回来了（%.1f）—— 没卡死在原地" % d.vel.length())

	# 自己死了也要解除
	_fresh()
	d._ult_armed = true
	d.vel = Vector2(300, 0)
	var sf = _plain(d.pos + Vector2(d.radius + 50.0 - 6.0, 0), 2)
	sf.hp = 9999.0
	sf.max_hp = 9999.0
	main.balls = [d, sf]
	_tick(1.0 / 60.0)
	_check(d.is_pinning(), "压制起手（自己死的那条）")
	d.alive = false
	d.update(1.0 / 60.0)
	_check(not d.is_pinning(), "自己死了 → 压制解除")
	d.alive = true

	# ═══════════ ⑫ 就绪时撞队友不压制 ═══════════
	print("\n[⑫] 就绪时撞的是队友")
	_fresh()
	d._ult_armed = true
	d.team = 1
	d.vel = Vector2(300, 0)
	var ally = _plain(d.pos + Vector2(d.radius + 50.0 - 6.0, 0), 1)
	main.balls = [d, ally]
	_tick(1.0 / 60.0)
	_check(not d.is_pinning(), "队友撞上来不压制")
	_check(d._ult_armed, "那一发还留着")
	d.team = 0

	# ═══════════ ⑬ 毛猴这类附属实体也扫得到 ═══════════
	print("\n[⑬] 附属实体（毛猴）照样被小球打到")
	_fresh()
	d.orbit_turns = 0.0
	d._phase = 0.0
	d.hp = 60.0
	var monkey = _plain(d.orb_pos(0), 2)
	monkey.is_minion = true
	monkey.hp = 5.0
	monkey.max_hp = 5.0
	main.balls = [d, monkey]
	_tick(1.0 / 60.0)
	_check(monkey.hp < 5.0, "毛猴掉了血（%.1f）" % monkey.hp)

	# ═══════════ ⑭ 参数开关（0 = 关掉各自那一块）═══════════
	print("\n[⑭] 关掉各个旋钮")
	_fresh()
	d.orbit_turns = 0.0
	d._phase = 0.0
	d.orb_damage = 0.0
	d.hp = 60.0
	var zf = _plain(d.orb_pos(0), 2)
	main.balls = [d, zf]
	var z0: float = zf.hp
	var zh: float = d.hp
	_tick(1.0 / 60.0)
	_check(absf(zf.hp - z0) < 0.0001, "orb_damage = 0 → 只回血不打人")
	_check(d.hp > zh, "照样回血（%.1f → %.1f）" % [zh, d.hp])
	d.orb_damage = 4.0
	d.orb_heal = 0.0
	var zh2: float = d.hp
	d._orb_cd.clear()
	_tick(1.0 / 60.0)
	_check(absf(d.hp - zh2) < 0.0001, "orb_heal = 0 → 只打人不回血")
	d.orb_heal = 2.0

	# 只有 1 颗小球时也能跑
	d.orb_count = 1.0
	_check(d.orb_count_i() == 1, "小球数调 1 生效")
	d.orb_count = 9.0
	_check(d.orb_count_i() == 8, "小球数上限兜到 8")
	d.orb_count = 3.0

	# ═══════════ ⑮ HUD 文案 ═══════════
	print("\n[⑮] 侧边数据卡的一句话状态")
	_fresh()
	d._heal_charge = 20.0
	_check(d.phase_text().find("20") >= 0, "未就绪：显示蓄能进度（%s）" % d.phase_text())
	d._ult_armed = true
	_check(d.phase_text().find("就绪") >= 0, "就绪：显示已就绪（%s）" % d.phase_text())
	d._ult_armed = false
	d.ult_heal_need = 0.0
	_check(d.phase_text().find("无需") >= 0, "关掉机制：显示无需蓄能（%s）" % d.phase_text())

	# ═══════════ ⑯ 压制期间禁技 ═══════════
	#  用户 2026-11-07：「大招压制期间，任何球的技能都将被打断，
	#  以及在被压制期间不能释放，包括剑士的剑旋转」
	#  ⚠ 这是【两条线】：stun_t 只把速度打成 0，silence_t 才管技能。
	#    只测 stun 是测不出这条需求的
	print("\n[⑯] 压制期间：技能被打断 + 放不出来")

	# ── (a) 剑客的绕体旋转剑当场停转
	var asn = load("res://balls/assassin.gd").new()
	asn.world = main
	asn.on_spawn()
	asn.alive = true
	asn.hp = asn.max_hp
	asn.team = 2
	asn.pos = Vector2(400, 400)
	_fresh()
	d._ult_armed = true
	d.vel = Vector2(300, 0)
	asn.pos = d.pos + Vector2(d.radius + asn.radius - 6.0, 0)
	main.balls = [d, asn]
	_tick(1.0 / 60.0)
	_check(d.is_pinning(), "（a）压制起手成功")
	_check(asn.skill_blocked(), "（a）被压制的人进入禁技")
	_check(absf(asn.silence_t - d.ult_duration) < 0.05,
		"（a）禁技时长 %.2f 秒（应 = 压制时长 %.2f）" % [asn.silence_t, d.ult_duration])

	var asn_a: float = asn.sword_angle
	for _i in 30:
		_tick(1.0 / 60.0)
	_check(absf(asn.sword_angle - asn_a) < 0.001,
		"（a）绕体旋转剑停住了（30 帧转了 %.5f 弧度）" % absf(asn.sword_angle - asn_a))

	# ── (b) 解封之后剑接着转（不是永久停住）
	for _i in int(d.ult_duration * 60.0) + 10:
		_tick(1.0 / 60.0)
	_check(not asn.skill_blocked(), "（b）压制结束 → 禁技自动解除")
	var asn_b: float = asn.sword_angle
	for _i in 10:
		_tick(1.0 / 60.0)
	_check(absf(asn.sword_angle - asn_b) > 0.01, "（b）解封后剑重新转起来")

	# ── (c) 圣剑的「举剑蓄力」被打断：半空的巨剑不留
	var swd = load("res://balls/sword.gd").new()
	swd.world = main
	swd.on_spawn()
	swd.alive = true
	swd.hp = swd.max_hp
	swd.team = 2
	swd.pos = Vector2(400, 400)
	swd.sky_pending = true          # 假装正在蓄力
	swd.sky_t = 0.3
	swd.swing_anim = 0.5
	swd.silence(1.5)
	_check(not swd.sky_pending, "（c）举剑蓄力被打断（sky_pending 归 false）")
	_check(absf(swd.sky_t) < 0.001, "（c）蓄力进度清零")
	_check(swd.sky_drop < 0.0, "（c）半空的巨剑一起消失（sky_drop = -1）")
	_check(swd.swing_anim < 0.0, "（c）挥剑残影收掉")
	_check(swd.skill_blocked(), "（c）并进入禁技")

	# ── (d) 禁技期间出不了手：计时不推进
	#     ⚠ 帧数要留在禁技时长之内：跑到解封那一帧，phase_t 会正常加上一帧的 dt
	var d_atk: float = swd.atk_t
	var d_phase: float = swd.phase_t
	for _i in 60:
		swd.update(1.0 / 60.0)
	_check(absf(swd.atk_t - d_atk) < 0.001 and absf(swd.phase_t - d_phase) < 0.001,
		"（d）禁技 1 秒：出手计时和阶段计时都没动（%.3f / %.3f）" % [swd.atk_t - d_atk, swd.phase_t - d_phase])
	_check(swd.skill_blocked(), "（d）1 秒后还在禁技里（时长 1.5 秒）")

	# ── (e) 禁技只封自己，不影响东皇这一边
	_check(not d.skill_blocked(), "（e）东皇自己照常（压制方才放得出来）")

	# ── (f) 提前断掉压制 → 对方当场解封，不用等满 3 秒
	_fresh()
	d._ult_armed = true
	d.vel = Vector2(300, 0)
	var f_foe = _plain(d.pos + Vector2(d.radius + 50.0 - 6.0, 0), 2)
	main.balls = [d, f_foe]
	_tick(1.0 / 60.0)
	_check(f_foe.skill_blocked(), "（f）压制中：对方被封")
	d._end_pin()
	_check(not f_foe.skill_blocked(), "（f）提前断掉 → 当场解封（不等 3 秒）")

	# ── (g) 时长口径：重复调用取更长的那个，0 秒不生效
	_fresh()
	var g_t = _plain(Vector2(300, 300), 2)
	g_t.silence(0.0)
	_check(absf(g_t.silence_t) < 0.001, "（g）silence(0) 不生效")
	g_t.silence(3.0)
	g_t.silence(1.0)
	_check(absf(g_t.silence_t - 3.0) < 0.001, "（g）再给一个更短的不会把时长缩短（%.2f）" % g_t.silence_t)
	g_t.silence(5.0)
	_check(absf(g_t.silence_t - 5.0) < 0.001, "（g）给更长的会延长（%.2f）" % g_t.silence_t)
	g_t.unsilence()
	_check(not g_t.skill_blocked(), "（g）unsilence 立刻解封")

	# ── (h) 全部球种：压上去都不报错，且都进禁技
	#     ⚠ 这一条是防「新加一个球忘了写 interrupt_skill」的兜底
	#     ⚠ 只调 silence + 查状态、不跑每球的 update：headless 下有的球 update
	#       要建贴图 / 读 world 的若干字段，那是环境依赖，跟这条需求无关
	var sealed_ok := true
	var clear_ok := true
	var names: Array = []
	for script in main.BALL_TYPES:
		var bb = script.new()
		bb.world = main
		bb.team = 2
		bb.pos = Vector2(400, 400)
		bb.on_spawn()
		bb.silence(1.0)
		names.append(bb.display_name)
		if not bb.skill_blocked():
			sealed_ok = false
		# 禁技期间真跑几帧：防「入口判定的位置不对，解引用到了空对象」
		main.balls = [bb]
		for _i2 in 3:
			bb.update(1.0 / 60.0)
		bb.unsilence()
		if bb.skill_blocked():
			clear_ok = false
	_check(sealed_ok and names.size() >= 18,
		"（h）%d 个球全被封住（%s）" % [names.size(), ", ".join(names)])
	_check(clear_ok, "（h）全部解封干净（unsilence 后没有一个还封着）")

	# 收尾
	main.shake_t = 0.0
	main.shake_amp = 0.0
	print("")
	if fails == 0:
		print("✅ 东皇球自检全绿：%d/%d" % [total - fails, total])
	else:
		print("❌ 东皇球自检失败 %d 条（共 %d 条）" % [fails, total])
	quit(0 if fails == 0 else 1)
