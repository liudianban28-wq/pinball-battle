extends SceneTree
# 临时自检：图鉴页的交互（点行 → 详情，切筛选，回列表）
# 跑法：godot --headless --path <proj> --script res://_工具/自检_图鉴.gd -- --save=user://_自检_图鉴.json

func _all_buttons(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is Button:
			out.append(c)
		_all_buttons(c, out)


func _init() -> void:
	var scene: PackedScene = load("res://main.tscn")
	var m = scene.instantiate()
	root.add_child(m)
	await process_frame
	await process_frame
	m._open_codex()
	await process_frame
	var c = m.codex_page
	print("[1] 打开图鉴 OK，当前 cur_script=%s" % str(c.cur_script))

	# ── 点第一行（列表行是用子节点拼的，text 为空，靠行高 88 认出来）
	var btns := []
	_all_buttons(c._root, btns)
	print("[2] 页面按钮共 %d 个" % btns.size())
	var row_btn: Button = null
	for b in btns:
		if is_equal_approx(b.custom_minimum_size.y, 88.0):
			row_btn = b
			break
	if row_btn == null:
		print("[!] 没找到第一行按钮")
		quit(1)
		return
	row_btn.pressed.emit()
	await process_frame
	print("[3] 点行后 cur_script=%s   （应为钢卷球）" % str(c.cur_script.new().display_name if c.cur_script else "null"))

	# ── 切到「特种球」筛选：应只剩 SPECIAL_BALL_PATHS 里登记且在球库里的那些
	c.cur_script = null
	c.filter_group = m.BALL_GROUP_SPECIAL
	c._refresh()
	await process_frame
	var n_special := 0
	for s in m.BALL_TYPES:
		if c._pass(s):
			n_special += 1
	var want_special := 0
	for p in m.SPECIAL_BALL_PATHS:
		var sc = load(p)
		if sc != null and m.BALL_TYPES.has(sc):
			want_special += 1
	print("[4] 特种球筛选后剩 %d 个（应为 %d）%s" % [n_special, want_special, "OK" if n_special == want_special else " FAIL"])

	# ── 回全部，再清空详情
	c.filter_group = ""
	c._refresh()
	await process_frame
	print("[5] 回全部 OK")

	# ── 每个球都过一遍详情页，看有没有哪颗球炸
	var bad := []
	for i in m.BALL_TYPES.size():
		c.cur_script = m.BALL_TYPES[i]
		c._refresh()
		await process_frame
		var nm: String = str(c.cur_script.new().display_name)
		if not is_instance_valid(c._root):
			bad.append(nm)
	print("[6] %d 个球详情全部遍历，出错 %d 个 %s" % [m.BALL_TYPES.size(), bad.size(), str(bad)])

	quit(0 if bad.is_empty() else 1)
