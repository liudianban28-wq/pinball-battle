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

# ── 泥土爆炸序列帧（pixelfx · explosions/028_dirt-explosion）──────────
# ⚠⚠⚠ 贴图必须 preload，绝不在 _draw() 里 load() —— 同帧采样会拿到纯白
const DIRT_SHEET := preload("res://特效/sheets/explosions/028_dirt-explosion.png")
const DIRT_FW := 260.0
const DIRT_FH := 240.0
const DIRT_COLS := 11
# ⚠⚠⚠ 素材一共 109 帧 / 30fps ≈ 3.6 秒，我们只有 0.42 秒可用。
#   照 1:1 从帧 0 播 = 只看到前 12%，永远是「刚冒火星」那点小东西，炸不开。
#   所以【跳帧】：从第 8 帧起，每帧跨 4 格，13 张走完 8→56（起爆亮 → 最大烟团）。
const DIRT_FIRST := 8
const DIRT_STEP := 4
const DIRT_COUNT := 13

# 本体轮廓：12 个顶点的半径系数。固定表，不随帧抖 —— 石头不该像果冻
const BODY_DIR := [1.000, 0.902, 1.058, 0.948, 1.072, 0.876,
	1.030, 0.939, 1.065, 0.911, 1.014, 0.955]
# 顶点角度的偏移（圈数，±0.03 圈 ≈ ±11°）。
# ⚠⚠ 12 个顶点严格按 1/12 等分 → 三角扇看着就是「披萨切块」。
#   真要块面感，角度必须不齐，棱面才有大有小。
const BODY_ANG := [0.000, 0.021, -0.014, 0.030, -0.009, 0.017,
	-0.025, 0.008, 0.026, -0.019, 0.012, -0.030]
# 裂纹：三条折线（单位坐标，乘半径）
const BODY_CRACK := [
	[Vector2(0.62, -0.18), Vector2(0.34, -0.02), Vector2(0.16, 0.20)],
	[Vector2(-0.26, -0.66), Vector2(-0.12, -0.36), Vector2(-0.24, -0.08)],
	[Vector2(0.70, 0.44), Vector2(0.44, 0.36), Vector2(0.26, 0.54)],
	[Vector2(-0.58, 0.34), Vector2(-0.38, 0.44), Vector2(-0.22, 0.62)],
]
# 表面麻点：固定位置，十来个就够，多了像斑点狗
const BODY_PORE := [
	Vector2(-0.30, -0.26), Vector2(0.14, -0.40), Vector2(0.40, -0.10),
	Vector2(-0.12, 0.10), Vector2(0.26, 0.30), Vector2(-0.44, 0.06),
	Vector2(0.02, -0.58), Vector2(-0.20, 0.46), Vector2(0.54, 0.20),
	Vector2(-0.62, -0.30),
]


func _init() -> void:
	display_name = "石头球"
	color = Color("#8a8578")
	radius = 70.0
	hp = 100.0
	max_hp = 100.0
	mass = 150.0
	travel_speed = 500.0
	contact_damage = 1.5


# 本体是 12 棱面石头，自带完整外形 —— 不需要 main 再垫一层实心圆、描边和高光。
# ⚠⚠ 覆盖成 true 之后，受击闪白也归自己画了（见 draw_extra 末尾），漏了就是「打不出白闪」
func has_custom_body() -> bool:
	return true


