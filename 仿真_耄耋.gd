extends SceneTree

# 耄耋球无头仿真：用 Godot 本体跑真实脚本，不画画面，只看行为
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://仿真_耄耋.gd"
# 物理（_hold_speed / _bounce_walls / _collide）是从 main.gd 抄过来的，
# 改了 main.gd 的碰撞解算记得同步改这里，不然仿真会说谎

const MAODIE := preload("res://balls/maodie.gd")
const STEEL := preload("res://balls/steel_coil.gd")
const SNOW := preload("res://balls/first_snow.gd")

const SEP_GAP := 8.0
const SEP_NORMAL_RATIO := 0.42

# 靶子：站着不动、会被推开、血厚、不还手
class Dummy extends "res://ball_base.gd":
	var pushed := 0.0
	func _init() -> void:
		display_name = "木桩"
		radius = 60.0
		hp = 99999.0
		max_hp = 99999.0
		mass = 40.0
		travel_speed = 0.0
	func stays_still() -> bool:
		return false
	func speed_now() -> float:
		return 0.0

# 场内世界：给球的 world 回调用
class Harness extends RefCounted:
	var balls: Array = []
	var ARENA := Rect2(0, 0, 1400, 1400)
	var hits := {}
	var game_time := 0.0
	var state := "battle"
	var trace := false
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
		hits[target] = hits.get(target, 0.0) + amount
		if target.hp <= 0.0:
			target.alive = false
			target.death_order = death_count + 1
			death_count += 1
			if source != null and source != target:
				source.kills += 1
		return true

	func _q(v: float) -> float:
		return roundf(v * 100.0) / 100.0

# ── 从 main.gd 抄过来的物理，保证仿真和实机一致
func _is_anchor(b) -> bool:
	return b.infinite_mass or b.stays_still() or b.is_anchor()

func _ensure_outward(b, dir: Vector2) -> void:
	# ⚠ 同步自 main.gd：临时锚点（耄耋球扑出去那一段）不走这个，
	#   一掰就把它的冲刺方向拧歪，而且会被 _hold_speed 按冲刺速度放大
	if b.is_anchor():
		return
	var min_vn: float = b.speed_now() * SEP_NORMAL_RATIO
	var vn: float = b.vel.dot(dir)
	if vn < min_vn:
		b.vel += dir * (min_vn - vn)
	_hold_speed(b)

func _hold_speed(b) -> void:
	if b.stays_still():
		b.vel = Vector2.ZERO
		return
	var want: float = b.speed_now() - b.speed_cut()
	if b.frozen_now():
		want = 0.0
	if want < 0.0:
		want = 0.0
	var sp: float = b.vel.length()
	if want <= 0.001:
		if sp > 0.001:
			b.freeze_keep = b.vel.normalized()
		b.vel = Vector2.ZERO
		return
	if sp > 0.001:
		b.vel = b.vel / sp * want
	elif b.freeze_keep.length() > 0.001:
		b.vel = b.freeze_keep.normalized() * want
		b.freeze_keep = Vector2.ZERO

func _bounce_walls(b) -> void:
	var r: float = b.radius
	var l := ARENA.position.x + r
	var rt := ARENA.position.x + ARENA.size.x - r
	var tp := ARENA.position.y + r
	var bt := ARENA.position.y + ARENA.size.y - r
	var dir_x := 0.0
	var dir_y := 0.0
	var axis := Vector2.ZERO
	var bounced := false
	if b.pos.x < l:
		b.pos.x = l
		dir_x = 1.0
		axis.x = 1.0
		bounced = true
	elif b.pos.x > rt:
		b.pos.x = rt
		dir_x = -1.0
		axis.x = 1.0
		bounced = true
	if b.pos.y < tp:
		b.pos.y = tp
		dir_y = 1.0
		axis.y = 1.0
		bounced = true
	elif b.pos.y > bt:
		b.pos.y = bt
		dir_y = -1.0
		axis.y = 1.0
		bounced = true
	if not bounced:
		return
	var speed: float = b.vel.length()
	b.on_wall_hit(axis)
	# ⚠ 定向必须在 on_wall_hit 之后：默认的 on_wall_hit 是「翻符号」，
	#   不知道撞的是哪面墙。放在它之前会被那次翻转抵消掉，球撞完墙又扎回墙里
	if dir_x != 0.0:
		b.vel.x = dir_x * absf(b.vel.x)
	if dir_y != 0.0:
		b.vel.y = dir_y * absf(b.vel.y)
	var after: float = b.vel.length()
	if after > 0.01:
		b.vel = b.vel / after * speed

