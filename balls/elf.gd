extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  精灵 · 分裂弩箭
#
#  ⚠ 名字是「精灵」，不是「精灵球」—— 用户 2026-11-12 明确纠正过。
#    外形也照这个走：绿色、树枝、飘柔颗粒，不做宝可梦那种上下对半的球壳
#
#  · 隔几秒朝最近的敌人射一支光弩箭（青绿光叶系，素材在 fx/splitbolt/）
#  · 箭打到人【不消失】，当场分裂成两支、各偏 ±17° 继续飞
#  · 至多裂 split_times 次（默认 3 次）：1 → 2 → 4 → 8 支
#  · 分裂【前后】都能在墙上反复反弹（每支箭自己算反弹次数）
#  · 一批箭里每一支命中了都算出伤，同一颗球可以被同一个血脉打好几下
#
#  ⚠⚠ 子箭必须给 child_ignore 的免判定窗口：子箭的生成点就在敌人碰撞半径
#     里面，没有这个窗口，子箭生成当帧就被判定命中、当场再分裂一次 ——
#     表现是「啪一下炸出一堆看不见的箭」，伤害还跳好几次
#     （这是素材作者在预览里踩过的坑，写在 分裂箭-美术规格与预算.md 里）
#  ⚠ 贴图全部按 +X 为飞行方向画，运行时旋转 + 箭尖对准碰撞点即可
#  ⚠ 分裂贴图的旋转【不许随机】—— 它承载「往哪两支飞」的信息，随机了等于骗人
# ═══════════════════════════════════════════════════════════════

const G_ATK := "弩箭"
const G_SPLIT := "分裂"
const G_LOOK := "表现"

const FX_DIR := "res://fx/splitbolt/"
const TEX_CORE := "fx_splitbolt_core_v1"
const TEX_TRAIL := "fx_splitbolt_trail_v1"
const TEX_IMPACT := "fx_splitbolt_impact_v1"
const TEX_SPLIT := "fx_splitbolt_split_v1"

# ── 弩箭
var shot_cd := 2.6            # 每隔几秒射一发
var bolt_speed := 690.0       # 飞行速度（素材规格 690 px/s）
var bolt_damage := 10.0       # 每命中一次掉多少血
var bolt_radius := 7.0        # 判定半径（世界像素）
var seek_range := 900.0       # 索敌距离
var bolt_life := 6.0          # 一支箭最长活几秒（兜底，防止永远弹下去）

# ── 分裂
var split_times := 3          # 至多分裂几次（3 次 → 2 / 4 / 8 支）
var split_angle := 17.0       # 单侧张角（度，素材就是按 17° 画的）
var split_speed_k := 0.94     # 子箭速度 ×这个（免得越分越快）
var child_ignore := 0.16      # 子箭免判定窗口（秒，素材规格硬要求）

# ── 反弹
var bounce_max := 4           # 每支箭最多弹几次墙（分裂前后都算）
var bounce_on := true         # 关掉 = 撞墙就碎

# ── 表现（纯视觉，不影响判定）
var bolt_px := 140.0          # 一支箭在画面上多长（世界像素，含辉光）—— 球直径的 1.4 倍
var impact_px := 168.0        # 命中闪光多大
var split_px := 180.0         # 分裂绽放多大
var trail_on := true
var fx_on := true

var _bolts: Array = []        # {"pos","vel","rot","depth","bounce","life","ignore","trail"}
var _impacts: Array = []      # {"pos","rot","t","life"}  命中 / 弹墙共用一个贴图
var _splits: Array = []       # {"pos","rot","t","life"}  分裂绽放
var _sparks: Array = []       # 命中/分裂炸开的光尘 {"pos","vel","t","life"}
var _cd_t := 0.0
var _aim := 0.0               # 弩朝哪（弧度）
var _muzzle_t := 0.0          # 出弩收束的剩余时间
var _pulse := 0.0             # 光叶脉动相位
var _tex := {}                # 贴图缓存 name → Texture2D（null = 查过没有）

const IMPACT_LIFE := 0.19     # 命中闪光 190ms（规格）
const BOUNCE_LIFE := 0.13     # 弹墙闪光 130ms（规格）
const SPLIT_LIFE := 0.22      # 分裂绽放 220ms（规格）
const MUZZLE_LIFE := 0.11     # 出弩收束 110ms（规格）
const TRAIL_STEP := 18.0      # 拖尾每隔这么远记一个点（世界像素）
const TRAIL_KEEP := 6         # 最多留几个历史点（画 3 段，留点余量）
const TRAIL_ALPHA := [0.62, 0.46, 0.30]
const TRAIL_SHRINK := 0.12
const SPARK_LIFE := 0.34      # 一颗光尘活多久
const SPARK_N_HIT := 12       # 命中炸几颗（规格：命中类 ≤ 12）
const SPARK_N_SPLIT := 12     # 分裂再炸几颗


func _init() -> void:
	display_name = "精灵"
	color = Color("#159c8a")
	radius = 50.0
	hp = 110.0
	max_hp = 110.0
	mass = 90.0
	travel_speed = 320.0
	contact_damage = 0.3
	# 贴图在这里就 load 一次：等到 _draw 里再 load，第一帧会卡一下
	for nm in [TEX_CORE, TEX_TRAIL, TEX_IMPACT, TEX_SPLIT]:
		_tex[nm] = _load_tex(nm)


