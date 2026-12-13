extends SceneTree

# 圣剑球无头仿真
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://仿真_剑.gd"
#
# 验的是这条链：
#   ① 挥剑：扇形内挨打、扇形外不挨；间隔从开局值匀速压到上限（不许第二剑就拉满）
#   → 打满「开局等待 + 加速 + 保持」（默认 3+2+5=10 秒）才进二阶段，一秒都不能少
#   ② 天降：锁血量最多的那个、定点砸（人跑开也砸原处）、范围内都吃
#   ③ 二阶段：同一套直线加速，每 sky_every 次出手砸一次地，打中的人定身几秒
#
# 剑球自己不动（travel_speed 设 0），只跑 update 里的计时和判定，不涉及物理

const SWORD := preload("res://balls/sword.gd")


class Dummy extends "res://ball_base.gd":
	func _init(p := Vector2.ZERO, r := 40.0, h := 999999.0) -> void:
		display_name = "木桩"
		radius = r
		hp = h
		max_hp = h
		mass = 40.0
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
		var mult: float = target.damage_mult()
		if mult < 1.0:
			amount = _q(amount * clampf(mult, 0.0, 1.0))
			if amount <= 0.0:
				amount = 0.01
		target.dmg_absorbed = _q(target.dmg_absorbed + minf(raw, target.hp))
		target.dmg_taken = _q(target.dmg_taken + amount)
		if source != null:
			source.dmg_dealt = _q(source.dmg_dealt + amount)
			source.dmg_raw_dealt = _q(source.dmg_raw_dealt + raw)
		var hp_floor: float = 0.0
		if target.has_method("hp_floor"):
			hp_floor = maxf(target.hp_floor(), 0.0)
		target.hp = _q(maxf(hp_floor, maxf(0.0, target.hp - amount)))
		log.append({"t": game_time, "who": target, "amt": amount})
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
	var s = SWORD.new()
	s.alive = true
	s.pos = pos
	s.travel_speed = 0.0
	s.vel = Vector2.ZERO
	return s


# ═══════════════════════════════════════════════════════════════
#  [1] 第一阶段的扇形：范围内挨打，范围外不挨
# ═══════════════════════════════════════════════════════════════
func _scene1() -> void:
	print("\n[1] ① 挥剑：扇形内挨打 / 扇形外不挨")
	var w := Harness.new()
	var s = _make(Vector2(700, 700))
	var near = Dummy.new(Vector2(880, 700), 40.0)     # 正右 180px，剑够得着
	var far = Dummy.new(Vector2(700, 300), 40.0)      # 正上 400px，扇形外
	w.balls = [s, near, far]
	s.world = w
	near.world = w
	far.world = w

	_run(w, 3.2)     # 只放第一次挥剑（3 秒一到就挥）

	_check(near.dmg_taken > 0.0, "正前方的木桩挨了 %.1f 点" % near.dmg_taken)
	_check(far.dmg_taken == 0.0, "正上方的木桩没挨打（在扇形外）")
	_check(int(s.phase) == 0, "还停在第 1 阶段")


# ═══════════════════════════════════════════════════════════════
#  [2] 一阶段出手间隔越来越短（直线加速，不许第二剑就拉满）
# ═══════════════════════════════════════════════════════════════
func _scene2() -> void:
	print("\n[2] 一阶段间隔越来越短")
	var w := Harness.new()
	var s = _make()
	var d = Dummy.new(Vector2(880, 700), 40.0)
	w.balls = [s, d]
	s.world = w
	d.world = w

	# ⚠ 只能跑到一阶段结束之前。跑过头就进二阶段了，
	#   采到的就不是一阶段的间隔，这条检查会假通过
	# 采「出手时刻」，相邻两次的差才是真实的间隔
	var fires: Array = []
	var last_c: int = 0
	while w.game_time < 9.0 and int(s.phase) == 0:
		_run(w, 0.05)
		if int(s.swing_count) > last_c:
			last_c = int(s.swing_count)
			fires.append(float(w.game_time))

	var ivs: Array = []
	for i in range(1, fires.size()):
		ivs.append(float(fires[i]) - float(fires[i - 1]))

	_check(ivs.size() >= 3, "采到 %d 个出手间隔" % ivs.size())
	if ivs.size() >= 3:
		# base=3 / accel=2 时第二剑间隔 ≈1.22：不到开局值（确实在加速），
		# 也远没到 0.1（没拉满）
		_check(ivs[0] > 0.8 and ivs[0] < 2.0,
			"第二剑没有一下拉满：%.2f（该在 0.8~2.0 之间）" % ivs[0])
		var mono := true
		# ⚠ 采样步长 0.05 秒，0.1 秒的间隔测出来会在 0.10/0.15 之间抖，
		#   判回升的容差必须大于采样步长，不然全在最密段假失败
		for i in range(1, ivs.size()):
			if float(ivs[i]) > float(ivs[i - 1]) + 0.06:
				mono = false
		_check(mono, "一次比一次短：%.2f → %.2f → %.2f" % [ivs[0], ivs[1], ivs[-1]])


