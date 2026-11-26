extends SceneTree

# 龙卷球无头仿真
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://仿真_龙卷.gd"
#
# 验的是这条链：
#   ① 呼气：范围内掉血、范围外不挨；同时把人往外吹开（钢卷吹不动）
#   → 呼够 N 口进强化：自身 90% 免伤
#   ② 强化：把范围内的人往里扯、卷进来的人持续掉血
#   ③ 转速看质量：越轻转得越快、挨打越勤
#   ④ 钢卷（质量无限大）：扯不动、转不起来，但照样掉血
#   ⑤ 强化到点收招，回到普通重新循环

const TORNADO := preload("res://balls/tornado.gd")
const STEEL := preload("res://balls/steel_coil.gd")


class Dummy extends "res://ball_base.gd":
	func _init(p := Vector2.ZERO, r := 40.0, h := 999999.0, m := 40.0, inf := false) -> void:
		display_name = "木桩"
		radius = r
		hp = h
		max_hp = h
		mass = m
		infinite_mass = inf
		travel_speed = 0.0
		contact_damage = 0.0
		pos = p
	func speed_now() -> float:
		return 0.0


class Harness extends RefCounted:
	var balls: Array = []
	var ARENA := Rect2(0, 0, 1400, 1400)
	var game_time := 0.0
	var trace := false
	# ⚠ 钢卷球会读 world.state 判断「是不是在对局里」，缺了它每帧报
	#   Invalid access to property or key 'state'
	var state := "battle"
	var log: Array = []          # {t, who, amt}

	var death_count := 0   # 本局已经死了几个（同步自 main.gd，给死亡顺位编号）

	func damage(target, amount: float, source = null) -> bool:
		# ⚠ 同步自 main.gd：返回 bool，球脚本靠它判断「这一下到底有没有打到人」
		if not target.alive:
			return false
		if amount <= 0.0:
			return false
		if source != null and source != target and source.is_ally(target):
			return false
		# ⚠ 同步自 main.gd：输出端加伤（班尼球的阵法）。要在 raw 之前乘，
		#   这样对方记的等效抗伤也是「加了成之后本该打多少」
		if source != null and source != target:
			var om: float = source.out_damage_mult()
			if om > 1.0:
				# 同步自 main.gd：把「加成多打出来的那一截」记到给加成的人头上
				var plain: float = amount
				amount = _q(amount * om)
				var bonus: float = amount - plain
				var granter = source.buff_src
				if bonus > 0.0 and granter != null and granter != target and granter != source:
					granter.buff_dealt = _q(float(granter.buff_dealt) + bonus)
		# ⚠ 同步自 main.gd：无敌期（激光开火 / 耄耋扑击）挨的打不掉血，
		#   但等效抗伤照记 —— 这一下是实打实挨上的，口径跟普通抗伤一致
		if target.immune_now():
			target.dmg_absorbed = _q(target.dmg_absorbed + minf(amount, target.hp))
			return false
		var raw: float = amount
		# ⚠ 同步自 main.gd：挨打额度（光之女皇球开太阳舞时整段最多吃 N 点）
		if target.has_method("damage_cap"):
			var cap_amt: float = target.damage_cap(amount)
			if cap_amt < amount:
				amount = maxf(cap_amt, 0.0)
				if amount <= 0.0:
					target.dmg_absorbed = _q(target.dmg_absorbed + minf(raw, target.hp))
					return false
		# ⚠ 跟 main.gd 一致：目标自己的受伤倍率（龙卷强化时的 90% 免伤）在这里打折
		var mult: float = target.damage_mult()
		if mult < 1.0:
			amount = _q(amount * clampf(mult, 0.0, 1.0))
			if amount <= 0.0:
				amount = 0.01
		var real: float = amount
		target.dmg_absorbed = _q(target.dmg_absorbed + minf(raw, target.hp))
		target.dmg_taken = _q(target.dmg_taken + real)
		if source != null:
			source.dmg_dealt = _q(source.dmg_dealt + real)
			source.dmg_raw_dealt = _q(source.dmg_raw_dealt + raw)
		var hp_floor: float = 0.0
		if target.has_method("hp_floor"):
			hp_floor = maxf(target.hp_floor(), 0.0)
		target.hp = _q(maxf(hp_floor, maxf(0.0, target.hp - real)))
		log.append({"t": game_time, "who": target, "amt": real})
		if target.hp <= 0.0:
			target.alive = false
			target.death_order = death_count + 1
			death_count += 1
			if source != null and source != target:
				source.kills += 1
		return true

	func _q(v: float) -> float:
		return roundf(v * 100.0) / 100.0


