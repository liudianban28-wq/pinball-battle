extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  宇宙球
#  · 边跑边蓄力，蓄满 → 锁定场上最近的敌人，朝它射一颗奇点炸弹
#  · 一发技能走完是四步：【发射】→【命中后原地固定】→【持续拉扯】→【爆炸】
#    三段伤害：① 发射命中那一下 ② 拉扯期间按节拍的持续伤害 ③ 爆炸那一下
#  · 炸弹命中敌人：先吃一发直接伤害（①），然后在【命中点原地】留下一个奇点
#  · 奇点：按 dot_tick 的节拍对范围内所有敌人结算持续伤害（②），
#    并且一直把范围内的敌人【往中心拽】（力度由质量决定，见 escape_mass），
#    存在 dot_time 秒之后爆炸，炸一圈（③）
#  · 炸弹撞墙 / 撞到法战球的屏障：不落奇点，当场直接爆
#  · 每隔 shield_cd 秒在自身周围张开一层【次数护盾】：能整下吞掉 shield_hits 次伤害，
#    不叠加、不自然消失（打光次数才碎）。护盾比本体大一圈，而且是实心的：
#    别的球会被它顶开，不会穿进来
#    ⚠ 只有「真的造成伤害」的那一下才算次数：一个本体碰撞伤害为 0 的球撞上来，
#      次数一点不掉（因为那种情况压根不会调 world.damage）
#  数值全部在游戏里的参数界面调，不用改代码
#
#  ── 外观（2026-11-01 重做） ──────────────────────────────────────
#  ⚠⚠ 只改【球体本身】。奇点、炸弹、爆炸、护盾这些技能特效**一个像素都没动**
#    （用户 2026-11-01 明确要求：「只改变球的外观，不改变技能特效和其他」）。
#    机制、判定范围、数值也全部原样。
#  · 本体自带外形（`has_custom_body`）：一颗【黑洞】——
#    纯黑的视界 + 一圈斜着的吸积盘（后半被视界挡住 → 暗、细；前半盖在视界前面 → 亮、粗）。
#    ⚠ 这个前后遮挡是它像黑洞的全部关键，少了就只是一圈发光的椭圆环。
#    视界外留一圈深紫球体，不然它在场上没有轮廓；亮边要够粗够亮，
#    不然纯黑视界会跟深色背景糊在一起。
#  · 蓄力时吸积盘转得更快、视界外浮出一圈收紧的紫环；发射瞬间球身炸开一圈光。
# ═══════════════════════════════════════════════════════════════

# ── 爆炸特效：pixelfx · explosions/034_plasma-explosion ─────────
#   ⚠⚠⚠ 先说**别再走的那条路**：最初用用户给的 `scifi/140_emp-blast`，
#      那是【侧面低视角拍的半圆罩】（罩内一道道水平扫描线、最底下一条赤道线）。
#      按「半球罩从上看就是底圆」烘成圆盘之后，罩内的水平线全变成一圈圈**同心环** ——
#      大、亮、密，铺满半个场地，就是一团光污染（用户原话：「你这适配了什么，光污染吗」）。
#      根子在素材本身是「护盾罩」不是「爆炸」：俯视化之后必然是声呐环，调参救不回来。
#      手动压扁 / 居中 / 镜像拼球四版全废。`_工具/烘emp俯视.py` 留着但**不接进绘制**。
#
#   现在这张：等离子爆炸本来就是【径向对称】的 —— 白热核心、外扩的虚线冲击环、
#      往外崩的火花，从任何角度看都一样，**根本不需要做视角适配**，正对落点铺一张就对。
#      颜色又正好是紫 + 青白，跟奇点的紫色漩涡是一套。
#   52 帧、单帧 224×200、一行 7 张、源速 30fps。只用前 30 帧：
#      第 16 帧之后只剩一小团残云，第 38 帧开始是往下掉的碎屑（俯视里「往下掉」是错的）。
const TEX_BLAST := preload("res://特效/sheets/explosions/034_plasma-explosion.png")
const FX_FW := 224.0
const FX_FH := 200.0
const FX_COLS := 7
# 主冲击环在源图里的半径（`_工具/量等离子爆炸.py` + 实拍对齐：
# 素材最外圈那圈散落的小点会飞到 97px，真正「一环」在 ~68px 处，拿它当基准）
# 用它换算，blast_radius 改了光圈就跟着改，一眼能读出伤害范围
const FX_VIS_R := 68.0
const FX_END := 30
const FX_TOTAL := 52

# ── 外观配色（2026-11-01 重做） ──────────────────────────────────
#   ⚠ 只有本体这几色。奇点 / 炸弹 / 护盾 / 爆炸的颜色一个都没动。
const BODY_EDGE := Color("#2e2468")      # 球体底盘：深紫
const ACCENT := Color("#b98cff")         # 蓄力环

# 发射瞬间那圈光（纯视觉，长在球身上）
var fire_flash := 0.0

