extends SceneTree

# ═══════════════════════════════════════════════════════════════
#  浮游装置标点工具（2026-12-25）
#  给「钢铁侠球」标出 6 个浮游装置每次出现的位置。
#
#  启动：双击项目根目录的 `标点_浮游装置.bat`，或：
#    godot --windowed --resolution 1080x1080 --path "D:\我的项目\弹球对战" \
#      --script "res://_工具/标点_浮游装置.gd"
#
#  操作：
#    · 左键  = 标一个点（按点击顺序编号 1、2、3…）
#    · 右键 / Backspace = 撤销上一个点
#    · C     = 清空全部
#    · Enter = 保存并退出
#    · Esc   = 不保存退出
#
#  保存位置：res://_工具/浮游装置标点.txt
#  坐标口径：相对球心的偏移，单位 = 自身半径倍数（+X 向右、+Y 向下）
#  钢铁侠球每次部署浮游装置会自动读这个文件；没有文件就用旧的均匀排布
# ═══════════════════════════════════════════════════════════════

const REF_R := 62.0          # 钢铁侠球默认半径（标定用）
const ZOOM := 2.4            # 画面放大倍数（只影响显示）
const OUT_REL := "res://_工具/浮游装置标点.txt"
const BG := Color(0.08, 0.10, 0.14)
const BALL_COL := Color(0.78, 0.22, 0.17)
const BALL_RIM := Color(1.0, 0.80, 0.35)
const PT_COL := Color(0.35, 0.85, 1.0)
const TEXT_COL := Color(0.92, 0.95, 0.98)


