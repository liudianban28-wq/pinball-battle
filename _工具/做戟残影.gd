extends SceneTree
# 把黄金三叉戟精灵染成「冰蓝色金属残影」，做法照参考包的 canvas 'color' 混合：
#   只换色相与饱和度、保留原来的明暗（HSL 的 L 不变），
#   不能用普通相乘 —— 金色(R高B低) × 青色 = 橄榄绿，那是脏的。
#   godot --headless --path . --script res://_工具/做戟残影.gd

const SRC := "res://balls/art/fx/fx_trident_sharp.png"
const DST := "res://balls/art/fx/fx_trident_ghost.png"
const HUE_G := 0.735      # 196° 色相在 min→max 之间的位置（青 180 → 蓝 240 走 26.7%）


func _init() -> void:
	var img := Image.new()
	if img.load(ProjectSettings.globalize_path(SRC)) != OK:
		print("读不到 ", SRC)
		quit()
		return
	img.convert(Image.FORMAT_RGBA8)
	var w: int = img.get_width()
	var h: int = img.get_height()
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			if c.a < 0.012:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var mx: float = maxf(c.r, maxf(c.g, c.b))
			var mn: float = minf(c.r, minf(c.g, c.b))
			var l: float = (mx + mn) * 0.5
			# 暗部提一点，残影叠在深色台面上才不会整片消失
			l = pow(clampf(l, 0.0, 1.0), 0.80) * 1.06
			var ch: float = minf(l, 1.0 - l)
			var hi: float = clampf(l + ch, 0.0, 1.0)
			var lo: float = clampf(l - ch, 0.0, 1.0)
			img.set_pixel(x, y, Color(lo, lo + (hi - lo) * HUE_G, hi, c.a))
	var out: String = ProjectSettings.globalize_path(DST)
	if img.save_png(out) != OK:
		print("写不出 ", out)
	else:
		print("出残影贴图 ", out, "  ", w, "x", h)
	quit()
