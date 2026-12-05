extends RefCounted

# ═══════════════════════════════════════════════════════════════
#  球 图 鉴 · 2.0（2026-11-24 重做）
#
#  旧版是「一长条卡片往下滚」：23 个球要滚很久，找不到人，也没法比较。
#  这一版改成「列表 + 详情」两级：
#    · 宽屏：左边球列表常驻，右边详情随时换（像文档站的侧边栏）
#    · 竖屏：先看列表，点一个球进详情，返回键回列表
#
#  ⚠ 内容全部【自动生成】，不手写：
#    介绍 = ball.codex_intro()，要点 = ball.codex_points()，
#    数值 = 球身上真实的属性，技能参数 = param_defs() 里的 group 分组。
#    以后加新球 / 加新参数组，图鉴自动跟上，这个文件不用动。
#
#  ⚠ 数值取「场上正在用的那个球」，没有就用脚本默认值 —— 跟旧版口径一致，
#    因为玩家在参数页调过的值才是真值（项目铁律 3）。
# ═══════════════════════════════════════════════════════════════

# ── C 版配色（跟换肤后的界面同一套 token）
const C_BG := Color("#0b1014")
const C_PANEL := Color("#172028")
const C_PANEL2 := Color("#1e2831")
const C_LINE := Color("#243038")
const C_TEXT := Color("#f4f8f7")
const C_SUB := Color("#8b99a0")
const C_DIM := Color("#5a666d")
const C_ACCENT := Color("#d8f04a")
const C_DMG := Color("#ff5a4d")

const SIDE_W := 400.0        # 宽屏时左栏宽度
const ICON_ROW := 76.0       # 列表行里的球图标尺寸
const ICON_BIG := 132.0      # 详情页大图标

var m = null                 # main.gd 实例
var cur_script = null        # 当前看详情的球脚本；null = 列表页
var filter_group := ""       # "" 全部 / "特种球" / "精英球"
var _open_groups := {}       # 参数折叠组展开状态（跨页面记住）
var _root: VBoxContainer = null
var is_wide := false         # 宽屏版式（左列表常驻）。m.wide 的副本，
                             # 单独留一份是为了能靠调试开关强制走竖版


func _init(main_ref) -> void:
	m = main_ref
	# --codex-narrow：窗口拉不窄时也能看竖版
	is_wide = m.wide and not ("--codex-narrow" in OS.get_cmdline_user_args())


# ── 入口：建整页骨架，然后按当前状态填内容
func build() -> void:
	var margin: MarginContainer = m._page_margin(56)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 18)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(root)
	_root = root
	_refresh()


func _refresh() -> void:
	if _root == null or not is_instance_valid(_root):
		return
	_clear(_root)
	_build_head()
	_root.add_child(m._line())
	_build_body()


# ── 顶栏：标题 + 数量 + 返回
func _build_head() -> void:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 18)
	_root.add_child(head)

	# 竖屏进详情才需要「‹」提示能回去；宽屏左栏一直在，不用
	var title := "球 图 鉴"
	if cur_script != null and not is_wide:
		title = "‹　球 图 鉴"
	var t: Label = m._label(title, 46, C_TEXT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(t)

	var n := 0
	for s in m.BALL_TYPES:
		if _pass(s):
			n += 1
	var cnt: Label = m._label("%d 种" % n, 24, C_SUB)
	cnt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(cnt)

	# 竖屏的详情页：这里给一个「回列表」；宽屏左栏常驻，不需要
	if cur_script != null and not is_wide:
		var lb: Button = m._ghost_btn("‹ 列表", 24)
		lb.custom_minimum_size = Vector2(140, 64)
		lb.pressed.connect(func() -> void:
			cur_script = null
			_refresh())
		head.add_child(lb)

	var back: Button = m._ghost_btn("‹ 返回", 26)
	back.custom_minimum_size = Vector2(170, 64)
	back.pressed.connect(m._open_setup)
	head.add_child(back)


# ── 主体：宽屏两栏 / 竖屏单栏
func _build_body() -> void:
	if is_wide:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 20)
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_root.add_child(row)
		row.add_child(_make_list_panel())
		var right := PanelContainer.new()
		right.add_theme_stylebox_override("panel", _box(C_PANEL, 12))
		right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		right.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_child(right)
		var rp := MarginContainer.new()
		for side in ["left", "right", "top", "bottom"]:
			rp.add_theme_constant_override("margin_" + side, 26)
		right.add_child(rp)
		rp.add_child(_make_right())
	else:
		var host := Control.new()
		host.size_flags_vertical = Control.SIZE_EXPAND_FILL
		host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_root.add_child(host)
		var one: Control = _make_list_panel() if cur_script == null else _make_right()
		one.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		host.add_child(one)


