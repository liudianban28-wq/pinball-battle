extends SceneTree

# 石头球「石块爆发」音效验收（2026-12-15）
#   godot --headless --path <项目> --script "res://_工具/验_石头音效.gd"
#
# ① 两个 key 都登记、文件都在、加载得出来（WAV，零预热）
# ② 小石块 stone_rock_boom ≈0.63s、本体 stone_burst ≈1.05s（一短一长，别同音）
# ③ 真走石头球 _burst() → 播的是 stone_burst（厚重）
# ④ 真走石头球 _blast() → 播的是 stone_rock_boom（清脆）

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
	main.save_path = "user://_验石头音效_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	await process_frame

	print("── ① 文件与登记 ──")
	for k in ["stone_burst", "stone_rock_boom"]:
		_ck("SFX_KEYS 有 %s" % k, main.SFX_KEYS.has(k), str(main.SFX_KEYS.get(k, "")))
		_ck("%s 文件在" % k, FileAccess.file_exists("res://audio/sfx/%s.wav" % k), "")

	var st = main._sfx_stream("stone_burst")
	var sd = main._sfx_stream("stone_rock_boom")
	_ck("两个都加载得出流", st != null and sd != null, "%s / %s" % [str(st), str(sd)])
	_ck("都是 AudioStreamWAV（零预热）", st is AudioStreamWAV and sd is AudioStreamWAV, "")
	_ck("两个不是同一个文件", st != sd and (st != null and sd != null and st.resource_path != sd.resource_path),
		"%s vs %s" % [st.resource_path if st != null else "-", sd.resource_path if sd != null else "-"])

	print("── ② 音频本身 ──")
	if sd != null:
		var dur: float = sd.get_length()
		_ck("小石块炸开 0.55~0.75s", dur > 0.55 and dur < 0.75, "%.3f s" % dur)
		# ⚠ 这个项目所有音效都是 compress/mode=2（QOA），Godot 4.8 里读出来
		#   format=3(FORMAT_QOA)。不是 16bit PCM 才是对的 —— 跟 sword_clash_a 一致
		var fmt: int = (sd as AudioStreamWAV).format
		_ck("编码是项目统一的 QOA（跟其它音效一致）",
			fmt == AudioStreamWAV.FORMAT_QOA, str(fmt))
		_ck("单声道 48k", (sd as AudioStreamWAV).stereo == false
			and (sd as AudioStreamWAV).mix_rate == 48000,
			"stereo=%s rate=%d" % [str((sd as AudioStreamWAV).stereo),
			(sd as AudioStreamWAV).mix_rate])
	if st != null:
		var dur2: float = st.get_length()
		_ck("本体甩石 1.00~1.15s（比小的长）", dur2 > 1.00 and dur2 < 1.15, "%.3f s" % dur2)

	print("── ③ 真走石头球 _burst() ──")
	var stone = load("res://balls/stone.gd").new()
	stone.world = main
	stone.alive = true
	stone.hp = 200.0
	stone.max_hp = 200.0
	stone.pos = main.ARENA.get_center()
	var foe = load("res://ball_base.gd").new()
	foe.world = main
	foe.alive = true
	foe.hp = 999.0
	foe.max_hp = 999.0
	main.balls = [stone, foe]
	main.start_battle()
	main.time_limit = 0.0

	# 清空池子里的播放状态，免得别的音混进来
	for p in main._sfx_pool:
		if is_instance_valid(p):
			p.stop()

	stone._burst()
	var playing := 0
	for p in main._sfx_pool:
		if is_instance_valid(p) and p.playing and p.stream == st:
			playing += 1
	_ck("_burst() 当帧在播 stone_burst", playing >= 1, "在播 %d 路" % playing)

	print("── ④ 真走石头球 _blast() ──")
	for p2 in main._sfx_pool:
		if is_instance_valid(p2):
			p2.stop()
	stone._blast(stone.pos + Vector2(60, 0))
	var playing2 := 0
	for p3 in main._sfx_pool:
		if is_instance_valid(p3) and p3.playing and p3.stream == sd:
			playing2 += 1
	_ck("_blast() 当帧在播 stone_rock_boom", playing2 >= 1, "在播 %d 路" % playing2)
	var wrong := 0
	for p4 in main._sfx_pool:
		if is_instance_valid(p4) and p4.playing and p4.stream == st:
			wrong += 1
	_ck("_blast() 没误播本体那声", wrong == 0, str(wrong))

	print("\n═══ 石头音效 %d/%d ═══" % [ok, ok + bad])
	main.stop_all_audio()
	quit(0 if bad == 0 else 1)
