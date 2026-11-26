extends SceneTree

# 东皇压制禁技的【实战】验证：真跑 main 的对局循环，不手搓 _tick。
#   · 每帧给东皇续上「就绪」，撞到谁就压谁
#   · 统计压制期间有多少帧、被压过的球、以及这些球是不是真的被封住了技能
#   · 跑完看 stderr 有没有运行时 ERROR（这才是「能跑」的证据，不是仿真里那个 _tick）
#
# 用法：
#   "...godot..." --headless --path "D:\我的项目\弹球对战" --script "res://_工具/_压制实战.gd"

var main = null


func _initialize() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://_压制实战_roster.json"))
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_压制实战_roster.json"   # ⚠ 绝不能写用户的真存档
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	main._recalc_layout()
	main.start_battle()

	var dh = null
	for b in main.balls:
		if str(b.display_name) == "东皇球":
			dh = b
	if dh == null:
		# 名单里没东皇就自己塞一个，摆在场中央
		dh = load("res://balls/donghuang.gd").new()
		dh.world = main
		dh.team = 0
		dh.pos = main.field_center() if main.has_method("field_center") else Vector2(960, 540)
		dh.on_spawn()
		main.balls.append(dh)
		print("名单里没有东皇，手动加了一颗")
	print("开战：%d 个球 / 东皇=%s" % [main.balls.size(), str(dh.display_name)])

	var pin_frames := 0
	var sealed_frames := 0
	var seen := {}
	var worst := 0
	for i in 3600:                       # 最多 60 秒，战斗先结束就停
		if dh.alive and not dh.is_pinning():
			dh._ult_armed = true         # 一直准备着，撞上就压
		main._physics_process(1.0 / 60.0)
		# ⚠ 战斗一结束 main 就不再 update 了，_pin_t 也不会递减 ——
		#   继续统计会把「空转的压制」算成没封住技能，这就是第一版 896/3210 的来源
		if str(main.state) != "battle":
			break
		if dh.is_pinning():
			pin_frames += 1
			var t = dh._pin
			if t != null and is_instance_valid(t) and t.alive:
				if t.skill_blocked():
					sealed_frames += 1
				seen[str(t.display_name)] = true
			worst = maxi(worst, int(ceil(dh._pin_t * 60.0)))

	print("—— 跑了 %.1f 秒 ——" % float(main.game_time))
	print("压制帧数 = %d（%.2f 秒）" % [pin_frames, float(pin_frames) / 60.0])
	print("其中被封住技能的帧 = %d" % sealed_frames)
	print("被压过的球：%s" % str(seen.keys()))
	print("单次压制最长约 %d 帧" % worst)
	if pin_frames > 0 and sealed_frames >= pin_frames - 5:
		print("✅ 压制期间技能确实被封住了")
	else:
		print("❌ 压制起了但没封住技能（%d / %d）" % [sealed_frames, pin_frames])
	quit(0)
