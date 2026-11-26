extends SceneTree

# r₃ 诊断 v2：连跑 N 局乱斗，统计每项对总分的实际贡献占比，
# 并检查「活到最后的那个排第几」—— 用来判断 r₃ 到底是谁在主导。
#
# ⚠ 只读用户的真存档：先复制成副本再让 main 从副本加载，原件一个字节不碰。
#
# 用法（Git Bash）：
#   "...\godot.exe" --headless --path "D:\我的项目\弹球对战" --script "res://_工具/诊断_r3.gd"

const COPY := "user://_诊断_r3_roster.json"
const ROUNDS := 6

var main = null


func _initialize() -> void:
	# ⚠ 只读用户的真存档：原件一个字节不碰，复制成副本再让 main 从副本加载。
	#
	# ⚠⚠ 但【不能照抄副本里的 balls】—— 用户会随手把上场名单改成 2v2 / 4 球，
	#   那时跑的是 r₂，根本不是要验的 r₃。所以这里自己搭一个乱斗阵容：
	#   把他 templates 里【14 种球全上】、全部设成散人（team=0）→ 必走 r₃。
	#   用的还是他自己调过的数值，不是默认值。
	var src := FileAccess.open("user://roster.json", FileAccess.READ)
	var all: Dictionary = {}
	if src != null:
		all = JSON.parse_string(src.get_as_text())
		src.close()
	if typeof(all) != TYPE_DICTIONARY:
		print("⚠ 读不到 roster.json，改用默认名单")
	else:
		var tpl: Dictionary = all.get("templates", {})
		var lineup: Array = []
		for t in tpl.keys():
			var p: Dictionary = (tpl[t] as Dictionary).duplicate(true)
			p["team"] = 0
			lineup.append({"type": str(t), "params": p})
		all["balls"] = lineup
		all["time_limit"] = 0.0
		var dst := FileAccess.open(COPY, FileAccess.WRITE)
		dst.store_string(JSON.stringify(all))
		dst.close()
		print("乱斗阵容：%d 种球全上，全部散人" % lineup.size())
	main = load("res://main.tscn").instantiate()
	main.save_path = COPY
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	main._recalc_layout()

	var sum_k := 0.0
	var sum_d := 0.0
	var sum_a := 0.0
	var sum_s := 0.0
	var sum_o := 0.0
	var sum_all := 0.0
	var winner_rank_all := 0.0
	var med_all := 0.0
	var hi_all := 0.0
	var lo_all := 99.0
	var low_all := 0.0
	var cap_all := 0

	for r in ROUNDS:
		main.start_battle.call_deferred()
		for _i in 8:
			await process_frame
		var cap := 60 * 600
		var i := 0
		while main.state == "battle" and i < cap:
			main._physics_process(1.0 / 60.0)
			i += 1

		var arr: Array = main.balls.duplicate()
		arr.sort_custom(func(a, b): return main._r3(a) > main._r3(b))

		# 找出「活到最后的那个」在 Rating 榜上排第几
		var win_rank := -1
		for idx in arr.size():
			if arr[idx].alive:
				win_rank = idx + 1
				break
		winner_rank_all += float(win_rank)

		print("\n===== 第 %d 局   %.1f 秒   存活者名次=%d/%d =====" % [
			r + 1, main.game_time, win_rank, arr.size()])
		print("名次 球      顺位 存活 伤害项 抗伤项 秒伤项 K项  顺位项 → 总分")
		for idx in arr.size():
			var b = arr[idx]
			var td: float = main.RAT_W_DMG_RATIO * sqrt(maxf(main._dmg_heads(b), 0.0))
			var ta: float = main.RAT_W_ABSORB_RATIO * main._absorb_extra(b)
			var ts: float = main.RAT_W_DPS * (float(b.dps_peak) / main.RAT_DPS_BASE)
			var tk: float = main.RAT_W_KILL * float(b.kills)
			var to: float = main._f_ord(b)
			var tot: float = td + ta + ts + tk + to
			sum_d += td
			sum_a += ta
			sum_s += ts
			sum_k += tk
			sum_o += to
			sum_all += tot
			print("%2d  %-6s %3d  %s  %.3f  %.3f  %.3f  %.3f  %.3f → %.3f" % [
				idx + 1, str(b.display_name), main._death_ord(b),
				"是" if b.alive else "  ",
				td, ta, ts, tk, to, tot])

		# 分布统计：中位分 / 上下限 / 低于 0.5 的有几个 / 撞顶
		var vals: Array = []
		var low := 0
		for b in arr:
			var v: float = main._r3(b)
			vals.append(v)
			if v < 0.5:
				low += 1
			if v >= main.RAT_MAX - 0.0001:
				cap_all += 1
			hi_all = maxf(hi_all, v)
			lo_all = minf(lo_all, v)
		vals.sort()
		var m: int = vals.size()
		med_all += (float(vals[m / 2]) if m % 2 == 1
			else (float(vals[m / 2 - 1]) + float(vals[m / 2])) * 0.5)
		low_all += float(low)

	print("\n\n══════ %d 局汇总：各分项占总分的比例 ══════" % ROUNDS)
	var denom: float = maxf(sum_all, 0.001)
	print("伤害项 %.1f%%   抗伤项 %.1f%%   秒伤项 %.1f%%   击杀项 %.1f%%   顺位项 %.1f%%" % [
		sum_d / denom * 100.0, sum_a / denom * 100.0, sum_s / denom * 100.0,
		sum_k / denom * 100.0, sum_o / denom * 100.0])
	print("存活者平均名次：%.1f / %d" % [winner_rank_all / float(ROUNDS), main.balls.size()])
	print("中位分 %.3f   区间 %.3f~%.3f   低于0.5的球平均 %.1f 个   撞顶 %d" % [
		med_all / float(ROUNDS), lo_all, hi_all,
		low_all / float(ROUNDS), cap_all])
	quit()
