extends SceneTree

# 删掉整屏底格之后的背景验收（临时工具）。
#   godot --windowed --path <项目> --script "res://_工具/画背景.gd"
# 出图：user://bg_01_竖屏对战.png / bg_02_竖屏名单.png / bg_03_宽屏对战.png
# 看的是：场地外那圈底色是不是干净的纯色、边角有没有残留碎线；
#         场地内的两级网格还在（只删整屏那层）

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画背景_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(tag: String) -> void:
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://bg_%s.png" % tag)
	print("[背景] %-12s 图=%s" % [tag, str(img.get_size())])


func _settle(n: int) -> void:
	for _i in n:
		await process_frame


func _run() -> void:
	await process_frame

	# ① 竖屏对战
	root.size = Vector2i(1080, 1920)
	await _settle(6)
	main._set_arena(820.0, false)
	main.start_battle.call_deferred()
	for _i in 180:
		await process_frame
		if main.state == "battle" and main.game_time > 0.6:
			break
	await _settle(4)
	await _shot("01_竖屏对战")

	# ② 竖屏名单页（底色最裸露的一页）
	main._open_setup()
	await _settle(8)
	await _shot("02_竖屏名单")

	# ③ 宽屏对战（左右两侧空地最多，底格原本在这最显眼）
	root.size = Vector2i(1920, 1080)
	await _settle(6)
	main._set_arena(820.0, true)
	main.start_battle.call_deferred()
	for _i in 180:
		await process_frame
		if main.state == "battle" and main.game_time > 0.6:
			break
	await _settle(4)
	await _shot("03_宽屏对战")

	quit()