func _collide(a, b) -> void:
	if not a.alive or not b.alive:
		return
	var d_vec: Vector2 = b.pos - a.pos
	var d: float = d_vec.length()
	var min_d: float = a.radius + b.radius
	if d >= min_d or d < 0.001:
		return
	var n: Vector2 = d_vec / d
	var anchor_a := _is_anchor(a)
	var anchor_b := _is_anchor(b)
	if a.is_anchor():
		anchor_a = true
		anchor_b = false
	elif b.is_anchor():
		anchor_a = false
		anchor_b = true
	if anchor_a and anchor_b:
		var overlap0: float = min_d - d
		if a.infinite_mass and not b.infinite_mass:
			b.pos = a.pos + n * (min_d + SEP_GAP)
		elif b.infinite_mass and not a.infinite_mass:
			a.pos = b.pos - n * (min_d + SEP_GAP)
		else:
			a.pos -= n * (overlap0 * 0.5 + SEP_GAP * 0.5)
			b.pos += n * (overlap0 * 0.5 + SEP_GAP * 0.5)
	elif anchor_a:
		b.pos = a.pos + n * (min_d + SEP_GAP)
	elif anchor_b:
		a.pos = b.pos - n * (min_d + SEP_GAP)
	else:
		var total_m: float = a.mass + b.mass
		var overlap: float = min_d - d
		a.pos -= n * overlap * (b.mass / total_m)
		b.pos += n * overlap * (a.mass / total_m)
		a.pos -= n * (SEP_GAP * 0.5) * (b.mass / total_m)
		b.pos += n * (SEP_GAP * 0.5) * (a.mass / total_m)
	var sep: float = (b.vel - a.vel).dot(n)
	if sep < 0.0:
		if anchor_a and anchor_b:
			var an: float = a.vel.dot(n)
			var bn: float = b.vel.dot(n)
			a.vel += n * (bn - an)
			b.vel += n * (an - bn)
		elif anchor_a:
			b.vel = b.vel - 2.0 * sep * n
		elif anchor_b:
			a.vel = a.vel + 2.0 * sep * n
		else:
			var total_m2: float = a.mass + b.mass
			var v1n: float = a.vel.dot(n)
			var v2n: float = b.vel.dot(n)
			var v1n_new: float = (v1n * (a.mass - b.mass) + 2.0 * b.mass * v2n) / total_m2
			var v2n_new: float = (v2n * (b.mass - a.mass) + 2.0 * a.mass * v1n) / total_m2
			a.vel += n * (v1n_new - v1n)
			b.vel += n * (v2n_new - v2n)
	if anchor_a and anchor_b:
		_ensure_outward(a, -n)
		_ensure_outward(b, n)
	elif anchor_a:
		_ensure_outward(b, n)
	elif anchor_b:
		_ensure_outward(a, -n)

var ARENA := Rect2(0, 0, 1400, 1400)

func _run(w, seconds: float) -> void:
	var dt := 1.0 / 60.0
	var n: int = int(seconds / dt)
	for _i in n:
		w.game_time += dt
		for b in w.balls:
			if not b.alive:
				continue
			b.contacts_now = {}
			b.update(dt)
			_bounce_walls(b)
			_hold_speed(b)
		for i in range(w.balls.size()):
			for j in range(i + 1, w.balls.size()):
				_collide(w.balls[i], w.balls[j])
		for b in w.balls:
			b.contacts_prev = b.contacts_now


func _init() -> void:
	print("=== 耄耋球 · 电脑版无头仿真 ===")
	_scene_dummy()
	_scene_steel()
	_scene_crowd()
	_scene_stun()
	_scene_stun_long()
	_scene_two_cats()
	quit()


