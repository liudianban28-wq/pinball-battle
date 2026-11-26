extends SceneTree

# 对账脚本：拿用户当前的真实阵容跑一局，先把「这一局判成了什么形态、为什么」
# 摆出来，再按那套公式把每一项拆开打印。
# 单挑那份拆解更细的在 对账_单挑.gd，这个脚本三套都能看。
#
# ⚠ 存档路径改成 user://_对账_out.json，绝不碰真正的 roster.json。
#   跑之前要先把 roster.json 复制成 _对账_out.json，否则读不到就走 build_match()。
# 用法：
#   cp "…/弹球对战/roster.json" "…/弹球对战/_对账_out.json"
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/对账_形态.gd"
#   跑完从 shell 删掉 _对账_out.json（quit() 之后 EXIT_TREE 还会再写一次，脚本内删不干净）

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_对账_out.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	main._recalc_layout()

	var n: int = main.balls.size()
	print("球数 = %d" % n)

	# ── 形态判定过程：把「数了几方」算给用户看
	var sides := {}
	var untagged := 0
	for b in main.balls:
		var t: int = int(b.team)
		print("  %-8s team=%d  hp=%.1f" % [str(b.display_name), t, float(b.max_hp)])
		if t == 0:
			untagged += 1
		else:
			sides[t] = true
	print("  进队的派系 = %s   散人 = %d 个" % [str(sides.keys()), untagged])
	if n <= 2:
		print("  → 球数 ≤ 2，直接算单挑")
	else:
		print("  → 一共 %d 方（%d 个队 + %s散人）%s" % [
			sides.size() + (1 if untagged > 0 else 0),
			sides.size(),
			"有" if untagged > 0 else "没有",
			"＝ 两方对打，走小组 r₂" if sides.size() + (1 if untagged > 0 else 0) == 2
				else "≠ 2，走乱斗 r₃"])
	print("形态 = %s" % main._match_kind_name())

	main.start_battle()
	# 最多推 180 秒（乱斗局比单挑长得多）
	for _i in 10800:
		main._physics_process(1.0 / 60.0)
		if main.state != "battle":
			break

	print("\n对局时长 = %.2f 秒   状态 = %s" % [main.game_time, main.state])

	for b in main.balls:
		_dump(b)

	quit()


func _dump(b) -> void:
	var kind: int = main._match_kind()
	print("\n──────── %s ────────" % str(b.display_name))
	print("  K（人头）= %d   D（伤害）= %.2f   T（等效抗伤）= %.2f" % [
		b.kills, float(b.dmg_dealt), float(b.dmg_absorbed)])
	print("  峰值秒伤 = %.2f   剩余血量 = %.1f / %.1f   顺位 = %s" % [
		float(b.dps_peak), float(b.hp), float(b.max_hp), main._ord_text(b)])
	if float(b.heal_done) > 0.0 or float(b.buff_dealt) > 0.0:
		print("  【辅助】治疗 %.2f   增伤多打出 %.2f   → 辅助分 +%.4f" % [
			float(b.heal_done), float(b.buff_dealt), main._r_support(b)])

	if kind == main.MATCH_DUEL:
		print("  H_adj = %.4f   Time = %.4f   Hit = %.4f   B = %.4f   %s" % [
			main._r1_hp_adj(b),
			main.R1_TIME_BASE / maxf(main.game_time, main.R1_TIME_FLOOR),
			main._r1_hit(b), main._r1_b(b),
			"赢" if main._duel_won(b) else "输"])
		print("  r₁ = Base %.4f × B %.4f × %.2f × %.2f = %.6f" % [
			main._r1_base(b), main._r1_b(b),
			main.R1_WIN_MULT if main._duel_won(b) else main.R1_LOSE_MULT,
			main.R1_SCALE, main._r1(b)])

	elif kind == main.MATCH_SQUAD:
		print("  S（生存分）= %.4f" % main._r2_surv(b))
		print("  对手血池 = %.0f   伤害占比 = %.2f%%   我方 %d 人 → 伤害份额 = %.4f 份" % [
			main._dmg_pool(b), main._dmg_norm(b) * 100.0,
			main._side_count(b), main._dmg_share(b)])
		print("  多扛的命数 = %.4f（抗伤 %.1f / 上限 %.1f）" % [
			main._absorb_extra(b), float(b.dmg_absorbed), float(b.max_hp)])
		print("  r₂ = %.3f×%d + %.3f×%.4f + %.2f×%.4f + %.2f×%.4f" % [
			main.R2_W_KILL, b.kills,
			main.R2_W_DMG_RATIO, main._dmg_share(b),
			main.R2_W_ABSORB_RATIO, main._absorb_extra(b),
			main.R2_W_SURV, main._r2_surv(b)])
		print("     = %.6f" % main._r2(b))

	else:
		print("  F_ord（顺位） = %.4f" % main._f_ord(b))
		print("  对手血池 = %.0f   伤害占比 = %.2f%%   我方 %d 人 → 伤害份额 = %.4f 份" % [
			main._dmg_pool(b), main._dmg_norm(b) * 100.0,
			main._side_count(b), main._dmg_share(b)])
		print("  折合打空对手血条 = %.4f 条 → √ 后 = %.4f" % [
			main._dmg_heads(b), sqrt(maxf(main._dmg_heads(b), 0.0))])
		print("  多扛的命数 = %.4f（抗伤 %.1f / 上限 %.1f）" % [
			main._absorb_extra(b), float(b.dmg_absorbed), float(b.max_hp)])
		print("  r₃ = %.2f×%d + %.2f×%.4f + %.2f×%.4f + %.2f×(%.2f/%.0f) + %.4f" % [
			main.RAT_W_KILL, b.kills,
			main.RAT_W_DMG_RATIO, sqrt(maxf(main._dmg_heads(b), 0.0)),
			main.RAT_W_ABSORB_RATIO, main._absorb_extra(b),
			main.RAT_W_DPS, float(b.dps_peak), main.RAT_DPS_BASE,
			main._f_ord(b)])
		print("     = %.6f" % main._r3(b))

	print("  结算页显示 = %.3f" % main._ball_rating(b))
