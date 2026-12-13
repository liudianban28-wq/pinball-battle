extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  石头球
#  · 出生/放完石头就是满速 500，然后一路减速，slow_time 秒后停死
#  · 速度「刚归零」那一刻（不管是自己减完速停的，还是被禁锢、被冻住弄停的），
#    朝八个方向各甩一块巨石出去，然后立刻回到满速，重新开始减速
#  · 只在归零那一瞬爆一次：之后一直被按着 / 冻着不会再爆，按住期间减速也暂停
#  · 巨石直接命中造成 rock_damage，撞到球或墙就地炸开，范围内再吃 rock_blast
#  · 血越少打得越疼：掉的血占比 × rage_gain，最高伤害翻倍（+100%）
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

# ── 可调参数
var rock_count := 8.0        # 一次甩几块（8 块 = 每 45° 一块）
var rock_damage := 2.0       # 巨石直接命中的伤害
var rock_blast := 1.0        # 爆裂的范围伤害
var rock_blast_r := 60.0     # 爆裂半径
var rock_speed := 700.0      # 巨石飞行速度
var rock_range := 900.0      # 巨石射程，飞完自己消失
var rock_size := 0.5        # 巨石多大（相对本体半径的倍数）
var slow_time := 3.0         # 从满速减到 0 用几秒
var rage_gain := 0.5         # 残血时的伤害加成上限（1.0 = 最高翻倍）

# ── 运行时状态
var run_speed := 0.0         # 自己这套「慢慢减速」当前该跑多快
var slow_t := 0.0            # 这一轮减速已经跑了多久
var moving := true           # 上一刻还跑得动吗（用来抓「刚停下来」那一瞬）
var rocks: Array = []        # 飞在空中的巨石
var bursts: Array = []       # 爆裂特效
var burst_count := 0         # 本局炸过几轮

# ── 命中率统计（用户拍板的口径）
#   分母 = 发射次数（每甩一轮石头 +1）
#   分子 = 「这一轮至少有两块巨石砸中人」的轮数
#   一轮只中一块不算命中 —— 说好的两发以上才叫打中
var _rock_round := 0             # 甩到第几轮了（每块石头都记着自己属于哪一轮）
var _rock_round_hits := {}       # 轮号 → 这一轮有几块石头砸到了人
var burst_flash := 0.0       # 刚甩完石头时球本身闪一下

const BURST_LIFE := 0.42     # 爆裂特效持续多久
const ROCK_SEG := 7          # 巨石画成几边形


func _init() -> void:
	display_name = "石头球"
	color = Color("#8a8578")
	radius = 70.0
	hp = 100.0
	max_hp = 100.0
	mass = 150.0
	travel_speed = 500.0
	contact_damage = 1.5


func on_spawn() -> void:
	rocks.clear()
	bursts.clear()
	burst_count = 0
	burst_flash = 0.0
	# 一出生就是满速，然后开始减速
	slow_t = 0.0
	run_speed = travel_speed
	moving = true