# ═══════════════════════════════════════════════════════════════
#  [3] 一阶段必须打满「等待 + 加速 + 保持」才允许转阶段
# ═══════════════════════════════════════════════════════════════
func _when_phase2(s, w, limit := 60.0) -> float:
	var dt := 1.0 / 60.0
	for _i in int(limit / dt):
		w.game_time += dt
		for b in w.balls:
			if b.alive:
				b.contacts_now = {}
				b.update(dt)
		if int(s.phase) == 1:
			return w.game_time
	return -1.0


func _scene3() -> void:
	print("\n[3] 一阶段打满才转阶段")

	# ① 默认 3 + 2 + 5 = 10 秒：不能提前，也不能拖太久
	var w := Harness.new()
	var s = _make()
	var d1 = Dummy.new(Vector2(880, 700), 40.0, 5000.0)
	var d2 = Dummy.new(Vector2(520, 700), 40.0, 5000.0)
	w.balls = [s, d1, d2]
	s.world = w
	d1.world = w
	d2.world = w
	var t2 := _when_phase2(s, w)
	_check(t2 > 0.0, "确实进了二阶段：%.2f 秒" % t2)
	# 转阶段按帧判，容差给一帧出头就够
	_check(t2 >= 10.0 - 0.02, "没有提前转：%.2f 秒 ≥ 10.00 秒" % t2)
	_check(t2 <= 10.0 + 0.10, "也没拖过头：%.2f 秒 ≤ 10.10 秒" % t2)

	# ② 改参数（accel=4、hold=2 → 3+4+2=9 秒），转阶段时间必须跟着变
	var w2 := Harness.new()
	var s2 = _make()
	s2.phase1_accel = 4.0
	s2.phase1_hold = 2.0
	var e1 = Dummy.new(Vector2(880, 700), 40.0, 5000.0)
	w2.balls = [s2, e1]
	s2.world = w2
	e1.world = w2
	var t2b := _when_phase2(s2, w2)
	_check(t2b >= 9.0 - 0.02, "accel=4/hold=2 时照样没提前：%.2f 秒（总长该 9.00）" % t2b)
	_check(t2b <= 9.0 + 0.10, "也没拖过头：%.2f 秒 ≤ 9.10 秒" % t2b)

	# ③ 三个参数全填 0 下限：至少等出一剑就要转，不许卡死不转
	var w3 := Harness.new()
	var s3 = _make()
	s3.phase1_interval_base = 0.2
	s3.phase1_accel = 0.0
	s3.phase1_hold = 0.0
	var f1 = Dummy.new(Vector2(880, 700), 40.0, 5000.0)
	w3.balls = [s3, f1]
	s3.world = w3
	f1.world = w3
	var t2c := _when_phase2(s3, w3)
	_check(t2c > 0.0 and t2c <= 0.5, "参数压到下限时 0.2 秒后就转（实测 %.2f）" % t2c)


