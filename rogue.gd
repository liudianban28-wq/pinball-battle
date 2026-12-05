extends RefCounted

# ═══════════════════════════════════════════════════════════════
#  肉 鸽 模 式 · 页面（2026-12-05 第一版）
#
#  照 codex.gd 的老路子：main.gd 把 self 塞进来，这里自己建整页，
#  战斗核心一行不碰。数值全在 rogue_data.gd 里，走 user://rogue.json。
#
#  四个视图：
#    list   关卡卡片墙 + 出战球选择
#    detail 某一关的敌人清单
#    pwd    管理密码（右上角「关卡编辑器」进）
#    editor 场景大小 / 敌人数量 / 敌人种类
#
#  ⚠⚠ 这里的任何修改都【只】写 rogue.json，绝不调 main._save_roster()
# ═══════════════════════════════════════════════════════════════

const RD := preload("res://rogue_data.gd")
const UIS := preload("res://ui_style.gd")

const PASSWORD := "219877"

const C_PANEL := Color("#172028")
const C_PANEL2 := Color("#1e2831")
const C_LINE := Color("#243038")
const C_TEXT := Color("#f4f8f7")
const C_SUB := Color("#8b99a0")
const C_DIM := Color("#5a666d")
const C_ACCENT := Color("#d8f04a")
const C_DANGER := Color("#ff5a4d")

const ARENA_CHOICES := [360.0, 440.0, 520.0, 600.0, 700.0, 800.0]

var m = null
var data = null

var view := "list"
var sel_level := 0
var edit_level := 0

var _root: VBoxContainer = null
var _pwd_text := ""
var _pwd_err := ""
var _hint := ""
var _pwd_back := "list"     # 密码页取消/退回时回哪一页（从详情页进来的要回详情页）


func _init(main_ref) -> void:
	m = main_ref


func build() -> void:
	data = RD.new()
	data.load_save()

	var margin: MarginContainer = m._page_margin(44)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 18)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(root)
	_root = root
	refresh()


# ═══════════════════════════════════════════════════════════════
#  重画整页
# ═══════════════════════════════════════════════════════════════

func refresh() -> void:
	if _root == null or not is_instance_valid(_root):
		return
	for c in _root.get_children():
		c.queue_free()

	_root.add_child(_header())
	_root.add_child(_line())

	match view:
		"list": _build_list()
		"detail": _build_detail()
		"pwd": _build_password()
		"editor": _build_editor()


func _header() -> Control:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(box)

	var t = m._label("肉 鸽 模 式", 52, C_TEXT)
	box.add_child(t)
	var sub = m._label(_subtitle(), 22, C_SUB)
	box.add_child(sub)

	if view == "list":
		var ed = m._ghost_btn("关卡编辑器", 22)
		ed.custom_minimum_size = Vector2(180, 64)
		ed.pressed.connect(func() -> void: _goto_pwd("list"))
		head.add_child(ed)
	elif view == "detail":
		# ⚠ 详情页原来【根本没有任何】进编辑器的入口（只有关卡墙有），
		#   但空态文案却写着「去编辑器里加」—— 等于把用户指向一个点不到的按钮。
		#   这里补上，并且回程认得来路（见 _pwd_back）
		var ed2 = m._ghost_btn("编辑本关", 22)
		ed2.custom_minimum_size = Vector2(180, 64)
		ed2.pressed.connect(func() -> void: _goto_pwd("detail"))
		head.add_child(ed2)

	var bk = m._ghost_btn("返回名单", 22)
	bk.custom_minimum_size = Vector2(150, 64)
	bk.pressed.connect(func() -> void: m._open_setup.call_deferred())
	head.add_child(bk)
	return head


# 进密码页，并记住是从哪一页进来的（密码页「返回」要回得去）
func _goto_pwd(from: String) -> void:
	_pwd_back = from
	view = "pwd"
	_pwd_text = ""
	_pwd_err = ""
	refresh()


func _subtitle() -> String:
	match view:
		"list":
			return "选一颗球出战，点关卡看敌人"
		"detail":
			if sel_level >= 0 and sel_level < data.levels.size():
				return "关卡 %02d · %s" % [sel_level + 1, str(data.levels[sel_level].get("name", ""))]
			return "关卡"
		"pwd":
			return "管理密码"
		"editor":
			return "关卡编辑器 · 改动只影响肉鸽模式"
	return ""


