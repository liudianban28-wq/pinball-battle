extends SceneTree

# r₃ 方案试算：跑 N 局乱斗，把每局的【原始量】抓下来，再用不同口径重算排名。
# 目标（用户 2026-10-31 23:41 拍板）：
#   ① 中位排名的球 Rating ≈ 1.0（有波动正常）
#   ② 活到最后 / 贡献大的球应该排前面
#   ③ 不许撞 RAT_MAX=2.0 硬顶
# ⚠ 只算不改：游戏内的常量和公式一行都没动。
#
# 用法：
#   "...\godot.exe" --headless --path "D:\我的项目\弹球对战" --script "res://_工具/试算_r3方案.gd"

const COPY := "user://_诊断_r3_roster.json"
const ROUNDS := 6

var main = null


func _initialize() -> void:
	var src := FileAccess.open("user://roster.json", FileAccess.READ)
	if src != null:
		var txt := src.get_as_text()
		src.close()
		var dst := FileAccess.open(COPY, FileAccess.WRITE)
		dst.store_string(txt)
		dst.close()
	main = load("res://main.tscn").instantiate()
	main.save_path = COPY
	root.add_child(main)
	_run.call_deferred()


func _snap() -> Dictionary:
	var rows: Array = []
	var max_dps := 0.0
	var n: int = int(main.balls.size())
	for b in main.balls:
		max_dps = maxf(max_dps, float(b.dps_peak))
	var foe_cnt := maxi(n - 1, 1)
	for b in main.balls:
		var pool: float = main._dmg_pool(b)
		rows.append({
			"name": str(b.display_name),
			"ord": main._death_ord(b),
			"alive": bool(b.alive),
			"kills": int(b.kills),
			"dmg": float(b.dmg_dealt),
			"pool": pool,
			"avg_foe_hp": pool / float(foe_cnt),
			"extra": main._absorb_extra(b),
			"dps": float(b.dps_peak),
			"sup": main._r_support(b),
		})
	return {"rows": rows, "max_dps": maxf(max_dps, 0.001), "n": n}


# 顺位项：从「前 8 名一刀切 +0.05」改成【全程线性】，第 1 个死 = 0，活到最后 = span
func _f_ord2(o: int, n: int, span: float) -> float:
	return span * float(maxi(o - 1, 0)) / float(maxi(n - 1, 1))


# cfg = {dmg: "share"|"head"|"sqrt", dw, dbase(秒伤基准, <=0 表占全场最高),
#        sw, alive, span}
func _ratings(s: Dictionary, cfg: Dictionary) -> Array:
	var out: Array = []
	for r in s["rows"]:
		var dterm: float
		match str(cfg["dmg"]):
			"share":
				dterm = float(cfg["dw"]) * (float(r["dmg"]) / float(r["pool"]))
			"head":
				dterm = float(cfg["dw"]) * (float(r["dmg"]) / float(r["avg_foe_hp"]))
			_:
				# sqrt 压缩长尾：打空 2.5 个 → 1.58，打空 0.5 个 → 0.71，
				# 头尾差距从 5 倍压到 2.2 倍，既保留「谁打得更多」又不会一家爆表
				dterm = float(cfg["dw"]) * sqrt(float(r["dmg"]) / float(r["avg_foe_hp"]))
		var dbase: float = float(cfg["dbase"])
		var sbase: float = float(s["max_dps"]) if dbase <= 0.0 else dbase
		var v: float = 0.02 * float(r["kills"]) + dterm \
			+ 0.30 * float(r["extra"]) \
			+ float(cfg["sw"]) * (float(r["dps"]) / maxf(sbase, 0.001)) \
			+ _f_ord2(int(r["ord"]), int(s["n"]), float(cfg["span"])) \
			+ (float(cfg["alive"]) if bool(r["alive"]) else 0.0) \
			+ float(r["sup"])
		out.append({"name": r["name"], "v": clampf(v, 0.0, 2.0), "raw": v,
			"alive": bool(r["alive"])})
	out.sort_custom(func(a, b): return a["v"] > b["v"])
	return out


func _stats(cfg: Dictionary, snaps: Array) -> Dictionary:
	var med_sum := 0.0
	var rank_sum := 0.0
	var low_sum := 0.0
	var hi := 0.0
	var lo := 9.0
	var capped := 0
	for s in snaps:
		var rr := _ratings(s, cfg)
		var vals: Array = []
		var alive_rank := -1
		var low := 0
		for idx in rr.size():
			vals.append(float(rr[idx]["v"]))
			if bool(rr[idx]["alive"]) and alive_rank < 0:
				alive_rank = idx + 1
			if float(rr[idx]["raw"]) > 2.0:
				capped += 1
			if float(rr[idx]["v"]) < 0.5:
				low += 1
		vals.sort()
		var m: int = vals.size()
		med_sum += (float(vals[m / 2]) if m % 2 == 1
			else (float(vals[m / 2 - 1]) + float(vals[m / 2])) * 0.5)
		rank_sum += float(alive_rank)
		low_sum += float(low)
		hi = maxf(hi, float(rr[0]["v"]))
		lo = minf(lo, float(rr[rr.size() - 1]["v"]))
	return {"med": med_sum / float(ROUNDS), "rank": rank_sum / float(ROUNDS),
		"low": low_sum / float(ROUNDS), "hi": hi, "lo": lo, "capped": capped}


func _line(tag: String, st: Dictionary) -> String:
	return "%-34s %5.1f  %.3f  %5.1f  %.3f~%.3f  %d" % [
		tag, float(st["rank"]), float(st["med"]), float(st["low"]),
		float(st["lo"]), float(st["hi"]), int(st["capped"])]


const HEAD := "方案                               存活名次 中位分 <0.5球数 区间         撞顶"


