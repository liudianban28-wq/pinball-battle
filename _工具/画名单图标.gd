extends SceneTree

# 名单页球图标的观感验收（临时工具）。
#   godot --windowed --path <项目> --script "res://_工具/画名单图标.gd"
# 出图：user://ico_01_选球页.png / ico_02_精英展开.png / ico_03_曼巴放大.png

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画名单图标_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> Image:
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://ico_%s.png" % name)
	print("[图标] %s 图=%s" % [name, str(img.get_size())])
	return img


func _find_head(n: Node, key: String) -> Button:
	if n is Button and (n as Button).text.contains(key):
		return n
	for c in n.get_children():
		var r = _find_head(c, key)
		if r != null:
			return r
	return null


func _find_scroll(n: Node) -> ScrollContainer:
	if n is ScrollContainer:
		return n
	for c in n.get_children():
		var r = _find_scroll(c)
		if r != null:
			return r
	return null


func _find_scrolls(n: Node) -> Array:
	var out: Array = []
	if n is ScrollContainer:
		out.append(n)
	for c in n.get_children():
		out.append_array(_find_scrolls(c))
	return out


# 球名标签 → 它的父格子里那颗图标按钮
func _find_label(n: Node, key: String) -> Label:
	if n is Label and (n as Label).text == key:
		return n
	for c in n.get_children():
		var r = _find_label(c, key)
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

	# 名单里塞一颗曼巴球，好在右边列表行里看它那颗像素球
	main._on_add_ball(load("res://balls/mamba.gd"))
	for _i in 14:
		await process_frame
	var names := []
	for b in main.players():
		names.append(b.display_name)
	print("[图标] 名单=%s" % str(names))
	await _shot("00_塞了曼巴")

	# 右边名单太长，滚到底看最后几行（曼巴球在末尾）
	var sc2 = _find_scrolls(main)
	if sc2.size() > 1:
		var list_sc: ScrollContainer = sc2[sc2.size() - 1]
		list_sc.scroll_vertical = 100000
		for _i in 8:
			await process_frame
		await _shot("00b_名单末尾")
		list_sc.scroll_vertical = 0
		for _i in 6:
			await process_frame
	await _shot("01_选球页")

	var elite: Button = _find_head(main, "精英球")
	if elite != null:
		elite.button_pressed = true
		elite.pressed.emit()
		for _i in 14:
			await process_frame
	var spec: Button = _find_head(main, "特种球")
	if spec != null:
		spec.button_pressed = true
		spec.pressed.emit()
		for _i in 14:
			await process_frame
	await _shot("02_精英展开")

	# 球多，滚着看：把 ScrollContainer 往下推几屏，一屏一张
	var sc = _find_scroll(main)
	if sc != null:
		for i in 3:
			sc.scroll_vertical = i * 760
			for _k in 6:
				await process_frame
			await _shot("02_滚动%d" % i)
		sc.scroll_vertical = 0
		for _k in 6:
			await process_frame

	# 收起特种球，让曼巴球回到能完整截到的位置
	if spec != null:
		spec.button_pressed = false
		spec.pressed.emit()
		for _i in 14:
			await process_frame

	var lb := _find_label(main, "曼巴球")
	if lb == null:
		print("❌ 没找到曼巴球标签")
		quit(1)
		return
	var cell := lb.get_parent()
	var icon: Button = null
	for c in cell.get_children():
		if c is Button:
			icon = c
	if icon == null:
		print("❌ 格子里没有图标按钮")
		quit(1)
		return
	var gr: Rect2 = icon.get_global_rect()
	print("[图标] 曼巴球图标矩形=%s" % str(gr))

	# 悬停态：正常态是透明的，检查 hover 的白色圆底会不会把像素球衬得难看
	icon.add_theme_stylebox_override("normal", icon.get_theme_stylebox("hover"))
	icon.queue_redraw()
	for _i in 4:
		await process_frame
	await _shot("03_悬停态")
	var hov_img: Image = root.get_texture().get_image()
	var hr := Rect2i(Vector2i(gr.position.floor()), Vector2i(gr.size.ceil()))
	var hc: Image = hov_img.get_region(hr)
	hc.resize(hc.get_width() * 3, hc.get_height() * 3, Image.INTERPOLATE_NEAREST)
	hc.save_png("user://ico_15_悬停放大.png")

	var full: Image = root.get_texture().get_image()
	var r := Rect2i(Vector2i(gr.position.floor()), Vector2i(gr.size.ceil()))
	r = r.intersection(Rect2i(Vector2i.ZERO, full.get_size()))
	var crop: Image = full.get_region(r)
	crop.resize(crop.get_width() * 4, crop.get_height() * 4, Image.INTERPOLATE_NEAREST)
	crop.save_png("user://ico_03_曼巴放大.png")
	print("[图标] 曼巴放大=%s" % str(crop.get_size()))

	main._open_codex()
	for _i in 16:
		await process_frame
	await _shot("05_图鉴")
	quit()
