extends SceneTree
# 把裁好的帧拼成一张墙，一眼扫完整段视频
#   godot --headless --path . --script res://_工具/贴图墙.gd

const IN_DIR := "D:/我的项目/弹球对战/_工具/_tmp/三叉戟视频/near/"
const OUT := "D:/我的项目/弹球对战/_工具/_tmp/三叉戟视频/wall.png"
const TILE := 300
const COLS := 6


func _init() -> void:
	var d := DirAccess.open(IN_DIR)
	var files: Array = []
	for f in d.get_files():
		if f.ends_with(".png"):
			files.append(f)
	files.sort()
	var rows: int = int(ceil(float(files.size()) / float(COLS)))
	var sheet := Image.create(COLS * TILE, rows * TILE, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.06, 0.07, 0.08))
	for i in range(files.size()):
		var img := Image.new()
		if img.load(IN_DIR + str(files[i])) != OK:
			continue
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		img.resize(TILE, TILE, Image.INTERPOLATE_BILINEAR)
		var cx: int = (i % COLS) * TILE
		var cy: int = (i / COLS) * TILE
		sheet.blit_rect(img, Rect2i(0, 0, TILE, TILE), Vector2i(cx, cy))
	sheet.save_png(OUT)
	print("出 ", OUT, "  ", sheet.get_width(), "x", sheet.get_height(), "  共 ", files.size(), " 格")
	quit()
