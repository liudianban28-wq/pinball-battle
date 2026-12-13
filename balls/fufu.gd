extends "res://ball_base.gd"

#  ═══════════════════════════════════════════════════════════════
#  芙芙球
#  · 本体不打人：她靠身边三只水侍打
#  · 开局身体周围自带 3 只召唤物（各带血条）。芙芙一死，三只当场跟着死
#  · 水弹侍（第 1 只）：隔一段时间朝最近的敌人打一轮 5 连水弹，攻速偏慢
#  · 链水侍（第 2 只）：跟芙芙之间始终连着一根链子，绕着芙芙转圈；
#      质量大、血厚，出了链长范围就被拽回来；
#      死亡后原地蓄力 3 秒，然后炸一发范围伤害
#  · 疗水侍（第 3 只）：周期性扔一颗治疗水弹，在芙芙和召唤物之间反复弹射，
#      同一目标被同一颗弹连续奶到会递减；发射的同时朝四周荡一圈水波造成伤害
#  · 召唤物死了不消失，30 秒后在芙芙身边原地复活
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

const SERVANT := preload("res://balls/fufu_servant.gd")

# ── 参数页的折叠分组名（参数页按 group 自动折成可折叠的块）
const G_MINION := "召唤物"
const G_SHOT := "水弹侍"
const G_CHAIN := "链水侍"
const G_HEAL := "疗水侍"

# ── 可调参数 · 召唤物（三只共用的那套）
var servant_count := 3         # 开局几只（超过 3 只就按 弹→链→疗 循环）
var servant_hp := 55.0         # 召唤物血量（链水侍会再乘一个倍率）
var servant_radius := 20.0     # 召唤物半径
var servant_speed := 240.0     # 召唤物移动速度
var servant_mass := 45.0       # 召唤物质量
var servant_contact := 0.0     # 召唤物碰撞伤害（0 = 只靠技能打）
var revive_delay := 30.0       # 召唤物死亡后多久复活（秒）
var servant_spawn_k := 1.25    # 出生/复活时摆开的距离（倍自身半径）
var servant_drift_r := 212.0   # 水弹侍/疗水侍绕着芙芙漂的半径
var servant_drift_speed := 0.35  # 漂移角速度（弧度/秒，0 = 停住不绕）
var servant_start_k := 0.5     # 起手空窗（倍技能间隔，1 = 一出生就满冷却）

# ── 可调参数 · 水弹侍（连射）
var shot_interval := 2.8       # 隔多久打一轮
var shot_count := 5            # 一轮连发几颗
var shot_delay := 0.18         # 连发之间隔多久
var shot_damage := 6.0         # 每颗伤害
var shot_speed := 820.0        # 弹速
var shot_range := 420.0        # 射程（飞这么远还没打到就散）
var shot_size := 7.0           # 弹丸半径
var shot_spread := 0.0         # 散布角（度，0 = 每颗都笔直打向目标）
var shot_turn := 9.0           # 炮口转向速度（弧度/秒，0 = 不跟人）
# 预判提前量：解出「目标匀速跑、弹以定速直线飞」的交汇点再打。
#   0 = 死瞄目标此刻的位置（老行为，打会跑的球基本全空）
#   1 = 算满；> 1 = 提前量加码（追高速目标时能补一点转向迟钝）
# 用户 2026-11-15：「优化芙芙球水弹的索敌现在的太差了」
var shot_lead := 1.0
# 一轮连发锁定同一个人：5 颗都砸它，才打得穿。
#   关掉就退回「每颗弹都重新挑一次最近」——两个敌人距离接近时会来回分
var shot_lock := true

# ── 可调参数 · 链水侍（环绕 + 死亡爆炸）
var chain_hp_mult := 2.2       # 血量倍率（「血条较厚」）
var chain_mass_mult := 2.6     # 质量倍率（「自身质量比较大」）
var rope_len := 170.0          # 链长：出了这个距离就被拽回来
var orbit_speed := 1.1         # 绕芙芙转多快（弧度/秒）
var orbit_ratio := 0.80        # 想待的轨道半径占链长的比例（1 = 绷紧）
var chain_reverse := false     # 反向环绕（跟默认转向反过来）
var chain_follow := true       # 跟着芙芙一起平移：芙芙往哪走轨道就跟到哪（关掉会掉队）
var rope_sag_k := 1.0          # 链子下垂程度（纯视觉，0 = 绷成直线）
var guard_on := true           # 撞上来的敌人把它顶开（链水侍专用）
var guard_push := 0.85         # 顶开之后对方朝外飞的程度（0 = 不管 / 1 = 干脆利落朝外飞）
var boom_delay := 3.0          # 死亡后蓄力多久再炸
var boom_damage := 30.0        # 爆炸伤害
var boom_radius := 165.0       # 爆炸半径

# ── 可调参数 · 疗水侍（弹射治疗 + 水波）
var heal_interval := 4.5       # 隔多久扔一颗治疗水弹
var heal_amount := 8.0         # 每跳回多少血
var heal_bounces := 4          # 一颗弹最多弹几次
var heal_speed := 700.0        # 治疗弹飞行速度
var heal_range := 300.0        # 弹射换目标时的索敌半径（只限制「弹射」，不限制开局锁）
var heal_decay := 0.55         # 同一目标每被奶一次，下一次乘这个（递减）
var heal_self := true          # 疗水侍能不能给自己回血（自己也算一个可奶目标）
var heal_team_first := true    # 队友优先于芙芙和召唤物（关掉就纯按百分比最低选）
var heal_lock_global := true   # 开局锁队友是全场找（关掉就只在索敌范围内找）
var wave_on := true            # 扔治疗弹时顺带放不放水波
var wave_damage := 9.0         # 水波伤害
var wave_radius := 175.0       # 水波半径

