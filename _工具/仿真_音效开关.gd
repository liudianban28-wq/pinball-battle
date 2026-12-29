extends SceneTree

# 曼巴球「胜利 / 战败音效」开关验收（2026-12-14 用户：有时候不想让他播）
#   godot --headless --path <项目> --script "res://_工具/仿真_音效开关.gd"
#
# ① 出厂默认两个都开着，钩子返回曲名
# ② 参数表里有这两项（bool，组=音效）
# ③ 关掉之后钩子返回空串
# ④ 真走胜利路径：关着不播、开着播 mamba_win
# ⑤ 真走阵亡路径：关着不播、开着播 mamba_death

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
	main.save_path = "user://_仿真_音效开关_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	await process_frame

	var mamba = load("res://balls/mamba.gd").new()
	mamba.world = main
	mamba.alive = true
	mamba.hp = mamba.max_hp
	mamba.team = 0
	var dummy = load("res://ball_base.gd").new()
	dummy.world = main
	dummy.alive = true
	dummy.hp = 99999.0
	dummy.max_hp = 99999.0
	dummy.team = 0
	main.balls = [mamba, dummy]

	# ═══ ① 默认 ═══
	print("── ① 出厂默认开着 ──")
	_ck("胜利音效默认开", mamba.win_music_on == true and mamba.win_music() == "mamba_win",
		str(mamba.win_music()))
	_ck("战败音效默认开",
		mamba.death_music_on == true and mamba.death_music() == "mamba_death",
		str(mamba.death_music()))

	# ═══ ② 参数表 ═══
	print("── ② 参数表里有这两项 ──")
	var keys := {}
	for def in mamba.param_defs():
		keys[str(def["key"])] = def
	_ck("有 win_music_on",
		keys.has("win_music_on") and str(keys["win_music_on"].get("type", "")) == "bool",
		str(keys.get("win_music_on", {}).get("label", "")))
	_ck("有 death_music_on",
		keys.has("death_music_on") and str(keys["death_music_on"].get("type", "")) == "bool",
		str(keys.get("death_music_on", {}).get("label", "")))
	_ck("两项都在「音效」组",
		str(keys.get("win_music_on", {}).get("group", "")) == "音效"
		and str(keys.get("death_music_on", {}).get("group", "")) == "音效", "")

	# ═══ ③ 关掉 ═══
	print("── ③ 关掉之后钩子返回空串 ──")
	mamba.win_music_on = false
	mamba.death_music_on = false
	_ck("胜利钩子变空", mamba.win_music() == "", "「%s」" % mamba.win_music())
	_ck("阵亡钩子变空", mamba.death_music() == "", "「%s」" % mamba.death_music())

	# ═══ ④ 胜利路径 ═══
	print("── ④ 真走 _play_win_music ──")
	main._music_key = ""
	main.winner_side = mamba
	main.winner_name = mamba.display_name
	mamba.win_music_on = false
	main._play_win_music()
	_ck("关着：一个音都不起", main._music_key == "", "「%s」" % main._music_key)

	mamba.win_music_on = true
	main._play_win_music()
	_ck("开着：起 mamba_win", main._music_key == "mamba_win", "「%s」" % main._music_key)

	# ═══ ⑤ 阵亡路径 ═══
	print("── ⑤ 真走阵亡路径 ──")
	main.stop_music()
	main._music_key = ""
	mamba.death_music_on = false
	mamba.hp = 1.0
	main.damage(mamba, 50.0, dummy)
	await process_frame
	_ck("关着：阵亡不响", main._music_key == "", "「%s」" % main._music_key)

	# ⚠ 死过一次的球不能原地复活再杀一遍（亡语/死亡标记还挂着）→ 换一颗新的
	main.stop_music()
	main._music_key = ""
	var mamba2 = load("res://balls/mamba.gd").new()
	mamba2.world = main
	mamba2.alive = true
	mamba2.team = 0
	mamba2.hp = 1.0
	main.balls = [mamba2, dummy]
	mamba2.death_music_on = true
	main.damage(mamba2, 50.0, dummy)
	await process_frame
	_ck("开着：阵亡响 mamba_death", main._music_key == "mamba_death", "「%s」" % main._music_key)

	# ═══ 收尾 ═══
	main.stop_all_audio()
	print("\n═══ 音效开关 %d/%d ═══" % [ok, ok + bad])
	quit(0 if bad == 0 else 1)
