extends SceneTree

# 音频收尾验收（2026-12-14 用户报「对局结束/中途取消后音乐音效停不下来」）
#   godot --headless --path <项目> --script "res://_工具/仿真_音频清理.gd"
#
# 验的是「声音真的停了」，不是「代码调了 stop」：
#   ① 循环警报 + 音符球曲目同时在响
#   ② 走 ESC 那条路（_open_setup，= 中途取消对局）
#   ③ main 底下不许剩任何一个还在 playing 的 AudioStreamPlayer
#   ④ 再来一遍走结算那条路（_show_result），战斗音要停、结算曲要留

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
	main.save_path = "user://_仿真_音频_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


# main 底下还在响的播放器（返回 "名字(db)" 列表）
func _alive() -> Array:
	var out: Array = []
	for c in main.get_children():
		if c is AudioStreamPlayer and (c as AudioStreamPlayer).playing:
			out.append("%s(%.1f)" % [c.name, (c as AudioStreamPlayer).volume_db])
	return out


func _run() -> void:
	await process_frame
	await process_frame

	print("── ① 造两个球：防空 + 音符 ──")
	var aa = load("res://balls/anti_air.gd").new()
	aa.world = main
	aa.pos = main.ARENA.get_center() + Vector2(-160, 0)
	aa.alive = true
	aa.hp = aa.max_hp
	aa.on_spawn()

	var mu = load("res://balls/music.gd").new()
	mu.world = main
	mu.pos = main.ARENA.get_center() + Vector2(160, 0)
	mu.alive = true
	mu.hp = mu.max_hp
	mu.on_spawn()
	main.balls = [aa, mu]
	await process_frame

	print("── ② 让循环警报 + 曲目同时在响 ──")
	main.play_sfx_named("aa_raid_alarm", "aa_raid_alarm", -4.0, 1.0, true)
	var tracks: Array = mu._scan_tracks()
	_ck("曲库里有曲子", tracks.size() > 0, str(tracks))
	if tracks.size() > 0:
		mu.music_file = str(tracks[0])
		mu._ensure_track()
		var tp = mu._track_get_player()
		tp.stream = mu._track_stream
		tp.play()
	await process_frame
	await process_frame

	var before: Array = _alive()
	_ck("此刻确实有声音在响", before.size() >= 1, str(before))
	_ck("循环警报在响", main._named_sfx.has("aa_raid_alarm")
		and (main._named_sfx["aa_raid_alarm"] as AudioStreamPlayer).playing)

	print("── ③ ESC 中途取消对局（_open_setup）──")
	main.state = "battle"
	main._open_setup()
	await process_frame
	await process_frame

	var after: Array = _alive()
	_ck("取消后 main 底下没有任何播放器在响", after.is_empty(), str(after))
	_ck("循环警报已停", main._named_sfx.has("aa_raid_alarm")
		and not (main._named_sfx["aa_raid_alarm"] as AudioStreamPlayer).playing)
	_ck("警报的 stream 已清（不会自己续上）",
		main._named_sfx["aa_raid_alarm"].stream == null)

	print("── ④ 结算页：战斗音停 / 结算曲留 ──")
	# 重新造声音，然后模拟结算
	main.play_sfx_named("aa_raid_alarm", "aa_raid_alarm", -4.0, 1.0, true)
	main.play_music("mamba_win")
	await process_frame
	_ck("结算曲先起来了", main._music_player != null and main._music_player.playing)
	main._show_result()
	await process_frame

	_ck("结算页里警报停了", not (main._named_sfx["aa_raid_alarm"] as AudioStreamPlayer).playing)
	_ck("结算页里获胜曲还在", main._music_player.playing)

	print("── ⑤ 回准备页：结算曲也得停 ──")
	main._open_setup()
	await process_frame
	await process_frame
	_ck("回准备页后全军静默", _alive().is_empty(), str(_alive()))
	_ck("_music_key 已清", main._music_key == "")

	print("\n【结果】通过 %d 条，失败 %d 条" % [ok, bad])
	quit(0 if bad == 0 else 1)
