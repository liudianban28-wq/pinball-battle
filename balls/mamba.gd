extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  曼巴球
#  · 每 charge_cd 秒攒一发肘击，最多存 charge_max 发；存着没用就一直「微微颤抖」
#  · 敌人贴到球面 elbow_reach 以内 → 立刻肘击：造成伤害 + 强制击退
#  · 击退分两段：
#      ① 固定 push_base（100），跟质量无关
#      ② 按「push_mass_ref（50）质量为基准」给 push_extra（1000）：
#         距离 = push_extra × push_mass_ref / 敌人质量 —— 轻球飞得远、重球推不动
#         质量要先过一道边际下限 push_mass_floor（35）：比 35 更轻也不再多推，
#         否则 1/mass 在轻球那头发散（音速球 mass=1 会被推出 5 万像素）
#  · 被推着飞的时候：撞墙掉 wall_damage，撞到别的球掉 ball_damage
#  · 正在被击退的敌人不会被再肘一次（基类 launched_now()）
#  · 击退期间【曼巴自己的本体碰撞伤害不生效】——这一下由肘击结算，不许重复
#  数值全在参数界面调
# ═══════════════════════════════════════════════════════════════

const G_CHARGE := "蓄力"
const G_ELBOW := "肘击"
const G_PUSH := "击退"
const G_LOOK := "外观"
const G_SFX := "音效"

# ── 素材插槽（外观由用户提供，丢文件进来就自动换，不用改代码）
#   res://balls/art/mamba/body.png            球体（正方形、透明底，按碰撞圆缩放到直径）
#   res://balls/art/mamba/charge.png          满能量光晕（可选，叠在球外面转）
#   res://balls/art/mamba/elbow_01.png …      肘击特效序列帧（按文件名排序播；单帧也行）
#   一个都没有 → 全部走下面的程序化占位绘制，游戏照跑
const ART_DIR := "res://balls/art/mamba/"
const ART_BODY := "body.png"
const ART_AURA := "charge.png"
const ART_FX_PREFIX := "elbow_"
const FX_FPS := 30.0         # 序列帧按多少帧/秒播（做素材脚本也是 30fps 出的）
const FX_TIME_PROC := 0.28   # 没有序列帧时，程序化冲击波持续多久

var body_scale := 1.0        # 球体贴图多大：直径 = 碰撞圆直径 × 这个（超 1.2 玩家会误判大小）
var fx_scale := 2.2          # 肘击特效多大：高度 = 碰撞圆直径 × 这个（素材是整只手臂）
# ── 音效开关（2026-12-14 用户：有时候不想让他播）
#   两个都是「专属曲」的闸门，只管曼巴自己的胜利/阵亡曲，别的音效一律不碰
var win_music_on := true     # 赢下整局时播不播庆祝曲
var death_music_on := true   # 阵亡时播不播阵亡曲
var fx_rot := -40.0          # 特效素材的朝向修正（度）：素材里肘尖是朝右下约 40°，
                             # 这里转 -40 让它对准「往敌人那边」

# ── 可调参数
var charge_cd := 5.0         # 几秒攒一发
var charge_max := 2.0        # 最多存几发（float：参数系统要整数型也用 float 声明）
var elbow_reach := 50.0      # 敌人离【球面】多近就肘（不是中心距，球半径不算在内）
var elbow_damage := 8.0      # 肘击本身伤害
var push_base := 100.0       # 第一段固定击退距离
var push_mass_ref := 50.0    # 第二段的基准质量（这个质量推出 push_extra 那么远）
var push_extra := 1000.0     # 第二段在基准质量下的距离
var push_mass_floor := 35.0  # ★ 边际下限：质量比这更轻也不再往前多推（见 _elbow 的注释）
var push_speed := 1100.0     # 推着飞多快（像素/秒，只影响观感时长）
var wall_damage := 6.0       # 被推着撞墙掉多少
var ball_damage := 4.0       # 被推着撞到别的球掉多少
var idle_shake := 2.4        # 满能量时外圈抖动幅度（像素）

