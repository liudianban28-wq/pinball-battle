extends SceneTree

# 伤害显示回归（2026-12-16）
#  ① 扣血精度 0.01：0.02 一下真扣 0.02（不是被抬成 0.1）
#  ② 碎伤害不单冒字：0.02 ×4 不冒，第 5 下（=0.1）冒一个「-0.1」
#  ③ 正常伤害（≥0.1）照常一下一个，不受累计桶影响；累计桶零头保留
#  ④ 累计攒满后扣掉 0.1，零头留着（0.06 + 0.06 → 冒 -0.1 剩 0.02）
#  ⑤ 0.01 ×9 不冒、第 10 下冒 -0.1
#  ⑥ 开新局 start_battle 清空累计桶
#
# 用法：
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_伤害显示.gd"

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
	main.save_path = "user://_仿真_伤害显示_roster.json"
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	await process_frame
	var t = main._make_ball_by_name("剑客")
	t.world = main
	main.balls = [t]
	t.alive = true
	t.pending_death = false
	t.hp = 50.0
	main.floats.clear()
	main.dmg_float_acc.clear()

	# ① 0.02 真扣 0.02，不冒字
	main.damage(t, 0.02)
	_check(absf(t.hp - 49.98) < 0.001, "0.02 真扣 0.02（hp=%.2f）" % t.hp)
	_check(main.floats.is_empty(), "0.02 第一下不冒字（floats=%d）" % main.floats.size())
	for _k in 3:
		main.damage(t, 0.02)
	_check(absf(t.hp - 49.92) < 0.001, "0.02 ×4 共扣 0.08（hp=%.2f）" % t.hp)
	_check(main.floats.is_empty(), "累计 0.08 < 0.1 仍不冒字（floats=%d）" % main.floats.size())
	main.damage(t, 0.02)
	_check(absf(t.hp - 49.9) < 0.001, "0.02 ×5 共扣 0.10（hp=%.2f）" % t.hp)
	_check(main.floats.size() == 1 and str(main.floats[0].get("text", "")) == "-0.1",
		"第 5 下攒满 0.1 → 冒一个 -0.1（%s）" % str(main.floats.size()))
	_check(absf(float(main.dmg_float_acc.get(t, 0.0))) < 0.001,
		"攒满后零头归零（acc=%.2f）" % float(main.dmg_float_acc.get(t, 0.0)))

	# ③ 正常伤害照常立刻冒，且不动累计桶
	main.floats.clear()
	main.damage(t, 0.05)
	_check(main.floats.is_empty(), "0.05 不冒字（floats=%d）" % main.floats.size())
	main.damage(t, 2.5)
	_check(main.floats.size() == 1 and str(main.floats[0].get("text", "")) == "-2.5",
		"2.5 正常伤害一下立刻冒 -2.5（%s）" % str(main.floats))
	_check(absf(float(main.dmg_float_acc.get(t, 0.0)) - 0.05) < 0.001,
		"大的没冲掉累计桶（acc=%.2f）" % float(main.dmg_float_acc.get(t, 0.0)))
	main.damage(t, 0.05)
	_check(main.floats.size() == 2 and str(main.floats[1].get("text", "")) == "-0.1",
		"桶里 0.05 + 再 0.05 = 0.1 → 冒 -0.1（n=%d）" % main.floats.size())

	# ④ 0.06 + 0.06 → 冒 -0.1，零头 0.02 留着
	main.floats.clear()
	main.dmg_float_acc.clear()
	t.hp = 50.0
	main.damage(t, 0.06)
	_check(main.floats.is_empty(), "0.06 不冒字")
	main.damage(t, 0.06)
	_check(main.floats.size() == 1 and str(main.floats[0].get("text", "")) == "-0.1",
		"0.06+0.06 攒满 → 冒 -0.1（n=%d）" % main.floats.size())
	_check(absf(float(main.dmg_float_acc.get(t, 0.0)) - 0.02) < 0.001,
		"零头 0.02 留在桶里（acc=%.2f）" % float(main.dmg_float_acc.get(t, 0.0)))
	main.damage(t, 0.02)
	_check(main.floats.size() == 1 and absf(float(main.dmg_float_acc.get(t, 0.0)) - 0.04) < 0.001,
		"再吃 0.02 → 桶 0.04 还不冒（floats=%d acc=%.2f）" % [main.floats.size(), float(main.dmg_float_acc.get(t, 0.0))])

	# ⑤ 0.01 ×10
	main.floats.clear()
	main.dmg_float_acc.clear()
	t.hp = 50.0
	for _k in 9:
		main.damage(t, 0.01)
	_check(main.floats.is_empty() and absf(t.hp - 49.91) < 0.001, "0.01 ×9 → 不冒，hp=%.2f" % t.hp)
	main.damage(t, 0.01)
	_check(main.floats.size() == 1 and str(main.floats[0].get("text", "")) == "-0.1",
		"第 10 下 → 冒一个 -0.1（n=%d）" % main.floats.size())

	# ⑥ 开新局清零
	main.dmg_float_acc[t] = 0.07
	var b2 = main._make_ball_by_name("班尼球")
	b2.world = main
	t.world = main
	main.balls = [t, b2]
	main.next_seed = 12345
	main.start_battle()
	_check(main.state == "battle", "开新局成功（state=%s）" % main.state)
	_check(main.dmg_float_acc.is_empty(), "开新局累计桶清空（剩 %d）" % main.dmg_float_acc.size())
	_check(main.floats.is_empty(), "开新局飘字清空（剩 %d）" % main.floats.size())

	print("\n═══ 伤害显示 %d/%d ═══" % [total - fails, total])
	quit(0 if fails == 0 else 1)