# 棱面最远顶到 1.072r，外面还有半条硬边 → 球库/图鉴按 1.12 缩一档，否则外圈被裁平
func icon_margin() -> float:
	return 1.12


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
	if skill_blocked() or captured_by != null:
		# 被卷：已飞出去的石块照常走；不再起新一轮爆石
		_restart_roll()
		return
	burst_count += 1
	burst_flash = 1.0
	# 甩出那一瞬的音效（wav 零预热，当帧就响）。音高抖一点，别每轮一模一样
	if world != null:
		world.play_sfx("stone_burst", pos, 0.0, fx_randf_range(0.94, 1.06))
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
	# 碎石（2026-12-14 重做）：10 块，方向抖一点、大小和初速各不相同。
	# ⚠ 走 fx_randf_range 而不是 world.rng —— 这纯是视觉，不该影响战局随机序列，
	#   否则同一个 seed 的回放会因为画了几块石子而分叉。
	var br: float = maxf(rock_blast_r, 20.0)
	var shards: Array = []
	for i in 10:
		var a: float = TAU * float(i) / 10.0 + fx_randf_range(-0.24, 0.24)
		var sp: float = br * fx_randf_range(3.0, 6.4)
		shards.append({
			"p": Vector2.ZERO,
			"v": Vector2(cos(a), sin(a)) * sp,
			"spin": fx_randf_range(0.0, TAU),
			"sz": br * fx_randf_range(0.16, 0.30),
		})
	# 小石块炸开那一下的音效（2026-12-15 用户：小的用清脆那版，本体才用厚重那版）
	#   ⚠ 放在 rock_blast <= 0 那句 return 之前：炸裂是「砸到就炸」，
	#     跟有没有范围伤害无关，别让调成 0 伤就变哑巴
	#   ⚠ 音高/音量带点抖动，几块石头同帧炸开不会听着像复读
	world.play_sfx("stone_rock_boom", p, -2.0, fx_randf_range(0.90, 1.12))
	bursts.append({"p": p, "t": 0.0, "shards": shards})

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
		# 碎石：阻尼 + 轻微重力 + 自转，落下去的过程才有重量
		for s in b.get("shards", []):
			var vv: Vector2 = s["v"]
			s["p"] = (s["p"] as Vector2) + vv * dt
			vv *= pow(0.02, dt)                 # ≈ 每秒衰减到 2%
			vv.y += 320.0 * dt
			s["v"] = vv
			s["spin"] = float(s["spin"]) + dt * 9.5
		if float(b["t"]) < BURST_LIFE:
			keep.append(b)
	bursts = keep


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

func draw_extra(ci, _font) -> void:
	var r := radius

	# 岩石本体（2026-12-14 重做）：12 棱面 + 假想光源 + 裂纹 + 麻点，
	# 不再是「圆球外面套一层半透明七边形」
	_draw_stone_body(ci, pos, r)

	# 受击闪白：main 因为 has_custom_body 不再画，自己补（不然石头挨打一点反应都没有）
	if flash > 0.02:
		ci.draw_circle(pos, r * 0.99, Color(1, 1, 1, flash * 0.34))

	# ── 下面全是「战场状态」，缩略图里一律不画 ──
	# 球库格子就 124px，减速环顶在 r+14 会把格子撑爆，而且静态预览里那个环是假的
	if icon_mode:
		return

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
		_draw_rock(ci, rk["pos"], float(rk["spin"]), rock_radius(),
			rk.get("vel", Vector2.ZERO))

	# 爆裂
	for b in bursts:
		_draw_burst(ci, b)