class Pad extends Control:
	const REF_R := 62.0
	const ZOOM := 2.4
	const OUT_REL := "res://_工具/浮游装置标点.txt"
	const BG := Color(0.08, 0.10, 0.14)
	const BALL_COL := Color(0.78, 0.22, 0.17)
	const BALL_RIM := Color(1.0, 0.80, 0.35)
	const PT_COL := Color(0.35, 0.85, 1.0)
	const TEXT_COL := Color(0.92, 0.95, 0.98)

	var pts: Array = []          # 相对球心的偏移（单位 = 半径倍数）
	var saved := false
	var save_path_txt := ""
	var mouse_pos := Vector2.ZERO

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		set_process_unhandled_input(true)

	func _center() -> Vector2:
		return size * 0.5

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			mouse_pos = event.position
			queue_redraw()
		elif event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT:
				var off: Vector2 = (event.position - _center()) / (REF_R * ZOOM)
				if off.length() <= 12.0:
					pts.append(off)
					queue_redraw()
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				if not pts.is_empty():
					pts.pop_back()
					queue_redraw()

	func _unhandled_input(event: InputEvent) -> void:
		if not (event is InputEventKey) or not event.pressed or event.echo:
			return
		match event.keycode:
			KEY_BACKSPACE:
				if not pts.is_empty():
					pts.pop_back()
					queue_redraw()
			KEY_C:
				pts.clear()
				queue_redraw()
			KEY_ENTER, KEY_KP_ENTER:
				_save_and_quit()
			KEY_ESCAPE:
				get_tree().quit(0)

	func _save_and_quit() -> void:
		var abs_path: String = ProjectSettings.globalize_path(OUT_REL)
		var lines: Array = []
		lines.append("# 浮游装置出现位置标点（钢铁侠球）")
		lines.append("# 相对球心的偏移，单位 = 自身半径倍数；+X 向右、+Y 向下（屏幕坐标）")
		lines.append("# 由 _工具/标点_浮游装置.gd 生成；共 %d 个点" % pts.size())
		var arr := "["
		for i in pts.size():
			var p: Vector2 = pts[i]
			if i > 0:
				arr += ", "
			arr += "Vector2(%.4f, %.4f)" % [p.x, p.y]
		arr += "]"
		lines.append("const DRONE_SLOTS_NORM := " + arr)
		lines.append("#")
		lines.append("# 对照（按默认球半径 %.0f px 换算的像素偏移）：" % REF_R)
		for i in pts.size():
			var p2: Vector2 = pts[i]
			lines.append("#   %d. (%.1f, %.1f) px" % [i + 1, p2.x * REF_R, p2.y * REF_R])
		var f := FileAccess.open(abs_path, FileAccess.WRITE)
		if f != null:
			f.store_string("\n".join(lines) + "\n")
			f.close()
			print("[标点] 已保存 %d 个点到 %s" % [pts.size(), abs_path])
		else:
			print("[标点] 保存失败：%s" % abs_path)
		saved = true
		save_path_txt = abs_path
		queue_redraw()
		await get_tree().create_timer(0.9).timeout
		get_tree().quit(0)

	func _draw() -> void:
		var c: Vector2 = _center()
		var font: Font = ThemeDB.fallback_font
		draw_rect(Rect2(Vector2.ZERO, size), BG)

		# 参考网格：每 1 个半径一条线
		var step: float = REF_R * ZOOM * 0.5
		var n: int = int(maxf(size.x, size.y) / step) + 2
		for i in range(-n, n + 1):
			var off: float = float(i) * step
			var col := Color(1, 1, 1, 0.05)
			if i % 2 == 0:
				col = Color(1, 1, 1, 0.10)
			draw_line(Vector2(c.x + off, 0), Vector2(c.x + off, size.y), col, 1.0)
			draw_line(Vector2(0, c.y + off), Vector2(size.x, c.y + off), col, 1.0)

		# 参考圈：1R / 2R / 3R
		for k in [1.0, 2.0, 3.0, 4.0]:
			draw_arc(c, REF_R * ZOOM * k, 0.0, TAU, 96, Color(1, 1, 1, 0.10), 1.5)

		# 钢铁侠球占位本体
		var rpx: float = REF_R * ZOOM
		draw_circle(c, rpx, BALL_COL)
		draw_arc(c, rpx, 0.0, TAU, 72, BALL_RIM, 3.0)
		draw_circle(c, rpx * 0.22, Color(1.0, 0.85, 0.45, 0.85))

		# 标出的点
		for i in pts.size():
			var p: Vector2 = c + (pts[i] as Vector2) * (REF_R * ZOOM)
			draw_line(c, p, Color(PT_COL, 0.35), 1.5)
			draw_circle(p, 13.0, Color(PT_COL, 0.88))
			draw_arc(p, 13.0, 0.0, TAU, 24, Color(1, 1, 1, 0.95), 2.0)
			draw_string(font, p + Vector2(18, -10), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, TEXT_COL)
			draw_string(font, p + Vector2(18, 16),
				"(%.2f, %.2f)R" % [(pts[i] as Vector2).x, (pts[i] as Vector2).y],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(TEXT_COL, 0.80))

		# 十字心
		draw_line(c - Vector2(26, 0), c + Vector2(26, 0), Color(1, 1, 1, 0.35), 1.5)
		draw_line(c - Vector2(0, 26), c + Vector2(0, 26), Color(1, 1, 1, 0.35), 1.5)

		# 鼠标十字
		draw_line(mouse_pos - Vector2(10, 0), mouse_pos + Vector2(10, 0), Color(1, 1, 1, 0.28), 1.0)
		draw_line(mouse_pos - Vector2(0, 10), mouse_pos + Vector2(0, 10), Color(1, 1, 1, 0.28), 1.0)

		# 顶部说明
		draw_string(font, Vector2(26, 36),
			"浮游装置出现位置标点 —— 左键加点 · 右键/Backspace 撤销 · C 清空 · Enter 保存 · Esc 退出",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 22, TEXT_COL)
		draw_string(font, Vector2(26, 66),
			"已标 %d 个（建议 6 个）；坐标 = 相对球心的偏移，单位 = 自身半径倍数（+X 右 · +Y 下），白圈是 1R/2R/3R/4R" % pts.size(),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(TEXT_COL, 0.80))

		if saved:
			draw_string(font, Vector2(26, 102),
				"已保存 %d 个点 → %s（即将退出）" % [pts.size(), save_path_txt],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.55, 1.0, 0.60, 0.95))


func _initialize() -> void:
	root.size = Vector2i(1080, 1080)
	var pad := Pad.new()
	pad.position = Vector2.ZERO
	pad.size = Vector2(1080, 1080)
	root.add_child(pad)
