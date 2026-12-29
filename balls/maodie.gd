extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  耄耋球
#  耄耋 = 猫蝶图那两只，所以它是一只猫。
#  · 平时：隔一会儿朝锁定的人「哈」一口气，锥形，锥里的人被震慑着推开
#  · 哈满「攒几次哈气」次：直线扑向锁定目标当时的位置，全程无敌、撞开一切
#  · 扑到点上收不住爪子：左右各甩一道弧，两道弧在身上交叉成 X
#  · X 的左右两端各炸一圈范围伤害
#  · 打完就赖在目标点不走了
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

enum Phase { ROAM, RUSH }

# ── 哈气
var huff_interval := 3.0       # 第一次哈气要等几秒
var huff_interval_step := 0.2 # 每哈一次，间隔缩短多少（只跟着总次数走，扑完不清零）
var huff_interval_min := 0.8   # 间隔最短只能短到这
var huff_range := 330.0        # 锥形哈气有多长
var huff_deg := 70.0           # 锥口张角（度）
var huff_push := 100.0         # 被哈到的人被震慑着推开多远
var rush_at := 3.0             # 攒满几次哈气才扑
var rush_stun := 1.0           # 扑空撞到墙：当场定住多久（0 = 撞了不停，直接恢复正常）

# ── 扑击 + 爪击
var rush_speed := 2000.0       # 扑击速度
var claw_damage := 2.0         # 一"下"的伤害（左斜算一下、右斜算一下，两下都中是双倍）
var claw_gain := 0.5           # 这一轮里每哈到一个人，每下伤害加多少
var claw_width := 16.0         # 爪痕的判定粗细：球心离线的距离小于「这个 + 球半径」就算挠中
var claw_reach := 2.20         # 大 X 的臂展 = 本体半径 × 这个
var claw_line_gap := 0.70      # 相邻爪痕错开多少 = 本体半径 × 这个（纯视觉，判定按整组算）
var claw_curve := 0.12         # 爪痕弯多狠：0 = 直线（一根一根杵着，像印上去的井字），0.12 刚好有爪感

# ── 外形
var face_scale := 0.88         # 猫头贴图多大：高度 = 碰撞圆直径 × 这个。
                               # 别超 1.0 太多，外形比碰撞圆大一圈会让玩家误判球有多大

# ── 运行时
var phase: int = Phase.ROAM
var phase_t := 0.0
var huff_t := 0.0              # 距离下一口气还有多久
var huff_total := 0            # 总共哈了多少次（决定间隔，扑完不清零）
var huff_count := 0            # 这一轮哈了几次（决定什么时候扑）
var huff_hits := 0             # 这一轮哈到了几个人次（决定爪击伤害）
var face := Vector2.RIGHT      # 脸朝哪（一直盯着锁定的人）
var rush_to := Vector2.ZERO    # 这次扑的落点（锁死，不追人）

# 表情：0 = 平常那张脸，1 = 张牙的那张。中间是过渡值，两张图叠着淡入淡出
var calm_tex: Texture2D = null
var angry_tex: Texture2D = null
var mood := 0.0
var mood_t := 0.0              # 哈完这一口气还要凶多久

const PUFF_LIFE := 0.45
const PUFF_MAX := 6
const PUFF_SEG := 14
const CRASH_LIFE := 0.40       # 撞墙那团灰扑扑的土存在多久
const CRASH_MAX := 4
const CLAW_LIFE := 0.55
const CLAW_MAX := 4
const CLAW_SEG := 24
const CLAW_LINES := 3          # 每个斜向几道爪痕（左右各 3 道，交叉成大 X）
const TRAIL_LIFE := 0.30
const TRAIL_MAX := 40
const SHOVE_TIME := 0.16       # 震慑把人推开用多久推完（别瞬移，看着像卡帧）
const RUSH_MAX := 3.0          # 扑击最多持续这么久，超时强制收招（防卡在无敌态）

var puffs: Array = []          # 哈出去的雾团
var claws: Array = []          # 挥出来的爪痕
var crashes: Array = []        # 撞到墙上蹭下来的那团土
var trail: Array = []          # 扑击残影
var shoves: Array = []         # 正在被推开的人


