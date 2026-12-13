extends SceneTree

# 自定义曲目 + 断点逻辑检查（临时工具）
#   godot --windowed --path <项目> --script "res://_工具/_验自定义曲目.gd"
# 前提：user://音乐/试听.mp3 存在（ffmpeg 造一个 4 秒 440Hz 正弦就行）

const MUSIC := preload("res://balls/music.gd")
const STONE := preload("res://balls/stone.gd")

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_验自定义曲目_roster.json"    # ⚠ add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _ok(cond: bool, msg: String) -> void:
	print(("  ✅ " if cond else "  ❌ ") + msg)


func _run() -> void:
	await process_frame
	var a = MUSIC.new()
	a.team = 1
	a.max_hp = 9999.0
	a.hp = 9999.0
	a.music_file = "试听.mp3"
	a.wave_interval = 0.5
	a.wave_interval_step = 0.0
	a.wave_interval_min = 0.5
	a.wave_life = 30.0
	var s = STONE.new()
	s.team = 2
	s.max_hp = 9999.0
	s.hp = 9999.0
	s.travel_speed = 0.0
	main.balls = [a, s]
	main.start_battle()
	await process_frame

	var side: float = main.ARENA.size.x
	a.pos = Vector2(side * 0.35, side * 0.35)
	a.travel_speed = 0.0
	a.cool_t = 0.0
	s.pos = Vector2(side * 0.70, side * 0.70)

	# ① 加载
	var st = a._ensure_track()
	_ok(st != null, "曲子读进来了：%s" % ("null" if st == null else "%.2f 秒" % st.get_length()))
	_ok(st is AudioStreamMP3, "按后缀认成了 mp3 流")

	# ② 有波时在放
	for _i in 30:
		await process_frame
	var pl = a._track_player
	_ok(a.waves.size() > 0, "波挂着（%d 道）" % a.waves.size())
	_ok(pl != null and pl.playing, "波在 → 曲子正在放（playing=%s）" % str(pl.playing if pl != null else false))

	# ③ 波清空后过 GAP_GRACE 就停
	a.interrupt_skill()
	a.wave_interval = 999.0
	a.wave_interval_min = 999.0
	a.cool_t = 999.0
	for _i in 40:
		await process_frame
	_ok(a.waves.is_empty(), "波已经清空")
	_ok(pl != null and not pl.playing, "空档 → 曲子停了（playing=%s）" % str(pl.playing if pl != null else true))

	# ④ 新波起来 → 从头再放
	a.cool_t = 0.0
	a.wave_interval = 0.5
	a.wave_interval_min = 0.5
	for _i in 30:
		await process_frame
	_ok(a.waves.size() > 0 and pl != null and pl.playing,
		"新波起来 → 曲子又响了（波 %d 道，playing=%s）" % [a.waves.size(), str(pl.playing if pl != null else false)])

	# ⑤ 找不到文件时回落内置小星星，不崩
	a.music_file = "根本不存在.mp3"
	await process_frame
	_ok(a._ensure_track() == null, "点错文件名 → 返回 null（回落内置，不崩）")

	print("[自定义曲目] 结束")
	quit()
