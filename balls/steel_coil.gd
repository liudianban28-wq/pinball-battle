extends "res://ball_base.gd"

# ═══════════════════════════════════════════════════════════════
#  钢卷
#  · 等效重量无限大：撞到任何球都不改变自己的路线
#  · 别的球碰到它，对方吃「本体碰撞伤害」
#  · 越打越硬：从开局算起，免伤从 0% 线性长到 dr_max%，体积从 0 长到 +radius_gain
#  · 打出去的接触伤害【不吃连击衰减】：被按住反复碾同一颗球，也是每下满额
#    （`contact_decay_immune`，基类在 note_contact 里认这个标记）
#  · 半径是「基准半径 × 当前倍数」，基准值永远是你参数页里设的那个，
#    打完一局回到名单会自动收回去，不会一局比一局胖
#  数值全部在游戏里的参数界面调，不用改代码
# ═══════════════════════════════════════════════════════════════

# ── 可调参数：随时间成长
var grow_time := 18.0       # 多少秒从 0 长到满
var dr_max := 0.5          # 长满之后的免伤（0.2 = 20%）
var radius_gain := 0.6     # 长满之后的体积增幅（0.4 = 半径 +40%）

# ── 运行时状态
var base_r := 92.0          # 玩家设定的基准半径（成长只在这个数上乘倍数）
var grow := 0.0             # 成长进度 0..1
var grow_t := 0.0           # 自己累计的「长了多久」（被冰霜拖慢时走得比真实时间慢）


func _init() -> void:
	display_name = "钢卷"
	color = Color("#c7ccd3")
	radius = 92.0
	base_r = 92.0
	hp = 100.0
	max_hp = 100.0
	mass = 1000.0
	infinite_mass = true
	travel_speed = 430.0
	contact_damage = 3.0
	# 它推着别人走的时候是「一直碾」，不是「反复擦」——不打折
	contact_decay_immune = true


func param_defs() -> Array:
	var d := super.param_defs()
	d.append_array([
		{"key": "grow_time", "label": "成长 · 多少秒长满", "type": "num", "min": 1.0, "max": 300.0, "step": 1.0},
		{"key": "dr_max", "label": "成长 · 满级免伤（0.2=20%）", "type": "num", "min": 0.0, "max": 0.9, "step": 0.01},
		{"key": "radius_gain", "label": "成长 · 满级体积增幅（0.4=+40%）", "type": "num", "min": 0.0, "max": 2.0, "step": 0.01},
	])
	return d


# 参数页 / 存档把半径写进来时，同步更新基准半径。
#
# ⚠ 这里原来写的是 `_set()`，那是死的：GDScript 对【脚本自己声明的变量】直接赋值，
#   根本不走 `_set`。结果是参数页把半径改成 100，下一帧 `_reset_growth()` 就把它
#   掰回 base_r = 92，连存盘写进去的也是 92 —— 半径这个参数从来没有真正生效过。
#   现在改由 main 在写完参数后回调 on_param_changed，这条路是确定的。
func on_param_changed(key: String, v) -> void:
	if key == "radius":
		base_r = float(v)
		radius = base_r


# 成长只在对局里推进；对局外一律用基准半径
func update(dt: float) -> void:
	super.update(dt)
	if world == null:
		return

	if str(world.state) != "battle" or not alive:
		_reset_growth()
		return

	# 被压制：不长胖。成长虽然不是主动技能，但「被按在地上还在膨胀」看着就像没压住
	if skill_blocked():
		return

	# 长胖靠自己累计的时间，不用对局总时间——被冰霜叠层之后要能长得更慢。
	# rate_mult<1 的时候这根尺子走得慢，等于「多少秒长满」被拉长了
	grow_t += dt * rate_mult()
	grow = clampf(grow_t / maxf(grow_time, 0.1), 0.0, 1.0)
	radius = base_r * (1.0 + maxf(radius_gain, 0.0) * grow)


func on_spawn() -> void:
	_reset_growth()


func on_battle_reset() -> void:
	_reset_growth()


func _reset_growth() -> void:
	grow = 0.0
	grow_t = 0.0
	radius = base_r


# 只挨打的时候按进度打折；免疫全免那条路走 immune_now，和这里无关
func damage_mult() -> float:
	return clampf(1.0 - maxf(dr_max, 0.0) * grow, 0.05, 1.0)


# 存盘记基准半径，别存打肥之后那个
func radius_for_save() -> float:
	return base_r


func draw_extra(ci, _font) -> void:
	# 不动的心：几道同心卷层，暗示它是个死沉的钢卷
	ci.draw_arc(pos, radius * 0.62, 0.0, TAU, 48, Color(0.42, 0.45, 0.49, 0.55), 2.0)
	ci.draw_arc(pos, radius * 0.40, 0.0, TAU, 40, Color(0.42, 0.45, 0.49, 0.45), 2.0)
	ci.draw_arc(pos, radius * 0.20, 0.0, TAU, 32, Color(0.42, 0.45, 0.49, 0.40), 2.0)

	# 硬化外壳：免伤涨多少，外面那圈冷光就亮多少，一眼看出它正在变硬
	if grow > 0.0:
		var g: float = clampf(grow, 0.0, 1.0)
		ci.draw_arc(pos, radius + 3.0, 0.0, TAU, 64,
			Color(0.80, 0.90, 1.0, 0.10 + 0.22 * g), 2.0 + 4.0 * g)
		ci.draw_arc(pos, radius + 3.0, -PI * 0.5, -PI * 0.5 + TAU * g, 64,
			Color(0.92, 0.97, 1.0, 0.35 + 0.45 * g), 3.0 + 2.0 * g)


# 给侧边数据卡用的一句话状态
func phase_text() -> String:
	if grow <= 0.0:
		return "未硬化"
	return "免伤 %d%% · 体积 +%d%%" % [
		int(round(dr_max * grow * 100.0)),
		int(round(radius_gain * grow * 100.0)),
	]


func codex_intro() -> String:
	return "一整卷钢带死死压成的实心卷，撞上去跟撞墙没区别。它永远笔直走自己的路，谁碰它都推不动它一分。"


func codex_points() -> Array:
	return [
		"质量无限大：和任何球相撞都不改自己的路线",
		"别人撞它，按它的「本体碰撞伤害」掉血；它自己不会被撞掉血",
		"随时间硬化：免伤从 0 一点点长到上限，体积最多再撑大 40%",
		"越拖越难打，是拖后期的消耗型",
	]