# 场景 6（回归）：两只猫互打，扑击不许赖着不收招。
# ⚠ 这个场景是 2026-10-30 那个「一直保持冲刺」的 bug 留下的。
#   扑到一半被人推一把之后，位置偏出「起点→落点」那条直线，
#   用直线距离判到达就永远不成立，只能靠 RUSH_MAX 超时——
#   实测 40 局有 155 次一冲就是 3 秒。改判成沿 face 的投影之后清零。
#   别删，撞个几千帧就知道有没有退化
func _scene_two_cats() -> void:
	print("\n[6] 两只猫互打 · 扑击是否按时收招（回归）")
	# 场地对角 1400√2 ÷ 2000 速度 ≈ 0.99 秒，留点余量到 1.2
	var theory: float = 1400.0 * sqrt(2.0) / 2000.0
	var limit: float = 1.2
	var rng2 := RandomNumberGenerator.new()
	var longest := 0.0
	var bad := 0
	var total := 0

	for sv in 40:
		rng2.seed = sv
		var w := Harness.new()
		var cats: Array = []
		for i in 2:
			var c = MAODIE.new()
			c.team = i + 1
			c.hp = 99999.0
			c.max_hp = 99999.0
			c.huff_interval = 1.0       # 快点攒够哈气，好在一局里多打几次
			c.huff_interval_step = 0.1
			c.huff_interval_min = 0.6
			c.rush_at = 3.0
			c.rush_speed = 2000.0
			c.pos = Vector2(rng2.randf_range(200.0, 1200.0), rng2.randf_range(200.0, 1200.0))
			c.world = w
			c.on_spawn()
			c.vel = Vector2.RIGHT.rotated(rng2.randf() * TAU) * c.travel_speed
			w.balls.append(c)
			cats.append(c)

		var in_rush := [0.0, 0.0]
		var dt := 1.0 / 60.0
		for _f in int(40.0 / dt):
			w.game_time += dt
			for b in w.balls:
				if not b.alive:
					continue
				b.contacts_now = {}
				b.update(dt)
				_bounce_walls(b)
				_hold_speed(b)
			for i in range(w.balls.size()):
				for j in range(i + 1, w.balls.size()):
					_collide(w.balls[i], w.balls[j])
			for b in w.balls:
				b.contacts_prev = b.contacts_now
			for i in 2:
				if cats[i].phase == 1:          # Phase.RUSH
					in_rush[i] += dt
				elif in_rush[i] > 0.0:
					total += 1
					longest = maxf(longest, in_rush[i])
					if in_rush[i] > limit:
						bad += 1
					in_rush[i] = 0.0

	print("  40 局 × 40 秒，共 %d 次扑击（理论一趟最多 %.2f 秒）" % [total, theory])
	print("  最长一趟 %.2f 秒（上限 %.2f）" % [longest, limit])
	if bad == 0:
		print("  超时没收招的：0 次  ✅")
	else:
		print("  超时没收招的：%d 次  ❌ 又退回「一直保持冲刺」了" % bad)


# 场景 1：猫 vs 一个站着不动的木桩。看哈气节奏、推开、扑击、爪击伤害
func _scene_dummy() -> void:
	print("\n[1] 猫 vs 木桩（可推、不还手）")
	var w := Harness.new()
	var cat = MAODIE.new()
	cat.pos = Vector2(500, 700)
	cat.team = 1
	var d := Dummy.new()
	d.pos = Vector2(900, 700)
	d.team = 2
	w.balls = [cat, d]
	cat.world = w
	d.world = w
	cat.on_spawn()
	d.on_spawn()
	cat.vel = Vector2.RIGHT * cat.travel_speed

	var d0: float = d.pos.x
	var prev_phase: int = cat.phase
	var rushes := 0
	var ends := 0
	var longest_rush := 0
	var rush_frames := 0
	var dsum := 0.0
	var misses := 0
	var per_hit: Array = []
	var dealt_mark := 0.0
	# 只测爪子：把本体碰撞伤害关掉，免得撞人那 1 点混进账里
	cat.contact_damage = 0.0
	for i in 60 * 30:
		_run(w, 1.0 / 60.0)
		if prev_phase != 1 and cat.phase == 1:
			rushes += 1
			rush_frames = 0
		if prev_phase == 1 and cat.phase != 1:
			ends += 1
			var add: float = cat.dmg_dealt - dealt_mark
			dealt_mark = cat.dmg_dealt
			per_hit.append(add)
			dsum += d.pos.distance_to(cat.pos)
			if add <= 0.0:
				misses += 1
		if cat.phase == 1:
			rush_frames += 1
			longest_rush = maxi(longest_rush, rush_frames)
		prev_phase = cat.phase
	print("  扑出 %d 次 / 收招 %d 次（必须相等）" % [rushes, ends])
	print("  每次扑的伤害：%s" % str(per_hit))
	print("  扫空 %d / %d 次，扑完人离猫平均 %.0f" % [misses, ends, dsum / maxf(ends, 1)])
	print("  哈气总次数=%d（30 秒，间隔从 3.0 一路掉到 1.0）" % cat.huff_total)
	# 净位移不是「推了多少」：猫绕到哪边，木桩就被往反方向推，来回抵消
	print("  木桩净位移=%.0f（被哈气推得东倒西歪，正负都正常）" % [d.pos.x - d0])
	print("  木桩累计吃伤害=%.1f  猫打出伤害=%.1f" % [w.hits.get(d, 0.0), cat.dmg_dealt])
	print("  单次扑击最长帧数=%d / 上限 %.0f 帧" % [longest_rush, 3.0 * 60.0])
	print("  间隔递减：哈 0 次=%.2fs  哈 5 次=%.2fs  哈 10 次=%.2fs（下限 1.0）" % [
		_MAODIE_INTERVAL(0.0), _MAODIE_INTERVAL(5.0), _MAODIE_INTERVAL(10.0)])


