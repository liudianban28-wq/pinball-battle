extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  毛猴（大圣亡语变出来的分身）
#
#  · 它【不是参赛者】：名单上只有大圣，毛猴不进名单、不算 Rating、
#    不占命中率分母、不出现在侧边数据卡、也不影响「还剩几方」
#    —— main 的 players() 负责把它从参赛者里滤掉
#  · 各自 5 滴血，能被 AoE 打到、也能撞人（碰撞伤害由本体下发，
#    大圣参数页「亡语 · 毛猴碰撞伤害」，默认 1；不误伤队友走全局无友伤拦截）
#  · 打死毛猴不算人头、也不占死亡顺位，只是把大圣的亡语推进了一步
#  · 本体被大圣带着走（minion_master），所以本体的棍子不会打到自己人
# ═══════════════════════════════════════════════════════════════

var wobble := 0.0        # 摆动相位
var swing := 0.0         # 尾巴甩动的角度
var born := 0.0          # 出生多久了


func _init() -> void:
	display_name = "毛猴"
	color = Color("#d8a24a")
	radius = 22.0
	hp = 5.0
	max_hp = 5.0
	mass = 2.0
	travel_speed = 520.0
	contact_damage = 0.0   # ⚠ 出生时由大圣按 minion_contact 下发，这里只是兜底
	# ⚠ 附属实体：这一条一上来就置上，别等到生成了再补 ——
	#   main 遍历 balls 时会拿它跟参赛者分开算
	is_minion = true


func on_spawn() -> void:
	wobble = randf() * TAU
	swing = 0.0
	born = 0.0


func on_battle_reset() -> void:
	on_spawn()


# ⚠⚠ 毛猴之间、毛猴跟自己的本体之间【绝不互相打】（用户 2026-11-07：
#   「小猴子互相之间疑似又友伤」）。
#   基类 is_ally 只认 team：散人（team = 0）的两颗球不算友军，
#   于是同一只大圣变出来的 6 只毛猴在自己人堆里互撞，是真掉血的。
#   这里补一条「同源」判定：同一个主人 / 主人本人的其他毛猴，一律算友军。
#   注意只补这一条，队内互打（team 相同）的原有规则继续走 super
func is_ally(other) -> bool:
	if other == null or other == self:
		return false
	if minion_master != null:
		if other == minion_master:
			return true
		if other.is_minion and other.minion_master == minion_master:
			return true
	return super.is_ally(other)


func update(dt: float) -> void:
	super.update(dt)
	if not alive:
		return
	# 动作频率跟着减速走：被冰霜冻住之后，摆动和甩尾都会变慢
	var rt := rate_mult()
	born += dt
	wobble += dt * rt * 7.0
	swing = sin(wobble) * 0.55


func has_custom_body() -> bool:
	return true


func draw_extra(ci, _font) -> void:
	var r: float = radius
	# 毛猴也是纯色小球（用户：别拿猴子脸糊弄），只带一圈细金箍表示它是大圣的分身
	var body := Color("#d8a24a")
	var gold := Color(0.96, 0.79, 0.33)

	# 轻轻的一胀一缩，看着是活的
	var pulse: float = 1.0 + sin(wobble) * 0.06
	var rr: float = r * pulse

	ci.draw_circle(pos, rr, body)
	ci.draw_arc(pos, rr - 1.2, 0.0, TAU, 24, Color(0, 0, 0, 0.28), 2.4)
	ci.draw_circle(pos + Vector2(-r * 0.32, -r * 0.34), r * 0.30, Color(1, 1, 1, 0.12))

	# 细金箍
	ci.draw_arc(pos, rr * 0.86, -PI * 0.92, -PI * 0.08, 24,
		Color(0.45, 0.30, 0.07), maxf(2.4, r * 0.16))
	ci.draw_arc(pos, rr * 0.86, -PI * 0.92, -PI * 0.08, 24, gold, maxf(1.8, r * 0.10))
	ci.draw_arc(pos, rr * 0.86, -PI * 0.80, -PI * 0.44, 16,
		Color(1.0, 0.96, 0.78), maxf(1.0, r * 0.045))

	# 刚挨打闪一下
	if flash > 0.02:
		ci.draw_circle(pos, rr, Color(1, 1, 1, flash * 0.3))
