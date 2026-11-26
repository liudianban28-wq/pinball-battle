extends SceneTree
# 逐行追踪每根齿的轮廓（只跟本齿那一段，不碰邻居），打印干净的 cmin/cmax
#   godot --headless --path . --script res://_工具/追踪叉齿.gd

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
		print("\n==== 齿%d t=(%d,%d) d=(%.4f,%.4f) ====" % [idx, int(t.x), int(t.y), d.x, d.y])
		var prev_mid := 0.0
		var s := 0.0
		while s <= 220.0:
			var segs := _segs(img, t - d * s, Vector2(-d.y, d.x))
			if segs.is_empty():
				print("%6.1f  (空)" % s)
			else:
				var best: Array = []
				var bestov := -1.0
				for sg in segs:
					var lo: float = maxf(sg[0], prev_mid - 30.0)
					var hi: float = minf(sg[1], prev_mid + 30.0)
					var ov: float = hi - lo if hi > lo else -1.0
					if ov > bestov:
						bestov = ov
						best = sg
				if best.is_empty():
					# 无重叠：取最近
					var bd := INF
					for sg in segs:
						var dd: float = absf((float(sg[0]) + float(sg[1])) * 0.5 - prev_mid)
						if dd < bd:
							bd = dd
							best = sg
				var c0: float = best[0]
				var c1: float = best[1]
				prev_mid = (c0 + c1) * 0.5
				var cc := _col(img, t - d * s + Vector2(-d.y, d.x) * prev_mid)
				print("%6.1f  %6.1f %6.1f  宽%5.1f  中%6.1f  段数%d  %s" % [
					s, c0, c1, c1 - c0, prev_mid, segs.size(), cc])
			s += 4.0
		idx += 1
	quit()


# 返回该行所有连续不透明段 [[cmin,cmax], ...]
func _segs(img: Image, base: Vector2, nrm: Vector2) -> Array:
	var out: Array = []
	var run := 0.0
	var on := false
	var c := -120.0
	while c <= 120.0:
		var q: Vector2 = base + nrm * c
		var ok := false
		if q.x >= 0 and q.y >= 0 and q.x < img.get_width() and q.y < img.get_height():
			ok = img.get_pixel(int(q.x), int(q.y)).a > 0.5
		if ok and not on:
			run = c
			on = true
		elif not ok and on:
			out.append([run, c - 1.0])
			on = false
		c += 1.0
	if on:
		out.append([run, 120.0])
	return out


func _col(img: Image, q: Vector2) -> String:
	if q.x < 0 or q.y < 0 or q.x >= img.get_width() or q.y >= img.get_height():
		return "  ---  "
	var c: Color = img.get_pixel(int(q.x), int(q.y))
	if c.a < 0.5:
		return " 透明  "
	return "#%02x%02x%02x" % [int(c.r * 255), int(c.g * 255), int(c.b * 255)]