func _run() -> void:
	await process_frame
	main._recalc_layout()

	var snaps: Array = []
	for r in ROUNDS:
		main.start_battle.call_deferred()
		for _i in 8:
			await process_frame
		var i := 0
		while main.state == "battle" and i < 60 * 600:
			main._physics_process(1.0 / 60.0)
			i += 1
		snaps.append(_snap())
	print("%d 局采集完成（球数 %d）" % [snaps.size(), int(snaps[0]["n"])])

	# ① 现状与两个「最小改动」
	print("\n══ 现状与最小改动 ══")
	print(HEAD)
	var base := [
		{"tag": "现状（伤害占血池/秒伤基准10）", "cfg": {"dmg": "share", "dw": 1.0,
			"dbase": 10.0, "sw": 0.20, "alive": 0.0, "span": 0.0}},
		{"tag": "  +顺位改线性 span0.26", "cfg": {"dmg": "share", "dw": 1.0,
			"dbase": 10.0, "sw": 0.20, "alive": 0.0, "span": 0.26}},
		{"tag": "  +再只把秒伤基准 10→40", "cfg": {"dmg": "share", "dw": 1.0,
			"dbase": 40.0, "sw": 0.20, "alive": 0.0, "span": 0.26}},
	]
	for e in base:
		print(_line(str(e["tag"]), _stats(e["cfg"], snaps)))

	# ② 网格扫参
	var grid: Array = []
	for dmode in ["head", "sqrt"]:
		for dw in [0.35, 0.40, 0.45, 0.50, 0.55, 0.60, 0.65, 0.70]:
			for dbase in [10.0, 20.0, 30.0, 40.0]:
				for sw in [0.14, 0.20]:
					for span in [0.16, 0.22, 0.28, 0.34, 0.40, 0.48]:
						for ab in [0.0, 0.10, 0.20]:
							var cfg := {"dmg": dmode, "dw": dw, "dbase": dbase,
								"sw": sw, "alive": ab, "span": span}
							grid.append({"cfg": cfg, "tag": "%s %.2f b%2.0f s%.2f k%.2f a%.2f" % [
								dmode, dw, dbase, sw, span, ab],
								"st": _stats(cfg, snaps)})
	# 排序：先踢撞顶 → 再看中位分离 1 的远近 → 再看存活名次
	grid.sort_custom(func(a, b):
		var ca: int = int(a["st"]["capped"])
		var cb: int = int(b["st"]["capped"])
		if (ca == 0) != (cb == 0):
			return ca == 0
		var da: float = absf(float(a["st"]["med"]) - 1.0)
		var db: float = absf(float(b["st"]["med"]) - 1.0)
		if absf(da - db) > 0.004:
			return da < db
		return float(a["st"]["rank"]) < float(b["st"]["rank"]))

	print("\n══ 网格扫参 Top18（伤害按『打空几个对手血条』算）══")
	print(HEAD)
	for i in mini(18, grid.size()):
		print(_line(str(grid[i]["tag"]), grid[i]["st"]))

	# ③ 手工候选对比（挑口径干净、各项都有来源的几组）
	var cand: Array = [
		{"tag": "A sqrt .60 b20 s.20 顺位.40 存0",
			"cfg": {"dmg": "sqrt", "dw": 0.60, "dbase": 20.0, "sw": 0.20,
				"span": 0.40, "alive": 0.0}},
		{"tag": "B sqrt .70 b20 s.20 顺位.40 存0",
			"cfg": {"dmg": "sqrt", "dw": 0.70, "dbase": 20.0, "sw": 0.20,
				"span": 0.40, "alive": 0.0}},
		{"tag": "C sqrt .60 b20 s.20 顺位.34 存.10",
			"cfg": {"dmg": "sqrt", "dw": 0.60, "dbase": 20.0, "sw": 0.20,
				"span": 0.34, "alive": 0.10}},
		{"tag": "D sqrt .60 b20 s.20 顺位.28 存.20",
			"cfg": {"dmg": "sqrt", "dw": 0.60, "dbase": 20.0, "sw": 0.20,
				"span": 0.28, "alive": 0.20}},
		{"tag": "E sqrt .65 b20 s.14 顺位.40 存.10",
			"cfg": {"dmg": "sqrt", "dw": 0.65, "dbase": 20.0, "sw": 0.14,
				"span": 0.40, "alive": 0.10}},
	]
	print("\n══ 手工候选对比（存活名次 = 幸存的球排第几，越小越好）══")
	print(HEAD)
	for e in cand:
		print(_line(str(e["tag"]), _stats(e["cfg"], snaps)))

	# ④ 逐局看「谁活下来、排第几」，判断是不是赢家真能进前列
	print("\n══ 逐局：幸存者 / 其名次 / 榜首 ══")
	for ci in cand.size():
		var cfg3: Dictionary = cand[ci]["cfg"]
		var txt := ""
		for s in snaps:
			var rr := _ratings(s, cfg3)
			var ar := -1
			var an := "-"
			var alive_n := 0
			for idx in rr.size():
				if bool(rr[idx]["alive"]):
					alive_n += 1
					if ar < 0:
						ar = idx + 1
						an = str(rr[idx]["name"])
			txt += " [%s#%d/%d存]" % [an, ar, alive_n]
		print("  %s %s" % [str(cand[ci]["tag"]), txt])

	# ⑤ 逐球明细（最后一局）
	print("\n══ 候选 A 逐球明细（最后一局）══")
	var last: Dictionary = snaps[snaps.size() - 1]
	for e in _ratings(last, cand[0]["cfg"]):
		print("  %-8s %.3f  %s" % [str(e["name"]), float(e["v"]),
			"存活" if bool(e["alive"]) else ""])

	quit()
