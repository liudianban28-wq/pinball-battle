extends SceneTree
# 探针3：在真窗口里把「触摸点击按钮」这条链拆开测
#  A 直接注入鼠标按下+抬起  → Button 该响
#  B 注入触摸按下+抬起      → 看 emulate_mouse_from_touch 到底生没生效
#  C 触摸按下 → 拖动 200px → 抬起  → 看会不会误触发点击
#  D 触摸按下时，手指底下到底是谁（自己走一遍命中测试）

var btn: Button
var clicks := 0
var root_c: Control
var scroll: ScrollContainer


func _initialize() -> void:
	root_c = Control.new()
	root_c.size = Vector2(540, 1080)
	get_root().add_child(root_c)

	scroll = ScrollContainer.new()
	scroll.position = Vector2(0, 0)
	scroll.size = Vector2(540, 600)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_c.add_child(scroll)

	var list := VBoxContainer.new()
	list.custom_minimum_size = Vector2(540, 0)
	scroll.add_child(list)
	for i in 12:
		var b := Button.new()
		b.text = "行 %d" % i
		b.custom_minimum_size = Vector2(0, 90)
		if i == 3:
			btn = b
			b.pressed.connect(func(): clicks += 1)
		list.add_child(b)

	_run()


var P := Vector2(200, 315)


func _run() -> void:
	await process_frame
	await process_frame
	await process_frame
	print("按钮全局矩形 = %s" % btn.get_global_rect())
	print("ScrollContainer 矩形 = %s" % scroll.get_global_rect())

	# A 鼠标
	var c0 := clicks
	_mouse(true, P)
	await process_frame
	_mouse(false, P)
	await process_frame
	await process_frame
	print("A 直接注入鼠标点击 → clicks +%d （期望 1）" % (clicks - c0))

	# B 触摸
	c0 = clicks
	_touch(0, true, P)
	await process_frame
	_touch(0, false, P)
	await process_frame
	await process_frame
	print("B 注入触摸点击 → clicks +%d （期望 1，0 就说明模拟鼠标没到按钮）" % (clicks - c0))

	# C 触摸按下后拖出去再抬起
	c0 = clicks
	_touch(0, true, P)
	await process_frame
	for i in 8:
		_drag(0, P + Vector2(0, -(i + 1) * 25), Vector2(0, -25))
		await process_frame
	_touch(0, false, P + Vector2(0, -200))
	await process_frame
	await process_frame
	print("C 触摸按下→拖200px→抬起 → clicks +%d （期望 0）" % (clicks - c0))

	# D 命中测试：触摸按下瞬间，手指底下是谁
	_touch(0, true, P)
	await process_frame
	var vp := get_root()
	var hov := vp.gui_get_hovered_control()
	print("D gui_get_hovered_control = %s" % ("null" if hov == null else hov.get_class()))
	print("D 自己走命中测试 = %s" % _hit(root_c, P))
	_touch(0, false, P)
	await process_frame

	print("--- 完 ---")
	quit()


# 从树顶往下、后加的先命中，找最深的 mouse_filter != IGNORE 的 Control
func _hit(n: Node, p: Vector2) -> String:
	if n is Control:
		var c := n as Control
		if not c.is_visible_in_tree() or c.mouse_filter == Control.MOUSE_FILTER_IGNORE:
			return ""
		if not c.get_global_rect().has_point(p):
			return ""
		var kids := c.get_children()
		for i in range(kids.size() - 1, -1, -1):
			var r := _hit(kids[i], p)
			if r != "":
				return r
		return "%s(name=%s filter=%d)" % [c.get_class(), c.name, c.mouse_filter]
	# 非 Control 节点（容器里混的 Node）继续往下找
	for i in range(n.get_child_count() - 1, -1, -1):
		var r := _hit(n.get_child(i), p)
		if r != "":
			return r
	return ""


func _mouse(pressed: bool, pos: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = pos
	e.global_position = pos
	Input.parse_input_event(e)
	Input.flush_buffered_events()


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
