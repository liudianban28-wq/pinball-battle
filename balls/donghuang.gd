extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  东皇球
#
#  · 本体周围【逆时针】转着 3 颗小球（纯属自己的部件，不进 world.balls）
#  · 小球是「穿透」的：不参与物理碰撞，直接穿敌人过去；
#    碰到敌人 → 给对方伤害 + 给自己回血（同一颗小球对同一个敌人有挨打间隔）
#  · 血越少回得越多：满血 1 倍 → 空了 (1 + orb_heal_low) 倍（线性）
#  · 累计回血每满 ult_heal_need（默认 50）就攒好一发「压制」
#  · 攒好之后【下一次撞到敌人】不平普通碰撞结算，改成两个人一起钉在地上
#    ult_duration 秒：自己转速翻上去（ult_spin_mult），
#    这段时间自己挨的伤害【一比一】原样压到对方身上
#
#  伤害同步走的是基类新钩子 on_damage_taken()（main.damage 扣完血回调）
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

const G_ORB := "小球"
const G_ULT := "压制（大招）"

# ── 小球（可调）
var orb_count := 3.0           # 转几颗
var orbit_radii := 1.75        # 轨道半径 = 自身半径 × 这个
var orbit_turns := 0.85        # 每秒转几圈（逆时针）
var orb_radius_k := 0.24       # 小球半径 = 自身半径 × 这个
var orb_damage := 4.0          # 撞一下对方掉多少血
var orb_heal := 2.0            # 撞一下回多少血（满血时的基准）
var orb_heal_low := 2.0        # 血越少回得越多：濒死时 = 基准 ×(1+这个)
var orb_hit_cd := 0.55         # 同一颗小球对同一个敌人多久能再打一次

# ── 压制（大招，可调）
var ult_heal_need := 50.0      # 累计回多少血攒一发（0 = 关掉这个机制）
var ult_duration := 3.0        # 压制持续几秒
var ult_spin_mult := 2.4       # 压制期间转速倍数
var ult_shake := 14.0          # 锁住那一下震屏（像素，0 = 不震）

# ── 压制法阵外观（可调，2026-11-07 用户要「能自己调」）
var sigil_self_k := 1.85       # 自己法阵外半径 = 自身半径 × 这个
var sigil_foe_k := 1.75        # 对手法阵外半径 = 对方半径 × 这个
var sigil_lift_k := 1.00       # 升降高度 = 球半径 × 这个（1.0 = 脚底到头顶）

# ── 运行时状态
var _phase := 0.0              # 轨道相位（弧度，递减 = 逆时针）
var _heal_charge := 0.0        # 这一发已经攒了多少回血
var _ult_armed := false        # 攒好了，等下一次撞人
var _arm_flash := 0.0          # 刚攒好那一下闪一下
var _pin = null                # 正被压制的敌人
var _pin_t := 0.0              # 压制还剩几秒
var _pin_flash := 0.0          # 压制演出走了多久（秒），驱动锁环转速/脉冲
var _pin_hit := 0.0            # 刚转过去一刀时的白闪（1 → 0）
var _mirror_acc := 0.0         # 这次压制一共转过去多少伤害（只做展示）
var _mirror_busy := false      # 防回环：两个东皇互相压制时别无限对轰
var _orb_cd: Dictionary = {}   # "小球下标|敌人id" -> 还剩几秒


func _init() -> void:
	display_name = "东皇球"
	color = Color("#6f4bd8")
	radius = 78.0
	hp = 120.0
	max_hp = 120.0
	mass = 36.0
	travel_speed = 340.0
	contact_damage = 2.0


func on_spawn() -> void:
	_phase = 0.0
	_heal_charge = 0.0
	_ult_armed = false
	_arm_flash = 0.0
	_orb_cd.clear()
	_mirror_acc = 0.0
	_end_pin()


func on_battle_reset() -> void:
	on_spawn()


# ═══════════════════════════════════════════════════════════════
#  参数页
# ═══════════════════════════════════════════════════════════════