# 宽屏右栏：没选球时给一张「随便挑一个」的提示，选了就出详情
func _make_right() -> Control:
	if cur_script == null:
		var hint: Label = m._label("← 左边挑一个球看看", 30, C_DIM)
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hint.size_flags_vertical = Control.SIZE_EXPAND_FILL
		return hint
	return _make_detail(cur_script)


# ═══════════════════════════════════════════════════════════════
#  左栏：分类筛选 + 球列表
# ═══════════════════════════════════════════════════════════════

func _make_list_panel() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(C_PANEL, 12))
	if is_wide:
		panel.custom_minimum_size = Vector2(SIDE_W, 0)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if not is_wide:
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 18)
	panel.add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	pad.add_child(col)

	# ── 分类筛选
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	col.add_child(tabs)
	var opts := [["全部", ""], [m.BALL_GROUP_SPECIAL, m.BALL_GROUP_SPECIAL], [m.BALL_GROUP_ELITE, m.BALL_GROUP_ELITE]]
	for o in opts:
		var label: String = o[0]
		var key: String = o[1]
		var on: bool = filter_group == key
		var btn: Button = m._solid_btn(label, 21) if on else m._ghost_btn(label, 21)
		btn.custom_minimum_size = Vector2(0, 48)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void:
			filter_group = key
			if cur_script != null and not _pass(cur_script):
				cur_script = null
			_refresh())
		tabs.add_child(btn)

	col.add_child(m._line())

	# ── 球列表
	var scroll: ScrollContainer = m._register_scroll(ScrollContainer.new())
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	var shown := 0
	for s in m.BALL_TYPES:
		if not _pass(s):
			continue
		list.add_child(_make_row(s))
		shown += 1
	if shown == 0:
		list.add_child(m._label("这一类里还没有球", 24, C_DIM))

	var tail := Control.new()
	tail.custom_minimum_size = Vector2(0, 12)
	list.add_child(tail)
	return panel


# 列表里的一行：球图标 + 名字 + 分类/基础数值小字
func _make_row(s) -> Control:
	var b = _ball_of(s)
	var on: bool = cur_script != null and cur_script.resource_path == s.resource_path

	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 88)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_NONE

	var bg: Color = C_PANEL2 if on else C_BG
	btn.add_theme_stylebox_override("normal", _box(bg, 6))
	btn.add_theme_stylebox_override("hover", _box(Color("#1e2831"), 6))
	btn.add_theme_stylebox_override("pressed", _box(C_LINE, 6))
	var fo := _box(bg, 6)
	fo.set_border_width_all(2)
	fo.border_color = C_ACCENT if on else Color(0, 0, 0, 0)
	btn.add_theme_stylebox_override("focus", fo)
	# 选中态给左边一条荧光条
	if on:
		var accent := ColorRect.new()
		accent.color = C_ACCENT
		accent.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
		accent.offset_right = 4
		accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(accent)

	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 14
	row.offset_right = -14
	row.offset_top = 6
	row.offset_bottom = -6
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(row)

	var ic := Control.new()
	ic.custom_minimum_size = Vector2(ICON_ROW, ICON_ROW)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m._paint_ball_icon(ic, b)
	row.add_child(ic)

	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 2)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(info)

	var nm: Label = m._label(b.display_name, 25, C_ACCENT if on else C_TEXT)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(nm)

	var sub_txt := "%s　血 %s" % [m._ball_group_of(s), m._fmt(b.max_hp)]
	var sub: Label = m._label(sub_txt, 18, C_SUB)
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(sub)

	btn.pressed.connect(func() -> void:
		cur_script = s
		_refresh())
	return btn


# ═══════════════════════════════════════════════════════════════
#  详情页
# ═══════════════════════════════════════════════════════════════

