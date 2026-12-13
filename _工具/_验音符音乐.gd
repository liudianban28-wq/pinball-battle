extends SceneTree

# 音符球音乐检查（临时工具）：波在就一音一音往下唱，波清空了就断
#   godot --headless --path <项目> --script "res://_工具/_验音符音乐.gd"

const MUSIC := preload("res://balls/music.gd")
const STONE := preload("res://balls/stone.gd")

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_验音符音乐_roster.json"    # ⚠ add_child 之前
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
	a.wave_interval = 0.5
	a.wave_interval_step = 0.0
	a.wave_interval_min = 0.5
	a.wave_life = 30.0           # 波挂着不走，好观察音乐
	a.music_beat = 0.10          # 加快，几十帧就能看出有没有在推进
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

	# ① 有波时一直在唱
	for _i in 120:
		await process_frame
	var n1: int = a.song_i
	var w1: int = a.waves.size()
	_ok(w1 > 0, "波挂着（%d 道）" % w1)
	_ok(n1 >= 5, "波存在时音乐在推进：120 帧走了 %d 个音（间隔 0.10s）" % n1)

	# ② 波被清掉以后停
	a.interrupt_skill()
	a.wave_interval = 999.0
	a.wave_interval_min = 999.0
	a.cool_t = 999.0
	for _i in 60:
		await process_frame
	var n2: int = a.song_i
	_ok(a.waves.is_empty(), "波已经清空（%d 道）" % a.waves.size())
	_ok(n2 == 0, "波没了音乐停、索引归零：song_i = %d" % n2)

	# ③ 新波起来重新从头唱
	a.cool_t = 0.0
	for _i in 40:
		await process_frame
	_ok(a.waves.size() > 0 and a.song_i > 0,
		"新一波起来后又从头唱：song_i = %d，波 %d 道" % [a.song_i, a.waves.size()])

	# ④ 节奏脉冲自己在走（纯动画）
	_ok(a.pulses.size() > 0, "节奏脉冲一直在放：当前 %d 圈" % a.pulses.size())

	print("[音乐检查] 结束")
	quit()