func _load_tex(nm: String) -> Texture2D:
	var p: String = FX_DIR + nm + ".png"
	if not ResourceLoader.exists(p):
		return null
	return load(p) as Texture2D


func on_spawn() -> void:
	_bolts.clear()
	_impacts.clear()
	_splits.clear()
	_sparks.clear()
	_cd_t = 1.2                  # 开局别立刻放，先走两步
	_aim = 0.0
	_muzzle_t = 0.0
	_pulse = 0.0


func on_battle_reset() -> void:
	on_spawn()


func interrupt_skill() -> void:
	# 被封技：正在飞的箭一起收掉，别留一堆幽灵箭继续打人
	_bolts.clear()


# ═══════════════════════════════════════════════════════════════
#  推进
# ═══════════════════════════════════════════════════════════════
func update(dt: float) -> void:
	super.update(dt)
	_pulse = fposmod(_pulse + dt, 12.0)
	_muzzle_t = maxf(0.0, _muzzle_t - dt)

	_tick_bolts(dt)
	_tick_fx(dt)

	if not alive:
		_bolts.clear()
		_impacts.clear()
		_splits.clear()
		_sparks.clear()
		return

	if skill_blocked() or captured_by != null:
		# 被卷：在飞的箭在门控之前已经 tick；这里只是不再拉弓放新箭
		return

	# ⚠ 开火冷却要过 rate_mult()：被冰霜叠层之后拉弓就慢一拍。
	#   已经在飞的箭（_tick_bolts）照旧吃真实 dt —— 箭都出去了还冻它，就变成空中定住了
	_cd_t = maxf(0.0, _cd_t - dt * rate_mult())
	if _cd_t <= 0.0 and _fire():
		_cd_t = maxf(shot_cd, 0.2)


# 最近的敌人（毛猴这类附属实体也算：能挨打就是目标）
func _pick_target():
	if world == null:
		return null
	var best = null
	var best_d: float = maxf(seek_range, 1.0)
	for b in foe_pool():
		if b == null or b == self or b.is_gone() or is_ally(b):
			continue
		var d: float = pos.distance_to(b.pos)
		if d < best_d:
			best_d = d
			best = b
	return best


func _fire() -> bool:
	var tgt = _pick_target()
	if tgt == null:
		return false
	var a: float = (tgt.pos - pos).angle()
	_aim = a
	var dir := Vector2.from_angle(a)
	_bolts.append({
		# 箭尖从球皮外一点点起飞，不从球心冒出来
		"pos": pos + dir * (radius * 0.96),
		"vel": dir * maxf(bolt_speed, 40.0),
		"rot": a,
		"depth": 0,
		"bounce": 0,
		"life": maxf(bolt_life, 0.2),
		"ignore": 0.0,
		"trail": [],
	})
	_muzzle_t = MUZZLE_LIFE
	note_skill_cast()             # 一支箭 = 一次「发起」
	return true


func _tick_bolts(dt: float) -> void:
	if _bolts.is_empty():
		return
	# ⚠ 按下标遍历「进入本帧时的那些箭」，而不是 `_bolts` 本身：命中时
	#   `_spawn_children` 会往 `_bolts` 里 append 子箭，GDScript 的 for 是边遍历
	#   边看 size 的，新生成的子箭会被同一帧再推进一次、寿命再扣一次。
	#   ⚠ 也【不能】改成 `for b in _bolts.duplicate()` + 末尾重建数组 —— 那样
	#     当帧 append 的子箭不在 keep 里，会被一并丢掉，表现是「命中就没了、
	#     一支都裂不出来」（改的时候真的这么翻过一次车）
	var n0: int = _bolts.size()
	for i in n0:
		var b = _bolts[i]
		b["life"] = float(b["life"]) - dt
		if float(b["life"]) <= 0.0:
			b["__dead"] = true
			continue              # 活够了，自己散掉
		b["ignore"] = maxf(0.0, float(b["ignore"]) - dt)

		var v: Vector2 = b["vel"]
		var spd: float = v.length()
		if spd < 1.0:
			b["__dead"] = true
			continue
		var dir: Vector2 = v / spd
		# 分步推进：一帧 11px，但万一以后速度调得很高，一步跨过一个人就漏判了
		var steps: int = maxi(1, int(ceil(spd * dt / maxf(bolt_radius * 1.5, 4.0))))
		var step: float = spd * dt / float(steps)
		var p: Vector2 = b["pos"]
		var dead := false
		for _k in steps:
			p += dir * step
			b["pos"] = p
			# ① 撞墙
			if _bounce_wall(b):
				if int(b["bounce"]) > maxi(int(round(bounce_max)), 0):
					dead = true
					break
				v = b["vel"]
				spd = v.length()
				if spd < 1.0:
					dead = true
					break
				dir = v / spd
				p = b["pos"]
				continue
			# ② 命中（免判定窗口内不判）
			if float(b["ignore"]) <= 0.0:
				var ban = _clear_ban(b, p)
				var hit = _hit_at(p, bolt_radius, ban)
				if hit != null:
					_on_bolt_hit(b, hit)
					dead = true
					break
		if dead:
			b["__dead"] = true
			continue

		# 拖尾：按「走过的距离」记点，按帧记在 690px/s 下只有 11px，糊成一坨
		var tr: Array = b["trail"]
		if trail_on:
			if tr.is_empty() or (p - (tr[tr.size() - 1] as Vector2)).length() >= TRAIL_STEP:
				tr.append(p)
				while tr.size() > TRAIL_KEEP:
					tr.pop_front()

	# 倒序删，下标才不会在删的过程中错位；本帧新 append 的子箭排在 n0 之后
	for i in range(_bolts.size() - 1, -1, -1):
		if bool(_bolts[i].get("__dead", false)):
			_bolts.remove_at(i)


