extends SceneTree

# 焰苇球无头仿真
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://仿真_火.gd"
#
# 验的是这条链：走一路 → 留火路 → 站在火上每 0.3 秒扣血 + 叠一层灼烧
#   → 灼烧自己每 0.3 秒跳血、没人续就一层层退
#   → 撞上带灼烧的人按层数炸开（层数越高越疼越大）→ 挨炸的人灼烧清零
#
# 火球自己不动，只用 update 里的计时逻辑，不涉及物理，所以不用抄 main.gd 的碰撞

const FIRE := preload("res://balls/fire.gd")
# ⚠ 段长别再抄一份常量过来：抄了就会和 fire.gd 走散（已经把 24 改成 32 忘同步过一次），
#   期望值一律现读 fire.gd 的 SEG_STEP


class Dummy extends "res://ball_base.gd":
	func _init(p := Vector2.ZERO, r := 60.0) -> void:
		display_name = "木桩"
		radius = r
		hp = 999999.0
		max_hp = 999999.0
		mass = 40.0
		travel_speed = 0.0
		contact_damage = 0.0
		pos = p
	func stays_still() -> bool:
		return true
	func speed_now() -> float:
		return 0.0


class Harness extends RefCounted:
	var balls: Array = []
	var ARENA := Rect2(0, 0, 1400, 1400)
	var game_time := 0.0
	var state := "battle"
	var log: Array = []          # 每次扣血：{t, who, amt, stacks}
	var stack_trace: Array = []  # 层数变化：{t, who, stacks}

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
		log.append({"t": game_time, "who": target, "amt": amount,
			"stacks": target.burn_stacks})
		if target.hp <= 0.0:
			target.alive = false
			target.death_order = death_count + 1
			death_count += 1
			if source != null and source != target:
				source.kills += 1
		return true

	func _q(v: float) -> float:
		return roundf(v * 100.0) / 100.0


func _run(w, seconds: float, dt := 1.0 / 60.0) -> void:
	var n: int = int(round(seconds / dt))
	for _i in n:
		w.game_time += dt
		for b in w.balls:
			if not b.alive:
				continue
			b.contacts_now = {}
			b.update(dt)


func _mark(pos: bool, cond: bool) -> String:
	return "✅" if cond == pos else "❌"


# ═══════════════════════════════════════════════════════════════
#  [1] 火路生成与过期：跑多远该有几段
# ═══════════════════════════════════════════════════════════════
func _scene_trail() -> void:
	print("\n[1] 火路生成与过期（fire_life = 3.0，每走 %.0f px 补一段）" % float(FIRE.SEG_STEP))
	var w := Harness.new()
	var f = FIRE.new()
	f.pos = Vector2(100, 700)
	f.team = 1
	f.travel_speed = 600.0
	f.vel = Vector2(600, 0)
	f.contact_damage = 0.0
	f.fire_life = 3.0
	w.balls = [f]
	f.world = w
	f.on_spawn()

	_run(w, 2.0)
	var dist: float = f.pos.x - 100.0
	# 段长不是死板的 24：每帧走 step，凑满 24 才封一段，所以实际段长是
	# 「step 的整数倍里第一个 ≥24 的值」。段与段首尾相接，地上是连着的
	var step: float = 600.0 / 60.0
	var seg_len: float = ceil(float(FIRE.SEG_STEP) / step) * step
	var want: int = int(dist / seg_len)
	var got: int = f.trail.size()
	print("    跑 2.0 秒走了 %.0f px，火路 %d 段（每段 %.0f px，应 %d 段）  %s"
		% [dist, got, seg_len, want, _mark(true, absi(got - want) <= 1)])

	# 首尾相接：上一段的 b 就是下一段的 a，中间不能断
	var joined := true
	for i in range(1, f.trail.size()):
		if (f.trail[i]["a"] as Vector2).distance_to(f.trail[i - 1]["b"]) > 0.01:
			joined = false
	print("    段与段首尾相接（地上不断）  %s" % _mark(true, joined))

	# 停下，等火路自己烧完
	f.vel = Vector2.ZERO
	_run(w, 1.5)
	print("    停 1.5 秒后还在烧 %d 段（life 还没到，应该还在）  %s"
		% [f.trail.size(), _mark(true, f.trail.size() > 0)])

	_run(w, 2.0)
	print("    停 3.5 秒后剩 %d 段（该全灭）  %s"
		% [f.trail.size(), _mark(true, f.trail.is_empty())])

	# 段数跟速度成正比：慢一半，段数也该少一半
	var w2 := Harness.new()
	var f2 = FIRE.new()
	f2.pos = Vector2(100, 700)
	f2.team = 1
	f2.travel_speed = 300.0
	f2.vel = Vector2(300, 0)
	f2.contact_damage = 0.0
	w2.balls = [f2]
	f2.world = w2
	f2.on_spawn()
	_run(w2, 2.0)
	var seg_len2: float = ceil(float(FIRE.SEG_STEP) / (300.0 / 60.0)) * (300.0 / 60.0)
	var want2: int = int((f2.pos.x - 100.0) / seg_len2)
	print("    速度减半跑 2.0 秒：%d 段（每段 %.0f px，应 %d 段）  %s"
		% [f2.trail.size(), seg_len2, want2,
			_mark(true, absi(f2.trail.size() - want2) <= 1)])


