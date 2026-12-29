extends "res://ball_base.gd"

#  ═══════════════════════════════════════════════════════════════
#  芙芙球的水侍（召唤物）
#  不是球库里的一种球，只由 fufu.gd 生成，is_minion = true：
#  不进名单、不进存档、不算参赛者，但**是场上真的球**（能被打、有血、会撞人）
#
#  kind = 0  水弹侍：每隔一段时间打一轮 5 连水弹，攻速偏慢
#  kind = 1  链水侍：被一根链子拴在芙芙身上绕圈，质量大、血厚；
#                    掉出链长就被拽回来；阵亡后原地蓄力再炸一发
#  kind = 2  疗水侍：治疗水弹在芙芙和同伴之间弹射（同目标递减），
#                    发射的同时朝四周荡一圈水波
#
#  所有数值都从芙芙的参数里来（见 fufu.gd 的 param_defs），
#  改数值只在参数页改一处，三只一起变
# ═══════════════════════════════════════════════════════════════

const KIND_SHOT := 0
const KIND_CHAIN := 1
const KIND_HEAL := 2

const NAME_OF := ["水弹侍", "链水侍", "疗水侍"]

# 水弹的 8 帧序列图（_工具/做水弹贴图.py 生成，横向 8 帧 × 64 px）
const DROP := preload("res://balls/art/fufu/water_drop.png")
const DROP_N := 8
const DROP_PX := 64.0

# 链水侍「拉回轨道」的纠偏收敛速度（1/秒）。大了会抖，小了跟不上
const CHAIN_FIX_K := 8.0

# 水弹侍 / 疗水侍漂移时的纠偏收敛速度（1/秒）。它们不用跟得那么死，软一点
const DRIFT_FIX_K := 6.0

# ── 身份（fufu.gd 在生成时填）
var kind := KIND_SHOT
var slot := 0
var orbit_a := 0.0
var orbit_dir := 1.0

# ── 从芙芙抄过来的数值
var drift_r := 212.0           # 弹/疗绕着芙芙漂的半径
var drift_speed := 0.35        # 漂移角速度（弧度/秒）
var start_k := 0.5             # 起手空窗（倍技能间隔）

var shot_interval := 2.8
var shot_count := 5
var shot_delay := 0.18
var shot_damage := 6.0
var shot_speed := 820.0
var shot_range := 420.0
var shot_size := 7.0
var shot_spread := 0.0         # 散布角（度）
var shot_turn := 9.0           # 炮口转向速度（弧度/秒）
var shot_lead := 1.0           # 预判提前量（0 = 死瞄当前位置）
var shot_lock := true          # 一轮连发锁定同一目标
var _lock = null               # 本轮锁定的目标（shot_lock 用；死了/跑远了就换）
var no_target := false         # 上一帧全场都够不着（HUD 拿它写「无目标」）

var rope_len := 170.0
var orbit_speed := 1.1
var orbit_ratio := 0.80        # 想待的轨道半径占链长比例
var chain_reverse := false     # 反向环绕
var chain_follow := true       # 轨道跟着芙芙一起平移（关掉就退回「追着走」，会掉队）
var rope_sag_k := 1.0          # 链子下垂（纯视觉）
var guard_on := true           # 撞上来的敌人把它顶开（链水侍专用）
var guard_push := 0.85         # 顶开之后对方朝外飞的程度（0 不管 / 1 干脆）

var heal_interval := 4.5
var heal_amount := 8.0
var heal_bounces := 4
var heal_speed := 700.0
var heal_range := 300.0
var heal_decay := 0.55
var heal_self := true           # 能不能给自己回血（自己也算一个可奶目标）
var heal_team_first := true     # 队友优先于芙芙和召唤物
var heal_lock_global := true    # 开局锁队友是全场找（关掉就只在索敌范围内找）
var wave_on := true
var wave_damage := 9.0
var wave_radius := 175.0

# ── 运行时
var cool_t := 0.0          # 距离下一轮技能还有多久
var burst_left := 0        # 本轮还剩几发没打
var burst_t := 0.0         # 距离下一发还有多久
var aim_dir := Vector2.RIGHT
var muzzle := 0.0          # 枪口/施法闪烁剩余时间
var bolts: Array = []      # 水弹 {pos,dir,trav}
var orbs: Array = []       # 治疗弹 {pos,tgt,left,hits,age}
var splashes: Array = []   # 水弹命中的水花 {pos,t,dir,size}

var _ebuf := PackedVector2Array()

# 链水侍本帧的【世界速度大小】。speed_now() 要返回它，否则 main._hold_speed
# 会把速度重新锁成 travel_speed，「公转 + 芙芙速度」的加法立刻被抹平。
var _kin_speed := 0.0
var _kin_ready := false

# 被非自己人撞开之后的「先当普通球飞一会儿」倒计时（秒）。
# 用户 2026-11-14：「召唤物碰到其他球后会继续和球碰撞造成大量碰撞伤害，
# 而不是像正常球一样被弹开」「如果被撞开了就像正常球一样被弹开，然后再变向回来」。
# ⚠ 没有这个的话，碰撞一解算完，下一帧轨道代码立刻把速度又扳回「朝目标点」，
#   等于一直顶着别人磨，接触伤害一下接一下地刷
var knock_t := 0.0
const KNOCK_TIME := 0.35

# ── 防卡死：椭圆轨道 + 车道 + 借力反绕（用户 2026-11-16）
#  「三个球老是时不时就被互相卡住」「不要让这三个召唤物时不时的卡在一起抖来抖去」
#
#  病根有两层：
#    ① 轨道太【刚性】：被撞开之后纠偏下一帧又把它拉回同一条轨道 → 又撞上同一个
#       障碍 → 再被撞开…… 每帧一推一拉，就是「卡在一起抖来抖去」
#    ② 贴墙时把轨道点【钳回场内】：钳位会把一整段弧塌成同一个墙角点，目标点从此
#       不动，球被纠偏钉在那个点上来回颤（见 _fit_r_in_arena 上面那段）
#
#  三条解法：
#   ① 轨道被墙削到时【按角度压半径】→ 贴墙那一段自然变成椭圆，目标点继续沿墙走
#   ② 水弹 / 疗水侍各占一条【半径略有差别的同心圈】（车道），被撞就换一条，
#      三只不再挤在同一个圈上互相顶
#   ③ 链水侍的轨道被墙削掉两成以上、或速度真被墙切过，持续 0.25 秒 → 反向绕行
#      + 借力朝芙芙弹出去（用户要的「反弹成椭圆轨迹朝相反方向继续绕」）
var lane_step := 34.0          # 相邻车道的半径差（测试里设 0 = 关掉，用来做 A/B）
var stuck_limit := 0.25        # 贴墙超过这么久就算「卡住了」（设很大 = 关掉反绕）
var rev_cooldown := 1.2        # 两次反向之间至少隔这么久（防止每帧翻来翻去）
var wall_clip := 0.8           # 轨道半径被墙削到这个比例以下 = 「碰到墙壁」

var _lane := 0                 # 想待的车道（-1 / 0 / +1）
var _lane_cur := 0.0           # 平滑之后的车道偏移（× lane_step）
var _lane_cd := 0.0            # 换道冷却
var _rev_cd := 0.0             # 反绕冷却
var _stuck_t := 0.0            # 连续贴墙了多久
var _wall_press := false       # 上一帧 _apply_vel 有没有被墙切过速度


