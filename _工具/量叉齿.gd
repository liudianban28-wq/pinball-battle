extends SceneTree
# 沿每个齿的方向从齿尖往后退，逐行扫法向宽度 + 采样颜色
#   用来确定：齿身多宽、原块的板从哪里开始、截面是什么颜色
#   godot --headless --path . --script res://_工具/量叉齿.gd

const SRC := "res://balls/art/fx/fx_trident.png"
const PIV := Vector2(525.3, 216.2)
const PRONGS := [Vector2(732, 2), Vector2(881, 105), Vector2(831, 225)]


func _init() -> void:
	var img := Image.new()
	if img.load(ProjectSettings.globalize_path(SRC)) != OK:
		print("读不到")
		quit()
		return
	img.convert(Image.FORMAT_RGBA8)

	var idx := 0
	for t in PRONGS:
		var d: Vector2 = (t - PIV).normalized()
		var nrm := Vector2(-d.y, d.x)
		print("\n==== 齿%d  t=(%d,%d)  d=(%.4f,%.4f) ====" % [idx, int(t.x), int(t.y), d.x, d.y])
		print("    s     cmin   cmax  width | 中心色          +60%%色          -60%%色")
		var s := 0.0
		while s <= 200.0:
			var base: Vector2 = t - d * s
			var cmin := INF
			var cmax := -INF
			var c := -90.0
			while c <= 90.0:
				var q: Vector2 = base + nrm * c
				var ok: bool = false
				if q.x >= 0 and q.y >= 0 and q.x < img.get_width() and q.y < img.get_height():
					ok = img.get_pixel(int(q.x), int(q.y)).a > 0.5
				if ok:
					cmin = minf(cmin, c)
					cmax = maxf(cmax, c)
				c += 1.0
			if cmin == INF:
				print("%6.1f   ----   ----  ----" % s)
			else:
				var wdt: float = cmax - cmin
				var mid: float = (cmin + cmax) * 0.5
				var cc := _col(img, base + nrm * mid)
				var cp := _col(img, base + nrm * (mid + wdt * 0.30))
				var cm := _col(img, base + nrm * (mid - wdt * 0.30))
				print("%6.1f  %6.1f %6.1f %5.1f | %s  %s  %s" % [
					s, cmin, cmax, wdt, cc, cp, cm])
			s += 5.0
		idx += 1
	quit()


func _col(img: Image, q: Vector2) -> String:
	if q.x < 0 or q.y < 0 or q.x >= img.get_width() or q.y >= img.get_height():
		return "   ---   "
	var c: Color = img.get_pixel(int(q.x), int(q.y))
	if c.a < 0.5:
		return "  透明   "
	return "#%02x%02x%02x" % [int(c.r * 255), int(c.g * 255), int(c.b * 255)]
