extends SceneTree
const D := "D:/我的项目/弹球对战/_工具/_tmp/"
const JOBS := [
	["球库.png", 240, 900, 260, 420, 4, "yy_图标8.png"],
	["球库.png", 240, 900, 260, 420, 4, "yy_图标9.png"],
]
func _init() -> void:
	for j in JOBS:
		var img := Image.new()
		if img.load(D + str(j[0])) != OK:
			print("读不到 ", j[0]); continue
		var r := Rect2i(int(j[1]), int(j[2]), int(j[3]), int(j[4]))
		r = r.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		var c := img.get_region(r)
		var k: int = int(j[5])
		c.resize(c.get_width() * k, c.get_height() * k, Image.INTERPOLATE_NEAREST)
		c.save_png(D + str(j[6]))
		print("出 ", j[6], "  ", c.get_width(), "x", c.get_height())
	quit()
