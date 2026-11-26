extends SceneTree
# 性能分类采样：一局 4 球混战，每 1.2 秒换一个「关掉某类绘制」的配置，
# 看每类各占多少 draw call —— 定位「太卡顿」到底卡在哪儿。
#
#   godot --windowed --script res://_工具/_探_性能.gd 480 854

const PHASES := [
	["全开", 0],
	["关背景(BG)", 32],
	["关底层(UNDER)", 1],
	["关球体(BODY)", 2],
	["关特效(EXTRA)", 4],
	["关文字(TEXT)", 8],
	["关飘字(FLOAT)", 16],
	["全关", 63],
]
const SEG_SEC := 1.2

var _main: Node = null
var _sampling := false
var _done := false

var _phase := 0
var _seg_t := 0.0
var _seg_n := 0
var _seg_draw := 0.0
var _seg_prim := 0.0
var _seg_proc := 0.0
var _results: Array[String] = []


func _initialize() -> void:
	process_frame.connect(_on_frame)
	_run()


func _on_frame() -> void:
	if not _sampling or _done:
		return
	var dt: float = get_root().get_process_delta_time()
	_seg_t += dt
	_seg_n += 1
	_seg_draw += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	_seg_prim += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	_seg_proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0

	if _seg_t >= SEG_SEC:
		_results.append("  %-16s draw %6.0f   图元 %7.0f   process %5.2f ms" % [
			PHASES[_phase][0], _seg_draw / maxf(_seg_n, 1),
			_seg_prim / maxf(_seg_n, 1), _seg_proc / maxf(_seg_n, 1)])
		_phase += 1
		_seg_t = 0.0
		_seg_n = 0
		_seg_draw = 0.0
		_seg_prim = 0.0
		_seg_proc = 0.0
		if _phase >= PHASES.size():
			_report()
			return
		_main.dbg_mute = PHASES[_phase][1]
		_main.queue_redraw()


func _run() -> void:
	var w := 0
	var h := 0
	var args := OS.get_cmdline_args()
	if args.size() >= 2 and args[-1].is_valid_int() and args[-2].is_valid_int():
		w = int(args[-2])
		h = int(args[-1])

	change_scene_to_file("res://main.tscn")
	for i in 20:
		await process_frame
	_main = current_scene
	if w > 0 and h > 0:
		get_root().mode = Window.MODE_WINDOWED
		get_root().size = Vector2i(w, h)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	for i in 20:
		await process_frame

	var pool := ["res://balls/steel_coil.gd", "res://balls/sword.gd",
			"res://balls/talulah.gd", "res://balls/fufu.gd"]
	var i := 0
	while _main.balls.size() < 4 and i < pool.size():
		_main._on_add_ball(load(pool[i]))
		i += 1
		for k in 10:
			await process_frame
	for k in 10:
		await process_frame

	print("窗口 %s   上场 %d 球 %s" % [get_root().size, _main.balls.size(),
		str(_main.balls.map(func(b): return b.display_name))])
	_main.start_battle()
	for k in 20:
		await process_frame
	if _main.state != "battle":
		print("没进战斗，退出")
		quit()
		return
	_main.dbg_mute = PHASES[0][1]
	_sampling = true


func _report() -> void:
	_done = true
	_sampling = false
	_main.dbg_mute = 0
	print("")
	print("每段 %.1f 秒，段内均值：" % SEG_SEC)
	for r in _results:
		print(r)
	print("--- 完 ---")
	quit()