# 撞墙就镜面反弹。返回 true = 这一帧确实撞到了墙（外面据此数反弹次数）
func _bounce_wall(b) -> bool:
	if world == null:
		return false
	var pad: float = maxf(bolt_radius, 1.0)
	var lo: Vector2 = world.ARENA.position + Vector2(pad, pad)
	var hi: Vector2 = world.ARENA.end - Vector2(pad, pad)
	var p: Vector2 = b["pos"]
	var v: Vector2 = b["vel"]
	var hit := false
	# 场地四墙
	if p.x < lo.x:
		p.x = lo.x
		v.x = absf(v.x)
		hit = true
	elif p.x > hi.x:
		p.x = hi.x
		v.x = -absf(v.x)
		hit = true
	if p.y < lo.y:
		p.y = lo.y
		v.y = absf(v.y)
		hit = true
	elif p.y > hi.y:
		p.y = hi.y
		v.y = -absf(v.y)
		hit = true

	# 笼壁（2026-12-11 用户：箭直接从笼子里穿过去了）。
	#   笼子是 contact_prop，不是球，所以走 bounce_off_props 这条专用通道；
	#   它就地改 b["pos"]/b["vel"]，所以弹完要把本地 p/v 同步回来。
	b["pos"] = p
	b["vel"] = v
	if bounce_off_props(b, pad):
		hit = true
		p = b["pos"]
		v = b["vel"]

	if not hit:
		return false
	b["pos"] = p
	b["vel"] = v
	b["rot"] = v.angle()
	if not bounce_on:
		# 关掉反弹：撞上就算碎 —— 直接把计数顶过上限，外面统一按「超限」清掉
		b["bounce"] = maxi(int(round(bounce_max)), 0) + 1
		return true
	b["bounce"] = int(b["bounce"]) + 1
	if fx_on:
		# 弹墙闪光 130ms、缩放 0.22→0.70，比命中闪光小一号
		_impacts.append({
			"pos": p, "rot": v.angle() + randf_range(-0.6, 0.6),
			"t": 0.0, "life": BOUNCE_LIFE, "k": 0.52,
		})
	return true


# 禁令解除判定：子箭只在「还趴在出生目标身上」的时候禁打它
#   返回还生效的禁令（null = 已经解禁）。飞出敌人皮外 +8px 就算离开了
#   ⚠ 用「距离」而不是「时间」来解禁：钢卷那种大球，0.16 秒的窗口根本
#     不够它穿出去（半径 90 时穿过要 0.3 秒以上），时间窗口治不了这个病
func _clear_ban(b, p: Vector2):
	var ban = b.get("ban", null)
	if ban == null:
		return null
	if ban.is_gone():
		b["ban"] = null
		return null
	if p.distance_to(ban.pos) > ban.hit_radius() + maxf(bolt_radius, 1.0) + 8.0:
		b["ban"] = null
		return null
	return ban


func _hit_at(at: Vector2, r: float, ban = null):
	if world == null:
		return null
	var rr: float = maxf(r, 1.0)
	for b in foe_pool():
		if b == null or b == self or b.is_gone() or is_ally(b):
			continue
		if b == ban:
			continue              # 刚从这个身上裂出来的，穿出去之前不给打
		if at.distance_to(b.pos) <= b.hit_radius() + rr:
			return b
	return null


func _on_bolt_hit(b, tgt) -> void:
	var p: Vector2 = b["pos"]
	var rot: float = (b["vel"] as Vector2).angle()
	if world != null and world.damage(tgt, maxf(bolt_damage, 0.0), self):
		note_skill_hit()
	if fx_on:
		# 命中闪光 190ms，缩放 0.42→1.32；旋转随机但【生成时就冻住】
		_impacts.append({
			"pos": p, "rot": rot + randf_range(-1.2, 1.2),
			"t": 0.0, "life": IMPACT_LIFE, "k": 1.0,
		})
		# 再炸一把光尘：单靠一张贴图的缩放，命中在满屏飞箭里根本看不出「打中了」
		_burst_sparks(p, SPARK_N_HIT, 1.0)

	if int(b["depth"]) >= maxi(int(round(split_times)), 0):
		return                        # 次数用光：这一支到此为止
	if fx_on:
		_splits.append({"pos": p, "rot": rot, "t": 0.0, "life": SPLIT_LIFE})
		_burst_sparks(p, SPARK_N_SPLIT, 0.72)
	_spawn_children(b, tgt)