# ═══════════════════════════════════════════════════════════════
#  [4] 二阶段砸的是血量最多的那个
# ═══════════════════════════════════════════════════════════════
func _scene4() -> void:
	print("\n[4] ② 天降：锁定血量最多的")
	var w := Harness.new()
	var s = _make(Vector2(700, 700))
	s.phase = 1
	s.sky_every = 1
	# ⚠ interval 初值每帧会被 _current_interval() 重算，设了也白设；
	#   要马上出手就得压 phase2 的开局间隔、并把加速关掉
	s.phase2_interval_base = 0.05
	s.phase2_accel = 0.0
	s.atk_t = 0.0
	# 胖的在右边，瘦的在左边，都在场里
	# ⚠ 2026-12-12 新规则：近战范围内有人就出剑法、够不着才砸地。
	#   这两颗都得摆在近战够不着的距离外（> 300px），否则砸的就不是地了
	var fat = Dummy.new(Vector2(1150, 700), 40.0, 3000.0)
	var thin = Dummy.new(Vector2(250, 700), 40.0, 200.0)
	w.balls = [s, fat, thin]
	s.world = w
	fat.world = w
	thin.world = w

	_run(w, 1.4)      # 蓄力 0.55 + 下落

	print("     诊断：phase=%d sky_pending=%s sky_drop=%.2f sky_hit=%s 落点=%s 胖=%s" % [
		int(s.phase), str(s.sky_pending), float(s.sky_drop), str(s.sky_hit_done),
		str(s.sky_target), str(fat.pos)])
	_check(s.sky_target.distance_to(fat.pos) < 60.0,
		"落点贴着血量最多的那个（距离 %.0f px）" % s.sky_target.distance_to(fat.pos))
	_check(fat.dmg_taken > 0.0, "胖子吃了 %.1f 点" % fat.dmg_taken)


# ═══════════════════════════════════════════════════════════════
#  [5] 二阶段是定点：举剑时人跑开，砸的还是原处
# ═══════════════════════════════════════════════════════════════
func _scene5() -> void:
	print("\n[5] ② 天降：定点砸，人跑了也砸原处")
	var w := Harness.new()
	var s = _make(Vector2(700, 700))
	s.phase = 1
	s.sky_every = 1
	s.phase2_interval_base = 0.05
	s.phase2_accel = 0.0
	s.atk_t = 0.0
	var d = Dummy.new(Vector2(1200, 700), 40.0, 3000.0)   # ⚠ 500px：近战够不着，才会举剑
	w.balls = [s, d]
	s.world = w
	d.world = w

	# 跑到它举剑的那一刻
	var dt := 1.0 / 60.0
	for _i in int(3.0 / dt):
		w.game_time += dt
		for b in w.balls:
			if b.alive:
				b.contacts_now = {}
				b.update(dt)
		if s.sky_pending:
			break
	_check(s.sky_pending, "确实开始举剑了")
	var locked: Vector2 = s.sky_target
	var away_from: Vector2 = d.pos
	d.pos = Vector2(200, 200)          # 举剑途中跑掉

	# 让它把剑砸完
	for _i in int(3.0 / dt):
		w.game_time += dt
		for b in w.balls:
			if b.alive:
				b.contacts_now = {}
				b.update(dt)
		if s.sky_hit_done:
			break
	_check(locked.distance_to(away_from) < 60.0, "出手瞬间就锁死了位置")
	_check(d.dmg_taken == 0.0, "人都跑出范围了，砸不中（吃了 %.1f）" % d.dmg_taken)


# ═══════════════════════════════════════════════════════════════
#  [6] 参数面板完整性
# ═══════════════════════════════════════════════════════════════
func _scene6() -> void:
	print("\n[6] 参数面板")
	var s = _make()
	var keys: Array = []
	for d in s.param_defs():
		keys.append(d["key"])
	var need := ["phase1_interval_base", "phase1_interval_min",
		"phase1_accel", "phase1_hold",
		"phase2_interval_base", "phase2_interval_min",
		"phase2_accel",
		"sky_every", "sky_root_time",
		"swing_range", "swing_deg", "swing_damage",
		"sky_range", "sky_damage", "sky_charge",
		"p2_swing_interval", "poke_interval",
		"blade_len", "blade_width",
		"beam_len", "beam_width", "blade_glow", "blade_glow_idle",
		"sky_blade_glow"]
	var missing: Array = []
	for k in need:
		if not (k in keys):
			missing.append(k)
	_check(missing.is_empty(), "%d 个专属参数都在（缺：%s）" % [need.size(), str(missing)])
	# 三阶段整套和旧的两套间隔铺法必须一起消失，不然面板上留一排调了没用的滑条
	var gone := ["dash_damage", "dash_push", "dash_speed", "dash_charge",
		"dash_shock_w", "dash_blade_scale", "blade_scale",
		"interval_base", "interval_step", "interval_min", "interval_floor",
		"phase2_interval",
		"phase1_time", "phase1_swings", "phase1_ramp",
		"phase2_swings", "phase2_ramp"]
	var left: Array = []
	for k in gone:
		if k in keys:
			left.append(k)
	_check(left.is_empty(), "废弃参数已经清干净（残留：%s）" % str(left))