func _init() -> void:
	display_name = "耄耋球"
	color = Color("#cf8a54")
	radius = 60.0
	hp = 100.0
	max_hp = 100.0
	mass = 40.0
	travel_speed = 420.0
	contact_damage = 1.0
	# 两张猫脸：平时一张、哈气扑击一张。载入失败就退回手画的眼睛
	calm_tex = load("res://textures/maodie_calm.png")
	angry_tex = load("res://textures/maodie_angry.png")


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "huff_interval", "label": "哈气 · 首次间隔（秒）", "type": "num", "min": 0.2, "max": 30.0, "step": 0.1},
		{"key": "huff_interval_step", "label": "哈气 · 每次缩短（秒）", "type": "num", "min": 0.0, "max": 5.0, "step": 0.05},
		{"key": "huff_interval_min", "label": "哈气 · 最短间隔（秒）", "type": "num", "min": 0.1, "max": 30.0, "step": 0.1},
		{"key": "huff_range", "label": "哈气 · 锥形长度", "type": "num", "min": 60.0, "max": 2000.0, "step": 10.0},
		{"key": "huff_deg", "label": "哈气 · 锥口张角（度）", "type": "num", "min": 10.0, "max": 350.0, "step": 5.0},
		{"key": "huff_push", "label": "哈气 · 震慑推开距离", "type": "num", "min": 0.0, "max": 600.0, "step": 5.0},
		{"key": "rush_at", "label": "扑击 · 攒几次哈气", "type": "num", "min": 1.0, "max": 12.0, "step": 1.0},
		{"key": "rush_speed", "label": "扑击 · 速度", "type": "num", "min": 200.0, "max": 4000.0, "step": 20.0},
		{"key": "rush_stun", "label": "扑击 · 撞墙眩晕（秒）", "type": "num", "min": 0.0, "max": 5.0, "step": 0.1},
		{"key": "claw_damage", "label": "爪击 · 一下的伤害", "type": "num", "min": 0.0, "max": 200.0, "step": 0.5},
		{"key": "claw_gain", "label": "爪击 · 每哈到一人加多少", "type": "num", "min": 0.0, "max": 20.0, "step": 0.1},
		{"key": "claw_width", "label": "爪击 · 爪痕判定粗细", "type": "num", "min": 2.0, "max": 200.0, "step": 2.0},
		{"key": "claw_reach", "label": "爪击 · 大 X 臂展（×本体半径）", "type": "num", "min": 0.5, "max": 6.0, "step": 0.1},
		{"key": "claw_line_gap", "label": "爪击 · 邻爪错开（×本体半径）", "type": "num", "min": 0.05, "max": 2.0, "step": 0.05},
		{"key": "claw_curve", "label": "爪击 · 爪痕弯曲度（0=直线）", "type": "num", "min": -1.0, "max": 1.5, "step": 0.05},
		{"key": "face_scale", "label": "外形 · 猫头贴图大小", "type": "num", "min": 0.5, "max": 2.0, "step": 0.05},
	])
	return d


func on_spawn() -> void:
	phase = Phase.ROAM
	phase_t = 0.0
	huff_total = 0
	huff_count = 0
	huff_hits = 0
	huff_t = maxf(huff_interval, 0.05)
	rush_to = pos
	mood = 0.0
	mood_t = 0.0
	puffs.clear()
	claws.clear()
	crashes.clear()
	trail.clear()
	shoves.clear()


func on_battle_reset() -> void:
	on_spawn()


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════
func update(dt: float) -> void:
	# 被禁锢：先把速度归零再交给基类挪位置。
	# 顺序反过来的话，这一帧还会按冲刺速度滑出去 30 多像素，
	# 看着像「定了但没定住」
	if stun_t > 0.0:
		vel = Vector2.ZERO
	super.update(dt)
	if not alive:
		puffs.clear()
		claws.clear()
		crashes.clear()
		trail.clear()
		shoves.clear()
		return

	# 表情：扑击 / 刚哈完这口气 → 换张牙那张脸，其余时间慢慢松回去
	mood_t = maxf(0.0, mood_t - dt)
	var want_mood: float = 1.0 if (phase == Phase.RUSH or mood_t > 0.0) else 0.0
	mood = move_toward(mood, want_mood, dt * 7.0)

	_fade(dt)

	# 被压制：不哈气、不扑（扑到一半的已经被 interrupt_skill 收掉了）
	if skill_blocked():
		return
	if captured_by != null:
		# 被卷：在途推搡/已经冲起来的冲撞照常；不再哈气、不起新的冲撞
		_update_shoves(dt)
		if phase == Phase.RUSH:
			_update_rush(dt)
		return

	_update_shoves(dt)

	if phase == Phase.RUSH:
		_update_rush(dt)
		return

	# 平时：脸一直盯着锁定的人
	var t = _nearest()
	if t != null:
		var d: Vector2 = t.pos - pos
		if d.length() > 0.001:
			face = d.normalized()

	# 蓄力期吃冰霜叠层（被初雪冻住就哈得慢），扑出去了就不吃
	huff_t -= dt * rate_mult()
	if huff_t <= 0.0:
		_huff()


