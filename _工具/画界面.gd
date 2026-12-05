extends SceneTree

# 抓全套界面图，给 UI 重做当底稿
#   "...godot.exe" --windowed --path "D:\我的项目\弹球对战" --script "res://_工具/画界面.gd"
# 出图：user://ui_*.png

var main = null
var tag := "tall"
var win := Vector2i(1080, 1920)
var open_all := false
var only := ""


func _initialize() -> void:
	# --size=1920x1080 --tag=wide [--open] [--only=setup]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--size="):
			var parts := a.split("=")[1].split("x")
			if parts.size() == 2:
				win = Vector2i(int(parts[0]), int(parts[1]))
		elif a.begins_with("--tag="):
			tag = a.split("=")[1]
		elif a == "--open":
			open_all = true       # 球库两个分类全展开（要看球库格子上的标记就靠它）
		elif a.begins_with("--only="):
			only = a.split("=")[1]
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画界面_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://ui_%s_%s.png" % [tag, name])
	print("[界面] %s_%s -> %s" % [tag, name, str(img.get_size())])


func _run() -> void:
	await process_frame
	root.size = win
	for _i in 8:
		await process_frame

	# 名单页需要真球；用 25 种球里的前 4 颗，两队各两颗
	main.balls = main.build_match()
	var keep: Array = []
	for i in 4:
		keep.append(main.balls[i])
	main.balls = keep
	main.balls[0].team = 1
	main.balls[1].team = 1
	main.balls[2].team = 2
	main.balls[3].team = 2

	if open_all:
		main._ball_group_open[main.BALL_GROUP_SPECIAL] = true
		main._ball_group_open[main.BALL_GROUP_ELITE] = true

	main._open_setup()
	for _i in 8:
		await process_frame
	if only == "" or only == "setup":
		await _shot("setup")
	if only != "":
		quit()
		return

	main._open_ball_params(0)
	for _i in 8:
		await process_frame
	await _shot("params")

	main._open_codex()
	for _i in 10:
		await process_frame
	await _shot("codex")

	# 战斗：跑两秒多，等球散开、技能放出来
	main._open_setup()
	for _i in 4:
		await process_frame
	main.start_battle()
	for _i in 170:
		await process_frame
	await _shot("battle")

	quit()