# ═══════════════════════════════════════════════════════════════
#  [2] 火路结算：踩火扣血 + 叠灼烧 + 灼烧自己跳血
# ═══════════════════════════════════════════════════════════════
func _scene_fire() -> void:
	print("\n[2] 火路结算（火路伤害 1.5 / 每层灼烧 0.4，上限 8 层，每层烧 2.5 秒）")
	var w := Harness.new()
	var f = FIRE.new()
	f.pos = Vector2(700, 700)
	f.team = 1
	f.vel = Vector2.ZERO
	f.contact_damage = 0.0
	f.fire_life = 60.0     # 永不灭，专心看结算
	f.fire_damage = 1.5
	f.burn_dot = 0.4
	f.burn_stay = 2.5
	f.burn_max = 8.0

	var on_fire: Array = [
		Dummy.new(Vector2(400, 700)),
		Dummy.new(Vector2(700, 700)),
		Dummy.new(Vector2(1000, 700)),
	]
	var off_fire := Dummy.new(Vector2(700, 500))   # 离火线 200，够不着（判定 26+60=86）

	w.balls = [f]
	w.balls.append_array(on_fire)
	w.balls.append(off_fire)
	f.world = w
	for d in on_fire:
		d.world = w          # 灼烧结算在基类，world 为空就整段跳过
	off_fire.world = w
	f.on_spawn()

	# 手动铺一条长火路穿过三个木桩
	f.trail = [{"a": Vector2(100, 700), "b": Vector2(1300, 700), "t": 0.0}]

	_run(w, 3.2)

	var fire_ticks := 0
	var dot_seq: Array = []
	var bad_dot := 0
	for e in w.log:
		if not on_fire.has(e["who"]):
			continue
		if absf(float(e["amt"]) - 1.5) < 0.001:
			fire_ticks += 1
		else:
			dot_seq.append(float(e["amt"]))
			var want: float = 0.4 * float(e["stacks"])
			if absf(float(e["amt"]) - want) > 0.001:
				bad_dot += 1

	var expect_ticks: int = 1 + int(floor((3.2 - 1.0 / 60.0) / 0.3))
	print("    3.2 秒里火路烧了 %d 次（应 %d 次，每个木桩各一次）  %s"
		% [fire_ticks / 3, expect_ticks, _mark(true, absi(fire_ticks / 3 - expect_ticks) <= 1)])

	var all_capped := true
	for d in on_fire:
		if int(d.burn_stacks) != 8:
			all_capped = false
	print("    三个木桩的灼烧层数 %s（上限 8，应全顶满）  %s"
		% [str([on_fire[0].burn_stacks, on_fire[1].burn_stacks, on_fire[2].burn_stacks]),
			_mark(true, all_capped)])

	dot_seq.sort()
	# 首跳不会是 0.4：火路第一帧就叠了一层，等灼烧的 0.3 秒到点时已经两层了。
	# 所以只要求「每次都是 0.4 的整数倍」且「最大顶到满层 3.2」
	var step_ok := true
	for v in dot_seq:
		if absf(fmod(float(v), 0.4)) > 0.001 and absf(fmod(float(v), 0.4) - 0.4) > 0.001:
			step_ok = false
	print("    灼烧跳血 %d 次，最小 %.1f / 最大 %.1f（最大应顶到 3.2）  %s"
		% [dot_seq.size(), float(dot_seq[0]), float(dot_seq[-1]),
			_mark(true, absf(float(dot_seq[-1]) - 3.2) < 0.001 and float(dot_seq[0]) >= 0.4)])
	print("    每次都是 0.4 的整数倍（层数 × 每层伤害）  %s" % _mark(true, step_ok))
	print("    每次跳血都等于「0.4 × 当时层数」  %s" % _mark(true, bad_dot == 0))

	print("    离火线 200 的木桩：受伤 %.1f、层数 %d（应该一点没沾）  %s"
		% [off_fire.dmg_taken, off_fire.burn_stacks,
			_mark(true, off_fire.dmg_taken == 0.0 and int(off_fire.burn_stacks) == 0)])


