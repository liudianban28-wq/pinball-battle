extends SceneTree
func _init() -> void:
	for f in ["球库.png", "三叉戟_钉墙.png"]:
		var img := Image.new()
		if img.load("D:/我的项目/弹球对战/_工具/_tmp/" + f) == OK:
			print(f, "  ", img.get_width(), "x", img.get_height())
	quit()