func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "orb_count", "label": "转几颗小球", "type": "num", "min": 1.0, "max": 8.0, "step": 1.0, "group": G_ORB},
		{"key": "orbit_radii", "label": "轨道半径（自身半径的倍数）", "type": "num", "min": 0.60, "max": 8.00, "step": 0.05, "group": G_ORB},
		{"key": "orbit_turns", "label": "每秒转几圈（逆时针）", "type": "num", "min": 0.0, "max": 6.0, "step": 0.05, "group": G_ORB},
		{"key": "orb_radius_k", "label": "小球半径（自身半径的倍数）", "type": "num", "min": 0.06, "max": 1.00, "step": 0.01, "group": G_ORB},
		{"key": "orb_damage", "label": "撞一下对方掉多少血", "type": "num", "min": 0.0, "max": 100.0, "step": 0.5, "group": G_ORB},
		{"key": "orb_heal", "label": "撞一下回多少血（满血时的基准）", "type": "num", "min": 0.0, "max": 100.0, "step": 0.5, "group": G_ORB},
		{"key": "orb_heal_low", "label": "血越少回越多 · 濒死时多加几倍（0 = 不看血量）", "type": "num", "min": 0.0, "max": 10.0, "step": 0.1, "group": G_ORB},
		{"key": "orb_hit_cd", "label": "同一颗小球对同一个敌人隔几秒再打", "type": "num", "min": 0.05, "max": 5.00, "step": 0.05, "group": G_ORB},

		{"key": "ult_heal_need", "label": "★ 累计回多少血攒一发压制（0 = 关掉）", "type": "num", "min": 0.0, "max": 999.0, "step": 5.0, "group": G_ULT},
		{"key": "ult_duration", "label": "★ 压制持续几秒", "type": "num", "min": 0.2, "max": 20.0, "step": 0.1, "group": G_ULT},
		{"key": "ult_spin_mult", "label": "★ 压制期间转速倍数", "type": "num", "min": 1.0, "max": 10.0, "step": 0.1, "group": G_ULT},
		{"key": "ult_shake", "label": "★ 锁住那一下的屏幕震动（像素，0 = 不震）", "type": "num", "min": 0.0, "max": 60.0, "step": 1.0, "group": G_ULT},
		{"key": "sigil_self_k", "label": "★ 法阵大小 · 自己（自身半径的倍数）", "type": "num", "min": 0.80, "max": 4.00, "step": 0.05, "group": G_ULT},
		{"key": "sigil_foe_k", "label": "★ 法阵大小 · 对手（对方半径的倍数）", "type": "num", "min": 0.80, "max": 4.00, "step": 0.05, "group": G_ULT},
		{"key": "sigil_lift_k", "label": "★ 升降高度（球半径的倍数，1 = 脚底到头顶）", "type": "num", "min": 0.00, "max": 3.00, "step": 0.05, "group": G_ULT},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  小球几何
# ═══════════════════════════════════════════════════════════════

func orb_count_i() -> int:
	return clampi(int(round(orb_count)), 1, 8)


func orbit_radius() -> float:
	return radius * maxf(orbit_radii, 0.05)


func orb_radius() -> float:
	return maxf(radius * maxf(orb_radius_k, 0.02), 4.0)


# 第 i 颗小球的当前角度。⚠ 屏幕坐标 y 朝下，所以【角度递减 = 逆时针】
func orb_angle(i: int) -> float:
	return _phase - TAU * float(i) / float(orb_count_i())


func orb_pos(i: int) -> Vector2:
	var a := orb_angle(i)
	return pos + Vector2(cos(a), sin(a)) * orbit_radius()


# 压制期间转得更快
func ult_spin_mult_now() -> float:
	return maxf(ult_spin_mult, 0.0) if _pin != null else 1.0


# ═══════════════════════════════════════════════════════════════
#  每帧
# ═══════════════════════════════════════════════════════════════

func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		_end_pin()
		return

	_arm_flash = maxf(0.0, _arm_flash - dt * 1.6)
	_pin_flash += dt
	_pin_hit = maxf(0.0, _pin_hit - dt * 3.2)

	# 被压制：自己手上的压制、三个小球一起停（两颗东皇互相压着时才走到这里）
	if skill_blocked():
		return
	if captured_by != null:
		# 被卷：已经压住人的定身照常维持；小球不再绕身扫人（贴身常驻攻击停手）
		_tick_pin(dt)
		return

	# 轨道自转：动作频率跟着减速走（被冰霜叠层就转得慢），压制期间额外加速
	_phase = fposmod(
		_phase - dt * TAU * maxf(orbit_turns, 0.0) * rate_mult() * ult_spin_mult_now(), TAU)

	_tick_pin(dt)
	_tick_orbs(dt)


# ── 小球：扫敌人 → 伤害 + 回血 ────────────────────────────────
func _tick_orbs(dt: float) -> void:
	# 挨打间隔倒计时（key 是临时的，直接重建更省事）
	if not _orb_cd.is_empty():
		for k in _orb_cd.keys():
			var left: float = float(_orb_cd[k]) - dt
			if left <= 0.0:
				_orb_cd.erase(k)
			else:
				_orb_cd[k] = left

	if world == null:
		return
	# ⚠ 用 foe_pool() 而不是 world.balls：
	#   ① 它本来就是 world.balls（毛猴这类附属实体也扫得到，这一点没变）
	#   ② 东皇被海皇钉住时，池子里【多出那把戟】——
	#      用户 2026-11-25：「东皇球的小球打不到三叉戟？」，
	#      小球是绕着本体转的接触型攻击，看不见假目标就等于全打空
	var balls: Array = foe_pool()
	if balls == null:
		return

	var orr := orb_radius()
	var n := orb_count_i()
	for other in balls:
		if other == null or other == self or other.is_gone():
			continue
		if is_ally(other):
			continue
		var touch: float = orr + other.hit_radius()
		var touch2: float = touch * touch
		for i in n:
			var p := orb_pos(i)
			if p.distance_squared_to(other.pos) > touch2:
				continue
			var key := "%d|%d" % [i, other.get_instance_id()]
			if _orb_cd.has(key):
				continue
			_orb_cd[key] = maxf(orb_hit_cd, 0.05)
			_orb_hit(other)


