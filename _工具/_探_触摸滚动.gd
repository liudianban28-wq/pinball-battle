extends SceneTree
# 探针：Godot 4.7 的 ScrollContainer 到底认不认触摸拖动？
# 结论决定要不要自己写触摸滚动。用法：
#   godot --headless --script res://_工具/_探_触摸滚动.gd

var scroll: ScrollContainer
var step := 0
var log_lines: Array[String] = []


func _initialize() -> void:
	var root_c := Control.new()
	root_c.size = Vector2(540, 1080)
	get_root().add_child(root_c)

	scroll = ScrollContainer.new()
	scroll.position = Vector2(0, 0)
	scroll.size = Vector2(400, 600)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_c.add_child(scroll)

	var list := VBoxContainer.new()
	list.custom_minimum_size = Vector2(400, 0)
	scroll.add_child(list)
	for i in 40:
		var b := Button.new()
		b.text = "行 %d" % i
		b.custom_minimum_size = Vector2(0, 100)
		list.add_child(b)

	_run()


func _run() -> void:
	await process_frame
	await process_frame
	await process_frame
	_log("初始 scroll_vertical=%.1f  v_max=%.1f  page=%.1f" % [
		scroll.scroll_vertical,
		scroll.get_v_scroll_bar().max_value,
		scroll.get_v_scroll_bar().page])

	# ── 场景 1：模拟手指从 (200,500) 往上拖到 (200,300)（应往下翻 200）
	await _touch_drag(Vector2(200, 500), Vector2(200, 300), 8)
	await process_frame
	_log("场景1 纯触摸拖动 200px → scroll_vertical=%.1f  (期望≈200, 若≈0 说明引擎不支持)" % scroll.scroll_vertical)

	# ── 场景 2：同一次触摸先按后拖（更贴近真机：按下不发 motion）
	scroll.scroll_vertical = 0
	await process_frame
	_send_touch(0, true, Vector2(200, 500))
	await process_frame
	for i in 8:
		var p := Vector2(200, 500 - (i + 1) * 20)
		_send_drag(0, p, Vector2(0, -20))
		await process_frame
	_send_touch(0, false, Vector2(200, 340))
	await process_frame
	await process_frame
	_log("场景2 按下+拖 160px → scroll_vertical=%.1f  (期望≈160)" % scroll.scroll_vertical)

	_log("--- 完 ---")
	quit()


func _touch_drag(a: Vector2, b: Vector2, steps: int) -> void:
	var d := (b - a) / float(steps)
	for i in steps:
		_send_drag(0, a + d * (i + 1), d)
		await process_frame


func _send_touch(idx: int, pressed: bool, pos: Vector2) -> void:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.pressed = pressed
	e.position = pos
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _send_drag(idx: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = idx
	e.position = pos
	e.relative = rel
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _log(s: String) -> void:
	log_lines.append(s)
	print(s)
