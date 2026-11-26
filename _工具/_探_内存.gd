extends SceneTree
# 内存实测：名单页 / 战斗中 各占多少引擎内存
#   godot --windowed --script res://_工具/_探_内存.gd

var _main: Node


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://main.tscn")
	for i in 30:
		await process_frame
	_main = current_scene
	await _report("名单页")

	# 加够 6 个球再开战，看混战时的峰值
	var pool := ["res://balls/steel_coil.gd", "res://balls/sword.gd",
			"res://balls/talulah.gd", "res://balls/fufu.gd",
			"res://balls/donghuang.gd", "res://balls/cosmos.gd"]
	var i := 0
	while _main.balls.size() < 6 and i < pool.size():
		_main._on_add_ball(load(pool[i]))
		i += 1
		for k in 8:
			await process_frame
	for k in 10:
		await process_frame
	_main.start_battle()
	for k in 60:
		await process_frame
	await _report("%d 球战斗中" % _main.balls.size())
	print("--- 完 ---")
	quit()


func _report(tag: String) -> void:
	var osr: float = OS.get_static_memory_usage() / 1048576.0
	var peak: float = OS.get_static_memory_peak_usage() / 1048576.0
	var vid: float = Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	print("[%s] 引擎内存 %.1f MB（峰值 %.1f） | 显存 %.1f MB" % [tag, osr, peak, vid])
