extends SceneTree

# 做局搜索 验收（2026-12-15）
#   godot --headless --path <项目> --script "res://_工具/仿真_做局搜索.gd"
#
# ① _open_hunt() 建得出来（球片/赢家片/输入框都有）
# ② 点选球 & 点赢家 → 状态跟着变（再点一下取消；取消赢家会清空指定）
# ③ 开搜：hunt_running / embed_mode=true / rec_on=false / 不写记录、不写存档名单
# ④ 真搜到：结果里 (seed, code, hp) 对得上——拿 code 重开一遍，赢家与剩余血一致
# ⑤ 容差：偏离目标的种子不会被收（结果全部 |hp-target|<=tol）
# ⑥ 停止：不影响玩家原名单（balls 回来）、物理恢复、embed 恢复

var main = null
var ok := 0
var bad := 0


func _ck(name: String, cond: bool, extra: String = "") -> void:
	if cond:
		ok += 1
		print("  ✅ %s %s" % [name, extra])
	else:
		bad += 1
		print("  ❌ %s %s" % [name, extra])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_做局搜索_roster.json"
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	await process_frame

	# 预先给存档定一份名单（两颗剑客/音速球），验证搜索结束后名单还在
	main.balls = [main._make_ball_by_name("剑客"), main._make_ball_by_name("班尼球")]
	for b in main.balls:
		b.world = main
	main._save_roster()
	var names_before: Array = []
	for b in main.balls:
		names_before.append(str(b.display_name))

	print("── ① 打开做局搜索页 ──")
	main._open_setup()
	main._open_hunt()
	_ck("页面建得出来（不报错）", main.state == "setup", main.state)
	_ck("有球片容器", main.hunt_ball_box != null and main.hunt_ball_box.get_child_count() > 20,
		"球片 %d" % (main.hunt_ball_box.get_child_count() if main.hunt_ball_box != null else -1))
	_ck("默认勾上当前名单", main.hunt_balls.size() == 2
		and "剑客" in main.hunt_balls and "班尼球" in main.hunt_balls, str(main.hunt_balls))

	print("── ② 点选（取消 + 换赢家）──")
	main._hunt_toggle_ball("石头球")
	_ck("加选石头球 → 3 颗", main.hunt_balls.size() == 3, str(main.hunt_balls))
	main._hunt_toggle_ball("石头球")
	_ck("再点一下 → 取消", main.hunt_balls.size() == 2, str(main.hunt_balls))
	main._hunt_pick_winner("剑客")
	_ck("指定赢家 剑客", main.hunt_winner == "剑客", main.hunt_winner)
	main._hunt_toggle_ball("剑客")
	_ck("把赢家从名单里点掉 → 赢家清空", main.hunt_balls.size() == 1 and main.hunt_winner == "",
		"%s / %s" % [str(main.hunt_balls), main.hunt_winner])
	main._hunt_toggle_ball("剑客")

	print("── ③ 开搜 ──")
	main._hunt_pick_winner("班尼球")
	var tl_before: float = main.time_limit
	main.hunt_target_edit.text = "90"
	main.hunt_tol_edit.text = "15"
	var before_calls: int = main.hunt_tries
	main._hunt_start_search()
	_ck("进入搜索态", main.hunt_running, "")
	_ck("embed_mode 打开（关音效/退出钮/结算）", main.embed_mode == true, "")
	_ck("time_limit 归 0（只按淘汰判胜）", is_equal_approx(main.time_limit, 0.0), str(main.time_limit))
	_ck("物理循环交给 _process 手动推", not main.is_physics_processing(), "")
	_ck("名单 stash 存住了原名单", main._lineup_stash.size() == 2, str(main._lineup_stash.size()))

	var t0 := Time.get_ticks_msec()
	var guard := 0
	while main.hunt_running and guard < 900 and main.hunt_results.is_empty():
		main._hunt_work()
		guard += 1
	var cost := Time.get_ticks_msec() - t0
	var found: int = main.hunt_results.size()
	_ck("搜到结果（≤900 趟）", found >= 1, "%d 局 · 用时 %d ms · 试了 %d 趟" % [found, cost, main.hunt_tries])
	main._hunt_abort()
	_ck("停止后 embed 恢复 false", main.embed_mode == false, "")
	_ck("停止后 time_limit 恢复原值", is_equal_approx(main.time_limit, tl_before), "%s" % str(main.time_limit))

	print("── ④ 拿结果码重开，结果要对得上 ──")
	if found > 0:

		var it: Dictionary = main.hunt_results[0]
		var hcode := str(it.get("code", ""))
		_ck("结果是纯数字码", hcode.is_valid_int(), hcode)
		main._parse_seed_code(hcode)
		_ck("码解出的种子 = 结果里的种子", main.next_seed == int(it.get("seed", -1)),
			"%d vs %d" % [main.next_seed, int(it.get("seed", -1))])
		var dn: Array = []
		for sp in main.next_seed_names:
			dn.append(str((sp as Dictionary).get("name", "")))
		_ck("码解出的名单 = 选的那两颗", dn.size() == 2 and "剑客" in dn and "班尼球" in dn,
			str(dn))

		# 用码真开一局打到结束，看赢家/剩余血对不对得上
		main._hunt_play(hcode)
		_ck("点结果 → 直接进对局", main.state == "battle", main.state)
		var cnt := 0
		while main.state == "battle" and cnt < 3600:
			main._physics_process(1.0 / 60.0)
			cnt += 1
		var wname: String = main.winner_name
		var whp := -1.0
		for b in main.players():
			if str(b.display_name) == "班尼球":
				whp = float(b.hp)
		_ck("重开后赢家还是 班尼球", wname == "班尼球", wname)
		_ck("重开后剩余血 = 结果里记的 hp", absf(whp - float(it.get("hp", -99.0))) < 0.05,
			"%.2f vs %.2f" % [whp, float(it.get("hp", -99.0))])

		# 容差：每一条结果都真的落在 [目标±容差] 里
		var in_range := true
		for r in main.hunt_results:
			if absf(float(r.get("hp", 0.0)) - main.hunt_target_hp) > main.hunt_tol + 0.001:
				in_range = false
		_ck("所有结果都在目标 ± 容差里", in_range, "n=%d" % main.hunt_results.size())

	print("── ④b 离谱要求拦下 / 暂停继续 / 复制 / 凑够上限自动收 ──")
	main._open_hunt()
	main.hunt_balls = ["剑客", "班尼球"]
	main.hunt_winner = "班尼球"
	main.hunt_target_edit.text = "99999"
	main.hunt_tol_edit.text = "5"
	main._hunt_start_search()
	_ck("目标血超过最大血量 → 不开搜", not main.hunt_running, "")
	_ck("并且说清最大血量", str(main.hunt_status.text).find("最大血量") >= 0, str(main.hunt_status.text))

	main.hunt_target_edit.text = "50"
	main.hunt_tol_edit.text = "99999"
	main._hunt_start_search()
	_ck("误差大过最大血量 → 不开搜", not main.hunt_running, str(main.hunt_status.text))

	# 正常开搜 → 攒到 >=2 条结果 → 点暂停（_hunt_toggle 就是按钮回调）
	main.hunt_target_edit.text = "90"
	main.hunt_tol_edit.text = "15"
	main._hunt_start_search()
	_ck("正常参数 → 开搜", main.hunt_running, "")
	var g3 := 0
	while main.hunt_running and main.hunt_results.size() < 2 and g3 < 600:
		main._hunt_work()
		g3 += 1
	var n_found: int = main.hunt_results.size()
	_ck("先攒到 ≥2 条结果", n_found >= 2, "n=%d" % n_found)
	var rows_before: int = main.hunt_result_box.get_child_count()
	main.hunt_btn_lock = 0          # 跳过「防手滑」冷却，直接模拟点按钮
	main._hunt_toggle()
	_ck("点按钮 → 立刻暂停", not main.hunt_running and main.hunt_paused, "")
	_ck("暂停后回 setup", main.state == "setup", main.state)
	_ck("暂停后按钮变 继续搜索", str(main.hunt_start_btn.text) == "继续搜索", str(main.hunt_start_btn.text))
	_ck("暂停后结果一条不少", main.hunt_results.size() == n_found, "%d → %d" % [n_found, main.hunt_results.size()])
	_ck("暂停后结果行还在页面上", main.hunt_result_box.get_child_count() == rows_before and rows_before >= 3,
		"rows=%d" % main.hunt_result_box.get_child_count())
	_ck("暂停后不占物理循环（模拟已停）", main.is_physics_processing(), "")

	# 复制：单条 / 全部（不依赖真剪贴板，读 hunt_last_copied）
	var c0 := str(main.hunt_results[0].get("code", ""))
	main._hunt_copy(c0)
	_ck("单条复制 → 内容就是那条对局码", main.hunt_last_copied == c0, main.hunt_last_copied)
	_ck("状态栏提示已复制", str(main.hunt_status.text).find("已复制") >= 0, str(main.hunt_status.text))
	main._hunt_copy_all()
	var all_lines: Array = main.hunt_last_copied.split("\n", false)
	_ck("复制全部 → 一行一条", all_lines.size() == n_found, str(all_lines.size()))
	var row0 = main.hunt_result_box.get_child(1)
	_ck("每条结果右边有复制按钮", row0 is HBoxContainer and row0.get_child_count() == 2
		and str((row0.get_child(1) as Button).text) == "复制", str(row0.get_child_count()))

	# 继续：接着搜，结果不清
	main.hunt_btn_lock = 0
	main._hunt_toggle()
	_ck("点 继续搜索 → 又跑起来", main.hunt_running and not main.hunt_paused, "")
	_ck("继续后结果仍在", main.hunt_results.size() >= n_found, "%d" % main.hunt_results.size())
	_ck("继续后按钮变 暂停搜索", str(main.hunt_start_btn.text) == "暂停搜索", str(main.hunt_start_btn.text))
	main.hunt_btn_lock = 0
	main._hunt_toggle()
	_ck("再点一下又暂停", not main.hunt_running and main.hunt_paused, "")

	# 凑够上限自动收手（新开一轮）
	var cap_n: int = load("res://main.gd").get_script_constant_map()["HUNT_MAX_RESULTS"]
	main.hunt_paused = false
	main._hunt_start_search()
	var g2 := 0
	while main.hunt_running and g2 < 3000:
		main._hunt_work()
		g2 += 1
	_ck("找到 %d 局就自动停" % cap_n, not main.hunt_running and main.hunt_results.size() == cap_n,
		"n=%d g=%d" % [main.hunt_results.size(), g2])
	_ck("自动停后回到 setup（底下不打了）", main.state == "setup", main.state)
	_ck("自动停后物理循环恢复", main.is_physics_processing(), "")
	_ck("自动停后按钮是 开始搜索（不是继续）", str(main.hunt_start_btn.text) == "开始搜索",
		str(main.hunt_start_btn.text))

	print("── ⑤ 换回准备页：原名单没被动过 ──")
	main._open_setup()
	var names_after: Array = []
	for b in main.balls:
		names_after.append(str(b.display_name))
	_ck("名单换回来了（还是 剑客/班尼球）", names_after == names_before, str(names_after))
	_ck(" stash 已清空", main._lineup_stash.is_empty(), "")
	_ck("物理循环恢复", main.is_physics_processing(), "")

	print("── ⑥ 名字带不带「球」都要认（钢卷+剑客 现场复现）──")
	main._open_hunt()
	main.hunt_balls = ["钢卷", "剑客"]
	main.hunt_winner = "剑客"
	main.hunt_target_edit.text = "20"
	main.hunt_tol_edit.text = "19"
	main._hunt_start_search()
	_ck("剑客（模板名剑客球）能开搜，不被当成「不在名单里」", main.hunt_running,
		str(main.hunt_status.text))
	if main.hunt_running:
		main._hunt_abort()
		main.state = "setup"

	print("── ⑦ 钢卷 vs 光之女皇球（2026-12-15 用户报「搜半天 0 结果」）──")
	# 根因：女皇太阳舞/永恒彩虹特效的计时走引擎 _physics_process（真实帧），
	#   搜索手动推帧快进时特效没跟着快进 → is_casting() 永不结束 → 永久免伤 → 钢卷杀不死她。
	# 验收：搜索必须能在合理趟数内搜到「钢卷胜、剩余血 50±49」的种子，且停止后特效交还引擎。
	# ⚠ 测试存档里钢卷模板是旧的（dr_max 0.45 / radius_gain 0.5）→ 打不过女皇、搜不出钢卷胜；
	#   按用户实际存档的值（0.9 / 1.0）摆上，复现才跟现场一致（否则 ⑦ 看运气）
	main.templates["res://balls/steel_coil.gd"]["dr_max"] = 0.9
	main.templates["res://balls/steel_coil.gd"]["radius_gain"] = 1.0
	main.templates["res://balls/queen_of_light.gd"]["beam_flow"] = 8.0
	main._open_hunt()
	main.hunt_balls = ["钢卷", "光之女皇球"]
	main.hunt_winner = "钢卷"
	main.hunt_target_edit.text = "50"
	main.hunt_tol_edit.text = "49"
	main._hunt_start_search()
	_ck("钢卷 + 女皇能开搜", main.hunt_running, str(main.hunt_status.text))
	var g7 := 0
	var saw_q_ult := false
	while main.hunt_running and main.hunt_results.is_empty() and g7 < 600:
		main._hunt_work()
		g7 += 1
		if not saw_q_ult:
			for c in main.get_children():
				if c is Node and c.has_meta("hunt_drive") and bool(c.call("is_casting")):
					saw_q_ult = true
	_ck("搜到钢卷胜的局（≤600 趟，不再被女皇大招卡死）", main.hunt_results.size() >= 1,
		"n=%d 趟=%d 试了%d 种子 · %s" % [main.hunt_results.size(), g7, main.hunt_tries,
			str(main.hunt_status.text)])
	_ck("特效被搜索接管过（有子节点带 hunt_drive）", saw_q_ult, "")
	if main.hunt_results.size() >= 1:
		var it7: Dictionary = main.hunt_results[0]
		var hp7: float = float(it7.get("hp", -1.0))
		_ck("结果是钢卷胜且剩余血在 1~99 里", hp7 >= 0.0 and hp7 <= 99.0 + 0.001,
			"hp=%.2f" % hp7)
	if main.hunt_running:
		main._hunt_abort()
	else:
		main.state = "setup"
	var left_meta := 0
	for c in main.get_children():
		if c is Node and c.has_meta("hunt_drive"):
			left_meta += 1
	_ck("停止后特效接管标记全清（交还引擎）", left_meta == 0, "剩余 %d" % left_meta)

	print("── ⑧ 双方最大血量差（全程过程量；勾选才多这一条搜索条件）──")
	main._open_hunt()
	main.hunt_balls = ["圣剑球", "宇宙球"]
	main.hunt_winner = "宇宙球"
	main.hunt_target_edit.text = "10"
	main.hunt_tol_edit.text = "5.0"
	if main.hunt_diff_on:
		main._hunt_toggle_diff()
	var bad_txt: String = "-999"
	_ck("新建页面默认没勾选（数值框置灰不可改）", not main.hunt_diff_on
		and str(main.hunt_diff_btn.text).begins_with("○ ")
		and not main.hunt_diff_edit.editable, str(main.hunt_diff_btn.text))

	# 没勾选：数值框里写什么都不参与搜索（照样开搜）
	main.hunt_diff_edit.text = bad_txt
	main._hunt_start_search()
	_ck("没勾选 → 差多少都不管，照样开搜", main.hunt_running, str(main.hunt_status.text))
	if main.hunt_running:
		main.hunt_paused = false
		main._hunt_abort()
		main.state = "setup"

	# 勾上：按钮变实底 ● + 数值框可编辑
	main.hunt_btn_lock = 0
	main._hunt_toggle_diff()
	_ck("点一下 → 勾上（● 且数值框可编辑）", main.hunt_diff_on
		and str(main.hunt_diff_btn.text).begins_with("● ")
		and main.hunt_diff_edit.editable, str(main.hunt_diff_btn.text))

	# 勾选 -70（过程量）→ 不再拿开局 max_hp 的差硬拦，直接开搜
	main.hunt_diff_edit.text = "-70"
	main._hunt_start_search()
	_ck("勾选 -70（过程量）→ 不再被「最大血量差对不上」拦下，直接开搜", main.hunt_running,
		str(main.hunt_status.text))
	if main.hunt_running:
		_ck("开局第一帧就记下血量差（圣剑 90 / 宇宙 100 → 宇宙领先 10）",
			is_equal_approx(main.hunt_lead1, 10.0) and is_equal_approx(main.hunt_lead0, 0.0),
			"lead0=%.2f lead1=%.2f" % [main.hunt_lead0, main.hunt_lead1])
		var wb = null
		for bb in main.players():
			if main._hunt_name_eq(str(bb.display_name), "宇宙球"):
				wb = bb
		_ck("认得出赢家球", wb != null, "")
		# 手动摆峰值：判定只看「过程中领先过多少」够不够填的数
		main.hunt_lead0 = 71.0
		main.hunt_lead1 = 5.0
		_ck("_hunt_diff_value：填 -70 取败者方向峰值（-71）",
			wb != null and is_equal_approx(main._hunt_diff_value(wb), -71.0),
			str(main._hunt_diff_value(wb)) if wb != null else "wb=null")
		_ck("_hunt_diff_ok：败者曾领先 71 ≥ 70 → 放行", wb != null and main._hunt_diff_ok(wb), "")
		main.hunt_lead0 = 69.5
		_ck("_hunt_diff_ok：败者最多只领先 69.5 < 70 → 拦住", wb != null and not main._hunt_diff_ok(wb), "")
		main.hunt_diff = 30.0
		main.hunt_lead1 = 31.0
		_ck("正数方向：胜者曾领先 31 ≥ 30 → 放行", wb != null and main._hunt_diff_ok(wb), "")
		main.hunt_lead1 = 29.5
		_ck("正数方向：胜者最多只领先 29.5 < 30 → 拦住", wb != null and not main._hunt_diff_ok(wb), "")
		main.hunt_diff = -70.0
		main.hunt_paused = false
		main._hunt_abort()
		main.state = "setup"

	# 填得比败者最大血量还大（-95 > 90）→ 先拦下说清上限，别让搜索空转
	main.hunt_diff_edit.text = "-95"
	main._hunt_start_search()
	_ck("填得比败者最大血量还大 → 不空转，直接拦下说清上限", not main.hunt_running
		and str(main.hunt_status.text).find("太大了") >= 0
		and str(main.hunt_status.text).find("最多只能领先") >= 0, str(main.hunt_status.text))

	# 勾选 + 数字填坏了 → 报错要填数字
	main.hunt_diff_edit.text = "abc"
	main._hunt_start_search()
	_ck("勾选但填的不是数字 → 拦下并提示填数字", not main.hunt_running
		and str(main.hunt_status.text).find("填个数字") >= 0, str(main.hunt_status.text))

	# 勾选 + 3 颗球 → 只管一胜一败的 2 颗球
	main.hunt_diff_edit.text = "-70"
	main.hunt_balls = ["圣剑球", "宇宙球", "剑客"]
	main._hunt_start_search()
	_ck("勾选但选了 3 颗球 → 拦下并说清只管 2 颗", not main.hunt_running
		and str(main.hunt_status.text).find("只管 2 颗球") >= 0, str(main.hunt_status.text))

	# 再点一下取消勾选 → 恢复 ○ / 数值框置灰
	main._hunt_toggle_diff()
	_ck("再点一下 → 取消勾选（○ 且数值框置灰不可改）", not main.hunt_diff_on
		and str(main.hunt_diff_btn.text).begins_with("○ ")
		and not main.hunt_diff_edit.editable, str(main.hunt_diff_btn.text))

	print("\n═══ 做局搜索 %d/%d ═══" % [ok, ok + bad])
	quit(0 if bad == 0 else 1)
