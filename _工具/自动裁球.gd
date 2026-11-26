extends SceneTree
# 把抽出来的视频帧里「金色球」自动找出来，按球裁一块放大 —— 看三叉戟就得对准它
#   godot --headless --path . --script res://_工具/自动裁球.gd

const IN_DIR := "D:/我的项目/弹球对战/_工具/_tmp/三叉戟视频/seq/"
const OUT_DIR := "D:/我的项目/弹球对战/_工具/_tmp/三叉戟视频/near/"
const BOX := 320        # 裁多大（原分辨率像素）
const ZOOM := 3


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var d := DirAccess.open(IN_DIR)
	if d == null:
		print("打不开 ", IN_DIR)
		quit()
		return
	var files: Array = []
	for f in d.get_files():
		if f.ends_with(".png"):
			files.append(f)
	files.sort()
	for f in files:
		var img := Image.new()
		if img.load(IN_DIR + f) != OK:
			continue
		var c := _find_gold(img)
		var name: String = str(f).replace(".png", "")
		if c.x < 0.0:
			print("%s  没找到金球" % name)
			continue
		var rect := Rect2i(int(c.x) - BOX / 2, int(c.y) - BOX / 2 - 8, BOX, BOX)
		rect = rect.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		if rect.size.x < 20 or rect.size.y < 20:
			print("%s  裁切超界" % name)
			continue
		var crop := img.get_region(rect)
		crop.resize(crop.get_width() * ZOOM, crop.get_height() * ZOOM, Image.INTERPOLATE_NEAREST)
		crop.save_png(OUT_DIR + name + ".png")
		print("%s  球心 (%.0f, %.0f)" % [name, c.x, c.y])
	quit()


# 找金色球的中心：先把图缩到 1/8 扫一遍，找金色最密的那块
func _find_gold(img: Image) -> Vector2:
	var small := img.duplicate()
	small.resize(int(img.get_width() / 8.0), int(img.get_height() / 8.0), Image.INTERPOLATE_BILINEAR)
	var w: int = small.get_width()
	var h: int = small.get_height()
	# 网格密度
	var gw: int = 16
	var gh: int = 8
	var cell_w: float = float(w) / float(gw)
	var cell_h: float = float(h) / float(gh)
	var grid: Array = []
	grid.resize(gw * gh)
	grid.fill(0)
	var y_lo: int = 110 / 8          # 顶上那行金色标题别当球（缩图坐标）
	var y_hi: int = h - 60 / 8       # 底下解说条
	var sx := 0
	while sx < w:
		var sy := y_lo
		while sy < y_hi:
			var px: Color = small.get_pixel(sx, sy)
			if _is_gold(px):
				var gi: int = int(sy / cell_h) * gw + int(sx / cell_w)
				grid[gi] = int(grid[gi]) + 1
			sy += 1
		sx += 1
	var best := -1
	for i in range(grid.size()):
		if int(grid[i]) > best:
			best = int(grid[i])
			pass
	var bi := 0
	for i in range(grid.size()):
		if int(grid[i]) == best:
			bi = i
			break
	if best <= 2:
		return Vector2(-1, -1)
	var gx: int = bi % gw
	var gy: int = bi / gw
	# 在这块格子的邻域里求金色像素的质心
	var x0: int = int(maxf(0, (gx - 1) * cell_w))
	var x1: int = int(minf(w - 1, (gx + 2) * cell_w))
	var y0: int = int(maxf(y_lo, (gy - 1) * cell_h))
	var y1: int = int(minf(y_hi - 1, (gy + 2) * cell_h))
	var sum := Vector2.ZERO
	var cnt := 0
	for x in range(x0, x1):
		for y in range(y0, y1):
			if _is_gold(small.get_pixel(x, y)):
				sum += Vector2(x, y)
				cnt += 1
	if cnt < 6:
		return Vector2(-1, -1)
	var c := sum / float(cnt)
	return c * 8.0


func _is_gold(p: Color) -> bool:
	var r: float = p.r
	var g: float = p.g
	var b: float = p.b
	return r > 0.55 and g > 0.34 and b < 0.42 and (r - b) > 0.25 and g > b