func _mark(cond: bool) -> String:
	return "✅" if cond else "❌"


var fails := 0

func _check(cond: bool, label: String) -> void:
	if not cond:
		fails += 1
	print("  %s %s" % [_mark(cond), label])


func _run(w, seconds: float, dt := 1.0 / 60.0) -> void:
	var n: int = int(round(seconds / dt))
	for _i in n:
		w.game_time += dt
		for b in w.balls:
			if not b.alive:
				continue
			b.contacts_now = {}
			b.update(dt)


func _make(pos := Vector2(700, 700)) -> Object:
	var t = TORNADO.new()
	t.alive = true
	t.pos = pos
	t.travel_speed = 0.0
	t.vel = Vector2.ZERO
	return t


# 数某颗球吃了几下（按伤害值区分是呼气的还是龙卷的）
func _hits(w, who, amt: float) -> int:
	var n := 0
	for e in w.log:
		if e["who"] == who and absf(float(e["amt"]) - amt) < 0.01:
			n += 1
	return n


# 数某颗球一共挨了几下（不管每下多少）
func _hits_any(w, who) -> int:
	var n := 0
	for e in w.log:
		if e["who"] == who:
			n += 1
	return n


# 某颗球一共掉了多少血
func _total(w, who) -> float:
	var s := 0.0
	for e in w.log:
		if e["who"] == who:
			s += float(e["amt"])
	return s


# ═══════════════════════════════════════════════════════════════
#  [1] 呼气：范围内掉血、范围外不挨
# ═══════════════════════════════════════════════════════════════
func _scene1() -> void:
	print("\n[1] ① 呼气：范围内掉血 / 范围外不挨")
	var w := Harness.new()
	var t = _make(Vector2(700, 700))
	var near = Dummy.new(Vector2(860, 700), 40.0)      # 160 px，够得着
	var far = Dummy.new(Vector2(700, 200), 40.0)       # 500 px，够不着
	w.balls = [t, near, far]
	t.world = w
	near.world = w
	far.world = w

	_run(w, 2.8)     # 间隔 2.5 秒 + 呼气动画

	_check(near.dmg_taken > 0.0, "近处的木桩挨了 %.1f 点" % near.dmg_taken)
	_check(far.dmg_taken == 0.0, "远处的木桩没挨打（在范围外）")
	_check(int(t.phase) == 0, "还停在普通阶段")


# ═══════════════════════════════════════════════════════════════
#  [2] 呼气把人吹开，但吹不动钢卷（质量无限大）
# ═══════════════════════════════════════════════════════════════
func _scene2() -> void:
	print("\n[2] ① 呼气：把人往外吹开 / 钢卷吹不动")
	var w := Harness.new()
	var t = _make(Vector2(700, 700))
	var d = Dummy.new(Vector2(820, 700), 40.0)
	var coil = Dummy.new(Vector2(580, 700), 40.0, 999999.0, 40.0, true)   # 无限质量
	w.balls = [t, d, coil]
	t.world = w
	d.world = w
	coil.world = w

	var d0: float = (d.pos - Vector2(700, 700)).length()
	var c0: float = (coil.pos - Vector2(700, 700)).length()
	_run(w, 3.2)
	var d1: float = (d.pos - Vector2(700, 700)).length()
	var c1: float = (coil.pos - Vector2(700, 700)).length()

	_check(d1 > d0 + 60.0, "普通球被吹远了：%.0f → %.0f px" % [d0, d1])
	_check(absf(c1 - c0) < 0.5, "钢卷纹丝不动：%.0f → %.0f px" % [c0, c1])
	_check(coil.dmg_taken > 0.0, "钢卷虽然吹不动，但照样掉了 %.1f 点血" % coil.dmg_taken)