# 单独算间隔，不依赖真实猫的状态（cur_interval 是纯函数：3.0 - 0.4 × 总次数，最低 1.0）
func _MAODIE_INTERVAL(total: float) -> float:
	return maxf(1.0, 3.0 - 0.40 * total)


# 场景 2：猫 vs 钢卷（无限质量）。这是最容易卡死在无敌态的组合
func _scene_steel() -> void:
	print("\n[2] 猫 vs 钢卷（无限质量，推不动、撞不退）")
	var w := Harness.new()
	var cat = MAODIE.new()
	cat.pos = Vector2(400, 700)
	cat.team = 1
	var s = STEEL.new()
	s.pos = Vector2(760, 700)
	s.team = 2
	w.balls = [cat, s]
	cat.world = w
	s.world = w
	cat.on_spawn()
	s.on_spawn()
	cat.vel = Vector2.RIGHT * cat.travel_speed
	s.vel = Vector2.ZERO

	var rushes := 0
	var ends := 0
	var prev_phase: int = cat.phase
	var longest_rush := 0
	var rush_frames := 0
	var stuck_immune := 0
	for i in 60 * 40:
		_run(w, 1.0 / 60.0)
		if prev_phase != 1 and cat.phase == 1:
			rushes += 1
			rush_frames = 0
		if prev_phase == 1 and cat.phase != 1:
			ends += 1
		if cat.phase == 1:
			rush_frames += 1
			longest_rush = maxi(longest_rush, rush_frames)
			stuck_immune += 1
		prev_phase = cat.phase
	print("  扑出 %d 次 / 收招 %d 次（两个必须相等，否则卡在无敌态）"
		% [rushes, ends])
	print("  单次扑击最长帧数=%d / 上限 %.0f 帧" % [longest_rush, 3.0 * 60.0])
	print("  冲刺态总帧数=%d（占 40 秒的 %.1f%%）" % [stuck_immune, 100.0 * stuck_immune / (60.0 * 40.0)])
	print("  钢卷吃伤害=%.1f  猫自身挨伤害=%.1f" % [w.hits.get(s, 0.0), cat.dmg_taken])


# 场景 3：混战，猫 + 初雪（会冻人）+ 两个木桩。验证被冻住也照扑
func _scene_crowd() -> void:
	print("\n[3] 猫 + 初雪 + 2 木桩（混战 60 秒）")
	var w := Harness.new()
	var cat = MAODIE.new()
	cat.pos = Vector2(400, 400)
	cat.team = 1
	var snow = SNOW.new()
	snow.pos = Vector2(1000, 400)
	snow.team = 2
	var d1 := Dummy.new()
	d1.pos = Vector2(700, 900)
	d1.team = 2
	var d2 := Dummy.new()
	d2.pos = Vector2(500, 1000)
	d2.team = 2
	w.balls = [cat, snow, d1, d2]
	for b in w.balls:
		b.world = w
		b.on_spawn()
	cat.vel = Vector2.RIGHT * cat.travel_speed

	var rushes := 0
	var prev_phase: int = cat.phase
	var frozen_rush := 0
	for i in 60 * 60:
		_run(w, 1.0 / 60.0)
		if prev_phase != 1 and cat.phase == 1:
			rushes += 1
		if cat.phase == 1 and cat.freeze_t > 0.0:
			frozen_rush += 1
		prev_phase = cat.phase
	print("  扑击次数=%d  哈气总次数=%d" % [rushes, cat.huff_total])
	print("  带着冰还在扑的帧数=%d（>0 说明冻结没停住它，改对了的证据）" % frozen_rush)
	print("  猫打出伤害=%.1f  dmg_dealt=%.1f" % [cat.dmg_dealt, cat.dmg_dealt])
	print("  木桩1 吃=%.1f  木桩2 吃=%.1f  初雪吃=%.1f" % [
		w.hits.get(d1, 0.0), w.hits.get(d2, 0.0), w.hits.get(snow, 0.0)])
	print("  猫还活着=%s  HP=%.1f/%.1f" % [str(cat.alive), cat.hp, cat.max_hp])


