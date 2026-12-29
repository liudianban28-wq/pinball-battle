extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  剑客
#  · 自带一把剑，绕着球身旋转
#  · 剑穿过某个球一次，造成「剑 · 伤害」（同一次穿行只算一下）
#  · 转速从「初始转速」一路加速到「最高转速」就封顶
#  · 重量轻：撞上重的东西会被弹飞
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

var sword_damage := 2.0
var sword_speed_start := 2.0    # 初始转速（圈/秒）
var sword_speed_max := 5.0      # 最高转速（圈/秒）
var sword_accel := 0.04        # 加速度（圈/秒²），(4-2)/30
var sword_reach := 2.8          # 剑尖离球心 = 半径 × 这个
var sword_root := 0.95          # 剑根离球心 = 半径 × 这个

var sword_angle := 0.0
var sword_speed := 0.0          # 当前转速（圈/秒），开战时从 start 起算
var sword_hits := {}            # 当前正在穿过的球，离开后才会重新计伤

# 命中时的金属碰撞音（三把质感分开，音色由 `_工具/_造剑客音效.py` 合成）
const CLASH_KEYS := ["sword_clash_a", "sword_clash_b", "sword_clash_c"]


func _init() -> void:
	display_name = "剑客"
	color = Color("#b3242a")
	radius = 52.0
	hp = 100.0
	max_hp = 100.0
	mass = 50.0
	travel_speed = 550.0
	contact_damage = 1.0


# 参数改完、开战时调用，把内部状态按新参数复位
func on_spawn() -> void:
	sword_speed = sword_speed_start
	sword_angle = 0.0
	sword_hits.clear()


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "sword_damage", "label": "剑 · 伤害", "type": "num", "min": 0.0, "max": 200.0, "step": 0.1},
		{"key": "sword_speed_start", "label": "剑 · 初始转速（圈/秒）", "type": "num", "min": 0.0, "max": 60.0, "step": 0.1},
		{"key": "sword_speed_max", "label": "剑 · 最高转速（圈/秒）", "type": "num", "min": 0.0, "max": 90.0, "step": 0.1},
		{"key": "sword_accel", "label": "剑 · 加速度（圈/秒²）", "type": "num", "min": 0.0, "max": 20.0, "step": 0.001},
		{"key": "sword_reach", "label": "剑 · 长度（×半径）", "type": "num", "min": 0.5, "max": 6.0, "step": 0.05},
		{"key": "sword_root", "label": "剑 · 起点（×半径）", "type": "num", "min": 0.0, "max": 3.0, "step": 0.05},
	])
	return d


func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		return
	# 被压制：剑当场停转，也不再做扇形判定。
	#   ⚠ 这一句必须放在 `_swing_sword()` 之前 —— 转速是不清 0 的，只是这一帧不推，
	#     解封后从原来的相位继续转，不会「卡在某个角上」
	if skill_blocked() or captured_by != null:
		return
	var prev_angle := sword_angle
	sword_speed = minf(sword_speed + sword_accel * dt, sword_speed_max)
	# 被冰霜叠层之后剑转得慢（rate_mult<1），但转速上限本身不变
	sword_angle = fmod(sword_angle + sword_speed * rate_mult() * TAU * dt, TAU)
	_swing_sword(prev_angle)


func _sword_points() -> Array:
	var dir := Vector2(cos(sword_angle), sin(sword_angle))
	return [
		pos + dir * (radius * sword_root),
		pos + dir * (radius * sword_reach)
	]


func _swing_sword(prev_angle: float) -> void:
	if world == null:
		return

	# 这一帧剑扫过的角度。转得快时必须沿途取样，否则会「跳」过目标不判定
	var delta := sword_angle - prev_angle
	if delta < 0.0:
		delta += TAU
	var samples: int = int(maxf(1.0, ceil(delta / 0.12)))

	var touched := {}
	for i in samples:
		var ang: float = prev_angle + delta * (float(i) / float(samples))
		var dir := Vector2(cos(ang), sin(ang))
		var p1 := pos + dir * (radius * sword_root)
		var p2 := pos + dir * (radius * sword_reach)

		for other in foe_pool():
			if other == self or other.is_gone():
				continue
			if _seg_point_dist(p1, p2, other.pos) < other.hit_radius():
				touched[other] = true

	# 这一帧扫到过 → 没记录就扣一次；扫不到 → 解除锁定，下次再算新的一下
	for other in foe_pool():
		if other == self or other.is_gone():
			continue
		if touched.has(other):
			if not sword_hits.has(other):
				sword_hits[other] = true
				world.damage(other, sword_damage, self)
				# 金属碰撞（2026-12-11）：命中当帧响，三把音色随机挑一把、音高抖 ±8%，
				#   连击时不会听成复读机。
				# ⚠ 随机走 fx_randf_*（种子在基类里写死），不碰 world.rng ——
				#   音频绝不许消费战局随机数，否则同 seed 回放会因「静音/没静音」跑出不同走向
				var ck: String = CLASH_KEYS[int(fx_randf_range(0.0, 3.0)) % CLASH_KEYS.size()]
				# ⚠ 音量 -1：2026-12-13 用户换成真实录音（sfx_02.mp3 → 三个变调版本），
				#   素材本身是「短促起音 + 长衰减」，峰值只有 -1.7dB、RMS 比旧的软削波合成音
				#   低 9dB 左右，还按旧的 -7 会闷得像隔着棉被。想更狠就往上抬，抬到 0 以上要小心
				#   同时命中叠 24 路会糊
				world.play_sfx(ck, other.pos, -1.0, fx_randf_range(0.92, 1.08))
		else:
			if sword_hits.has(other):
				sword_hits.erase(other)


func _seg_point_dist(a: Vector2, b: Vector2, p: Vector2) -> float:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq < 0.0001:
		return (p - a).length()
	var t: float = clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return (p - (a + ab * t)).length()


func draw_extra(ci, _font) -> void:
	var pts := _sword_points()
	var p1: Vector2 = pts[0]
	var p2: Vector2 = pts[1]
	if p2.distance_to(p1) < 4.0:
		return
	var dir := (p2 - p1).normalized()
	var perp := Vector2(-dir.y, dir.x)

	var tip := p2 + dir * (radius * 0.32)

	# 整把剑的轮廓：柄根 → 收窄 → 剑尖 → 收窄 → 柄根
	ci.draw_colored_polygon(PackedVector2Array([
		p1 + perp * 9.0,
		p2 + perp * 11.0,
		tip,
		p2 - perp * 11.0,
		p1 - perp * 9.0
	]), Color("#bcdcf4"))

	# 中脊，让剑看起来是硬的
	ci.draw_line(p1, tip, Color("#eef8ff"), 3.0)

	# 护手
	ci.draw_line(p1 + perp * 25.0, p1 - perp * 25.0, Color("#96703c"), 12.0)


func codex_intro() -> String:
	return "贴身带一把绕着自己转的剑，剑扫过的整条弧线都算数。转得越久转得越快，打到后面几乎是一道残影。"


func codex_points() -> Array:
	return [
		"绕体旋转剑：剑每扫过一个球，扣一次「剑伤害」",
		"同一圈只算一次，绕回来再扫才重新计算",
		"转速从起始值一路加速到上限，越打越凶",
		"本体很轻，容易被大质量球撞飞，靠剑吃饭",
	]
