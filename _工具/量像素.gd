extends SceneTree
# 量像素：别问眼睛，直接看 RGB
#   godot --headless --path . --script res://_工具/量像素.gd

const IMG := "D:/我的项目/弹球对战/_工具/_tmp/三叉戟_旋转.png"

# [标签, x, y]（截图坐标系 2560x1600；球心约 (872,770)，1 游戏单位约 1.44 像素）
const PTS := [
	["球面 对照", 872, 770],
	["扇带内沿 r140", 966, 675],
	["扇带中 r180", 999, 643],
	["扇带外沿 r215", 1024, 618],
	["扇带外 r250", 1049, 593],
	["空白对照", 400, 1300],
]


func _init() -> void:
	var img := Image.new()
	if img.load(IMG) != OK:
		print("读不到")
		quit()
		return
	for p in PTS:
		var c: Color = img.get_pixel(int(p[1]), int(p[2]))
		print("%-16s (%d,%d)  rgb %.3f %.3f %.3f" % [p[0], int(p[1]), int(p[2]), c.r, c.g, c.b])
	quit()
