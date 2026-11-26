extends SceneTree

# 伤害管线回归自检：不开窗口，直接调 main.damage() 看扣了多少。
#
# 验的是 2026-11-01 那次「后台精度 0.1 → 0.01」改动的四条承诺：
#   ① 小伤害真的能吃到免伤（0.1 挨 20% 免伤 = 扣 0.08，不是 0.1）
#   ② 兜底值跟着精度走（0.004 挨 90% 免伤 = 0.01，不是被抬到 0.1）
#   ③ 屏幕上的字一个都没变长（_fmt_hp 还是 1 位小数，参数页继续走 _fmt）
#   ④ 照样不攒浮点尾巴（100 减 30 次 0.1 正好 97）
#
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_伤害.gd"
#
# ⚠ 只造球、不走 main.start_battle()，所以不写用户的真存档；
#   save_path 照样先改掉，防的是将来有人往这里加场景加载。

var fails := 0
var total := 0
var main = null


func _mark(cond: bool) -> String:
	return "✅" if cond else "❌"


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % [_mark(cond), label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_伤害_roster.json"   # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


# 钢卷当靶子：它的 damage_mult() = 1 - dr_max * grow，能精确摆出想要的减免率。
# 钢卷不动（不推 update），所以 grow 不会被 _reset_growth 掰回去
func _target(hp_now: float, reduce: float):
	var t = load("res://balls/steel_coil.gd").new()
	t.world = main
	t.pos = Vector2(700, 700)
	t.team = 1
	t.travel_speed = 0.0
	t.dr_max = reduce
	t.grow = 1.0 if reduce > 0.0 else 0.0
	t.max_hp = 100.0
	t.hp = hp_now
	t.alive = true
	t.dmg_taken = 0.0
	t.dmg_absorbed = 0.0
	return t


func _run() -> void:
	await process_frame

	print("\n[A] 量化精度本身")
	_check(is_equal_approx(main._q(0.083), 0.08), "_q(0.083) = %.4f（应 0.08）" % main._q(0.083))
	_check(is_equal_approx(main._q(96.99999), 97.0), "_q(96.99999) = %.4f（应 97）" % main._q(96.99999))
	_check(is_equal_approx(main._q(1.2349), 1.23), "_q(1.2349) = %.4f（应 1.23）" % main._q(1.2349))

	print("\n[B] 小伤害吃到免伤（这次改动的核心）")
	var t1 = _target(100.0, 0.20)
	main.damage(t1, 0.1)
	_check(is_equal_approx(100.0 - t1.hp, 0.08),
		"0.1 挨 20%% 免伤 → 扣 0.08（实 %.4f，改之前会扣 0.10）" % (100.0 - t1.hp))

	var t2 = _target(100.0, 0.50)
	main.damage(t2, 0.1)
	_check(is_equal_approx(100.0 - t2.hp, 0.05),
		"0.1 挨 50%% 免伤 → 扣 0.05（实 %.4f）" % (100.0 - t2.hp))

	var t3 = _target(100.0, 0.20)
	main.damage(t3, 0.5)
	_check(is_equal_approx(100.0 - t3.hp, 0.40),
		"0.5 挨 20%% 免伤 → 扣 0.40（实 %.4f）" % (100.0 - t3.hp))

	var t4 = _target(100.0, 0.0)
	main.damage(t4, 0.1)
	_check(is_equal_approx(100.0 - t4.hp, 0.10),
		"不免伤的 0.1 还是整份扣（实 %.4f）" % (100.0 - t4.hp))

	print("\n[C] 打折后别被抹成 0，也别被抬回 0.1")
	var t5 = _target(100.0, 0.90)
	main.damage(t5, 0.004)
	_check(is_equal_approx(100.0 - t5.hp, 0.01),
		"0.004 挨 90%% 免伤 → 兜到 0.01（实 %.4f）" % (100.0 - t5.hp))
	var t6 = _target(100.0, 0.90)
	var ok6: bool = main.damage(t6, 0.0002)
	_check(is_equal_approx(100.0 - t6.hp, 0.01) and ok6,
		"0.0002 挨 90%% 免伤 → 也是 0.01，不是没打中（实 %.4f）" % (100.0 - t6.hp))

	print("\n[D] 连击衰减 × 免伤 串起来（宇宙球拉扯那种场面）")
	var t7 = _target(100.0, 0.20)
	# main._collide() 在调 on_contact 之前就是这么写 contact_scale 的。
	# ⚠ 这里【手工】写死 0.10，为的是单测 damage() 的算术；倍率本身怎么来的由
	#   `仿真_宇宙` 的 ③d / ③e 负责（含钢卷不打折那条），两处别混
	t7.contact_scale = 0.10
	main.damage(t7, 1.0 * t7.contact_scale)
	_check(is_equal_approx(100.0 - t7.hp, 0.08),
		"衰减到 0.10 档 + 20%% 免伤 → 扣 0.08（实 %.4f）" % (100.0 - t7.hp))

	print("\n[E] 不攒浮点尾巴")
	var t8 = _target(100.0, 0.0)
	for _i in 30:
		main.damage(t8, 0.1)
	_check(is_equal_approx(t8.hp, 97.0),
		"100 减 30 次 0.1 → 正好 97（实 %.6f）" % t8.hp)

	print("\n[F] 死没死判定")
	var t9 = _target(0.5, 0.0)
	main.damage(t9, 0.5)
	_check(is_equal_approx(t9.hp, 0.0) and not t9.alive, "0.5 血挨 0.5 → 正好死，血量 0")
	var t10 = _target(0.5, 0.0)
	main.damage(t10, 0.08)
	_check(t10.alive and is_equal_approx(t10.hp, 0.42),
		"0.5 血挨 0.08 → 没死，剩 0.42（实 %.4f）" % t10.hp)

	print("\n[G] 屏幕上还是 1 位小数（改完后一个都没变长）")
	_check(main._fmt_hp(5.0) == "5", "血量 5 → \"%s\"" % main._fmt_hp(5.0))
	_check(main._fmt_hp(96.94) == "96.9", "血量 96.94 → \"%s\"" % main._fmt_hp(96.94))
	_check(main._fmt_hp(1.25) == "1.3", "伤害 1.25 → \"%s\"" % main._fmt_hp(1.25))
	_check(main._fmt_hp(0.08) == "0.1", "伤害 0.08 → \"%s\"（显示兜到 0.1，扣血还是 0.08）" % main._fmt_hp(0.08))
	_check(main._fmt_hp(0.0) == "0", "0 → \"%s\"" % main._fmt_hp(0.0))
	# 参数页 / 图鉴不许跟着压：半径、速度、0.067 这种要看得出细微差别
	_check(main._fmt(0.067) == "0.067", "参数 0.067 → \"%s\"（不受影响）" % main._fmt(0.067))
	_check(main._fmt(2.80) == "2.8", "参数 2.80 → \"%s\"" % main._fmt(2.80))
	_check(main._fmt(470.0) == "470", "参数 470 → \"%s\"" % main._fmt(470.0))

	print("\n[H] 存档没被动过")
	_check(main.save_path == "user://_仿真_伤害_roster.json", "仿真走的是临时存档 %s" % main.save_path)

	print("\n—— 共 %d 条，失败 %d 条 ——" % [total, fails])
	quit()
