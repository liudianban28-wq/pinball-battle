extends SceneTree

# 球库 / 图鉴分类折叠的观感验收（临时工具）。
#   godot --windowed --path <项目> --script "res://_工具/画分类.gd"
# 出图：user://cat_01_选球页.png / cat_02_展开精英.png / cat_03_图鉴.png

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画分类_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://cat_%s.png" % name)
	print("[分类] %s 图=%s" % [name, str(img.get_size())])


# 在整棵控件树里找写着某个类别名的折叠按钮
func _find_head(n: Node, key: String) -> Button:
	if n is Button and (n as Button).text.contains(key):
		return n
	for c in n.get_children():
		var r = _find_head(c, key)
		if r != null:
			return r
	return null


func _run() -> void:
	await process_frame
	root.size = Vector2i(1080, 1920)
	for _i in 6:
		await process_frame

	main._open_setup()
	for _i in 14:
		await process_frame
	await _shot("01_选球页")

	var elite: Button = _find_head(main, "精英球")
	var spec: Button = _find_head(main, "特种球")
	if elite == null or spec == null:
		print("❌ 没找到分类标题")
		quit(1)
		return
	print("[分类] 默认状态：特种球=%s / 精英球=%s" % [spec.text, elite.text])

	# 点开特种球看网格（默认两个都是折着的）
	spec.button_pressed = true
	spec.pressed.emit()
	for _i in 14:
		await process_frame
	await _shot("02_展开特种")

	main._open_codex()
	for _i in 14:
		await process_frame
	await _shot("03_图鉴")
	print("[分类] 图鉴里特种球=%s / 精英球=%s"
		% [_find_head(main, "特种球").text, _find_head(main, "精英球").text])
	quit()