# ═══════════════════════════════════════════════════════════════
#  视图一：关卡墙 + 出战球
# ═══════════════════════════════════════════════════════════════

func _build_list() -> void:
	# ── 出战球
	_root.add_child(m._label("出战球（你自己操控的那颗）", 24, C_SUB))

	var pick = m._register_scroll(ScrollContainer.new())
	pick.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	pick.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pick.custom_minimum_size = Vector2(0, 158)
	_root.add_child(pick)

	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation", 14)
	pick.add_child(strip)

	for s in m.BALL_TYPES:
		strip.add_child(_ball_chip(s))

	# ── 关卡墙
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_root.add_child(row)
	var tl = m._label("关卡", 24, C_SUB)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(tl)
	row.add_child(m._label("共 %d 关" % data.levels.size(), 22, C_DIM))

	var scroll = m._register_scroll(ScrollContainer.new())
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_root.add_child(scroll)

	# 用户 2026-12-05：关卡全留空，由他自己建。空着的时候不能是死黑一片
	if data.levels.is_empty():
		scroll.add_child(_empty_wall())
		return

	var grid := GridContainer.new()
	grid.columns = 3 if m.wide else 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 16)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)

	for i in data.levels.size():
		grid.add_child(_level_card(i))

	if _hint != "":
		_root.add_child(m._label(_hint, 22, C_ACCENT))


func _ball_chip(s) -> Control:
	var path: String = s.resource_path
	var on: bool = (data.player_path == path)

	var btn := Button.new()
	btn.custom_minimum_size = Vector2(132, 152)
	btn.text = ""
	btn.add_theme_stylebox_override("normal", _box(C_PANEL, 10, UIS.L_EDGE if not on else C_ACCENT))
	btn.add_theme_stylebox_override("hover", _box(C_PANEL2, 10, C_ACCENT if on else Color(1, 1, 1, 0.18)))
	btn.add_theme_stylebox_override("pressed", _box(C_PANEL2, 10, C_ACCENT))
	btn.pressed.connect(func() -> void:
		data.player_path = path
		data.save()
		_hint = "出战球换成「%s」" % str(s.new().display_name)
		refresh())

	var pad := MarginContainer.new()
	pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 8)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(vb)

	vb.add_child(_icon(path, 88.0))

	var nm = m._label(str(s.new().display_name), 17, C_ACCENT if on else C_SUB)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(nm)
	return btn


func _level_card(i: int) -> Control:
	var lv: Dictionary = data.levels[i]
	var enemies: Array = lv.get("enemies", [])

	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 226)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.text = ""
	btn.add_theme_stylebox_override("normal", _box(C_PANEL, 10, UIS.L_EDGE))
	btn.add_theme_stylebox_override("hover", _box(C_PANEL2, 10, C_ACCENT))
	btn.add_theme_stylebox_override("pressed", _box(C_PANEL2, 10, C_ACCENT))
	btn.pressed.connect(func() -> void:
		sel_level = i
		view = "detail"
		_hint = ""
		refresh())

	var pad := MarginContainer.new()
	pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 16)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(vb)

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(top)
	var num = m._label("%02d" % (i + 1), 44, C_ACCENT)
	num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(num)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(sp)
	var ar = m._label("场地 %d" % int(lv.get("arena", 520.0)), 19, C_DIM)
	ar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(ar)

	var nm = m._label(str(lv.get("name", "未命名")), 27, C_TEXT)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nm.clip_text = true
	vb.add_child(nm)

	# 敌人图标行：最多摆 5 个，多出来的写成 +N
	var ir := HBoxContainer.new()
	ir.add_theme_constant_override("separation", -6)
	ir.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(ir)
	var shown: int = mini(enemies.size(), 5)
	for k in shown:
		ir.add_child(_icon(str(enemies[k].get("type", "")), 46.0))
	if enemies.size() > shown:
		var more = m._label("+%d" % (enemies.size() - shown), 20, C_SUB)
		more.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		more.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ir.add_child(more)

	var tail = m._label("%d 名敌人" % enemies.size(), 18, C_SUB)
	tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(tail)

	# 签名角标：静默档（容器等级编码）
	UIS.decorate(btn, Color(1, 1, 1, 0.16), 12.0)
	return btn


# ═══════════════════════════════════════════════════════════════
#  视图二：某一关的敌人清单
# ═══════════════════════════════════════════════════════════════