# ── 可调参数 · 奇点炸弹
var bomb_cd := 4.0          # 两发之间隔多久（从发射那一刻算起）
var charge_time := 1.6      # 蓄力要多久（蓄力期间照常移动）
var bomb_speed := 560.0     # 炸弹飞行速度
var bomb_size := 0.34       # 炸弹多大（本体半径的倍数）
var bomb_hit_damage := 3.0  # 命中那一下的直接伤害
var dot_damage := 1.2       # 奇点 · 每跳伤害
var dot_tick := 0.5         # 奇点 · 每跳间隔（秒）
var dot_time := 2.0         # 奇点 · 存在多久后爆炸
var dot_radius := 130.0     # 奇点 · 持续伤害半径（也是拉扯的作用半径）
# ── 拉扯（按质量） ──
# 口径：拽速和球【自己的行进速度】做减法。
#   拽速 = 球的 travel_speed × (escape_mass × pull_scale / 球的质量)
# 于是：质量 = escape_mass 的球，拽速正好等于它自己的速度 → 朝外走净位移为 0（刚好走不动）；
#       更重的拽速低于自身速度 → 能慢慢挪出去；
#       更轻的被反向拖进来，质量越小越快。
# ⚠ 用「相对自己速度的倍率」而不是固定 px/秒：球速从 200 到 600 差三倍，
#   固定数值没法让「80 = 平衡点」对每颗球都成立
# ⚠ 倍率封顶 PULL_RATIO_MAX：不然质量 1 的音速球会算出天文数字
var escape_mass := 80.0     # 平衡点质量（这个质量的球朝外走刚好被拽住）
var pull_scale := 1.0       # 整体强度；调到 1.2 等于把平衡点挪到 96，更多球被拽进来
var pull_stop_r := 45.0     # 内圈停手半径：离中心这么近就不再往里拽
const PULL_RATIO_MAX := 2.0
var blast_damage := 5.0     # 爆炸伤害
var blast_radius := 190.0   # 爆炸半径（同时也决定光圈的直径）
var blast_fx_scale := 1.0   # 爆炸特效大小（相对爆炸半径）
var blast_fx_fps := 50.0    # 爆炸播放速度（帧/秒，源速 30；越大越快）

# ── 可调参数 · 次数护盾 ─────────────────────────────────────────
# ⚠ 次数护盾这套机制本体在 ball_base.gd（基类），
#   因为宇宙球刷盾时要把盾【套给队友】——队友是别的球的脚本。
#   ⚠ `shield_scale` / `shield_charges` / `shield_max` / `shield_flash`
#     也在基类声明，这里**不要重复声明**（重复会 shadow，行为会打架）。
var shield_cd := 6.0          # 每隔多少秒张一次盾
var shield_hits := 5.0        # 一层盾能吞几次伤害（**没队友时**）
var shield_hits_team := 3.0   # 有队友时降到几次（自己也降到这个数）
# ⚠ 队友身上的盾：跟宇宙球自己一样，**队友原本半径的 1.65 倍**。
#   ⚠ 用「保底倍数」而不是「额外加多少」：队友自己那个 shield_scale 参数
#     （队友要是另一个宇宙球，他也有 1.65）照样说话，
#     两个宇宙球组队时队友的盾还是 1.65 倍，不会变成 1.65+1.65。
#   ⚠ 跟着队友自己的 radius 走 → 队友变胖（钢卷那种会长大的）盾也跟着变大。
const ALLY_SHIELD_SCALE := 1.65

# ── 运行时状态
var charge_t := 0.0         # 这一轮蓄力攒了多久
var bombs: Array = []       # 飞在空中的奇点炸弹
var dots: Array = []        # 留在地上的奇点
var blasts: Array = []      # 正在播的爆炸特效
var target = null           # 当前锁定的目标（只是画面用，发射瞬间才重新取）

var shield_t := 0.0         # 距下一层盾已经攒了多久（碎了才归零）


func _init() -> void:
	display_name = "宇宙球"
	color = Color("#2a2350")
	radius = 62.0
	hp = 100.0
	max_hp = 100.0
	mass = 70.0
	travel_speed = 430.0
	contact_damage = 0.8
	# ⚠ 盾的胀大倍数在基类里（shield_scale），这里给宇宙球自己的默认值。
	#   它同时也是参数页里的可调项（param_defs 里那条），读档会覆盖这里。
	shield_scale = 1.65


func on_spawn() -> void:
	charge_t = 0.0
	bombs.clear()
	dots.clear()
	blasts.clear()
	target = null
	# 护盾从 0 开始攒：开战 shield_cd 秒之后才有第一层
	shield_charges = 0
	shield_max = 0
	shield_floor = 0.0
	shield_t = 0.0
	shield_flash = 0.0


