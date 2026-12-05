extends SceneTree

# 肉鸽模式四个视图出图
#   "...godot.exe" --windowed --path "D:\我的项目\弹球对战" --script "res://_工具/画肉鸽.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\rogue_*.png

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画肉鸽_roster.json"    # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	main.floats.clear()
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://rogue_%s.png" % name)
	print("[肉鸽] %s -> %s" % [name, str(img.get_size())])


func _run() -> void:
	await process_frame
	root.size = Vector2i(1080, 1920)
	for _i in 8:
		await process_frame

	main._open_rogue()
	for _i in 12:
		await process_frame
	await _shot("list")

	var r = main.rogue_page
	# ⚠ 不能写死 = 1：默认关卡是空的，脚本只建了 1 关（下标 0），
	#   写 1 就越界，_build_detail 会自己退回关卡墙 —— 结果 detail 那张拍到的是 list
	r.sel_level = maxi(r.data.levels.size() - 1, 0)
	r.view = "detail"
	r.refresh()
	for _i in 4:
		await process_frame
	await _shot("detail")

	r.view = "pwd"
	r.refresh()
	for _i in 4:
		await process_frame
	await _shot("pwd")

	r.view = "editor"
	r.edit_level = 2
	r.refresh()
	for _i in 4:
		await process_frame
	await _shot("editor")

	quit()