# 一颗小球撞到人：结算伤害 + 回血（回多少看当前血量）
#   ⚠ 命中/发动【一起记】：小球是贴着磨的接触型攻击，每一次「扫到」就是一次发动，
#     记了命中就必须记一次发动，否则结算页的「命中数 ≤ 分母」直接破掉
#     （`仿真_结算` 专门盯着这条）
func _orb_hit(other) -> void:
	note_skill_cast()
	if orb_damage > 0.0 and world.damage(other, orb_damage, self):
		note_skill_hit()

	var got := heal(orb_heal_amount())
	if got > 0.0:
		_add_heal_charge(got)
		_float_heal(got)


# 这一次能回多少：满血 1 倍，血越少越高，见底时 (1 + orb_heal_low) 倍
func orb_heal_amount() -> float:
	var base := maxf(orb_heal, 0.0)
	if base <= 0.0:
		return 0.0
	var pct: float = 1.0
	if max_hp > 0.0:
		pct = clampf(hp / max_hp, 0.0, 1.0)
	return base * (1.0 + maxf(orb_heal_low, 0.0) * (1.0 - pct))


# 攒大招：每攒满 ult_heal_need 就「释放」一发（进入就绪状态，等下一次撞人）
#   ⚠ 只记【自己小球吸回来的血】—— 别的球（班尼那种奶）给东皇回的血不算，
#     因为这条路的入口只有 `_orb_hit` 一个，别的地方别去调它。
#   ⚠ 压制期间【不记】（用户 2026-11-07）：
#     那 3 秒里小球贴着脸狂吸，一边吸一边攒，等于大招自己养自己，永动机。
#   ⚠ 已经就绪时【憋着】，不叠层：多余的攒量卡在上限
func _add_heal_charge(got: float) -> void:
	if ult_heal_need <= 0.0:
		return
	if _pin != null:
		return                            # 压制期间回的血一律不记
	_heal_charge += maxf(got, 0.0)
	if _heal_charge < ult_heal_need:
		return
	if _ult_armed:
		_heal_charge = ult_heal_need
		return
	_heal_charge -= ult_heal_need
	_ult_armed = true
	_arm_flash = 1.0


# ── 压制：撞人那一下改成两个人一起钉住 ────────────────────────
func on_contact(other) -> void:
	# 攒好了 + 对方是活着的敌人 + 现在没在压制 → 这一下不按普通碰撞结算
	if _ult_armed and _pin == null and other != null and not other.is_gone() and not is_ally(other):
		_begin_pin(other)
		return
	super.on_contact(other)


func _begin_pin(other) -> void:
	_ult_armed = false
	_pin = other
	_pin_t = maxf(ult_duration, 0.1)
	_pin_flash = 0.0
	_pin_hit = 0.6            # 起手先亮一下，别一上来是暗的
	_mirror_acc = 0.0

	# 两个人一起定住：走基类的 apply_stun，时间到会自己沿原方向重新起步
	var n: Vector2 = other.pos - pos
	if n.length() < 0.001:
		n = Vector2.RIGHT
	n = n.normalized()
	apply_stun(_pin_t, vel.normalized() if vel.length() > 0.001 else -n)
	other.apply_stun(_pin_t, n)

	# 被压住的人技能当场收掉，且这 dur 秒里一个都放不出来。
	#   ⚠ 光 apply_stun 是没用的：stun 只把速度打成 0，各球的技能计时写的是
	#     dt * rate_mult()，而 rate_mult() 只看减速层 —— 实测就是「人被钉住，
	#     剑照样挥、炮照样轰」（用户 2026-11-07 点名要改）。所以必须走禁技这条线
	if other.has_method("silence"):
		other.silence(_pin_t)

	note_skill_cast()
	note_skill_hit()          # 压制是由碰撞触发的，必定成立
	if world != null and world.has_method("shake"):
		world.shake(maxf(ult_shake, 0.0), 0.28)