# 岩石本体：12 棱面 + 假想光源 + 裂纹 + 麻点。
# ⚠ 关键是「分面」而不是「一圈描边」—— 石头立体的感觉全来自每块棱面的明暗差。
func _draw_stone_body(ci, c: Vector2, rr: float) -> void:
	var n: int = BODY_DIR.size()
	var v := PackedVector2Array()
	for i in n:
		var a: float = TAU * (float(i) / float(n) + float(BODY_ANG[i])) - PI * 0.42
		v.append(c + Vector2(cos(a), sin(a)) * (rr * float(BODY_DIR[i])))

	# ① 暗底：先铺满，防三角形之间露缝
	ci.draw_circle(c, rr * 1.01, Color(0.13, 0.115, 0.10))

	# ② 棱面：光从左上打，每个扇区按中点方向投影算亮度
	var light := Vector2(-0.60, -0.80).normalized()
	var dk := Color(0.200, 0.176, 0.150)
	var lt := Color(0.585, 0.545, 0.485)
	for i in n:
		var p1: Vector2 = v[i]
		var p2: Vector2 = v[(i + 1) % n]
		var mid: Vector2 = ((p1 + p2) * 0.5 - c).normalized()
		var k: float = clampf(mid.dot(light) * 0.58 + 0.50, 0.0, 1.0)
		ci.draw_colored_polygon(PackedVector2Array([c, p1, p2]), dk.lerp(lt, k))

	# ③ 受光面：左上偏心柔光。
	#   ⚠⚠ 不能只画一两层 draw_circle —— 硬边圆一叠就是一坨明显的「贴了个圆盘」。
	#   用 12 圈同心、半径递减、alpha 恒定地累加，出来的才是连续渐变。
	var lo := c + Vector2(-rr * 0.28, -rr * 0.32)
	for i in 12:
		var k2: float = 1.0 - float(i) / 12.0
		ci.draw_circle(lo, rr * 0.60 * k2 + 1.0, Color(1.0, 0.96, 0.86, 0.016))

	# ④ 裂纹：从边缘扎向中心的折线。太细就等于没有，宽度跟着半径走
	for ck in BODY_CRACK:
		var line := PackedVector2Array()
		for q in ck:
			line.append(c + (q as Vector2) * rr)
		ci.draw_polyline(line, Color(0.07, 0.058, 0.045, 0.80), maxf(2.6, rr * 0.055), true)
		# 裂缝下沿一道极细的受光，缝才有深度，不然就是画了条黑线
		var lit := PackedVector2Array()
		for q in ck:
			lit.append(c + (q as Vector2) * rr + Vector2(0.0, maxf(1.2, rr * 0.026)))
		ci.draw_polyline(lit, Color(1.0, 0.94, 0.80, 0.16), maxf(1.2, rr * 0.022), true)

	# ⑤ 麻点：小凹坑，暗孔 + 下沿一点反光
	for q in BODY_PORE:
		var pp: Vector2 = c + (q as Vector2) * rr
		ci.draw_circle(pp, rr * 0.035, Color(0.10, 0.085, 0.07, 0.55))
		ci.draw_circle(pp + Vector2(0.0, rr * 0.028), rr * 0.026, Color(1.0, 0.95, 0.86, 0.10))

	# ⑥ 轮廓：外侧环境反光 + 硬边
	ci.draw_polyline(v, Color(1.0, 0.94, 0.80, 0.10), rr * 0.085, true)
	ci.draw_polyline(v, Color(0.085, 0.075, 0.06, 0.90), 3.2, true)


func _draw_rock(ci, p: Vector2, spin: float, rr: float, vel: Vector2) -> void:
	# 拖尾：沿速度反方向的连续尘锥。
	#   ⚠ 别用 4 个间距比半径大的圆 —— 那种串起来是「一串珠子」，不是拖尾。
	if vel.length_squared() > 1.0:
		var back: Vector2 = -vel.normalized()
		for i in 8:
			var f: float = float(i) / 8.0
			ci.draw_circle(p + back * (rr * (0.32 + 0.20 * float(i))),
				rr * (0.62 - 0.075 * float(i)), Color(0.72, 0.66, 0.56, 0.085 - 0.009 * float(i)))

	var n := ROCK_SEG
	var pts := PackedVector2Array()
	for i in n:
		var a: float = spin + TAU * float(i) / float(n)
		var k: float = rr * (0.87 + 0.19 * sin(float(i) * 2.7 + spin * 1.6))
		pts.append(p + Vector2(cos(a), sin(a)) * k)

	ci.draw_circle(p, rr * 0.98, Color(0.12, 0.105, 0.09))
	var light := Vector2(-0.55, -0.78).normalized()
	var dk := Color(0.20, 0.18, 0.155)
	var lt := Color(0.62, 0.58, 0.515)
	for i in n:
		var p1: Vector2 = pts[i]
		var p2: Vector2 = pts[(i + 1) % n]
		var mid: Vector2 = ((p1 + p2) * 0.5 - p).normalized()
		var k2: float = clampf(mid.dot(light) * 0.58 + 0.50, 0.0, 1.0)
		ci.draw_colored_polygon(PackedVector2Array([p, p1, p2]), dk.lerp(lt, k2))
	ci.draw_polyline(pts, Color(0.07, 0.06, 0.05, 0.92), 2.4, true)
	# 转动时高光跟着扫过去，不然就是一坨死疙瘩
	var hd: Vector2 = Vector2(cos(spin * 0.8 - 2.2), sin(spin * 0.8 - 2.2))
	ci.draw_circle(p + hd * (rr * 0.42), rr * 0.20, Color(1.0, 0.97, 0.90, 0.16))