func on_battle_reset() -> void:
	on_spawn()


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "bomb_cd", "label": "炸弹 · 两发间隔（秒）", "type": "num", "min": 0.5, "max": 30.0, "step": 0.1},
		{"key": "charge_time", "label": "炸弹 · 蓄力时间（秒）", "type": "num", "min": 0.0, "max": 10.0, "step": 0.1},
		{"key": "bomb_speed", "label": "炸弹 · 飞行速度", "type": "num", "min": 50.0, "max": 3000.0, "step": 10.0},
		{"key": "bomb_size", "label": "炸弹 · 大小（本体半径的倍数）", "type": "num", "min": 0.10, "max": 1.20, "step": 0.01},
		{"key": "bomb_hit_damage", "label": "炸弹 · 命中直接伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1},
		{"key": "dot_damage", "label": "奇点 · 每跳伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.1},
		{"key": "dot_tick", "label": "奇点 · 每跳间隔（秒）", "type": "num", "min": 0.05, "max": 5.0, "step": 0.01},
		{"key": "dot_time", "label": "奇点 · 存在时长（秒），到点爆炸", "type": "num", "min": 0.1, "max": 20.0, "step": 0.1},
		{"key": "dot_radius", "label": "奇点 · 持续伤害半径（也是拉扯半径）", "type": "num", "min": 10.0, "max": 600.0, "step": 5.0},
		{"key": "escape_mass", "label": "拉扯 · 平衡点质量（这个质量的球朝外走刚好走不动）", "type": "num", "min": 1.0, "max": 2000.0, "step": 1.0},
		{"key": "pull_scale", "label": "拉扯 · 整体强度（1.0=平衡点就是上面的质量）", "type": "num", "min": 0.0, "max": 3.0, "step": 0.05},
		{"key": "pull_stop_r", "label": "拉扯 · 内圈停手半径", "type": "num", "min": 0.0, "max": 300.0, "step": 5.0},
		{"key": "blast_damage", "label": "爆炸 · 伤害", "type": "num", "min": 0.0, "max": 200.0, "step": 0.1},
		{"key": "blast_radius", "label": "爆炸 · 半径", "type": "num", "min": 10.0, "max": 800.0, "step": 5.0},
		{"key": "blast_fx_scale", "label": "爆炸 · 特效大小（相对爆炸半径）", "type": "num", "min": 0.20, "max": 3.0, "step": 0.05},
		{"key": "blast_fx_fps", "label": "爆炸 · 播放速度（帧/秒，源速 30）", "type": "num", "min": 15.0, "max": 120.0, "step": 1.0},
		{"key": "shield_cd", "label": "护盾 · 每隔几秒张一次", "type": "num", "min": 1.0, "max": 60.0, "step": 0.5},
		{"key": "shield_hits", "label": "护盾 · 能吸收几次伤害（没队友时）", "type": "num", "min": 0.0, "max": 30.0, "step": 1.0},
		{"key": "shield_hits_team", "label": "护盾 · 能吸收几次伤害（有队友时，自己和队友都按这个数）", "type": "num", "min": 0.0, "max": 30.0, "step": 1.0},
		{"key": "shield_scale", "label": "护盾 · 半径（本体半径的倍数，>1）", "type": "num", "min": 1.05, "max": 3.0, "step": 0.05},
	])
	return d


# ═══════════════════════════════════════════════════════════════
#  护盾
#  ⚠⚠ 本体机制（shield_up / shield_radius / collision_radius / shield_absorb）
#     已经挪到 ball_base.gd 基类了 —— 因为宇宙球刷盾时要把盾套给队友，
#     队友是别的球的脚本，自己没有这套实现就套不上。
#     这里只留宇宙球自己特有的那点逻辑。
# ═══════════════════════════════════════════════════════════════

# 盾被打光的那一刻：把攒盾的计时清零，重新从 0 开始攒下一层。
# ⚠ 队友的盾碎了不用管 —— 那是宇宙球下次刷盾时再给他刷一层的事
func on_shield_broken() -> void:
	shield_t = 0.0


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

# 被压制时收招：蓄力清零、护盾进度归零、空中弹和地面奇点一起清。
#   ⚠ 地面奇点必须清 —— 它会每帧直接改写别人的 pos（_dot_pull），
#     人钉住了奇点还在拖全场，等于这颗球压根没被压住
func interrupt_skill() -> void:
	charge_t = 0.0
	target = null
	shield_t = 0.0
	bombs.clear()
	dots.clear()


func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		bombs.clear()
		dots.clear()
		blasts.clear()
		return

	# ⚠ 冰霜减速：蓄力和张盾都算「动作频率」，跟别的球一个口径要乘 rate_mult。
	#   炸弹飞行、奇点寿命、特效播放【不减速】—— 那些是已经扔出去/已经点着的东西，
	#   跟焰苇的火路一个道理（寿命不冻，节拍要冻）
	var rt: float = rate_mult()
	# 发射那圈光：纯视觉，按真实时间淡出（不乘 rt —— 特效寿命不冻）
	fire_flash = maxf(0.0, fire_flash - dt * 2.6)

	# 被压制：蓄力、护盾、奇点一条线全停（后两者已经被 interrupt_skill 清掉了）
	if skill_blocked():
		_update_blasts(dt)      # 纯视觉，让它自然放完，别僵在半空中
		return
	if captured_by != null:
		# 被卷：已经拉出去的炸弹、铺好的持续区、爆炸照常走；不再攒新的发射
		_tick_shield(dt, rt)
		_update_bombs(dt)
		_update_dots(dt, rt)
		_update_blasts(dt)
		return

	_tick_charge(dt, rt)
	_tick_shield(dt, rt)
	_update_bombs(dt)
	_update_dots(dt, rt)
	_update_blasts(dt)

