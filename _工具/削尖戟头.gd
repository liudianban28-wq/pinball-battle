extends SceneTree
# 真正改模型：把 fx_trident.png 三根齿末端的「竖翘平板」擦掉，就地重画成尖刃
#   三根齿的齿身量测结果（见 _工具/极坐标叉齿.gd）：
#     θ=-46°  齿身宽 37，板从 r=264 起（板长 33），齿身轴线比径向偏 +21°
#     θ=-22°  齿身宽 43，板从 r=312 起（板长 56），齿身轴线沿径向
#     θ= +2°  齿身宽 42，板从 r=268 起（板长 36），齿身轴线比径向偏 -21°
#   三根齿身近乎平行（这是正统三叉戟的造型），所以三个刃都朝右上，形成锋利的叉口
#   godot --headless --path . --script res://_工具/削尖戟头.gd

const SRC := "res://balls/art/fx/fx_trident.png"
const OUT := "res://balls/art/fx/fx_trident_sharp.png"
const PIV := Vector2(525.3, 216.2)

# [θ度, 刃根半径r, 齿身中心c, 齿身宽w, 刃长, 刃朝向度]
const TEETH := [
	[-46.0, 264.0, 11.5, 37.0, 53.0, -25.0],
	[-22.0, 312.0, -1.5, 43.0, 70.0, -22.0],
	[2.0, 268.0, -16.0, 42.0, 58.0, -18.6],
]

const SECTOR := 16.0      # 擦除扇区半角（度）
const OVERLAP := 5.0      # 刃根往齿身内侧多盖几像素，消灭接缝
const DARK_EDGE := 0.045   # 边缘压暗的宽度（重心坐标阈值）


func _init() -> void:
	var img := Image.new()
	if img.load(ProjectSettings.globalize_path(SRC)) != OK:
		print("读不到原图")
		quit()
		return
	img.convert(Image.FORMAT_RGBA8)
	var w: int = img.get_width()
	var h: int = img.get_height()
	print("原图 %dx%d" % [w, h])

	var out := img.duplicate()

	for tt in TEETH:
		var ang: float = tt[0]
		var cut_r: float = tt[1]
		var cut_c: float = tt[2]
		var cut_w: float = tt[3]
		var blen: float = tt[4]
		var bang: float = tt[5]

		var a: float = deg_to_rad(ang)
		var dir := Vector2(cos(a), sin(a))
		var nrm := Vector2(-dir.y, dir.x)

		# 刃根几何：垂直于「齿身轴线 bdir」（齿身是斜的，按径向切会切出倒钩）
		# 刃根往齿身内侧嵌 12px，让刃根被齿身包住
		var ba: float = deg_to_rad(bang)
		var bdir := Vector2(cos(ba), sin(ba))
		var perp := Vector2(-bdir.y, bdir.x)
		var root_r: float = cut_r - 12.0
		var hw: float = cut_w * 0.5
		var mid: Vector2 = PIV + dir * root_r + nrm * cut_c
		var A: Vector2 = mid - perp * hw
		var B: Vector2 = mid + perp * hw
		var C: Vector2 = PIV + dir * cut_r + nrm * cut_c + bdir * blen
		C.x = clampf(C.x, 2.0, float(w - 2))
		C.y = clampf(C.y, 2.0, float(h - 2))

		# ── ① 擦掉刃根平面之外的一切（切面=刃根平面，所以切完就能严丝合缝地接上）──
		var clear_cnt := 0
		for y in h:
			for x in w:
				if out.get_pixel(x, y).a <= 0.01:
					continue
				var p := Vector2(x, y)
				# 必须越过刃根平面
				if (p - mid).dot(bdir) <= 0.0:
					continue
				var v: Vector2 = p - PIV
				var dr: float = v.dot(dir)
				if dr < cut_r - 60.0 or dr > cut_r + blen + 40.0:
					continue
				var dc: float = v.dot(nrm)
				if absf(dc) > 100.0:
					continue
				if absf(rad_to_deg(atan2(dc, dr))) > SECTOR:
					continue
				out.set_pixel(x, y, Color(0, 0, 0, 0))
				clear_cnt += 1

		# ── ② 画尖刃 ──
		# 刃根颜色带：取齿身截面上的真实颜色（上亮下暗），横向拉伸到三角里
		var NB := 96
		var band: Array = []
		for i in NB:
			var t: float = float(i) / float(NB - 1)
			band.append(_sample(img, A.lerp(B, t) - bdir * 3.0))

		_fill_blade(out, A, B, C, band)

		print("θ=%6.1f°  刃根 r=%0.0f 宽%0.0f  刃长%0.0f 朝%0.1f°  尖(%0.1f,%0.1f)  擦%d px" % [
			ang, root_r, cut_w, blen, bang, C.x, C.y, clear_cnt])

	out.generate_mipmaps()
	var err: int = out.save_png(ProjectSettings.globalize_path(OUT))
	print("保存 %s  err=%d" % [OUT, err])
	quit()