# ═══════════════════════════════════════════════════════════════
#  [7] 举剑蓄力期间照常移动，不钉在原地
# ═══════════════════════════════════════════════════════════════
func _scene7() -> void:
	print("\n[7] 施法期间照常移动")
	var w := Harness.new()
	var s = _make(Vector2(300, 700))
	s.vel = Vector2(120, 0)
	s.phase = 1
	s.sky_every = 1
	s.phase2_interval_base = 0.05
	s.phase2_accel = 0.0
	s.atk_t = 0.0
	var d = Dummy.new(Vector2(1100, 700), 40.0, 9000.0)
	w.balls = [s, d]
	s.world = w
	d.world = w
	var p0: Vector2 = s.pos
	_run(w, 0.30)
	_check(s.sky_pending, "确实进入了举剑蓄力")
	var moved_sky: float = s.pos.x - p0.x
	_check(moved_sky > 25.0, "举剑 0.3 秒期间往前挪了 %.0f px（该 ≈36）" % moved_sky)


# ═══════════════════════════════════════════════════════════════
#  [8] 二阶段：开局慢 → 匀速压到上限 → 到顶后保持
# ═══════════════════════════════════════════════════════════════
func _scene8() -> void:
	print("\n[8] 二阶段节奏（先慢后快到上限）")

	# ① 采出手时刻，相邻差是真实间隔：一剑比一剑快，不许第二手直接拉满
	var w2 := Harness.new()
	var s2 = _make(Vector2(700, 700))
	s2.phase = 1
	s2.sky_every = 0          # 纯挥剑，排除砸地停顿对计时的干扰
	s2.phase2_interval_base = 1.5
	s2.phase2_interval_min = 0.1
	s2.phase2_accel = 3.0
	var d2 = Dummy.new(Vector2(900, 700), 40.0, 999999.0)
	w2.balls = [s2, d2]
	s2.world = w2
	d2.world = w2

	var fires: Array = []
	var last_c: int = 0
	while w2.game_time < 8.0:
		_run(w2, 0.05)
		if int(s2.swing_count) > last_c:
			last_c = int(s2.swing_count)
			fires.append(float(w2.game_time))

	var ivs: Array = []
	for i in range(1, fires.size()):
		ivs.append(float(fires[i]) - float(fires[i - 1]))

	_check(ivs.size() >= 3, "采到 %d 个出手间隔" % ivs.size())
	if ivs.size() >= 3:
		# base=1.5 / accel=3 时第二手间隔 ≈0.76：既不到开局值（在加速），
		# 也远没到 0.1（没拉满）
		_check(ivs[0] > 0.5 and ivs[0] < 1.2,
			"第二手没有一下拉满：%.2f（该在 0.5~1.2 之间）" % ivs[0])
		var mono := true
		for i in range(1, ivs.size()):
			if float(ivs[i]) > float(ivs[i - 1]) + 0.001:
				mono = false
		_check(mono, "一次比一次快：%.2f → %.2f → %.2f" % [ivs[0], ivs[1], ivs[-1]])
	_run(w2, 2.0)
	_check(absf(float(s2.interval) - 0.1) < 0.002,
		"到上限后不再往下掉，保持 %.2f 秒" % float(s2.interval))

	# ② sky_every=0 → 一次都不砸，纯挥剑
	var w3 := Harness.new()
	var s3 = _make(Vector2(700, 700))
	s3.phase = 1
	s3.sky_every = 0
	s3.phase2_accel = 0.0
	var d3 = Dummy.new(Vector2(900, 700), 40.0, 999999.0)
	w3.balls = [s3, d3]
	s3.world = w3
	d3.world = w3
	_run(w3, 6.0)
	var slam0 := 0
	for e in w3.log:
		if e["who"] == d3 and absf(float(e["amt"]) - float(s3.sky_damage)) < 0.01:
			slam0 += 1
	_check(slam0 == 0, "sky_every=0 时一次都没砸（纯挥剑）")

	# ③ 回归：间隔远小于「举剑 0.55 + 落地 0.22」时，巨剑必须照样落地结算。
	#    以前这里会卡死——新一轮 begin_sky 把正在推进的 sky_drop 冲掉，
	#    巨剑永远挂在半空，第二阶段砸三下之后就再也没伤害了
	var w4 := Harness.new()
	var s4 = _make(Vector2(700, 700))
	s4.phase = 1
	s4.sky_every = 1
	s4.phase2_accel = 0.0
	s4.phase2_interval_min = 0.05
	var d4 = Dummy.new(Vector2(1200, 700), 40.0, 999999.0)   # ⚠ 500px：近战够不着，才会砸地
	w4.balls = [s4, d4]
	s4.world = w4
	d4.world = w4
	_run(w4, 6.0)
	var slam4 := 0
	for e in w4.log:
		if e["who"] == d4 and absf(float(e["amt"]) - float(s4.sky_damage)) < 0.01:
			slam4 += 1
	_check(slam4 >= 4, "间隔 0.05 秒时 6 秒里仍砸了 %d 次（巨剑没卡在半空）" % slam4)
	_check(not s4.sky_pending or float(s4.sky_drop) < 1.0,
		"天降状态没有卡死（pending=%s drop=%.2f）" % [str(s4.sky_pending), float(s4.sky_drop)])