func _build_detail() -> void:
	# 关卡可能被编辑器删光了，回来时下标已经越界
	if data.levels.is_empty() or sel_level < 0 or sel_level >= data.levels.size():
		view = "list"
		refresh()
		return
	var lv: Dictionary = data.levels[sel_level]
	var enemies: Array = lv.get("enemies", [])

	var info := HBoxContainer.new()
	info.add_theme_constant_override("separation", 22)
	_root.add_child(info)
	info.add_child(_kv("场地边长", "%d" % int(lv.get("arena", 520.0))))
	info.add_child(_kv("敌人数量", "%d" % enemies.size()))
	info.add_child(_kv("出战球", str(_player_name())))

	# 操作说明：不给这句的话没人知道球是自己开的
	var tip = m._label("战斗中：按 W A S D 走（速度不变，松手也不停），技能照常自动放", 22, C_SUB)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_root.add_child(tip)

	_root.add_child(m._label("敌人", 24, C_SUB))

	var scroll = m._register_scroll(ScrollContainer.new())
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_root.add_child(scroll)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 10)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	if enemies.is_empty():
		# 行内空态（B 形态）：出入口「编辑本关」就在页头，再画一个主按钮会变双主按钮。
		# ⚠ 不许写方位词；字色下限 C_SUB —— 这里没有圆没有底没有按钮，颜色是唯一信息载体
		var emp = m._label("这关还没放敌人。点「编辑本关」进去加，至少 1 个才能开打。", 24, C_SUB)
		emp.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(emp)
	for i in enemies.size():
		list.add_child(_enemy_row(i, enemies[i]))

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 14)
	_root.add_child(foot)

	var back = m._ghost_btn("返回", 24)
	back.custom_minimum_size = Vector2(160, 84)
	back.pressed.connect(func() -> void:
		view = "list"
		refresh())
	foot.add_child(back)

	# 这一关有几颗敌人：没有就不给打，按钮直接灰掉
	var lv_now: Dictionary = data.levels[sel_level]
	var n_en: int = Array(lv_now.get("enemies", [])).size()

	var go = m._solid_btn("进入战斗", 28)
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go.custom_minimum_size = Vector2(0, 84)
	if n_en <= 0:
		go.disabled = true
		go.text = "这一关还没放敌人"
		# 整个按钮一起灰下去：只改字色的话板体还在，看着像还能点
		var dead: StyleBoxFlat = UIS.plate(UIS.BG_CARD, UIS.R_M, Color("#ffffff", 0.04), 0.0, Vector2.ZERO)
		go.add_theme_stylebox_override("normal", dead)
		go.add_theme_stylebox_override("hover", dead)
		go.add_theme_stylebox_override("pressed", dead)
		go.add_theme_stylebox_override("disabled", dead)
		go.add_theme_color_override("font_color", UIS.T4)
		go.add_theme_color_override("font_disabled_color", UIS.T4)
	else:
		go.pressed.connect(func() -> void: m.start_rogue_battle(sel_level))
	foot.add_child(go)

	if _hint != "":
		_root.add_child(m._label(_hint, 22, C_ACCENT))


func _enemy_row(i: int, en: Dictionary) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(C_PANEL, 8, C_LINE))

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 12)
	p.add_child(pad)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	pad.add_child(row)

	row.add_child(_icon(str(en.get("type", "")), 54.0))

	var idx = m._label("%02d" % (i + 1), 22, C_DIM)
	idx.custom_minimum_size = Vector2(38, 0)
	idx.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(idx)

	var nm = m._label(data.enemy_name(en), 26, C_TEXT)
	nm.custom_minimum_size = Vector2(180, 0)
	nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(nm)

	var hp = m._label("血 %s" % _n(en.get("hp", 0.0)), 21, C_SUB)
	var sp = m._label("速 %s" % _n(en.get("speed", 0.0)), 21, C_SUB)
	var rr = m._label("半径 %s" % _n(en.get("radius", 0.0)), 21, C_SUB)
	for c in [hp, sp, rr]:
		c.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(c)

	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp2)
	return p


# ═══════════════════════════════════════════════════════════════
#  视图三：管理密码
# ═══════════════════════════════════════════════════════════════