# ── 运行时
var _slots: Dictionary = {}    # slot -> 召唤物实例（死了就 erase）
var _revive: Dictionary = {}   # slot -> 还剩几秒复活
var _booms: Array = []         # 待爆的链水侍 {"pos","t","max"}
var _rings: Array = []         # 爆炸/水波的余波光圈 {"pos","r0","r1","t","max","col"}

# 画椭圆用的复用缓冲：每帧现搓 PackedVector2Array 会白扔垃圾
var _ebuf := PackedVector2Array()


func _init() -> void:
	display_name = "芙芙球"
	color = Color("#43b6d8")
	radius = 58.0
	hp = 100.0
	max_hp = 100.0
	mass = 55.0
	travel_speed = 340.0
	contact_damage = 0.0


func has_custom_body() -> bool:
	return true


func on_spawn() -> void:
	_hard_clear()
	_booms.clear()
	_rings.clear()
	# 开局把三只摆出来（不等到第一帧，免得起手空窗）
	for i in maxi(0, int(servant_count)):
		_spawn_servant(i, _slot_angle(i))


# 把这些召唤物从场上直接抹掉，不触发任何死亡回调（重开一局时用）
func _hard_clear() -> void:
	if world != null:
		for k in _slots.keys():
			var m = _slots[k]
			if m != null and world.balls.has(m):
				world.balls.erase(m)
	_slots.clear()
	_revive.clear()


