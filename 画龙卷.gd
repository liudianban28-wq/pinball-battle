extends SceneTree

# 一次性预览：把龙卷球的各个状态画出来存成 PNG。
# 用法（Git Bash，必须 --windowed，headless 渲染不出东西）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画龙卷.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\tornado_preview.png
#
# 这张图上要看四件事：
#   1) 静止：正圆
#   2) 吸气：竖着鼓成【高瘦椭圆】
#   3) 呼气：扁成【低矮椭圆】，气流粒子从边缘螺旋着荡到攻击边境
#   4) 强化：身体缩一半 + 旋转，撑开大龙卷，把周围的人往里扯

const OUT := "user://tornado_preview.png"

# ⚠ 底色跟游戏场地的 FLOOR_COLOR 一致，不然预览上看着好看、进游戏全变灰
const BG := Color("#1d222c")

var _d = null
var _f := 0


class Drawer extends Node2D:
	const TORNADO := preload("res://balls/tornado.gd")

	var label_font: SystemFont
	var shots: Array = []      # [{ball, note}]
	var marks: Array = []      # ④ 里被卷住的那几个球（画出来示意）

	func _init() -> void:
		label_font = SystemFont.new()
		label_font.font_names = PackedStringArray([
			"Microsoft YaHei", "SimHei", "Noto Sans CJK SC", "sans-serif"
		])

		# ① 静止：正圆
		var a = _mk(Vector2(270, 300))
		shots.append({"b": a, "note": "① 静止（正圆）"})

		# ② 吸气：竖着鼓成高瘦椭圆
		var b = _mk(Vector2(790, 300))
		b.blow = 0.40
		shots.append({"b": b, "note": "② 吸气（高瘦椭圆）"})

		# ③ 呼气：扁成低矮椭圆，气流螺旋荡到边境
		var c = _mk(Vector2(270, 960))
		c.huff_range = 300.0
		c.blow = 0.62
		c.puffs.append({"seed": 1.1, "t": 0.22})
		c.puffs.append({"seed": 3.7, "t": 0.44})
		shots.append({"b": c, "note": "③ 呼气（低矮椭圆 + 螺旋气团）"})

		# ④ 强化：身体缩一半旋转，撑开龙卷
		var d = _mk(Vector2(790, 1470))
		d.phase = 1
		d.vortex_radius = 250.0
		d.vortex_spin = 1.4
		d.spin_ang = 0.9
		shots.append({"b": d, "note": "④ 强化（缩身旋转 + 大龙卷）"})
		# 被卷住的几个球，按不同半径和角度摆在旋臂上
		for i in 5:
			var u: float = 0.16 + 0.17 * float(i)
			var ang: float = 0.9 + TAU * 0.62 * u + TAU * float(i) / 5.0
			var rr: float = lerpf(250.0, 90.0, u * u * 0.85 + u * 0.15)
			marks.append(d.pos + Vector2(cos(ang), sin(ang)) * rr)


	func _mk(p: Vector2):
		var t = TORNADO.new()
		t.alive = true
		t.pos = p
		t.on_spawn()
		return t


	func _draw() -> void:
		draw_rect(Rect2(0, 0, 1080, 1920), BG)

		# 游戏里 main.gd 的顺序：先 draw_under（地上的东西）→ 球体 → draw_extra（身上的东西）。
		# ⚠ 龙卷的 has_custom_body 是 true，所以别画那个实心圆，身体在 draw_extra 里自己画
		for it in shots:
			it["b"].draw_under(self, null)

		for it in shots:
			it["b"].draw_extra(self, null)

		# ④ 里被卷住的球（示意：不同半径上绕着转）
		for m in marks:
			draw_circle(m, 34.0, Color("#8fd0f5", 0.10))
			draw_circle(m, 26.0, Color("#c98a4a"))

		for it in shots:
			var s = it["b"]
			draw_string(label_font, Vector2(s.pos.x - 190.0, s.pos.y + 132.0),
				it["note"], HORIZONTAL_ALIGNMENT_CENTER, 380.0, 25, Color("#9fb6d8"))


func _initialize() -> void:
	_d = Drawer.new()
	root.add_child(_d)
	process_frame.connect(_tick)


func _tick() -> void:
	_f += 1
	if _f == 40:
		var img: Image = root.get_texture().get_image()
		img.save_png(OUT)
		print("[预览] 龙卷球 → ", OUT)
		quit()