# ── 哈气 ──────────────────────────────────────────────────────
func _huff() -> void:
	huff_total += 1
	huff_count += 1
	huff_t = cur_interval()

	var t = _nearest()
	if t != null:
		var d: Vector2 = t.pos - pos
		if d.length() > 0.001:
			face = d.normalized()
	var dir := face

	var half: float = clampf(huff_deg, 5.0, 350.0) * 0.5 * PI / 180.0
	var cos_lim: float = cos(half)
	var hits := 0

	if world != null:
		for b in foe_pool():
			if b == self or b.is_gone() or is_ally(b):
				continue
			var dv: Vector2 = b.pos - pos
			var dist: float = dv.length()
			if dist > huff_range + b.hit_radius():
				continue
			# 贴脸的算命中；否则要在锥口张角里才算
			if dist > 0.001 and (dv / dist).dot(dir) < cos_lim:
				continue
			hits += 1
			# 震慑：让它离我远点。推不动的（钢卷、被钉住的）不费这个劲，但照样算哈中
			if huff_push > 0.0 and not b.infinite_mass and not b.stays_still() and not b.is_anchor():
				var pd: Vector2 = (dv / dist) if dist > 0.001 else Vector2.RIGHT.rotated(randf() * TAU)
				shoves.append({"b": b, "dir": pd, "left": huff_push})

	huff_hits += hits
	# 命中率口径（用户拍板）：哈气、爪击各算一次发动，各自看有没有打中
	note_skill_cast()
	log_skill_dir(dir.angle(), "哈气")
	if hits > 0:
		note_skill_hit()      # 一口哈到几个人都只算这一次哈中了
	mood_t = 0.75                 # 哈完这口气再凶一会儿，别哈完立刻收回笑脸
	puffs.append({"o": pos, "dir": dir, "t": 0.0})
	if puffs.size() > PUFF_MAX:
		puffs.remove_at(0)

	if huff_count >= maxf(1.0, roundf(rush_at)):
		_begin_rush()


# 把「推开」摊到几帧里做，别一下瞬移，看着像卡帧
func _update_shoves(dt: float) -> void:
	if shoves.is_empty():
		return
	var keep: Array = []
	for s in shoves:
		var b = s["b"]
		if b == null or b.is_gone():
			continue
		var move: float = minf(s["left"], (huff_push / SHOVE_TIME) * dt)
		b.pos = _clamp_in(b, b.pos + s["dir"] * move)
		s["left"] -= move
		if s["left"] > 0.5:
			keep.append(s)
	shoves = keep


# ── 扑击 ──────────────────────────────────────────────────────
func _begin_rush() -> void:
	var t = _nearest()
	var to: Vector2 = (t.pos if t != null else pos + face * huff_range)
	to = _clamp_in(self, to)
	var d: Vector2 = to - pos
	face = d.normalized() if d.length() > 0.001 else face
	rush_to = to
	phase = Phase.RUSH
	phase_t = 0.0
	vel = face * rush_speed
	trail.clear()
	note_skill_cast()      # 一次扑击 = 一次技能发动，落地那一爪才算命中判定
	log_skill_dir(face.angle(), "扑击")