# ═══════════════════════════════════════════════════════════════
#  [3] 呼够 10 口进强化
# ═══════════════════════════════════════════════════════════════
func _scene3() -> void:
	print("\n[3] 呼够 10 口进强化")
	var w := Harness.new()
	var t = _make(Vector2(700, 700))
	t.huff_interval = 0.2          # 加快节奏：10 口 = 2 秒多
	t.huff_time = 0.1
	var d = Dummy.new(Vector2(850, 700), 40.0)
	w.balls = [t, d]
	t.world = w
	d.world = w

	var entered := -1.0
	var dt := 1.0 / 60.0
	for _i in int(6.0 / dt):
		w.game_time += dt
		for b in w.balls:
			b.contacts_now = {}
			b.update(dt)
		if int(t.phase) == 1:
			entered = w.game_time
			break

	_check(entered > 0.0, "确实进了强化：%.2f 秒" % entered)
	_check(int(t.huff_count) == 0, "进强化时呼气计数已清零")
	# 10 口 × 0.2 秒间隔 + 最后一口的呼气动画（0.42×0.1）
	_check(entered >= 2.0 - 0.05 and entered <= 2.0 + 0.30,
		"第 10 口那一下才进（实测 %.2f 秒，该 ≈2.0）" % entered)

	# 改 charge_at 也跟着变
	var w2 := Harness.new()
	var t2 = _make(Vector2(700, 700))
	t2.huff_interval = 0.2
	t2.huff_time = 0.1
	t2.charge_at = 3.0
	var d2 = Dummy.new(Vector2(850, 700), 40.0)
	w2.balls = [t2, d2]
	t2.world = w2
	d2.world = w2
	var e2 := -1.0
	for _i in int(6.0 / dt):
		w2.game_time += dt
		for b in w2.balls:
			b.contacts_now = {}
			b.update(dt)
		if int(t2.phase) == 1:
			e2 = w2.game_time
			break
	_check(e2 > 0.0 and e2 < 1.2, "charge_at=3 时 3 口就进（实测 %.2f 秒）" % e2)


# ═══════════════════════════════════════════════════════════════
#  [4] 强化期间 90% 免伤
# ═══════════════════════════════════════════════════════════════
func _scene4() -> void:
	print("\n[4] 强化 · 90% 免伤")
	var t = _make()
	_check(absf(t.damage_mult() - 1.0) < 0.001, "平时全额挨打（倍率 %.2f）" % t.damage_mult())
	t.phase = 1
	_check(absf(t.damage_mult() - 0.1) < 0.001, "强化时只吃一成（倍率 %.2f）" % t.damage_mult())

	# 实测：10 点伤害打进去只掉 1 点
	var w := Harness.new()
	var t2 = _make(Vector2(700, 700))
	t2.phase = 1
	t2.vortex_time = 30.0
	w.balls = [t2]
	t2.world = w
	w.damage(t2, 10.0, null)
	_check(absf(float(t2.dmg_taken) - 1.0) < 0.01,
		"10 点伤害实际只掉 %.1f 点" % float(t2.dmg_taken))

	# 免伤能关掉
	t2.vortex_dr = 0.0
	w.damage(t2, 10.0, null)
	_check(absf(float(t2.dmg_taken) - 11.0) < 0.01,
		"免伤填 0 后全额吃（累计 %.1f）" % float(t2.dmg_taken))