# 一支裂成两支，各偏 ±split_angle
#   `tgt` = 这一发打中的敌人。子箭出生点就在它皮上，而且飞行方向还朝着球心
#   那边（= 等于从球里往外穿），所以必须把 tgt 记成禁令，等飞出去了才算数
func _spawn_children(b, tgt = null) -> void:
	var v: Vector2 = b["vel"]
	var spd: float = v.length() * clampf(split_speed_k, 0.2, 2.0)
	var base: float = v.angle()
	var half: float = deg_to_rad(clampf(split_angle, 1.0, 60.0))
	var p: Vector2 = b["pos"]
	for s in [-1.0, 1.0]:
		var a: float = base + half * float(s)
		_bolts.append({
			"pos": p,
			"vel": Vector2.from_angle(a) * spd,
			"rot": a,
			"depth": int(b["depth"]) + 1,
			"bounce": 0,              # 子箭自己重新数：分裂后照样能反复弹
			"life": maxf(bolt_life, 0.2),
			# ⚠ 就是这一行救了整套特效：不留窗口，子箭生成当帧就会再命中一次
			"ignore": maxf(child_ignore, 0.0),
			# ⚠⚠ 还有这一行治的是「一发裂成四支」（用户 2026-11-12 拿钢卷复现的）：
			#   光有 0.16 秒的时间窗口不够 —— 子箭是从敌人身上起飞的、方向还朝着
			#   球心，穿过半径 90 的钢卷要 0.3 秒以上，窗口一过它还在肚子里，
			#   当场再命中一次、再裂两支，看起来就是「第一次分裂一根变四根」
			"ban": tgt,
			"trail": [],
		})
		note_skill_cast()             # 子箭也是一支箭 = 一次「发起」


# 从一点向外炸一把光尘（规格要求「柔边带青晕的小光尘」，不是纯圆点，
# 所以画的时候是【两层圆】：一层大而淡的青晕 + 一层小而亮的白芯）
func _burst_sparks(at: Vector2, n: int, spd_k: float) -> void:
	for _i in maxi(n, 0):
		var a: float = randf() * TAU
		var sp: float = randf_range(90.0, 330.0) * spd_k
		_sparks.append({
			"pos": at + Vector2(randf_range(-8, 8), randf_range(-8, 8)),
			"vel": Vector2(cos(a), sin(a)) * sp,
			"t": 0.0, "life": SPARK_LIFE * randf_range(0.65, 1.25),
		})


func _tick_fx(dt: float) -> void:
	if not _impacts.is_empty():
		var k1: Array = []
		for e in _impacts:
			e["t"] = float(e["t"]) + dt
			if float(e["t"]) < float(e["life"]):
				k1.append(e)
		_impacts = k1
	if not _splits.is_empty():
		var k2: Array = []
		for e in _splits:
			e["t"] = float(e["t"]) + dt
			if float(e["t"]) < float(e["life"]):
				k2.append(e)
		_splits = k2
	if not _sparks.is_empty():
		var k3: Array = []
		for e in _sparks:
			e["t"] = float(e["t"]) + dt
			if float(e["t"]) >= float(e["life"]):
				continue
			# 光尘带阻力，飞出去很快就慢下来 —— 像孢子被空气托住
			e["vel"] = Vector2(e["vel"]) * (1.0 - dt * 2.6)
			e["pos"] = Vector2(e["pos"]) + Vector2(e["vel"]) * dt
			k3.append(e)
		_sparks = k3


# ═══════════════════════════════════════════════════════════════
#  绘制
#
#  ⚠⚠ 画在 draw_overlay 里【不是】draw_extra：main 是先 for 一遍所有球的球体、
#     再 for 一遍 draw_extra，所以同一个循环里排在前面的球，它画的箭会被
#     后面那颗球的球体盖掉半截 —— 箭飞到敌人身上时正好被敌人的圆盖住，
#     「一变二」那一瞬直接看不见（2026-11-12 截图逮到的）。
#     draw_overlay 由 main 在所有球体、队伍标记、【以及别人的 draw_extra】之后
#     再统一跑一遍，箭头一定压在最上面。
#  ⚠ 箭要按速度方向旋转，只能靠 draw_set_transform。main 调进来之前已经把
#    世界变换设成 (world_off, 0, zoom)（见 main._draw_world），所以这里
#    画完必须原样恢复回去，否则后面画的护盾、血条、飘字全歪。
#  ═══════════════════════════════════════════════════════════════
func has_custom_body() -> bool:
	return true


# 球体自己画（main 就不再画那个纯色圆了）
#   ⚠ 这里【不许】依赖 world：球库 / 图鉴的图标也是直接调 draw_extra 画的，
#     那时候 world 可能还没注入，一 early-return 图标就是一片空白
func draw_extra(ci: CanvasItem, _font: Font) -> void:
	if radius <= 1.0:
		return
	_draw_body(ci)


