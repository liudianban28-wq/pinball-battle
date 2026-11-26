extends SceneTree
# 量 fx_trident.png 里三个叉齿尖的坐标（精灵像素），用来给齿尖加「针尖」
#   主轴 theta=-0.37727；把每个不透明像素投到 (u=沿轴, v=垂直) 上，
#   按 v 分三段，各段取 u 最大的点 = 那一根齿的尖
#   godot --headless --path . --script res://_工具/量戟尖.gd

const SRC := "res://balls/art/fx/fx_trident.png"
const THETA := -0.37727


func _init() -> void:
	var img := Image.new()
	if img.load(ProjectSettings.globalize_path(SRC)) != OK:
		print("读不到")
		quit()
		return
	img.convert(Image.FORMAT_RGBA8)
	var d := Vector2(cos(THETA), sin(THETA))
	var p := Vector2(-d.y, d.x)
	var w: int = img.get_width()
	var h: int = img.get_height()

	# 先扫一遍，拿 v 的分布范围（只算「亮金」像素：r>0.55 且 r>b*1.6）
	var vmin := INF
	var vmax := -INF
	var pts: Array = []
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			if c.a < 0.5:
				continue
			if not (c.r > 0.5 and c.r > c.b * 1.5):
				continue
			var q := Vector2(x, y) - Vector2(525.3, 216.2)   # 以握把为原点
			var v: float = q.dot(p)
			var u: float = q.dot(d)
			pts.append({"x": x, "y": y, "u": u, "v": v})
			vmin = minf(vmin, v)
			vmax = maxf(vmax, v)
	print("金色像素 ", pts.size(), " 个，v 范围 ", "%0.1f ~ %0.1f" % [vmin, vmax])

	# u(v) 剖面：每 8 像素一条带，打印该带内沿轴最远的点。三根齿会各自出现一个峰
	var step := 8.0
	var v: float = vmin
	while v < vmax:
		var best = null
		for q in pts:
			if float(q["u"]) < 120.0:
				continue
			if float(q["v"]) < v or float(q["v"]) >= v + step:
				continue
			if best == null or float(q["u"]) > float(best["u"]):
				best = q
		if best != null:
			print("v=%6.1f  umax=%6.1f  at (%d,%d)" % [
				v, float(best["u"]), int(best["x"]), int(best["y"])])
		v += step
	print("（握把 525.3,216.2；精灵 884x433）")
	quit()
