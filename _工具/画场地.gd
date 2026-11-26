extends SceneTree

# 场地外观验收（临时工具）：空场地，只看质感。
#   godot --windowed --path <项目> --script "res://_工具/画场地.gd"
# 出图：user://arena_01_空场.png（1200×1200）/ arena_02_竖屏空场.png（1080×1920）

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画场地_roster.json"
	root.add_child(main)
	_run.call_deferred()


func _shot(tag: String) -> void:
	# 只看场地：把名单 UI / 结算字全压掉，状态钉死在 battle
	if main.ui != null:
		main.ui.visible = false
	main.state = "battle"
	main.over_time = 0.0
	main.floats.clear()
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://arena_%s.png" % tag)
	print("[场地] %-10s 图=%s" % [tag, str(img.get_size())])


func _settle(n: int) -> void:
	for _i in n:
		await process_frame


func _run() -> void:
	await process_frame
	root.size = Vector2i(1200, 1200)
	await _settle(6)
	main._set_arena(820.0, false)
	main.start_battle.call_deferred()
	for _i in 200:
		await process_frame
		if main.state == "battle" and main.game_time > 0.3:
			break
	main.balls = []
	main.state = "battle"
	main.over_time = 0.0
	await _settle(4)
	await _shot("01_空场")

	root.size = Vector2i(1080, 1920)
	await _settle(6)
	main.balls = []
	main.state = "battle"
	main.over_time = 0.0
	await _settle(4)
	await _shot("02_竖屏空场")

	# 大场地：墙厚按比例放大，检查会不会撞到屏幕边
	root.size = Vector2i(1920, 1080)
	await _settle(6)
	main._set_arena(1400.0, true)
	main.start_battle.call_deferred()
	for _i in 60:
		await process_frame
	main.balls = []
	await _settle(4)
	await _shot("03_大场1400")

	# 小场地
	main._set_arena(560.0, false)
	main.start_battle.call_deferred()
	for _i in 60:
		await process_frame
	main.balls = []
	await _settle(4)
	await _shot("04_小场560")

	quit()