# ── 运行时状态
var _charges := 0            # 攒了几发
var _charge_t := 0.0         # 距下一发的时间
var _hit = null              # 正在被肘飞的球
var _hit_dir := Vector2.ZERO
var _hit_left := 0.0         # 还剩多少距离
var _bounce_cd := 0.0        # 撞墙/撞球的扣血冷却（防贴边抖动时每帧掉血）
var _trem := 0.0             # 抖动相位
var _elbow_anim := 0.0       # 肘击特效剩余（1 → 0）
var _elbow_dur := 0.28       # 这特效总共多久（有序列帧就按帧数除以 FX_FPS）
var _elbow_ang := 0.0        # 这一肘朝哪
var _elbow_at := Vector2.ZERO  # 被肘那一下它站在哪（爆点画在这儿，不然被球体盖住）

# ── 素材（on_spawn 时扫一次，缺就是 null / 空数组）
var body_tex: Texture2D = null
var aura_tex: Texture2D = null
var fx_frames: Array = []
var _art_scanned := false


func _init() -> void:
	display_name = "曼巴球"
	color = Color("#6d3fd4")
	radius = 54.0
	hp = 105.0
	max_hp = 105.0
	mass = 80.0
	travel_speed = 480.0
	contact_damage = 0.4


func on_spawn() -> void:
	_charges = 0
	_charge_t = 0.0
	_trem = 0.0
	_elbow_anim = 0.0
	_elbow_at = Vector2.ZERO
	_hit = null
	_hit_left = 0.0
	_hit_dir = Vector2.ZERO
	_bounce_cd = 0.0
	_load_art()


# 扫一遍素材目录。只扫一次：目录里没东西也不报错，直接走程序化占位外观
func _load_art() -> void:
	if _art_scanned:
		return
	_art_scanned = true
	body_tex = _art_tex(ART_BODY)
	aura_tex = _art_tex(ART_AURA)
	fx_frames = _art_frames(ART_FX_PREFIX)


func _art_tex(name: String):
	var p: String = ART_DIR + name
	if not ResourceLoader.exists(p):
		return null
	return load(p)


# 序列帧：elbow_01.png / elbow_1.png / elbow_a.png 都认，按文件名排序当播放顺序
func _art_frames(prefix: String) -> Array:
	var out: Array = []
	var d: DirAccess = DirAccess.open(ART_DIR)
	if d == null:
		return out
	var names: Array = []
	for f in d.get_files():
		var low: String = String(f).to_lower()
		if low.begins_with(prefix) and low.ends_with(".png"):
			names.append(String(f))
	if names.is_empty():
		return out
	names.sort()
	for f in names:
		var t = load(ART_DIR + str(f))
		if t != null:
			out.append(t)
	return out


func on_battle_reset() -> void:
	on_spawn()


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "charge_cd", "label": "★ 几秒攒一发（秒）", "type": "num", "min": 0.5, "max": 30.0, "step": 0.1, "group": G_CHARGE},
		{"key": "charge_max", "label": "★ 最多存几发", "type": "num", "min": 1.0, "max": 9.0, "step": 1.0, "group": G_CHARGE},
		{"key": "idle_shake", "label": "满能量时外圈抖动（像素）", "type": "num", "min": 0.0, "max": 12.0, "step": 0.2, "group": G_CHARGE},

		{"key": "elbow_reach", "label": "★ 多近才肘（从球面算）", "type": "num", "min": 0.0, "max": 400.0, "step": 5.0, "group": G_ELBOW},
		{"key": "elbow_damage", "label": "★ 肘击伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.5, "group": G_ELBOW},

		{"key": "push_base", "label": "★ 第一段固定击退距离", "type": "num", "min": 0.0, "max": 1000.0, "step": 10.0, "group": G_PUSH},
		{"key": "push_mass_ref", "label": "★ 第二段基准质量", "type": "num", "min": 1.0, "max": 1000.0, "step": 5.0, "group": G_PUSH},
		{"key": "push_extra", "label": "★ 基准质量下的第二段距离", "type": "num", "min": 0.0, "max": 5000.0, "step": 50.0, "group": G_PUSH},
		{"key": "push_mass_floor", "label": "★ 边际下限质量（比这更轻不再多推）", "type": "num", "min": 1.0, "max": 200.0, "step": 1.0, "group": G_PUSH},
		{"key": "push_speed", "label": "推着飞多快（像素/秒）", "type": "num", "min": 100.0, "max": 4000.0, "step": 50.0, "group": G_PUSH},
		{"key": "wall_damage", "label": "被推着撞墙的伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.5, "group": G_PUSH},
		{"key": "ball_damage", "label": "被推着撞到球的伤害", "type": "num", "min": 0.0, "max": 100.0, "step": 0.5, "group": G_PUSH},

		# 素材放进 res://balls/art/mamba/ 之后这两个才有东西可调
		{"key": "body_scale", "label": "球体贴图倍率", "type": "num", "min": 0.4, "max": 2.0, "step": 0.02, "group": G_LOOK},
		{"key": "fx_scale", "label": "肘击特效倍率", "type": "num", "min": 0.3, "max": 5.0, "step": 0.05, "group": G_LOOK},
		{"key": "fx_rot", "label": "肘击朝向修正（度）", "type": "num", "min": -180.0, "max": 180.0, "step": 2.0, "group": G_LOOK},

		# 音效开关：有时候不想让他播（2026-12-14 用户要求）
		{"key": "win_music_on", "label": "胜利音效（赢下整局时播）", "type": "bool", "group": G_SFX},
		{"key": "death_music_on", "label": "战败音效（阵亡时播）", "type": "bool", "group": G_SFX},
	])
	return d


