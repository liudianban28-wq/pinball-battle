extends SceneTree
# 从视频原帧里裁一块出来放大，看清三叉戟的齿形
# 用法：godot --headless --script res://_工具/放大帧.gd
# 裁切框按帧号写在 JOBS 里

const SRC := "D:/我的项目/弹球对战/_工具/_tmp/三叉戟视频/"
const DST := "D:/我的项目/弹球对战/_工具/_tmp/三叉戟视频/"

# [帧文件名, x, y, w, h, 倍率, 输出名]
const JOBS := [
	["raw03_1.48s.png", 1150, 545, 130, 150, 6, "z_raw03.png"],
	["raw04_1.98s.png", 1150, 545, 130, 150, 6, "z_raw04.png"],
	["raw06_2.97s.png", 1150, 545, 130, 150, 6, "z_raw06.png"],
	["raw08_3.96s.png", 1150, 545, 130, 150, 6, "z_raw08.png"],
	["raw10_4.94s.png", 1150, 545, 130, 150, 6, "z_raw10.png"],
	["raw12_5.93s.png", 1150, 545, 130, 150, 6, "z_raw12.png"],
	["raw17_8.4s.png", 1150, 545, 130, 150, 6, "z_raw17.png"],
	["raw21_10.38s.png", 1150, 545, 130, 150, 6, "z_raw21.png"],
	["raw24_11.87s.png", 1150, 545, 130, 150, 6, "z_raw24.png"],
	["raw30_14.83s.png", 1150, 545, 130, 150, 6, "z_raw30.png"],
]


func _init() -> void:
	for j in JOBS:
		var f: String = j[0]
		var img := Image.new()
		var err := img.load(SRC + f)
		if err != OK:
			print("读不到 ", f, " err=", err)
			continue
		var rect := Rect2i(int(j[1]), int(j[2]), int(j[3]), int(j[4]))
		rect = rect.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		if rect.size.x <= 0 or rect.size.y <= 0:
			print("裁切框超界 ", f)
			continue
		var crop := img.get_region(rect)
		var k: int = int(j[5])
		crop.resize(crop.get_width() * k, crop.get_height() * k, Image.INTERPOLATE_NEAREST)
		var out: String = DST + str(j[6])
		crop.save_png(out)
		print("出 ", out, "  ", crop.get_width(), "x", crop.get_height())
	quit()