# ═══════════════════════════════════════════════════════════════
#  [9] 二阶段的圣光：必须长在剑上，而且关到 0 也不能崩
# ═══════════════════════════════════════════════════════════════
func _scene9() -> void:
	print("\n[9] 圣光 · 从剑上发出来")
	var s = _make(Vector2(700, 700))

	# ① 剑尖的几何：举剑朝上时，剑尖必须真的伸到球的上方去。
	#    光柱就是以这个点为起点画的，所以它算错了光柱必然飘
	var tip: Vector2 = s._blade_tip(Vector2.UP)
	_check(tip.y < s.pos.y - 100.0,
		"举剑朝上时剑尖在球上方（y=%.1f < 球心 %.1f）" % [tip.y, s.pos.y])
	_check(tip.distance_to(s.pos) > s.blade_len,
		"剑尖确实伸出去了（离球心 %.1f > 剑长 %.1f）" % [tip.distance_to(s.pos), s.blade_len])
	# 剑握在身侧，所以剑尖不该正对球心——正对说明又退回「球上插根棍」了
	var off: float = absf(tip.x - s.pos.x)
	_check(off > 20.0, "剑尖没跟球心对齐（横偏 %.1f px，剑是握在身侧的）" % off)

	# ② 跟着剑的朝向转：换三个方向，剑尖都得跟着走
	var a0: Vector2 = s._blade_tip(Vector2.RIGHT)
	var a1: Vector2 = s._blade_tip(Vector2.DOWN)
	_check(a0.x > s.pos.x + 100.0, "朝右时剑尖在右边（x=%.1f）" % a0.x)
	_check(a1.y > s.pos.y + 100.0, "朝下时剑尖在下面（y=%.1f）" % a1.y)

	# ③ 所有发光参数关到 0：绘制分支整个跳过，流程照常跑，不能除零崩掉
	var w := Harness.new()
	var s0 = _make(Vector2(700, 700))
	s0.phase = 1
	s0.beam_len = 0.0
	s0.beam_width = 0.0
	s0.blade_glow = 0.0
	s0.blade_glow_idle = 0.0
	s0.sky_blade_glow = 0.0
	s0.phase2_interval_base = 0.30
	s0.phase2_accel = 0.0
	var d0 = Dummy.new(Vector2(1200, 700), 40.0, 999999.0)   # ⚠ 500px：近战够不着，才会砸地
	w.balls = [s0, d0]
	s0.world = w
	d0.world = w
	_run(w, 4.0)
	var hits0 := 0
	for e in w.log:
		if e["who"] == d0 and absf(float(e["amt"]) - float(s0.sky_damage)) < 0.01:
			hits0 += 1
	_check(hits0 >= 2, "圣光全关到 0 时照样砸得下来（砸了 %d 次）" % hits0)
	_check(s0.alive, "圣光全关到 0 时球没出事")


