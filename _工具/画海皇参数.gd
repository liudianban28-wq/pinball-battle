extends SceneTree
# 海皇参数页验收：看分组折叠 + 钉住/吸血那几条是否好懂
#   godot --windowed --resolution 1080x1920 --path . --script res://_工具/画海皇参数.gd

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画海皇参数_roster.json"
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("res://_工具/_tmp/hh_%s.png" % name)
	print("[参数页] %s  %s" % [name, str(img.get_size())])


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

	var b = load("res://balls/trident.gd").new()
	b.world = main
	b.pos = main.ARENA.get_center()
	b.alive = true
	b.hp = b.max_hp
	b.on_spawn()
	main.balls = [b]

	main._open_ball_params(0)
	for _i in 14:
		await process_frame
	await _shot("01_全部折叠")
	print("[参数页] 折叠状态下的组标题：")
	for g in ["旋 · 近身", "掷 · 远程", "钉住 · 禁锢", "钉住 · 戟的血", "钉住 · 吸血", "戟 · 外形"]:
		var btn: Button = _find_group(main, g)
		print("   %s → %s" % [g, btn.text if btn != null else "❌ 没找到"])

	# 展开「钉住 · 吸血」看那三条
	var btn2: Button = _find_group(main, "钉住 · 吸血")
	if btn2 != null:
		btn2.button_pressed = true
		btn2.pressed.emit()
		for _i in 12:
			await process_frame
		await _shot("02_展开吸血")
	quit()
