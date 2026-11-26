extends SceneTree

# 结算页运行时自检：不开窗口，把主场景跑起来手动推帧，
# 然后直接调 _show_result()，检查名单页 / 详情页能不能正常构建。
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_结算.gd"
#
# 只验「能不能建出来、数据对不对、点击回调有没有接上」，不看像素。
# ⚠ _initialize 里 root.add_child 之后 _ready 还没跑（balls 是空的），
#   所以真正干活的部分必须等一帧再开始。

var fails := 0
var main = null


func _mark(cond: bool) -> String:
	return "✅" if cond else "❌"


func _check(cond: bool, label: String) -> void:
	if not cond:
		fails += 1
	print("%s %s" % [_mark(cond), label])


func _initialize() -> void:
	# 开跑前先清掉上一次留下的临时存档，保证每次都是「读不到 → 走 build_match() 全 12 球」
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://_仿真_结算_roster.json"))
	main = load("res://main.tscn").instantiate()
	# ⚠⚠ 必须先把存档路径改掉！
	#   main.gd 的 _notification(EXIT_TREE) 会调 _save_roster()，
	#   而 quit() 正好会触发它 —— 不改的话这个测试每跑一次就往用户的
	#   真存档 roster.json 里写一遍，.bak 也会被连带轮转掉。
	#   指到临时文件之后，读不到就当新开局，走 build_match() 全 12 球。
	main.save_path = "user://_仿真_结算_roster.json"
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame          # 等 _ready 把名单读进来
	main._recalc_layout()

	main.start_battle()
	_check(main.balls.size() >= 2, "开战：球数 %d" % main.balls.size())
	_check(main.state == "battle", "开战：state=%s" % main.state)

	# 手动推 30 秒，让各球把技能都放出来几轮（激光要蓄 7 秒 + 打 3 秒）
	for _i in 1800:
		main._physics_process(1.0 / 60.0)
	print("—— 打了 %.1f 秒 ——" % main.game_time)

	print("\n【各球统计】")
	for b in main.balls:
		print("  %-6s 伤害=%-7s 原始=%-7s 等效抗=%-7s 人头=%d 顺位=%-6s Rating=%.3f 命中=%d/%d 峰值DPS=%.1f 剩血=%.1f" % [
			str(b.display_name), str(b.dmg_dealt), str(b.dmg_raw_dealt), str(b.dmg_absorbed),
			b.kills, main._ord_text(b), main._ball_rating(b),
			b.skill_hit, b.skill_cast, b.dps_peak, b.hp])

	# ── Rating 公式必须和《球球赛事 Rating》文档一致（乱斗 r₃）
	#   偏离条目，都是用户拍板的：
	#     ① 秒伤权重 0.35 → 0.20（不许封顶，就是砍权重）
	#     ② 加了伤害项（文档原文乱斗没有）
	#     ③ 伤害项 2026-10-31 第三版换成「打空几条对手血条 + 开方压缩」
	#        —— 原来用【伤害份额】，14 球乱斗里恒等于占比（散人 _side_count = 1），
	#        分数全挤在 0.03~0.22，加上秒伤一家独大，整体分低到用户来投诉。
	#     ④ 顺位项改全程线性 0~0.40，活着再 +0.20
	#   另外还有个 2.0 的保险硬顶
	var probe_b = main.balls[0]
	var want_r: float = 0.02 * float(probe_b.kills) \
		+ main.RAT_W_DMG_RATIO * sqrt(maxf(main._dmg_heads(probe_b), 0.0)) \
		+ main.RAT_W_ABSORB_RATIO * main._absorb_extra(probe_b) \
		+ main.RAT_W_DPS * (float(probe_b.dps_peak) / main.RAT_DPS_BASE) \
		+ main._f_ord(probe_b)
	want_r = clampf(want_r, 0.0, main.RAT_MAX)
	_check(absf(main._ball_rating(probe_b) - want_r) < 0.000001, "Rating 公式与文档一致")

	# ── 伤害归一化：2v2 和 3v3 打成同样比例就该拿同样的分
	print("\n【伤害归一化】")
	var keep_n: Array = main.balls
	var na = load("res://balls/steel_coil.gd").new()
	var nb = load("res://balls/steel_coil.gd").new()
	var nc = load("res://balls/steel_coil.gd").new()
	var nd = load("res://balls/steel_coil.gd").new()
	for x in [na, nb, nc, nd]:
		x.world = main
		x.max_hp = 100.0
		x.hp = 100.0
		x.alive = true
		x.team = 0
	# 2v2：对手 1 个（100 血），打 50 → 50%
	na.team = 1
	nb.team = 2
	main.balls = [na, nb]
	na.dmg_dealt = 50.0
	_check(absf(main._dmg_pool(na) - 100.0) < 0.001, "单挑：对手血池 = 对面那颗球的 100 血")
	_check(absf(main._dmg_norm(na) - 0.5) < 0.000001, "单挑：打 50/100 = 50%")
	# 2v2：对手两人（200 血），打 100 → 50%
	na.team = 1
	nb.team = 1
	nc.team = 2
	nd.team = 2
	main.balls = [na, nb, nc, nd]
	na.dmg_dealt = 100.0
	_check(absf(main._dmg_pool(na) - 200.0) < 0.001, "2v2：对手血池 = 对面两人 200 血")
	_check(absf(main._dmg_norm(na) - 0.5) < 0.000001, "2v2：打 100/200 = 50%")
	# 份额 = 占比 × 我方人数：2v2 里我方 2 人，打掉对面 50% 正好是「自己那一份」
	_check(main._side_count(na) == 2, "2v2：我方人数 = 2")
	_check(absf(main._dmg_share(na) - 1.0) < 0.000001,
		"2v2：打 50%% = 1.00 份（实 %.4f）" % main._dmg_share(na))
	var r2_2v2: float = main._r2(na)
	# 3v3：再塞两个球，凑成 team1 = na/nb/ne、team2 = nc/nd/nf，
	# 对手三人（300 血），打 150 → 还是 50%，但份额变成 1.5 份
	var ne = load("res://balls/steel_coil.gd").new()
	var nf = load("res://balls/steel_coil.gd").new()
	for x in [ne, nf]:
		x.world = main
		x.max_hp = 100.0
		x.hp = 100.0
		x.alive = true
		x.team = 0
	ne.team = 1
	nf.team = 2
	main.balls = [na, nb, nc, nd, ne, nf]
	na.dmg_dealt = 150.0
	_check(absf(main._dmg_pool(na) - 300.0) < 0.001, "3v3：对手血池 = 对面三人 300 血")
	_check(main._side_count(na) == 3, "3v3：我方人数 = 3")
	_check(absf(main._dmg_share(na) - 1.5) < 0.000001,
		"3v3：打 50%% = 1.50 份（实 %.4f）" % main._dmg_share(na))
	# ★ 这条是用户 2026-10-31 的核心要求：
	#   「你也要考虑到队伍里有几人，你们有三人，那你的输出为 50 左右就是很棒的」
	#   3v3 里打 33.3% 就是自己那一份，和 2v2 里打 50% 拿一样的分。
	na.dmg_dealt = 100.0
	_check(absf(main._dmg_share(na) - 1.0) < 0.000001,
		"3v3：打掉 1/3 血池 = 1.00 份（实 %.4f）" % main._dmg_share(na))
	var r2_3v3: float = main._r2(na)
	_check(absf(r2_2v2 - r2_3v3) < 0.000001,
		"「刚好平分」不看人数，2v2 打 50%% 和 3v3 打 33%% 同分（%.4f == %.4f）" % [r2_2v2, r2_3v3])
	# 反过来：3v3 打出 50% 是份内的 1.5 倍，必须比 2v2 打出 50% 高
	na.dmg_dealt = 150.0
	var r2_3v3_over: float = main._r2(na)
	_check(r2_3v3_over > r2_2v2 + 0.4,
		"3v3 打 50%%（1.5 份）比 2v2 打 50%%（1.0 份）明显高（%.4f > %.4f）" % [r2_3v3_over, r2_2v2])

	# 散人对谁都是对手：乱斗里分母 = 全场除自己以外的血
	na.team = 0
	nb.team = 1
	nc.team = 2
	nd.team = 0
	ne.team = 0
	nf.team = 0
	main.balls = [na, nb, nc, nd, ne, nf]
	_check(absf(main._dmg_pool(na) - 500.0) < 0.001,
		"乱斗散人：分母 = 除自己以外全场 500 血（实 %.0f）" % main._dmg_pool(na))
	_check(main._side_count(na) == 1, "散人自己算一方 → 我方人数 = 1")
	_check(absf(main._dmg_share(na) - main._dmg_norm(na)) < 0.000001,
		"散人的份额 = 占比（不放大），乱斗口径没被改坏")

	# 我方人数只数【同队】，散人不算进任何一队
	na.team = 1
	nb.team = 1
	nc.team = 1
	nd.team = 1
	_check(main._side_count(na) == 4, "team=1 有四个人 → 我方人数 = 4（实 %d）" % main._side_count(na))
	_check(main._side_count(ne) == 1, "散人不被算进任何一队（实 %d）" % main._side_count(ne))

	# 场上没有对手要兜住，不能除出天量
	main.balls = [na]
	_check(absf(main._dmg_pool(na) - 100.0) < 0.001,
		"场上没对手 → 分母兜底 100，不炸")
	main.balls = keep_n
	na = null
	nb = null
	nc = null
	nd = null
	ne = null
	nf = null

	# 乱斗分数不许高于 2（用户明令）
	var over2 := 0
	for b in main.balls:
		if main._r3(b) > 2.000001:
			over2 += 1
	_check(over2 == 0, "乱斗 Rating 全部 ≤ 2.0")

	# 秒伤项的权重确实是 0.20（文档原 0.35，用户砍的），基准 RAT_DPS_BASE
	# ⚠ 基准从 10 改成 20 之后「每 10 点值 0.20」这句话不成立了，改成按常量算，
	#   这样以后调基准不会又让这条断言变谎话。
	var w = load("res://balls/steel_coil.gd").new()
	w.world = main
	w.dps_peak = 10.0
	var r_dps10: float = main._r3(w)
	w.dps_peak = 20.0
	var r_dps20: float = main._r3(w)
	var want_dps: float = main.RAT_W_DPS * (10.0 / main.RAT_DPS_BASE)
	_check(absf((r_dps20 - r_dps10) - want_dps) < 0.000001,
		"秒伤每 10 点值 %.3f 分（实 %.4f）" % [want_dps, r_dps20 - r_dps10])
	w = null

	# F_ord 全程线性：第 1 个死 = 0，第 N 个（= 活到最后）= RAT_ORD_SPAN，
	# 活着再额外 +RAT_ORD_ALIVE。分母是参赛人数，所以断言里不写死数字。
	var t = load("res://balls/steel_coil.gd").new()
	# ⚠ 参赛人数必须走 players()，不能拿 balls.size() ——
	#   balls 里还装着大圣的毛猴（附属实体），打到一半没打完时它们还在里面，
	#   拿 balls 当人数会让 F_ord 的分母凭空多出几个（2026-11-07 踩过）
	var bn: int = maxi(main.players().size(), 1)
	var dn: float = float(maxi(bn - 1, 1))
	t.alive = false
	t.death_order = 1
	_check(absf(main._f_ord(t)) < 0.000001, "F_ord：第 1 个死 = 0（垫底不给分）")
	t.death_order = 2
	_check(absf(main._f_ord(t) - main.RAT_ORD_SPAN / dn) < 0.000001,
		"F_ord：第 2 个死正好一档（实 %.4f）" % main._f_ord(t))
	t.death_order = bn
	_check(absf(main._f_ord(t) - main.RAT_ORD_SPAN) < 0.000001,
		"F_ord：最后一个死的 = 满 span %.2f（实 %.4f）" % [main.RAT_ORD_SPAN, main._f_ord(t)])
	t.alive = true
	_check(main._death_ord(t) == bn, "活到最后的按参赛人数算 Ord")
	_check(absf(main._f_ord(t) - (main.RAT_ORD_SPAN + main.RAT_ORD_ALIVE)) < 0.000001,
		"F_ord：活着额外 +%.2f（实 %.4f）" % [main.RAT_ORD_ALIVE, main._f_ord(t)])
	t.alive = false
	var prev := -1.0
	var mono := true
	for o in range(1, bn + 1):
		t.death_order = o
		var cur: float = main._f_ord(t)
		if cur < prev:
			mono = false
		prev = cur
	_check(mono, "F_ord 随死亡名次单调不减（越晚死越高）")
	t = null

	# 阵亡顺位必须是从 1 开始的连续编号，且总数 = 已死球数
	var orders: Array = []
	for b in main.players():
		if not b.alive:
			orders.append(int(b.death_order))
	orders.sort()
	var seq_ok := true
	for i in orders.size():
		if orders[i] != i + 1:
			seq_ok = false
	_check(seq_ok, "阵亡顺位是 1..%d 的连续编号" % orders.size())
	_check(orders.size() == main.death_count, "已死球数 = death_count（%d）" % main.death_count)
	var survive_ok := true
	for b in main.players():
		if b.alive and b.death_order != 0:
			survive_ok = false
	_check(survive_ok, "活着的球 death_order 都是 0")

	# ── 无敌期挨的伤害也要记进等效抗伤（用户拍板：激光球开火那 3 秒照样算）
	#   拿一个不覆盖 immune_now 的球当靶，手动给它挂上无敌再打一下
	var probe = load("res://balls/steel_coil.gd").new()
	probe.world = main
	var abs0: float = probe.dmg_absorbed
	var taken0: float = probe.dmg_taken
	var hp0: float = probe.hp
	probe.invulnerable = true
	var landed: bool = main.damage(probe, 37.0, main.balls[1])
	_check(abs(probe.dmg_absorbed - abs0 - 37.0) < 0.001,
		"无敌期挨的 37 点记进了等效抗伤")
	_check(absf(probe.hp - hp0) < 0.001, "无敌期一点血没掉")
	_check(absf(probe.dmg_taken - taken0) < 0.001, "无敌期不计入「受到伤害」（没真掉血）")
	_check(not landed, "无敌期 damage() 仍返回 false（技能命中判定照样是打空了）")
	probe = null      # RefCounted，不能 free()

	# ── 直接拿激光球开火态验一遍（用户特别点名的那个）
	var laser = load("res://balls/cannon.gd").new()
	laser.world = main
	laser.phase = laser.PH_FIRE
	var la0: float = laser.dmg_absorbed
	var lhp0: float = laser.hp
	_check(laser.immune_now(), "激光球开火态 immune_now() = true")
	main.damage(laser, 37.0, main.balls[1])
	_check(abs(laser.dmg_absorbed - la0 - 37.0) < 0.001,
		"激光球开火无敌期挨的 37 点记进等效抗伤")
	_check(absf(laser.hp - lhp0) < 0.001, "激光球开火无敌期不掉血")
	laser = null

	# ── 命中率口径的基本约束
	#  ⚠ 别倒退回「hit <= cast」：穿透 / 溅射类技能一次发动画就能打中好几个人
	#    （强尼的手炮会穿过去再打第二个、塔露拉一排火球、大圣的爆裂都是这样），
	#    命中数超过发起数是【合法】的。真正要守的不变量是「界面上的命中率 ≤ 100%」——
	#    skill_accuracy() 已经把比值 clamp 到 0..1，永远不会出现 137% 这种数
	var acc_ok := true
	for b in main.balls:
		var a: float = b.skill_accuracy()
		if a > 1.0 + 0.0001:
			acc_ok = false
			print("    ⚠ %s 命中率超过 100%%：%.3f（%d/%d）"
				% [b.display_name, a, b.skill_hit, b.skill_cast])
	_check(acc_ok, "所有球显示出来的技能命中率都 ≤ 100%")

	var no_count := true
	for b in main.balls:
		var fn := str(b.display_name)
		if (fn == "剑客" or fn == "焰苇球" or fn == "钢卷球") and b.skill_cast != 0:
			no_count = false
			print("    ⚠ %s 不该统计，却记了 cast=%d" % [fn, b.skill_cast])
	_check(no_count, "剑客 / 焰苇 / 钢卷 不进命中率统计")

	# ── 名单页
	main._show_result()
	_check(main.result_ui != null, "结算页建出来了")
	_check(main.res_wrap != null, "名单页面板建出来了")
	_check(main.res_open == null, "默认停在名单页")

	var rows: Array = main._res_ranked()
	_check(rows.size() == main.players().size(), "名单行数 = 参赛球数（%d）" % rows.size())

	var sorted_ok := true
	for i in range(1, rows.size()):
		if main._ball_rating(rows[i - 1]) < main._ball_rating(rows[i]):
			sorted_ok = false
	_check(sorted_ok, "名单按 Rating 从高到低")

	var btns: Array = []
	_collect_buttons(main.res_wrap, btns)
	_check(btns.size() == rows.size(), "可点击的行按钮 %d 个" % btns.size())
	var wired := true
	for btn in btns:
		var conns: Array = btn.pressed.get_connections()
		if conns.size() != 1 or str(conns[0]["callable"].get_method()) != "_open_result_detail":
			wired = false
	_check(wired, "每行的 pressed 都接到 _open_result_detail")

	# ── 详情页：拿排在最后那个球（打得最少，最可能带阵亡数据）
	var target = rows[rows.size() - 1]
	var before_id: int = main.res_wrap.get_instance_id()
	var detail: Array = main._res_detail_rows(target)
	print("\n【详情 · %s】" % str(target.display_name))
	for r in detail:
		print("  %-12s %s" % [str(r[0]), str(r[1])])
	_check(detail.size() == 12, "详情十二项都在（%d）" % detail.size())

	var keys: Array = []
	for r in detail:
		keys.append(str(r[0]))
	var want: Array = ["造成伤害", "伤害占对手血池", "伤害份额", "折合打空对手血条",
		"等效抗伤", "击杀人头数",
		"阵亡顺位", "对局时长", "技能命中率", "最大与敌血量差距", "最大秒伤", "自身剩余血量"]
	_check(keys == want, "详情条目与需求一致")
	print("  实际：", keys)

	main._open_result_detail(target)
	_check(main.res_open == target, "点行之后 res_open 指到那个球")
	_check(main.res_wrap != null and main.res_wrap.get_instance_id() != before_id,
		"详情页把名单面板整个换掉了")

	var btns2: Array = []
	_collect_buttons(main.res_wrap, btns2)
	var back_ok := false
	for btn in btns2:
		for c in btn.pressed.get_connections():
			if str(c["callable"].get_method()) == "_close_result_detail":
				back_ok = true
	_check(back_ok, "详情页的返回按钮接上了 _close_result_detail")

	main._close_result_detail()
	_check(main.res_open == null, "返回之后回到名单页")

	# ── 把每个球的详情都过一遍，确保没有哪个球会算炸
	#   ⚠ 基础是十二项（2026-10-31 加了「折合打空对手血条」）；
	#     有辅助产出的球（班尼）多出「治疗量 / 增伤贡献 / 其中计入评分」
	#     最多三项（哪项没产出就不出现），所以按实际产出数期望条数，不能写死
	var all_ok := true
	for b in main.balls:
		var d: Array = main._res_detail_rows(b)
		var n_heal: int = 1 if float(b.heal_done) > 0.0 else 0
		var n_buff: int = 1 if float(b.buff_dealt) > 0.0 else 0
		var n_sup: int = 1 if (n_heal + n_buff) > 0 else 0
		var want_n: int = 12 + n_heal + n_buff + n_sup
		if d.size() != want_n:
			print("  ✗ %s 详情 %d 项（该 %d 项）" % [str(b.display_name), d.size(), want_n])
			all_ok = false
		for r in d:
			if str(r[1]) == "":
				all_ok = false
	_check(all_ok, "每个球的详情都能算出完整条目（基础 12 项，有辅助产出再加）")

	# ── 没有主动技能的球（钢卷）命中率要显示成「—」，不能显示 NaN
	var steel = load("res://balls/steel_coil.gd").new()
	steel.world = main
	var sd: Array = main._res_detail_rows(steel)
	var acc_txt := ""
	for r in sd:
		if str(r[0]) == "技能命中率":
			acc_txt = str(r[1])
	print("  钢卷球命中率显示：", acc_txt)
	_check(acc_txt == "—（不统计）", "不统计的球命中率显示「—（不统计）」")
	steel = null      # RefCounted，不能 free()，丢引用就行

	# ── 关掉结算页，确认翻页状态清干净
	main._close_result()
	_check(main.res_open == null and main.res_wrap == null, "关掉结算页时状态清干净")

	# ═══════════════════════════════════════════════════════════
	#  辅助分（班尼球的治疗 / 增伤）
	#  用户 2026-10-31：「班尼球的治疗和增上给单独上一个权重计算吧…
	#  加上治疗和增上的分数要能明确的展示她在战场中的作用，
	#  不要过分夸大或者占比较低」
	# ═══════════════════════════════════════════════════════════
	print("\n【辅助分】")
	var sup = load("res://balls/bani.gd").new()
	sup.world = main
	_check(absf(main._r_support(sup)) < 0.000001, "没产出过 → 辅助分 0")
	sup.heal_done = 40.0
	_check(absf(main._r_support(sup) - 40.0 * main.SUP_W_HEAL) < 0.000001,
		"治疗 40 点 = +%.4f" % (40.0 * main.SUP_W_HEAL))
	sup.buff_dealt = 20.0
	var want_sup: float = 40.0 * main.SUP_W_HEAL + 20.0 * main.SUP_W_BUFF
	_check(absf(main._r_support(sup) - want_sup) < 0.000001,
		"治疗和增伤【各算各的权重】（+%.4f）" % want_sup)

	# 权重必须落在「不夸大也不寒碜」的窗口里：
	# 低于 D 项（0.00415）的一半 = 看不见；高过它 2.5 倍 = 班尼无脑第一
	_check(main.SUP_W_HEAL >= 0.002 and main.SUP_W_HEAL <= 0.012,
		"治疗权重 %.3f 在 D 项（0.004）的同量级区间" % main.SUP_W_HEAL)
	_check(main.SUP_W_BUFF >= 0.002 and main.SUP_W_BUFF <= 0.012,
		"增伤权重 %.3f 在 D 项的同量级区间" % main.SUP_W_BUFF)

	# 辅助分要真的进 Rating（拿一个能算 r₂ 的两队局面来验）
	var keep_b2: Array = main.balls
	var sa = load("res://balls/bani.gd").new()
	var sb = load("res://balls/steel_coil.gd").new()
	var sc = load("res://balls/steel_coil.gd").new()
	sa.world = main
	sb.world = main
	sc.world = main
	sa.team = 1
	sb.team = 1
	sc.team = 2
	main.balls = [sa, sb, sc]
	sa.dmg_dealt = 0.0
	sa.dmg_absorbed = 0.0
	sa.alive = true
	sa.hp = 50.0
	sa.max_hp = 100.0
	var r2_plain: float = main._ball_rating(sa)
	sa.heal_done = 50.0
	var r2_with: float = main._ball_rating(sa)
	_check(absf((r2_with - r2_plain) - 50.0 * main.SUP_W_HEAL) < 0.000001,
		"辅助分真的加进了结算 Rating（+%.4f）" % (r2_with - r2_plain))

	# 乱斗那边：辅助分不能让人绕过 2.0 的硬顶
	main.balls = [sa, sb, sc]
	sa.team = 0
	sb.team = 0
	sc.team = 0
	sa.dmg_dealt = 900.0
	_check(main._ball_rating(sa) <= main.RAT_MAX + 0.000001,
		"乱斗里辅助分也过 2.0 硬顶（%.3f）" % main._ball_rating(sa))
	sa.dmg_dealt = 0.0

	# 治疗记账方向：heal() 记的是「我被奶」，heal_done 记的是「我奶出去」
	sa.hp = 10.0
	sa.heal_done = 0.0
	sa.heal_total = 0.0
	var got: float = sa.heal(30.0)
	_check(absf(got - 30.0) < 0.000001, "heal() 回了 30（实 %.2f）" % got)
	_check(absf(float(sa.heal_total) - 30.0) < 0.000001, "heal_total = 我被奶的 30")
	_check(absf(float(sa.heal_done)) < 0.000001,
		"heal() 不会篡改「我奶出去」的账（方向不能混）")

	# 增伤归因：加成多打出来的那截记给给加成的人
	var giver = load("res://balls/bani.gd").new()
	var atk = load("res://balls/music.gd").new()
	var foe = load("res://balls/music.gd").new()
	giver.world = main
	atk.world = main
	foe.world = main
	atk.team = 1
	foe.team = 2
	foe.hp = 1000.0
	foe.max_hp = 1000.0
	atk.dmg_bonus = 0.25
	atk.buff_src = giver
	main.damage(foe, 100.0, atk)
	_check(absf(float(giver.buff_dealt) - 25.0) < 0.01,
		"加成 25%% → 多打出的 25 点记给班尼（实 %.2f）" % float(giver.buff_dealt))
	_check(absf(float(atk.dmg_dealt) - 125.0) < 0.01,
		"攻击方照旧记满 125（实 %.2f）" % float(atk.dmg_dealt))

	# 自己给自己加成：那截已经整份算进自己的 dmg_dealt 了，不能再记一遍
	giver.buff_dealt = 0.0
	atk.buff_src = atk
	foe.alive = true
	foe.hp = foe.max_hp
	foe.death_order = 0
	main.damage(foe, 100.0, atk)
	_check(absf(float(atk.buff_dealt)) < 0.000001,
		"自己给自己加成不重复记账（实 %.2f）" % float(atk.buff_dealt))

	# 打队友的那一刀被友伤拦掉了，不能给班尼虚记贡献
	giver.buff_dealt = 0.0
	atk.buff_src = giver
	var mate = load("res://balls/music.gd").new()
	mate.world = main
	mate.team = 1
	mate.hp = 1000.0
	main.damage(mate, 100.0, atk)
	_check(absf(float(giver.buff_dealt)) < 0.000001,
		"打队友被拦下，不给辅助球虚记增伤（实 %.2f）" % float(giver.buff_dealt))

	main.balls = keep_b2
	sup = null
	sa = null
	sb = null
	sc = null
	giver = null
	atk = null
	foe = null
	mate = null

	# ═══════════════════════════════════════════════════════════
	#  抗伤口径：只算「超出自身上限」的那部分（用户 2026-10-31）
	#  「把个人和乱斗的抗伤比重调低，不能想象中这样猖狂，
	#   不过要奖励承受大量伤害的球，可以换成把超过本体血条部分的伤害转为抗伤权重」
	# ═══════════════════════════════════════════════════════════
	print("\n【抗伤口径】")
	var ab = load("res://balls/steel_coil.gd").new()
	ab.world = main
	ab.max_hp = 100.0
	ab.hp = 100.0
	ab.alive = true
	ab.dmg_absorbed = 0.0
	_check(absf(main._absorb_extra(ab)) < 0.000001, "一点没扛 → 0 条命")
	ab.dmg_absorbed = 60.0
	_check(absf(main._absorb_extra(ab)) < 0.000001,
		"扛了 60 / 自己 100 → 还没扛满一条命，0 分（挨打本身不是功劳）")
	ab.dmg_absorbed = 100.0
	_check(absf(main._absorb_extra(ab)) < 0.000001,
		"扛满自己一条命 → 还是 0 分（这条本来就该扛）")
	ab.dmg_absorbed = 200.0
	_check(absf(main._absorb_extra(ab) - 1.0) < 0.000001,
		"扛了 2 倍血量 → 多扛 1.0 条命（实 %.4f）" % main._absorb_extra(ab))
	ab.dmg_absorbed = 280.9
	_check(absf(main._absorb_extra(ab) - 1.809) < 0.0001,
		"扛了 2.809 倍 → 多扛 1.809 条命")
	# 死了减半：扛到没命了是被压垮，不是承压
	ab.alive = false
	_check(absf(main._absorb_extra(ab) - 0.9045) < 0.0001,
		"同样的抗伤，死了只算一半（%.4f）" % main._absorb_extra(ab))
	ab.alive = true

	# 抗伤权重必须比原来的低（用户：「不能想象中这样猖狂」）
	_check(main.RAT_W_ABSORB_RATIO < 0.40,
		"乱斗抗伤权重 %.2f < 原来的 0.40" % main.RAT_W_ABSORB_RATIO)
	# 老口径：扛满一条命（100 点）就给 0.00386×100 = 0.386
	# 新口径：要扛满两条命（多出 1 条）才给 0.35 —— 一头是总额变少，一头是门槛变高
	_check(main.R2_W_ABSORB_RATIO < 0.386,
		"小组抗伤比老口径更抠（多扛一条命 %.2f 分 < 原来的 0.386）" % main.R2_W_ABSORB_RATIO)
	ab = null

	# ═══════════════════════════════════════════════════════════
	#  三套公式：r₁ 单挑 / r₂ 小组 / r₃ 乱斗
	#  文档里这是三套【互不相同】的公式，用哪套看这一局是什么形态。
	#  之前只实现了 r₃，用户按 2 球单挑自己去算自然对不上 —— 这里是回归。
	#  前面那段 12 球混战验的是 r₃（因为 12 球不分队 → 乱斗）。
	# ═══════════════════════════════════════════════════════════
	print("\n【三套公式】")
	var keep_balls: Array = main.balls
	var keep_time: float = main.game_time

	var da = load("res://balls/steel_coil.gd").new()
	var db = load("res://balls/steel_coil.gd").new()
	da.world = main
	db.world = main
	main.balls = [da, db]
	_check(main._match_kind() == main.MATCH_DUEL, "两个球 → 走单挑 r₁")

	# 血量百分比极值（翻盘系数 B 的原料）。绝对值没法比，两球血量上限可能差很多
	da.max_hp = 100.0
	da.hp = 100.0
	da.alive = true
	db.max_hp = 100.0
	db.hp = 40.0
	db.alive = true
	da.pct_behind_max = 0.0
	da.pct_lead_max = 0.0
	db.pct_behind_max = 0.0
	db.pct_lead_max = 0.0
	main._update_hp_gap()
	# da 满血、db 剩四成 → da 领先 0.6，db 落后 0.6
	_check(absf(da.pct_lead_max - 0.6) < 0.001, "满血打残血 → 领先方 pct_lead_max = 0.60")
	_check(absf(db.pct_behind_max - 0.6) < 0.001, "满血打残血 → 落后方 pct_behind_max = 0.60")
	_check(absf(da.pct_behind_max) < 0.001, "领先的那一方 behind 保持 0")
	_check(absf(db.pct_lead_max) < 0.001, "落后的那一方 lead 保持 0")

	# r₁ 赢家定值：Time = 60/40 = 1.5
	# 抗伤先按自身最大血量封顶：min(150, 100) = 100
	# Base = .40×2.0 + .12×1.0 + .38×1.0 + .12×1.5 + .02×0.6 = 1.492
	# r₁   = 1.492 × B(1.0) × 1.05 × 1.65（标定）= 2.58489
	main.game_time = 40.0
	da.hp = 100.0
	da.dmg_dealt = 200.0
	da.dmg_absorbed = 150.0
	da.skill_cast = 10
	da.skill_hit = 6
	da.pct_behind_max = 0.0
	da.pct_lead_max = 0.0
	da.alive = true
	da.death_order = 0
	db.hp = 0.0
	db.alive = false
	db.death_order = 1
	# 用公式算而不是写死数字：R1_SCALE 一调这个值就动，写死只会每次都要改
	# Base = .40×2.0 + .12×0.5（扛了 150、自己 100 → 多扛半条命）+ .38×1.0 + .12×1.5 + .02×0.6
	var want_win: float = (0.40 * 2.0 + 0.12 * 0.5 + 0.38 * 1.0 + 0.12 * 1.5 + 0.02 * 0.6) 		* 1.0 * main.R1_WIN_MULT * main.R1_SCALE
	_check(absf(main._r1(da) - want_win) < 0.00001,
		"r₁ 赢家 = %.5f（实 %.5f）" % [want_win, main._r1(da)])

	# r₁ 输家定值：H_adj = 1 − 1.0 = 0
	# Base = .40×0.5 + .12×1.0 + .38×0 + .12×1.5 + .02×1.0 = 0.52
	# r₁   = 0.52 × 1.0 × 0.95 × 1.65 = 0.8151
	db.dmg_dealt = 50.0
	db.dmg_absorbed = 100.0
	db.skill_cast = 0
	db.skill_hit = 0
	db.pct_lead_max = 0.0
	# 输家扛了 100 = 正好一条命 → 多扛 0 条，抗伤项 0 分
	var want_lose: float = (0.40 * 0.5 + 0.12 * 0.0 + 0.38 * 0.0 + 0.12 * 1.5 + 0.02 * 1.0) 		* 1.0 * main.R1_LOSE_MULT * main.R1_SCALE
	_check(absf(main._r1(db) - want_lose) < 0.00001,
		"r₁ 输家 = %.5f（实 %.5f）" % [want_lose, main._r1(db)])

	# ★ 用户的验收标准：那种「赢得漂亮」的对局应该落在 1.3~1.4
	#   直接拿截图里的真实数据：圣剑球赢，伤害 93、抗伤 34.5、剩 45.5/80、
	#   56.2 秒、命中 18/45。这条别删，它锁的是用户亲口给的目标区间
	da.max_hp = 80.0
	da.hp = 45.5
	da.dmg_dealt = 93.0
	da.dmg_absorbed = 34.5
	da.skill_cast = 45
	da.skill_hit = 18
	da.alive = true
	da.death_order = 0
	da.pct_behind_max = 0.0
	da.pct_lead_max = 0.0
	db.alive = false
	main.game_time = 56.2
	var real_r: float = main._r1(da)
	_check(real_r >= 1.3 and real_r <= 1.4,
		"圣剑球那局落在 1.3~1.4（实 %.3f）" % real_r)

	# 同一局如果过程中曾落后 11.5%（截图反推的翻盘系数），也该落在区间内
	da.pct_behind_max = 0.115
	var real_r2: float = main._r1(da)
	_check(real_r2 >= 1.3 and real_r2 <= 1.4,
		"同一局带翻盘加成也落在 1.3~1.4（实 %.3f）" % real_r2)
	da.pct_behind_max = 0.0
	main.game_time = 40.0
	_check(absf(main._r1_hit(db) - 1.0) < 0.000001,
		"不统计命中率的球，Hit 项按满分 1.0 给")

	# 翻盘系数 B 的两个方向 + 无反转
	da.pct_behind_max = 0.4
	_check(absf(main._r1_b(da) - 1.1) < 0.000001, "翻盘获胜 B = 1 + 0.25×0.4 = 1.10")
	da.pct_behind_max = 0.0
	db.pct_lead_max = 0.2
	_check(absf(main._r1_b(db) - 0.95) < 0.000001, "领先被翻 B = 1 − 0.25×0.2 = 0.95")
	db.pct_lead_max = 0.0
	_check(absf(main._r1_b(da) - 1.0) < 0.000001, "没出现血线反转 B = 1.0")

	# Time 保底：不足 3 秒按 3 秒算（60 秒分水岭下，3 秒局封顶 Time = 20）
	main.game_time = 1.0
	var base_short: float = main._r1_base(da)
	main.game_time = 3.0
	var base_floor: float = main._r1_base(da)
	_check(absf(base_short - base_floor) < 0.000001, "对局不足 3 秒按 3 秒算（Time 保底）")

	# 60 秒分水岭：60 秒整 Time = 1.0，59 秒比 61 秒拿得多
	main.game_time = 59.0
	var t59: float = main._r1_base(da)
	main.game_time = 61.0
	var t61: float = main._r1_base(da)
	_check(t59 > t61, "60 秒内比 60 秒外拿得多（%.4f > %.4f）" % [t59, t61])

	# 60 秒分水岭【只属于单挑】：小组和乱斗都不许看时长。
	# 这条是防回归的——以后谁往 _r2 / _r3 里加时间项，这里立刻报错
	main.game_time = 10.0
	var squad_short: float = main._r2(da)
	var brawl_short: float = main._r3(da)
	main.game_time = 300.0
	var squad_long: float = main._r2(da)
	var brawl_long: float = main._r3(da)
	_check(absf(squad_short - squad_long) < 0.000001, "小组 r₂ 不受对局时长影响")
	_check(absf(brawl_short - brawl_long) < 0.000001, "乱斗 r₃ 不受对局时长影响")
	main.game_time = 40.0

	# ★★ 回归：胜者 Rating 必须高于败者 ★★
	#   用户实测抓到反了的那一局：龙卷球输、耄耋球赢，64.3 秒
	#   龙卷（输）：D=93.2 T=280.9（血 110，扛了 2.55 倍）剩 0/110 命中 17/32
	#   耄耋（赢）：D=113 T=99.6 剩 6.8/100 命中 58/80 人头 1
	#   旧公式下龙卷 1.820 > 耄耋 1.281，因为输家的 H_adj 算的是「1 − 敌方剩血%」
	#   而对手只剩 6.8 血 → 白拿 0.932。这条断言锁死这个回归，别删。
	da.max_hp = 110.0
	da.hp = 0.0
	da.dmg_dealt = 93.2
	da.dmg_absorbed = 280.9
	da.skill_cast = 32
	da.skill_hit = 17
	da.kills = 0
	da.alive = false
	da.death_order = 1
	da.pct_behind_max = 0.0
	da.pct_lead_max = 0.086
	db.max_hp = 100.0
	db.hp = 6.8
	db.dmg_dealt = 113.0
	db.dmg_absorbed = 99.6
	db.skill_cast = 80
	db.skill_hit = 58
	db.kills = 1
	db.alive = true
	db.death_order = 0
	db.pct_behind_max = 0.086
	db.pct_lead_max = 0.0
	main.game_time = 64.3
	var r_loser: float = main._r1(da)
	var r_winner: float = main._r1(db)
	_check(r_winner > r_loser,
		"胜者 Rating 高于败者（%.3f > %.3f）" % [r_winner, r_loser])
	main.game_time = 40.0

	# 限时局（time_limit > 0）到点双方都活着：按剩余血量百分比判胜负。
	# 正常局打不死不出结算，但限时这条路是通的，不能让它算出「两边都赢」
	da.alive = true
	db.alive = true
	da.hp = 80.0
	db.hp = 30.0
	_check(main._duel_won(da) and not main._duel_won(db), "限时双活到点：血多的算赢")
	# 输家的剩余血量项必须归零 —— 哪怕它还剩 30 血也不算
	_check(absf(main._r1_hp_adj(db)) < 0.000001,
		"输家的剩余血量项直接归零（还剩 30 血也不算）")
	_check(main._r1_hp_adj(da) > 0.7, "赢家照样按自身剩余血量% 算")
	db.alive = false
	da.hp = 100.0

	# ── 小组 r₂：所有球都进队、正好两队
	var dc = load("res://balls/steel_coil.gd").new()
	dc.world = main
	da.team = 1
	db.team = 1
	dc.team = 2
	main.balls = [da, db, dc]
	_check(main._match_kind() == main.MATCH_SQUAD, "全部进队且正好两队 → 走小组 r₂")

	# r₂ 定值：S = .7 + .3×.6 = .88
	# 伤害项 = 份额 = 占比 × 我方人数。对面只有 dc 一个（100 血），打 90 → 占比 0.90；
	# 我方是 da + db 两个人 → 份额 = 0.90 × 2 = 1.80（等于「做了自己那一份的 1.8 倍」）
	# 抗伤项换成「多扛的命数」：扛了 200、自己 100 → 1.0 条命
	# r₂ = (.025×2 + 1.0×1.80 + 0.35×1.0 + .3×.88) × R2_SCALE
	da.kills = 2
	da.dmg_dealt = 90.0
	da.dmg_absorbed = 200.0
	da.hp = 60.0
	da.max_hp = 100.0
	da.alive = true
	dc.max_hp = 100.0
	dc.hp = 100.0
	# 整体标定 R2_SCALE 也乘进去，用公式算免得每次调标定都要改数字
	var want_r2: float = (0.025 * 2.0 + 1.0 * 1.80 + 0.35 * 1.0 + 0.3 * 0.88) * main.R2_SCALE
	_check(absf(main._r2(da) - want_r2) < 0.00001,
		"r₂ = %.4f（实 %.4f）" % [want_r2, main._r2(da)])
	db.alive = false
	_check(absf(main._r2_surv(db) - 0.5) < 0.000001, "阵亡的生存分 S = 0.5")

	# ── 形态判定：数「一共几方」，正好两方就走小组 r₂
	#   2026-10-31 用户报「我明明上了队伍，为什么你用的是乱斗标准」之后改的口径。
	#   旧规则是「只要有球 team==0 就退回乱斗」，把「一队 + 散人」也判成了混战。
	#   散人现在整体算一方（散人之间虽然也互相打，但玩家眼里那就是「我们队 vs 他们」）。
	#   ⚠ 用户当时那套阵容就是这个组合：班尼 team=1 / 霰弹 team=1 / 钢卷 team=0
	#      —— 用真实的他遇到的那一局来当回归，别换成随便凑的三个球。
	da.team = 1
	db.team = 1
	dc.team = 0
	_check(main._match_kind() == main.MATCH_SQUAD, "一队 + 散人 → 两方对打，走小组 r₂")

	# 两队 + 散人 = 三方，这才是真混战
	da.team = 1
	db.team = 2
	dc.team = 0
	_check(main._match_kind() == main.MATCH_BRAWL, "两队 + 散人（三方）→ 乱斗 r₃")

	# 三个队 = 三方
	da.team = 1
	db.team = 2
	dc.team = 3
	_check(main._match_kind() == main.MATCH_BRAWL, "分成了三个队 → 乱斗 r₃")

	# 全都没进队 = 只有散人这一方，不是分队
	da.team = 0
	db.team = 0
	dc.team = 0
	_check(main._match_kind() == main.MATCH_BRAWL, "全都没进队 → 乱斗 r₃")

	# 全都挤在同一个队 = 只有一方，也退回乱斗
	da.team = 1
	db.team = 1
	dc.team = 1
	_check(main._match_kind() == main.MATCH_BRAWL, "全在同一队（一方）→ 乱斗 r₃")

	# 恢复现场
	main.balls = keep_balls
	main.game_time = keep_time
	da = null          # RefCounted，只能丢引用
	db = null
	dc = null

	# ═══════════════════════════════════════════════════════════
	#  霰弹球跨轮记账
	#  这里曾经偶发算出「命中 > 发射」：上一轮的弹丸还在天上飞，
	#  新一轮就开了，_volley_shots 被清零而 _hit_sids 还留着旧记录，
	#  两轮的分子分母混成一本账。现在两样都按喷号区间限定。
	# ═══════════════════════════════════════════════════════════
	print("\n【霰弹跨轮记账】")
	var sg = load("res://balls/shotgun.gd").new()
	sg.world = main
	sg.skill_cast = 0
	sg.skill_hit = 0
	# 第 1 轮：打了 3 喷，其中第 1、3 喷命中，弹丸还没落地
	sg._shot_id = 3
	sg._volley_from = 1
	sg._volley_open = true
	sg._hit_sids = {1: true, 3: true}
	sg._settle_volley()
	_check(sg.skill_cast == 3 and sg.skill_hit == 2,
		"第 1 轮就地结算 2/3（实 %d/%d）" % [sg.skill_hit, sg.skill_cast])

	# 第 2 轮紧接着开：只打 1 喷、命中 1 喷，不能沾第 1 轮的光
	sg._volley_open = true
	sg._volley_from = 4
	sg._shot_id = 4
	sg._hit_sids[4] = true
	sg._settle_volley()
	_check(sg.skill_cast == 4 and sg.skill_hit == 3,
		"第 2 轮只算自己的 1/1（累计 %d/%d）" % [sg.skill_hit, sg.skill_cast])

	# 一整轮一发没中 → 整轮作废，不进分母
	sg._volley_open = true
	sg._volley_from = 5
	sg._shot_id = 7
	sg._hit_sids.clear()
	sg._settle_volley()
	_check(sg.skill_cast == 4 and sg.skill_hit == 3, "0 命中的整轮不记进分母")
	_check(sg.skill_hit <= sg.skill_cast, "分子始终不超过分母")
	sg = null

	print("\n%s 共 %d 项不通过" % [_mark(fails == 0), fails])
	# 把测试用的临时存档删掉，别留在 user:// 里
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://_仿真_结算_roster.json"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://_仿真_结算_roster.bak.json"))
	quit()


func _collect_buttons(node: Node, out: Array) -> void:
	if node is Button:
		out.append(node)
	for c in node.get_children():
		_collect_buttons(c, out)