# ── 蓄力 / 发射 ────────────────────────────────────────────────

# 一轮的完整周期 = bomb_cd（从发射那一刻起算），蓄力占这轮的最后 charge_time 秒。
# 这样「两发间隔」这个参数就是字面意思，不会变成 bomb_cd + charge_time
func cycle_len() -> float:
	return maxf(bomb_cd, 0.1)


func _tick_charge(dt: float, rt: float) -> void:
	charge_t += dt * rt
	if charge_t < cycle_len():
		return
	# 攒满了但没有目标：停在满格等，不浪费这一轮
	_retarget()
	if target == null:
		charge_t = cycle_len()
		return
	_fire()
	charge_t = 0.0


# 蓄力进度 0~1（只是画面/状态卡用）
func charge_progress() -> float:
	var cyc: float = cycle_len()
	var ch: float = clampf(charge_time, 0.0, cyc)
	if ch <= 0.001:
		return 1.0 if charge_t >= cyc else 0.0
	return clampf((charge_t - (cyc - ch)) / ch, 0.0, 1.0)


# ── 护盾：攒够 shield_cd 张一层 ────────────────────────────────

func _tick_shield(dt: float, rt: float) -> void:
	# ⚠ 不可叠加：盾还在的时候既不攒、也不刷新、也不续命。
	#   碎掉那一刻才从 0 重新攒（见 shield_absorb）
	if shield_up():
		return
	shield_t += dt * rt
	if shield_t >= maxf(shield_cd, 0.1):
		_raise_shield()


func _raise_shield() -> void:
	shield_t = 0.0
	var allies: Array = _allies()
	# ⚠⚠ 有队友 → 自己的盾降到 shield_hits_team 次（默认 3），并给每个队友同步刷一层
	#   没队友 → 自己的盾是 shield_hits 次（默认 5）
	# ⚠ 判定在【刷盾这一刻】做：盾是实体，不是持续 buff。
	#   队友中途加入不会把已经套上的盾改小；队友中途死了，下次刷盾就不再给他刷。
	var n: float = shield_hits_team if not allies.is_empty() else shield_hits
	var cnt: int = int(round(clampf(n, 0.0, 99.0)))
	if cnt <= 0:
		return
	grant_shield(cnt)
	# 队友：直接刷上去，不管他身上原来有没有盾（用户 2026-11-01 明确要求）
	#   ⚠ 半径按队友【自己的】radius 算 × ALLY_SHIELD_SCALE(1.65) → 队友变胖变瘦，盾都跟着变
	var ally_n: int = int(round(clampf(shield_hits_team, 0.0, 99.0)))
	if ally_n <= 0:
		return
	for a in allies:
		a.grant_shield(ally_n, ALLY_SHIELD_SCALE)


# 场上的队友：活着的、同队的、不算自己
# ⚠ 散人（team = 0）谁都不是队友 —— `is_ally()` 就是这个口径
func _allies() -> Array:
	var out: Array = []
	if world == null:
		return out
	for b in world.balls:
		if b == self or b.is_gone():
			continue
		if is_ally(b):
			out.append(b)
	return out


# 锁最近的那个敌人。队友跳过；死了跳过
func _retarget() -> void:
	target = null
	var best := INF
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		var d: float = pos.distance_to(b.pos)
		if d < best:
			best = d
			target = b


func _fire() -> void:
	var dir: Vector2 = (target.pos - pos)
	if dir.length() < 0.001:
		dir = Vector2.RIGHT.rotated(randf() * TAU)
	dir = dir.normalized()
	# 发射点放在球缘，别从球心冒出来
	var muzzle: Vector2 = pos + dir * (radius + bomb_radius() * 1.1)
	bombs.append({"p": muzzle, "dir": dir, "trav": 0.0})
	fire_flash = 1.0          # 纯视觉：射口那圈光
	# 一次发射 = 一次技能发动（命中率的分母）
	note_skill_cast()
	log_skill_dir(dir.angle(), "奇点炸弹")
	if world != null and world.trace:
		print("[cosmos] 发射奇点炸弹 → %s" % str(target.display_name))


func bomb_radius() -> float:
	return radius * clampf(bomb_size, 0.05, 2.0)


# ── 炸弹飞行 ───────────────────────────────────────────────────