func _tick_pin(dt: float) -> void:
	if _pin == null:
		return
	if not is_instance_valid(_pin) or _pin.is_gone():
		_end_pin()
		return
	_pin_t -= dt
	if _pin_t <= 0.0:
		_end_pin()


func _end_pin() -> void:
	var tgt = _pin
	var early: bool = _pin_t > 0.05          # 还没走完就断了（自己死 / 对方死）
	_pin = null
	_pin_t = 0.0
	if not early:
		return                                # 正常到点：两边的 stun 本来也刚好走完
	# ⚠ 提前断掉时必须【两边都放人】，不然另一个会带着剩下的定身傻站着
	release_stun()
	if tgt != null and is_instance_valid(tgt) and not tgt.is_gone():
		if tgt.has_method("unsilence"):
			tgt.unsilence()
		if tgt.stun_t > 0.0:
			tgt.release_stun()


func is_pinning() -> bool:
	return _pin != null


# 被压制时收招（两颗东皇互压时才会走到）：手上的压制当场断，对方一起放掉。
#   ⚠ 这里【不能】调 _end_pin() —— 它的提前断分支会顺手 release_stun() 解掉
#     【自己】的禁锢，可这会儿自己正被别人压着，一解就跑起来了
func interrupt_skill() -> void:
	if _pin == null:
		return
	var tgt = _pin
	_pin = null
	_pin_t = 0.0
	if tgt != null and is_instance_valid(tgt) and not tgt.is_gone():
		if tgt.has_method("unsilence"):
			tgt.unsilence()
		if tgt.stun_t > 0.0:
			tgt.release_stun()


# ═══════════════════════════════════════════════════════════════
#  挨打 → 一比一转给被压制的人（main.damage 扣完血回调）
# ═══════════════════════════════════════════════════════════════

func on_damage_taken(amount: float, source) -> void:
	if _pin == null or amount <= 0.0 or world == null:
		return
	if _mirror_busy:
		return
	# 被压制的人自己打回来的不算（否则两个东皇互相压制会来回对轰）
	if source != null and source == _pin:
		return
	if not is_instance_valid(_pin) or _pin.is_gone():
		return

	_mirror_busy = true
	_mirror_acc += amount
	_pin_hit = 1.0                       # 每转过去一刀，锁环闪一下白
	world.damage(_pin, amount, self)
	_mirror_busy = false


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

# ── 法阵：一圈【环带】，中间空出来给球体蹲着
#   ⚠ 别画成实心圆盘 / 一整圈粗环：用户明确说过「不要那种一大圈」。
#     法阵要读得出「阵」—— 内外两条主线 + 24 根长短刻度 + 六芒星骨架
#     + 三段缺口弧 + 12 个符文点，全部跟着 rot 转，就是「原地转」。
#   ⚠ 参数 ri/ro 是环带内外半径；缩小时两边一起缩，别让 ro 掉到 ri 以下
#   lite = true 只画「环 + 刻度 + 缺口弧」，不画八边形 / 六芒星 / 符文点。
#   上升 / 下沉的残影层必须走 lite：好几层完整阵叠在一起，星线交叉成一团乱麻
#   （2026-11-07 出图确认），残影要「虚」主阵才立得住。
func _draw_sigil(ci, cc: Vector2, ri: float, ro: float, rot: float,
		main_col: Color, glow_col: Color, a: float, lite: bool = false) -> void:
	if a <= 0.004 or ro <= ri + 2.0:
		return
	var aa: float = clampf(a, 0.0, 1.0)

	# 外环 + 内环：阵的边界
	ci.draw_arc(cc, ro, 0.0, TAU, 64,
		Color(main_col.r, main_col.g, main_col.b, 0.85 * aa), 3.2)
	ci.draw_arc(cc, ri, 0.0, TAU, 64,
		Color(main_col.r, main_col.g, main_col.b, 0.50 * aa), 1.8)

	# 24 根刻度：长短交替，绕着转
	for k in 24:
		var at: float = rot + TAU * float(k) / 24.0
		var dv := Vector2(cos(at), sin(at))
		var long_t: bool = (k % 2) == 0
		var le: float = ro - (11.0 if long_t else 5.0)
		ci.draw_line(cc + dv * ri, cc + dv * le,
			Color(main_col.r, main_col.g, main_col.b, (0.72 if long_t else 0.40) * aa),
			2.6 if long_t else 1.4)

	# 六芒星骨架：两个反向三角形，顶点落在环带中线上
	var mid: float = (ri + ro) * 0.5
	for tri in (0 if lite else 2):
		var ba: float = -rot * 1.0 + PI * 0.5 * float(tri)
		var star_pts := PackedVector2Array()
		for k in 3:
			var av: float = ba + TAU * float(k) / 3.0
			star_pts.append(cc + Vector2(cos(av), sin(av)) * mid)
		star_pts.append(star_pts[0])
		ci.draw_polyline(star_pts,
			Color(glow_col.r, glow_col.g, glow_col.b, 0.50 * aa), 2.0)

	# 内接八边形：贴着里圈那一道，让阵中间也有骨头
	if not lite:
		var oct_r: float = lerpf(ri, ro, 0.32)
		var oct_pts := PackedVector2Array()
		for k in 9:
			var ao: float = rot * 0.6 + TAU * float(k) / 8.0
			oct_pts.append(cc + Vector2(cos(ao), sin(ao)) * oct_r)
		ci.draw_polyline(oct_pts,
			Color(main_col.r, main_col.g, main_col.b, 0.42 * aa), 1.5)

	# 四段缺口弧：反着转的一层，一眼看出「这东西在转」
	var r3: float = lerpf(ri, ro, 0.78)
	for k in 4:
		var a0: float = rot * 1.7 + TAU * float(k) / 4.0
		ci.draw_arc(cc, r3, a0, a0 + 0.68, 18,
			Color(glow_col.r, glow_col.g, glow_col.b, 0.92 * aa), 3.4)

	# 12 个符文点（贴外环内侧）
	for k in (0 if lite else 12):
		var ad: float = -rot * 0.7 + TAU * float(k) / 12.0
		ci.draw_circle(cc + Vector2(cos(ad), sin(ad)) * (ro - 2.0), 2.3,
			Color(glow_col.r, glow_col.g, glow_col.b, 0.72 * aa))