# 由 fufu.gd 在 new() 之后、spawn 之前调用
func setup_from(m) -> void:
	if m == null:
		return
	minion_master = m
	team = m.team
	color = m.color
	radius = maxf(6.0, float(m.servant_radius))
	travel_speed = maxf(40.0, float(m.servant_speed))
	mass = maxf(1.0, float(m.servant_mass))
	# ⚠ 只有链水侍有碰撞伤害（用户 2026-11-14：「召唤物只有涟水是有碰撞伤害的」）。
	#   水弹侍 / 疗水侍是纯辅助，撞上去一滴血都不掉
	contact_damage = 0.0
	var h: float = maxf(1.0, float(m.servant_hp))

	drift_r = maxf(20.0, float(m.servant_drift_r))
	drift_speed = float(m.servant_drift_speed)
	start_k = clampf(float(m.servant_start_k), 0.0, 3.0)
	# 链子下垂 / 顶开这些只有链水侍用得上，但三只都抄一份，参数页改完切过去就是对的
	rope_sag_k = maxf(0.0, float(m.rope_sag_k))
	guard_on = bool(m.guard_on)
	guard_push = clampf(float(m.guard_push), 0.0, 1.0)

	if captured_by != null:
		return   # 被卷：已经射出去的弹/光球/水花上面已照常走完；不再起新的

	match kind:
		KIND_SHOT:
			display_name = NAME_OF[0]
		KIND_CHAIN:
			display_name = NAME_OF[1]
			h *= maxf(0.2, float(m.chain_hp_mult))
			mass *= maxf(0.2, float(m.chain_mass_mult))
			contact_damage = maxf(0.0, float(m.servant_contact))
			rope_len = maxf(30.0, float(m.rope_len))
			orbit_speed = float(m.orbit_speed)
			orbit_ratio = clampf(float(m.orbit_ratio), 0.10, 1.0)
			chain_reverse = bool(m.chain_reverse)
			chain_follow = bool(m.chain_follow)
		_:
			display_name = NAME_OF[2]

	hp = h
	max_hp = h

	shot_interval = maxf(0.2, float(m.shot_interval))
	shot_count = maxi(1, int(m.shot_count))
	shot_delay = maxf(0.02, float(m.shot_delay))
	shot_damage = float(m.shot_damage)
	shot_speed = maxf(50.0, float(m.shot_speed))
	shot_range = maxf(40.0, float(m.shot_range))
	shot_size = maxf(2.0, float(m.shot_size))
	shot_spread = clampf(float(m.shot_spread), 0.0, 90.0)
	shot_turn = maxf(0.0, float(m.shot_turn))
	shot_lead = clampf(float(m.shot_lead), 0.0, 1.6)
	shot_lock = bool(m.shot_lock)

	heal_interval = maxf(0.2, float(m.heal_interval))
	heal_amount = float(m.heal_amount)
	heal_bounces = maxi(0, int(m.heal_bounces))
	heal_speed = maxf(50.0, float(m.heal_speed))
	heal_range = maxf(40.0, float(m.heal_range))
	heal_decay = clampf(float(m.heal_decay), 0.0, 1.0)
	heal_self = bool(m.heal_self)
	heal_team_first = bool(m.heal_team_first)
	heal_lock_global = bool(m.heal_lock_global)
	wave_on = bool(m.wave_on)
	wave_damage = float(m.wave_damage)
	wave_radius = maxf(10.0, float(m.wave_radius))


func on_spawn() -> void:
	# 起手不要立刻开火，先留半轮的空窗（空窗多久由芙芙的「起手空窗」定）
	if kind == KIND_HEAL:
		cool_t = heal_interval * start_k
	elif kind == KIND_SHOT:
		cool_t = shot_interval * start_k
	else:
		cool_t = 0.0
	burst_left = 0
	burst_t = 0.0
	muzzle = 0.0
	aim_dir = Vector2.RIGHT
	_lock = null
	no_target = false
	# 开局按槽位分车道：三只各占一条半径略差的同心圈，起手就不会叠在一起
	_lane = (slot % 3) - 1
	_lane_cur = float(_lane)
	_lane_cd = 0.0
	_rev_cd = 0.0
	_stuck_t = 0.0
	_wall_press = false
	bolts.clear()
	orbs.clear()


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

func update(dt: float) -> void:
	super.update(dt)
	# 在途弹丸永远要推进：被打断/主人死了也要把天上的东西走完再清
	_step_bolts(dt)
	_step_orbs(dt)
	_step_splashes(dt)
	muzzle = maxf(0.0, muzzle - dt)
	knock_t = maxf(0.0, knock_t - dt)
	_rev_cd = maxf(0.0, _rev_cd - dt)
	_lane_cd = maxf(0.0, _lane_cd - dt)

	if not alive:
		bolts.clear()
		orbs.clear()
		return

	# 芙芙没了 → 自己也活不成（正常情况由芙芙 on_lethal 统一带走，这是兜底）
	var m = minion_master
	if m == null or not is_instance_valid(m) or m.is_gone():
		_die_now()
		return

	match kind:
		KIND_CHAIN:
			_update_chain(dt)
		KIND_HEAL:
			_update_heal(dt)
		_:
			_update_shot(dt)


func _die_now() -> void:
	if world != null and alive:
		world.damage(self, hp + 1.0, null)


# ── 链水侍：绕着芙芙公转，被链子拽住；谁凑过来就把谁顶开 ─────────
#
#  用户 2026-11-14：「链水侍要围绕着芙芙公转，撞开一切想要靠近芙芙的球」
#  补充澄清：「要绕着公转，而不是自动跟踪」——
#  所以这里**只走轨道**，绝不朝敌人寻路；「撞开」是碰撞那一下被动发生的
#  （见文件下面的 on_contact），人凑上来就被它顶出去，它自己的航线不变。
#
#  2026-11-14 再补：「公转不能受芙芙移动影响 —— 芙芙往上走，球正好在往上转的
#  那一边，速度就该是 公转速度 + 芙芙速度；反过来往下走就是相减」
#  → 不再「朝轨道上的目标点追」（那样芙芙一动就把圆拖成椭圆、还会掉队），
#    改成直接把世界速度拼出来：
#        世界速度 = 芙芙的移动速度 + 绕圈的切向线速度 + 一点点纠偏
#    在「芙芙的参照系」里这永远是个正圆；切向跟主人同向时两项相加、
#    反向时自然相减 —— 就是用户要的那个加减法。纠偏项只负责把被撞歪 /
#    半径跑偏的它慢慢拉回轨道，不参与那个加减法。
# ⚠ 必须覆盖 speed_now()：main._hold_speed 每帧按 speed_now() 把 vel 的长度
#   锁回去。不覆盖的话，下面算出来的「加/减」当帧就被压回 travel_speed，
#   看着还是老样子（跟 queen_of_light.gd 里演出限速是同一套写法）。
func speed_now() -> float:
	# 被撞开的那一小段：退回普通球的速度，让碰撞把它正常弹走，
	# 别用轨道算出来的合速度（几百像素/秒）硬顶着对面
	if knock_t > 0.0:
		return super.speed_now()
	if _kin_ready:
		return maxf(_kin_speed, 0.0)
	return super.speed_now()