# ── 球体：森林精灵 ────────────────────────────────────────────
#   ⚠ 这是「精灵」，不是「精灵球」——不做宝可梦那种上下对半的球壳。
#     造型要从「球」往「活物」偏：苔绿渐变的躯干 + 顶上抽出的嫩枝与叶
#     + 绕着慢慢飘的柔光颗粒 + 胸中一颗呼吸的种子芯。绿是主色，枝是骨架。
func _draw_body(ci: CanvasItem) -> void:
	var r: float = radius
	var c: Vector2 = pos
	var br: float = sin(_pulse * 1.7) * 0.5 + 0.5       # 0..1 呼吸

	# ① 飘柔颗粒 + 枝条都先画：枝的根部被躯干压住，才像从它身上长出来的
	_draw_motes(ci, c, r)
	_draw_twigs(ci, c, r)

	# ② 三层苔绿外辉光。最外只给 0.030 —— 低 alpha 的大色块叠在近黑背景上
	#    会变成一块「暗斑」，宁可层数多、每层都很淡
	ci.draw_circle(c, r * 1.26, Color(0.16, 0.52, 0.26, 0.030))
	ci.draw_circle(c, r * 1.15, Color(0.22, 0.66, 0.34, 0.055))
	ci.draw_circle(c, r * 1.06, Color(0.34, 0.86, 0.46, 0.080))

	# ③ 躯干：14 层同心圆从边到芯渐亮，高光偏左上（一束林间光斜着打进来）
	#    ⚠ 别用单色填充：纯色在这个尺寸下像一张贴纸，渐变才有活物的体积感
	var bands := 14
	for i in bands:
		var k: float = float(i) / float(bands - 1)
		ci.draw_circle(c + Vector2(-0.26, -0.30) * r * k, r * lerpf(1.0, 0.16, k),
			Color("#123d26").lerp(Color("#63cf80"), pow(k, 0.9)))

	# ④ 贴着躯干的藤枝：暗色枝骨 + 一道浅绿亮边，躯干才不是一颗光溜溜的球
	#    （小尺寸下这两笔就是「树皮」的全部信息量）
	_vine(ci, c + Vector2(-r * 0.88, r * 0.30), c + Vector2(-r * 0.10, -r * 0.62),
		c + Vector2(r * 0.92, r * 0.10), r, 3.0)
	_vine(ci, c + Vector2(-r * 0.72, -r * 0.50), c + Vector2(r * 0.26, r * 0.14),
		c + Vector2(r * 0.80, -r * 0.52), r, 2.2)
	_vine(ci, c + Vector2(-r * 0.46, r * 0.86), c + Vector2(r * 0.34, r * 0.52),
		c + Vector2(r * 0.86, r * 0.44), r, 2.0)

	# ⑤ 种子芯：胸中一点暖黄绿的活火，随呼吸涨缩
	var cs: float = r * (0.26 + 0.03 * br)
	ci.draw_circle(c, cs * 1.75, Color(0.70, 1.0, 0.52, 0.09 + 0.05 * br))
	ci.draw_circle(c, cs * 1.18, Color(0.62, 0.98, 0.46, 0.40))
	ci.draw_circle(c, cs * 0.72, Color(0.84, 1.0, 0.66, 0.94))
	ci.draw_circle(c + Vector2(-r * 0.035, -r * 0.045), cs * 0.26,
		Color(1.0, 1.0, 1.0, 0.95))

	# ⑥ 轮廓：一圈极细的亮边，把躯干从辉光里「切」出来
	ci.draw_arc(c, r, 0.0, TAU, 64, Color(0.66, 1.0, 0.60, 0.42), 1.8)

	# ⑦ 弓：一根弯枝（和头顶的枝同色），弦和箭才是发光的部分
	#    ⚠ 不要让整张弓都发光 —— 青色光弧压在绿球上远看就是一道「）括号」，
	#      反而看不出是弓；木色弓臂 + 发光箭，才既像精灵的武器又能一眼认出
	var fwd := Vector2.from_angle(_aim)
	var ready: float = 1.0 - clampf(_cd_t / maxf(shot_cd, 0.2), 0.0, 1.0)
	var bow_c: Vector2 = c + fwd * (r * 0.84)
	var span: float = r * 0.34
	var a0: float = _aim - PI * 0.52
	var a1: float = _aim + PI * 0.52
	ci.draw_arc(bow_c, span, a0, a1, 16, Color(0.15, 0.21, 0.09, 0.95), 3.4)
	ci.draw_arc(bow_c, span * 0.96, a0, a1, 16, Color(0.46, 0.66, 0.28, 0.90), 1.4)
	var e0: Vector2 = bow_c + Vector2.from_angle(a0) * span
	var e1: Vector2 = bow_c + Vector2.from_angle(a1) * span
	# 弓梢各缀一片小叶，一眼认出「这是枝条弯成的弓」
	_leaf(ci, e0, a0 + 1.5, r * 0.16, r * 0.055)
	_leaf(ci, e1, a1 - 1.5, r * 0.16, r * 0.055)
	# 弦：绷得越紧越亮
	var pull: Vector2 = bow_c - fwd * (span * 0.44 * (0.45 + 0.55 * ready))
	ci.draw_line(e0, pull, Color(0.80, 1.0, 0.90, 0.34 + 0.30 * ready), 1.3, true)
	ci.draw_line(e1, pull, Color(0.80, 1.0, 0.90, 0.34 + 0.30 * ready), 1.3, true)
	# 弦上的箭：冷却快好时一点点亮起来，看着「上膛完成」
	if ready > 0.50:
		var on: float = clampf((ready - 0.50) / 0.50, 0.0, 1.0)
		var tl: float = span * 1.90
		ci.draw_line(pull, pull + fwd * tl, Color(0.94, 1.0, 0.96, 0.62 * on), 2.0, true)
		ci.draw_circle(pull + fwd * tl, r * 0.040 * on + 1.0, Color(1.0, 1.0, 1.0, 0.90 * on))

	# ⑧ 出弓时的一下回弹（球往后坐、弓口喷一小团绿雾）
	if _muzzle_t > 0.0:
		var kick: float = _muzzle_t / MUZZLE_LIFE
		ci.draw_circle(c + fwd * (r * 1.02), r * 0.30 * (1.0 - kick),
			Color(0.72, 1.0, 0.74, 0.30 * kick))

	# ⑨ 受击闪白（自己画球就得自己闪）
	if flash > 0.02:
		ci.draw_circle(c, r, Color(1.0, 1.0, 1.0, flash * 0.32))


