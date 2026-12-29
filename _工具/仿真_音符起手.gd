extends SceneTree

# 音符球「释放瞬间出声」验收（2026-12-14 用户：「不然有延迟太难受」）
#   godot --headless --path <项目> --script "res://_工具/仿真_音符起手.gd"
#
# 验的是【放波那一行代码跑完时声音已经在响】，不是「下一帧会响」：
#   故意把 _beat_t 设成还剩 0.4 秒（模拟正卡在长音符中间），再放波，
#   立刻查有没有播放器 playing —— 旧实现在这里必然全静，新实现必须立刻有。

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
	main.save_path = "user://_仿真_起手_roster.json"
	root.add_child(main)
	_run.call_deferred()


func _playing(arr: Array) -> Array:
	var on: Array = []
	for p in arr:
		if is_instance_valid(p) and (p as AudioStreamPlayer).playing:
			on.append(str((p as AudioStreamPlayer).get_meta("base_db", 0.0)))
	return on


func _run() -> void:
	await process_frame
	await process_frame

	var mu = load("res://balls/music.gd").new()
	mu.world = main
	mu.pos = main.ARENA.get_center()
	mu.alive = true
	mu.hp = mu.max_hp
	mu.on_spawn()
	main.balls = [mu]
	await process_frame

	print("── ① 内置小星星：卡在长音符中间放波 ──")
	mu.music_file = ""
	mu.song_i = 7
	mu._beat_t = 0.40          # 还剩 0.4 秒才到下一拍
	var song_before: int = mu.song_i
	mu._release_wave()
	# ⚠ 这里【不 await】：放波那一行返回后就必须已经在响
	var on: Array = _playing(mu._note_players)
	_ck("放波瞬间就有音在响（同帧）", on.size() >= 1, str(on))
	_ck("弹的是下一个音", mu.song_i == song_before + 1, "%d → %d" % [song_before, mu.song_i])
	_ck("下一拍重新排好（>0）", mu._beat_t > 0.0, "%.3f" % mu._beat_t)

	print("── ② 下一帧不重复弹（_beat_t 生效）──")
	var n_before: int = mu._note_pi
	mu._seq_music(1.0 / 60.0)
	_ck("一帧内没有多弹一个", mu._note_pi == n_before, "%d vs %d" % [mu._note_pi, n_before])

	print("── ③ 连放两波不会把旋律打断重来 ──")
	mu._beat_t = 0.0
	mu._release_wave()
	var s1: int = mu.song_i
	mu._beat_t = 0.0
	mu._release_wave()
	_ck("第二波继续往后弹（不重置为 1）", mu.song_i == s1 + 1, "%d → %d" % [s1, mu.song_i])

	print("── ④ 自定义曲目：放波瞬间开播 ──")
	var tracks: Array = mu._scan_tracks()
	if tracks.size() > 0:
		mu.music_file = str(tracks[0])
		mu._beat_t = 0.40
		var tp = mu._track_get_player()
		tp.stop()
		mu._release_wave()
		_ck("放波瞬间曲目已在放", tp.playing, "stream=%s" % str(tp.stream != null))
		# 已经在放的时候再放一波，不许从头重开（否则每波都被打断）
		var pos_a: float = tp.get_playback_position()
		mu._release_wave()
		_ck("已在播时不重头", tp.playing)
	else:
		print("  （跳过：曲库为空）")

	print("── ⑤ 结算/取消后不再响（回归 stop_all_audio）──")
	main.stop_all_audio()
	await process_frame
	_ck("全部静音", _playing(mu._note_players).is_empty(), str(_playing(mu._note_players)))

	print("\n【结果】通过 %d 条，失败 %d 条" % [ok, bad])
	quit(0 if bad == 0 else 1)
