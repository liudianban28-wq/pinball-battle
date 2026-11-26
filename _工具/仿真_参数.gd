extends SceneTree

# 参数联动回归：专门盯这两条曾经真的坏过的路
#  ① 钢卷半径改不动（base_r 没跟着走，下一帧被打回 92，连存盘都是 92）
#  ② 回血这类小数参数被步长吸附吃掉（0.8 → 1.0）
#
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_参数.gd"

var fails := 0
var total := 0
var main = null


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_参数_roster.json"   # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame

	# ═══════════ ① 钢卷半径：参数页改完必须真的生效并留住 ═══════════
	var coil = load("res://balls/steel_coil.gd").new()
	coil.world = main
	main.balls = [coil]

	_check(absf(coil.radius - 92.0) < 0.001, "初始半径 %.0f" % coil.radius)

	main._write(coil, "radius", 100.0)
	_check(absf(coil.radius - 100.0) < 0.001, "改成 100 后 radius = %.1f" % coil.radius)
	_check(absf(coil.base_r - 100.0) < 0.001, "基准半径跟着变成 %.1f（原来这条是死的）" % coil.base_r)
	_check(absf(coil.radius_for_save() - 100.0) < 0.001,
		"存盘记的就是 100（以前存的是基准 92）" % [])

	# 开战/回名单会调 on_battle_reset → _reset_growth，以前就是这一步打回 92
	coil.on_battle_reset()
	_check(absf(coil.radius - 100.0) < 0.001, "重置之后还是 100，没被打回 92")

	# 读存档那条路也要接上联动
	var coil2 = load("res://balls/steel_coil.gd").new()
	coil2.world = main
	main._apply_saved(coil2, {"radius": 130.0})
	_check(absf(coil2.radius - 130.0) < 0.001, "读档填半径：radius = %.1f" % coil2.radius)
	_check(absf(coil2.base_r - 130.0) < 0.001, "读档填半径：基准也跟上了")

	# 别的球不受影响（on_param_changed 默认什么都不做）
	var snow = load("res://balls/first_snow.gd").new()
	snow.world = main
	main._write(snow, "radius", 70.0)
	_check(absf(snow.radius - 70.0) < 0.001, "普通球改半径照常生效")

	# ═══════════ ② 小数参数：步长吸附不能再吃掉 0.8 ═══════════
	var bani = load("res://balls/bani.gd").new()
	bani.world = main
	var step := 1.0
	for d in bani.param_defs():
		if str(d.get("key", "")) == "heal_amount":
			step = float(d.get("step", 1.0))
	_check(step <= 0.1, "回血步长 = %.2f（以前是 0.5）" % step)
	_check(absf(snappedf(0.8, step) - 0.8) < 0.0001,
		"参数页填 0.8 吸附后还是 %.2f" % snappedf(0.8, step))

	main._write(bani, "heal_amount", 0.8)
	_check(absf(bani.heal_amount - 0.8) < 0.001, "写进去就是 0.8（%.2f）" % bani.heal_amount)

	bani.hp = 50.0
	var got: float = bani.heal(0.8)
	_check(absf(got - 0.8) < 0.0001, "实际回血 %.1f 点（不是 1.0）" % got)
	_check(absf(bani.hp - 50.8) < 0.0001, "血量 50 → %.1f" % bani.hp)

	print("\n—— 共 %d 条，失败 %d 条 ——" % [total, fails])
	if fails == 0:
		print("全部通过")
	else:
		print("⚠ 有 %d 条没过" % fails)

	coil = null
	coil2 = null
	snow = null
	bani = null
	quit()