# 一次采样就够用的二次贝塞尔（枝、藤都靠它弯出自然的弧）
func _bez2(p0: Vector2, p1: Vector2, p2: Vector2, n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n + 1:
		var u: float = float(i) / float(n)
		pts.append(p0.lerp(p1, u).lerp(p1.lerp(p2, u), u))
	return pts


# 叶子：两段对称的弧拼成柳叶形，中间一根细叶脉
func _leaf(ci: CanvasItem, at: Vector2, ang: float, ln: float, wd: float) -> void:
	if ln < 1.0:
		return
	var d := Vector2.from_angle(ang)
	var n := Vector2(-d.y, d.x)
	var k := 8
	var pts := PackedVector2Array()
	for i in k + 1:
		var u: float = float(i) / float(k)
		pts.append(at + d * (ln * u) + n * (wd * sin(PI * u)))
	for i in range(k, -1, -1):
		var u: float = float(i) / float(k)
		pts.append(at + d * (ln * u) - n * (wd * sin(PI * u)))
	ci.draw_colored_polygon(pts, Color(0.56, 0.88, 0.42, 0.92))
	ci.draw_line(at, at + d * ln, Color(0.26, 0.52, 0.20, 0.75), 1.0, true)


# 贴在躯干上的一条藤枝：浅绿为主、暗色只压一道底，别画成「裂纹」
#   ⚠ 先画粗的暗色再压细的亮色，顺序反了就变成一条划痕
func _vine(ci: CanvasItem, p0: Vector2, p1: Vector2, p2: Vector2, r: float, w: float) -> void:
	var pts: PackedVector2Array = _bez2(p0, p1, p2, 16)
	ci.draw_polyline(pts, Color(0.06, 0.22, 0.11, 0.28), w, true)
	var lit: PackedVector2Array = PackedVector2Array()
	for p in pts:
		lit.append(p + Vector2(-0.6, -1.3) * (r * 0.03))
	ci.draw_polyline(lit, Color(0.62, 0.94, 0.50, 0.42), maxf(w * 0.52, 1.1), true)


# 头顶抽出的几根嫩枝（从球体背后长出去，梢上带叶）
#   ⚠ 枝朝「世界的上方」而不是跟着 `_aim` 转 —— 树是往上长的，
#     跟着瞄准方向转会变成一根天线，越看越怪
func _draw_twigs(ci: CanvasItem, c: Vector2, r: float) -> void:
	# [根部角度, 长度(×r), 弯折(×r), 叶长(×r)]
	#   角度铺满上半圈（-3.0 → -0.7），长短错开，才有「一丛枝」而不是一根芽
	var list := [
		[-2.96, 0.26, 0.22, 0.20],
		[-2.66, 0.46, 0.28, 0.24],
		[-2.32, 0.34, 0.10, 0.22],
		[-1.98, 0.72, -0.08, 0.28],
		[-1.64, 0.48, -0.18, 0.24],
		[-1.28, 0.38, -0.30, 0.22],
		[-0.94, 0.24, -0.18, 0.18],
	]
	var idx := 0
	for e in list:
		# 随风轻晃：角度上叠一点点正弦，别晃太大，晃大了像在抽搐
		var a: float = float(e[0]) + sin(_pulse * 0.7 + float(e[0]) * 1.7) * 0.022
		var ln: float = r * float(e[1])
		var dir := Vector2.from_angle(a)
		var nrm := Vector2(-dir.y, dir.x)
		var root: Vector2 = c + dir * (r * 0.92)
		var tip: Vector2 = root + dir * ln + nrm * (r * float(e[2]))
		var ctl: Vector2 = root + dir * (ln * 0.55) + nrm * (r * float(e[2]) * 1.9)
		var pts: PackedVector2Array = _bez2(root, ctl, tip, 10)
		# 深色枝骨 + 一道浅色亮边，小尺寸下才有「木质」的层次
		ci.draw_polyline(pts, Color(0.15, 0.21, 0.09, 0.95), 3.0, true)
		ci.draw_polyline(pts, Color(0.46, 0.66, 0.28, 0.85), 1.2, true)
		# ⚠ 一根枝只挂一片叶：七根枝各挂两片就是十四片，远看像一把绿蒲扇，
		#   完全看不出是枝。编号为偶数的枝再补一小片，才有疏密
		_leaf(ci, tip, a + float(e[2]) * 1.6, r * float(e[3]), r * float(e[3]) * 0.34)
		if idx % 2 == 0:
			_leaf(ci, pts[6], a - float(e[2]) * 2.8,
				r * float(e[3]) * 0.60, r * float(e[3]) * 0.20)
		idx += 1


# 飘柔颗粒：绕着精灵慢慢转的小光点
#   ⚠ 位置全由 `_pulse` 推出来，不存状态 —— 球库图标、回放快照都不会错位；
#     半径都在 1.06r 以上，所以画在躯干【之前】也不会被吃掉
func _draw_motes(ci: CanvasItem, c: Vector2, r: float) -> void:
	var t: float = _pulse
	for i in 10:
		var fi := float(i)
		var ph: float = fi * 0.87 + t * (0.26 + 0.05 * fi)
		var rad: float = r * (1.04 + 0.30 * absf(sin(fi * 2.11)))
		var p: Vector2 = c + Vector2(cos(ph), sin(ph) * 0.86) * rad \
			+ Vector2(0.0, sin(t * 1.3 + fi) * r * 0.06)
		var sz: float = r * (0.030 + 0.026 * absf(sin(fi * 3.7)))
		var al: float = 0.26 + 0.36 * (0.5 + 0.5 * sin(t * 1.9 + fi * 2.0))
		ci.draw_circle(p, sz * 3.4, Color(0.50, 1.0, 0.56, al * 0.16))
		ci.draw_circle(p, sz * 1.8, Color(0.62, 1.0, 0.60, al * 0.34))
		ci.draw_circle(p, sz, Color(0.94, 1.0, 0.82, al))



func draw_overlay(ci: CanvasItem, _font: Font) -> void:
	if world == null:
		return
	if not fx_on:
		return
	var wo: Vector2 = world.world_off
	var wz: float = world.world_zoom
	if wz <= 0.0:
		return

	_draw_trails(ci, wo, wz)
	_draw_bolts(ci, wo, wz)
	_draw_splits(ci, wo, wz)
	_draw_sparks(ci, wo, wz)
	# 命中闪光最后一个画：它是「白热」的那一下，压在分裂图案上面才像炸开的瞬间
	_draw_impacts(ci, wo, wz)
	# 恢复 main 的世界变换（原样，一个数都别改）
	ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))


