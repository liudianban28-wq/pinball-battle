extends SceneTree

# 肉鸽战斗出图：造一关 → 开打 → 跑两秒 → 拍
#   "...godot.exe" --windowed --path "D:\我的项目\弹球对战" \
#       --script "res://_工具/画肉鸽战斗.gd"
# 出图：user://rogue_battle.png

var main = null
var win := Vector2i(1080, 1920)
var tag := "rogue_battle"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--size="):
			var p := a.split("=")[1].split("x")
			if p.size() == 2:
				win = Vector2i(int(p[0]), int(p[1]))
		elif a.begins_with("--tag="):
			tag = a.split("=")[1]
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画肉鸽战斗_roster.json"   # ⚠ add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	root.size = win
	for _i in 8:
		await process_frame

	main._open_rogue()
	await process_frame
	var rd = main.rogue_page.data
	rd.levels = []
	rd.player_path = "res://balls/sword.gd"
	rd.add_level()
	rd.levels[0]["arena"] = 900.0
	rd.levels[0]["enemies"] = []
	# 从 BALL_TYPES 里取，别手写路径（改过名的球会直接失效）
	for i in [1, 2, 3]:
		rd.add_enemy(0, main.BALL_TYPES[i].resource_path)

	main.start_rogue_battle(0)
	await process_frame

	# 操控现在是 WASD，出图脚本没法按住键 —— 直接把玩家球的速度掰向一个方向，
	# 没有按键时 _steer_player 会原样保留这个方向，截图上的箭头就能看见
	if main.rogue_player != null:
		main.rogue_player.vel = Vector2.RIGHT.rotated(-0.55) * main.rogue_player.travel_speed
	for _i in 110:
		await process_frame

	main.queue_redraw()
	await RenderingServer.frame_post_draw
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://%s.png" % tag)
	print("[肉鸽战斗] %s -> %s" % [tag, str(img.get_size())])
	quit()