func _make_detail(s) -> Control:
	var b = _ball_of(s)

	var scroll: ScrollContainer = m._register_scroll(ScrollContainer.new())
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 20)
	scroll.add_child(col)

	# ── 头：大图标 + 名字 + 分类徽章
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 24)
	col.add_child(head)

	var ic := Control.new()
	ic.custom_minimum_size = Vector2(ICON_BIG, ICON_BIG)
	ic.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	m._paint_ball_icon(ic, b)
	head.add_child(ic)

	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 8)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(info)

	var nm: Label = m._label(b.display_name, 44, C_TEXT)
	info.add_child(nm)

	var tags := HBoxContainer.new()
	tags.add_theme_constant_override("separation", 8)
	info.add_child(tags)
	tags.add_child(_badge(m._ball_group_of(s), C_ACCENT))

	# ── 基础数值
	col.add_child(_stat_grid(b))

	# ── 介绍
	var intro: String = b.codex_intro()
	if intro != "":
		col.add_child(_section_title("定 位"))
		var il: Label = m._label(intro, 25, Color("#c2cdd0"))
		il.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		il.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(il)

	# ── 机制要点
	#   ⚠ 两种写法都收：字符串，或 {"title","text","color"} 字典。
	#   海皇那类机制复杂的球用字典（能给小标题和配色），别的球还是纯字符串，
	#   以前这里只认字符串，字典会被 str() 成一整坨 { "title": ... } 贴到页面上
	var pts: Array = b.codex_points()
	if pts.size() > 0:
		col.add_child(_section_title("机 制"))
		for p in pts:
			var line := HBoxContainer.new()
			line.add_theme_constant_override("separation", 10)
			line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var pcol: Color = C_ACCENT
			var body: String = ""
			if p is Dictionary:
				body = str(p.get("text", ""))
				if p.get("color") != null:
					pcol = p["color"]
				var ttl: String = str(p.get("title", ""))
				if ttl != "":
					var dot2: Label = m._label("·", 23, pcol)
					dot2.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
					line.add_child(dot2)
					var tl: Label = m._label(ttl, 23, pcol)
					tl.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
					line.add_child(tl)
					var sl: Label = m._label("｜", 23, Color("#3c4648"))
					sl.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
					line.add_child(sl)
			else:
				body = str(p)
				var dot: Label = m._label("·", 23, pcol)
				dot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
				line.add_child(dot)
			var pl: Label = m._label(body, 23, Color("#a8b0af"))
			pl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			pl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_child(pl)
			col.add_child(line)

	# ── 技能 / 参数（按 group 折叠）
	var groups := _param_groups(b)
	if not groups.is_empty():
		col.add_child(_section_title("技 能 参 数"))
		var hint: Label = m._label("下面是这个球现在用的数值，点标题展开。改数值请去参数页。", 20, C_DIM)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(hint)
		for gname in groups:
			col.add_child(_group_block(gname, groups[gname]))

	var tail := Control.new()
	tail.custom_minimum_size = Vector2(0, 20)
	col.add_child(tail)
	return scroll


# 六格基础数值。宽屏右栏很宽，排 6 列一行铺满；竖屏排 3 列两行
func _stat_grid(b) -> Control:
	var grid := GridContainer.new()
	grid.columns = 6 if is_wide else 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var mass_txt: String = "∞" if b.infinite_mass else m._fmt(b.mass)
	var items := [
		["半径", m._fmt(b.radius_for_save())],
		["血量", m._fmt(b.max_hp)],
		["移动速度", m._fmt(b.travel_speed)],
		["质量", mass_txt],
		["碰撞伤害", m._fmt(b.contact_damage)],
		["队伍", m.team_name(b.team)],
	]
	for it in items:
		var cell := PanelContainer.new()
		cell.add_theme_stylebox_override("panel", _box(C_PANEL2, 6))
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var pad := MarginContainer.new()
		for side in ["left", "right", "top", "bottom"]:
			pad.add_theme_constant_override("margin_" + side, 12)
		cell.add_child(pad)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 2)
		pad.add_child(v)
		var k: Label = m._label(it[0], 18, C_DIM)
		v.add_child(k)
		var val: Label = m._label(it[1], 28, C_TEXT)
		v.add_child(val)
		grid.add_child(cell)
	return grid


func _section_title(txt: String) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var bar := ColorRect.new()
	bar.color = C_ACCENT
	bar.custom_minimum_size = Vector2(4, 22)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(bar)
	var l: Label = m._label(txt, 26, C_TEXT)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	return h


