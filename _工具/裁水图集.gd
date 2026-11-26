extends SceneTree
# 把水特效图集裁成「只留用到的行」再降一半分辨率 —— 原图 2048² ×2 张，显存 32MB，太贵
#   fx_water_slash : 8列×8行 256² 格，只用第 0-11 帧（第 0-1 行）
#   fx_water_impact: 8列×8行 256² 格，只用第 30-44 帧（第 3-5 行）
#   → 裁完 slash 1024×256（格 128²，2 行 = 帧 0-15）
#     impact 1024×384（格 128²，3 行 = 帧 24-47，用的时候减 24）
#   跑：godot --headless --path . --script res://_工具/裁水图集.gd

const SRC := "D:/新建文件夹/2026-11-08-20-54-25/_解包_水棍旋/交付-水棍旋特效/assets/"
const DST := "res://balls/art/fx/"
const CELL := 256


func _init() -> void:
	_cut("fx_water_slash_01.png", "fx_water_slash.png", 0, 2)
	_cut("fx_water_impact_01.png", "fx_water_impact.png", 3, 3)
	quit()


func _cut(src_name: String, dst_name: String, row0: int, rows: int) -> void:
	var img := Image.new()
	if img.load(SRC + src_name) != OK:
		print("读不到 ", src_name)
		return
	var h: int = CELL * rows
	var region := img.get_region(Rect2i(0, row0 * CELL, img.get_width(), h))
	# 降一半：格子 128²，水膜显示出来也就 240px，配合模糊看不出来
	region.resize(region.get_width() / 2, h / 2, Image.INTERPOLATE_LANCZOS)
	region.save_png(ProjectSettings.globalize_path(DST + dst_name))
	print("出 %s  %dx%d  （%d 行，格 %d²）" % [
		dst_name, region.get_width(), region.get_height(), rows, CELL / 2])