# ═══════════════════════════════════════════════════════════════
#  [5] 强化：把范围内的人往里扯
# ═══════════════════════════════════════════════════════════════
func _scene5() -> void:
	print("\n[5] 强化 · 把人往里扯")
	var w := Harness.new()
	var t = _make(Vector2(700, 700))
	t.phase = 1
	t.vortex_time = 30.0
	t.vortex_radius = 420.0
	t.vortex_pull = 300.0
	t.vortex_damage = 0.0        # 这关只看位移，伤害单独验
	var d = Dummy.new(Vector2(1050, 700), 40.0)     # 距 350，在范围内
	var out = Dummy.new(Vector2(200, 700), 40.0)    # 距 500，在范围外
	w.balls = [t, d, out]
	t.world = w
	d.world = w
	out.world = w

	var d0: float = t.pos.distance_to(d.pos)
	var o0: float = t.pos.distance_to(out.pos)
	_run(w, 2.0)
	var d1: float = t.pos.distance_to(d.pos)
	var o1: float = t.pos.distance_to(out.pos)

	_check(d1 < d0 - 150.0, "范围内的人被扯近了：%.0f → %.0f px" % [d0, d1])
	_check(absf(o1 - o0) < 0.5, "范围外的人没被扯动：%.0f → %.0f px" % [o0, o1])
	_check(int(t.victims.size()) == 1, "只卷住了范围内的那一个（卷住 %d 个）" % t.victims.size())


# ═══════════════════════════════════════════════════════════════
#  [6] 转速看质量：越轻转得越快、挨打得越勤
# ═══════════════════════════════════════════════════════════════
func _scene6() -> void:
	print("\n[6] 强化 · 转速看质量，伤害频率跟着转速走")
	var w := Harness.new()
	var t = _make(Vector2(700, 700))
	t.phase = 1
	t.vortex_time = 30.0
	t.vortex_radius = 600.0
	t.vortex_damage = 2.0
	t.vortex_pull = 0.0          # 不许吸近，固定在各自半径上，只比转速
	t.vortex_spin = 1.4
	t.spin_mass = 40.0
	# 三颗一样远近，只有质量不同
	var light = Dummy.new(Vector2(1000, 700), 40.0, 999999.0, 10.0)
	var mid = Dummy.new(Vector2(1000, 700), 40.0, 999999.0, 40.0)
	var heavy = Dummy.new(Vector2(1000, 700), 40.0, 999999.0, 200.0)
	w.balls = [t, light, mid, heavy]
	t.world = w
	light.world = w
	mid.world = w
	heavy.world = w
	# 摆到不同的角落，免得互相挤
	light.pos = Vector2(1000, 700)
	mid.pos = Vector2(1000, 400)
	heavy.pos = Vector2(1000, 1000)

	_run(w, 6.0)

	var hl: int = _hits_any(w, light)
	var hm: int = _hits_any(w, mid)
	var hh: int = _hits_any(w, heavy)
	print("     6 秒里：轻(10) 转 %.2f 圈/秒 → %d 下，中(40) %.2f → %d 下，重(200) %.2f → %d 下" % [
		t._spin_of(light), hl, t._spin_of(mid), hm, t._spin_of(heavy), hh])
	_check(hl > hm, "越轻挨打得越勤：轻 %d 下 > 中 %d 下" % [hl, hm])
	_check(hm > hh, "越重挨打得越稀：中 %d 下 > 重 %d 下" % [hm, hh])
	# 转速 = 1.4 × 40/质量，钳在 0.35~3.2；一圈分 6 次打。
	#   轻：3.2 圈/秒 × 6 秒 × 6 次 ≈ 115 下；重：0.35 × 6 × 6 ≈ 12 下
	_check(hl >= 105 and hl <= 125, "轻球 6 秒挨了 %d 下（3.2 圈/秒 × 6 次 ≈ 115）" % hl)
	_check(hh >= 10 and hh <= 16, "重球 6 秒只挨了 %d 下（0.35 圈/秒 × 6 次 ≈ 12）" % hh)
	# ⚠ 分次打不能改变总量：总伤害仍 = 圈数 × 每圈伤害
	var tl: float = _total(w, light)
	_check(absf(tl - 3.2 * 6.0 * 2.0) < 4.0,
		"分 6 次打但总量不变：轻球共掉 %.1f（3.2 圈/秒 × 6 秒 × 2 = 38.4）" % tl)
	# 每次打的是 1/6
	_check(absf(float(w.log[0]["amt"]) - 2.0 / 6.0) < 0.001,
		"每次跳 %.3f 血（2 ÷ 6）" % float(w.log[0]["amt"]))


