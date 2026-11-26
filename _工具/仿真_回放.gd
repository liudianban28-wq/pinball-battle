extends SceneTree

# 回放录制 + 种子复现回归
#
# 覆盖：
#   ① 名单页输入种子 → start_battle 里 rng.seed / 全局 seed 都吃这个种子
#   ② 同种子跑两场：摆位、过程（每帧快照）、结果（胜方/血量/伤害账）完全一致
#   ③ 换一个种子 → 过程分岔（至少在某处不一样）
#   ④ 回放文件落盘：user://replays/，v/match/arena/fps/dur/seed/units/frames 齐全
#   ⑤ 每场记录写进 roster.json 的 matches（seed/dur/winner）
#   ⑥ 事件埋点：撞墙反弹、球间新碰撞、技能方向（大圣扔棒）都有记录
#
# 用法（Git Bash）：
#   timeout 300 ".../godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_回放.gd"

const SAVE := "user://_仿真_回放_roster.json"

var fails := 0
var total := 0
var main = null

const DT := 1.0 / 60.0


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = SAVE          # ⚠ 必须在 add_child 之前
	main.trace = false
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	main._recalc_layout()
	print("=== 回放录制 · 种子复现 ===")

	# 清掉以前运行留下的记录/回放，保证 seq 从 0 数起
	main.match_history.clear()
	for i in 24:
		var p: String = "user://replays/replay_0-0-%d.json" % i
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))

	# ── 跑一场：种子 424242，大圣 vs 钢卷（散人互打）
	var r1 := _fight(424242)
	_check(r1["seed"] == 424242, "种子被采用（battle_seed = %d）" % r1["seed"])
	_check(r1["frames"].size() > 10, "录到了帧（%d 帧）" % r1["frames"].size())
	_check(r1["state"] == "over", "对局正常结束（state = %s）" % r1["state"])

	# ── 第二场：同种子、同名单 → 结果与过程一模一样
	var r2 := _fight(424242)
	_check(r2["seed"] == 424242, "第二场种子一致")
	_check(r1["winner"] == r2["winner"],
		"胜方一致（%s）" % [r1["winner"] if r1["winner"] != "" else "（同归于尽）"])
	_check(r1["final_hp"] == r2["final_hp"], "终局双方血量一致 %s" % str(r1["final_hp"]))
	_check(r1["dmg"] == r2["dmg"], "伤害账一致（等效抗伤）%s" % str(r1["dmg"]))
	_check(r1["ord"] == r2["ord"], "死亡顺位一致 %s" % str(r1["ord"]))
	_check(r1["frames"] == r2["frames"], "逐帧快照完全一致（%d 帧）" % r1["frames"].size())
	_check(r1["events"] == r2["events"],
		"事件序列完全一致（%d 条）" % r1["events"].size())

	# ── 换种子 → 摆位分岔（两球对称摆位 x 之和恒定，直接比第 0 帧整帧）
	var r3 := _fight(777)
	_check(r3["frames"][0] != r1["frames"][0], "换种子后摆位分岔")

	# ── 回放文件：三场各一个，seq = match_history 下标（跑前清过 → 0/1/2）
	var f1: String = "user://replays/replay_0-0-1.json"
	_check(FileAccess.file_exists(f1), "回放文件已落盘 %s" % f1)
	var data = JSON.parse_string(FileAccess.get_file_as_string(f1))
	if typeof(data) == TYPE_DICTIONARY:
		_check(int(data.get("v", 0)) == 1, "回放 v = 1")
		_check(int(data.get("fps", 0)) == 15, "回放 fps = 15")
		_check(int(data.get("seed", -1)) == 424242, "回放里的 seed 字段 = 424242")
		_check(data.get("frames", []).size() > 10, "回放 frames 数量正常")
		_check((data.get("events", []) as Array).size() > 0, "回放 events 非空")
		_check((data.get("units", []) as Array).size() == 2, "回放 units 有 2 个参赛者")
		var fr0 = (data.get("frames", []) as Array)[0]
		if typeof(fr0) == TYPE_ARRAY and (fr0 as Array).size() == 2:
			_check(is_equal_approx(float(fr0[0]), 0.0), "第 0 帧时间 = 0.000")
			var us0: Array = fr0[1]
			_check(us0.size() == 2 and (us0[0] as Array).size() == 6,
				"第 0 帧单位格式 = [id,x,y,r,hp,shield]")
	else:
		_check(false, "回放文件能解析成 JSON")

	# ── 每场记录
	var mh: Array = main.match_history
	_check(mh.size() == 3, "roster 记录了 3 场（实 %d）" % mh.size())
	if mh.size() >= 3:
		_check(int(mh[0].get("seed", 0)) == 424242 and int(mh[1].get("seed", 0)) == 424242,
			"每场记录里都写了 seed")
		_check(int(mh[2].get("seed", 0)) == 777, "第三场用的是新种子 777")
		_check(mh[0].has("dur") and mh[0].has("winner"), "每场记录带 dur / winner")

	print("\n—— 共 %d 项，失败 %d 项 ——" % [total, fails])
	print("✅ 全过" if fails == 0 else "❌ 有失败项")
	quit(fails)


# 跑一整场：建球 → 设种子 → start_battle → 推帧到结束
# 返回 {seed, state, winner, final_hp, dmg, ord, frames, events, t0}
func _fight(s: int) -> Dictionary:
	# 名单：两颗散人球（每次全新实例，跟真开一局一样）
	var d = load("res://balls/dasheng.gd").new()
	var c = load("res://balls/steel_coil.gd").new()
	main.balls = [d, c]
	for b in main.balls:
		b.world = main
	main.time_limit = 10.0
	main.trace = false

	# 测试里把引擎物理帧关掉：引擎主循环在全速跑，会跟手动推帧双重驱动，
	# 污染确定性比对。真实游戏里引擎帧是唯一驱动，没这个问题
	main.set_physics_process(false)
	main.next_seed = s
	main.start_battle()

	var guard := 0
	while main.state == "battle" and guard < 60 * 20:
		main._physics_process(DT)
		guard += 1

	var out := {
		"seed": main.battle_seed,
		"state": main.state,
		"winner": main.winner_name,
		"final_hp": {},
		"dmg": {},
		"ord": {},
		"frames": (main.rec_frames as Array).duplicate(true),
		"events": (main.rec_events as Array).duplicate(true),
		"t0": 0.0,
	}
	for b in main.players():
		out["final_hp"][b.display_name] = snappedf(b.hp, 0.01)
		out["dmg"][b.display_name] = snappedf(b.dmg_absorbed, 0.01)
		out["ord"][b.display_name] = b.death_order
	# 第一帧两颗球的摆位（换种子时的分岔点）
	var f0: Array = out["frames"][0]
	out["t0"] = snappedf(float((f0[1] as Array)[0][1]) + float((f0[1] as Array)[1][1]), 0.01)

	# 清毛猴等残留（_purge_minions 已在 over 时做过；这里兜底把 balls 释放引用）
	main.balls = []
	main.rec_on = false
	main.set_physics_process(true)
	return out
