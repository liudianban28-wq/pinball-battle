extends SceneTree
# 参数输入框自检：手打的数字不许被步长吃掉
#   用户 2026-11-25 原话：「调参数数值你有的选项会限制我的数字，反了你了，
#   我要填 1，你最低只能弄到 2」
#
# 这条以前必挂：main._num_field 的 commit 里是
#     v = clampf(snappedf(v, st), mn, mx)
# 步长 2 的项（戟血/每秒砸掉多少/血缘那几条）输入 1 会被吸附成 0 或 2。
# 现在改成「手打不吸附，只裁上下限 + 收三位小数」。
#
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_参数可填.gd"

var main = null
var fails := 0
var total := 0


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_参数可填_roster.json"
	root.add_child(main)
	_run.call_deferred()


# 在整棵界面树里找若干个 LineEdit（参数页每一行一个）
func _edits(n: Node, out: Array) -> void:
	if n is LineEdit:
		out.append(n)
	for c in n.get_children():
		_edits(c, out)


func _group_btn(n: Node, key: String) -> Button:
	if n is Button and (n as Button).text.contains(key):
		return n
	for c in n.get_children():
		var r = _group_btn(c, key)
		if r != null:
			return r
	return null


# 找到某一项的输入框：按「同一行里那个标签的文字」认
#   参数页一行的结构是 HBox[Label, HBox[−, LineEdit, ＋]]
func _edit_for(root_node: Node, label_key: String) -> LineEdit:
	var stack: Array = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Label and (n as Label).text.contains(label_key):
			var p: Node = n.get_parent()
			for _i in 4:                       # 往上最多爬四层去找输入框
				var found := _first_edit(p)
				if found != null:
					return found
				if p == null:
					break
				p = p.get_parent()
		for c in n.get_children():
			stack.append(c)
	return null


func _first_edit(n: Node) -> LineEdit:
	if n == null:
		return null
	if n is LineEdit:
		return n
	for c in n.get_children():
		var r := _first_edit(c)
		if r != null:
			return r
	return null


func _run() -> void:
	for _i in 8:
		await process_frame

	var b = load("res://balls/trident.gd").new()
	b.world = main
	b.pos = main.ARENA.get_center()
	b.alive = true
	b.hp = b.max_hp
	b.on_spawn()
	main.balls = [b]
	main._open_ball_params(0)
	for _i in 10:
		await process_frame

	# 把六组全展开（否则输入框是没实例化的）
	for g in ["旋 · 近身", "掷 · 远程", "钉住 · 禁锢", "钉住 · 戟的血", "钉住 · 吸血", "戟 · 外形"]:
		var btn := _group_btn(main, g)
		if btn != null and not btn.button_pressed:
			btn.button_pressed = true
			btn.pressed.emit()
	for _i in 8:
		await process_frame

	# 每一项都试：手打一个「不在步长网格上」的值，看会不会被吃掉
	var cases := [
		["戟脱手累计多少秒放决战技", "ult_need", 1.0],
		["放的时候一次扣多少血", "ult_cost", 1.0],
		["嗜血持续几秒", "ult_time", 0.5],
		["开场伤害提高几成", "ult_boost", 1.0],
		["嗜血期间回血提高几倍", "ult_heal_mul", 1.5],
		["常态的戟多大", "size_idle", 1.0],
		["旋转时的戟多大", "size_spin", 1.0],
		["掷戟扎人的宽容", "reach_extra", 1.0],
		["戟被打断需要多少血", "pin_hp", 1.0],
		["一秒抽几次血", "pin_drain_times", 1.0],
		["每次抽几滴血", "pin_drain_dmg", 1.0],
		["把人钉在墙上最多几秒", "pin_time", 0.5],
	]
	for c in cases:
		var edit := _edit_for(main, str(c[0]))
		if edit == null:
			_check(false, "找不到「%s」的输入框" % str(c[0]))
			continue
		var want: float = float(c[2])
		edit.text = str(want)
		edit.text_submitted.emit(edit.text)
		await process_frame
		var got: float = float(b.get(str(c[1])))
		_check(is_equal_approx(got, want),
			"「%s」填 %s → 实际 %s（回显 %s）" % [
				str(c[0]), str(want), str(got), str(edit.text)])

	print("")
	if fails == 0:
		print("全部 %d 项通过" % total)
	else:
		print("❌ %d / %d 项失败" % [fails, total])
	quit()
