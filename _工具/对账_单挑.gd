extends SceneTree

# 临时对账脚本：拿用户当前的真实阵容跑一局，把 Rating 的每一项拆开打印出来。
# ⚠ 存档路径改成 user://_对账_out.json，绝不碰真正的 roster.json。
#   跑之前要先把 roster.json 复制成 _对账_out.json，否则读不到就走 build_match()。
# 用法：
#   cp "…/roster.json" "…/_对账_out.json"
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/对账_单挑.gd"

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_对账_out.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	main._recalc_layout()
	print("球数 = %d" % main.balls.size())
	print("阵容 = %s" % str(main.balls.map(func(b): return str(b.display_name))))
	print("形态 = %s" % main._match_kind_name())
	print("场地边长 = %.0f  限时 = %.1f" % [main.ARENA.size.x, main.time_limit])

	main.start_battle()
	# 最多推 120 秒，正常 2 球局远用不了这么久
	for _i in 7200:
		main._physics_process(1.0 / 60.0)
		if main.state != "battle":
			break

	print("\n对局时长 = %.2f 秒   状态 = %s" % [main.game_time, main.state])

	for b in main.balls:
		_dump(b)

	quit()


func _dump(b) -> void:
	print("\n──────── %s ────────" % str(b.display_name))
	print("  D（造成伤害）  = %.3f" % float(b.dmg_dealt))
	print("  T（等效抗伤）  = %.3f" % float(b.dmg_absorbed))
	print("  剩余血量       = %.1f / %.1f" % [float(b.hp), float(b.max_hp)])
	print("  H_adj          = %.4f" % main._r1_hp_adj(b))
	print("  Time           = %.4f   （%.0f ÷ max(%.2f, %.0f)）" % [
		main.R1_TIME_BASE / maxf(main.game_time, main.R1_TIME_FLOOR),
		main.R1_TIME_BASE, main.game_time, main.R1_TIME_FLOOR])
	print("  Hit            = %.4f   （%d / %d）" % [
		main._r1_hit(b), b.skill_hit, b.skill_cast])
	print("  B（翻盘系数）  = %.4f   （落后最多 %.3f，领先最多 %.3f）" % [
		main._r1_b(b), float(b.pct_behind_max), float(b.pct_lead_max)])
	print("  WinMult        = %.2f   （%s）" % [
		main.R1_WIN_MULT if main._duel_won(b) else main.R1_LOSE_MULT,
		"胜" if main._duel_won(b) else "负"])
	print("  Base = %.2f×%.4f + %.2f×%.4f + %.2f×%.4f + %.2f×%.4f + %.2f×%.4f" % [
		main.R1_W_DMG, main._dmg_norm(b),
		main.R1_W_ABSORB, main._absorb_extra(b),
		main.R1_W_HP, main._r1_hp_adj(b),
		main.R1_W_TIME, main.R1_TIME_BASE / maxf(main.game_time, main.R1_TIME_FLOOR),
		main.R1_W_HIT, main._r1_hit(b)])
	print("       （伤害项已归一化：%.1f ÷ 对手血池 %.1f = %.4f）" % [
		float(b.dmg_dealt), main._dmg_pool(b), main._dmg_norm(b)])
	print("       = %.6f" % main._r1_base(b))
	print("  r₁ = %.6f × %.6f × %.2f × %.2f（整体标定）= %.6f" % [
		main._r1_base(b), main._r1_b(b),
		main.R1_WIN_MULT if main._duel_won(b) else main.R1_LOSE_MULT,
		main.R1_SCALE, main._r1(b)])
	print("  结算页显示     = %.3f" % main._ball_rating(b))
