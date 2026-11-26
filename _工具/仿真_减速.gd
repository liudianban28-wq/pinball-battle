extends SceneTree

# 冰霜减速回归：确认「初雪的减速对所有球都生效」，并且以后新增球忘了接也不会漏。
#
# 为什么要有这个文件（2026-10-31）：
#   用户实机发现「后面的新球似乎都不受初雪的减攻速影响」。
#   查下来根因是——减速这件事分两半：
#     ① 基类 `ball_base.gd` 提供 `slows` 数组 + `rate_mult()`（这个一直是好的）
#     ② 每颗球自己的 `update()` 里**必须亲手把 rt 乘进自己的计时器**
#   只要哪颗球忘了第②步，它被冻住之后照样满速出招，而且不会有任何报错。
#   焰苇球就是这样整颗漏掉的：它压根没出现过 `rate_mult()` 这个词。
#
# 四组检查：
#   ① 静态：balls/*.gd 每一份源码都必须出现 `rate_mult`（防「新球整个忘了接」）
#   ①b 静态：谁都不许自己重写 `func rate_mult`（防「重写了导致基类机制失效」）
#   ② 数值：每颗球叠 4 层 / 10 层之后 `rate_mult()` 必须等于预期值（含 0.20 下限）
#   ③ 端到端：真的跑 update，量计时器被削掉多少 —— 一半减速就该推进一半
#
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_减速.gd"

var fails := 0
var total := 0
var main = null

# ⚠ 允许「整个脚本不出现 rate_mult」的白名单。
#   目前是空的 —— 14 颗球全都有按时间推进的行为，一个都不该豁免。
#   真要有纯被动、没有任何计时器的球，再往这里加，并且写清为什么。
const NO_TIMER_OK := []


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_减速_roster.json"   # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


# 造一颗球，world 挂到 main 上但不进 main.balls ——
# 不然 main 的 _physics_process 会顺手把它也 tick 一遍，帧数就对不上了
func _make(path: String):
	var b = load(path).new()
	b.world = main
	return b


# 叠 n 层减速，每层把动作拖慢 rate
func _chill(b, n: int, rate: float) -> void:
	b.slows.clear()
	for i in n:
		b.add_slow(10.0, 999.0, 64, null, rate)


# 空跑 steps 帧，返回某个计时器被推进了多少（用「离得足够远、不会触发结算」的初值）
func _advance(probe, steps: int, dt: float) -> float:
	for i in steps:
		probe.update(dt)
	return 0.0


