extends SceneTree
# 看削尖后的戟头：整图 2x + 三个头 5x
#   godot --headless --path . --script res://_工具/看削尖.gd

const SRC := "res://balls/art/fx/fx_trident_sharp.png"
const D := "D:/我的项目/弹球对战/_工具/_tmp/"
const HEADS := [Vector2(720, 40), Vector2(850, 90), Vector2(825, 220)]


func _init() -> void:
	var img := Image.new()
	if img.load(ProjectSettings.globalize_path(SRC)) != OK:
		print("读不到")
		quit()
		return
	print("削尖版 ", img.get_width(), "x", img.get_height())

	var whole := img.duplicate()
	whole.resize(whole.get_width() * 2, whole.get_height() * 2, Image.INTERPOLATE_NEAREST)
	whole.save_png(D + "sharp_整图2x.png")
	print("出 sharp_整图2x.png")

	var i := 0
	for t in HEADS:
		var r := Rect2i(int(t.x) - 110, int(t.y) - 90, 200, 200)
		r = r.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		if r.size.x <= 0 or r.size.y <= 0:
			i += 1
			continue
		var c := img.get_region(r)
		c.resize(c.get_width() * 5, c.get_height() * 5, Image.INTERPOLATE_NEAREST)
		c.save_png(D + ("sharp_头%d.png" % i))
		print("出 sharp_头%d.png  %s" % [i, r])
		i += 1
	quit()
