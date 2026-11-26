extends SceneTree
# 量钉墙那张图：金尖最右到哪、红球中心在哪、换算成世界坐标看有没有穿出场地
#   godot --headless --path . --script res://_工具/量金尖.gd

const IMG := "D:/我的项目/弹球对战/_工具/_tmp/三叉戟_钉墙.png"


func _init() -> void:
	var img := Image.new()
	if img.load(IMG) != OK:
		print("读不到")
		quit()
		return
	img.convert(Image.FORMAT_RGBA8)
	var w: int = img.get_width()
	var h: int = img.get_height()

	# 红球（靶子 color #c0392b）
	var rx0 := 99999
	var rx1 := -1
	var ry0 := 99999
	var ry1 := -1
	for y in range(200, 1480):
		for x in range(300, 1700):
			var c := img.get_pixel(x, y)
			if c.r > 0.6 and c.g < 0.28 and c.b < 0.28:
				rx0 = mini(rx0, x)
				rx1 = maxi(rx1, x)
				ry0 = mini(ry0, y)
				ry1 = maxi(ry1, y)
	var rcx: float = float(rx0 + rx1) * 0.5
	var rcy: float = float(ry0 + ry1) * 0.5
	var rpx: float = float(rx1 - rx0) * 0.5
	print("红球 像素中心 (%.1f, %.1f)  半径 %.1f" % [rcx, rcy, rpx])

	# 亮金（三叉戟主体，避开场地边框的黄绿色）
	var gx := -1
	var gp := Vector2.ZERO
	for y in range(200, 1480):
		for x in range(300, 1700):
			var c := img.get_pixel(x, y)
			if c.r > 0.72 and c.g > 0.50 and c.g < 0.92 and c.b < 0.42:
				if x > gx:
					gx = x
					gp = Vector2(x, y)
	print("最右金色像素 x=%d  at (%.1f, %.1f)" % [gx, gp.x, gp.y])

	# 世界换算：靶子世界中心 (765,410) 半径 55
	var k: float = 55.0 / rpx        # 世界单位 / 像素
	var tip_world: float = 765.0 + (float(gx) - rcx) * k
	print("金尖世界 x ≈ %.1f   场地内壁 ARENA 右边界 = 820" % tip_world)
	print("→ %s" % ("穿出内壁 %.1f" % (tip_world - 820.0) if tip_world > 820.0 else "还差 %.1f" % (820.0 - tip_world)))
	quit()
