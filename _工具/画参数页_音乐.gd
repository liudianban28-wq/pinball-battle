extends SceneTree

# 音符球「音乐盒」参数组验收（临时工具）。
#   godot --windowed --path <项目> --script "res://_工具/画参数页_音乐.gd"
# 出图：user://pm_01_折叠.png / pm_02_展开.png
#   展开后能看到：总音量（数字框）+ 曲目（◀ 第N首 名字 ▶）

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画参数_音乐_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(tag: String) -> void:
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://pm_%s.png" % tag)
	print("[音乐盒] %s 图=%s" % [tag, str(img.get_size())])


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

	var b = load("res://balls/music.gd").new()
	b.world = main
	b.pos = main.ARENA.get_center()
	b.alive = true
	b.hp = b.max_hp
	b.on_spawn()
	# 预设成新丢进来的那首，图上才能看到「2/2 真歌名」而不是内置项
	var opts: Array = b._track_options()
	if opts.size() > 1:
		b.music_file = str(opts[1]["value"])
	main.balls = [b]

	main._open_ball_params(0)
	for _i in 12:
		await process_frame
	await _shot("01_折叠")

	var btn: Button = _find_group(main, "音乐盒")
	if btn == null:
		print("❌ 没找到「音乐盒」折叠按钮")
		quit(1)
		return
	print("[音乐盒] 折叠标题 = %s" % btn.text)
	btn.button_pressed = true
	btn.pressed.emit()
	for _i in 12:
		await process_frame
	# 页面比窗口长得多，滚到音乐盒那一行再拍
	for _i in 3:
		for sb in main._scroll_boxes:
			sb.scroll_vertical = 100000
		await process_frame
	for _i in 10:
		await process_frame
	await _shot("02_展开")

	# 曲目表内容打出来核对（扫描结果 + 存档里那个名字在不在表里）
	print("[音乐盒] 曲目表 = %s" % str(b._track_options()))
	print("[音乐盒] 当前 music_file = 「%s」 音量 = %.0f" % [str(b.music_file), b.music_volume])
	quit()