func codex_intro() -> String:
	return "西装革履的拳头。它不追人，只是一拳一拳把力气攒着；等谁凑到面前，一肘子把人轰出去——轻的被甩得老远，重的也退几步，路上撞墙撞球全是伤。"


func codex_points() -> Array:
	return [
		"每过几秒攒一发肘击，最多存两发；攒着不用，外圈会一直微微抖",
		"敌人贴到球面很近就出手：肘击伤害 + 强制击退",
		"击退分两段：一段固定距离，一段按敌人质量追加——轻球飞得远、重球推不动（有质量下限，防止把轻球送穿场地）",
		"被推飞的人沿途撞墙、撞球会持续掉血，撞一次弹一次，方向按质量和弹性算",
		"击退期间曼巴自己的本体碰撞伤害不结算——这一下就是这记肘击",
		"已经处于击退状态的人不会被再次肘击",
		"「蓄力 / 肘击 / 击退」三组参数都能在参数页调",
	]


func charges_i() -> int:
	return mini(maxi(int(round(charge_max)), 1), _charges)


func charges_max_i() -> int:
	return maxi(int(round(charge_max)), 1)


# 专属音乐：阵亡 / 赢下整局（素材由用户给，见 _工具/做音乐_曼巴.py）
#   空串 = 这次不播，main 那边 play_music("") 直接返回
func death_music() -> String:
	return "mamba_death" if death_music_on else ""


func win_music() -> String:
	return "mamba_win" if win_music_on else ""


# 被压制：肘击当场作废、正在飞的也放人（不能把人钉在里面）
func interrupt_skill() -> void:
	_end_launch()


func phase_text() -> String:
	if _hit != null and is_instance_valid(_hit):
		return "击退 %.0f" % maxf(_hit_left, 0.0)
	return "肘 %d/%d" % [charges_i(), charges_max_i()]


# ═══════════════════════════════════════════════════════════════
#  行为
# ═══════════════════════════════════════════════════════════════

func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		_end_launch()
		return

	_trem += dt
	_elbow_anim = maxf(0.0, _elbow_anim - dt / maxf(_elbow_dur, 0.02))

	# 禁技（东皇压制）期间：不攒、不肘，手上推着的人也放开
	if skill_blocked():
		_end_launch()
		return
	if captured_by != null:
		# 被卷：已经把人推出去的那一记照常走完；不再攒肘/起新的肘击
		_tick_launch(dt)
		return

	# ① 蓄力。节奏跟全场统一：套 rate_mult（被减速就攒得慢，和别的技能一个口径）。
	#    ⚠ 定身（stun）不影响 rate_mult，所以被定住、被东皇压着的时候照样按秒攒 —— 这条
	#      是全局约定，别在这里自己改口径
	if _charges < charges_max_i():
		var step: float = maxf(charge_cd, 0.1)
		_charge_t += dt * rate_mult()
		while _charge_t >= step and _charges < charges_max_i():
			_charge_t -= step
			_charges += 1
			_play_sfx("mamba_charge", 0.0)
		if _charges >= charges_max_i():
			_charge_t = 0.0

	# ② 推进正在飞的敌人（先推完，再判断能不能肘下一个）
	_tick_launch(dt)

	# ③ 找目标肘
	_tick_elbow()