# 统一出口：把算好的世界速度装上，顺便把「朝墙外」的那一维切掉。
#
# ⚠ 切墙外分量是治抖动的关键：球贴着墙还朝墙里走的话，main._bounce_walls
#   每帧把它弹回来一次、我们的轨道代码每帧又推回去一次，两边打架就是高频抖。
#   切掉之后它只会顺着墙滑，不再原地颤
func _apply_vel(v: Vector2) -> void:
	var pressed := false
	var sp0: float = v.length()
	if world != null:
		var ar: Rect2 = world.ARENA
		var l: float = ar.position.x + radius
		var rt: float = ar.position.x + ar.size.x - radius
		var tp: float = ar.position.y + radius
		var bt: float = ar.position.y + ar.size.y - radius
		# 预测一帧之后会不会撞墙。光看「已经贴上了没有」不够：
		# 贴墙那一刻速度已经被墙反射过一次了，看到的时候已经晚了
		var ahead: float = 0.022
		if v.x < 0.0 and pos.x + v.x * ahead <= l + 1.0:
			v.x = 0.0
			pressed = true
		elif v.x > 0.0 and pos.x + v.x * ahead >= rt - 1.0:
			v.x = 0.0
			pressed = true
		if v.y < 0.0 and pos.y + v.y * ahead <= tp + 1.0:
			v.y = 0.0
			pressed = true
		elif v.y > 0.0 and pos.y + v.y * ahead >= bt - 1.0:
			v.y = 0.0
			pressed = true
	# 被墙削掉一截之后【把剩下的方向补回原速】：让它沿墙滑，而不是原地蹭。
	# ⚠ 不补速的话，斜着撞墙一次速度就掉一半，贴在墙角时几次之后速度归零 ——
	#   这就是「卡死在墙边」的直接来源（实测墙角场景里 165/480 帧速度起不来）
	var sp1: float = v.length()
	if sp1 > 0.001 and sp1 < sp0 * 0.98:
		v = v / sp1 * sp0
	# 被墙切过就记一笔：调用方拿它判断「是不是正被墙顶着」（见 _update_chain）
	_wall_press = pressed
	vel = v
	_kin_speed = v.length()
	_kin_ready = true


# 把「想待的轨道半径」按当前角度压进场地 —— 轨道被墙削到的那一段自然变成椭圆。
#
# ⚠ 这里千万不能改用「把轨道点直接钳回场内」：钳位会把**一整段圆弧塌成同一个
#   墙角点**，目标点从此不动，而纠偏系数 K=6 只要偏 5 像素就是 30 px/s，比切向
#   速度还大 —— 结果球被钉在那个静止点上，速度在 ±18 之间逐帧翻符号。
#   实测「芙芙在左下角」时疗水侍有 170/480 帧是这么抖的。
#   压半径不会塌：角度一扫过，目标点就沿着墙继续走，球跟着滑，不会停。
func _fit_r_in_arena(center: Vector2, dv: Vector2, rr: float, pad: float) -> float:
	if world == null:
		return rr
	var ar: Rect2 = world.ARENA
	if ar.size.x <= 1.0 or ar.size.y <= 1.0:
		return rr
	var r: float = rr
	if dv.x < -0.0001:
		r = minf(r, (center.x - (ar.position.x + pad)) / -dv.x)
	elif dv.x > 0.0001:
		r = minf(r, ((ar.position.x + ar.size.x - pad) - center.x) / dv.x)
	if dv.y < -0.0001:
		r = minf(r, (center.y - (ar.position.y + pad)) / -dv.y)
	elif dv.y > 0.0001:
		r = minf(r, ((ar.position.y + ar.size.y - pad) - center.y) / dv.y)
	# ⚠ 试过在这里托一个「不许小于两个半径和」的下限，结果是**更差**：
	#   托住之后目标点落到墙外，纠偏又变成一直朝墙里拉 → 回到「顶墙」那个
	#   老病根（① 场景反转数 13 → 26，反绕干脆不触发了）。宁可让目标点贴到
	#   芙芙身上，也别让它跑到墙外
	return maxf(r, 0.0)


# 换一条车道：挑「离同伴们最远」的那条（-1 / 0 / +1 三档同心圈）。
# 空车道额外加分 —— 能独占一条就别跟人挤
func _pick_lane() -> void:
	if world == null:
		return
	var used := {}
	for b in world.balls:
		if b == self or not b.is_minion:
			continue
		if b.minion_master != minion_master:
			continue
		var lv = b.get("_lane")
		if lv == null:
			continue
		used[int(lv)] = true
	var best: int = _lane
	var best_score: int = -9999
	for c in [-1, 0, 1]:
		if int(c) == _lane:
			continue
		var sc := 0
		for u in used.keys():
			sc += absi(int(c) - int(u))
		if not used.has(int(c)):
			sc += 3
		if sc > best_score:
			best_score = sc
			best = int(c)
	_lane = best


func _update_chain(dt: float) -> void:
	var m = minion_master
	var spin: float = orbit_speed * orbit_dir * (-1.0 if chain_reverse else 1.0)
	spin *= rate_mult()
	orbit_a += spin * dt

	# 想待的轨道半径：链长 × 比例，但**不许小于「芙芙半径 + 自己半径」**。
	# ⚠ 没有这个下限的话，参数页把比例调小（比如 0.1）它就贴在芙芙脸上原地转，
	#   看着根本不像在公转（2026-11-14 玩家就是这么调的）。
	#   +16 是给「纠偏时冲过头」留的余量。
	var floor_r: float = m.radius + radius + 16.0
	var want_r: float = clampf(rope_len * orbit_ratio, minf(floor_r, rope_len), rope_len)

	# ① 切向线速度：角速度 × 当前真实半径。
	#    用【真实半径】不用 want_r —— 被链子绷住的时候它就是该按这么快的线速度走，
	#    否则一圈快一圈慢
	var rel: Vector2 = pos - m.pos
	var r: float = maxf(rel.length(), 0.001)
	var ang: float = atan2(rel.y, rel.x)
	var tang := Vector2(-sin(ang), cos(ang))          # 角度增大方向的单位切向量
	var v_orbit: Vector2 = tang * (spin * r)

	# ② 跟着主人平移：轨道中心就是芙芙，她怎么走，这一项就补多少
	var v_carry: Vector2 = m.vel if chain_follow else Vector2.ZERO

	# ③ 纠偏：被撞歪 / 半径跑偏时慢慢拉回轨道。
	#    限幅在 travel_speed 以内，免得离得远时一帧窜出去
	#    ⚠ 轨道伸到场外时【按角度压半径】（见 _fit_r_in_arena），让轨迹在贴墙
	#      那一段自然变成椭圆；绝对不要改成「把点钳回场内」，那样会钉死在墙角
	var dv := Vector2(cos(orbit_a), sin(orbit_a))
	var r_fit: float = _fit_r_in_arena(m.pos, dv, want_r, radius + 2.0)
	var target: Vector2 = m.pos + dv * r_fit
	var fix: Vector2 = (target - pos) * CHAIN_FIX_K
	if fix.length() > travel_speed:
		fix = fix.normalized() * travel_speed
	# 纠偏不参与加减法：关掉 chain_follow 时它就是唯一的动力来源
	# ⚠ 被撞飞的那 0.35 秒不接管速度：先当普通球飞出去，之后再自己拐回来
	if knock_t <= 0.0:
		_apply_vel(v_orbit + v_carry + fix)

	# ④ 贴墙卡住 → 借力反向绕（用户 2026-11-16：「碰到墙壁……就力接力反弹成一个
	#    椭圆形的轨迹朝着之前相反的方向继续围绕着芙芙球，而不是一下就卡死在墙边」）
	#    ⚠ 判据是两个取或，不是「这一帧撞了一下」：
	#      ① 轨道被墙削掉两成以上 —— 这就是「碰到墙壁」。压半径之后球是顺着墙
	#         滑的，速度里根本没有朝墙的分量，_wall_press 会一直是 false，
	#         只靠它的话反绕永远不会触发
	#      ② 速度真被墙切过 —— 被敌人顶在墙上的那种
	#      而且要连续 0.25 秒才算：擦着墙滑过去不该反向
	var clipped: bool = r_fit < want_r * wall_clip
	if knock_t > 0.0:
		_stuck_t = 0.0
	elif clipped or _wall_press:
		_stuck_t += dt
	else:
		_stuck_t = 0.0
	if _stuck_t >= stuck_limit and _rev_cd <= 0.0:
		orbit_dir *= -1.0
		_rev_cd = rev_cooldown
		_stuck_t = 0.0
		# 借力：朝芙芙那边弹出去，别贴着墙继续蹭
		var to_m: Vector2 = m.pos - pos
		if to_m.length() > 0.001:
			knock_t = maxf(knock_t, 0.28)
			vel = to_m.normalized() * travel_speed
			_kin_speed = vel.length()

	# 硬约束：链子不会变长。出了范围就地拽回来，并且把朝外的速度反弹掉
	var dist: float = rel.length()
	if dist > rope_len and dist > 0.001:
		var n: Vector2 = rel / dist
		pos = m.pos + n * rope_len
		var outward: float = vel.dot(n)
		if outward > 0.0:
			vel -= n * outward * 2.0

	# 内圈硬约束：纠偏冲过头也不许钻进芙芙身体里。
	# ⚠ 原来是 `- 4.0`（比「两个半径之和」还小 4 像素）：那样一被压进来，
	#   main._collide 每帧都要把它们分开，轨道代码又每帧拉回来，
	#   两边打架 → 原地高频抖（用户 2026-11-14：「剧烈的抖动」）。
	#   改成 +3：贴着但绝不重叠，分离逻辑就不会一直触发
	dist = rel.length()
	var inner: float = m.radius + radius + 3.0
	if inner < rope_len and dist < inner and dist > 0.001:
		var n2: Vector2 = rel / dist
		pos = m.pos + n2 * inner
		var inward: float = vel.dot(n2)
		if inward < 0.0:
			vel -= n2 * inward * 2.0

	# 约束之后方向可能被反弹过，长度重新同步一份给 _hold_speed
	_kin_speed = vel.length()