# ═══════════════════════════════════════════════════════════════
#  [3] 灼烧衰减：没人续火就一层层退
# ═══════════════════════════════════════════════════════════════
func _scene_decay() -> void:
	print("\n[3] 灼烧衰减（每层 2.5 秒，叠 8 层 → 20 秒烧干净）")
	var w := Harness.new()
	var f = FIRE.new()
	f.pos = Vector2(700, 700)
	f.team = 1
	f.vel = Vector2.ZERO
	f.contact_damage = 0.0
	f.burn_dot = 0.4
	f.burn_stay = 2.5
	f.burn_max = 8.0
	var d := Dummy.new(Vector2(700, 700))
	w.balls = [f, d]
	f.world = w
	d.world = w
	f.on_spawn()
	d.on_spawn()

	d.add_burn(8, 0.4, 2.5, f, 8)
	print("    起始层数 %d" % d.burn_stacks)

	var drops: Array = []
	var last: int = d.burn_stacks
	var dt := 1.0 / 60.0
	for _i in int(25.0 / dt):
		_run(w, dt)
		if int(d.burn_stacks) != last:
			drops.append(w.game_time)
			last = int(d.burn_stacks)

	var gaps: Array = []
	for i in range(1, drops.size()):
		gaps.append(snappedf(float(drops[i]) - float(drops[i - 1]), 0.01))
	print("    掉层时刻 %s" % str(drops.map(func(t): return snappedf(float(t), 0.01))))
	print("    相邻间隔 %s（应都是 2.5）" % str(gaps))
	var ok_gap := true
	for g in gaps:
		if absf(float(g) - 2.5) > 0.05:
			ok_gap = false
	print("    最终层数 %d（应 0）、共掉 %d 层  %s"
		% [d.burn_stacks, drops.size(), _mark(true, int(d.burn_stacks) == 0 and drops.size() == 8)])
	print("    每层间隔都对得上  %s" % _mark(true, ok_gap))

	# 退火过程中还在跳血
	var dot_n := 0
	for e in w.log:
		if e["who"] == d and absf(float(e["amt"]) - 1.5) > 0.001:
			dot_n += 1
	print("    退火途中跳血 %d 次（应 > 0，说明层数掉了但没停烧）  %s"
		% [dot_n, _mark(true, dot_n > 0)])