func _tick_elbow() -> void:
	if _charges <= 0 or _hit != null or world == null:
		return
	var reach: float = maxf(elbow_reach, 0.0)
	var best = null
	var best_d := INF
	# ⚠ 遍历 world.balls 而不是 players()：players() 是专门用来「数参赛者」的集合，
	#   毛猴这类附属实体被滤掉了。可毛猴除了没技能，特性跟正常球一模一样
	#   （能撞、能被打、能挡路），曼巴当然该肘它 —— 用户 2026-11-10 报
	for b in foe_pool():
		if b == self or b.is_gone() or is_ally(b):
			continue
		# 已经被定住 / 已经在被击退的，不肘：前者推不动，后者人会飞歪
		if b.stays_still() or b.launched_now():
			continue
		var gap: float = pos.distance_to(b.pos) - radius - b.hit_radius()
		if gap <= reach and gap < best_d:
			best = b
			best_d = gap
	if best == null:
		return
	_elbow(best)


func _elbow(tgt) -> void:
	_charges -= 1
	if _charges <= 0:
		_charge_t = 0.0

	var dir: Vector2 = tgt.pos - pos
	if dir.length() < 0.001:
		dir = vel.normalized() if vel.length() > 0.001 else Vector2.RIGHT
	dir = dir.normalized()
	_elbow_ang = dir.angle()
	_elbow_at = tgt.pos
	_elbow_anim = 1.0
	# 有序列帧就按帧数走（30fps 出的 15 帧 = 0.5 秒），没素材就用固定的短冲击波
	_elbow_dur = float(fx_frames.size()) / FX_FPS if fx_frames.size() > 0 else FX_TIME_PROC

	if world != null:
		world.damage(tgt, maxf(elbow_damage, 0.0), self)
	# ⚠ 音效必须紧贴着 world.damage() 这一句：出伤和出声同一帧。
	#   用户 2026-11-09：「攻击音效有点滞后，要在出伤的一瞬间一起出来」——
	#   别把它挪到下面算完击退 / apply_stun 之后，多出来的那一小段虽然还是同一帧，
	#   但读代码的人会以为可以随便挪，迟早挪出真延迟
	_play_sfx("mamba_elbow", 0.0)
	if tgt.is_gone():
		return

	# ⚠ 肘到的是「戟的假目标」→ 只出伤害，不肘开。
	#   用户 2026-11-25：「曼巴为什么不能肘击三叉戟？不过这里曼巴我得提醒你，
	#   曼巴肘击只能对三叉戟造成伤害而不能肘开」。
	#   戟是插在场地内壁上的兵器，被肘得「飞出去」既说不通，也等于白送位移；
	#   所以这里到此为止：不进 _hit 追踪、不打标记、不定身、不推位置。
	#   ⚠ 必须在 world.damage() 之后 return，伤害本身是照常结算的
	if tgt.get("is_pin_proxy") == true:
		return

	# 两段击退：固定 100 + 按质量折算的 1000×50/mass
	# ⚠ 质量要过一道「边际下限」：1/mass 这条曲线在轻球那一头是发散的 ——
	#   音速球 mass=1 会算出 50×1000 = 50000 像素，按 1100px/s 得飞 45 秒，
	#   被肘一次就再也停不下来（用户 2026-11-09 报）。所以低于 push_mass_floor(35)
	#   就按 35 算：质量越轻仍然推得越远，但到 35 附近增量收益归零，再轻也不多推。
	#   35 以上（含基准 50 和更重的）一个字节都没变。
	var m: float = maxf(float(tgt.mass), maxf(push_mass_floor, 1.0))
	var extra: float = maxf(push_extra, 0.0) * maxf(push_mass_ref, 0.0) / m
	_hit = tgt
	_hit_dir = dir
	_hit_left = maxf(push_base, 0.0) + extra
	_bounce_cd = 0.0
	# 标记 + 定住：标记让别的曼巴知道「这个别再肘」，定身让它自己别跑
	tgt.launched_t = 0.12
	tgt.apply_stun(0.12, -dir)