func _update_rush(dt: float) -> void:
	# 禁锢压过冲刺：定住了就别追了，当场在原地挠一爪。
	# 伤害照算，只是追不到锁定的人——解禁之后也不会补一个
	if stun_t > 0.0:
		vel = Vector2.ZERO
		_finish_rush(false)
		return

	phase_t += dt
	# 速度交给基类下一帧推进；这一帧先看有没有扑到
	vel = face * rush_speed

	# ① 先看有没有走完这一趟。
	# ⚠ 必须用【沿 face 的投影】判，不能用 pos.distance_to(rush_to) 那个直线距离：
	#   扑到一半被人推一把（队友撞开 / 双猫互顶的位置分离）之后，位置就偏出了
	#   「起点→落点」这条直线，投影早就走完、直线距离却还剩一百多，
	#   于是判定永远不成立，猫就赖在冲刺态里出不来。
	#   投影只看「顺着这个方向还剩多少」，横向偏到哪儿都不影响
	var left: float = (rush_to - pos).dot(face)
	# 超时兜底：万一还有什么没想到的情况，到点强制收招，别赖在无敌态里不出来
	if left <= maxf(rush_speed * dt, 1.0) or phase_t >= RUSH_MAX:
		_finish_rush(true)
		return

	# ② 再看这一脚下会不会撞到墙上。
	# ⚠ 冲刺期没有反弹这一说：它会穿过场上一切东西，但场地边界是实心的。
	#   不判的话，face 里朝墙的那一份会被撞墙处理逐帧拉回、又被这里逐帧设回去，
	#   两个隔帧互相拆台，猫就以 2000 的速度在墙面上每帧抖几个像素——
	#   画面上就是「贴着墙一直在冲」，直到超时才肯收招
	if _crashes_next(dt):
		_crash_wall()
		return

	# ③ 都不到，就继续往前扑。
	# ⚠ 这里【不要】写 pos = _clamp_in(self, pos)：
	#   把位置提前夹回边界的话，下一句 _bounce_walls 的「pos.x < l」就永远不成立
	#   （恰好等于边界），撞墙处理被架空，face 里朝墙的那一份只能被白吃掉，
	#   猫就贴着墙一点一点挪，直到超时。越界交给 _bounce_walls 统一处理才对
	_push_trail()


# 顺着 face 再走一帧，会不会被场地边界截断
func _crashes_next(dt: float) -> bool:
	var nxt: Vector2 = pos + face * rush_speed * dt
	return (_clamp_in(self, nxt) - nxt).length() > 0.5


# 扑空撞墙：一头撞夯土建蜗牛 dialogue——当场拽停、头晕一阵，然后恢复正常。
# ⚠ 这一下【不挥爪】：它是扑空撞了墙，不是扑到了人，没理由结算伤害。
#   加上伤害的话，贴着墙还能挠到路过的任何人，那是另一个 bug
func _crash_wall() -> void:
	pos = _clamp_in(self, pos)
	crashes.append({"o": pos, "dir": -face, "t": 0.0})
	if crashes.size() > CRASH_MAX:
		crashes.remove_at(0)
	trail.clear()

	# 恢复正常后重新攒哈气。不清空「总共哈过几次」，间隔继续往下掉
	phase = Phase.ROAM
	phase_t = 0.0
	huff_count = 0
	huff_hits = 0
	huff_t = cur_interval()

	if rush_stun > 0.0:
		vel = Vector2.ZERO
		# 晕完往回走：再朝那面墙一头扎上去的话，看着像没记住疼
		stun_dir = -face
		stun_t = rush_stun
	else:
		vel = -face * travel_speed


# 收招并开爪。
# land = true：真扑到了，先瞬移到原定落点再挠；
# land = false：被禁锢按住的，就地挠一爪，位置不动。
# 两种都照常结算伤害——爪子已经挥出去了，砍哪儿算哪儿
func _finish_rush(land: bool) -> void:
	if land:
		pos = rush_to
	if _claw():
		note_skill_hit()   # 这一爪挠到人了
	# 打完就赖在目标点；不清空「总共哈过几次」，间隔继续往下掉
	phase = Phase.ROAM
	phase_t = 0.0
	huff_count = 0
	huff_hits = 0
	huff_t = cur_interval()
	vel = face * travel_speed
	trail.clear()


# 落到点上，左斜三道、右斜三道，六道爪痕交叉成一个大 X。
# 判定只分「左斜一下 / 右斜一下」两组：一组里任意一道挠到就算这一下中了，
# 两下都中就是双倍。六道线是画给人看的，别拿它当六次伤害
func _claw() -> bool:
	var dmg: float = maxf(0.0, claw_damage + claw_gain * float(huff_hits))
	var width: float = maxf(claw_width, 1.0)
	var lines: Array = _claw_shape(pos, face, radius * maxf(claw_reach, 0.1), 1.0)
	var landed := false

	if world != null and dmg > 0.0:
		for b in foe_pool():
			if b == self or b.is_gone() or is_ally(b):
				continue
			var got: Dictionary = {}
			for ln in lines:
				var sd: float = ln["side"]
				if got.has(sd):
					continue      # 这一下已经中了，别再拿同组的另外两道算一遍
				# 爪痕是一条弯的线，按「球心到这条折线的最近距离」判
				if _dist_to_line(b.pos, ln["pts"]) <= width + b.hit_radius():
					got[sd] = true
			if got.is_empty():
				continue
			# got.size() 只会是 1 或 2
			if world.damage(b, dmg * float(got.size()), self):
				landed = true

	claws.append({"o": pos, "dir": face, "t": 0.0, "dmg": dmg})
	if claws.size() > CLAW_MAX:
		claws.remove_at(0)
	return landed