func _update_bombs(dt: float) -> void:
	if bombs.is_empty() or world == null:
		return
	var br: float = bomb_radius()
	var rect: Rect2 = world.ARENA
	var keep: Array = []

	for b in bombs:
		var step: float = bomb_speed * dt
		var seg_n: int = maxi(1, int(ceil(step / maxf(br, 2.0))))
		var seg: float = step / float(seg_n)
		var dead := false

		for _k in seg_n:
			var prev: Vector2 = b["p"]
			b["p"] += b["dir"] * seg
			b["trav"] = float(b["trav"]) + seg

			# 法战球的屏障挡在前面 → 当场炸在屏障上，不落奇点
			var bh = world.barrier_block(prev, b["p"])
			if bh != null:
				_explode(bh)
				dead = true
				break

			var hit = _bomb_hit(b["p"])
			if hit != null:
				_bomb_land(b["p"], hit)
				dead = true
				break

			# 撞墙：就地爆，不留奇点（奇点贴在墙里没有意义）
			var p: Vector2 = b["p"]
			if (p.x <= rect.position.x + br or p.x >= rect.end.x - br
					or p.y <= rect.position.y + br or p.y >= rect.end.y - br):
				_explode(p)
				dead = true
				break

		if not dead:
			keep.append(b)
	bombs = keep


func _bomb_hit(p: Vector2):
	var br: float = bomb_radius()
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		if p.distance_to(b.pos) <= br + b.hit_radius():
			return b
	return null


# 命中敌人：先这一下的直接伤害，再在原地留一个奇点
func _bomb_land(p: Vector2, who) -> void:
	if world.damage(who, bomb_hit_damage, self):
		# 这一发真的扣到血了 = 技能打中（命中率的分子）
		note_skill_hit()
	# 奇点落点就是命中点，不挪、不随机 —— 用户对「歪一点」这种事最反感
	dots.append({"p": p, "t": 0.0, "tick": maxf(dot_tick, 0.01)})
	if world != null and world.trace:
		print("[cosmos] 命中 %s → 留奇点" % str(who.display_name))


# ── 奇点：持续伤害 → 到点爆炸 ─────────────────────────────────

func _update_dots(dt: float, rt: float) -> void:
	if dots.is_empty():
		return
	var keep: Array = []
	for d in dots:
		d["t"] = float(d["t"]) + dt          # 寿命按真实时间走（跟火路一个口径）
		d["tick"] = float(d["tick"]) - dt * rt

		# 先结算这一跳，再判断够不够时长：到点当帧还能吃到最后一跳
		while float(d["tick"]) <= 0.0:
			d["tick"] = float(d["tick"]) + maxf(dot_tick, 0.01)
			_dot_tick_at(d["p"])

		# 原地不动，但一直把范围内的敌人往自己这儿拽
		_dot_pull(d["p"], dt)

		if float(d["t"]) >= maxf(dot_time, 0.01):
			_explode(d["p"])
			continue
		keep.append(d)
	dots = keep


# 拉扯：把范围内的敌人【位置】往中心拽，力度由质量决定。
#
# ⚠ 为什么不改 vel：main 每帧都会 _hold_speed() 把速度大小锁回 travel_speed，
#   往 vel 里加东西只会改朝向、改不了「走多快」，表现是「拐了个弯」而不是「被吸住」。
#   直接推 pos 才是用户要的那种「不停往中间拽」。
# ⚠ 每帧最多拽到中心（minf(step, dist)），不能拽过头变成在对面
# ⚠ 不乘 rate_mult：这是奇点自己发出来的吸力，不是被拽的球在「做动作」。
#   跟减速里「已经扔出去的东西寿命不冻」是同一个道理
func _dot_pull(p: Vector2, dt: float) -> void:
	if world == null:
		return
	var reach: float = dot_radius
	var stop_r: float = maxf(pull_stop_r, 0.0)
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b) or b.infinite_mass:
			continue
		var d: Vector2 = p - b.pos
		var dist: float = d.length()
		if dist < 1.0 or dist > reach + b.hit_radius():
			continue
		# 已经到内圈就不拽了
		if dist <= stop_r:
			continue
		# 质量决定拽速（见文件头 escape_mass 的口径说明）
		var ratio: float = clampf(escape_mass * pull_scale / maxf(b.mass, 1.0), 0.0, PULL_RATIO_MAX)
		if ratio <= 0.0:
			continue
		var step: float = b.travel_speed * ratio * dt
		var want: float = minf(step, dist - stop_r)
		if want <= 0.0:
			continue
		var np: Vector2 = b.pos + (d / dist) * want
		# ⚠⚠ 防挤压：这一小步要是会把球推进别人身体里，就整步不拽。
		#   不这么做的话，拉扯每帧都在制造一次「分开→再撞上的新碰撞」，
		#   几个球被吸进奇点会被接触伤害当场打死（用户实测到的就是这个）
		if _would_overlap(b, np):
			continue
		b.pos = np


# 把 b 放到 np 会不会压到别的球。留 2px 余量，免得正好贴着、下一帧就判定重叠
func _would_overlap(b, np: Vector2) -> bool:
	for o in world.balls:
		if o == b or o.is_gone():
			continue
		var lim: float = b.collision_radius() + o.collision_radius() + 2.0
		if np.distance_squared_to(o.pos) < lim * lim:
			return true
	return false