# 撞上的那一下：把对方的行进方向掰成「背离芙芙」，它就被顶出去了。
# 这是【被动】触发的 —— 链水侍自己只走轨道，绝不朝敌人寻路（用户：
# 「要绕着公转，而不是自动跟踪」）。它绕着芙芙扫，谁凑上来谁挨顶。
# ⚠ 这里只改【方向】不改速度大小：main._hold_speed 每帧会把速度锁回它自己的
#   speed_now()，写死了也会被覆盖，改方向才是唯一有效的写法。
func on_contact(other) -> void:
	super.on_contact(other)
	if other == null or other == self:
		return
	# 水弹 / 疗水侍：撞到谁都换一条车道（碰敌人、碰墙、碰同伴都算）。
	# 用户 2026-11-16：「另外两个球会主动以灵活的身姿在碰到别人或者互相队友
	# 重新选择一个圆滑的轨迹在芙芙周围」——换道是平滑过度的，不会瞬移
	if kind != KIND_CHAIN and _lane_cd <= 0.0:
		_pick_lane()
		_lane_cd = 0.8
	if is_friend(other):
		return
	# 被敌人撞上：接下来 0.35 秒当普通球 —— 让物理把它弹开，
	# 别下一帧就用轨道速度硬顶着对面继续磨（见 knock_t 上面的注释）
	knock_t = maxf(knock_t, KNOCK_TIME)
	if kind != KIND_CHAIN or not guard_on or minion_master == null:
		return
	# 撞上比自己重得多的：硬顶只会被按在原地磨。
	# 借它的力反向绕（用户 2026-11-16：「碰到……大于他质量的敌人时……借力反弹成
	# 一个椭圆形的轨迹朝着之前相反的方向继续围绕着芙芙」）
	var om = other.get("mass")
	if om != null and _rev_cd <= 0.0 and float(om) > mass * 1.2:
		orbit_dir *= -1.0
		_rev_cd = rev_cooldown
	# 定身 / 无限质量的球推不动，别白费劲（也别把它们的方向拧乱）
	if other.infinite_mass or other.stays_still():
		return
	var away: Vector2 = other.pos - minion_master.pos
	if away.length() < 0.001:
		away = other.pos - pos
	if away.length() < 0.001:
		return
	away = away.normalized()
	# guard_push = 0 → 完全不管；1 → 干脆利落地朝外飞；中间值就按比例混
	var k: float = clampf(guard_push, 0.0, 1.0)
	var keep: Vector2 = other.vel.normalized() if other.vel.length() > 0.001 else away
	var mixed: Vector2 = keep * (1.0 - k) + away * k
	if mixed.length() < 0.001:
		mixed = away
	other.vel = mixed.normalized() * other.speed_now()


# ── 水弹侍 / 疗水侍：绕着芙芙慢慢漂，别飘出场 ─────────────────
# 这两只不硬拴链子，但必须待在主人身边（用户：开局「身体周围」自带三个召唤物）
#
# ⚠ 老写法是「离目标点远就按满速冲、近了就不改速度」——
#   到了目标点速度还留着满速，下一帧就冲过去了，再下一帧又冲回来，
#   来回抽 = 用户说的「剧烈抖动」。现在改成「主人速度 + 拉回轨道的纠偏」，
#   纠偏按距离成比例（近了自动慢下来），跟链水侍同一套思路，只是没有切向项。
func _update_drift(dt: float) -> void:
	var rm: float = rate_mult()
	var m = minion_master
	# 车道平滑过渡：换道不是瞬移，是半径慢慢挪过去（用户要的「圆滑的轨迹」）
	_lane_cur = lerpf(_lane_cur, float(_lane), clampf(dt * 3.5, 0.0, 1.0))
	var rr: float = maxf(radius + m.radius + 14.0, drift_r + _lane_cur * lane_step)
	var pad: float = radius + 2.0
	# 角度推进。⚠ 贴墙时半径会被压小（下面），而线速度 = 角速度 × 半径 ——
	#   不补偿的话球在椭圆平段上爬得像蜗牛（实测掉到 26 px/s）。
	#   按「当前半径被压了多少」把角速度放大回去，线速度就稳住了
	var dv0 := Vector2(cos(orbit_a), sin(orbit_a))
	var r_old: float = _fit_r_in_arena(m.pos, dv0, rr, pad)
	var boost: float = clampf(rr / maxf(r_old, radius + 6.0), 1.0, 3.0)
	orbit_a += drift_speed * dt * orbit_dir * rm * boost
	# 轨道伸到场外 → 按角度收半径（贴墙那一段变椭圆）。
	# ⚠ 不要换成「把点钳回场内」：钳位会把一段弧塌成一个墙角点，球就被钉在那儿抖
	var dv := Vector2(cos(orbit_a), sin(orbit_a))
	var r_fit: float = _fit_r_in_arena(m.pos, dv, rr, pad)
	var target: Vector2 = m.pos + dv * r_fit
	var fix: Vector2 = (target - pos) * DRIFT_FIX_K
	if fix.length() > travel_speed:
		fix = fix.normalized() * travel_speed
	# 切向速度：不能只靠「追目标点」——那是个 P 控制器，球总是落在目标点后面。
	# 给一份和目标点同步的线速度（半径 × 角速度，角速度含上面的 boost），
	# 球才贴着轨道走而不是被拖着走
	var rel: Vector2 = pos - m.pos
	var r_now: float = maxf(rel.length(), 0.001)
	var ang: float = atan2(rel.y, rel.x)
	var tang := Vector2(-sin(ang), cos(ang))
	var v_orbit: Vector2 = tang * (drift_speed * orbit_dir * r_now * rm * boost)
	# 被撞开的那一小段先当普通球飞，别硬拽回轨道
	if knock_t <= 0.0:
		_apply_vel(m.vel + v_orbit + fix)