# ── 法阵尺寸：外半径 / 内半径（都从参数来）
#   ⚠ 内环必须离球一圈（≥ 1.10×半径），并且给外环留出 ≥6 的带宽，否则 `_draw_sigil` 直接不画
func _sigil_ro(base_r: float, k: float) -> float:
	return maxf(base_r * maxf(k, 0.0), base_r * 1.02)


func _sigil_ri(base_r: float, ro: float) -> float:
	var ri: float = ro * 0.62
	if ri < base_r * 1.10:
		ri = base_r * 1.10
	if ri > ro - 6.0:
		ri = ro - 6.0
	return ri


# ── 法阵的「地基」画在球体【下面】（main 里 draw_under 排在所有球体之前）
#   ⚠ 必须在 draw_under 画主阵：放到 draw_extra 就是画在球体之后，
#     脚下一圈环会直接糊在球身上（2026-11-07 出图确认，像球身上的一道箍）
#   ⚠ 压制期间两个人的地基都由【自己】这一份画 —— 对手是别的球脚本，不会替我们画阵
func draw_under(ci, _font) -> void:
	if not alive or _pin == null or not is_instance_valid(_pin):
		return
	var r: float = radius
	var hot: float = clampf(_pin_hit, 0.0, 1.0)
	var gold_m := Color(0.88, 0.79, 0.58)
	var gold_g := Color(0.97, 0.95, 0.88)
	var cold_m := Color(0.56, 0.62, 0.82)
	var cold_g := Color(0.90, 0.93, 1.00)

	# 自己：脚下
	var s_ro: float = _sigil_ro(r, sigil_self_k)
	var s_ri: float = _sigil_ri(r, s_ro)
	_draw_sigil(ci, pos + Vector2(0.0, r * 0.62), s_ri, s_ro,
		_pin_flash * 1.9, gold_m, gold_g, 0.90 + 0.10 * hot)

	# 对手：脚下（反向转、灰蓝）
	var fr: float = _pin.radius
	var t_ro: float = _sigil_ro(fr, sigil_foe_k)
	var t_ri: float = _sigil_ri(fr, t_ro)
	_draw_sigil(ci, _pin.pos + Vector2(0.0, fr * 0.62), t_ri, t_ro,
		-_pin_flash * 1.6, cold_m, cold_g, 0.82 + 0.12 * hot)


