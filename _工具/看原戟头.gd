extends SceneTree
# 把参考包原图 fx_trident.png 的三个齿头裁出来放大，看真实形状与配色
#   godot --headless --path . --script res://_工具/看原戟头.gd

const SRC := "res://balls/art/fx/fx_trident.png"
const D := "D:/我的项目/弹球对战/_工具/_tmp/"

const PRONGS := [Vector2(732, 2), Vector2(881, 105), Vector2(831, 225)]


func _init() -> void:
	var img := Image.new()
	if img.load(SRC) != OK:
		print("读不到原图")
		quit()
		return
	print("原图 ", img.get_width(), "x", img.get_height())

	# 整张放大 2 倍
	var whole := img.duplicate()
	whole.resize(whole.get_width() * 2, whole.get_height() * 2, Image.INTERPOLATE_NEAREST)
	whole.save_png(D + "src_整图2x.png")
	print("出 src_整图2x.png")

	# 三个头各裁 220x220（以齿尖为中心偏左下），放大 4 倍
	var i := 0
	for t in PRONGS:
		var r := Rect2i(int(t.x) - 170, int(t.y) - 100, 220, 220)
		r = r.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		if r.size.x <= 0 or r.size.y <= 0:
			print("头", i, " 裁不到")
			i += 1
			continue
		var c := img.get_region(r)
		c.resize(c.get_width() * 4, c.get_height() * 4, Image.INTERPOLATE_NEAREST)
		var name := "src_头%d.png" % i
		c.save_png(D + name)
		print("出 ", name, "  rect=", r, "  ", c.get_width(), "x", c.get_height())
		i += 1
	quit()