func _build_password() -> void:
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root.add_child(spacer)

	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", _box(C_PANEL, 12, UIS.L_EDGE))
	# 整张卡收上限居中：只收按钮那一行的话，输入框还是满宽、上下对不齐
	box.custom_minimum_size = Vector2(UIS.panel_width(_view_w()), 300)
	box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_root.add_child(box)

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 28)
	box.add_child(pad)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	pad.add_child(vb)

	vb.add_child(m._label("输入管理密码", 30, C_TEXT))

	var edit := LineEdit.new()
	edit.text = _pwd_text
	edit.placeholder_text = "6 位数字"
	edit.secret = true
	edit.max_length = 12
	edit.custom_minimum_size = Vector2(0, 76)
	edit.add_theme_font_size_override("font_size", 32)
	edit.add_theme_stylebox_override("normal", m._field_style(C_PANEL2))
	edit.add_theme_stylebox_override("focus", m._field_style(Color("#1e2831")))
	vb.add_child(edit)

	var err = m._label(_pwd_err, 22, C_DANGER)
	vb.add_child(err)

	var submit := func() -> void:
		_pwd_text = edit.text.strip_edges()
		if _pwd_text == PASSWORD:
			view = "editor"
			edit_level = mini(sel_level, maxi(data.levels.size() - 1, 0))
			_pwd_err = ""
			_hint = ""
		else:
			_pwd_err = "密码不对" if _pwd_text != "" else "还没输入"
		refresh()

	edit.text_changed.connect(func(t: String) -> void: _pwd_text = t)
	edit.text_submitted.connect(func(_t: String) -> void: submit.call())

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	vb.add_child(row)

	var back = m._ghost_btn("返回", 24)
	back.custom_minimum_size = Vector2(0, 76)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.pressed.connect(func() -> void:
		# 回进来时那一页，不是一律回关卡墙
		view = _pwd_back
		_pwd_err = ""
		refresh())
	row.add_child(back)

	var ok = m._solid_btn("确定", 26)
	ok.custom_minimum_size = Vector2(0, 76)
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ok.pressed.connect(func() -> void: submit.call())
	row.add_child(ok)

	edit.grab_focus.call_deferred()

	var spacer2 := Control.new()
	spacer2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root.add_child(spacer2)


# ═══════════════════════════════════════════════════════════════
#  视图四：编辑器
# ═══════════════════════════════════════════════════════════════

