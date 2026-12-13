extends SceneTree
# 从视频帧里抠初雪的头像：
#   ① 裁头部 → ② 把盖在额前的黑色菱形（游戏 UI 图标）用头发色补掉
#   → ③ 从四边泛洪去掉冰洞背景 → ④ 扔碎块 → ⑤ 羽化 + 裁边
# 用法：godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/抠初雪头_视频.gd"

const SRC := "D:/我的项目/弹球对战/_素材临时/帧_近景.png"
const OUT := "res://textures/初雪_head.png"
const CX := 228
const CY := 228
const CW := 282
const CH := 292
const KEEP_MIN := 40


func _initialize() -> void:
	var img := Image.new()
	var err := img.load(SRC)
	if err != OK:
		print("读图失败 ", err)
		quit(1)
		return
	img.convert(Image.FORMAT_RGBA8)
	img = img.get_region(Rect2i(CX, CY, CW, CH))
	var w: int = img.get_width()
	var h: int = img.get_height()
	var n: int = w * h

	# ── ① 找那块黑菱形：多数像素近纯黑，且在上半部
	var minx := 99999
	var miny := 99999
	var maxx := -1
	var maxy := -1
	var dark_cnt := 0
	for y in h:
		for x in w:
			var c: Color = img.get_pixel(x, y)
			var mx: float = maxf(c.r, maxf(c.g, c.b))
			if mx < 0.14 and y < int(h * 0.55):
				dark_cnt += 1
				minx = mini(minx, x)
				miny = mini(miny, y)
				maxx = maxi(maxx, x)
				maxy = maxi(maxy, y)
	print("黑块像素 %d，包围盒 (%d,%d)-(%d,%d)" % [dark_cnt, minx, miny, maxx, maxy])

	# ── ② 用周围头发色把那块填掉（只填包围盒内够黑的像素，别糊到描边上）
	if dark_cnt > 400 and maxx > minx:
		var acc := Color(0, 0, 0, 1)
		var cnt := 0
		for y in range(miny, maxy + 1):
			for x in range(minx - 14, maxx + 15):
				if x < 0 or x >= w:
					continue
				if x >= minx - 6 and x <= maxx + 6:
					continue
				acc += img.get_pixel(x, y)
				cnt += 1
		var hair := Color(acc.r, acc.g, acc.b, 1.0)
		if cnt > 0:
			hair = Color(acc.r / float(cnt), acc.g / float(cnt), acc.b / float(cnt), 1.0)
		print("补色 %s（取样 %d）" % [hair, cnt])
		for y in range(miny - 1, maxy + 2):
			for x in range(minx - 1, maxx + 2):
				if x < 0 or y < 0 or x >= w or y >= h:
					continue
				var c2: Color = img.get_pixel(x, y)
				var mx2: float = maxf(c2.r, maxf(c2.g, c2.b))
				if mx2 < 0.34:
					img.set_pixel(x, y, hair)

	# ── ③ 背景：冰洞是浅蓝白，泛洪去掉（人物有深色描边围着，灌不进去）
	var removed := PackedByteArray()
	removed.resize(n)
	removed.fill(0)
	var stack: Array = []
	for x in w:
		stack.append(Vector2i(x, 0))
		stack.append(Vector2i(x, h - 1))
	for y in h:
		stack.append(Vector2i(0, y))
		stack.append(Vector2i(w - 1, y))
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		if p.x < 0 or p.y < 0 or p.x >= w or p.y >= h:
			continue
		var idx: int = p.y * w + p.x
		if removed[idx] == 1:
			continue
		var c: Color = img.get_pixel(p.x, p.y)
		var mx: float = maxf(c.r, maxf(c.g, c.b))
		var mn: float = minf(c.r, minf(c.g, c.b))
		if not (mx > 0.52 and (mx - mn) < 0.22):
			continue
		removed[idx] = 1
		stack.append(Vector2i(p.x + 1, p.y))
		stack.append(Vector2i(p.x - 1, p.y))
		stack.append(Vector2i(p.x, p.y + 1))
		stack.append(Vector2i(p.x, p.y - 1))

	var rm := 0
	for i in n:
		if removed[i] == 1:
			rm += 1
	print("去掉背景 %d / %d（%.0f%%）" % [rm, n, 100.0 * float(rm) / float(n)])

	# ── ④ 连通块：小碎块扔掉
	var label := PackedByteArray()
	label.resize(n)
	label.fill(0)
	var sizes: Array = [0]
	var cur := 0
	for i in n:
		if removed[i] == 1 or label[i] != 0:
			continue
		cur += 1
		var sz := 0
		var st: Array = [i]
		label[i] = cur
		while not st.is_empty():
			var q: int = st.pop_back()
			sz += 1
			var qx: int = q % w
			var qy: int = int(q / w)
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx: int = qx + d.x
				var ny: int = qy + d.y
				if nx < 0 or ny < 0 or nx >= w or ny >= h:
					continue
				var ni: int = ny * w + nx
				if removed[ni] == 1 or label[ni] != 0:
					continue
				label[ni] = cur
				st.append(ni)
		sizes.append(sz)

	var keep := PackedByteArray()
	keep.resize(n)
	keep.fill(0)
	for i in n:
		if removed[i] == 0 and label[i] > 0 and int(sizes[label[i]]) >= KEEP_MIN:
			keep[i] = 1

	# ── ⑤ alpha + 羽化
	var out := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var idx: int = y * w + x
			var c: Color = img.get_pixel(x, y)
			if keep[idx] == 0:
				out.set_pixel(x, y, Color(c.r, c.g, c.b, 0.0))
				continue
			var near := 0
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if nx < 0 or ny < 0 or nx >= w or ny >= h:
					near = 3
					break
				if keep[ny * w + nx] == 0:
					near = maxi(near, 1)
			var a := 1.0
			if near == 1:
				a = 0.45
			elif near == 3:
				a = 0.0
			out.set_pixel(x, y, Color(c.r, c.g, c.b, a))

	var used := out.get_used_rect()
	if used.size.x > 0:
		var pad := 2
		var rx: int = maxi(used.position.x - pad, 0)
		var ry: int = maxi(used.position.y - pad, 0)
		var rw: int = mini(used.size.x + pad * 2, w - rx)
		var rh: int = mini(used.size.y + pad * 2, h - ry)
		out = out.get_region(Rect2i(rx, ry, rw, rh))

	var e2 := out.save_png(OUT)
	print("写出 %s → %s（%dx%d）" % [OUT, "OK" if e2 == OK else str(e2), out.get_width(), out.get_height()])
	quit(0)