func _tick_launch(dt: float) -> void:
	if _hit == null:
		return
	if not is_instance_valid(_hit) or _hit.is_gone():
		_end_launch()
		return

	var tgt = _hit
	tgt.launched_t = 0.12
	tgt.apply_stun(0.12, -_hit_dir)
	_bounce_cd = maxf(0.0, _bounce_cd - dt)

	var step: float = minf(maxf(push_speed, 1.0) * dt, _hit_left)
	if step <= 0.0001:
		_end_launch()
		return
	var from_pos: Vector2 = tgt.pos
	var want: Vector2 = tgt.pos + _hit_dir * step

	# ① 撞墙：反弹，不结束（用户要求「持续碰撞反弹」，撞一下就停是 bug）
	#    ⚠ 同一面墙 0.06 秒内只扣一次血：贴边抖动时不然会一帧一帧地掉
	if world != null:
		var lim := _wall_limit(tgt.radius)
		var bx := false
		var by := false
		if want.x < lim.position.x:
			want.x = lim.position.x
			_hit_dir.x = absf(_hit_dir.x)
			bx = true
		elif want.x > lim.end.x:
			want.x = lim.end.x
			_hit_dir.x = -absf(_hit_dir.x)
			bx = true
		if want.y < lim.position.y:
			want.y = lim.position.y
			_hit_dir.y = absf(_hit_dir.y)
			by = true
		elif want.y > lim.end.y:
			want.y = lim.end.y
			_hit_dir.y = -absf(_hit_dir.y)
			by = true
		if (bx or by) and _bounce_cd <= 0.0:
			world.damage(tgt, maxf(wall_damage, 0.0), self)
			_bounce_cd = 0.06

		# ①.5 撞笼壁：2026-12-11 用户「曼巴肘击其他球到囚笼壁上为什么会粘住？而不是反弹」
		#   ⚠⚠ 根因：我们的位移是【状态驱动】的（want = tgt.pos + _hit_dir * step 然后直接写 pos），
		#     球身上的 vel 压根没人看；而笼壁 _resolve() 只会反弹 b.vel —— 弹了也白弹，
		#     下一帧 _hit_dir 又把它拱回墙里，看上去就是「粘在笼壁上」。
		#     所以这里必须把 want 和 _hit_dir 一起交给笼壁修，跟撞场地墙同一套结算。
		var sr: Dictionary = shove_off_props(from_pos, want, float(tgt.collision_radius()), _hit_dir)
		if bool(sr["hit"]):
			want = sr["pos"]
			_hit_dir = sr["dir"]
			want = Vector2(clampf(want.x, lim.position.x, lim.end.x), clampf(want.y, lim.position.y, lim.end.y))
			if _bounce_cd <= 0.0:
				world.damage(tgt, maxf(wall_damage, 0.0), self)
				_bounce_cd = 0.06

		# ② 撞到别的球：按两边质量算，不是像撞墙一样一律弹回来
		#   （用户 2026-11-09：「第二段途中撞到球不应该按照正常的质量计算碰撞结果吗」）
		#    · 撞得动（自己更重）→ 照原方向继续，位置交给本帧稍后的 _collide 按质量分开
		#    · 撞不动（对面更重 / 无限质量 / 临时锚点）→ 停在它表面，按弹性公式反弹
		for b in world.balls:
			if b == self or b == tgt or b.is_gone() or is_ally(b):
				continue
			var gap: float = tgt.radius + b.radius
			if want.distance_to(b.pos) >= gap:
				continue
			var n: Vector2 = want - b.pos
			if n.length() < 0.001:
				n = -_hit_dir
			n = n.normalized()

			var m1: float = maxf(float(tgt.mass), 1.0)
			var m2: float = maxf(float(b.mass), 1.0)
			var total_m: float = m1 + m2
			var sp: float = maxf(push_speed, 1.0)
			var v1n: float = _hit_dir.dot(n) * sp      # 自己沿法线的速度（迎面撞是负的）
			var v2n: float = b.vel.dot(n)
			var v1n_new: float = (v1n * (m1 - m2) + 2.0 * m2 * v2n) / total_m
			var v2n_new: float = (v2n * (m2 - m1) + 2.0 * m1 * v1n) / total_m
			var solid: bool = b.infinite_mass or b.is_anchor()

			if solid or v1n_new > -0.05 * sp:
				# 撞不动：停在它表面，方向按弹性公式转（对面越重转得越狠；撞墙就是全反射）
				want = b.pos + n * (gap + 0.5)
				var vt: Vector2 = _hit_dir * sp - n * v1n
				var nv: Vector2 = vt + n * (v1n if solid else v1n_new)
				if nv.length() > 0.05 * sp:
					_hit_dir = nv.normalized()
				else:
					_hit_dir = _hit_dir.bounce(n)      # 正面撞上一样重 / 更重的：弹回来
			else:
				# 撞得动：把速度冲击按质量给对面，自己照原方向继续飞
				b.vel += n * (v2n_new - v2n)

			if _bounce_cd <= 0.0:
				world.damage(tgt, maxf(ball_damage, 0.0), self)
				_bounce_cd = 0.06

	tgt.pos = want
	_hit_left -= step
	if _hit_left <= 0.0001:
		_end_launch()