func draw_extra(ci, _font) -> void:
	var r: float = radius
	var violet := Color(0.46, 0.30, 0.86)
	var gold := Color(0.98, 0.82, 0.42)
	var pinned := _pin != null

	# ① 轨道环：平时很淡，压制时亮一档
	var orb_r := orbit_radius()
	ci.draw_arc(pos, orb_r, 0.0, TAU, 72,
		Color(violet.r, violet.g, violet.b, 0.20 if pinned else 0.10), 1.6)
	# ⚠ 压制时【不要】再给轨道环加一层金圈：这时脚下已经有整座法阵，
	#   多一道同心的金环只会和法阵糊成一片（2026-11-07 出图确认）


	# ② 三颗小球 = 三颗【黑洞】（2026-11-07 用户：「小球颜色改掉，变成有黑洞纹理的球」）
	#   ⚠ 不能画成实心黑圆：场地本身就是深色，一颗纯黑球会直接"消失"。
	#     黑洞的轮廓靠三样东西撑起来：冷紫外晕 + 吸积盘亮弧 + 光子环细白边，
	#     中间的纯黑才读得出是「洞」。
	#   ⚠ 拖尾也从金色改成冷紫：金色拖尾配黑球像"掉金粉"，不像被吸进去的物质
	var br := orb_radius()
	var n_tr: int = 6 if pinned else 3
	for i in orb_count_i():
		var a := orb_angle(i)
		if pinned:
			# 沿轨道拉一道冷紫弧痕（角度递减方向 = 后面）
			for k in 7:
				var u4: float = float(k) / 6.0
				var span0: float = 0.05 + 0.075 * float(k)
				ci.draw_arc(pos, orb_r, a + 0.02, a + span0 + 0.02, 10,
					Color(0.62, 0.54, 1.0, 0.30 * (1.0 - u4)), 5.2 - 3.6 * u4)
		for k in range(n_tr, 0, -1):
			var ga: float = a + 0.075 * float(k)          # 运动方向是角度递减，所以「后面」是更大的角
			var gp: Vector2 = pos + Vector2(cos(ga), sin(ga)) * orb_r
			var sc_t: float = 1.0 - 0.70 * float(k) / float(n_tr + 1)
			var al_t: float = (0.42 if pinned else 0.32) * (1.0 - float(k) / float(n_tr + 1))
			ci.draw_circle(gp, br * sc_t, Color(0.50, 0.40, 0.86, al_t))
		var p: Vector2 = pos + Vector2(cos(a), sin(a)) * orb_r

		# ① 外晕：把黑洞从深色场地里"托"出来
		ci.draw_circle(p, br * 1.90, Color(0.44, 0.36, 0.92, 0.16 if pinned else 0.12))
		# ② 吸积盘雾
		ci.draw_circle(p, br * 1.34, Color(0.17, 0.10, 0.30, 0.58))
		# ③ 吸积盘：两段反向的亮弧（跟着相位转，看得出在旋）
		var spin_a: float = -_phase * 2.4 + float(i) * 2.1
		for k in 2:
			var a0: float = spin_a + PI * float(k)
			ci.draw_arc(p, br * 1.38, a0, a0 + 1.75, 16,
				Color(0.72, 0.62, 1.0, 0.88), 2.8)
			ci.draw_arc(p, br * 1.38, a0 + 2.45, a0 + 3.30, 12,
				Color(1.0, 0.86, 0.62, 0.72), 2.2)
		# ④ 事件视界：纯黑（带一点冷调，纯黑在深色场地上会"挖洞"，正好）
		ci.draw_circle(p, br, Color(0.03, 0.02, 0.06))
		# ⑤ 光子环：极细的一圈冷白，黑洞的"边"
		ci.draw_arc(p, br * 1.04, 0.0, TAU, 28, Color(0.94, 0.96, 1.0, 0.92), 1.8)
		# ⑥ 被吸进去的一星亮斑（位置固定跟球走，别用随机，否则每帧闪）
		ci.draw_circle(p + Vector2(-br * 0.22, -br * 0.26), br * 0.16,
			Color(1.0, 0.94, 0.80, 0.75))

	# ③ 蓄能进度：绕本体一圈的弧，攒满就变成整流金（= 撞人就能压制）
	var need: float = maxf(ult_heal_need, 0.001)
	var t: float = clampf(_heal_charge / need, 0.0, 1.0)
	if _ult_armed:
		t = 1.0
	var ring_r: float = r + 17.0
	ci.draw_arc(pos, ring_r, 0.0, TAU, 56, Color(0, 0, 0, 0.34), 6.0)
	if t > 0.001:
		# ⚠ 蓄能弧别用紫色：本体就是紫的，同色系贴边等于看不见（小球栽过一次，这里又栽一次）
		var col: Color = gold if _ult_armed else Color(1.0, 0.90, 0.62, 0.95)
		ci.draw_arc(pos, ring_r, -PI * 0.5, -PI * 0.5 + TAU * t, 56, col, 5.0)
		ci.draw_arc(pos, ring_r, -PI * 0.5, -PI * 0.5 + TAU * t, 56,
			Color(1.0, 1.0, 1.0, 0.55 if not _ult_armed else 0.75), 1.8)
	if _ult_armed:
		var pulse: float = 0.5 + 0.5 * sin(_pin_flash * 6.0 + _arm_flash * 6.0)
		# 就绪 = 马上要锁人，给足存在感：一层金色底光 + 两圈呼吸环 + 两道对着转的扫光
		ci.draw_circle(pos, r + 26.0, Color(1.0, 0.84, 0.42, 0.06 + 0.06 * pulse))
		ci.draw_arc(pos, ring_r + 6.0, 0.0, TAU, 56,
			Color(gold.r, gold.g, gold.b, 0.22 + 0.38 * pulse), 4.4)
		ci.draw_arc(pos, ring_r + 14.0, 0.0, TAU, 56,
			Color(1.0, 0.94, 0.72, 0.10 + 0.22 * pulse), 2.0)
		var sw: float = _pin_flash * 2.8
		ci.draw_arc(pos, ring_r, sw, sw + 0.95, 24, Color(1.0, 0.97, 0.82, 0.95), 5.0)
		ci.draw_arc(pos, ring_r, sw + PI, sw + PI + 0.95, 24, Color(1.0, 0.97, 0.82, 0.95), 5.0)

	# ④ 压制中：两层演出
	#   地基（主阵，球体之下）在 draw_under 里画；
	#   这里画「浮在球体上面」的那层：从脚底升到头顶 / 从头顶压到脚底的残影 + 光粒。
	#   ⚠⚠ 升降【不许越出身体的上下沿】（用户 2026-11-07）：
	#     自己：脚底 (r×0.62) → 头顶 (-r×0.85)；对手：头顶 (-r×0.85) → 脚底 (r×0.62)。
	#     以前是 -3.2r / +3.0r，阵飞出身体之外好远，用户当场否掉
	#   ⚠ 配色一律降饱和（用户「颜色太艳了」）：象牙金 / 灰蓝，靠线条读形状，不靠亮度砸人
	if pinned and is_instance_valid(_pin):
		var tgt = _pin
		var dp: Vector2 = tgt.pos - pos
		var dl: float = dp.length()
		var hot: float = clampf(_pin_hit, 0.0, 1.0)      # 刚转过去一刀 → 全身亮一下
		var lift: float = maxf(sigil_lift_k, 0.0)        # 1.0 = 脚底 ↔ 头顶；0 = 不升降

		var gold_m := Color(0.88, 0.79, 0.58)
		var gold_g := Color(0.97, 0.95, 0.88)
		var cold_m := Color(0.56, 0.62, 0.82)
		var cold_g := Color(0.90, 0.93, 1.00)

		# ── 自己：残影从【脚底】一路升到【头顶】
		var s_ro: float = _sigil_ro(r, sigil_self_k)
		var s_ri: float = _sigil_ri(r, s_ro)
		var s_bot: float = r * 0.62
		var s_top: float = -r * 0.85 * lift
		for k in 3:
			var ur: float = fposmod(_pin_flash * 1.10 + float(k) / 3.0, 1.0)
			var yy: float = lerpf(s_bot, s_top, ur)
			var fa_r: float = pow(1.0 - ur, 0.80)
			var sc_r: float = 1.0 - 0.10 * ur
			_draw_sigil(ci, pos + Vector2(0.0, yy), s_ri * sc_r, s_ro * sc_r,
				_pin_flash * 2.7 + float(k) * 1.4, gold_m, gold_g, 0.50 * fa_r, true)
		# 沿阵边往上抽的光粒：从脚底走到头顶 = 「升」
		for k in 9:
			var ap: float = TAU * float(k) / 9.0 + _pin_flash * 0.6
			var pu: float = fposmod(_pin_flash * 1.45 + float(k) * 0.37, 1.0)
			var pp: Vector2 = pos + Vector2(cos(ap) * s_ro * 0.86, lerpf(s_bot, s_top, pu))
			ci.draw_circle(pp, 3.0 * (1.0 - pu) + 1.0,
				Color(gold_g.r, gold_g.g, 0.82, 0.58 * (1.0 - pu)))

		# ── 对手：残影从【头顶】一路压到【脚底】
		var fr: float = tgt.radius
		var t_ro: float = _sigil_ro(fr, sigil_foe_k)
		var t_ri: float = _sigil_ri(fr, t_ro)
		var t_bot: float = fr * 0.62
		var t_top: float = -fr * 0.85 * lift
		for k in 3:
			var ud: float = fposmod(_pin_flash * 1.00 + float(k) / 3.0, 1.0)
			var yy2: float = lerpf(t_top, t_bot, ud)
			var fa_d: float = pow(1.0 - ud, 0.85)
			var sc_d: float = 1.0 - 0.10 * ud
			_draw_sigil(ci, tgt.pos + Vector2(0.0, yy2), t_ri * sc_d, t_ro * sc_d,
				-_pin_flash * 2.2 + float(k) * 2.0, cold_m, cold_g, 0.46 * fa_d, true)
		# 沿阵边往下掉的光粒：从头顶掉到脚底 = 「被按下去」
		for k in 9:
			var ad2: float = TAU * float(k) / 9.0 - _pin_flash * 0.45
			var pd2: float = fposmod(_pin_flash * 1.30 + float(k) * 0.41, 1.0)
			var p2: Vector2 = tgt.pos + Vector2(cos(ad2) * t_ro * 0.86, lerpf(t_top, t_bot, pd2))
			ci.draw_circle(p2, 2.8 * (1.0 - pd2) + 1.0,
				Color(cold_g.r, cold_g.g, cold_g.b, 0.52 * (1.0 - pd2)))

		# ── 起手：两座法阵同时往外炸一圈（0.40 秒就收）
		if _pin_flash < 0.40:
			var u0: float = _pin_flash / 0.40
			for k in 2:
				var uu: float = clampf(u0 - float(k) * 0.22, 0.0, 1.0)
				if uu <= 0.0:
					continue
				ci.draw_arc(pos + Vector2(0.0, r * 0.62), s_ro * (0.55 + 0.62 * uu),
					0.0, TAU, 64, Color(gold_g.r, gold_g.g, 0.80, 0.42 * (1.0 - uu)), 9.0 - 5.5 * uu)
				ci.draw_arc(tgt.pos + Vector2(0.0, fr * 0.62), t_ro * (0.55 + 0.62 * uu),
					0.0, TAU, 64, Color(cold_g.r, cold_g.g, cold_g.b, 0.36 * (1.0 - uu)), 8.0 - 5.0 * uu)

		# ── 两人之间：一根细金电弧（别加粗，粗了又变成"一坨光"）
		if dl > 1.0:
			var nrm: Vector2 = dp / dl
			var prp := Vector2(-nrm.y, nrm.x)
			var arc_pts := PackedVector2Array()
			var segs := 7
			for k in segs + 1:
				var u3: float = float(k) / float(segs)
				var jit: float = 0.0
				if k > 0 and k < segs:
					# ⚠ 画图里的抖动必须走 fx_randf_range：全局 randf_range 会被
					#   绘制次数（帧率）带偏，同种子就跑不出同一局了
					jit = fx_randf_range(-1.0, 1.0) * minf(9.0, dl * 0.22)
				arc_pts.append(pos + dp * u3 + prp * jit)
			ci.draw_polyline(arc_pts, Color(gold_g.r, gold_g.g, 0.82, 0.20 + 0.26 * hot), 2.4)
			ci.draw_polyline(arc_pts, Color(1.0, 1.0, 1.0, 0.16 + 0.34 * hot), 1.1)

		# ── 被压住的那一位：身上罩一层冷光（不画环，只压暗）
		ci.draw_circle(tgt.pos, tgt.radius + 3.0,
			Color(cold_m.r, cold_m.g, cold_m.b, 0.07 + 0.08 * hot))


