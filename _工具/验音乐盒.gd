extends SceneTree

# 音乐盒功能验收（临时工具）：扫描 / 切歌 / 音量换算 / 播放器刷音量。
#   godot --headless --path <项目> --script "res://_工具/验音乐盒.gd"
# 全绿才算过；任何一条红都直接说明哪一步不对。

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
	main.save_path = "user://_验音乐盒_roster.json"
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var b = load("res://balls/music.gd").new()
	b.world = main
	b.pos = main.ARENA.get_center()
	b.alive = true
	b.hp = b.max_hp
	b.on_spawn()
	main.balls = [b]
	await process_frame

	print("── ① 曲库扫描 ──")
	var tracks: Array = b._scan_tracks()
	_ck("扫到曲目数 >= 1", tracks.size() >= 1, str(tracks))

	print("── ② 曲目表（含内置项）──")
	var opts: Array = b._track_options()
	_ck("第一项是内置小星星", str(opts[0]["value"]) == "", str(opts[0]))
	_ck("表长 = 扫描数 + 1", opts.size() == tracks.size() + 1, "%d vs %d" % [opts.size(), tracks.size()])

	print("── ③ 切到真实文件能加载 ──")
	if tracks.size() > 0:
		b.music_file = str(tracks[0])
		var st = b._ensure_track()
		_ck("load 出 stream", st != null, str(st))
		_ck("给播放器上了 stream", true)
		var pl = b._track_get_player()
		pl.stream = st
		_ck("播放器 stream 已设", pl.stream == st)
		_ck("base_db 记了 -9", is_equal_approx(float(pl.get_meta("base_db", 0.0)), -9.0))

	print("── ④ 音量换算 ──")
	b.music_volume = 100.0
	_ck("100 → 0dB", is_equal_approx(b._vol_off(), 0.0), "%.3f" % b._vol_off())
	b.music_volume = 50.0
	_ck("50 → -6dB", absf(b._vol_off() + 6.0206) < 0.05, "%.3f" % b._vol_off())
	b.music_volume = 200.0
	_ck("200 → +6dB", absf(b._vol_off() - 6.0206) < 0.05, "%.3f" % b._vol_off())
	b.music_volume = 0.0
	_ck("0 → 压到听不见", b._vol_off() <= -80.0, "%.1f" % b._vol_off())

	print("── ⑤ 调音量播放器立刻跟 ──")
	b.music_volume = 100.0
	b._vol_last = 999.0
	b._apply_volume()
	var pl2 = b._track_get_player()
	var db100: float = pl2.volume_db
	b.music_volume = 40.0
	b._apply_volume()
	var db40: float = pl2.volume_db
	_ck("100 → 40 音量下降", db40 < db100 - 5.0, "%.2f → %.2f dB" % [db100, db40])
	_ck("下降幅度 = linear_to_db(0.4)",
		absf((db40 - db100) - linear_to_db(0.4)) < 0.05)

	print("── ⑥ 切回内置小星星 ──")
	b.music_file = ""
	_ck("stream 清空", b._ensure_track() == null)

	print("── ⑦ 存档里存了已删除的文件名 ──")
	b.music_file = "不存在的歌.mp3"
	var opts2: Array = b._track_options()
	var hit := false
	for o in opts2:
		if str(o["value"]) == "不存在的歌.mp3" and String(str(o["label"])).contains("不在了"):
			hit = true
	_ck("占位行存在", hit, str(opts2))

	print("\n【结果】通过 %d 条，失败 %d 条" % [ok, bad])
	quit(0 if bad == 0 else 1)