# 取样：偏到透明就小范围找最近的实心像素
func _sample(img: Image, q: Vector2) -> Color:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var qq := Vector2(clampf(q.x, 0.0, float(w - 1)), clampf(q.y, 0.0, float(h - 1)))
	if img.get_pixel(int(qq.x), int(qq.y)).a > 0.5:
		return img.get_pixel(int(qq.x), int(qq.y))
	for rad in [2, 4, 6, 9, 13]:
		for k in 12:
			var ang2: float = TAU * float(k) / 12.0
			var p: Vector2 = qq + Vector2(cos(ang2), sin(ang2)) * float(rad)
			if p.x >= 0 and p.y >= 0 and p.x < w and p.y < h:
				if img.get_pixel(int(p.x), int(p.y)).a > 0.5:
					return img.get_pixel(int(p.x), int(p.y))
	return Color(0.72, 0.62, 0.13, 1.0)


# 填充三角形：横向取刃根颜色 + 中央亮脊 + 边缘压暗
func _fill_blade(img: Image, A: Vector2, B: Vector2, C: Vector2, band: Array) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var x0: int = clampi(int(floor(minf(A.x, minf(B.x, C.x)))) - 2, 0, w - 1)
	var x1: int = clampi(int(ceil(maxf(A.x, maxf(B.x, C.x)))) + 2, 0, w - 1)
	var y0: int = clampi(int(floor(minf(A.y, minf(B.y, C.y)))) - 2, 0, h - 1)
	var y1: int = clampi(int(ceil(maxf(A.y, maxf(B.y, C.y)))) + 2, 0, h - 1)

	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var p := Vector2(x + 0.5, y + 0.5)
			var bc := _bary(p, A, B, C)
			if bc.x < -0.004 or bc.y < -0.004 or bc.z < -0.004:
				continue
			# t = 在刃根 A→B 上的横向位置
			var t: float = clampf(bc.y / maxf(bc.x + bc.y, 0.0001), 0.0, 1.0)
			var col: Color = band[clampi(int(t * (band.size() - 1)), 0, band.size() - 1)]
			# 中央亮脊（t 靠近 0.5 = 齿身中棱）
			var spine: float = 1.0 - smoothstep(0.02, 0.30, absf(t - 0.5))
			col = col.lightened(0.10 * spine)
			# 越靠近尖越暗一点点，出体积
			col = col.darkened(0.06 + 0.12 * (1.0 - bc.x))
			# 两条斜边压暗（暗描边），但刃根那条边不压 —— 否则出现焊接接缝
			if bc.y < DARK_EDGE or bc.x < DARK_EDGE:
				col = col.darkened(0.30)
			col.a = 1.0
			img.set_pixel(x, y, col)


func _bary(p: Vector2, A: Vector2, B: Vector2, C: Vector2) -> Vector3:
	var v0: Vector2 = B - A
	var v1: Vector2 = C - A
	var v2: Vector2 = p - A
	var d00: float = v0.dot(v0)
	var d01: float = v0.dot(v1)
	var d11: float = v1.dot(v1)
	var d20: float = v2.dot(v0)
	var d21: float = v2.dot(v1)
	var den: float = d00 * d11 - d01 * d01
	if absf(den) < 0.000001:
		return Vector3(-1, -1, -1)
	var vv: float = (d11 * d20 - d01 * d21) / den
	var ww: float = (d00 * d21 - d01 * d20) / den
	return Vector3(1.0 - vv - ww, vv, ww)