func _dot_tick_at(p: Vector2) -> void:
	if world == null or dot_damage <= 0.0:
		return
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		if p.distance_to(b.pos) <= dot_radius + b.hit_radius():
			# 奇点是按 tick 磨血的持续伤害 → 不进残影血条
			world.damage(b, dot_damage, self, "dot")


# 炸一下：范围内所有敌人吃一份，外加播一个特效
func _explode(p: Vector2) -> void:
	blasts.append({"p": p, "t": 0.0})
	if world == null or blast_damage <= 0.0:
		return
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		if p.distance_to(b.pos) <= blast_radius + b.hit_radius():
			world.damage(b, blast_damage, self)


func _update_blasts(dt: float) -> void:
	if blasts.is_empty():
		return
	var life: float = float(FX_END) / maxf(blast_fx_fps, 1.0)
	var keep: Array = []
	for b in blasts:
		b["t"] = float(b["t"]) + dt
		if float(b["t"]) < life:
			keep.append(b)
	blasts = keep


# ═══════════════════════════════════════════════════════════════
#  绘制
# ═══════════════════════════════════════════════════════════════

# 身体自己画（默认那个「纯色圆 + 高光点」太素）
# ⚠⚠ 只改【球体本身】。奇点、炸弹、爆炸、护盾这些技能特效一律原样，
#   一个像素都没动 —— 用户 2026-11-01 明确要求「只改变球的外观」。
func has_custom_body() -> bool:
	return true


func draw_extra(ci, _font) -> void:
	# 顺序跟改外观之前一模一样：奇点 → 炸弹 → 爆炸
	# ⚠ 只是最前面多了一句本体，其余全是原样
	# ⚠⚠ 护盾**不在这儿画**了：护盾挪到了基类（ball_base.draw_shield），
	#   由 main 在画完球体和队伍标记之后统一调 —— 队友身上的盾也要画，
	#   队友是别的球的脚本，不可能各自实现一遍。
	_draw_body(ci)
	for d in dots:
		_draw_singularity(ci, d)
	for b in bombs:
		_draw_bomb(ci, b["p"])
	for fx in blasts:
		_draw_blast(ci, fx)