# ── 水弹侍：一轮 5 连 ──────────────────────────────────────────
# 用户 2026-11-15：「优化芙芙球水弹的索敌现在的太差了」
# 老写法三个毛病，逐个治：
#   ① 只挑「全场最近」，完全不管够不够得着 —— 敌人在 2000 外也照样一轮 5 连，
#      5 颗全在射程边缘消散。现在够不着就【不开这一轮】，冷却留在 0 等着
#   ② 没有提前量 —— 弹速 820 / 射程 420，飞 0.5 秒，会跑的球早挪开了。
#      现在解一次拦截方程（见 _lead_point）
#   ③ 每颗弹都重新挑一次 —— 两个敌人距离接近时 5 颗会来回分，既不集火也打不准。
#      现在一轮锁定同一个人（shot_lock），目标死了/跑出射程才换
func _update_shot(dt: float) -> void:
	_update_drift(dt)
	_turn_aim(dt)
	if skill_blocked():
		return
	var rm: float = rate_mult()

	if burst_left > 0:
		burst_t -= dt * rm
		if burst_t <= 0.0:
			_fire_bolt()
			burst_left -= 1
			burst_t = shot_delay
			if burst_left <= 0:
				cool_t = shot_interval
				_lock = null          # 本轮结束，下一轮重新挑
		return

	cool_t -= dt * rm
	if cool_t > 0.0:
		return
	# 开火前先确认真的有够得着的目标：没有就【不进入这一轮】，
	# 冷却停在 0。敌人一走进射程，下一帧立刻开打，不会白喷 5 发
	_lock = _best_foe(pos)
	if _lock == null:
		cool_t = 0.0
		no_target = true
		return
	no_target = false
	burst_left = shot_count
	burst_t = 0.0


func _turn_aim(dt: float) -> void:
	var t = _aim_target()
	if t != null:
		var d: Vector2 = _aim_point(t) - pos
		if d.length() > 0.001:
			aim_dir = _turn_toward(aim_dir, d.normalized(), dt * shot_turn)
	elif vel.length() > 0.01:
		aim_dir = _turn_toward(aim_dir, vel.normalized(), dt * maxf(shot_turn, 1.0) * 0.55)


# 这一发该打谁：锁定开着就用锁定的那个（还站得住才用），否则现挑一个
func _aim_target():
	if shot_lock and _lock_ok():
		return _lock
	return _best_foe(pos)


func _lock_ok() -> bool:
	if _lock == null or not is_instance_valid(_lock):
		return false
	if _lock.is_gone() or is_friend(_lock):
		return false
	# 放宽一点：锁定之后目标往外跑，只要还在「弹能飞到」的范围内就继续打
	return pos.distance_to(_lock.pos) <= shot_range * 1.15


# 预判命中点：解「目标匀速直线跑 + 弹以 shot_speed 直线飞」的交汇时刻。
#   令 r = 目标现在相对位置，v = 目标速度，s = 弹速：
#     |r + v·t| = s·t
#     (v·v - s²)·t² + 2(r·v)·t + (r·r) = 0
#   取最小正根。无解（目标比弹还快、正在远离）返回 null。
# ⚠ shot_lead = 0 时【直接返回当前位置】，不做拦截判定 —— 这是「关掉预判」的语义，
#   不是「关掉之后还偷偷用拦截结果筛目标」
func _lead_point(o, from: Vector2):
	if shot_lead <= 0.001:
		return o.pos
	var spd: float = maxf(shot_speed, 1.0)
	var r: Vector2 = o.pos - from
	var v: Vector2 = o.vel
	var a: float = v.length_squared() - spd * spd
	var b: float = 2.0 * r.dot(v)
	var c: float = r.length_squared()
	var t := -1.0
	if absf(a) < 1.0e-4:
		# 目标速度和弹速几乎一样：方程退化成一元一次
		if absf(b) > 1.0e-4:
			t = -c / b
	else:
		var disc: float = b * b - 4.0 * a * c
		if disc < 0.0:
			return null
		var sq: float = sqrt(disc)
		var t1: float = (-b - sq) / (2.0 * a)
		var t2: float = (-b + sq) / (2.0 * a)
		if t1 > 0.0 and t2 > 0.0:
			t = minf(t1, t2)
		elif t1 > 0.0:
			t = t1
		elif t2 > 0.0:
			t = t2
	if t <= 0.0:
		return null
	return _bounce_inside(o.pos + v * (t * shot_lead), maxf(o.radius, 1.0))


# 把外推出的点折回场地：撞墙就当它弹一下（镜面反射），只折一次。
# 球会撞墙反弹，弹不会 —— 朝墙外算出来的拦截点是空放
#   ⚠ 弹最多飞半秒，来不及弹两次；真折出去就 clamp 兜底，绝不会瞄到场外
#   ⚠ world.ARENA 还没布局时（size = 0）必须原样返回，不然会被压到 (0,0)
func _bounce_inside(p: Vector2, r: float) -> Vector2:
	if world == null:
		return p
	var ar: Rect2 = world.ARENA
	if ar.size.x <= 1.0 or ar.size.y <= 1.0:
		return p
	var pad: float = maxf(r, 0.0)
	var lo: Vector2 = ar.position + Vector2(pad, pad)
	var hi: Vector2 = ar.end - Vector2(pad, pad)
	var out := p
	for k in 2:
		var v: float = out.x if k == 0 else out.y
		var l: float = lo.x if k == 0 else lo.y
		var h: float = hi.x if k == 0 else hi.y
		if h < l:                       # 场地比球还小（几乎不会）：守中点
			v = (l + h) * 0.5
		elif v < l:
			v = l + (l - v)
		elif v > h:
			v = h - (v - h)
		v = clampf(v, l, h)
		if k == 0:
			out.x = v
		else:
			out.y = v
	return out


# 预判点，解不出来就退回当前位置（开火/转向都用这个，别各写一份）
func _aim_point(o) -> Vector2:
	var pt = _lead_point(o, pos)
	return o.pos if pt == null else pt


# 挑目标：先卡【够不够得着】，再按「预测命中点有多近」排。
# 不再用「全场最近」—— 最近的那个往往又远又跑得快，拦住它反而最亏
func _best_foe(from: Vector2):
	if world == null:
		return null
	# 被海皇的戟钉住时：第一目标就是那把戟（优先索敌，见 ball_base.pin_foe）
	var pf = pin_foe()
	if pf != null:
		return pf
	var best = null
	var best_score := INF
	for o in foe_pool():
		if o.is_gone() or is_friend(o):
			continue
		var pt = _lead_point(o, from)
		var reachable: bool = pt != null
		var at: Vector2 = o.pos if pt == null else pt
		var d: float = from.distance_to(at)
		# 够不着就跳过（老代码就是漏了这一步，5 连全浪费在射程外的人身上）
		if d > shot_range:
			continue
		# 拦得到的优先；拦不到的往后排一大截，只有在没别的选择时才用
		var score: float = d + (0.0 if reachable else shot_range * 2.0)
		if score < best_score:
			best_score = score
			best = o
	return best


# 兼容老名字（_工具/_tmp/查锁敌.gd 在用）
func _nearest_foe():
	return _best_foe(pos)


