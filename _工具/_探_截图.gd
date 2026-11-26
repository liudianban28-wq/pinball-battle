extends SceneTree
# 桌面截图：名单页长什么样（对照网页版看有没有多出来的高亮框）
#   godot --windowed --script res://_工具/_探_截图.gd [宽 高] [out.png]

var _main: Node


func _initialize() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_args()
	var w := 390
	var h := 844
	var out := "res://_工具/_tmp/桌面名单.png"
	if args.size() >= 4 and args[-3].is_valid_int():
		w = int(args[-3])
		h = int(args[-2])
		out = args[-1]
	change_scene_to_file("res://main.tscn")
	for i in 20:
		await process_frame
	_main = current_scene
	get_root().mode = Window.MODE_WINDOWED
	get_root().size = Vector2i(w, h)
	for i in 30:
		await process_frame
	var img := get_root().get_texture().get_image()
	var err := img.save_png(out)
	print("保存 %s  错误=%d  尺寸=%s" % [out, err, img.get_size()])
	print("viewport=%s view_size=%s" % [get_root().get_visible_rect().size, _main.view_size])
	quit()