# ── 本体：一个黑洞 ───────────────────────────────────────────────
#   俯视一个黑洞长什么样：中间一块纯黑的【视界】，边缘一圈白亮的临边，
#   外面套一圈斜着的【吸积盘】（后半被视界挡住 → 暗、细；前半盖在视界前面 → 亮、粗），
#   再加一条从视界甩出去的【旋臂】。
#   ⚠⚠ 这几版翻车换来的教训：
#     ① 盘的内侧不要再多叠一道亮弧 —— 加上就是两条平行的斜带子。
#     ② 旋臂只留一条。两条对称的旋臂叠起来同样像两根斜绳。
#     ③ 视界别画满整个球：留一圈深紫球体在外面，
#        不然它会跟地上的奇点（也是黑芯 + 亮环）长得太像。
#   ⚠⚠⚠ **这一版用户已经认可了**（2026-11-01 02:2x 前后，用户实机看到后说喜欢）。
#     我当时自作主张又改了一版（拆白圈、把盘加宽成三层、倾角固定）→ 用户骂「极丑」。
#     ⚠⚠⚠ 外观一旦用户说「喜欢上了」，**一个字都不许再动**。
#        想调参数先问过他本人，别自己觉得「更好看」就动手。
#   蓄力时盘转得更快、视界外浮出一圈收紧的紫环；发射瞬间球身炸开一圈光。
func _draw_body(ci) -> void:
	var r: float = radius
	var t: float = _clock()
	var cp: float = charge_progress()
	# 盘转起来：蓄力时转快一倍，「能量在加速聚集」一眼就能看出来
	var spin: float = t * (1.1 + 1.6 * cp)

	# ① 最外层：淡紫的引力光晕（几个同心圆叠出来）
	for i in 3:
		var u: float = float(i) / 2.0
		ci.draw_arc(pos, r + 5.0 + 5.0 * u, 0.0, TAU, 64,
			Color(0.46, 0.30, 0.86, 0.22 - 0.06 * u), 3.0 - 0.8 * u)

	# ② 球体底盘：深紫
	ci.draw_circle(pos, r, BODY_EDGE)

	# ③ 吸积盘：长轴比球还大，短轴有它的 0.40（斜着的盘）
	var R: float = r * 1.30
	var ry: float = R * 0.40

	# 后半盘：在视界后面 → 暗、细
	_ellipse_ring(ci, pos, R, ry, spin, PI, TAU, Color(0.40, 0.26, 0.75, 0.60), 6.0)

	# ④ 旋臂：**只一条**，从视界甩到盘外，跟着盘转
	var arm_a0: float = spin * 1.25
	var arm_prev := Vector2.ZERO
	for j in 10:
		var u2: float = float(j) / 9.0
		var ang: float = arm_a0 + u2 * 1.30
		var rr: float = r * (0.58 + 0.68 * u2)
		var pt: Vector2 = pos + Vector2(cos(ang) * rr, sin(ang) * rr * 0.40)
		if j > 0:
			ci.draw_line(arm_prev, pt, Color(0.88, 0.76, 1.0, 0.34), 4.2)
		arm_prev = pt

	# ⑤ 视界：中间那块纯黑
	ci.draw_circle(pos, r * 0.80, Color(0.012, 0.008, 0.030))

	# ⑥ 临边亮边：上亮下暗，把「洞」的轮廓框出来
	#    ⚠ 先铺一整圈淡的打底，再把上、下两段分别提亮 / 压暗，
	#      不然两头会缺一小段
	ci.draw_arc(pos, r * 0.81, 0.0, TAU, 64, Color(0.42, 0.30, 0.76, 0.34), 3.0)
	ci.draw_arc(pos, r * 0.81, PI * 1.04, PI * 1.96, 44, Color(0.96, 0.90, 1.0, 0.92), 3.4)
	ci.draw_arc(pos, r * 0.81, PI * 0.04, PI * 0.96, 44, Color(0.62, 0.46, 1.0, 0.58), 2.8)

	# ⑦ 前半盘：亮、粗，盖在视界前面
	#    ⚠ 只画这一条 —— 里面不要再叠第二道弧
	_ellipse_ring(ci, pos, R, ry, spin, 0.0, PI, Color(0.72, 0.56, 1.0, 0.88), 10.0)

	# ⑧ 盘上被甩出来的亮斑（轨道上的物质）
	for i in 3:
		var ang: float = spin * 1.6 + float(i) * 2.1
		ci.draw_circle(pos + Vector2(cos(ang), sin(ang) * 0.40) * (R * 0.96),
			2.8, Color(1.0, 0.92, 1.0, 0.60))

	# ⑨ 蓄力：视界外浮出一圈收紧的紫环，蓄得越满收得越紧、越亮
	if cp > 0.0:
		var ring_r: float = r * lerpf(1.55, 0.98, cp)
		ci.draw_arc(pos, ring_r, 0.0, TAU, 48,
			Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.24 + 0.46 * cp), 1.8 + 2.4 * cp)

	# ⑩ 发射那圈光 + 受击闪白
	if fire_flash > 0.02:
		var f: float = fire_flash
		ci.draw_arc(pos, r * (1.1 + (1.0 - f) * 0.9), 0.0, TAU, 64,
			Color(0.82, 0.72, 1.0, 0.50 * f), 1.0 + 3.0 * f)
		ci.draw_circle(pos, r, Color(0.70, 0.58, 1.0, 0.16 * f))
	if flash > 0.02:
		ci.draw_circle(pos, r, Color(1, 1, 1, 0.26 * flash))


# 奇点：紫黑漩涡 + 一圈持续伤害范围
# ⚠⚠ 原样保留，一行都没改 —— 只换球的外观，技能特效不许动
func _draw_singularity(ci, d: Dictionary) -> void:
	var p: Vector2 = d["p"]
	var t: float = float(d["t"])
	var life: float = maxf(dot_time, 0.01)
	var fade: float = clampf(1.0 - (t / life - 0.72) / 0.28, 0.0, 1.0)   # 最后 28% 开始收
	var pulse: float = 0.86 + 0.14 * sin(t * 11.0)

	ci.draw_arc(p, dot_radius, 0.0, TAU, 64, Color(0.56, 0.44, 0.98, 0.20 * fade), 2.0)
	for i in 3:
		var rr: float = dot_radius * (0.26 + 0.17 * float(i)) * pulse
		var a0: float = t * (2.8 + float(i) * 0.9) + float(i) * 2.1
		ci.draw_arc(p, rr, a0, a0 + PI * 1.4, 40,
			Color(0.70, 0.52, 1.0, (0.60 - 0.15 * float(i)) * fade), 6.5 - 1.6 * float(i))
	ci.draw_circle(p, dot_radius * 0.20 * pulse, Color(0.05, 0.02, 0.10, 0.92 * fade))
	ci.draw_arc(p, dot_radius * 0.24 * pulse, 0.0, TAU, 32,
		Color(0.86, 0.76, 1.0, 0.70 * fade), 2.5)

	# ⑥ 拉扯的视觉：一圈往里收的短射线，整体慢慢转，看着就是「有东西在往里吸」。
	# ⚠ 别调亮、别加多 —— 这里一密就是光污染，只当提示
	if pull_scale > 0.0:
		for i in 10:
			var a: float = TAU * float(i) / 10.0 + t * 1.15
			var wob: float = 0.82 + 0.18 * sin(t * 3.0 + float(i) * 1.7)
			var r_out: float = dot_radius * 0.92 * wob
			var r_in: float = dot_radius * 0.30
			var dir := Vector2(cos(a), sin(a))
			ci.draw_line(p + dir * r_out, p + dir * r_in,
				Color(0.74, 0.56, 1.0, 0.16 * fade), 1.6)