func _badge(txt: String, col: Color) -> Control:
	var p := PanelContainer.new()
	var sb := _box(Color(col.r, col.g, col.b, 0.14), 4)
	sb.set_border_width_all(1)
	sb.border_color = Color(col.r, col.g, col.b, 0.5)
	p.add_theme_stylebox_override("panel", sb)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 12)
	pad.add_theme_constant_override("margin_right", 12)
	pad.add_theme_constant_override("margin_top", 4)
	pad.add_theme_constant_override("margin_bottom", 4)
	p.add_child(pad)
	pad.add_child(m._label(txt, 19, col))
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return p


# 一个可折叠的参数组
func _group_block(gname: String, rows: Array) -> Control:
	var holder := VBoxContainer.new()
	holder.add_theme_constant_override("separation", 8)
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var open: bool = bool(_open_groups.get(gname, false))

	var head := Button.new()
	head.toggle_mode = true
	head.button_pressed = open
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.custom_minimum_size = Vector2(0, 50)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_theme_font_size_override("font_size", 23)
	head.add_theme_color_override("font_color", C_ACCENT)
	head.add_theme_color_override("font_hover_color", C_ACCENT)
	head.add_theme_color_override("font_pressed_color", C_ACCENT)
	head.add_theme_stylebox_override("normal", m._field_style(C_PANEL2))
	head.add_theme_stylebox_override("hover", m._field_style(C_LINE))
	head.add_theme_stylebox_override("pressed", m._field_style(C_BG))
	head.add_theme_stylebox_override("focus", m._field_style(C_PANEL2))
	holder.add_child(head)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 4)
	holder.add_child(body)

	for r in rows:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 16)
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var k: Label = m._label(r[0], 21, C_SUB)
		k.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(k)
		var v: Label = m._label(r[1], 22, C_TEXT)
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		v.custom_minimum_size = Vector2(110, 0)
		line.add_child(v)
		body.add_child(line)

	var paint := func(is_open: bool) -> void:
		head.text = (m.SYM_ARROW_OPEN if is_open else m.SYM_ARROW_CLOSED) + "　" + gname + "　%d 项" % rows.size()
		body.visible = is_open
		_open_groups[gname] = is_open
	head.pressed.connect(func() -> void: paint.call(head.button_pressed))
	paint.call(open)
	return holder


# ═══════════════════════════════════════════════════════════════
#  数据小工具
# ═══════════════════════════════════════════════════════════════

# 脚本 → 实例。优先拿场上正在用的那个（带玩家调过的值），没有就现造一个
func _ball_of(s):
	for x in m.players():
		var xs = x.get_script()
		if xs is Script and xs.resource_path == s.resource_path:
			return x
	return s.new()


func _pass(s) -> bool:
	if filter_group == "":
		return true
	return m._ball_group_of(s) == filter_group


# 把 param_defs 按 group 收成 {组名: [[标签, 值], ...]}，没有 group 的算「基础」
func _param_groups(b) -> Dictionary:
	var out := {}
	var base := []
	for def in b.param_defs():
		var key: String = str(def.get("key", ""))
		if key == "" or key == "display_name" or key == "color" or key == "team":
			continue
		var label: String = str(def.get("label", key))
		var val := _val_text(b, key, def)
		var g: String = str(def.get("group", ""))
		if g == "":
			base.append([label, val])
		else:
			if not out.has(g):
				out[g] = []
			out[g].append([label, val])
	# 「基础」放最后：技能组是玩家最想看的
	if not base.is_empty():
		out["基础属性"] = base
	return out


func _val_text(b, key: String, def: Dictionary) -> String:
	var v = b.get(key)
	if v == null:
		return "—"
	var t: String = str(def.get("type", "num"))
	if t == "bool":
		return "开" if bool(v) else "关"
	if t == "color":
		return str(v)
	if t == "text":
		return str(v)
	if v is float or v is int:
		return m._fmt(float(v))
	return str(v)


# 板体：底色 + 1px 描边 + 向下投影（视觉规范 §6.2）
#   ⚠ anti_aliasing 必开，否则圆角投影一圈锯齿
func _box(c: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(radius)
	sb.border_color = Color(1, 1, 1, 0.10)
	sb.set_border_width_all(1)
	sb.shadow_color = Color(0, 0, 0, 0.50)
	sb.shadow_size = 16
	sb.shadow_offset = Vector2(0, 6)
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 1.0
	return sb


func _clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()