# 球心到一条折线的最近距离
static func _dist_to_line(p: Vector2, pts: PackedVector2Array) -> float:
	var best := INF
	for i in range(pts.size() - 1):
		var c: Vector2 = Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1])
		var d: float = p.distance_to(c)
		if d < best:
			best = d
	return best


# ═══════════════════════════════════════════════════════════════
#  状态钩子：扑出去那一段是「无敌 + 推得动一切」
# ═══════════════════════════════════════════════════════════════
# 间隔只跟「总共哈了多少次」走，扑完不清零——越打越急
func cur_interval() -> float:
	return maxf(maxf(huff_interval_min, 0.05),
		maxf(huff_interval, 0.05) - maxf(huff_interval_step, 0.0) * float(huff_total))


func _nearest():
	if world == null:
		return null
	# 被海皇的戟钉住时：第一目标就是那把戟（优先索敌，见 ball_base.pin_foe）
	var pf = pin_foe()
	if pf != null:
		return pf
	var best = null
	var best_d: float = INF
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		var d: float = pos.distance_to(b.pos)
		if d < best_d:
			best_d = d
			best = b
	return best


func _clamp_in(ball, p: Vector2) -> Vector2:
	if world == null:
		return p
	var a: Rect2 = world.ARENA
	return Vector2(
		clampf(p.x, a.position.x + ball.radius, a.position.x + a.size.x - ball.radius),
		clampf(p.y, a.position.y + ball.radius, a.position.y + a.size.y - ball.radius))


func speed_now() -> float:
	if phase == Phase.RUSH:
		return maxf(rush_speed, 1.0)
	return travel_speed


# 扑出去的时候不减速：冰霜叠的减速层对这一段的位移无效
func speed_cut() -> float:
	if phase == Phase.RUSH:
		return 0.0
	return super.speed_cut()


func stays_still() -> bool:
	# 禁锢压在冲刺上面：扑到一半被定住，也得老老实实停住
	if stun_t > 0.0:
		return true
	if phase == Phase.RUSH:
		return false
	return super.stays_still()


# 扑出去那一段冻不住：扑之前身上带的冰照样走倒计时，就是停不下它
func frozen_now() -> bool:
	if phase == Phase.RUSH:
		return false
	return super.frozen_now()


func immune_now() -> bool:
	if phase == Phase.RUSH:
		return true
	return super.immune_now()


# 让 main.gd 的碰撞解算把自己当唯一的锚点：只推别人，谁也推不动它
func is_anchor() -> bool:
	return phase == Phase.RUSH


# 外形是猫头，不是圆球：main 不画实心圆了，由下面的 draw_extra 自己贴图。
# 碰撞体积照旧是 radius 那个圆，一点没变
func has_custom_body() -> bool:
	return true


func add_slow(cut: float, dur: float, max_stack: int, src = null, rate := 0.0) -> int:
	if phase == Phase.RUSH:
		return 0
	return super.add_slow(cut, dur, max_stack, src, rate)


func add_freeze(dur: float) -> void:
	if phase == Phase.RUSH:
		return
	super.add_freeze(dur)


# 被压制时收招：扑到一半的当场收（和 apply_stun 里那句同一口径），
# 哈气的节拍重新排 —— 不能「钉住 3 秒，解封那一刻正好攒满」
func interrupt_skill() -> void:
	if phase == Phase.RUSH:
		_finish_rush(false)
	# ⚠ huff_t 不重置（用户 2026-12-03）：封技只冻住读秒，解封接着读


func apply_stun(dur: float, dir: Vector2) -> void:
	# 禁锢优先于冲刺：扑到一半被定住，当场把这一爪在原地挥出去、立刻收招。
	# 之后再还给它一次「补扑」是不存在的——定住就是这一扑的终点。
	# 伤害、减速、冰冻那三样还是冲刺期免掉，只有禁锢压得住它
	if phase == Phase.RUSH:
		_finish_rush(false)
	super.apply_stun(dur, dir)


# ═══════════════════════════════════════════════════════════════
#  特效
# ═══════════════════════════════════════════════════════════════
func _push_trail() -> void:
	if not trail.is_empty():
		var lastp: Vector2 = trail[trail.size() - 1]["p"]
		if pos.distance_to(lastp) < maxf(radius * 0.12, 3.0):
			return
	trail.append({"p": pos, "a": 1.0})
	if trail.size() > TRAIL_MAX:
		trail.remove_at(0)