# 场地可用区域（已按球的半径往里缩）
func _wall_limit(r: float) -> Rect2:
	var a: Rect2 = world.ARENA
	var pad := Vector2(r, r)
	return Rect2(a.position + pad, a.size - pad * 2.0)


func _end_launch() -> void:
	if _hit != null and is_instance_valid(_hit):
		_hit.launched_t = 0.0
		# ⚠ 只解我们自己施加的那一小段定身。要是它同时被东皇压制着（stun 好几秒），
		#   这里 release 会把别人的禁锢一起解掉
		if _hit.stun_t > 0.0 and _hit.stun_t <= 0.30:
			_hit.release_stun()
	_hit = null
	_hit_left = 0.0


# 击退期间自己的碰撞伤害不生效（用户要求）：这一下已经由肘击 + 撞击结算过
func on_contact(other) -> void:
	if _hit != null and is_instance_valid(_hit):
		return
	super.on_contact(other)


func _play_sfx(key: String, vol_db: float) -> void:
	if world != null and world.has_method("play_sfx"):
		world.play_sfx(key, pos, vol_db)


# ═══════════════════════════════════════════════════════════════
#  绘制
#  两套并存：
#   ① 有素材（res://balls/art/mamba/）→ 贴图 / 序列帧
#   ② 没素材 → 下面这套程序化占位外观（紫球 + 蓄力槽 + 冲击波）
#  两套都保持「蓄力槽画在球外」——那是玩法信息，不是外观，换成什么皮都得看得见
# ═══════════════════════════════════════════════════════════════

# 自带外形：有 body.png 就让 main 别画实心圆，改由 draw_extra 贴图
func has_custom_body() -> bool:
	return body_tex != null


func draw_extra(ci, _font) -> void:
	if body_tex != null:
		_draw_body(ci)
	if aura_tex != null:
		_draw_aura(ci)

	# ① 蓄力槽：球外一圈，一格一发。没攒的那格画一条暗底，看得见「还差几发」
	var n: int = charges_max_i()
	var rr: float = radius + 18.0
	for i in n:
		var a0: float = -PI * 0.5 + TAU * float(i) / float(n) + 0.14
		var a1: float = a0 + TAU / float(n) - 0.28
		ci.draw_arc(pos, rr, a0, a1, 24, Color(0.44, 0.34, 0.62, 0.50), 7.0)
		if i < _charges:
			ci.draw_arc(pos, rr, a0, a1, 24, Color(1.0, 0.86, 0.42, 0.98), 7.0)
			ci.draw_arc(pos, rr, a0, a1, 24, Color(1.0, 0.98, 0.84, 0.85), 2.6)

	# ② 有能量就一直微微抖：外圈一层跟着相位甩动的光，攒得越多越亮
	#    ⚠ 有素材的时候这段画得淡一点，别把用户的美术糊了
	var art_k: float = 0.42 if body_tex != null else 1.0
	if _charges > 0:
		var amp: float = maxf(idle_shake, 0.0)
		var lit: float = 0.30 + 0.22 * float(_charges) / float(maxi(charges_max_i(), 1))
		for k in 3:
			var ph: float = _trem * (7.0 + float(k) * 2.3) + float(k) * 2.1
			var off := Vector2(sin(ph), cos(ph * 1.3)) * amp
			ci.draw_arc(pos + off, radius + 10.0 + float(k) * 5.0, 0.0, TAU, 56,
				Color(1.0, 0.84, 0.40, lit * art_k * (1.0 - 0.22 * float(k))), 3.0)

	# ③ 肘击
	#   ⚠ 有素材时：手臂整块画在【球体下面】（draw_under），这里只补个白闪 ——
	#     手臂是一大块不透明的肉，画在球上面会把两个球连血量数字一起糊掉，
	#     玩家根本看不清谁挨了这一下。压在球下面反而像「手臂从球背后抡出去」
	if _elbow_anim > 0.001:
		if fx_frames.is_empty():
			_draw_elbow_proc(ci)
		else:
			_draw_elbow_flash(ci)