func _run() -> void:
	await process_frame

	# ═══════════ ① 静态：每个球都必须接过减速 ═══════════
	# ⚠ 这条是整套检查的底线：新加一颗球，只要 update() 里没出现 rate_mult，
	#   它被初雪冻住之后就会满速出招（焰苇球就是这么漏的）。源码级检查
	#   不依赖任何运行时状态，所以永远不会假红，也永远不会漏。
	var files := DirAccess.get_files_at("res://balls")
	var names: Array = []
	for f in files:
		if f.ends_with(".gd"):
			names.append(f)
	names.sort()
	print("—— 扫到 %d 颗球 ——" % names.size())
	_check(names.size() >= 14, "balls/ 下扫到 %d 颗球（应该 ≥14）" % names.size())

	for f in names:
		var path: String = "res://balls/" + str(f)
		var sc = load(path)
		var src: String = str(sc.source_code)
		var hit: bool = src.contains("rate_mult")
		var exempt: bool = NO_TIMER_OK.has(str(f))
		# ① 用过 rate_mult
		_check(hit or exempt,
			"%s 接了减速（update 里乘了 rate_mult）%s" % [
				f, "   ← 白名单豁免" if exempt else ""])
		# ①b 没有自己重写 rate_mult
		_check(not src.contains("func rate_mult"),
			"%s 没有自己重写 rate_mult（基类那套才通用）" % f)

	# base 本身也要在
	var base_src: String = str(load("res://ball_base.gd").source_code)
	_check(base_src.contains("func rate_mult"), "ball_base.gd 提供 rate_mult()")
	_check(base_src.contains("var slows"), "ball_base.gd 提供 slows 数组")

	# ═══════════ ② 数值：每颗球算出来的倍率都对 ═══════════
	# 4 层 × 0.15 = 0.40；10 层 × 0.15 = 1.50 → 撞 0.20 下限
	for f in names:
		var b = _make("res://balls/" + str(f))
		_chill(b, 0, 0.0)
		_check(absf(b.rate_mult() - 1.0) < 0.0001, "%s 没被冻时倍率 = 1.0" % f)

		_chill(b, 4, 0.15)
		_check(absf(b.rate_mult() - 0.40) < 0.0001,
			"%s 叠 4 层 → 倍率 %.2f（应为 0.40）" % [f, b.rate_mult()])

		_chill(b, 10, 0.15)
		_check(absf(b.rate_mult() - 0.20) < 0.0001,
			"%s 叠 10 层 → 倍率 %.2f（应撞 0.20 下限）" % [f, b.rate_mult()])

		# 减速只管动作快慢，不能顺带把物理速度也改了
		_chill(b, 4, 0.15)
		_check(absf(b.speed_cut() - 40.0) < 0.001,
			"%s 物理减速量 %.1f（4 层 × cut 10）" % [f, b.speed_cut()])

	# ═══════════ ③ 端到端：真跑 update，量计时器推进 ═══════════
	var dt := 1.0 / 60.0
	var steps := 60            # 正好一秒

	# ── 焰苇球：火路的烧人节拍（_fire_t 是倒数计时，初值给 100 保证一秒内不触发结算）
	var fire = _make("res://balls/fire.gd")
	main.balls = []
	_chill(fire, 0, 0.0)
	fire._fire_t = 100.0
	_advance(fire, steps, dt)
	var fw: float = 100.0 - float(fire._fire_t)

	_chill(fire, 4, 0.125)     # 1 - 4×0.125 = 0.50
	fire._fire_t = 100.0
	_advance(fire, steps, dt)
	var fs: float = 100.0 - float(fire._fire_t)

	_check(absf(fw - 1.0) < 0.02, "焰苇 · 火路节拍正常一秒推进 %.3f（应 1.0）" % fw)
	_check(absf(fs - 0.5) < 0.02,
		"焰苇 · 减速 50%% 后一秒只推进 %.3f（应 0.5）—— 这就是以前漏掉的那条" % fs)

	# 爆炸冷却同一条路
	_chill(fire, 0, 0.0)
	fire.cd = 100.0
	_advance(fire, steps, dt)
	var cw: float = 100.0 - float(fire.cd)
	_chill(fire, 4, 0.125)
	fire.cd = 100.0
	_advance(fire, steps, dt)
	var cs: float = 100.0 - float(fire.cd)
	_check(absf(cw - 1.0) < 0.02, "焰苇 · 爆炸冷却正常一秒推进 %.3f" % cw)
	_check(absf(cs - 0.5) < 0.02, "焰苇 · 爆炸冷却减速后 %.3f（应 0.5）" % cs)

	# ── 大炮球：激光的伤害节拍（直接喂 _fire_ticks，tick_t 是累加，初值给 -100）
	var cannon = _make("res://balls/cannon.gd")
	main.balls = []
	_chill(cannon, 0, 0.0)
	cannon.tick_t = -100.0
	for i in steps:
		cannon._fire_ticks(dt)
	var kw: float = float(cannon.tick_t) + 100.0

	_chill(cannon, 4, 0.125)
	cannon.tick_t = -100.0
	for i in steps:
		cannon._fire_ticks(dt)
	var ks: float = float(cannon.tick_t) + 100.0

	_check(absf(kw - 1.0) < 0.02, "大炮 · 激光跳间隔正常一秒累加 %.3f" % kw)
	_check(absf(ks - 0.5) < 0.02, "大炮 · 激光跳间隔减速后 %.3f（应 0.5）" % ks)

	# ── 法战球：出拳冷却（超时闸门 cd_t）
	var mage = _make("res://balls/mage_knight.gd")
	main.balls = []
	_chill(mage, 0, 0.0)
	mage.cd_t = 100.0
	_advance(mage, steps, dt)
	var mw: float = 100.0 - float(mage.cd_t)

	_chill(mage, 4, 0.125)
	mage.cd_t = 100.0
	_advance(mage, steps, dt)
	var ms: float = 100.0 - float(mage.cd_t)

	_check(absf(mw - 1.0) < 0.02, "法战 · 出拳冷却正常一秒推进 %.3f" % mw)
	_check(absf(ms - 0.5) < 0.02, "法战 · 出拳冷却减速后 %.3f（应 0.5）" % ms)

	# ── 冻结/持续时间这一类不该被减速的，抽一个确认没被顺手改掉
	#   （大炮开火时长这种「被冻住反而更强」的量必须按真实时间走）
	_chill(cannon, 4, 0.125)
	cannon.phase_t = 0.0
	cannon.phase = cannon.PH_FIRE
	cannon.fire_time = 100.0
	_advance(cannon, steps, dt)
	_check(absf(float(cannon.phase_t) - 1.0) < 0.02,
		"大炮 · 开火时长按真实时间走 %.3f（不受减速，否则被冻住反而更强）" % float(cannon.phase_t))

	# ═══════════ 汇总 ═══════════
	# 顺手确认这次仿真没碰玩家的真存档（main.gd 退出时会 _save_roster()）
	_check(str(main.save_path) != "user://roster.json",
		"仿真走的是临时存档 %s" % str(main.save_path))

	print("")
	if fails == 0:
		print("全部通过：%d / %d" % [total, total])
	else:
		print("失败 %d / %d" % [fails, total])
	quit(1 if fails > 0 else 0)
