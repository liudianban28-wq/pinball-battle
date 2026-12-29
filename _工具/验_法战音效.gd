extends SceneTree

# 法战球「屏障斩 / 格挡火花 / 刺拳」三音效验收（2026-12-15）
#   godot --headless --path <项目> --script "res://_工具/验_法战音效.gd"
#
# ① 三个 key 都登记、文件都在、加载得出流、不是同一个文件
# ② 时长：slash 0.69s / parry 0.46s / punch 0.21s（刺拳最短，六连拳才不糊）
# ③ 真走 _do_barrier_swing() → 播 mage_slash
# ④ 真走 _flash_spark() → 播 mage_parry；闸门内的第二次不再叠响
# ⑤ 真走 _spawn_impact() → 播 mage_punch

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
	main.save_path = "user://_验法战音效_roster.json"
	root.add_child(main)
	_run.call_deferred()


func _playing(stream) -> int:
	var n := 0
	for p in main._sfx_pool:
		if is_instance_valid(p) and p.playing and p.stream == stream:
			n += 1
	return n


func _silence() -> void:
	for p in main._sfx_pool:
		if is_instance_valid(p):
			p.stop()


func _run() -> void:
	await process_frame
	await process_frame
	var keys := ["mage_slash", "mage_parry", "mage_punch",
		"mage_swing_a", "mage_swing_b", "mage_swing_c", "mage_swing_d"]

	print("── ① 文件与登记 ──")
	for k in keys:
		_ck("SFX_KEYS 有 %s" % k, main.SFX_KEYS.has(k), str(main.SFX_KEYS.get(k, "")))
		_ck("%s 文件在" % k, FileAccess.file_exists("res://audio/sfx/%s.wav" % k), "")

	var streams := []
	var all_ok := true
	for k in keys:
		var s = main._sfx_stream(k)
		streams.append(s)
		if s == null or not (s is AudioStreamWAV):
			all_ok = false
	_ck("三个都加载得出 AudioStreamWAV（零预热）", all_ok, str(streams))
	var paths := {}
	for s in streams:
		if s != null:
			paths[s.resource_path] = true
	_ck("七个不是同一个文件", paths.size() == 7, str(paths.size()))

	print("── ② 音频本身 ──")
	var want := {"mage_slash": Vector2(0.22, 0.32), "mage_parry": Vector2(0.35, 0.55),
		"mage_punch": Vector2(0.12, 0.20),
		"mage_swing_a": Vector2(0.20, 0.30), "mage_swing_b": Vector2(0.20, 0.30),
		"mage_swing_c": Vector2(0.24, 0.34), "mage_swing_d": Vector2(0.32, 0.46)}
	for i in keys.size():
		var s2 = streams[i]
		if s2 == null:
			continue
		var dur: float = s2.get_length()
		var rg: Vector2 = want[keys[i]]
		_ck("%s 时长 %.2f~%.2f s" % [keys[i], rg.x, rg.y], dur > rg.x and dur < rg.y, "%.3f s" % dur)
		_ck("%s 单声道 48k" % keys[i], (s2 as AudioStreamWAV).stereo == false
			and (s2 as AudioStreamWAV).mix_rate == 48000, "")
		_ck("%s 是项目统一的 QOA" % keys[i], (s2 as AudioStreamWAV).format == AudioStreamWAV.FORMAT_QOA,
			str((s2 as AudioStreamWAV).format))

	var mage = load("res://balls/mage_knight.gd").new()
	mage.world = main
	mage.alive = true
	mage.hp = 300.0
	mage.max_hp = 300.0
	var foe = load("res://ball_base.gd").new()
	foe.world = main
	foe.alive = true
	foe.hp = 99999.0
	foe.max_hp = 99999.0
	foe.contact_damage = 0.0
	main.balls = [mage, foe]
	main.start_battle()
	main.time_limit = 0.0
	mage.pos = main.ARENA.get_center()
	foe.pos = mage.pos + Vector2(150, 0)

	print("── ③ 屏障斩 ──")
	_silence()
	mage._do_barrier_swing(0.0)
	_ck("_do_barrier_swing() 当帧在播 mage_slash", _playing(streams[0]) >= 1,
		"在播 %d 路" % _playing(streams[0]))

	print("── ④ 格挡火花（走闸门） ──")
	_silence()
	mage.spark_gate = 0.0
	mage._flash_spark(mage.pos + Vector2(80, 0))
	_ck("_flash_spark() 当帧在播 mage_parry", _playing(streams[1]) >= 1,
		"在播 %d 路" % _playing(streams[1]))
	var before := _playing(streams[1])
	mage._flash_spark(mage.pos + Vector2(80, 10))
	_ck("闸门还没开 → 第二发不叠响", _playing(streams[1]) == before, "%d → %d" % [before, _playing(streams[1])])

	print("── ⑤ 刺拳命中 ──")
	_silence()
	mage._spawn_impact(foe.pos, 0.0)
	_ck("_spawn_impact() 当帧在播 mage_punch", _playing(streams[2]) >= 1,
		"在播 %d 路" % _playing(streams[2]))

	print("── ⑥ 出拳就响 & 音效长度对齐特效 ──")
	var sc = load("res://balls/mage_knight.gd")
	var cmap: Dictionary = sc.get_script_constant_map()
	var moves: Array = cmap["MOVES"]
	var swing_keys: Array = cmap["SWING_KEYS"]
	var punch_dur: float = main._sfx_stream("mage_punch").get_length()
	var rem_min := 99.0
	for mi in moves.size():
		var m: Dictionary = moves[mi]
		var life: float = mage.strike_life(m)
		var s_swing = main._sfx_stream(swing_keys[mi])
		var dw: float = s_swing.get_length()
		_ck("第%d招挥拳声 %.3f ≤ 特效寿命 %.3f" % [mi, dw, life], dw <= life + 0.005, "")
		rem_min = minf(rem_min, life - mage.strike_impact_time(m))
	_ck("命中声 %.3f ≤ 命中后特效余量 %.3f" % [punch_dur, rem_min], punch_dur <= rem_min + 0.02, "")

	# 真出拳：连打 12 拳（随机挑招、不连着重样），四种挥拳声都得响过
	var seen := {}
	for i in 12:
		_silence()
		mage.punching = 1
		mage._throw_strike()
		for k in swing_keys:
			if _playing(main._sfx_stream(k)) >= 1:
				seen[k] = true
	_ck("连出 12 拳 → 四种挥拳声都真响过", seen.size() == 4, str(seen.keys()))

	# ⑦ 倍速条（2026-12-15 18:15 用户：给一个倍速条自己感受）
	var has_knob := false
	for pd in mage.param_defs():
		if str(pd.get("key", "")) == "sfx_speed":
			has_knob = true
	_ck("参数页有 sfx_speed 音效倍速条", has_knob, "默认 %.2f" % mage.sfx_speed)
	var pitches := []
	for want_sp in [0.5, 1.0]:
		_silence()
		mage.sfx_speed = want_sp
		mage.punching = 1
		mage._throw_strike()
		var pv := -1.0
		for p in main._sfx_pool:
			if is_instance_valid(p) and p.playing:
				for k in swing_keys:
					if p.stream == main._sfx_stream(k):
						pv = p.pitch_scale
		pitches.append(pv)
	_ck("倍速 0.5 → 音高落进 0.42~0.58", pitches[0] > 0.42 and pitches[0] < 0.58, "%.3f" % pitches[0])
	_ck("倍速 1.0 → 音高落进 0.90~1.12", pitches[1] > 0.90 and pitches[1] < 1.12, "%.3f" % pitches[1])
	mage.sfx_speed = 0.85

	print("\n═══ 法战音效 %d/%d ═══" % [ok, ok + bad])
	main.stop_all_audio()
	quit(0 if bad == 0 else 1)