# 有素材时，手臂 + 冲击环画在球体之前（地基那层）
func draw_under(ci, _font) -> void:
	if _elbow_anim > 0.001 and not fx_frames.is_empty():
		_draw_elbow_frames(ci)

# ── 球体贴图：按碰撞圆缩放到直径 × body_scale，宽高比跟着原图走
func _draw_body(ci) -> void:
	var sz: Vector2 = body_tex.get_size()
	if sz.y <= 0.0:
		return
	var hh: float = radius * 2.0 * body_scale
	var sc: float = hh / sz.y
	var ww: float = sz.x * sc
	ci.draw_texture_rect(body_tex, Rect2(pos - Vector2(ww, hh) * 0.5, Vector2(ww, hh)), false,
		Color(1.0, 1.0, 1.0, 1.0))
	# ⚠ main 因为 has_custom_body 不再画那圈暗边和受击闪白，这里自己补
	ci.draw_arc(pos, radius - 1.5, 0.0, TAU, 48, Color(0, 0, 0, 0.28), 3.0)
	if flash > 0.02:
		ci.draw_circle(pos, radius, Color(1, 1, 1, flash * 0.3))


# ── 满能量光晕：只在有能量时转，攒满两格最亮
func _draw_aura(ci) -> void:
	if _charges <= 0:
		return
	var sz: Vector2 = aura_tex.get_size()
	if sz.y <= 0.0:
		return
	var k: float = 0.35 + 0.65 * float(_charges) / float(maxi(charges_max_i(), 1))
	var pulse: float = 0.86 + 0.14 * sin(_trem * 6.0)
	var hh: float = radius * 2.0 * body_scale * 1.55 * pulse
	var sc: float = hh / sz.y
	var ww: float = sz.x * sc
	_draw_rot(ci, pos, _trem * 1.6, aura_tex,
		Rect2(-Vector2(ww, hh) * 0.5, Vector2(ww, hh)), Color(1.0, 1.0, 1.0, 0.85 * k))


# ── 肘击序列帧：整段动画按 _elbow_anim 的进度抽帧，画在挨肘的那个人身上、朝他飞的方向
#   ⚠ 用户给的素材是「一段很糊的挥肘特写」，原样贴上只是一团褐色 ——
#     所以下面三层一起上：往外扩的冲击环（打底）+ 素材帧（主体）+ 起手 0.12 秒的白闪
func _draw_elbow_frames(ci) -> void:
	var n: int = fx_frames.size()
	var u: float = clampf(_elbow_anim, 0.0, 1.0)
	var grow: float = 1.0 - u
	var hit_at: Vector2 = _elbow_at if _elbow_at != Vector2.ZERO else pos
	# 素材是整只手臂，画在「自己 → 目标」中间：手臂从曼巴这边伸出去，
	# 肘尖落在目标身上。画在自己身上会把自己糊住，画在目标身上会把目标糊住
	var at: Vector2 = (pos + hit_at) * 0.5

	# ① 打底：一圈往外扩的环，标出这一下的爆点
	ci.draw_arc(hit_at, radius + 18.0 + 92.0 * grow, 0.0, TAU, 64,
		Color(1.0, 0.90, 0.62, 0.50 * u), 2.0 + 7.0 * u)

	# ② 素材帧
	var idx: int = clampi(int((1.0 - u) * float(n)), 0, n - 1)
	var tex: Texture2D = fx_frames[idx]
	var sz: Vector2 = tex.get_size()
	if sz.y > 0.0:
		var hh: float = radius * 2.0 * fx_scale
		var sc: float = hh / sz.y
		var ww: float = sz.x * sc
		_draw_rot(ci, at, _elbow_ang + deg_to_rad(fx_rot), tex,
			Rect2(-Vector2(ww, hh) * 0.5, Vector2(ww, hh)),
			Color(1.0, 1.0, 1.0, clampf(u * 1.4, 0.0, 1.0)))

	# ③ 白闪：只在前 1/4 出现，不给整段动画糊一层白
	if u > 0.72:
		var k: float = (u - 0.72) / 0.28
		ci.draw_circle(hit_at, radius * 0.55 * (0.6 + 0.4 * k), Color(1.0, 1.0, 1.0, 0.30 * k))


