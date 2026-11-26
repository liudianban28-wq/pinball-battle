extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  「海皇的戟」假目标（2026-11-25）
#
#  用户要的机制：三叉戟把人钉在墙上之后，被钉的人【优先索敌】打那把戟，
#  比如法战球就该不停地朝戟挥拳；戟的血条被砸空，人就提前自由。
#
#  为什么要有这个东西：
#    各球的索敌全都返回「一颗球」，然后拿 t.pos 算方向、拿 t.radius 算距离、
#    拿 world.damage(t, ...) 结算。戟本身是海皇身上的一根兵器，
#    既不在 world.balls 里，也不长成球的样子 —— 那些代码拿到它会直接崩。
#    所以这里造一个【冒充球】的假目标：位置就是戟尖，其它字段全照球的习惯填。
#
#  ⚠ 它【绝不进 world.balls】。balls 被三十多处当参赛者集合遍历（名单/结算/
#    碰撞/血条/统计），混进去一个假的会把那一片全部带歪。
#    「被谁看见」完全由 ball_base.pin_foe() / foe_pool() 显式控制。
#
#  ⚠ 它住在 entities/ 而不是 balls/：balls/ 下每一份都被当「真球」体检
#    （减速倍率有没有接、参数面板、图鉴渲染），一个永不走 update 的假目标
#    没必要去凑那些指标，摆进 balls/ 只会给自己找麻烦。
#
#  ⚠ 它【永不 update】：pos 由海皇每帧 sync() 过来，别让物理碰它。
# ═══════════════════════════════════════════════════════════════

var holder = null        # 钉住我的那把戟（trident 实例）


func _init() -> void:
	is_pin_proxy = true  # 身份标记（main.damage 靠它把伤害分给戟的血条，见 ball_base）
	display_name = "海皇的戟"
	is_minion = true     # 就算哪天被谁的 players() 扫到，也不算参赛者
	radius = 46.0
	hp = 999.0
	max_hp = 999.0
	mass = 1.0e9         # 推不动（反正也没人推它）
	contact_damage = 0.0 # 撞它不掉血：戟的伤害走自己的血条，不走接触伤害
	travel_speed = 0.0
	vel = Vector2.ZERO
	color = Color("#d8ab33")


# 海皇每帧把戟尖的位置、队伍、剩余戟血同步过来
func sync(at: Vector2, team_i: int, hp_now: float, hp_max_now: float) -> void:
	pos = at
	team = team_i
	hp = maxf(hp_now, 0.0)
	max_hp = maxf(hp_max_now, 1.0)
	vel = Vector2.ZERO


# 跟真的球一个口径：海皇死了 / 戟收回来了 / 戟血空了 → 这个目标就没了
func is_gone() -> bool:
	if holder == null or not is_instance_valid(holder):
		return true
	if not holder.pin_alive():
		return true
	return super.is_gone()


# 打中它 = 打中海皇插着的那把戟（main.damage 开头会先把这类目标分过来）
func pin_take_hit(amount: float, source) -> bool:
	if holder == null or not is_instance_valid(holder):
		return false
	return holder.pin_take_hit(amount, source)


# 它是「一根插着的戟」，不吃禁锢/禁技/减速这些东西
#   —— 这些钩子必须留成空实现：有的球打完人会顺手 apply_stun / slow，
#     不拦的话会把 base 的计时器写到这个永不复位的假目标上
func apply_stun(_dur: float, _dir: Vector2) -> void:
	pass


func release_stun() -> void:
	pass


func silence(_dur: float) -> void:
	pass


# 减速对它没意义（它永不走 update，写进来的层数永远退不掉）
func add_slow(_cut: float, _dur: float, _max_stack: int, _src = null, _rate := 0.0) -> int:
	return 0


func unsilence() -> void:
	pass


func interrupt_skill() -> void:
	pass