func _fade(dt: float) -> void:
	var keep: Array = []

	keep = []
	for tr in trail:
		tr["a"] -= dt / TRAIL_LIFE
		if tr["a"] > 0.0:
			keep.append(tr)
	trail = keep

	keep = []
	for pf in puffs:
		pf["t"] += dt
		if pf["t"] < PUFF_LIFE:
			keep.append(pf)
	puffs = keep

	keep = []
	for cw in claws:
		cw["t"] += dt
		if cw["t"] < CLAW_LIFE:
			keep.append(cw)
	claws = keep

	keep = []
	for cr in crashes:
		cr["t"] += dt
		if cr["t"] < CRASH_LIFE:
			keep.append(cr)
	crashes = keep


static var STAR8 := PackedVector2Array([
	Vector2(0.0, -1.0), Vector2(0.30, -0.30), Vector2(1.0, 0.0), Vector2(0.30, 0.30),
	Vector2(0.0, 1.0), Vector2(-0.30, 0.30), Vector2(-1.0, 0.0), Vector2(-0.30, -0.30)])

var _sbuf := PackedVector2Array()   # 画星星的复用缓冲


# 三次贝塞尔取点
static func _bez3(p0: Vector2, c1: Vector2, c2: Vector2, p3: Vector2, t: float) -> Vector2:
	var u := 1.0 - t
	return (p0 * (u * u * u) + c1 * (3.0 * u * u * t)
		+ c2 * (3.0 * u * t * t) + p3 * (t * t * t))


# 六道爪痕的几何：三个错位 × 两个斜向。绘制和判定共用这一份，别各写一遍。
# 返回 [{side: +1/-1, pts: 折线}]，side 相同的三道属于同一下
func _claw_shape(o: Vector2, dir: Vector2, w: float, grow: float) -> Array:
	var ww: float = w * grow
	var h: float = ww * 0.62
	var gap: float = radius * maxf(claw_line_gap, 0.02)
	var out: Array = []
	for side in [1.0, -1.0]:
		for i in range(CLAW_LINES):
			# 三道爪沿朝向方向错开排，不是叠在同一条线上
			var off: float = (float(i) - (CLAW_LINES - 1) * 0.5) * gap
			out.append({"side": side, "pts": _claw_pts(o, dir, ww, h, side, off)})
	return out


# 一道爪痕：从一侧跨过猫身到另一侧，控制点取成中心对称，曲线才会从身上穿过去
# side = +1 / -1 是两个斜向；off 让这道爪沿朝向方向错开
func _claw_pts(o: Vector2, dir: Vector2, w: float, h: float, side: float, off: float) -> PackedVector2Array:
	var perp := Vector2(-dir.y, dir.x)
	# 这一笔的两端
	var a := Vector2(side * w, h)
	var b := Vector2(-side * w, -h)
	# 垂直于这一笔的方向。乘 -side 是让两笔都朝「扑出去的正前方」拱：
	# 爪子是往前挥的，弧也得往前包；朝外张的话正中那个人反而落在两道弧的空当里
	var nrm := Vector2(-(b - a).y, (b - a).x).normalized() * -side
	# 弓起来：两个控制点一块往外顶，线才是甩出去的一道弧，不是直勾勾一条
	var bow: float = (w + h) * claw_curve
	var c1: Vector2 = a.lerp(b, 0.25) + nrm * bow
	var c2: Vector2 = a.lerp(b, 0.75) + nrm * bow
	var pts := PackedVector2Array()
	for i in range(CLAW_SEG + 1):
		var q: Vector2 = _bez3(a, c1, c2, b, float(i) / float(CLAW_SEG))
		pts.append(o + perp * q.x + dir * (q.y + off))
	return pts