func _fire_bolt() -> void:
	var dir := aim_dir
	var t = _aim_target()
	if t != null:
		var d: Vector2 = _aim_point(t) - pos
		if d.length() > 0.001:
			# ⚠ 开火方向【不走 aim_dir 的平滑转向】：炮口转得慢是一回事，
			#   扣扳机那一刻还朝着旧方向就是纯粹打空了。aim_dir 只管视觉朝向
			dir = d.normalized()
	# 散布：0 = 每颗都笔直打向目标，越大越飘
	if shot_spread > 0.0:
		var half_a: float = deg_to_rad(shot_spread) * 0.5
		dir = dir.rotated(randf_range(-half_a, half_a))
	aim_dir = dir
	muzzle = 0.16
	# ⚠ 统计记在芙芙头上：召唤物不进结算表，记它自己等于没记
	if minion_master != null:
		minion_master.note_skill_cast()
	bolts.append({"pos": pos + dir * (radius * 1.05), "dir": dir, "trav": 0.0})


# ── 疗水侍：治疗弹 + 水波 ─────────────────────────────────────
func _update_heal(dt: float) -> void:
	_update_drift(dt)
	if skill_blocked():
		return
	cool_t -= dt * rate_mult()
	if cool_t <= 0.0:
		cool_t = heal_interval
		_fire_heal()
		if wave_on:
			_wave()


func _fire_heal() -> void:
	# ⚠ 优先奶【最缺血的】那个，不是最近的：只按距离选的话，会一颗一颗
	#   全喂给满血的同伴，芙芙本人在旁边快死了却一滴都喝不到
	# ⚠ 开局锁队友是【全场】的（用户 2026-11-14：「回血球锁队友是全场的，
	#   但是弹射是有距离，超出距离就弹不了了」）——所以这里 anywhere = true，
	#   后面每一跳弹射才受 heal_range 限制
	var tgt = _pick_heal_target(pos, null, heal_lock_global)
	if tgt == null:
		return
	muzzle = 0.22
	orbs.append({"pos": pos, "tgt": tgt, "left": heal_bounces, "hits": {}, "age": 0.0})


# 水波：脚下荡一圈，范围内的敌人当场吃伤害（不跟着波峰走，简单直接）
func _wave() -> void:
	if world == null:
		return
	if wave_damage > 0.0:
		if minion_master != null:
			minion_master.note_skill_cast()
		for o in foe_pool():
			if o.is_gone() or is_friend(o):
				continue
			if pos.distance_to(o.pos) <= wave_radius + o.hit_radius():
				world.damage(o, wave_damage, minion_master)
	# 光圈画在芙芙那边：全场水波共用一套画法，召唤物自己不作画
	if minion_master != null and minion_master.has_method("add_ring"):
		minion_master.add_ring(pos, wave_radius, Color(0.52, 0.94, 0.96))


# ═══════════════════════════════════════════════════════════════
#  弹丸推进
# ═══════════════════════════════════════════════════════════════

func _step_bolts(dt: float) -> void:
	if bolts.is_empty():
		return
	var keep: Array = []
	for p in bolts:
		var step: float = shot_speed * dt
		var seg_n: int = maxi(1, int(ceil(step / maxf(shot_size, 2.0))))
		var seg: float = step / float(seg_n)
		var hit = null
		var blocked := false
		for _k in seg_n:
			var prev: Vector2 = p["pos"]
			p["pos"] += p["dir"] * seg
			p["trav"] += seg
			if world != null and world.barrier_block(prev, p["pos"]) != null:
				blocked = true
				break
			hit = _bolt_hit(p["pos"])
			if hit != null or float(p["trav"]) >= shot_range:
				break
		if blocked:
			_add_splash(p["pos"], p["dir"], shot_size)
			continue
		if hit != null:
			_add_splash(p["pos"], p["dir"], shot_size)
			if world != null:
				world.damage(hit, shot_damage, minion_master)
				if minion_master != null:
					minion_master.skill_hit += 1
			continue
		if float(p["trav"]) >= shot_range:
			continue
		keep.append(p)
	bolts = keep


func _bolt_hit(at: Vector2):
	if world == null:
		return null
	for b in foe_pool():
		if b.is_gone() or is_friend(b):
			continue
		if at.distance_to(b.pos) <= b.hit_radius() + shot_size:
			return b
	return null


# 命中 / 被屏障挡下时，在原地炸一小朵水花
func _add_splash(at: Vector2, dir: Vector2, size: float) -> void:
	if splashes.size() >= 24:
		return
	splashes.append({"pos": at, "dir": dir, "size": size, "t": 0.0})


func _step_splashes(dt: float) -> void:
	if splashes.is_empty():
		return
	var keep: Array = []
	for s in splashes:
		s["t"] = float(s["t"]) + dt
		if float(s["t"]) < 0.34:
			keep.append(s)
	splashes = keep


func _step_orbs(dt: float) -> void:
	if orbs.is_empty():
		return
	var keep: Array = []
	for o in orbs:
		o["age"] = float(o["age"]) + dt
		var tgt = o["tgt"]
		# 目标死了/没了：就地换一个，换不到就消散
		if tgt == null or not is_instance_valid(tgt) or tgt.is_gone():
			tgt = _pick_heal_target(o["pos"], null)
			o["tgt"] = tgt
			if tgt == null:
				continue
		var to: Vector2 = tgt.pos - o["pos"]
		var dist: float = to.length()
		var step: float = heal_speed * dt
		if dist <= tgt.hit_radius() + step:
			# 命中：同一颗弹打同一个目标越奶越少
			var k: int = int(o["hits"].get(tgt, 0))
			var amount: float = heal_amount * pow(heal_decay, float(k))
			o["hits"][tgt] = k + 1
			_do_heal(tgt, amount)
			# 弹射：换下一个，别原地打转
			o["left"] = int(o["left"]) - 1
			if int(o["left"]) <= 0:
				continue          # 弹完了，这颗消散
			var nxt = _pick_heal_target(o["pos"], tgt)
			if nxt == null:
				continue          # 附近没有能奶的了，消散
			o["tgt"] = nxt
			# ⚠ 这里必须把弹丸放回 keep，否则「弹射」当成消散处理 ——
			#   奶一口就没了，永远看不到第二跳（用户 2026-11-14：「弹射治疗不会弹射」）
			keep.append(o)
			continue
		if dist > 0.001:
			o["pos"] = o["pos"] + to / dist * step
		keep.append(o)
	orbs = keep


func _do_heal(tgt, amount: float) -> void:
	if tgt == null or amount <= 0.0:
		return
	var got: float = tgt.heal(amount)
	if got <= 0.0:
		return
	# 回血统计记在芙芙头上 —— 召唤物不进结算表，记它自己等于白干
	if minion_master != null:
		minion_master.heal_done = float(minion_master.heal_done) + got
	if world != null:
		world.floats.append({
			"pos": tgt.pos + Vector2(randf_range(-24, 24), -tgt.radius - 8),
			"text": "+" + world._fmt(got),
			"life": 0.85,
			"max": 0.85,
			"vx": randf_range(-50, 50),
			"rise": randf_range(60, 120),
			"size": world.float_size(0, 2),
			"col": Color(0.52, 1.0, 0.86),
		})


# ═══════════════════════════════════════════════════════════════
#  索敌 / 索友
# ═══════════════════════════════════════════════════════════════

# ═══════════════════════════════════════════════════════════════
#  「自己人」判定
#
#  ⚠ 不能只用 is_ally()：它里面写的是 `team != 0 and other.team == team`，
#    也就是【无队伍（team = 0）时一律判成敌人】。1v1 / 自由混战基本都是 team 0，
#    结果水弹侍会把主人芙芙当靶子、水波也会朝她招呼（伤害被「无友伤」吞掉，
#    但满屏水弹往自己人身上飞，看着就是「锁自己人」）。
#  用户 2026-11-14：「召唤物不要锁自己人啊」。
#
#  所以自己人 = 主人 + 同门的其它水侍 + 同队的球（有队伍时）。
# ═══════════════════════════════════════════════════════════════
func is_friend(o) -> bool:
	if o == null or o == self:
		return true
	if o == minion_master:
		return true
	if o.is_minion and o.minion_master == minion_master:
		return true
	return is_ally(o)


