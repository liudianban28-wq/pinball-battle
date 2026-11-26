extends SceneTree
# 把三个头裁出来，叠上原图像素坐标网格（每 25px 细线、每 100px 亮线），方便肉眼读角点
#   godot --headless --path . --script res://_工具/看头网格.gd

const SRC := "res://balls/art/fx/fx_trident.png"
const D := "D:/我的项目/弹球对战/_工具/_tmp/"
const PRONGS := [Vector2(732, 2), Vector2(881, 105), Vector2(831, 225)]
const PAD := 130
const K := 4


func _init() -> void:
	var img := Image.new()
	if img.load(ProjectSettings.globalize_path(SRC)) != OK:
		print("读不到")
		quit()
		return
	img.convert(Image.FORMAT_RGBA8)

	# 先按「三根齿分布」定一块大区域，一次裁完反而更清楚
	var r := Rect2i(0, 0, img.get_width(), img.get_height())
	var c := img.get_region(r)
	c.resize(c.get_width() * 2, c.get_height() * 2, Image.INTERPOLATE_NEAREST)
	_grid(c, 2, 0, 0)
	c.save_png(D + "grid_全图.png")
	print("出 grid_全图.png ", c.get_width(), "x", c.get_height())

	var i := 0
	for t in PRONGS:
		var x0: int = maxi(int(t.x) - PAD, 0)
		var y0: int = maxi(int(t.y) - PAD, 0)
		var x1: int = mini(int(t.x) + PAD, img.get_width())
		var y1: int = mini(int(t.y) + PAD, img.get_height())
		var rr := Rect2i(x0, y0, x1 - x0, y1 - y0)
		var cc := img.get_region(rr)
		cc.resize(cc.get_width() * K, cc.get_height() * K, Image.INTERPOLATE_NEAREST)
		_grid(cc, K, x0, y0)
		cc.save_png(D + ("grid_头%d.png" % i))
		print("出 grid_头%d.png  原图区域 %s  → %dx%d" % [i, rr, cc.get_width(), cc.get_height()])
		i += 1
	quit()


# 在放大图上叠原图坐标网格（step 用原图像素）
func _grid(pic: Image, k: int, ox: int, oy: int) -> void:
	var w: int = pic.get_width()
	var h: int = pic.get_height()
	# 竖线
	var gx: int = (ox / 25) * 25
	while gx <= ox + w / k + 25:
		var px: int = (gx - ox) * k
		if px >= 0 and px < w:
			var major: bool = gx % 100 == 0
			var col := Color(0.0, 1.0, 1.0, 0.55) if major else Color(0.0, 1.0, 1.0, 0.22)
			for y in h:
				pic.set_pixel(px, y, pic.get_pixel(px, y).blend(col))
		gx += 25
	# 横线
	var gy: int = (oy / 25) * 25
	while gy <= oy + h / k + 25:
		var py: int = (gy - oy) * k
		if py >= 0 and py < h:
			var major2: bool = gy % 100 == 0
			var col2 := Color(1.0, 0.3, 1.0, 0.55) if major2 else Color(1.0, 0.3, 1.0, 0.20)
			for x in w:
				pic.set_pixel(x, py, pic.get_pixel(x, py).blend(col2))
		gy += 25