func draw_extra(ci, _font) -> void:
	var r := radius
	var perp := Vector2(-face.y, face.x)

	# 扑击残影
	for i in range(1, trail.size()):
		var a: float = trail[i]["a"]
		var k: float = float(i) / float(trail.size())
		ci.draw_circle(trail[i]["p"], r * (0.35 + 0.55 * k), Color(0.85, 0.58, 0.32, 0.20 * a))

	if phase == Phase.RUSH:
		# 冲刺线：朝扑击方向甩几道速度线
		for s in [-1, 0, 1]:
			var base: Vector2 = pos + perp * (float(s) * r * 0.55)
			ci.draw_line(base - face * r * 0.6, base - face * r * 2.1,
				Color(1.0, 0.88, 0.70, 0.45), 3.0)

	# 猫脸：平常一张、哈气扑击换张牙那张。两张都画，靠 mood 交叉淡入淡出，
	# 这样切换是「化」过去的，不是啪一下换脸
	if calm_tex != null or angry_tex != null:
		_blit_face(ci, calm_tex, 1.0 - mood)
		_blit_face(ci, angry_tex, mood)
		# 受击：把同一张脸再叠一遍，整张变亮。不用画白圆——
		# 画白圆的话猫头轮廓之外会多出一圈白，一眼就露馅
		if flash > 0.02:
			_blit_face(ci, calm_tex, (1.0 - mood) * flash * 0.75)
			_blit_face(ci, angry_tex, mood * flash * 0.75)
	else:
		# 贴图没加载上（资源丢了 / 导出漏打包）：退回画一对眼睛，别变成个空壳
		for e2 in [-1, 1]:
			var s2: float = float(e2)
			var ep := pos + face * (r * 0.42) + perp * (s2 * r * 0.30)
			ci.draw_circle(ep, r * 0.11, Color("#2b1b10"))

	# 哈气：从嘴前喷出去的一团锥形雾
	for pf in puffs:
		var t: float = clampf(pf["t"] / PUFF_LIFE, 0.0, 1.0)
		var fade := 1.0 - t
		var len: float = huff_range * (0.22 + 0.78 * t)
		var half: float = clampf(huff_deg, 5.0, 350.0) * 0.5 * PI / 180.0
		var a0: float = pf["dir"].angle()
		var pts := PackedVector2Array([pf["o"] + pf["dir"] * (r * 0.62)])
		for i in range(PUFF_SEG + 1):
			var ang: float = a0 - half + (2.0 * half) * (float(i) / float(PUFF_SEG))
			pts.append(pf["o"] + Vector2.RIGHT.rotated(ang) * (len + r * 0.62))
		ci.draw_colored_polygon(pts, Color(0.93, 0.90, 0.85, 0.13 * fade))
		ci.draw_polyline(pts, Color(0.99, 0.97, 0.93, 0.32 * fade), 2.0, false)

	# 爪击：左右各三道爪痕，交叉成一个大 X
	for cw in claws:
		var ct: float = clampf(cw["t"] / CLAW_LIFE, 0.0, 1.0)
		var cfade := 1.0 - ct
		# 刚出手那一下弹得开一点，然后定住慢慢淡掉
		var grow := 0.86 + 0.14 * minf(ct * 3.0, 1.0)
		for ln in _claw_shape(cw["o"], cw["dir"], radius * maxf(claw_reach, 0.1), grow):
			var pts: PackedVector2Array = ln["pts"]
			# 三层：外发光 / 主色 / 高光。每一层都是起笔粗、收笔细
			_taper(ci, pts, Color(1.0, 0.59, 0.24, 0.16 * cfade), Color(1.0, 0.42, 0.16, 0.05 * cfade),
				20.0 * cfade + 4.0, 9.0 * cfade + 2.0)
			_taper(ci, pts, Color(0.94, 0.63, 0.25, 0.85 * cfade), Color(0.86, 0.50, 0.19, 0.40 * cfade),
				8.5 * cfade + 2.0, 2.8 * cfade + 1.0)
			_taper(ci, pts, Color(1.0, 0.96, 0.84, 0.92 * cfade), Color(1.0, 0.88, 0.66, 0.28 * cfade),
				3.4, 1.1)

	# 撞墙：蹭下来的一团土，朝「撞点的反方向」扬出去
	for cr in crashes:
		var crt: float = clampf(cr["t"] / CRASH_LIFE, 0.0, 1.0)
		var crf := 1.0 - crt
		var rr: float = radius * (0.34 + 0.52 * crt)
		var c2: Vector2 = cr["o"] + cr["dir"] * (radius * 0.25 + radius * 0.70 * crt)
		ci.draw_circle(c2, rr, Color(0.72, 0.66, 0.57, 0.26 * crf))
		ci.draw_circle(c2, rr * 0.52, Color(0.88, 0.83, 0.74, 0.22 * crf))

	# 撞晕了：头顶转几颗星星。
	# ⚠ 这几颗必须画：看见一只猫贴在墙边定住不动，玩家只会以为它又卡了
	if stun_t > 0.0 and rush_stun > 0.0:
		_draw_stars(ci, maxf(rush_stun, 0.01) - stun_t)