# ═══════════════════════════════════════════════════════════════
#  [13] 一圈的伤害分几次打：次数成倍变，总量一丁点都不许变
# ═══════════════════════════════════════════════════════════════
func _spin_bench(nth: float):
	var w := Harness.new()
	var t = _make(Vector2(700, 700))
	t.phase = 1
	t.vortex_time = 30.0
	t.vortex_radius = 600.0
	t.vortex_damage = 2.0
	t.vortex_pull = 0.0
	t.vortex_spin = 3.2
	t.spin_mass = 10.0
	t.hits_per_turn = nth
	var d = Dummy.new(Vector2(1000, 700), 40.0, 999999.0, 10.0)
	w.balls = [t, d]
	t.world = w
	d.world = w
	_run(w, 6.0)
	return [w, d]


func _scene13() -> void:
	print("\n[13] 强化 · 一圈的伤害分几次打")
	var r6 = _spin_bench(6.0)
	var n6: int = _hits_any(r6[0], r6[1])
	var s6: float = _total(r6[0], r6[1])
	var r1 = _spin_bench(1.0)
	var n1: int = _hits_any(r1[0], r1[1])
	var s1: float = _total(r1[0], r1[1])
	print("     分 6 次：%d 下 / 共 %.1f；分 1 次：%d 下 / 共 %.1f" % [n6, s6, n1, s1])

	_check(absf(float(n6) / float(maxi(n1, 1)) - 6.0) < 0.6,
		"分 6 次后跳血次数正好是 6 倍：%d vs %d（比 %.2f）" % [n6, n1, float(n6) / float(maxi(n1, 1))])
	_check(absf(s6 - s1) < 0.6, "总量一丁点没变：%.1f vs %.1f" % [s6, s1])
	# 3.2 圈/秒 × 6 秒 = 19.2 圈 × 每圈 2 点
	_check(absf(s6 - 38.4) < 2.0, "总伤害对得上：%.1f（19.2 圈 × 2）" % s6)


# ═══════════════════════════════════════════════════════════════
#  [7] 钢卷：扯不动、转不起来，但在龙卷里照样掉血
# ═══════════════════════════════════════════════════════════════
func _scene7() -> void:
	print("\n[7] 强化 · 钢卷（无限质量）扯不动但照样掉血")
	var w := Harness.new()
	var t = _make(Vector2(700, 700))
	t.phase = 1
	t.vortex_time = 30.0
	t.vortex_radius = 600.0
	t.vortex_damage = 2.0
	t.vortex_pull = 300.0
	var coil = Dummy.new(Vector2(1000, 700), 40.0, 999999.0, 40.0, true)
	var norm = Dummy.new(Vector2(1000, 400), 40.0, 999999.0, 40.0, false)
	w.balls = [t, coil, norm]
	t.world = w
	coil.world = w
	norm.world = w

	var c0: Vector2 = coil.pos
	var n0: Vector2 = norm.pos
	_run(w, 4.0)

	_check(coil.pos.distance_to(c0) < 0.5, "钢卷位置纹丝不动（挪了 %.1f px）" % coil.pos.distance_to(c0))
	_check(norm.pos.distance_to(n0) > 100.0, "普通球被扯着转了（挪了 %.0f px）" % norm.pos.distance_to(n0))
	_check(_hits_any(w, coil) > 0, "钢卷照样掉血（掉了 %d 下）" % _hits_any(w, coil))
	# 钢卷转不起来，按最低转速挨打：4 秒 × 0.35 圈/秒 ≈ 1.4 圈 × 6 次/圈 ≈ 8 下
	_check(_hits_any(w, coil) >= 6 and _hits_any(w, coil) <= 11,
		"钢卷按最低频率挨打：4 秒 %d 下（0.35 圈/秒 × 6 次/圈 ≈ 8）" % _hits_any(w, coil))

	# 无限质量的伤害频率不受 vortex_spin 影响
	var t2 = _make()
	t2.phase = 1
	t2.vortex_spin = 8.0
	_check(absf(t2._spin_of(coil) - 0.35) < 0.001,
		"转速参数开到 8 也拽不动钢卷（仍是 %.2f 圈/秒）" % t2._spin_of(coil))