# ═══════════════════════════════════════════════════════════════
#  [4] 爆炸：层数越高越大越疼，挨炸的人灼烧清零
#      炸点不在球心，在火焰环朝对方那一侧
# ═══════════════════════════════════════════════════════════════
func _blast_trial(layers: int) -> void:
	var w := Harness.new()
	var f = FIRE.new()
	f.pos = Vector2(700, 700)
	f.team = 1
	f.vel = Vector2.ZERO
	f.contact_damage = 0.0
	f.ring_r = 60.0
	f.blast_dmg = 4.0
	f.blast_dmg_per = 1.5
	f.blast_r = 90.0
	f.blast_r_per = 28.0
	f.blast_cd = 1.0

	# 木桩排成一排，半径 20 → 命中线 = R + 20
	var xs := [800.0, 870.0, 910.0, 990.0, 1080.0]
	var ds: Array = []
	for x in xs:
		ds.append(Dummy.new(Vector2(float(x), 700.0), 20.0))

	w.balls = [f]
	w.balls.append_array(ds)
	f.world = w
	f.on_spawn()
	for d in ds:
		d.world = w
		d.add_burn(layers, 0.4, 2.5, f, 99)   # 每个都挂 layers 层，撞谁炸的都是这个数

	var R: float = 90.0 + 28.0 * float(layers)
	var dmg: float = 4.0 + 1.5 * float(layers)
	var reach: float = R + 20.0

	f.on_contact(ds[0])   # 撞最左边这个 → 炸点被推到它那一侧的环上

	# 炸点 = 球心 + 朝对方方向 × 环半径
	var center := Vector2(700.0 + 60.0, 700.0)
	var blast_pos_ok: bool = f.blasts.size() == 1 \
		and (f.blasts[0]["pos"] as Vector2).distance_to(center) < 0.01

	var hit_names: Array = []
	var dists: Array = []
	for i in ds.size():
		var dist: float = ds[i].pos.distance_to(center)
		dists.append(dist)
		hit_names.append("%.0f:%s" % [dist, "中" if ds[i].dmg_taken > 0.0 else "-"])

	var blast_r_ok: bool = f.blasts.size() == 1 and absf(float(f.blasts[0]["r"]) - R) < 0.01

	var dmg_ok := true
	var clear_ok := true
	for i in ds.size():
		var inside: bool = float(dists[i]) <= reach
		var d = ds[i]
		if inside:
			if absf(d.dmg_taken - dmg) > 0.01:
				dmg_ok = false
			if int(d.burn_stacks) != 0:
				clear_ok = false
		else:
			if d.dmg_taken > 0.0:
				dmg_ok = false          # 范围外不该挨打
			if int(d.burn_stacks) == 0:
				clear_ok = false        # 没挨炸就该还挂着火

	print("    %d 层 → 半径 %.0f（命中线 %.0f）、伤害 %.1f，炸点 %s"
		% [layers, R, reach, dmg, str(center)])
	print("      离炸点 %s   命中 %s"
		% [str(dists.map(func(v): return "%.0f" % float(v))), " ".join(hit_names)])
	print("      炸点位置 %s  半径 %s  伤害 %s  清层 %s"
		% [_mark(true, blast_pos_ok), _mark(true, blast_r_ok),
			_mark(true, dmg_ok), _mark(true, clear_ok)])


func _scene_blast() -> void:
	print("\n[4] 爆炸按层数放大（基础 90 / 每层 +28 半径，4 / 每层 +1.5 伤害；环半径 60）")
	for L in [1, 3, 5, 8]:
		_blast_trial(L)