# 场景 4：快扑到的时候被禁锢 —— 这一爪应该在原地挥出去并照常结算
func _scene_stun() -> void:
	print("\n[4] 快扑到的时候被禁锢（应该当场原地开爪、立刻收招）")
	var w := Harness.new()
	var cat = MAODIE.new()
	cat.pos = Vector2(320, 700)
	cat.team = 1
	var d := Dummy.new()
	d.pos = Vector2(1100, 700)
	d.team = 2
	w.balls = [cat, d]
	cat.world = w
	d.world = w
	cat.on_spawn()
	d.on_spawn()
	cat.vel = Vector2.RIGHT * cat.travel_speed
	cat.contact_damage = 0.0

	var stun_at := -1
	var pos_at_stun := Vector2.ZERO
	var left_at_stun := 0.0
	var dmg_on_stun := 0.0
	var phase_after := -1
	var rush_while_stunned := 0
	var drift := 0.0
	var claws_after := 0
	for i in 60 * 8:
		_run(w, 1.0 / 60.0)
		# 快贴到落点了再按住，这样爪子够得着人
		if stun_at < 0 and cat.phase == 1 and cat.pos.distance_to(cat.rush_to) < 95.0:
			pos_at_stun = cat.pos
			left_at_stun = cat.pos.distance_to(cat.rush_to)
			var before: float = cat.dmg_dealt
			cat.apply_stun(2.0, Vector2.RIGHT)
			dmg_on_stun = cat.dmg_dealt - before
			phase_after = cat.phase
			claws_after = cat.claws.size()
			stun_at = i
		if stun_at >= 0 and i > stun_at and cat.stun_t > 0.0:
			if cat.phase == 1:
				rush_while_stunned += 1
			drift = maxf(drift, cat.pos.distance_to(pos_at_stun))

	print("  按住时离落点还有 %.0f px" % left_at_stun)
	print("  原地这一爪的伤害 %.1f（>0 = 挥出去的爪照样算数）" % dmg_on_stun)
	print("  留下的爪痕 %d 道（>0 = 特效也出了）" % claws_after)
	print("  收招后状态 = %d（0=漫游 1=冲刺，应该是 0）" % phase_after)
	print("  禁锢期间又进冲刺 %d 帧（应该是 0，不补扑）" % rush_while_stunned)
	print("  禁锢期间位移 %.1f px（≈0 = 没偷偷往前蹭）" % drift)


# 场景 5：禁锢解除之后，不许把那一扑「补」回来
func _scene_stun_long() -> void:
	print("\n[5] 禁锢解除之后：不该补一次扑击")
	var w := Harness.new()
	var cat = MAODIE.new()
	cat.pos = Vector2(320, 700)
	cat.team = 1
	var d := Dummy.new()
	d.pos = Vector2(1100, 700)
	d.team = 2
	w.balls = [cat, d]
	cat.world = w
	d.world = w
	cat.on_spawn()
	d.on_spawn()
	cat.vel = Vector2.RIGHT * cat.travel_speed
	cat.contact_damage = 0.0

	var stun_at := -1
	var release_at := -1
	var pos_at_release := Vector2.ZERO
	var rush_after_release := 0
	for i in 60 * 12:
		_run(w, 1.0 / 60.0)
		if stun_at < 0 and cat.phase == 1 and cat.pos.distance_to(cat.rush_to) < 400.0:
			cat.apply_stun(2.0, Vector2.RIGHT)
			stun_at = i
		if stun_at >= 0 and release_at < 0 and i > stun_at and cat.stun_t <= 0.0:
			release_at = i
			pos_at_release = cat.pos
		# 解禁后 1 秒内不该再冲：重新攒满 3 次哈气至少也要 3 秒
		if release_at >= 0 and i > release_at and i <= release_at + 60:
			if cat.phase == 1:
				rush_after_release += 1
	print("  解禁后 1 秒内冲刺了 %d 帧（应该是 0）" % rush_after_release)
	print("  解禁那一刻离落点 %.0f px（没被送过去，落点在 1100）"
		% [pos_at_release.distance_to(Vector2(1100, 700))])
	print("  猫自己走回来的途中没瞬移：当前离落点 %.0f px"
		% [cat.pos.distance_to(Vector2(1100, 700))])