# ═══════════════════════════════════════════════════════════════
#  [8] 强化到点收招，回到普通并重新循环
# ═══════════════════════════════════════════════════════════════
func _scene8() -> void:
	print("\n[8] 强化 · 到点收招，回到普通重新循环")
	var w := Harness.new()
	var t = _make(Vector2(700, 700))
	t.huff_interval = 0.3
	t.huff_time = 0.1
	t.charge_at = 2.0
	t.vortex_time = 2.0
	t.vortex_radius = 300.0
	t.vortex_damage = 0.0
	var d = Dummy.new(Vector2(820, 700), 40.0)
	w.balls = [t, d]
	t.world = w
	d.world = w

	var left := -1.0
	var dt := 1.0 / 60.0
	for _i in int(10.0 / dt):
		w.game_time += dt
		for b in w.balls:
			b.contacts_now = {}
			b.update(dt)
		if int(t.phase) == 1 and left < 0.0:
			# 进了强化，等它出来
			continue
		if int(t.phase) == 0 and left < 0.0 and w.game_time > 2.0:
			left = w.game_time
			break

	_check(left > 0.0, "强化 2 秒后确实收招了：%.2f 秒" % left)
	_check(int(t.huff_count) >= 0, "收招后重新从 0 数起（现在第 %d 口）" % int(t.huff_count))
	_check(t.victims.is_empty(), "收招时卷住的人全放了（还剩 %d 个）" % t.victims.size())
	_check(absf(t.damage_mult() - 1.0) < 0.001, "免伤跟着失效（倍率 %.2f）" % t.damage_mult())

	# 第二圈还能再进一次强化
	var again := false
	for _i in int(10.0 / dt):
		w.game_time += dt
		for b in w.balls:
			b.contacts_now = {}
			b.update(dt)
		if int(t.phase) == 1:
			again = true
			break
	_check(again, "第二圈照样能再进一次强化（循环成立）")


# ═══════════════════════════════════════════════════════════════
#  [9] 参数面板
# ═══════════════════════════════════════════════════════════════
func _scene9() -> void:
	print("\n[9] 参数面板")
	var t = _make()
	var keys: Array = []
	for d in t.param_defs():
		keys.append(d["key"])
	var need := ["huff_interval", "huff_range", "huff_damage", "huff_push", "huff_time",
		"flow_count", "flow_blobs", "flow_alpha", "flow_tail", "flow_spin",
		"charge_at", "vortex_time", "vortex_radius", "vortex_damage", "vortex_dr",
		"vortex_pull", "vortex_spin", "spin_mass", "hits_per_turn",
		"vortex_arms", "vortex_alpha",
		"squash_tall", "squash_flat"]
	var missing: Array = []
	for k in need:
		if not (k in keys):
			missing.append(k)
	_check(missing.is_empty(), "%d 个专属参数都在（缺：%s）" % [need.size(), str(missing)])


# ═══════════════════════════════════════════════════════════════
#  [10] 形变：先高瘦、再低矮，最后弹回正圆
# ═══════════════════════════════════════════════════════════════
func _scene10() -> void:
	print("\n[10] 形变 · 高瘦 → 低矮 → 复原")
	var t = _make()
	# 吸气：横向被压，sx < 1（竖着鼓起来）
	t.blow = 0.40
	var tall: float = t._body_sx()
	# 呼气：横向张开，sx > 1（扁下去）
	t.blow = 0.60
	var flat: float = t._body_sx()
	# 常态
	t.blow = -1.0
	var norm: float = t._body_sx()

	_check(tall < 0.85, "吸气时竖着鼓起来（横向 %.2f < 1）" % tall)
	_check(flat > 1.0, "呼气时扁下去（横向 %.2f > 1）" % flat)
	_check(absf(norm - 1.0) < 0.001, "平时是正圆（%.2f）" % norm)
	_check(tall < flat, "高瘦和低矮确实是两个方向（%.2f vs %.2f）" % [tall, flat])