func param_defs() -> Array:
	var d := super.param_defs()
	# ⚠ 同一个 group 的条目必须连在一起写：参数页是顺序扫的，
	#   中途跳出去再跳回来会多出一个同名折叠块。
	d.append_array([
		# ── 召唤物（三只共用）
		{"key": "servant_count", "label": "数量（多出来的按 弹→链→疗 循环）", "type": "num", "min": 0.0, "max": 6.0, "step": 1.0, "group": G_MINION},
		{"key": "servant_hp", "label": "血量（链水侍再乘倍率）", "type": "num", "min": 1.0, "max": 2000.0, "step": 1.0, "group": G_MINION},
		{"key": "servant_radius", "label": "半径", "type": "num", "min": 6.0, "max": 80.0, "step": 1.0, "group": G_MINION},
		{"key": "servant_speed", "label": "移动速度", "type": "num", "min": 20.0, "max": 900.0, "step": 5.0, "group": G_MINION},
		{"key": "servant_mass", "label": "质量", "type": "num", "min": 1.0, "max": 3000.0, "step": 1.0, "group": G_MINION},
		{"key": "servant_contact", "label": "碰撞伤害（只有链水侍有，0 = 只靠技能打）", "type": "num", "min": 0.0, "max": 200.0, "step": 0.5, "group": G_MINION},
		{"key": "revive_delay", "label": "阵亡后多久复活（秒）", "type": "num", "min": 0.0, "max": 120.0, "step": 1.0, "group": G_MINION},
		{"key": "servant_spawn_k", "label": "出生时摆开的距离（倍自身半径）", "type": "num", "min": 0.0, "max": 8.0, "step": 0.05, "group": G_MINION},
		{"key": "servant_drift_r", "label": "漂移半径（弹/疗绕着芙芙转的圈）", "type": "num", "min": 20.0, "max": 900.0, "step": 5.0, "group": G_MINION},
		{"key": "servant_drift_speed", "label": "漂移角速度（弧度/秒，0 = 停住不绕）", "type": "num", "min": 0.0, "max": 6.0, "step": 0.05, "group": G_MINION},
		{"key": "servant_start_k", "label": "起手空窗（倍技能间隔，1 = 一出生就满冷却）", "type": "num", "min": 0.0, "max": 3.0, "step": 0.05, "group": G_MINION},

		# ── 水弹侍
		{"key": "shot_interval", "label": "每轮间隔（秒）", "type": "num", "min": 0.2, "max": 30.0, "step": 0.1, "group": G_SHOT},
		{"key": "shot_count", "label": "一轮连发几颗", "type": "num", "min": 1.0, "max": 15.0, "step": 1.0, "group": G_SHOT},
		{"key": "shot_delay", "label": "连发之间隔多久（秒）", "type": "num", "min": 0.02, "max": 2.0, "step": 0.01, "group": G_SHOT},
		{"key": "shot_damage", "label": "每颗伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.5, "group": G_SHOT},
		{"key": "shot_speed", "label": "弹速", "type": "num", "min": 50.0, "max": 3000.0, "step": 10.0, "group": G_SHOT},
		{"key": "shot_range", "label": "射程（飞这么远还没打到就散）", "type": "num", "min": 40.0, "max": 2000.0, "step": 10.0, "group": G_SHOT},
		{"key": "shot_size", "label": "弹丸半径", "type": "num", "min": 2.0, "max": 40.0, "step": 0.5, "group": G_SHOT},
		{"key": "shot_spread", "label": "散布角（度，0 = 每颗都笔直打向目标）", "type": "num", "min": 0.0, "max": 45.0, "step": 0.5, "group": G_SHOT},
		{"key": "shot_turn", "label": "炮口转向速度（弧度/秒，0 = 不跟人）", "type": "num", "min": 0.0, "max": 40.0, "step": 0.5, "group": G_SHOT},
		{"key": "shot_lead", "label": "★ 预判提前量（0 = 死瞄当前位置）", "type": "num", "min": 0.0, "max": 1.6, "step": 0.05, "group": G_SHOT},
		{"key": "shot_lock", "label": "★ 一轮连发锁定同一目标", "type": "bool", "group": G_SHOT},

		# ── 链水侍
		{"key": "chain_hp_mult", "label": "血量倍率（「血条较厚」）", "type": "num", "min": 0.2, "max": 10.0, "step": 0.1, "group": G_CHAIN},
		{"key": "chain_mass_mult", "label": "质量倍率（「自身质量比较大」）", "type": "num", "min": 0.2, "max": 20.0, "step": 0.1, "group": G_CHAIN},
		{"key": "rope_len", "label": "链长（超出这个距离就被拽回来）", "type": "num", "min": 30.0, "max": 900.0, "step": 5.0, "group": G_CHAIN},
		{"key": "orbit_speed", "label": "环绕速度（弧度/秒）", "type": "num", "min": 0.0, "max": 6.0, "step": 0.1, "group": G_CHAIN},
		{"key": "orbit_ratio", "label": "想待的轨道半径占链长比例（1 = 一直绷紧）", "type": "num", "min": 0.10, "max": 1.0, "step": 0.05, "group": G_CHAIN},
		{"key": "chain_reverse", "label": "反向环绕", "type": "bool", "group": G_CHAIN},
		{"key": "chain_follow", "label": "轨道跟着芙芙一起平移（关掉 = 只在自己圈上慢慢追，会掉队）", "type": "bool", "group": G_CHAIN},
		{"key": "rope_sag_k", "label": "链子下垂（纯视觉，0 = 绷成直线）", "type": "num", "min": 0.0, "max": 3.0, "step": 0.05, "group": G_CHAIN},
		{"key": "guard_on", "label": "撞上来的敌人把它顶开", "type": "bool", "group": G_CHAIN},
		{"key": "guard_push", "label": "顶开后对方朝外飞的程度（0 = 不管 / 1 = 干脆利落）", "type": "num", "min": 0.0, "max": 1.0, "step": 0.05, "group": G_CHAIN},
		{"key": "boom_delay", "label": "阵亡后蓄力几秒再炸", "type": "num", "min": 0.0, "max": 20.0, "step": 0.1, "group": G_CHAIN},
		{"key": "boom_damage", "label": "爆炸伤害", "type": "num", "min": 0.0, "max": 500.0, "step": 1.0, "group": G_CHAIN},
		{"key": "boom_radius", "label": "爆炸半径", "type": "num", "min": 10.0, "max": 900.0, "step": 5.0, "group": G_CHAIN},

		# ── 疗水侍
		{"key": "heal_interval", "label": "每颗间隔（秒）", "type": "num", "min": 0.2, "max": 30.0, "step": 0.1, "group": G_HEAL},
		{"key": "heal_amount", "label": "每跳回多少血", "type": "num", "min": 0.0, "max": 200.0, "step": 0.5, "group": G_HEAL},
		{"key": "heal_bounces", "label": "一颗弹最多弹几次", "type": "num", "min": 0.0, "max": 12.0, "step": 1.0, "group": G_HEAL},
		{"key": "heal_speed", "label": "治疗弹飞行速度", "type": "num", "min": 50.0, "max": 3000.0, "step": 10.0, "group": G_HEAL},
		{"key": "heal_lock_global", "label": "开局锁队友是全场找（关掉 = 只在下面那个半径里找）", "type": "bool", "group": G_HEAL},
		{"key": "heal_range", "label": "弹射索敌半径（只限制弹射，不限制开局锁）", "type": "num", "min": 40.0, "max": 2000.0, "step": 10.0, "group": G_HEAL},
		{"key": "heal_decay", "label": "同目标递减（每被奶一次乘这个）", "type": "num", "min": 0.0, "max": 1.0, "step": 0.05, "group": G_HEAL},
		{"key": "heal_self", "label": "疗水侍能给自己回血", "type": "bool", "group": G_HEAL},
		{"key": "heal_team_first", "label": "队友优先于芙芙和召唤物（关掉 = 纯按百分比最低选）", "type": "bool", "group": G_HEAL},
		{"key": "wave_on", "label": "扔治疗弹时顺带放水波", "type": "bool", "group": G_HEAL},
		{"key": "wave_damage", "label": "水波伤害", "type": "num", "min": 0.0, "max": 200.0, "step": 0.5, "group": G_HEAL},
		{"key": "wave_radius", "label": "水波半径", "type": "num", "min": 10.0, "max": 900.0, "step": 5.0, "group": G_HEAL},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  召唤物调度
# ═══════════════════════════════════════════════════════════════

# 打不出伤害的「自己人」：自己的三只水侍 + 同队（给 main.damage 用）
func is_friendly(other) -> bool:
	if other != null and other != self and other.is_minion and other.minion_master == self:
		return true
	return is_ally(other)


# 第 i 只摆在哪：开局三只平均分在芙芙周围
func _slot_angle(i: int) -> float:
	var n: int = maxi(1, int(servant_count))
	return -PI * 0.5 + TAU * float(i) / float(n)


func _spawn_servant(slot: int, a: float) -> void:
	if world == null:
		return
	var m = SERVANT.new()
	m.is_minion = true
	m.minion_master = self
	m.team = team
	m.slot = slot
	m.kind = slot % 3
	m.orbit_a = a
	# 单双数反向转，三只不会挤成一坨
	m.orbit_dir = 1.0 if slot % 2 == 0 else -1.0
	# ⚠ 先灌数值再造：spawn_minion 会立刻调 on_spawn()，那里面就要用到这些
	m.setup_from(self)
	# ⚠ 摆开一点：芙芙本体是一整张头像贴图，宽到 半径 ×1.38，
	#   水侍贴太近会直接压在她脸上（试过 1.15，三只全糊在脸上）
	var edge: float = radius * HEAD_SCALE + m.radius * maxf(0.0, servant_spawn_k)
	m.pos = pos + Vector2(cos(a), sin(a)) * edge
	m.vel = Vector2(cos(a), sin(a)) * m.travel_speed
	world.spawn_minion(m)
	_slots[slot] = m


# 芙芙死了：三只当场跟着死（不走 30 秒复活）
# ⚠ 伤害来源必须传 null：水侍跟她同队，传 self 会被 main.damage() 的
#   「无友伤」拦下来，三只根本掉不了血
func _kill_all_servants() -> void:
	for k in _slots.keys():
		var m = _slots[k]
		if m != null and m.alive and world != null:
			world.damage(m, m.hp + 1.0, null)
	_slots.clear()
	_revive.clear()


# 召唤物阵亡回调（main._finish_death 对 is_minion 的分支会走到这里）
func on_minion_died(m, _killer) -> void:
	var slot: int = int(m.slot)
	_slots.erase(slot)
	# 链水侍：尸体原地蓄力，到点炸一发
	if int(m.kind) == SERVANT.KIND_CHAIN and boom_damage > 0.0:
		_booms.append({"pos": m.pos, "t": maxf(boom_delay, 0.01), "max": maxf(boom_delay, 0.01)})
	# 排队复活。芙芙自己已经死了就不用排了
	if alive and revive_delay > 0.0:
		_revive[slot] = revive_delay


# 芙芙被致命一击：先把三只带走，再照常死（return false = 不接管自己的死亡）
func on_lethal() -> bool:
	_kill_all_servants()
	# ⚠ 链水侍的蓄爆是靠 update 走的，人一死 update 就停了 —— 这里当场把它们点掉，
	#   不然那几个水球会永远挂在天上（画得出来、永远不炸）
	if not _booms.is_empty():
		var pend: Array = _booms
		_booms = []
		for e in pend:
			_boom_at(e["pos"])
	return false


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

func update(dt: float) -> void:
	super.update(dt)
	# ⚠ 技能节奏（爆炸引信 / 召唤物复活）要过 rate_mult()：被冻住就慢下来。
	#   水环 `_tick_rings` 是纯视觉，照旧吃真实 dt —— 别让画面也跟着冻住
	var sdt: float = dt * rate_mult()
	_tick_booms(sdt)
	_tick_rings(dt)
	if not alive:
		return
	_tick_revive(sdt)


func _tick_revive(dt: float) -> void:
	if _revive.is_empty():
		return
	for k in _revive.keys().duplicate():
		var t: float = float(_revive[k]) - dt
		if t <= 0.0:
			_revive.erase(k)
			# 复活点跟着芙芙走：老位置早就不在原地了
			_spawn_servant(int(k), _slot_angle(int(k)) + randf_range(-0.35, 0.35))
		else:
			_revive[k] = t


func _tick_booms(dt: float) -> void:
	if _booms.is_empty():
		return
	var keep: Array = []
	for e in _booms:
		e["t"] = float(e["t"]) - dt
		if float(e["t"]) > 0.0:
			keep.append(e)
			continue
		_boom_at(e["pos"])
	_booms = keep


func _boom_at(at: Vector2) -> void:
	_rings.append({"pos": at, "r0": boom_radius * 0.2, "r1": boom_radius * 1.15,
		"t": 0.45, "max": 0.45, "col": Color(0.55, 0.90, 1.0)})
	if world == null or boom_damage <= 0.0:
		return
	note_skill_cast()
	for o in foe_pool():
		if o == self or o.is_gone():
			continue
		if o.is_minion and o.minion_master == self:
			continue
		if is_ally(o):
			continue
		if at.distance_to(o.pos) <= boom_radius + o.hit_radius():
			# ⚠ 伤害记在芙芙头上：召唤物不进结算表，记它自己等于白打
			world.damage(o, boom_damage, self)


func _tick_rings(dt: float) -> void:
	if _rings.is_empty():
		return
	var keep: Array = []
	for r in _rings:
		r["t"] = float(r["t"]) - dt
		if float(r["t"]) > 0.0:
			keep.append(r)
	_rings = keep


# 疗水侍放水波时也会往这里塞一圈（这样全场所有水波都用同一套画法）
func add_ring(at: Vector2, r1: float, col: Color) -> void:
	_rings.append({"pos": at, "r0": 10.0, "r1": r1, "t": 0.42, "max": 0.42, "col": col})


# ═══════════════════════════════════════════════════════════════
#  绘制 · 水史莱姆 + 帽子
# ═══════════════════════════════════════════════════════════════

func _ell(ci, c: Vector2, rx: float, ry: float, col: Color, n := 24) -> void:
	if _ebuf.size() != n:
		_ebuf.resize(n)
	for i in n:
		var a: float = TAU * float(i) / float(n)
		_ebuf[i] = Vector2(c.x + cos(a) * rx, c.y + sin(a) * ry)
	ci.draw_colored_polygon(_ebuf, col)


func _star(ci, c: Vector2, r: float, inner: float, n: int, rot: float, col: Color) -> void:
	var pts := PackedVector2Array()
	var m: int = n * 2
	for i in m:
		var a: float = rot + TAU * float(i) / float(m)
		var rr: float = r if i % 2 == 0 else r * inner
		pts.append(Vector2(c.x + cos(a) * rr, c.y + sin(a) * rr))
	ci.draw_colored_polygon(pts, col)


const HEAD := preload("res://balls/art/fufu/head.png")
const HEAD_SCALE := 1.38    # 贴图边长 = 半径 × 2 × 这个（比球大一圈，帽子和呆毛才不挤）
const HEAD_LIFT := 0.06     # 往上挪多少（× 半径），让脸落在球心上


func draw_extra(ci, _font) -> void:
	var r: float = radius

	# ── 头像：直接用原图抠出来的贴图，一笔都不画
	#   用户 2026-11-14：「这是你之前做出来了我给你的素材原图，但是我现在看到的是[手绘的那版]」
	#   所以球身 = 原图，见 _工具/抠芙芙头像.py → balls/art/fufu/head.png
	var side: float = r * 2.0 * HEAD_SCALE
	var at: Vector2 = pos + Vector2(-side * 0.5, -side * 0.5 - r * HEAD_LIFT)
	ci.draw_texture_rect_region(HEAD, Rect2(at, Vector2(side, side)),
		Rect2(Vector2.ZERO, HEAD.get_size()))

	# 被打了闪一下（跟别的球一致）
	if flash > 0.02:
		ci.draw_circle(pos, r * 0.90, Color(1, 1, 1, flash * 0.22))

	# ── 还没炸的链水侍：地上画个蓄力水球 + 收缩的警告圈
	for e in _booms:
		var k: float = 1.0 - clampf(float(e["t"]) / maxf(float(e["max"]), 0.001), 0.0, 1.0)
		var at2: Vector2 = e["pos"]
		ci.draw_arc(at2, boom_radius, 0.0, TAU, 48, Color(0.55, 0.90, 1.0, 0.20 + 0.45 * k),
			maxf(2.0, 3.0 + 5.0 * k))
		ci.draw_circle(at2, boom_radius * (0.16 + 0.30 * k), Color(0.62, 0.92, 1.0, 0.28 + 0.35 * k))
		ci.draw_circle(at2, boom_radius * 0.10 * (1.0 + 0.6 * k), Color(1, 1, 1, 0.55 + 0.35 * k))

	# ── 余波光圈（爆炸 / 水波共用）
	for rg in _rings:
		var t: float = clampf(1.0 - float(rg["t"]) / maxf(float(rg["max"]), 0.001), 0.0, 1.0)
		var rr: float = lerpf(float(rg["r0"]), float(rg["r1"]), t)
		var c: Color = rg["col"]
		ci.draw_arc(rg["pos"], rr, 0.0, TAU, 48, Color(c.r, c.g, c.b, 0.65 * (1.0 - t)),
			maxf(2.0, 14.0 * (1.0 - t)))
		ci.draw_arc(rg["pos"], rr * 0.72, 0.0, TAU, 40, Color(c.r, c.g, c.b, 0.32 * (1.0 - t)),
			maxf(1.5, 7.0 * (1.0 - t)))


# ═══════════════════════════════════════════════════════════════
#  下面是【手绘 Q 版头像】那一套画法 —— 现在【不再调用】
#  用户 2026-11-14 明确要「原图的头像」，球身已改成贴图（见上面 draw_extra）。
#  代码留着，是想换回来时把 draw_extra 里那两行换回 `_draw_portrait(ci, pos, radius)` 就行。
# ═══════════════════════════════════════════════════════════════

const C_HAIR := Color("#eaf3fc")
const C_HAIR_SH := Color("#c6d8ea")
const C_HAIR_BL := Color("#a8cfeb")
const C_SKIN := Color("#fdf9f7")
const C_NAVY := Color("#2a3072")
const C_NAVY2 := Color("#3d4aa4")
const C_BAND := Color("#5b74d2")
const C_GOLD := Color("#e9d9ad")
const C_GOLD_D := Color("#bb9a5e")
const C_EYE := Color("#2f78c4")
const C_EYE_L := Color("#86d8f7")
const C_LASH := Color("#39405c")


# Array[Vector2] → PackedVector2Array，写形状时省一堆样板
func _poly(ci, pts: Array, col: Color) -> void:
	var a := PackedVector2Array()
	for v in pts:
		a.append(v)
	ci.draw_colored_polygon(a, col)


# 旋转过的椭圆（帽檐、发束用）
func _rot_ell(ci, c: Vector2, rx: float, ry: float, ang: float, col: Color, n := 22) -> void:
	if _ebuf.size() != n:
		_ebuf.resize(n)
	var ca: float = cos(ang)
	var sa: float = sin(ang)
	for i in n:
		var a: float = TAU * float(i) / float(n)
		var x: float = cos(a) * rx
		var y: float = sin(a) * ry
		_ebuf[i] = Vector2(c.x + x * ca - y * sa, c.y + x * sa + y * ca)
	ci.draw_colored_polygon(_ebuf, col)


# 绕 origin 旋转的一组相对点
func _rot_poly(ci, pts: Array, origin: Vector2, ang: float, col: Color) -> void:
	var ca: float = cos(ang)
	var sa: float = sin(ang)
	var out := PackedVector2Array()
	for v in pts:
		var q: Vector2 = v
		out.append(Vector2(origin.x + q.x * ca - q.y * sa, origin.y + q.x * sa + q.y * ca))
	ci.draw_colored_polygon(out, col)


# 一头粗一头细的发丝：沿线两边各铺一条边，拼成一个多边形
func _taper(ci, pts: Array, hw0: float, hw1: float, col: Color) -> void:
	var n: int = pts.size()
	if n < 2:
		return
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in n:
		var t: float = float(i) / float(n - 1)
		var hw: float = lerpf(hw0, hw1, t)
		var dir: Vector2
		if i == 0:
			dir = pts[1] - pts[0]
		elif i == n - 1:
			dir = pts[n - 1] - pts[n - 2]
		else:
			dir = pts[i + 1] - pts[i - 1]
		if dir.length() < 0.0001:
			dir = Vector2.UP
		dir = dir.normalized()
		var perp := Vector2(-dir.y, dir.x)
		left.append(pts[i] + perp * hw)
		right.append(pts[i] - perp * hw)
	var poly := PackedVector2Array()
	poly.append_array(left)
	for i in range(right.size() - 1, -1, -1):
		poly.append(right[i])
	ci.draw_colored_polygon(poly, col)


func _draw_portrait(ci, p: Vector2, r: float) -> void:
	# ① 整个球就是头发：球形的剪影直接当发型，不用另描轮廓
	_ell(ci, p, r, r * 0.98, C_HAIR)
	_ell(ci, p + Vector2(r * 0.20, r * 0.24), r * 0.86, r * 0.78,
		Color(C_HAIR_SH, 0.55), 26)

	# ② 脸
	_ell(ci, p + Vector2(0.0, r * 0.14), r * 0.58, r * 0.50, C_SKIN, 28)

	# ③ 两侧长发（压在脸边上，做出「头发包脸」）
	for s in [-1.0, 1.0]:
		_ell(ci, p + Vector2(r * 0.55 * s, r * 0.18), r * 0.21, r * 0.45, C_HAIR, 20)
		_ell(ci, p + Vector2(r * 0.60 * s, r * 0.34), r * 0.12, r * 0.30,
			Color(C_HAIR_SH, 0.85), 18)
		_ell(ci, p + Vector2(r * 0.58 * s, r * 0.52), r * 0.09, r * 0.13,
			Color(C_HAIR_BL, 0.75), 16)

	# ④ 刘海：三撮
	_poly(ci, [
		p + Vector2(-r * 0.56, -r * 0.06), p + Vector2(-r * 0.16, -r * 0.26),
		p + Vector2(-r * 0.10, r * 0.16), p + Vector2(-r * 0.44, r * 0.14),
	], C_HAIR)
	_poly(ci, [
		p + Vector2(r * 0.16, -r * 0.26), p + Vector2(r * 0.56, -r * 0.04),
		p + Vector2(r * 0.44, r * 0.16), p + Vector2(r * 0.08, r * 0.10),
	], C_HAIR)
	_poly(ci, [
		p + Vector2(-r * 0.22, -r * 0.30), p + Vector2(r * 0.10, -r * 0.32),
		p + Vector2(r * 0.04, r * 0.02), p + Vector2(-r * 0.16, r * 0.06),
	], C_HAIR)
	ci.draw_line(p + Vector2(-r * 0.16, r * 0.02), p + Vector2(-r * 0.22, -r * 0.28),
		Color(C_HAIR_SH, 0.90), maxf(1.5, r * 0.035))
	ci.draw_line(p + Vector2(r * 0.06, r * 0.06), p + Vector2(r * 0.14, -r * 0.28),
		Color(C_HAIR_SH, 0.90), maxf(1.5, r * 0.030))

	# ⑤ 呆毛：头顶那根往上卷的
	_taper(ci, [
		p + Vector2(-r * 0.10, -r * 0.70),
		p + Vector2(-r * 0.30, -r * 0.96),
		p + Vector2(-r * 0.56, -r * 1.02),
		p + Vector2(-r * 0.72, -r * 0.86),
	], maxf(2.0, r * 0.075), maxf(1.2, r * 0.022), C_HAIR)
	ci.draw_line(p + Vector2(-r * 0.14, -r * 0.72), p + Vector2(-r * 0.54, -r * 0.96),
		Color(C_HAIR_SH, 0.55), maxf(1.0, r * 0.025))

	# ⑥ 眼睛
	for s in [-1.0, 1.0]:
		var ec: Vector2 = p + Vector2(r * 0.25 * s, r * 0.06)
		_ell(ci, ec, r * 0.155, r * 0.185, Color("#ffffff"), 22)
		_ell(ci, ec + Vector2(0.0, r * 0.01), r * 0.105, r * 0.150, C_EYE, 22)
		_ell(ci, ec + Vector2(0.0, r * 0.05), r * 0.075, r * 0.095, C_EYE_L, 20)
		_ell(ci, ec + Vector2(0.0, -r * 0.01), r * 0.042, r * 0.070, Color("#1b3f79"), 16)
		ci.draw_circle(ec + Vector2(-r * 0.045, -r * 0.065), r * 0.040, Color(1, 1, 1, 0.96))
		ci.draw_circle(ec + Vector2(r * 0.035, r * 0.070), r * 0.020, Color(1, 1, 1, 0.80))
		ci.draw_arc(ec, r * 0.160, PI * 1.06, PI * 1.94, 16, C_LASH, maxf(2.0, r * 0.040))
		_ell(ci, p + Vector2(r * 0.44 * s, r * 0.28), r * 0.10, r * 0.045,
			Color(1.0, 0.68, 0.74, 0.45), 14)

	# ⑦ 嘴：张开的笑
	_poly(ci, [
		p + Vector2(-r * 0.075, r * 0.315), p + Vector2(r * 0.075, r * 0.315),
		p + Vector2(r * 0.030, r * 0.395), p + Vector2(-r * 0.030, r * 0.395),
	], Color("#8d3352"))
	_ell(ci, p + Vector2(0.0, r * 0.372), r * 0.038, r * 0.020, Color("#f393aa"), 12)

	# ⑧ 领子：贴着球底的一圈深蓝（用两段圆弧围成，别画成方块，会戳出球外）
	var seg := 14
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in seg + 1:
		var a: float = deg_to_rad(22.0 + 136.0 * float(i) / float(seg))
		var u := Vector2(cos(a), sin(a))
		outer.append(p + u * (r * 0.99))
		inner.append(p + u * (r * 0.56))
	var band := PackedVector2Array()
	band.append_array(outer)
	for i in range(inner.size() - 1, -1, -1):
		band.append(inner[i])
	ci.draw_colored_polygon(band, C_NAVY)
	# 领口那道亮蓝 + 中间一小块白色衬里
	ci.draw_arc(p, r * 0.575, deg_to_rad(22.0), deg_to_rad(158.0), 20, C_BAND, maxf(1.5, r * 0.055))
	_poly(ci, [
		p + Vector2(-r * 0.26, r * 0.60), p + Vector2(0.0, r * 0.86),
		p + Vector2(r * 0.26, r * 0.60),
	], Color("#eaf3fc"))

	_draw_hat(ci, p, r)


# 帽子：深蓝礼帽（帽筒 + 亮蓝帽带 + 帽檐）+ 帽顶金冠。整体往右歪一点，才有戴上去的感觉
func _draw_hat(ci, p: Vector2, r: float) -> void:
	var ang := -0.16
	var o: Vector2 = p + Vector2(r * 0.06, -r * 0.50)
	var ca: float = cos(ang)
	var sa: float = sin(ang)

	# 帽檐（先画，压在帽筒底下）
	_rot_ell(ci, o + Vector2(0.0, r * 0.07), r * 0.82, r * 0.20, ang, C_NAVY2, 26)
	_rot_ell(ci, o + Vector2(0.0, r * 0.04), r * 0.82, r * 0.17, ang, C_NAVY, 26)

	# 帽筒
	_rot_poly(ci, [
		Vector2(-r * 0.44, r * 0.02), Vector2(r * 0.44, r * 0.02),
		Vector2(r * 0.35, -r * 0.40), Vector2(-r * 0.34, -r * 0.43),
	], o, ang, C_NAVY)
	# 左侧受光
	_rot_poly(ci, [
		Vector2(-r * 0.44, r * 0.02), Vector2(-r * 0.16, r * 0.02),
		Vector2(-r * 0.12, -r * 0.42), Vector2(-r * 0.34, -r * 0.43),
	], o, ang, C_NAVY2)
	# 帽带
	_rot_poly(ci, [
		Vector2(-r * 0.455, r * 0.03), Vector2(r * 0.455, r * 0.03),
		Vector2(r * 0.435, -r * 0.13), Vector2(-r * 0.435, -r * 0.13),
	], o, ang, C_BAND)

	# ── 帽顶金冠
	var g: Vector2 = o + Vector2(-r * 0.02 * ca + r * 0.44 * sa, -r * 0.02 * sa - r * 0.44 * ca)
	_rot_poly(ci, [
		Vector2(-r * 0.25, r * 0.04), Vector2(r * 0.25, r * 0.04),
		Vector2(r * 0.22, -r * 0.10), Vector2(-r * 0.22, -r * 0.10),
	], g, ang, C_GOLD)
	# 三根尖
	for i in 3:
		var cx: float = -r * 0.15 + r * 0.15 * float(i)
		var tip: float = -r * 0.30 if i != 1 else -r * 0.36
		_rot_poly(ci, [
			Vector2(cx - r * 0.065, -r * 0.09), Vector2(cx + r * 0.065, -r * 0.09),
			Vector2(cx, tip),
		], g, ang, C_GOLD)
		var tp: Vector2 = Vector2(g.x + cx * ca - tip * sa, g.y + cx * sa + tip * ca)
		ci.draw_circle(tp, maxf(1.4, r * 0.030), C_GOLD_D)
	# 冠上的宝石
	_rot_poly(ci, [
		Vector2(-r * 0.10, -r * 0.02), Vector2(0.0, -r * 0.07),
		Vector2(r * 0.10, -r * 0.02), Vector2(0.0, r * 0.03),
	], g, ang, C_EYE)

	# ⚠ 蓄爆警告圈 / 余波光圈【不在这里】——它们在 draw_extra 里。
	#   这一版曾经把那段误粘到本函数末尾，换成贴图之后差点跟着一起丢掉。


# ═══════════════════════════════════════════════════════════════
#  状态与图鉴
# ═══════════════════════════════════════════════════════════════

func phase_text() -> String:
	var live: int = _slots.size()
	var s := "水侍 %d/%d" % [live, maxi(0, int(servant_count))]
	if not _revive.is_empty():
		var soon := INF
		for k in _revive:
			soon = minf(soon, float(_revive[k]))
		s += " ｜ 复活 %.0fs" % soon
	if not _booms.is_empty():
		s += " ｜ 蓄爆 %.1fs" % float(_booms[0]["t"])
	return s


# 数据栏的「技能冷却」：芙芙本体不放技能，她的技能就是三只水侍，
# 所以把水弹 / 治疗各自下一发还剩多久搬上来。
# 带 color 的那条，main 会在名字前面点一个同色小圆点，一眼看出是谁的技能。
# 链水侍没有冷却（纯公转 + 被动顶人），活着的时候钉一条「撞击」占位，
# 好把它的血条显示出来；它死了进蓄爆倒计时，那时候换成「自爆」那一条。
# ⚠ 每条带 hp / max_hp（用户 2026-11-15：「芙芙球下方也显示召唤物的血条，
#   厚度介于芙芙球和 cd 条之间」）。main 见到 hp 就会在名字下面多画一条
#   13 高的血条（球本体 22，CD 条 5，正好夹在中间）。
func hud_skills() -> Array:
	if not alive:
		return []
	var out: Array = []
	var keys: Array = _slots.keys()
	keys.sort()          # 按槽位排，免得同一局里两条技能的上下顺序来回跳
	for k in keys:
		var m = _slots[k]
		if m == null or not m.alive:
			continue
		var left: float = maxf(0.0, float(m.cool_t))
		var col: Color = m.color
		if int(m.kind) == SERVANT.KIND_SHOT:
			var row := {"name": "水弹侍 · 水弹", "left": left,
				"total": maxf(shot_interval, 0.05), "color": col,
				"hp": m.hp, "max_hp": m.max_hp}
			# 射程里没人时它不会白喷一轮（见 _update_shot 的注释），
			# 这时右侧写「无目标」而不是「就绪」，免得看起来像卡住了
			if m.no_target and int(m.burst_left) <= 0:
				row["note"] = "无目标"
			out.append(row)
		elif int(m.kind) == SERVANT.KIND_HEAL:
			out.append({"name": "疗水侍 · 治疗", "left": left,
				"total": maxf(heal_interval, 0.05), "color": col,
				"hp": m.hp, "max_hp": m.max_hp})
		elif int(m.kind) == SERVANT.KIND_CHAIN:
			# 链水侍没有技能条可转，但血条要看得到，所以留一条只有血条的
			# （no_bar：main 见到它就跳过下面那条 CD 条，不画一条假的进度）
			out.append({"name": "链水侍 · 撞击", "note": "被动",
				"color": col, "no_bar": true,
				"hp": m.hp, "max_hp": m.max_hp})
	if not _booms.is_empty():
		out.append({"name": "链水侍 · 自爆", "left": float(_booms[0]["t"]),
			"total": maxf(boom_delay, 0.1), "color": Color(1.0, 0.55, 0.3)})
	# 有召唤物在等复活的时候，把最短那个复活倒计时也列出来
	if not _revive.is_empty():
		var soon := INF
		for k in _revive:
			soon = minf(soon, float(_revive[k]))
		out.append({"name": "复活", "left": soon, "total": maxf(revive_delay, 0.1)})
	return out


func codex_intro() -> String:
	return "不打人的指挥家。身边常驻三只水侍：一只连射水弹，一只绕着她转并在阵亡后自爆，一只反复奶全队顺带荡出水波。"


func codex_points() -> Array:
	return [
		"开局身边自带 3 只水侍，各自有血条（自己被打死也会打它们）",
		"水弹侍：每轮 5 连水弹打最近的敌人，攻速偏慢，靠数量压人",
		"链水侍：始终被一根链子拴在芙芙身边绕圈（只绕，不追人），芙芙走到哪轨道就跟到哪；质量大血厚，谁撞上来就被它顶出去；死了蓄力 3 秒后炸一发范围伤害",
		"疗水侍：治疗水弹在芙芙和召唤物之间弹射，同一目标连续被奶会递减；发射时朝四周荡一圈水波",
		"芙芙阵亡 → 三只当场跟着死；召唤物单独阵亡 → 30 秒后在芙芙身边复活",
	]