# 拖尾：箭后面三截，越远越淡越细
func _draw_trails(ci: CanvasItem, wo: Vector2, wz: float) -> void:
	var tex = _tex.get(TEX_TRAIL)
	if tex == null or not trail_on:
		return
	var k: float = bolt_px / 256.0
	for b in _bolts:
		var tr: Array = b["trail"]
		var n: int = mini(3, tr.size())
		# ⚠⚠ 方向**必须**用箭自己的朝向 b["rot"]，不能拿「当前位置 - 历史点」去算。
		#   历史点是按 18px 一步采的，最近那个点就在箭屁股后面十几像素，
		#   一旦哪一帧没来得及采点（或者位移退化成 0），这个差值就是零向量，
		#   angle() 返回 0 → 拖尾整条甩成水平向左，**不管箭朝哪飞**。
		#   用户 2026-11-12 报的就是这个：「拖尾只会水平向左，不跟随箭的方向」
		var rot: float = float(b["rot"])
		for i in n:
			var h: Vector2 = tr[tr.size() - 1 - i]
			var a: float = float(TRAIL_ALPHA[i])
			var sc: float = k * (1.0 - TRAIL_SHRINK * float(i))
			ci.draw_set_transform(wo + h * wz, rot, Vector2(wz, wz) * sc)
			ci.draw_texture_rect(tex, Rect2(-252.0, -64.0, 256.0, 128.0), false,
				Color(1.0, 1.0, 1.0, a))


func _draw_bolts(ci: CanvasItem, wo: Vector2, wz: float) -> void:
	var tex = _tex.get(TEX_CORE)
	if tex == null:
		return
	var k: float = bolt_px / 256.0
	for b in _bolts:
		# 越往后分裂出来的越小一点，免得满屏一样粗
		var sc: float = k * (1.0 - 0.06 * float(b["depth"]))
		var a: float = 1.0
		# 免判定窗口里半透明 —— 玩家能看出「这两支刚生出来还没咬人」
		if float(b["ignore"]) > 0.0:
			a = 0.72
		ci.draw_set_transform(wo + (b["pos"] as Vector2) * wz, float(b["rot"]),
			Vector2(wz, wz) * sc)
		# 锚点 (206,128) = 箭尖，所以贴图矩形要把箭尖摆到原点上
		ci.draw_texture_rect(tex, Rect2(-206.0, -128.0, 256.0, 256.0), false,
			Color(1.0, 1.0, 1.0, a))


func _draw_impacts(ci: CanvasItem, wo: Vector2, wz: float) -> void:
	var tex = _tex.get(TEX_IMPACT)
	if tex == null or _impacts.is_empty():
		return
	for e in _impacts:
		var u: float = float(e["t"]) / maxf(float(e["life"]), 0.001)
		var ease: float = 1.0 - pow(1.0 - clampf(u, 0.0, 1.0), 2.4)
		var big: float = 0.42 + (1.32 - 0.42) * ease
		var sc: float = (impact_px / 256.0) * big * float(e.get("k", 1.0))
		var a: float = 1.0 - ease
		var c: Vector2 = e["pos"]
		var r0: float = float(e["rot"])
		# 头 70% 的时间里多叠一层【更小更亮的芯】：光靠贴图自己缩放，
		# 在满屏飞箭里只像「晃了一下」，加个白芯才读得出「打实了」
		if float(e.get("k", 1.0)) >= 0.999 and u < 0.70:
			var hot: float = (1.0 - u / 0.70) * 0.85
			ci.draw_set_transform(wo + c * wz, r0, Vector2(wz, wz) * (sc * 0.52))
			ci.draw_texture_rect(tex, Rect2(-128.0, -128.0, 256.0, 256.0), false,
				Color(1.0, 1.0, 1.0, hot))
		ci.draw_set_transform(wo + c * wz, r0, Vector2(wz, wz) * sc)
		ci.draw_texture_rect(tex, Rect2(-128.0, -128.0, 256.0, 256.0), false,
			Color(1.0, 1.0, 1.0, a))


