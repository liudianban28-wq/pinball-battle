extends SceneTree

# 魔术球在球库格子里的图标 —— 验收 icon_margin 有没有把帽顶裁掉，
# 顺便跟一颗普通球并排看大小是否失衡。
#   godot --windowed --path <项目> --script "res://_工具/画魔术图标.gd"
# 出图：user://magic_icon.png

var main = null
var ball_a = null
var ball_b = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	# ⚠ 【不】add_child：main 自带整套 UI，会把我们要看的格子整个盖住。
	#   这里只借它的 _draw_ball_icon —— 那是纯绘制函数，不依赖 main 在树里。
	_run.call_deferred()


func _mk(path: String):
	var b = load(path).new()
	b.on_spawn()
	return b


func _paint(c: Control, b) -> void:
	c.draw_rect(Rect2(Vector2.ZERO, c.size), Color("#1b1d24"))
	# 格子边框，方便看有没有贴边
	c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(1, 1, 1, 0.10), false, 1.0)
	main._draw_ball_icon(c, b)


func _run() -> void:
	await process_frame
	# ⚠ 窗口必须保持 1080×1920（= 游戏设计分辨率），缩窗口会连带缩放 Control，
	#   格子会被压成指甲盖大。想要小图就出完再裁。
	root.size = Vector2i(1080, 1920)

	ball_a = _mk("res://balls/magician.gd")
	ball_b = _mk("res://balls/steel_coil.gd")

	var box_a := Control.new()
	box_a.position = Vector2(80, 80)
	box_a.size = Vector2(420, 420)
	root.add_child(box_a)

	var box_b := Control.new()
	box_b.position = Vector2(580, 80)
	box_b.size = Vector2(420, 420)
	root.add_child(box_b)

	box_a.draw.connect(_paint.bind(box_a, ball_a))
	box_b.draw.connect(_paint.bind(box_b, ball_b))
	box_a.queue_redraw()
	box_b.queue_redraw()
	await RenderingServer.frame_post_draw
	box_a.queue_redraw()
	box_b.queue_redraw()
	await RenderingServer.frame_post_draw

	var img: Image = root.get_texture().get_image()
	img.save_png("user://magic_icon.png")
	print("[图标] ", img.get_size())
	quit()