# 白闪单独一层（画在球体之上，不然一闪就被球挡住）
func _draw_elbow_flash(ci) -> void:
	var u: float = clampf(_elbow_anim, 0.0, 1.0)
	if u <= 0.72:
		return
	var hit_at: Vector2 = _elbow_at if _elbow_at != Vector2.ZERO else pos
	var k: float = (u - 0.72) / 0.28
	ci.draw_circle(hit_at, radius * 0.55 * (0.6 + 0.4 * k), Color(1.0, 1.0, 1.0, 0.30 * k))


# 带旋转的贴图。⚠ draw_set_transform 是【替换】不是【相乘】，
# 场景那套「world_zoom + world_off」必须自己叠回去，画完也要还原（见 cannon.gd 的注释）
func _draw_rot(ci, at: Vector2, ang: float, tex: Texture2D, rc: Rect2, col: Color) -> void:
	var wz: float = 1.0
	var wo := Vector2.ZERO
	if world != null:
		wz = float(world.world_zoom)
		wo = world.world_off
	ci.draw_set_transform(wo + at * wz, ang, Vector2(wz, wz))
	ci.draw_texture_rect(tex, rc, false, col)
	ci.draw_set_transform(wo, 0.0, Vector2(wz, wz))


# ── 没有序列帧时的程序化冲击波（占位）
func _draw_elbow_proc(ci) -> void:
	var u: float = clampf(_elbow_anim, 0.0, 1.0)
	var grow: float = 1.0 - u

	# 以曼巴为中心的整圈冲击波：起点就在目标球外面，扩出去更远
	ci.draw_arc(pos, radius + 58.0 + 96.0 * grow, 0.0, TAU, 64,
		Color(1.0, 0.92, 0.66, 0.60 * u), 2.0 + 9.0 * u)

	# 朝这一肘方向的粗弧 + 白芯
	var rr2: float = radius + 30.0 + 30.0 * grow
	ci.draw_arc(pos, rr2, _elbow_ang - 0.62, _elbow_ang + 0.62, 28,
		Color(1.0, 0.94, 0.70, 0.92 * u), 3.0 + 10.0 * u)
	ci.draw_arc(pos, rr2, _elbow_ang - 0.56, _elbow_ang + 0.56, 28,
		Color(1.0, 1.0, 1.0, 0.80 * u), 1.5 + 3.5 * u)

	# 朝外劈的五道短光
	for k in 5:
		var aa: float = _elbow_ang + (float(k) - 2.0) * 0.24
		var d2 := Vector2(cos(aa), sin(aa))
		ci.draw_line(pos + d2 * (radius + 14.0),
			pos + d2 * (radius + 46.0 + 64.0 * grow),
			Color(1.0, 0.90, 0.60, 0.80 * u), 1.0 + 3.0 * u)

	# 被肘的那一位身上：一圈往外的爆环（画在他自己身上，一定看得见）
	if _elbow_at != Vector2.ZERO:
		ci.draw_arc(_elbow_at, 40.0 + 70.0 * grow, 0.0, TAU, 48,
			Color(1.0, 0.96, 0.78, 0.55 * u), 2.0 + 7.0 * u)
		for k in 6:
			var ab: float = TAU * float(k) / 6.0 + _elbow_ang
			var db := Vector2(cos(ab), sin(ab))
			ci.draw_line(_elbow_at + db * (30.0 + 30.0 * grow),
				_elbow_at + db * (54.0 + 56.0 * grow),
				Color(1.0, 0.92, 0.66, 0.62 * u), 1.0 + 2.4 * u)