func on_battle_reset() -> void:
	on_spawn()


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "rock_count", "label": "巨石 · 一次几块", "type": "num", "min": 1.0, "max": 24.0, "step": 1.0},
		{"key": "rock_damage", "label": "巨石 · 直接命中伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1},
		{"key": "rock_blast", "label": "爆裂 · 范围伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1},
		{"key": "rock_blast_r", "label": "爆裂 · 半径", "type": "num", "min": 10.0, "max": 500.0, "step": 5.0},
		{"key": "rock_speed", "label": "巨石 · 飞行速度", "type": "num", "min": 50.0, "max": 3000.0, "step": 10.0},
		{"key": "rock_range", "label": "巨石 · 射程", "type": "num", "min": 50.0, "max": 4000.0, "step": 10.0},
		{"key": "rock_size", "label": "巨石 · 大小（本体半径的倍数）", "type": "num", "min": 0.10, "max": 1.20, "step": 0.01},
		{"key": "slow_time", "label": "减速 · 从满速到停止（秒）", "type": "num", "min": 0.1, "max": 30.0, "step": 0.1},
		{"key": "rage_gain", "label": "残血 · 最高伤害加成（1.0=翻倍）", "type": "num", "min": 0.0, "max": 5.0, "step": 0.05},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		rocks.clear()
		bursts.clear()
		return

	burst_flash = maxf(0.0, burst_flash - dt * 4.0)

	# 自己这套减速：从满速线性降到 0，slow_time 秒走完。
	# 被冰霜叠层之后慢得更慢（rate_mult<1），也就是更晚才甩石头。
	# 被冻住 / 被禁锢的时候它根本滚不动，这一轮的减速计时要跟着停——
	# 不然等解冻，slow_t 早跑完了，run_speed 直接卡在 0，它就再也起不来了
	if freeze_t <= 0.0 and not stays_still():
		slow_t += dt * rate_mult()
		run_speed = maxf(0.0, travel_speed * (1.0 - slow_t / maxf(slow_time, 0.01)))

	_update_rocks(dt)
	_settle_rock_rounds()
	_update_bursts(dt)

	# 只在「刚停下来那一瞬」甩一轮：上一刻还跑得动、这一刻跑不动了 → 爆。
	# 之后一直停着（冻着、被按着、被削到底）就不再爆，等重新跑起来再说
	if _wanted_speed() > 1.0:
		moving = true
	elif moving:
		_burst()
		moving = false


# 被压制时收招：空中巨石和冲击圈一起收。
#   已经甩出去的那一轮算这一招的延续 —— 人钉住了石头还在飞就没打断
func interrupt_skill() -> void:
	rocks.clear()
	bursts.clear()
	_rock_round = 0


# 它这一刻「本该」跑多快。
# 千万别拿 vel 判断：vel 是物理速度，会被别的东西污染——被别的球撞一下、
# 被墙顶一下都会冒出个几百来，可它自己其实根本滚不动（冻着 / 按着 / 被削到底）。
# 以前就是在这儿栽的：停着不动被撞一下就算「又动起来了」，于是撞一次爆一轮
func _wanted_speed() -> float:
	if not alive:
		return 0.0
	if freeze_t > 0.0 or stays_still():
		return 0.0
	return maxf(0.0, run_speed - speed_cut())


# 速度由自己控制（减速），main 每帧照它把 vel 锁回来
func speed_now() -> float:
	return run_speed


# 血越少打得越疼：掉的血占比 × rage_gain，最多把伤害翻到 1 + rage_gain 倍
func dmg_scale() -> float:
	var lost: float = clampf(1.0 - hp / maxf(max_hp, 0.001), 0.0, 1.0)
	return 1.0 + lost * maxf(rage_gain, 0.0)


# 速度归零：朝四周甩一圈石头，然后立刻满速重新开始
func _burst() -> void:
	# 被压制：不许甩。
	#   ⚠ 压制会把它钉住 → `_wanted_speed()` 变 0 → 「刚停下那一瞬」成立，
	#     不拦这一句的话，压制反而成了它的开火开关（2026-11-07 用户要的就是这个不许）
	#   ⚠⚠ 但「回到满速、重新减速」这一步必须照样走（2026-12-05 修 bug）：
	#     以前这里直接 return，slow_t 就停在末尾、run_speed 卡死在 0。
	#     _burst 是唯一的重启点 → 被沉默一下就【永久站死】，解封了也再滚不起来
	if skill_blocked():
		_restart_roll()
		return
	burst_count += 1
	burst_flash = 1.0
	# 甩一轮 = 一次技能发动（分母 +1）
	_rock_round += 1
	note_skill_cast()

	var n: int = maxi(1, int(round(rock_count)))
	var base_a: float = randf() * TAU
	for i in n:
		var a: float = base_a + TAU * float(i) / float(n) + randf_range(-0.05, 0.05)
		var dir := Vector2(cos(a), sin(a))
		rocks.append({
			"pos": pos + dir * (radius + rock_radius() * 1.2),
			"dir": dir,
			"trav": 0.0,
			"spin": randf() * TAU,
			"rid": _rock_round,
		})

	# 放完立刻回到满速，重新走一遍减速
	_restart_roll()

	if world != null and world.trace:
		print("[stone] 停住 → 甩 %d 块石头（第%d轮）伤害×%.2f" % [n, burst_count, dmg_scale()])


# 「回到满速、重新减速」：正常甩完一轮要走，被沉默拦下时也必须走。
# 少了这一句它就再也动不了 —— 减速这块只有一个出口，就是这里
func _restart_roll() -> void:
	slow_t = 0.0
	run_speed = travel_speed
	if vel.length() > 0.001:
		vel = vel.normalized() * travel_speed
	else:
		vel = Vector2.RIGHT.rotated(randf() * TAU) * travel_speed


# 一块石头砸到了人：记到它所属的那一轮头上（同一块石头只会砸中一次，砸完就没了）
func _bump_rock_hit(r: Dictionary) -> void:
	var rid: int = int(r.get("rid", -1))
	if rid < 0:
		return
	_rock_round_hits[rid] = int(_rock_round_hits.get(rid, 0)) + 1


# 某一轮的石头全都消失了就结算这一轮：命中两块及以上才算这一轮打中。
# ⚠ 一轮可能和下一轮同时在空中飞，所以按轮号分开记账，不能只用一个计数器
func _settle_rock_rounds() -> void:
	if _rock_round_hits.is_empty():
		return
	var flying := {}
	for r in rocks:
		flying[int(r.get("rid", -1))] = true
	var done: Array = []
	for rid in _rock_round_hits.keys():
		if flying.has(rid):
			continue
		if int(_rock_round_hits[rid]) >= 2:
			note_skill_hit()
		done.append(rid)
	for rid in done:
		_rock_round_hits.erase(rid)


# 巨石本身的半径。跟着本体半径走，本体调大石头也会跟着大
func rock_radius() -> float:
	return radius * clampf(rock_size, 0.05, 2.0)


func _update_rocks(dt: float) -> void:
	if rocks.is_empty() or world == null:
		return

	var rr: float = rock_radius()
	var rect: Rect2 = world.ARENA
	var keep: Array = []

	for r in rocks:
		var step: float = rock_speed * dt
		# 分段走，飞得快也不会一帧跨过一个球
		var seg_n: int = maxi(1, int(ceil(step / maxf(rr, 2.0))))
		var seg: float = step / float(seg_n)
		var dead := false

		for _k in seg_n:
			var prev: Vector2 = r["pos"]
			r["pos"] += r["dir"] * seg
			r["trav"] = float(r["trav"]) + seg
			r["spin"] = float(r["spin"]) + dt * 3.0

			# ── 法战球的屏障（名单内）：巨石砸在上面就炸开，不穿过去。
			#   炸点就是屏障上那一点，不是球心，看着才像「砸在墙上」
			var bh = world.barrier_block(prev, r["pos"])
			if bh != null:
				_blast(bh)
				dead = true
				break

			var hit = _rock_hit(r["pos"])
			if hit != null:
				if world.damage(hit, rock_damage * dmg_scale(), self):
					_bump_rock_hit(r)
				_blast(r["pos"])
				dead = true
				break

			# 撞墙：贴到边界就地炸开
			var p: Vector2 = r["pos"]
			if (p.x <= rect.position.x + rr or p.x >= rect.end.x - rr
					or p.y <= rect.position.y + rr or p.y >= rect.end.y - rr):
				_blast(p)
				dead = true
				break

			if float(r["trav"]) >= maxf(rock_range, 1.0):
				dead = true   # 飞完射程，安静消失
				break

		if not dead:
			keep.append(r)
	rocks = keep


func _rock_hit(p: Vector2):
	var rr: float = rock_radius()
	for b in foe_pool():
		# 队友身上直接穿过去，别让巨石砸自己人身上就地炸掉
		if b == self or b.is_gone() or is_ally(b):
			continue
		if p.distance_to(b.pos) <= rr + b.hit_radius():
			return b
	return null


# 爆裂：范围内每个球都吃一份
func _blast(p: Vector2) -> void:
	if world == null:
		return
	bursts.append({"p": p, "t": 0.0})

	if rock_blast <= 0.0:
		return
	var dmg: float = rock_blast * dmg_scale()
	for b in foe_pool():
		if b == self or b.is_gone():
			continue
		if b.pos.distance_to(p) <= rock_blast_r + b.hit_radius():
			world.damage(b, dmg, self)


func _update_bursts(dt: float) -> void:
	if bursts.is_empty():
		return
	var keep: Array = []
	for b in bursts:
		b["t"] = float(b["t"]) + dt
		if float(b["t"]) < BURST_LIFE:
			keep.append(b)
	bursts = keep


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

func draw_extra(ci, _font) -> void:
	var r := radius

	# 石头棱角：在圆球外面套一层不规则的多边形，看着是块石头而不是玻璃球
	var pts := PackedVector2Array()
	for i in 7:
		var a: float = TAU * float(i) / 7.0 + 0.35
		var rr: float = r * (0.93 + 0.075 * sin(float(i) * 2.1))
		pts.append(pos + Vector2(cos(a), sin(a)) * rr)
	ci.draw_colored_polygon(pts, Color(0.26, 0.25, 0.23, 0.34))
	ci.draw_polyline(pts, Color(0.16, 0.15, 0.14, 0.45), 3.0, true)

	# 减速进度：还剩多久停死。越接近停止环越亮，预告要炸了
	var left: float = clampf(1.0 - slow_t / maxf(slow_time, 0.01), 0.0, 1.0)
	ci.draw_arc(pos, r + 14.0, 0.0, TAU, 48, Color(1, 1, 1, 0.08), 7.0)
	ci.draw_arc(pos, r + 14.0, -PI * 0.5, -PI * 0.5 + TAU * left, 48,
		Color(0.95, 0.72, 0.38, 0.35 + 0.55 * (1.0 - left)), 7.0)

	# 残血加成：血越少，外面那圈暗红越明显
	var lost: float = clampf(1.0 - hp / maxf(max_hp, 0.001), 0.0, 1.0)
	if lost > 0.02:
		ci.draw_arc(pos, r + 22.0, 0.0, TAU, 48, Color(0.85, 0.25, 0.20, 0.15 + 0.35 * lost), 4.0)

	# 刚甩完石头：本体闪一下
	if burst_flash > 0.0:
		var k: float = burst_flash
		ci.draw_circle(pos, r * (1.0 + 0.22 * (1.0 - k)), Color(0.95, 0.85, 0.62, 0.30 * k))
		ci.draw_arc(pos, r + (1.0 - k) * r * 0.7, 0.0, TAU, 40,
			Color(1.0, 0.92, 0.75, 0.45 * k), 6.0 * k + 1.0)

	# 巨石
	for rk in rocks:
		_draw_rock(ci, rk["pos"], float(rk["spin"]))

	# 爆裂
	for b in bursts:
		var t: float = clampf(float(b["t"]) / BURST_LIFE, 0.0, 1.0)
		var fade: float = 1.0 - t
		var p: Vector2 = b["p"]
		ci.draw_arc(p, rock_blast_r * (0.25 + 0.85 * t), 0.0, TAU, 40,
			Color(1.0, 0.88, 0.66, 0.55 * fade), 8.0 * fade + 1.0)
		ci.draw_arc(p, rock_blast_r * (0.15 + 0.55 * t), 0.0, TAU, 40,
			Color(1.0, 0.97, 0.88, 0.80 * fade), 3.0 * fade + 0.8)
		ci.draw_circle(p, rock_blast_r * 0.22 * fade, Color(1.0, 0.95, 0.82, 0.55 * fade))


func _draw_rock(ci, p: Vector2, spin: float) -> void:
	var rr: float = rock_radius()
	var pts := PackedVector2Array()
	for i in ROCK_SEG:
		var a: float = spin + TAU * float(i) / float(ROCK_SEG)
		var k: float = rr * (0.90 + 0.16 * sin(float(i) * 2.7 + spin))
		pts.append(p + Vector2(cos(a), sin(a)) * k)
	ci.draw_colored_polygon(pts, Color("#6f6a61"))
	ci.draw_polyline(pts, Color(0.30, 0.28, 0.25, 0.9), 2.0, true)
	ci.draw_circle(p + Vector2(-rr * 0.25, -rr * 0.28), rr * 0.32, Color(1, 1, 1, 0.18))


# 给侧边数据卡用的一句话状态
func phase_text() -> String:
	if not rocks.is_empty():
		return "巨石 %d 块在飞" % rocks.size()
	return "减速 %.1fs（第%d轮）" % [
		maxf(0.0, slow_time - slow_t), burst_count + 1]


func codex_intro() -> String:
	return "一块闷头乱滚的巨岩。速度掉到零的瞬间，它就把自己身上崩下来的碎石朝四面八方甩出去，然后重新滚起来。"


func codex_points() -> Array:
	return [
		"满速 500 起跑，一路减速，2 秒后停死",
		"速度刚归零的那一瞬，朝八个方向各甩一块巨石，每块直接命中 5 点伤害",
		"不管是怎么停的都算：自己减完速、被音符波禁锢、被初雪冻住，全都会触发",
		"只触发一次：之后一直被冻着 / 按着不再爆，而且按住期间减速计时暂停，解冻后接着减",
		"巨石撞到球或墙就地炸开，范围内再吃 3 点伤害",
		"甩完立刻回到满速 500，重新开始减速，循环",
		"本体撞人不掉血，全靠石头打",
		"血越少打得越疼：掉的血占比决定加成，最高伤害翻倍",
	]