func _draw_burst(ci, b: Dictionary) -> void:
	var t: float = clampf(float(b["t"]) / BURST_LIFE, 0.0, 1.0)
	var p: Vector2 = b["p"]
	var br: float = maxf(rock_blast_r, 20.0)

	# ① 泥土序列帧：铺在底下给体积（素材是俯视地面爆）
	#   ⚠⚠ 这素材帧内留白极大 —— 260×240 的格子里图案只占 180 宽、且贴着下边。
	#   所以不能「格子的四角等于爆裂范围」地铺，得按【内容宽度 180】定标，
	#   再把源图里的爆点 (130, 215) 对上 p，否则炸点会飘到画面偏上一截。
	var idx: int = clampi(int(t * float(DIRT_COUNT)), 0, DIRT_COUNT - 1)
	var fi: int = DIRT_FIRST + idx * DIRT_STEP
	var sx: float = float(fi % DIRT_COLS) * DIRT_FW
	var sy: float = float(fi / DIRT_COLS) * DIRT_FH
	var sc: float = br * (2.00 + 1.30 * t) / 180.0
	var org: Vector2 = p - Vector2(130.0, 215.0) * sc
	var a1: float = clampf(1.25 - t * 1.30, 0.0, 1.0)
	ci.draw_texture_rect_region(DIRT_SHEET,
		Rect2(org, Vector2(DIRT_FW, DIRT_FH) * sc),
		Rect2(Vector2(sx, sy), Vector2(DIRT_FW, DIRT_FH)),
		Color(1.0, 0.985, 0.95, a1))

	# ② 冲击波：快白环 + 慢暖环（半径得压过烟团，不然整个被埋在尘里）
	var fade: float = 1.0 - t
	ci.draw_arc(p, br * (0.40 + 1.15 * t), 0.0, TAU, 48,
		Color(1.0, 0.97, 0.90, 0.80 * fade), 4.0 * fade + 1.2)
	ci.draw_arc(p, br * (0.24 + 0.78 * t), 0.0, TAU, 48,
		Color(1.0, 0.82, 0.55, 0.50 * fade * fade), 7.5 * fade + 1.0)

	# ③ 中心白闪（前 30%）
	if t < 0.30:
		var f2: float = 1.0 - t / 0.30
		ci.draw_circle(p, br * 0.42 * f2, Color(1.0, 0.98, 0.92, 0.55 * f2))

	# ④ 碎石飞散
	for s in b.get("shards", []):
		_draw_shard(ci, p + (s["p"] as Vector2), float(s["spin"]),
			float(s["sz"]), 1.0 - t)


func _draw_shard(ci, p: Vector2, spin: float, sz: float, life: float) -> void:
	if life <= 0.0 or sz <= 0.2:
		return
	var n := 5
	var pts := PackedVector2Array()
	for i in n:
		var a: float = spin + TAU * float(i) / float(n)
		var k: float = sz * (0.72 + 0.34 * sin(float(i) * 2.3 + spin * 1.9))
		pts.append(p + Vector2(cos(a), sin(a)) * k)
	# ⚠ 深棕的小块压在深色场地上等于看不见 —— 底色得比本体亮一档，再补一圈受光边
	var af: float = clampf(life * 1.35, 0.0, 1.0)
	ci.draw_colored_polygon(pts, Color(0.455, 0.415, 0.355, af))
	ci.draw_polyline(pts, Color(1.0, 0.93, 0.76, af * 0.30), maxf(1.0, sz * 0.16), true)
	ci.draw_polyline(pts, Color(0.10, 0.09, 0.075, af * 0.85), 1.2, true)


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
