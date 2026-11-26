extends SceneTree
# 探针5：真场景 + 手机窗口尺寸 + 往滚动区里塞假内容，
# 验证「触摸拖动 → _to_canvas 换算 → scroll_vertical」整条链。
#
#   godot --windowed --script res://_工具/_探_主场景触摸.gd

var _main: Node = null


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://main.tscn")
	for i in 20:
		await process_frame
	_main = current_scene

	# 强制成手机竖屏窗口
	get_root().mode = Window.MODE_WINDOWED
	get_root().size = Vector2i(480, 854)
	for i in 10:
		await process_frame

	print("窗口 = %s  画面逻辑 = %s  ui.size = %s" % [
		get_root().size, _main.view_size, _main.ui.size if _main.ui else Vector2.ZERO])

	var boxes := _find_scrolls(_main)
	print("ScrollContainer %d 个" % boxes.size())
	if boxes.is_empty():
		quit()
		return
	var box: ScrollContainer = boxes[0]

	# 往滚动区里塞 6 块 300 高的假内容，保证能滚
	var list: Node = box.get_child(0) if box.get_child_count() > 0 else box
	for i in 6:
		var pad := ColorRect.new()
		pad.color = Color(1, 0, 0, 0.15)
		pad.custom_minimum_size = Vector2(0, 300)
		list.add_child(pad)
	for i in 6:
		await process_frame
	print("塞完之后 max=%.0f page=%.0f （max>page 才能滚）" % [
		box.get_v_scroll_bar().max_value, box.get_v_scroll_bar().page])

	var r: Rect2 = box.get_global_rect()
	var win: Vector2 = Vector2(get_root().size)
	var sx: float = win.x / maxf(_main.view_size.x, 1.0)
	# ⚠ main._input() 收到的是**逻辑坐标**（引擎在 push_input 里就转好了），
	#   这里别再乘窗口缩放
	var cx: float = r.position.x + r.size.x * 0.5
	var y0: float = r.position.y + r.size.y * 0.75
	var y1: float = y0 - 150.0
	print("逻辑矩形=%s  手指 (%.0f,%.0f)→(%.0f,%.0f)" % [r, cx, y0, cx, y1])

	# ⚠ 不用 Input.parse_input_event：--script 模式下合成的输入到不了节点（实测过）。
	#   这里直接把事件喂给 main._input()，验的是「坐标换算 + 找滚动区 + 改 scroll」这条链；
	#   真机/浏览器上的事件传递由引擎保证（换窗口尺寸后实测见 build/_touch 记录）。
	_main._input(_ev_touch(true, Vector2(cx, y0)))
	await process_frame
	for i in 10:
		var y: float = y0 + (y1 - y0) * (i + 1) / 10.0
		_main._input(_ev_drag(Vector2(cx, y), Vector2(0, (y1 - y0) / 10.0)))
		await process_frame
	_main._input(_ev_touch(false, Vector2(cx, y1)))
	await process_frame
	await process_frame

	print("期望滚动 ≈ 150 逻辑像素")
	print("实际 scroll_vertical = %d  → %s" % [
		box.scroll_vertical, "成功" if box.scroll_vertical > 100 else "失败"])

	# 反向滑动：应该滚回去
	var before: int = box.scroll_vertical
	_main._input(_ev_touch(true, Vector2(cx, y1)))
	await process_frame
	for i in 10:
		var y: float = y1 + (y0 - y1) * (i + 1) / 10.0
		_main._input(_ev_drag(Vector2(cx, y), Vector2(0, (y0 - y1) / 10.0)))
		await process_frame
	_main._input(_ev_touch(false, Vector2(cx, y0)))
	await process_frame
	print("往回滑 150px：%d → %d （应回到 0 附近）" % [before, box.scroll_vertical])

	# ── 让行检查：手指按在 LineEdit / 拖球图标上时，列表不许跟着滚
	var le := LineEdit.new()
	le.text = "输入框"
	le.custom_minimum_size = Vector2(0, 160)
	list.add_child(le)
	var icon := Button.new()
	icon.text = "拖球图标"
	icon.custom_minimum_size = Vector2(0, 160)
	list.add_child(icon)
	_main._drag_pass.append(icon)
	for i in 6:
		await process_frame

	await _try_drag_over(box, le, "LineEdit")
	await _try_drag_over(box, icon, "拖球图标(_drag_pass)")

	print("--- 完 ---")
	quit()


# 从控件中心往上拖 150 窗口像素，看列表会不会被抢
func _try_drag_over(box: ScrollContainer, c: Control, tag: String) -> void:
	box.scroll_vertical = 300
	await process_frame
	var r: Rect2 = c.get_global_rect()
	var x: float = r.get_center().x
	var y: float = r.get_center().y
	var before: int = box.scroll_vertical
	_main._input(_ev_touch(true, Vector2(x, y)))
	await process_frame
	for i in 10:
		_main._input(_ev_drag(Vector2(x, y - 15.0 * (i + 1)), Vector2(0, -15)))
		await process_frame
	_main._input(_ev_touch(false, Vector2(x, y - 150.0)))
	await process_frame
	print("让行检查[%s]：%d → %d  %s" % [tag, before, box.scroll_vertical,
		"✓ 没被抢" if box.scroll_vertical == before else "✗ 被滚走了"])


func _find_scrolls(n: Node) -> Array[ScrollContainer]:
	var out: Array[ScrollContainer] = []
	if n is ScrollContainer:
		var s := n as ScrollContainer
		if s.is_visible_in_tree():
			out.append(s)
	for i in n.get_child_count():
		out.append_array(_find_scrolls(n.get_child(i)))
	return out


func _ev_touch(pressed: bool, pos: Vector2) -> InputEventScreenTouch:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.pressed = pressed
	e.position = pos
	return e


func _ev_drag(pos: Vector2, rel: Vector2) -> InputEventScreenDrag:
	var e := InputEventScreenDrag.new()
	e.index = 0
	e.position = pos
	e.relative = rel
	return e


func _touch(idx: int, pressed: bool, pos: Vector2) -> void:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.pressed = pressed
	e.position = pos
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _drag(idx: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = idx
	e.position = pos
	e.relative = rel
	Input.parse_input_event(e)
	Input.flush_buffered_events()
