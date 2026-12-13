extends SceneTree
# 把截图里的初雪头部抠出来：裁切 → 从四边泛洪去掉浅蓝灰背景 → 扔掉碎块 → 边缘羽化
# 用法：godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/抠初雪头.gd"
# 产物：res://textures/初雪_head.png

const SRC := "C:/Users/liudianban/Pictures/Screenshots/屏幕截图 2026-12-13 221330.png"
const OUT := "res://textures/初雪_head.png"

const CX := 100      # 裁切起点 x
const CY := 40       # 裁切起点 y
const CW := 170      # 裁切宽
const CH := 210      # 裁切高
# ⚠ 窗口必须把整个头部轮廓（含辫子）包进来：只要角色有地方被窗口切到，
#   泛洪就会从那个缺口灌进头发里，把浅色发丝一起当背景删掉
const KEEP_MIN := 48  # 小于这么多像素的连通块当碎渣扔掉


func _initialize() -> void:
	var img := Image.new()
	var err := img.load(SRC)
	if err != OK:
		print("读图失败: ", err)
		quit(1)
		return
	print("原图 %dx%d" % [img.get_width(), img.get_height()])
	img.convert(Image.FORMAT_RGBA8)
	img = img.get_region(Rect2i(CX, CY, CW, CH))

	var w: int = img.get_width()
	var h: int = img.get_height()
	var n: int = w * h

	# ── ① 背景判定：截图底色是「浅蓝灰网点」，从 0.62 到 0.93 都有，
	#    所以门槛不能照白底来卡；靠【够亮 + 不艳】+ 连通性兜住（主体被深色描边围住）
	var mx_thr := 0.55
	var sat_thr := 0.165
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
		if not (mx > mx_thr and (mx - mn) < sat_thr):
			continue
		removed[idx] = 1
		stack.append(Vector2i(p.x + 1, p.y))
		stack.append(Vector2i(p.x - 1, p.y))
		stack.append(Vector2i(p.x, p.y + 1))
		stack.append(Vector2i(p.x, p.y - 1))

	var rm_cnt := 0
	for i in n:
		if removed[i] == 1:
			rm_cnt += 1
	print("去掉背景 %d / %d 像素（%.0f%%）" % [rm_cnt, n, 100.0 * float(rm_cnt) / float(n)])

	# ── ② 连通块：扔掉碎渣（描边圈住的网点、裁切带进来的小块），
	#    留下所有成规模的块 —— 头部被描边切成脸/头发/耳朵好几块，只留最大那块会缺半边
	var label := PackedByteArray()
	label.resize(n)
	label.fill(0)
	var sizes: Array = [0]
	var cur_id := 0
	for i in n:
		if removed[i] == 1 or label[i] != 0:
			continue
		cur_id += 1
		var size := 0
		var st: Array = [i]
		label[i] = cur_id
		while not st.is_empty():
			var q: int = st.pop_back()
			size += 1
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
				label[ni] = cur_id
				st.append(ni)
		sizes.append(size)

	var keepmask := PackedByteArray()
	keepmask.resize(n)
	keepmask.fill(0)
	var kept := 0
	for i in n:
		if removed[i] == 0 and label[i] > 0 and int(sizes[label[i]]) >= KEEP_MIN:
			keepmask[i] = 1
	for cid in range(1, cur_id + 1):
		if int(sizes[cid]) >= KEEP_MIN:
			kept += 1
	print("连通块 %d 个，留下 %d 个（≥%d 像素）" % [cur_id, kept, KEEP_MIN])

	# ── ③ 写 alpha：主体实心，去掉的部分透明，边缘按「离透明有多近」羽化
	var out := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var idx: int = y * w + x
			var c: Color = img.get_pixel(x, y)
			if keepmask[idx] == 0:
				out.set_pixel(x, y, Color(c.r, c.g, c.b, 0.0))
				continue
			var near := 0
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if nx < 0 or ny < 0 or nx >= w or ny >= h:
					near = 3
					break
				if keepmask[ny * w + nx] == 0:
					near = maxi(near, 1)
			var a := 1.0
			if near == 1:
				a = 0.45
			elif near == 3:
				a = 0.0
			out.set_pixel(x, y, Color(c.r, c.g, c.b, a))

	# ── ④ 自动裁到不透明范围，四周留 2px
	var used := out.get_used_rect()
	if used.size.x > 0 and used.size.y > 0:
		var pad := 2
		var rx: int = maxi(used.position.x - pad, 0)
		var ry: int = maxi(used.position.y - pad, 0)
		var rw: int = mini(used.size.x + pad * 2, w - rx)
		var rh: int = mini(used.size.y + pad * 2, h - ry)
		out = out.get_region(Rect2i(rx, ry, rw, rh))
		print("裁到 %dx%d（原裁切 %dx%d）" % [out.get_width(), out.get_height(), w, h])

	var e2 := out.save_png(OUT)
	print("写出 %s → %s（%dx%d）" % [OUT, "OK" if e2 == OK else str(e2), out.get_width(), out.get_height()])
	quit(0)