# ═══════════════════════════════════════════════════════════════
#  [4b] 环半径直接把炸点推出去：同一个木桩，环越大越够得着
# ═══════════════════════════════════════════════════════════════
func _scene_ring() -> void:
	print("\n[4b] 火焰环半径决定炸点（木桩在球心右侧 260，1 层 → 命中线 138）")
	for rr in [0.0, 60.0, 200.0]:
		var w := Harness.new()
		var f = FIRE.new()
		f.pos = Vector2(700, 700)
		f.team = 1
		f.vel = Vector2.ZERO
		f.contact_damage = 0.0
		f.ring_r = rr
		f.blast_r = 90.0
		f.blast_r_per = 28.0
		f.blast_dmg = 4.0
		f.blast_dmg_per = 1.5

		var near := Dummy.new(Vector2(760, 700), 20.0)     # 贴着球撞上，用来触发爆炸
		var far := Dummy.new(Vector2(960, 700), 20.0)      # 球心右侧 260，看炸点推过去能不能够到
		w.balls = [f, near, far]
		f.world = w
		f.on_spawn()
		for d in [near, far]:
			d.world = w
			d.add_burn(1, 0.4, 2.5, f, 99)

		f.on_contact(near)
		var center: Vector2 = f.blasts[0]["pos"] if f.blasts.size() == 1 else f.pos
		var dist_center: float = center.distance_to(f.pos)
		var far_dist: float = far.pos.distance_to(center)
		# 环半径小于球半径时兜底成 radius*1.02（ring_radius() 里那个 maxf）
		# ⚠ 不能写死数值：火球半径改过一次（56 → 50），这里硬编码的 57.12
		#   就永远对不上了。现在从实例读
		var want_off: float = maxf(rr, f.radius * 1.02)
		print("    环半径 %5.0f → 炸点离球心 %5.1f（应 %.1f）、到木桩 %.0f → %s"
			% [rr, dist_center, want_off, far_dist,
				"炸到 ✅" if far.dmg_taken > 0.0 else "没炸到"])
		print("      炸点位置对不对 %s"
			% _mark(true, absf(dist_center - want_off) < 0.01))


# ═══════════════════════════════════════════════════════════════
#  [5] 爆炸冷却：贴着人不会一帧一炸
# ═══════════════════════════════════════════════════════════════
func _scene_cd() -> void:
	print("\n[5] 爆炸冷却（参数 1.0 秒，内置下限 0.8）")
	var w := Harness.new()
	var f = FIRE.new()
	f.pos = Vector2(700, 700)
	f.team = 1
	f.vel = Vector2.ZERO
	f.contact_damage = 0.0
	f.blast_cd = 1.0
	var near := Dummy.new(Vector2(760, 700), 50.0)
	var far := Dummy.new(Vector2(1400, 200), 50.0)   # 远到永远炸不着，火一直挂着
	w.balls = [f, near, far]
	f.world = w
	f.on_spawn()
	near.world = w
	far.world = w
	near.add_burn(2, 0.4, 2.5, f, 99)
	far.add_burn(2, 0.4, 2.5, f, 99)

	f.on_contact(near)
	print("    第 1 次接触：炸了 %d 下  %s" % [f.blasts.size(), _mark(true, f.blasts.size() == 1)])

	f.on_contact(far)
	print("    同一帧再接触：还是 %d 下（应还是 1，冷却中）  %s"
		% [f.blasts.size(), _mark(true, f.blasts.size() == 1)])

	_run(w, 1.05)
	print("    等 1.05 秒后冷却 %.2f（应已归零）  %s"
		% [f.cd, _mark(true, f.cd <= 0.0)])

	# 特效只放 0.55 秒，这会儿已经自己消失了，所以只比「炸之前 → 炸之后」的增量
	var before2: int = f.blasts.size()
	f.on_contact(far)
	print("    冷却好了再接触：多了 %d 下（应 1）  %s"
		% [f.blasts.size() - before2, _mark(true, f.blasts.size() - before2 == 1)])

	# 没有灼烧的人撞上去不该炸
	var clean := Dummy.new(Vector2(700, 900), 50.0)
	w.balls.append(clean)
	clean.world = w
	_run(w, 1.0)
	var before: int = f.blasts.size()
	f.on_contact(clean)
	print("    撞没着火的木桩：炸了 %d 下（应不变）  %s"
		% [f.blasts.size(), _mark(true, f.blasts.size() == before)])


func _init() -> void:
	print("=== 焰苇球（火球）· 火路 / 灼烧 / 爆炸 ===")

	_scene_trail()
	_scene_fire()
	_scene_decay()
	_scene_blast()
	_scene_ring()
	_scene_cd()

	print("\n=== 跑完 ===")
	quit()