func _build_editor() -> void:
	if data.levels.is_empty():
		data.add_level()
		data.save()
	edit_level = clampi(edit_level, 0, data.levels.size() - 1)
	var lv: Dictionary = data.levels[edit_level]

	# ── 关卡选择条
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	_root.add_child(bar)

	for i in data.levels.size():
		var b = m._ghost_btn("%02d" % (i + 1), 22)
		b.custom_minimum_size = Vector2(84, 68)
		m._sel_look(b, i == edit_level)
		b.pressed.connect(func() -> void:
			edit_level = i
			refresh())
		bar.add_child(b)

	var add = m._ghost_btn("＋ 新关", 22)
	add.custom_minimum_size = Vector2(130, 68)
	add.pressed.connect(func() -> void:
		edit_level = data.add_level()
		data.save()
		refresh())
	bar.add_child(add)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(sp)

	var del = m._ghost_btn("删本关", 22)
	del.custom_minimum_size = Vector2(130, 68)
	del.add_theme_color_override("font_color", C_DANGER)
	del.pressed.connect(func() -> void:
		if data.levels.size() <= 1:
			_hint = "只剩一关，删不了"
		else:
			data.remove_level(edit_level)
			edit_level = clampi(edit_level, 0, data.levels.size() - 1)
			data.save()
		refresh())
	bar.add_child(del)

	# ── 关卡名
	var nrow := HBoxContainer.new()
	nrow.add_theme_constant_override("separation", 12)
	_root.add_child(nrow)
	var nl = m._label("关卡名", 23, C_SUB)
	nl.custom_minimum_size = Vector2(110, 0)
	nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nrow.add_child(nl)
	var name_edit := LineEdit.new()
	name_edit.text = str(lv.get("name", ""))
	name_edit.custom_minimum_size = Vector2(0, 68)
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.add_theme_font_size_override("font_size", 26)
	name_edit.add_theme_stylebox_override("normal", m._field_style(C_PANEL2))
	name_edit.add_theme_stylebox_override("focus", m._field_style(Color("#1e2831")))
	name_edit.text_changed.connect(func(t: String) -> void:
		lv["name"] = t
		)
	name_edit.text_submitted.connect(func(_t: String) -> void:
		data.save()
		_hint = "关卡名已存")
	name_edit.focus_exited.connect(func() -> void: data.save())
	nrow.add_child(name_edit)

	# ── 场景大小
	var arow := HBoxContainer.new()
	arow.add_theme_constant_override("separation", 10)
	_root.add_child(arow)
	var al = m._label("场景 %d" % int(lv.get("arena", 520.0)), 22, C_SUB)
	al.custom_minimum_size = Vector2(140, 0)
	al.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	arow.add_child(al)

	for v in ARENA_CHOICES:
		var sel: bool = is_equal_approx(v, float(lv.get("arena", 520.0)))
		var b = m._ghost_btn("%d" % int(v), 22)
		b.custom_minimum_size = Vector2(0, 68)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		m._sel_look(b, sel)
		b.pressed.connect(func() -> void:
			lv["arena"] = v
			data.save()
			refresh())
		arow.add_child(b)

	# ── 敌人
	var erow := HBoxContainer.new()
	erow.add_theme_constant_override("separation", 12)
	_root.add_child(erow)
	var el = m._label("敌人（%d）" % (lv.get("enemies", []) as Array).size(), 23, C_SUB)
	el.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	erow.add_child(el)

	var add_e = m._ghost_btn("＋ 加一个", 22)
	add_e.custom_minimum_size = Vector2(170, 68)
	add_e.pressed.connect(func() -> void:
		data.add_enemy(edit_level)
		data.save()
		_hint = "加了一个敌人"
		refresh())
	erow.add_child(add_e)

	var escroll = m._register_scroll(ScrollContainer.new())
	escroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	escroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_root.add_child(escroll)

	var elist := VBoxContainer.new()
	elist.add_theme_constant_override("separation", 10)
	elist.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	escroll.add_child(elist)

	var enemies: Array = lv.get("enemies", [])
	if enemies.is_empty():
		# 行内空态（B 形态）：出口「＋ 加一个」就在上方工具栏，这里不画按钮也不画底，
		#   画了就变成「第 0 行」，恰好抹掉它要说的「还没有行」
		var emp2 = m._label("还没有敌人。点「＋ 加一个」放一颗球进来。", 26, C_SUB)
		emp2.custom_minimum_size = Vector2(0, 88)
		emp2.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		elist.add_child(emp2)
	for i in enemies.size():
		elist.add_child(_edit_enemy_row(i, enemies[i]))

	# ── 底部
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 14)
	# ⚠ 「完成」保持整宽（跟「开战」「进入战斗」同一类：页面的终点动作）
	#   试过收上限 640 居中，结果上面整张表单是满宽的，只有它缩进去一截 —— 看着像没对齐
	_root.add_child(foot)

	var done = m._solid_btn("完成", 26)
	done.custom_minimum_size = Vector2(0, 80)
	done.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	done.pressed.connect(func() -> void:
		data.save()
		view = "list"
		sel_level = edit_level
		_hint = "已保存"
		refresh())
	foot.add_child(done)

	if _hint != "":
		_root.add_child(m._label(_hint, 22, C_ACCENT))


func _edit_enemy_row(i: int, en: Dictionary) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(C_PANEL, 8, C_LINE))

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 12)
	p.add_child(pad)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	pad.add_child(row)

	row.add_child(_icon(str(en.get("type", "")), 52.0))

	# 种类：所有球种一个下拉（25 个球排成按钮太长了）
	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(230, 68)
	opt.add_theme_font_size_override("font_size", 21)
	opt.add_theme_stylebox_override("normal", m._field_style(C_PANEL2))
	opt.add_theme_stylebox_override("hover", m._field_style(Color("#1e2831")))
	opt.add_theme_stylebox_override("pressed", m._field_style(Color("#1e2831")))
	var cur := 0
	for k in m.BALL_TYPES.size():
		var s = m.BALL_TYPES[k]
		opt.add_item(str(s.new().display_name), k)
		if s.resource_path == str(en.get("type", "")):
			cur = k
	opt.select(cur)
	opt.item_selected.connect(func(k: int) -> void:
		data.set_enemy_type(edit_level, i, m.BALL_TYPES[k].resource_path)
		data.save()
		_hint = "换成「%s」" % str(m.BALL_TYPES[k].new().display_name)
		refresh())
	row.add_child(opt)

	row.add_child(_num_field("血", en, "hp", i))
	row.add_child(_num_field("速", en, "speed", i))
	row.add_child(_num_field("半径", en, "radius", i))

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)

	var rm = m._ghost_btn("删", 22)
	rm.custom_minimum_size = Vector2(76, 68)
	rm.add_theme_color_override("font_color", C_DANGER)
	rm.pressed.connect(func() -> void:
		data.remove_enemy(edit_level, i)
		data.save()
		refresh())
	row.add_child(rm)
	return p