# 三颗星星绕头顶慢慢转，转到后面那颗小一点、淡一点
func _draw_stars(ci, up: float) -> void:
	for i in 3:
		var a: float = up * 3.2 + TAU * float(i) / 3.0
		var s: float = 0.5 + 0.5 * sin(a)
		var c: Vector2 = pos + Vector2(cos(a) * radius * 0.66,
			-radius * 0.92 + sin(a) * radius * 0.16)
		_star(ci, c, radius * (0.10 + 0.055 * s), Color(1.0, 0.90, 0.42, 0.45 + 0.50 * s))


func _star(ci, c: Vector2, r: float, col: Color) -> void:
	if _sbuf.size() != 8:
		_sbuf.resize(8)
	for i in 8:
		var u: Vector2 = STAR8[i]
		_sbuf[i] = Vector2(c.x + u.x * r, c.y + u.y * r)
	ci.draw_colored_polygon(_sbuf, col)


# 按贴图自己的宽高比铺开：高度定死，宽度跟着原图走。
# 硬塞进正方形的话就又是一张圆形贴纸，猫头那个宽扁的形状白瞎了
func _blit_face(ci, tex: Texture2D, a: float) -> void:
	if tex == null or a <= 0.001:
		return
	var sz: Vector2 = tex.get_size()
	if sz.y <= 0.0:
		return
	var hh: float = radius * 2.0 * face_scale
	var sc: float = hh / sz.y
	var ww: float = sz.x * sc
	ci.draw_texture_rect(tex, Rect2(pos - Vector2(ww, hh) * 0.5, Vector2(ww, hh)),
		false, Color(1.0, 1.0, 1.0, clampf(a, 0.0, 1.0)))


# 从起笔到收笔逐渐变细：整条一样粗的话，看着像印刷的线，不像爪子刷出来的
func _taper(ci, pts: PackedVector2Array, col0: Color, col1: Color, w0: float, w1: float) -> void:
	var seg: int = pts.size() - 1
	if seg < 1:
		return
	var chunks := 6
	var per: int = int(ceil(float(seg) / float(chunks)))
	for c in range(chunks):
		var s: int = c * per
		var e: int = mini(seg, s + per)
		if e <= s:
			continue
		var piece := pts.slice(s, e + 1)
		if piece.size() < 2:
			continue
		var k: float = float(c) / float(chunks - 1)
		ci.draw_polyline(piece, col0.lerp(col1, k), lerpf(w0, w1, k), true)


# ═══════════════════════════════════════════════════════════════
#  面板 / 图鉴
# ═══════════════════════════════════════════════════════════════
func phase_text() -> String:
	if stun_t > 0.0 and rush_stun > 0.0:
		return "撞墙晕了 %.1fs" % maxf(stun_t, 0.0)
	if phase == Phase.RUSH:
		return "扑击中 · 速度 %d" % int(round(rush_speed))
	var one: float = claw_damage + claw_gain * float(huff_hits)
	return "哈气 %.1fs（%d/%d）· 一下 %.1f / 两下 %.1f · 哈中 %d 人" % [
		maxf(huff_t, 0.0), huff_count, int(round(rush_at)), one, one * 2.0, huff_hits,
	]


func codex_intro() -> String:
	return "一只上了年纪的猫，脾气不好。它不跟你硬碰，就那么不紧不慢地冲你哈气——哈你一身，把你熏得连连后退。等你被它哈够了三回，它才懒洋洋地扑过来，落地点上左右开弓，六道爪痕斜斜地交叉成一个大 X，然后就地一趴，不走了。"


func codex_points() -> Array:
	return [
		"每隔 3 秒朝锁定的人哈一口气（锥形，锥口 60 度，长 320）",
		"被哈到的人会被震慑着推开 90 距离，退开的方向是「离猫远点」",
		"哈气间隔一次比一次短，越拖它越急；推不动的（钢卷、被钉住的）不会被推开，但照样算哈中",
		"哈满 3 次发动扑击：直线扑向锁定目标当时的位置，速度 2000，全程无敌、撞开一切",
		"扑到点上左斜三道、右斜三道，六道爪痕交叉成一个大 X",
		"左斜一下 3 点、右斜一下 3 点；同一只球被两道交叉一起挠中就是双倍 6 点",
		"这一轮每哈到一个人，爪子伤害再加 0.5，双倍也跟着翻上去",
		"打完就赖在目标点不走了，重新攒哈气",
		"扑击途中不吃伤害、不吃减速、不吃冰冻；禁锢压得住它——定住就是这一扑的终点，解禁也不会补",
		"扑歪撞到墙上：当场拽停、晕 1 秒（0 = 撞了不停），醒过来从头攒哈气；这一下不结算爪伤，它扑空了",
	]