# 炸弹：紫圈 + 白芯
# ⚠⚠ 原样保留，一行都没改 —— 只换球的外观，技能特效不许动
func _draw_bomb(ci, p: Vector2) -> void:
	var br: float = bomb_radius()
	ci.draw_arc(p, br * 1.9, 0.0, TAU, 24, Color(0.62, 0.48, 1.0, 0.22), 2.0)
	ci.draw_circle(p, br * 1.15, Color(0.30, 0.20, 0.62, 0.85))
	ci.draw_circle(p, br * 0.62, Color(0.92, 0.88, 1.0, 0.95))


# 画一段椭圆环（从 a0 到 a1 角度）。用来画吸积盘。
# ⚠ 不用 draw_set_transform 做压扁：那个是【替换】不是【相乘】，
#   在这里改一次变换就得叠回世界变换，忘了整个画面都会跑飞（cannon.gd 的先例）
# ⚠ 这里算的是世界坐标，不含 world_zoom —— 调用方保证画在正确的层
func _ellipse_ring(ci, c: Vector2, rx: float, ry: float, rot: float,
		a0: float, a1: float, col: Color, w: float) -> void:
	var seg: int = 22
	var ca: float = cos(rot)
	var sa: float = sin(rot)
	var prev := Vector2.ZERO
	for i in seg + 1:
		var a: float = lerpf(a0, a1, float(i) / float(seg))
		var x: float = cos(a) * rx
		var y: float = sin(a) * ry
		var p := Vector2(c.x + x * ca - y * sa, c.y + x * sa + y * ca)
		if i > 0:
			ci.draw_line(prev, p, col, w)
		prev = p


# 全局时钟（自转、星点闪动用）。world 为空时退回 0
func _clock() -> float:
	if world != null:
		return float(world.game_time)
	return 0.0


# 爆炸特效。等离子爆炸本来就是径向对称的（从任何角度看都一样），
# 所以正对落点铺一张就行 —— 不用镜像、不用压扁、不用对锚点。
# ⚠ 这里会顶掉世界变换，画完必须还原（不还原后面的球全跟着跑飞）
func _draw_blast(ci, fx: Dictionary) -> void:
	var f: int = int(float(fx["t"]) * maxf(blast_fx_fps, 1.0))
	if f >= FX_END:
		return
	var src := Rect2(float(f % FX_COLS) * FX_FW, float(f / FX_COLS) * FX_FH, FX_FW, FX_FH)

	var wz: float = 1.0
	var wo := Vector2.ZERO
	if world != null:
		wz = float(world.world_zoom)
		wo = world.world_off
	var c: Vector2 = fx["p"]

	# 换算：外圈那道虚线环的半径 = blast_radius × blast_fx_scale
	var s: float = (blast_radius * maxf(blast_fx_scale, 0.05)) / FX_VIS_R

	ci.draw_set_transform(wo + c * wz, 0.0, Vector2(s * wz, s * wz))
	ci.draw_texture_rect_region(TEX_BLAST,
		Rect2(-FX_FW * 0.5, -FX_FH * 0.5, FX_FW, FX_FH), src)

	# 还原成 main 铺的那套世界变换
	ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))


# ⚠⚠ 护盾的绘制（_draw_shield / _draw_hex）已经挪到 ball_base.gd 基类了 ——
#   队友身上的盾也要用同一套画法，而队友是别的球的脚本。
#   main 在画完球体和队伍标记之后统一调 b.draw_shield(self)。

# 给侧边数据卡用的一句话状态
func phase_text() -> String:
	if shield_up():
		return "护盾 %d/%d" % [shield_charges, shield_max]
	if charge_progress() > 0.0:
		return "蓄力 %d%%" % int(charge_progress() * 100.0)
	return "待发（盾 %.1fs）" % maxf(0.0, shield_cd - shield_t)


func codex_intro() -> String:
	return "一颗自己就带着引力的球。它每隔一会儿把一枚奇点炸弹丢出去，打中谁，谁脚下就塌进一片吞光的漩涡里。"


func codex_points() -> Array:
	return [
		"边跑边蓄力，蓄满就把奇点炸弹锁向场上最近的敌人",
		"完整流程：发射 → 命中后原地固定 → 持续拉扯 → 爆炸",
		"命中：先吃一发直接伤害，命中点原地留下一个奇点",
		"拉扯期间：奇点每隔一小会儿对范围内所有敌人结算一次伤害，并一直把他们往中心拽",
		"存在两秒后爆炸，炸一圈伤害",
		"炸弹撞墙、或者撞上法战球的屏障：不落奇点，当场直接爆",
		"每隔一段时间在自身周围张开一层次数护盾，能整下吞掉 5 次伤害",
		"护盾不叠加、也不会自己消失，打光次数才碎；碎了才开始攒下一层",
		"护盾比本体大一圈，而且是实心的：别的球会被它顶在外面",
		"本体碰撞伤害为 0 的球撞上来不算次数 —— 没造成伤害就不消耗",
	]