# 一个「标签 + 数字输入」的小格子。改了立刻写进配置并落盘，
# 但【不刷新整页】—— 一刷新输入框就失焦，连打几个数字会很难受
func _num_field(tag: String, en: Dictionary, key: String, ei: int) -> Control:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 6)

	var lb = m._label(tag, 20, C_DIM)
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_child(lb)

	var e := LineEdit.new()
	e.text = _n(en.get(key, 0.0))
	e.custom_minimum_size = Vector2(104, 68)
	e.add_theme_font_size_override("font_size", 22)
	e.add_theme_stylebox_override("normal", m._field_style(C_PANEL2))
	e.add_theme_stylebox_override("focus", m._field_style(Color("#1e2831")))
	e.alignment = HORIZONTAL_ALIGNMENT_CENTER

	var apply := func() -> void:
		var v: float = e.text.to_float()
		en[key] = v
		data.save()
	e.text_submitted.connect(func(_t: String) -> void: apply.call())
	e.focus_exited.connect(func() -> void: apply.call())
	box.add_child(e)
	return box


# ═══════════════════════════════════════════════════════════════
#  小零件
# ═══════════════════════════════════════════════════════════════

func _icon(path: String, side: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(side, side)
	c.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if path == "":
		return c
	var b = data._instantiate(path)
	if b != null:
		m._paint_ball_icon(c, b)
	return c


# 关卡墙的空状态。用户要自己建关卡，所以这里不是「暂无数据」而是一句引导
func _empty_wall() -> Control:
	var wrap := VBoxContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_theme_constant_override("separation", 0)

	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", _box(C_PANEL, 12, UIS.L_EDGE))
	box.custom_minimum_size = Vector2(0, 360)
	wrap.add_child(box)

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 36)
	box.add_child(pad)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	pad.add_child(vb)

	var t = m._label("还没有关卡", 40, C_TEXT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)

	# ⚠ 空态不许写方位词（体验规范 §9.8）：竖屏和宽屏的顶栏布局不同，
	#   写死「右上角」在换布局的那天就会指错。直接指向卡里那个按钮更稳
	var d = m._label("点下面的「去建关卡」，输密码后就能新建关卡、摆敌人、定场地", 22, C_SUB)
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(d)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(row)
	var go = m._solid_btn("去建关卡", 24)
	go.custom_minimum_size = Vector2(260, 76)
	go.pressed.connect(func() -> void:
		view = "pwd"
		_pwd_text = ""
		_pwd_err = ""
		refresh())
	row.add_child(go)
	return wrap


func _kv(k: String, v: String) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.add_child(m._label(k, 19, C_DIM))
	box.add_child(m._label(v, 28, C_TEXT))
	return box


func _line() -> Control:
	var l := ColorRect.new()
	l.color = C_LINE
	l.custom_minimum_size = Vector2(0, 2)
	return l


# 画布逻辑宽度（按钮宽度上限用）
#   ⚠ 不是窗口宽度：1920×1080 的窗口，实际画布是 3413×1920（按高铺满横向扩展）
#     写死 px 会被它骗得很惨，所以一律从 main.view_size 取
func _view_w() -> float:
	if m != null:
		var v = m.view_size
		if v != null:
			return float(v.x)
	return 1920.0


# 板体：底色 + 1px 描边 + 向下投影。全站卡片都过这里
func _box(bg: Color, r: int, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(r)
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.shadow_color = Color(0, 0, 0, 0.50)
	sb.shadow_size = 16
	sb.shadow_offset = Vector2(0, 6)
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 1.0
	return sb


# 数字显示：整数就不带小数点，省得「500.0」占地方
func _n(v) -> String:
	var f: float = float(v)
	if is_equal_approx(f, roundf(f)):
		return "%d" % int(roundf(f))
	return "%.1f" % f


func _player_name() -> String:
	var b = data.make_player()
	if b == null:
		return "—"
	return str(b.display_name)