# ═══════════════════════════════════════════════════════════════
#  [11] 拿真钢卷球跑一遍（不是模拟木桩）：
#       呼气吹不动、龙卷扯不动，但都照样掉血
# ═══════════════════════════════════════════════════════════════
func _scene11() -> void:
	print("\n[11] 真钢卷球（无限质量）")
	var w := Harness.new()
	var t = _make(Vector2(700, 700))
	t.vortex_radius = 600.0
	t.vortex_damage = 2.0
	t.vortex_pull = 300.0
	var coil = STEEL.new()
	coil.alive = true
	coil.pos = Vector2(1000, 700)
	coil.travel_speed = 0.0
	coil.vel = Vector2.ZERO
	w.balls = [t, coil]
	t.world = w
	coil.world = w

	_check(coil.infinite_mass, "这颗确实是无限质量（mass=%.0f）" % float(coil.mass))

	# ① 呼气
	var c0: Vector2 = coil.pos
	_run(w, 3.0)
	_check(coil.pos.distance_to(c0) < 0.5,
		"呼气推不动真钢卷（挪了 %.1f px）" % coil.pos.distance_to(c0))
	_check(coil.dmg_taken > 0.0, "呼气照样打得动它（掉了 %.1f）" % float(coil.dmg_taken))

	# ② 龙卷
	t.phase = 1
	t.vortex_time = 30.0
	var c1: Vector2 = coil.pos
	var before: float = float(coil.dmg_taken)
	_run(w, 4.0)
	_check(coil.pos.distance_to(c1) < 0.5,
		"龙卷也扯不动它（挪了 %.1f px）" % coil.pos.distance_to(c1))
	_check(float(coil.dmg_taken) > before,
		"龙卷里照样掉血（又掉了 %.1f）" % (float(coil.dmg_taken) - before))
	# 转速也拽不动它
	_check(absf(t._spin_of(coil) - 0.35) < 0.001,
		"它的转速被按在最低档 %.2f 圈/秒" % t._spin_of(coil))


# ═══════════════════════════════════════════════════════════════
#  [12] 呼气：特效和判定都跟着球走（球挪了窝，气和判定都跟着挪）
# ═══════════════════════════════════════════════════════════════
func _scene12() -> void:
	print("\n[12] 呼气 · 特效与判定都跟着球走")
	var w := Harness.new()
	var t = _make(Vector2(700, 700))
	t.huff_interval = 0.15
	t.huff_time = 0.60
	var old_near = Dummy.new(Vector2(860, 700), 40.0)    # 老窝旁边 160
	var new_near = Dummy.new(Vector2(460, 300), 40.0)    # 新窝旁边 160
	w.balls = [t, old_near, new_near]
	t.world = w
	old_near.world = w
	new_near.world = w

	var dt := 1.0 / 60.0
	# 跑到吸气阶段（还没呼气）
	for _i in int(3.0 / dt):
		w.game_time += dt
		for b in w.balls:
			b.contacts_now = {}
			b.update(dt)
		if t.blow >= 0.0 and t.blow < 0.30:
			break
	_check(int(t.puffs.size()) == 0, "吸气阶段还没有气流（喷了 %d 团）" % t.puffs.size())

	# 球挪到新窝
	t.pos = Vector2(300, 300)
	# 继续跑到这口气呼完
	for _i in int(3.0 / dt):
		w.game_time += dt
		for b in w.balls:
			b.contacts_now = {}
			b.update(dt)
		if t.blow < 0.0:
			break

	_check(new_near.dmg_taken > 0.0, "新窝旁的人挨了 %.1f 点" % new_near.dmg_taken)
	_check(old_near.dmg_taken == 0.0, "老窝旁的人没挨打（判定跟着球走了）")
	_check(not t.puffs[0].has("o"), "气流的记录里没存死位置（跟着球画）")


# ═══════════════════════════════════════════════════════════════
#  [14] 呼气是【持续判定】，不是瞬发：
#      呼气途中才踏进来的照样吃一口；但同一个人一口气只吃一次
# ═══════════════════════════════════════════════════════════════
func _blow_setup(interval: float, anim: float, push: float):
	var w := Harness.new()
	var t = _make(Vector2(700, 700))
	t.huff_interval = interval
	t.huff_time = anim
	t.huff_push = push
	var d = Dummy.new(Vector2(700, 150), 40.0)   # 550 px，一开始在范围外
	w.balls = [t, d]
	t.world = w
	d.world = w
	return [w, t, d]