func _float_heal(got: float) -> void:
	if world == null:
		return
	world.floats.append({
		"pos": pos + Vector2(randf_range(-40, 40), -radius - 10 + randf_range(-16, 16)),
		"text": "+" + world._fmt(got),
		"life": 0.9,
		"max": 0.9,
		"vx": randf_range(-60, 60),
		"rise": randf_range(50, 120),
		# ⚠ 字号必须走 world.float_size()：自己 randf_range 会凭空多出十几种字号，
		#   动态字体图集会被反复撑大重传（混战掉帧的主因）
		"size": world.float_size(0, 2),
		"col": Color(0.42, 0.95, 0.62),
	})


# 给侧边数据卡用的一句话状态
func phase_text() -> String:
	if _pin != null:
		return "压制中 · 剩 %.1f 秒" % maxf(_pin_t, 0.0)
	if _ult_armed:
		return "压制已就绪 · 撞人即锁"
	if ult_heal_need <= 0.0:
		return "无需蓄能"
	return "回血蓄能 %d / %d" % [int(round(_heal_charge)), int(round(ult_heal_need))]


func codex_intro() -> String:
	return "三颗小珠绕着它逆时针转圈，穿人而过，留下的血都回到它自己身上。它越虚，珠子吸得越凶；吸够了，它就把人拉住一起定住。"


func codex_points() -> Array:
	return [
		"三颗小球绕着本体逆时针转，可以穿人而过（不参与物理碰撞）",
		"小球碰到敌人：对方掉血、自己回血；同一颗小球对同一个人要隔一会儿才能再打",
		"血量越低回得越多——满血按基准，快死的时候按 (1 + 额外倍数) 倍回",
		"累计回血每满 50 点就攒好一发「压制」，攒好之后本体外面会套一圈金环",
		"攒好之后下一次撞到敌人，不按普通碰撞结算，改成两个人一起钉在原地 3 秒",
		"这 3 秒里自己转速翻倍，而且自己挨的每一点伤害都原样压到对方身上",
		"所以打压制的正确姿势是：先让它掉血攒能量，锁住之后集火它——伤害会转嫁给被它压住的人",
	]
