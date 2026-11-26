extends SceneTree

# 临时看图工具：把出图裁一块放大，方便肉眼验收
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/_裁剪.gd"
# 改 jobs 就能裁别的图（1080×1920）


func _initialize() -> void:
	# [文件名(不含 .png), 裁剪框]
	var jobs := [
		["mb_01_满能量", Rect2i(400, 660, 300, 300)],
		["mb_02_肘击瞬间", Rect2i(230, 600, 660, 440)],
		["mb_03_击退中", Rect2i(230, 600, 660, 440)],
		["mb_04_肘向墙面", Rect2i(230, 600, 660, 440)],
		["mb_05_撞墙", Rect2i(230, 600, 660, 440)],
	]
	for j in jobs:
		var n: String = j[0]
		var box: Rect2i = j[1]
		var p: String = "user://%s.png" % n
		var img: Image = Image.load_from_file(p)
		if img == null:
			print("[裁剪] 读不到 ", p)
			continue
		var sub: Image = img.get_region(box)
		sub.resize(box.size.x * 3, box.size.y * 3, Image.INTERPOLATE_NEAREST)
		sub.save_png("user://zoom_%s.png" % n)
		print("[裁剪] zoom_%s.png -> %s" % [n, str(sub.get_size())])
	quit(0)