# main.damage() 的无友伤判断走这个（见 ball_base.is_friendly）。
# 不覆盖的话，team = 0 时 is_ally() 判敌人，水侍之间、水侍和芙芙之间会互相扣血
func is_friendly(o) -> bool:
	return is_friend(o)


# ⚠ 老的「全场最近」已经由 _best_foe 取代（见水弹那段注释），
#   同名旧实现删掉了，别再补回来


# 找该被奶的队友（芙芙本人 + 同门水侍 + 同队）：缺得最狠的优先，一样缺取近的。
#   anywhere = true → 全场锁（用户：回血球锁队友是全场的）
#   anywhere = false → 只在自己 heal_range 之内找（弹射就是这么受距离限制的）
#   skip = 排除哪一个（弹射时别立刻打回上一个）
func _pick_heal_target(from: Vector2, skip, anywhere := false):
	if world == null:
		return null
	var best = null
	var best_k := INF
	var best_tier := 99
	for o in world.balls:
		if o.is_gone() or o == skip:
			continue
		# 自己：用户 2026-11-14「回血不能给自己回血，改一下」——
		# 以前这里无条件把自己排除掉，疗水侍掉血了永远奶不到自己。
		# 现在由 heal_self 决定，默认允许；关掉就退回老行为
		if o == self and not heal_self:
			continue
		if not is_friend(o):
			continue
		# 满血的跳过：喂进去 heal() 只会返回 0，白吃一次弹射次数，
		# 看着就像「弹了两下但没人加血」
		if o.hp >= o.max_hp - 0.01:
			continue
		if not anywhere and from.distance_to(o.pos) > heal_range:
			continue
		var k: float = o.hp / maxf(o.max_hp, 0.001)
		var tier: int = _heal_tier(o) if heal_team_first else 0
		var better := false
		if best == null:
			better = true
		elif tier < best_tier:
			better = true
		elif tier == best_tier:
			if k < best_k - 0.001:
				better = true
			elif absf(k - best_k) <= 0.001 and from.distance_to(o.pos) < from.distance_to(best.pos):
				better = true
		if better:
			best = o
			best_k = k
			best_tier = tier
	return best


# 奶人的优先级分层（用户 2026-11-14：「如果有队友则总是不优先选择队友，
#   优先选择芙芙以及召唤物」）。
# 原因：芙芙和三只水侍天天在场上挨打，百分比血量永远最低，
#   纯按「谁最缺」选的话，同队队友一次都轮不到。
#   0 = 同队的其它球（真正的队友）  1 = 芙芙本人  2 = 召唤物
func _heal_tier(o) -> int:
	if o.is_minion:
		return 2
	if o == minion_master:
		return 1
	return 0


func _turn_toward(from: Vector2, to: Vector2, max_step: float) -> Vector2:
	var diff: float = fposmod(to.angle() - from.angle() + PI, TAU) - PI
	var step: float = clampf(diff, -max_step, max_step)
	return Vector2(cos(from.angle() + step), sin(from.angle() + step))


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

func _ell(ci, c: Vector2, rx: float, ry: float, col: Color, n := 20) -> void:
	if _ebuf.size() != n:
		_ebuf.resize(n)
	for i in n:
		var a: float = TAU * float(i) / float(n)
		_ebuf[i] = Vector2(c.x + cos(a) * rx, c.y + sin(a) * ry)
	ci.draw_colored_polygon(_ebuf, col)


# 水史莱姆材质（照用户给的参考：水青半透 / 底部透亮 / 外缘亮水线 / 奶油竖眼 + 浅蓝小角）
func _draw_slime(ci, p: Vector2, r: float) -> void:
	_ell(ci, p, r, r * 0.98, Color(0.30, 0.76, 0.84, 0.92), 24)
	# 身体里那团浅色（史莱姆的「透」）
	_ell(ci, p + Vector2(r * 0.05, r * 0.34), r * 0.74, r * 0.52, Color(0.76, 0.97, 0.99, 0.55), 22)
	# 顶部压深，出体积
	_ell(ci, p + Vector2(-r * 0.10, -r * 0.36), r * 0.70, r * 0.44, Color(0.16, 0.60, 0.72, 0.40), 22)
	# 外缘亮水线
	ci.draw_arc(p, r * 0.96, 0.0, TAU, 32, Color(0.86, 0.99, 1.0, 0.55), maxf(1.6, r * 0.06))
	# 高光
	_ell(ci, p + Vector2(-r * 0.36, -r * 0.44), r * 0.20, r * 0.12, Color(1, 1, 1, 0.62), 14)
	# 头顶那两只浅蓝小角
	for s in [-1.0, 1.0]:
		_poly(ci, [
			p + Vector2(r * 0.26 * s, -r * 0.74), p + Vector2(r * 0.58 * s, -r * 0.90),
			p + Vector2(r * 0.54 * s, -r * 0.46),
		], Color(0.74, 0.94, 0.99, 0.96))
	# 眼睛：奶油色竖椭圆 + 蓝边
	for s in [-1.0, 1.0]:
		var ec: Vector2 = p + Vector2(r * 0.26 * s, -r * 0.02)
		_ell(ci, ec, r * 0.135, r * 0.185, Color("#3f8ec8"), 18)
		_ell(ci, ec, r * 0.100, r * 0.145, Color("#fffbee"), 18)
		ci.draw_circle(ec + Vector2(-r * 0.02, -r * 0.06), r * 0.030, Color(1, 1, 1, 0.85))


func _poly(ci, pts: Array, col: Color) -> void:
	var a := PackedVector2Array()
	for v in pts:
		a.append(v)
	ci.draw_colored_polygon(a, col)


# 链子画在球体下面（draw_under 比所有球体先画），链子才不会压在芙芙脸上
func draw_under(ci, _font) -> void:
	if not alive or kind != KIND_CHAIN:
		return
	if minion_master == null or not is_instance_valid(minion_master):
		return
	_draw_rope(ci, minion_master.pos, pos)


func _draw_rope(ci, a: Vector2, b: Vector2) -> void:
	var d: Vector2 = b - a
	var len_ab: float = d.length()
	if len_ab < 1.0:
		return
	var n: Vector2 = d / len_ab
	var perp := Vector2(-n.y, n.x)
	# 链子会往下垂一点（纯视觉，约束还是直线的距离约束）
	var sag: float = minf(len_ab * 0.16, 26.0) * rope_sag_k
	var mid: Vector2 = (a + b) * 0.5 + Vector2(0.0, sag)
	# 分几段画，每段一节链环
	var segs: int = clampi(int(len_ab / 16.0), 3, 14)
	var prev: Vector2 = a
	for i in range(1, segs + 1):
		var t: float = float(i) / float(segs)
		# 二次贝塞尔，控制点就是下垂的那个中点
		var cur: Vector2 = a.lerp(mid, t).lerp(mid.lerp(b, t), t)
		ci.draw_line(prev, cur, Color(0.16, 0.34, 0.52, 0.90), maxf(2.5, radius * 0.16))
		ci.draw_line(prev, cur, Color(0.62, 0.86, 1.0, 0.55), maxf(1.2, radius * 0.07))
		if i % 2 == 0:
			var c: Vector2 = prev.lerp(cur, 0.5)
			ci.draw_circle(c, maxf(1.6, radius * 0.10), Color(0.80, 0.94, 1.0, 0.75))
			ci.draw_arc(c, maxf(2.2, radius * 0.15), 0.0, TAU, 12,
				Color(0.55, 0.80, 1.0, 0.55), maxf(1.0, radius * 0.05))
		prev = cur