func _draw_splits(ci: CanvasItem, wo: Vector2, wz: float) -> void:
	var tex = _tex.get(TEX_SPLIT)
	if tex == null or _splits.is_empty():
		return
	for e in _splits:
		var u: float = float(e["t"]) / maxf(float(e["life"]), 0.001)
		var ease: float = 1.0 - pow(1.0 - clampf(u, 0.0, 1.0), 2.4)
		var big: float = 0.60 + (1.55 - 0.60) * ease
		var sc: float = (split_px / 256.0) * big
		# ⚠ 比规格的 1-ease 衰减更慢：按规格走，绽放后半段几乎看不见，
		#   「一变二」这个信息就丢了 —— 这套特效的成败全在这一下
		var a: float = 1.0 - ease * 0.65
		# ⚠ 旋转固定 = 入射方向，绝不随机：这张图在告诉玩家「两支往哪飞」
		ci.draw_set_transform(wo + (e["pos"] as Vector2) * wz, float(e["rot"]),
			Vector2(wz, wz) * sc)
		ci.draw_texture_rect(tex, Rect2(-84.0, -128.0, 256.0, 256.0), false,
			Color(1.0, 1.0, 1.0, a))


# 光尘：两层圆叠出来的柔边小光点（规格：不许是纯圆点，要带青晕）
func _draw_sparks(ci: CanvasItem, wo: Vector2, wz: float) -> void:
	if _sparks.is_empty():
		return
	for e in _sparks:
		var u: float = float(e["t"]) / maxf(float(e["life"]), 0.001)
		var k: float = 1.0 - clampf(u, 0.0, 1.0)
		# 先小后大：0.5 → 1.2（规格给的曲线）
		var sz: float = (0.5 + 0.7 * clampf(u, 0.0, 1.0)) * wz
		var p: Vector2 = wo + (e["pos"] as Vector2) * wz
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		ci.draw_circle(p, 7.0 * sz, Color(0.21, 0.91, 0.77, 0.26 * k))
		ci.draw_circle(p, 3.4 * sz, Color(0.55, 1.0, 0.90, 0.55 * k))
		ci.draw_circle(p, 1.6 * sz, Color(1.0, 1.0, 1.0, 0.90 * k))
	ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))


# ═══════════════════════════════════════════════════════════════
#  参数面板
# ═══════════════════════════════════════════════════════════════
func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "shot_cd", "label": "每隔几秒射一发", "type": "num", "min": 0.4, "max": 20.0, "step": 0.1, "group": G_ATK},
		{"key": "bolt_speed", "label": "★ 箭的飞行速度", "type": "num", "min": 120.0, "max": 2000.0, "step": 10.0, "group": G_ATK},
		{"key": "bolt_damage", "label": "★ 每命中一次掉多少血", "type": "num", "min": 0.0, "max": 100.0, "step": 0.5, "group": G_ATK},
		{"key": "bolt_radius", "label": "判定半径", "type": "num", "min": 1.0, "max": 40.0, "step": 1.0, "group": G_ATK},
		{"key": "seek_range", "label": "索敌距离", "type": "num", "min": 100.0, "max": 2400.0, "step": 20.0, "group": G_ATK},
		{"key": "bolt_life", "label": "★ 一支箭最多活几秒", "type": "num", "min": 0.3, "max": 20.0, "step": 0.1, "group": G_ATK},

		{"key": "split_times", "label": "★ 至多分裂几次（1 次变 2 支）", "type": "num", "min": 0.0, "max": 5.0, "step": 1.0, "group": G_SPLIT},
		{"key": "split_angle", "label": "★ 单侧张角（度，素材按 17° 画的）", "type": "num", "min": 1.0, "max": 60.0, "step": 1.0, "group": G_SPLIT},
		{"key": "split_speed_k", "label": "子箭速度倍数", "type": "num", "min": 0.3, "max": 1.5, "step": 0.02, "group": G_SPLIT},
		{"key": "child_ignore", "label": "★ 子箭免判定窗口（秒）", "type": "num", "min": 0.0, "max": 0.8, "step": 0.01, "group": G_SPLIT},

		{"key": "bounce_on", "label": "★ 撞墙反弹", "type": "bool", "group": G_SPLIT},
		{"key": "bounce_max", "label": "★ 每支箭最多弹几次", "type": "num", "min": 0.0, "max": 30.0, "step": 1.0, "group": G_SPLIT},

		{"key": "bolt_px", "label": "箭的画面长度（像素）", "type": "num", "min": 20.0, "max": 260.0, "step": 2.0, "group": G_LOOK},
		{"key": "impact_px", "label": "命中闪光大小", "type": "num", "min": 20.0, "max": 300.0, "step": 4.0, "group": G_LOOK},
		{"key": "split_px", "label": "分裂绽放大小", "type": "num", "min": 20.0, "max": 360.0, "step": 4.0, "group": G_LOOK},
		{"key": "trail_on", "label": "拖尾", "type": "bool", "group": G_LOOK},
		{"key": "fx_on", "label": "整套特效开关", "type": "bool", "group": G_LOOK},
	])
	return d


func codex_intro() -> String:
	return "口袋里装着一整窝会自己生孩子的弩箭。一箭打上去不炸，反而从箭头那儿岔成两支，各自偏一点点继续飞——打中一次变两支，再中一次变四支。箭打在墙上还会弹回来，所以房间越小它越难缠。"


func codex_points() -> Array:
	return [
		"隔几秒朝最近的敌人射一支青绿光弩箭",
		"箭打到人【不会消失】：当场裂成两支，各偏 ±17° 继续飞",
		"最多裂 3 次 —— 1 支变 2、4、8 支，一波箭最多 15 次命中",
		"分裂前后都能在墙上反弹，每支箭自己数 4 次",
		"子箭刚生出来的 0.16 秒不判定命中（不然会在敌人身上当场再裂一次）",
		"每支箭只咬一口：打中之后要么裂开、要么散掉，不会追着同一个人啃",
	]
