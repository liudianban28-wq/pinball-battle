extends SceneTree

# 参数页折叠组的观感验收（临时工具）。
#   godot --windowed --path <项目> --script "res://_工具/画参数页.gd"
# 出图：user://param_01_折叠.png / param_02_展开.png

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画参数_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://param_%s.png" % name)
	print("[参数页] %s 图=%s" % [name, str(img.get_size())])


# 在整棵控件树里找到写着「太阳舞」的那个折叠按钮
func _find_group(n: Node, key: String) -> Button:
	if n is Button and (n as Button).text.contains(key):
		return n
	for c in n.get_children():
		var r = _find_group(c, key)
		if r != null:
			return r
	return null


func _run() -> void:
	await process_frame
	root.size = Vector2i(1080, 1920)
	for _i in 6:
		await process_frame

	var b = load("res://balls/queen_of_light.gd").new()
	b.world = main
	b.pos = main.ARENA.get_center()
	b.alive = true
	b.hp = b.max_hp
	b.on_spawn()
	main.balls = [b]

	main._open_ball_params(0)
	for _i in 12:
		await process_frame
	await _shot("01_折叠")

	var btn: Button = _find_group(main, "太阳舞")
	if btn == null:
		print("❌ 没找到折叠按钮")
		quit(1)
		return
	print("[参数页] 折叠标题 = %s" % btn.text)
	btn.button_pressed = true
	btn.pressed.emit()
	for _i in 12:
		await process_frame
	await _shot("02_展开")
	print("[参数页] 展开后标题 = %s" % btn.text)
	quit()
