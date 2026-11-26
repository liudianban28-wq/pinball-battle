extends SceneTree

# 一次性预览：把圣剑球的各个阶段画出来存成 PNG，用来确认真实观感。
# 用法（Git Bash，必须 --windowed，headless 渲染不出东西）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画剑.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\sword_preview.png
#
# 这张图上要看四件事：
#   1) 静止持剑：暗金甲纹 + 剑握在【身侧】，不是从球心捅出来
#   2) 挥剑瞬间：扇形残影带祥云纹，外缘一条亮刃
#   3) 举剑蓄力：剑尖朝上、光柱冲天、脚下落点圈由小到大
#   4) 天降砸地：巨剑落地后的冲击波、裂纹焦痕、碎石飞溅

const OUT := "user://sword_preview.png"

const BG := Color("#0e1418")

var _d = null
var _f := 0


class Drawer extends Node2D:
	const SWORD := preload("res://balls/sword.gd")

	var label_font: SystemFont
	var shots: Array = []      # [{ball, note}]


	func _init() -> void:
		label_font = SystemFont.new()
		label_font.font_names = PackedStringArray([
			"Microsoft YaHei", "SimHei", "Noto Sans CJK SC", "sans-serif"
		])

		# ① 静止持剑，朝右（剑在身侧）
		var a = _mk(Vector2(270, 300))
		a.face = Vector2.RIGHT
		shots.append({"b": a, "note": "① 静止持剑（剑在身侧）"})

		# ② 挥剑挥到一半：扇形残影 + 剑气纹 + 刃光
		var b = _mk(Vector2(790, 300))
		b.face = Vector2.RIGHT
		b.swing_anim = 0.30
		b.slashes.append({"o": b.pos, "dir": Vector2.RIGHT, "t": 0.07})
		shots.append({"b": b, "note": "② 挥剑中（扇形残影带花纹）"})

		# ③ 举剑蓄力：剑尖朝上，光柱冲天，落点圈在变大
		var c = _mk(Vector2(270, 960))
		c.face = Vector2.UP
		c.sky_pending = true
		c.sky_charge = 0.55
		c.sky_t = 0.40
		c.glow = 0.95
		c.holy = 0.55
		c.mists.append({"t": 0.14})
		c.sky_target = Vector2(800, 940)
		shots.append({"b": c, "note": "③ 举剑蓄力（光柱 + 落点圈）"})

		# ④ 天降砸地之后：冲击波、裂纹、碎石
		var d = _mk(Vector2(190, 1470))
		d.sky_target = Vector2(760, 1420)
		d._sky_impact()
		d.crashes[0]["t"] = 0.17
		for s in d.debris:
			var t: float = 0.17
			s["t"] = t
			s["p"] = Vector2(s["p"]) + Vector2(s["v"]) * t
		shots.append({"b": d, "note": "④ 天降砸地（冲击波 + 裂纹 + 碎石）"})



	func _mk(p: Vector2):
		var s = SWORD.new()
		s.alive = true
		s.pos = p
		s.on_spawn()
		return s


	func _draw() -> void:
		draw_rect(Rect2(0, 0, 1080, 1920), BG)

		# 游戏里 main.gd 的顺序：先 draw_under（地上的东西）→ 球体 → draw_extra（身上的东西）
		for it in shots:
			it["b"].draw_under(self, null)
		for it in shots:
			var s = it["b"]
			draw_circle(s.pos, s.radius, s.color)
			s.draw_extra(self, null)

		for it in shots:
			var s = it["b"]
			draw_string(label_font, Vector2(s.pos.x - 190.0, s.pos.y + 118.0),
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
		print("[预览] 圣剑球 → ", OUT)
		quit()