func draw_extra(ci, _font) -> void:
	if not alive:
		return
	var r: float = radius
	var p: Vector2 = pos

	# ── 身体：三只都是水史莱姆的材质（用户 2026-11-14：召唤物用水史莱姆那个质感）
	_draw_slime(ci, p, r)

	# 各自的标志物，用来一眼分清哪只是哪只
	match kind:
		KIND_CHAIN:
			# 铁箍：链水侍的「重」
			for s in [-1.0, 1.0]:
				ci.draw_arc(p, r * 0.80, -0.55 + (0.0 if s > 0 else PI),
					0.55 + (0.0 if s > 0 else PI), 16,
					Color(0.72, 0.90, 1.0, 0.55), maxf(1.5, r * 0.10))
			# 锁扣
			ci.draw_arc(p + Vector2(0.0, r * 0.72), r * 0.20, 0.0, TAU, 14,
				Color(0.86, 0.96, 1.0, 0.90), maxf(2.0, r * 0.09))
		KIND_HEAL:
			var w: float = maxf(2.0, r * 0.20)
			ci.draw_line(p + Vector2(-r * 0.34, -r * 0.02), p + Vector2(r * 0.34, -r * 0.02),
				Color(1, 1, 1, 0.88), w)
			ci.draw_line(p + Vector2(0, -r * 0.36), p + Vector2(0, r * 0.32),
				Color(1, 1, 1, 0.88), w)
		_:
			# 小水炮
			var dirn: Vector2 = aim_dir
			var perp := Vector2(-dirn.y, dirn.x)
			ci.draw_line(p + dirn * (r * 0.50), p + dirn * (r * 1.45),
				Color(0.12, 0.40, 0.55), maxf(3.0, r * 0.32))
			ci.draw_line(p + dirn * (r * 0.50) + perp * (r * 0.11),
				p + dirn * (r * 1.45) + perp * (r * 0.11),
				Color(0.62, 0.94, 1.0, 0.90), maxf(1.2, r * 0.10))

	# 施法闪光
	if muzzle > 0.0:
		var k: float = clampf(muzzle / 0.22, 0.0, 1.0)
		var mc: Vector2 = p
		if kind == KIND_SHOT:
			mc = p + aim_dir * (r * 1.50)
		ci.draw_arc(mc, r * (0.4 + 1.4 * (1.0 - k)), 0.0, TAU, 24,
			Color(0.80, 1.0, 1.0, 0.55 * k), maxf(2.0, 8.0 * k))
		ci.draw_circle(mc, r * 0.32 * k, Color(1, 1, 1, 0.85 * k))

	_draw_hp_bar(ci, p, r)
	_draw_bolts(ci)


# 召唤物不进底部血条（main 只画参赛者的），所以自己画一根细的在头顶
func _draw_hp_bar(ci, p: Vector2, r: float) -> void:
	var w: float = maxf(34.0, r * 2.2)
	var h: float = maxf(5.0, r * 0.18)
	var at: Vector2 = p + Vector2(-w * 0.5, -r - h - 7.0)
	ci.draw_rect(Rect2(at - Vector2(1, 1), Vector2(w + 2, h + 2)), Color(0, 0, 0, 0.55))
	var k: float = clampf(hp / maxf(max_hp, 0.001), 0.0, 1.0)
	var col: Color = Color(0.35, 0.85, 0.96)
	if k < 0.35:
		col = Color(1.0, 0.55, 0.45)
	ci.draw_rect(Rect2(at, Vector2(w * k, h)), col)
	ci.draw_rect(Rect2(at, Vector2(w, h)), Color(1, 1, 1, 0.10), false, 1.0)


func _drop_rect(i: int) -> Rect2:
	return Rect2(Vector2(float(i) * DROP_PX, 0.0), Vector2(DROP_PX, DROP_PX))


func _drop(ci, at: Vector2, size: float, rect: Rect2, a: float,
		col: Color = Color(1, 1, 1, 1)) -> void:
	if a <= 0.02:
		return
	var half: float = size * 0.5
	var c: Color = col
	c.a *= a
	ci.draw_texture_rect_region(DROP, Rect2(at - Vector2(half, half), Vector2(size, size)), rect, c)


func _draw_bolts(ci) -> void:
	# 8 帧共用一个时钟：全场水弹的动画相位一致，不会各转各的
	var gt: float = 0.0
	if world != null:
		gt = float(world.game_time)
	var rect: Rect2 = _drop_rect(int(gt * 18.0) % DROP_N)

	for b in bolts:
		var at: Vector2 = b["pos"]
		var d: Vector2 = b["dir"]
		var s: float = _bolt_size()
		# 速度感：一道细亮线
		ci.draw_line(at - d * (s * 3.2), at, Color(0.66, 0.95, 1.0, 0.30), s * 0.85)
		# 拖尾：几颗逐渐变小变淡的水珠跟在后面
		for k in range(4, 0, -1):
			var back: Vector2 = at - d * (s * 1.35 * float(k))
			_drop(ci, back, s * (3.5 - 0.66 * float(k)), rect, 0.26 / float(k))
		# 主珠
		_drop(ci, at, s * 4.2, rect, 1.0)

	# 命中的水花：一圈扩散的水环 + 六颗溅出去的小水点
	for sp in splashes:
		var k2: float = clampf(float(sp["t"]) / 0.34, 0.0, 1.0)
		var fade: float = 1.0 - k2
		var at2: Vector2 = sp["pos"]
		var sz: float = float(sp["size"])
		var rad: float = sz * (1.4 + 5.2 * k2)
		ci.draw_arc(at2, rad, 0.0, TAU, 22, Color(0.66, 0.97, 1.0, 0.55 * fade),
			maxf(1.4, sz * 0.55 * fade))
		ci.draw_arc(at2, rad * 0.60, 0.0, TAU, 16, Color(0.96, 1.0, 1.0, 0.40 * fade),
			maxf(1.0, sz * 0.30 * fade))
		var base_a: float = (sp["dir"] as Vector2).angle()
		for i in 6:
			var a: float = TAU * float(i) / 6.0 + base_a
			var dd: Vector2 = Vector2(cos(a), sin(a))
			var p0: Vector2 = at2 + dd * (sz * (0.7 + 4.4 * k2))
			ci.draw_circle(p0, maxf(1.1, sz * 0.34 * fade), Color(0.82, 0.99, 1.0, 0.70 * fade))

	# 治疗弹：用同一张水珠贴图染成偏绿，再加一圈呼吸光
	for o in orbs:
		var at: Vector2 = o["pos"]
		var pulse: float = 0.5 + 0.5 * sin(float(o["age"]) * 12.0)
		ci.draw_circle(at, 17.0 + pulse * 3.0, Color(0.42, 1.0, 0.80, 0.16 + 0.10 * pulse))
		_drop(ci, at, 30.0, rect, 0.95, Color(0.62, 1.0, 0.86))
		ci.draw_circle(at, 3.4, Color(1, 1, 1, 0.92))
		var tgt = o["tgt"]
		if tgt != null and is_instance_valid(tgt):
			var dv: Vector2 = tgt.pos - at
			if dv.length() > 1.0:
				ci.draw_line(at - dv.normalized() * 18.0, at, Color(0.60, 1.0, 0.86, 0.30), 4.0)


# 水弹贴图的基准尺寸跟着「弹丸半径」走，但别让它太小看不清
func _bolt_size() -> float:
	return maxf(4.0, shot_size)