# ═══════════════════════════════════════════════════════════════
#  [10] 二阶段定身：挨打的敌人扣血同时原地站一会儿（速度打成 0）
# ═══════════════════════════════════════════════════════════════
func _scene10() -> void:
	print("\n[10] 二阶段定身（被打的原地站几秒）")

	# ① 二阶段挨了一剑 → 定身生效，时长贴参数
	var w := Harness.new()
	var s = _make(Vector2(700, 700))
	s.phase = 1
	s.sky_every = 0            # 纯挥剑，别掺砸地
	s.sky_root_time = 1.5
	s.phase2_interval_base = 0.3
	s.phase2_accel = 0.0
	var d = Dummy.new(Vector2(820, 700), 40.0, 999999.0)
	w.balls = [s, d]
	s.world = w
	d.world = w
	_run(w, 1.0)
	_check(d.dmg_taken > 0.0, "二阶段的剑确实打着了（%.1f 点）" % float(d.dmg_taken))
	_check(d.frozen_now(), "挨打后 frozen_now() = true（速度会被打成 0）")
	_check(float(d.freeze_t) > 1.2 and float(d.freeze_t) <= 1.5 + 0.001,
		"定身时长贴着参数 1.50 秒（实测 %.2f，末剑落地后略有衰减属正常）" % float(d.freeze_t))

	# ② 一阶段的剑没这待遇
	var w2 := Harness.new()
	var s2 = _make(Vector2(700, 700))
	s2.sky_root_time = 1.5
	var d2 = Dummy.new(Vector2(820, 700), 40.0, 999999.0)
	w2.balls = [s2, d2]
	s2.world = w2
	d2.world = w2
	_run(w2, 3.5)     # 第一剑 t=3.0 落下
	_check(d2.dmg_taken > 0.0, "一阶段的剑确实打着了（%.1f 点）" % float(d2.dmg_taken))
	_check(d2.freeze_t == 0.0, "一阶段的剑不定身（freeze=%.2f）" % float(d2.freeze_t))

	# ③ 参数填 0 → 完全不定身
	var w3 := Harness.new()
	var s3 = _make(Vector2(700, 700))
	s3.phase = 1
	s3.sky_every = 0
	s3.sky_root_time = 0.0
	s3.phase2_interval_base = 0.3
	s3.phase2_accel = 0.0
	var d3 = Dummy.new(Vector2(820, 700), 40.0, 999999.0)
	w3.balls = [s3, d3]
	s3.world = w3
	d3.world = w3
	_run(w3, 1.0)
	_check(d3.dmg_taken > 0.0, "参数填 0 时剑照样打人（%.1f 点）" % float(d3.dmg_taken))
	_check(d3.freeze_t == 0.0, "参数填 0 时一个人都不定身（freeze=%.2f）" % float(d3.freeze_t))

	# ④ 天降砸中的也要定身
	var w4 := Harness.new()
	var s4 = _make(Vector2(700, 700))
	s4.phase = 1
	s4.sky_every = 1
	s4.sky_root_time = 1.2
	s4.phase2_interval_base = 0.3
	s4.phase2_accel = 0.0
	var d4 = Dummy.new(Vector2(1200, 700), 40.0, 999999.0)   # ⚠ 500px：近战够不着，才会砸地
	w4.balls = [s4, d4]
	s4.world = w4
	d4.world = w4
	_run(w4, 3.0)
	var slammed := false
	for e in w4.log:
		if e["who"] == d4 and absf(float(e["amt"]) - float(s4.sky_damage)) < 0.01:
			slammed = true
	_check(slammed, "天降确实砸到人了")
	_check(d4.frozen_now(), "挨砸的也定身了（freeze=%.2f）" % float(d4.freeze_t))


func _initialize() -> void:
	seed(20261030)
	print("════ 圣剑球 · 电脑版无头仿真 ════")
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
	print("\n=== 跑完 ===")
	print("失败 %d 项" % fails)
	quit()