extends SceneTree
# 截球库图标格，滚到三叉戟球那一格看图标有没有被裁
#   godot --windowed --resolution 1080x1920 --path . --script res://_工具/拍球库.gd

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_拍球库.json"
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	for _i in 40:
		await process_frame
	# 展开全部分组
	var btns: Array = main.find_children("*", "Button", true, false)
	for b in btns:
		var t: String = str(b.text)
		if t.begins_with("特种球") or t.begins_with("精英球"):
			b.pressed.emit()
			print("展开：", t)
	for _i in 10:
		await process_frame
	# 滚到三叉戟那一行附近
	for sc in main.find_children("*", "ScrollContainer", true, false):
		print("滚动容器 ", sc.name, "  最大=", sc.get_v_scroll_bar().max_value)
		sc.scroll_vertical = int(sc.get_v_scroll_bar().max_value)
	for _i in 10:
		await process_frame
	var img: Image = get_root().get_texture().get_image()
	img.save_png("res://_工具/_tmp/球库.png")
	print("拍下 球库")
	quit()
