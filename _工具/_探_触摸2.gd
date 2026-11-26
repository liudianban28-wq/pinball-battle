extends SceneTree
# 探针2：emulate_mouse_from_touch 的行为细节
#  Q1 `_input` 里能不能同时看到 ScreenTouch 和「模拟出来的鼠标事件」？
#  Q2 触摸按下后 gui_get_hovered_control() 有没有指向手指下的控件？
#  Q3 触摸点击能不能触发 Button.pressed？（决定「自己写滚动」要不要补发鼠标事件）

var src: Node
var btn: Button
var clicks := 0
var seen: Array[String] = []


func _initialize() -> void:
	var root_c := Control.new()
	root_c.size = Vector2(540, 1080)
	get_root().add_child(root_c)

	var scroll := ScrollContainer.new()
	scroll.position = Vector2(0, 0)
	scroll.size = Vector2(400, 600)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_c.add_child(scroll)

	var list := VBoxContainer.new()
	list.custom_minimum_size = Vector2(400, 0)
	scroll.add_child(list)
	for i in 12:
		var b := Button.new()
		b.text = "行 %d" % i
		b.custom_minimum_size = Vector2(0, 90)
		if i == 3:
			btn = b
			b.pressed.connect(func(): clicks += 1)
		list.add_child(b)

	# 一个输入探子
	src = Node.new()
	src.set_script(null)
	root_c.add_child(src)
	get_root().connect("gui_focus_changed", func(_c): pass)

	_run()


func _run() -> void:
	await process_frame
	await process_frame
	await process_frame

	# 行 3 的中心大致是 (200, 3*90+45)
	var p := Vector2(200, 315)

	# Q2/Q3：一次干净的点击
	_clicks_before = clicks
	_send_touch(0, true, p)
	await process_frame
	await process_frame
	_peek("按下后")
	_send_touch(0, false, p)
	await process_frame
	await process_frame
	print("Q3 触摸点击后 Button.pressed 次数 = %d" % clicks)

	# Q1：按下+拖动，看能否吃掉「模拟鼠标」事件
	_send_touch(0, true, p)
	await process_frame
	for i in 6:
		_send_drag(0, p + Vector2(0, -(i + 1) * 25), Vector2(0, -25))
		await process_frame
	_send_touch(0, false, p + Vector2(0, -150))
	await process_frame
	await process_frame
	print("Q1 拖动后 Button.pressed 次数 = %d（仍然是上次那个值就说明没误触发）" % clicks)

	print("--- 完 ---")
	quit()


var _clicks_before := 0


func _peek(tag: String) -> void:
	var vp := get_root()
	var hov := vp.gui_get_hovered_control()
	print("%s hovered=%s  text=%s" % [tag,
		"null" if hov == null else hov.get_class(),
		"" if hov == null else str(hov.get("text"))])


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