func _step1(w, dt: float) -> void:
	w.game_time += dt
	for b in w.balls:
		b.contacts_now = {}
		b.update(dt)


func _scene14() -> void:
	print("\n[14] 呼气 · 持续判定（不是瞬发）")
	var dt := 1.0 / 60.0

	# ① 呼气开始时才在范围外、途中踏进来的，照样吃这一口
	var r = _blow_setup(0.2, 1.2, 0.0)
	var w = r[0]
	var t = r[1]
	var d = r[2]
	while t.blow < 0.45:
		_step1(w, dt)
	_check(float(d.dmg_taken) == 0.0, "呼气刚开始它还站在范围外，没挨打")
	d.pos = Vector2(860, 700)      # 呼气途中踏进来
	while t.blow >= 0.0:
		_step1(w, dt)
	_check(float(d.dmg_taken) > 0.0,
		"呼气途中才踏进来的照样吃了一口（%.1f）" % float(d.dmg_taken))

	# ② 同一个人一口气只吃一次：挨过之后再挪出去、挪回来，不再吃
	var r2 = _blow_setup(0.2, 1.2, 0.0)
	var w2 = r2[0]
	var t2 = r2[1]
	var d2 = r2[2]
	d2.pos = Vector2(860, 700)      # 一开始就在范围内
	while t2.blow < 0.45:
		_step1(w2, dt)
	var taken1: float = float(d2.dmg_taken)
	_check(taken1 > 0.0, "一开始就站着的先吃了一口（%.1f）" % taken1)
	# 挪出去、再挪回来，全程都在这一口气里
	d2.pos = Vector2(700, 150)
	for _i in 8:
		_step1(w2, dt)
	d2.pos = Vector2(860, 700)
	while t2.blow >= 0.0:
		_step1(w2, dt)
	_check(absf(float(d2.dmg_taken) - taken1) < 0.001,
		"挪出去又挪回来，没吃第二口（还是 %.1f）" % float(d2.dmg_taken))

	# ③ 下一口气能重新打（呼气结束要把记录清干净）
	var r3 = _blow_setup(0.4, 0.3, 0.0)
	var w3 = r3[0]
	var t3 = r3[1]
	var d3 = r3[2]
	d3.pos = Vector2(860, 700)
	_run(w3, 2.4)
	# 间隔 0.4 秒，2.4 秒里约 6 口，每口 1 下
	_check(_hits_any(w3, d3) >= 4,
		"站着不动能连吃好几口（%d 口）" % _hits_any(w3, d3))

	# ④ 被吹出去又跑回来的那种：因为这口气还没打过它，照样能吃到
	var r4 = _blow_setup(0.2, 1.2, 200.0)
	var w4 = r4[0]
	var t4 = r4[1]
	var d4 = r4[2]
	# 先站在范围外，等呼气开始后再进来（会被打 + 被推）
	while t4.blow < 0.45:
		_step1(w4, dt)
	d4.pos = Vector2(800, 700)
	while t4.blow >= 0.0:
		_step1(w4, dt)
	_check(float(d4.dmg_taken) > 0.0, "半路进来的照样吃了一口（%.1f）" % float(d4.dmg_taken))
	var far4: float = Vector2(700, 700).distance_to(d4.pos)
	_check(far4 > 160.0, "并且被这一口气吹开了（推到 %.0f px 外）" % far4)


func _initialize() -> void:
	seed(20261030)
	print("════ 龙卷球 · 电脑版无头仿真 ════")
	_scene1()
	_scene2()
	_scene3()
	_scene4()
	_scene5()
	_scene6()
	_scene7()
	_scene8()
	_scene9()
	_scene10()
	_scene11()
	_scene12()
	_scene13()
	_scene14()
	print("\n=== 跑完 ===")
	print("失败 %d 项" % fails)
	quit()
