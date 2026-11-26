extends SceneTree

# 一次性预览：把火路和火焰环画出来存成 PNG，用来肉眼确认特效
# 用法（Git Bash，必须 --windowed，headless 渲染不出东西）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画火.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\fire_preview.png

const FIRE := preload("res://balls/fire.gd")
const OUT := "user://fire_preview.png"
const OUT2 := "user://fire_preview_blast.png"

var _d = null
var _frames := 0


class Drawer extends Node2D:
	const FIRE2 := preload("res://balls/fire.gd")

	var f
	var ref := Vector2(540, 1700)   # 参考图案的圆心，用来验「画布变换有没有复位」

	func _init() -> void:
		f = FIRE2.new()
		f.alive = true
		f.pos = Vector2(560, 860)
		# 用用户存档里的实际参数，不然看的不是他那一版
		f.ring_r = 90.0
		f.ring_w = 10.0
		f.fire_radius = 40.0
		f.fire_life = 4.0
		f.spin = 1.1
		f.on_spawn()

		# 铺一条长弯的火路：段长抄游戏里的 30 px，年龄错开，
		# 能同时看到「刚烧出来的新火」和「快灭的旧火」
		var prev := Vector2(90, 1560)
		for i in 60:
			var nxt: Vector2 = prev + Vector2(26.0, sin(float(i) * 0.32) * 30.0 - 6.0)
			f.trail.append({"a": prev, "b": nxt, "t": float(i) * 0.066})
			prev = nxt

	# 炸点就在火焰环右边——照着「圆心在环上」
	func add_blast() -> void:
		f.blasts.append({"pos": f.pos + Vector2(96, 0), "r": 230.0, "t": 0.07})
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(0, 0, 1080, 1920), Color("#12100f"))

		f.draw_under(self, null)

		# 球体本身（游戏里是 main.gd 画的，这里补上才像实际画面）
		draw_circle(f.pos, f.radius, f.color)
		f.draw_extra(self, null)

		# ── 参考图案：如果上面那句 draw_set_transform 忘了复位，
		#    这个正圆会变成椭圆、横线会跑位，一眼就能看出来
		draw_arc(ref, 150.0, 0.0, TAU, 72, Color(0.30, 0.85, 0.45, 0.85), 3.0)
		draw_line(ref + Vector2(-220, 0), ref + Vector2(220, 0), Color(0.30, 0.85, 0.45, 0.85), 3.0)
		draw_line(ref + Vector2(0, -220), ref + Vector2(0, 220), Color(0.30, 0.85, 0.45, 0.85), 3.0)


func _initialize() -> void:
	_d = Drawer.new()
	root.add_child(_d)
	process_frame.connect(_tick)


func _tick() -> void:
	_frames += 1
	if _frames == 40:
		var img: Image = root.get_texture().get_image()
		img.save_png(OUT)
		print("[预览] 火路 + 火焰环 → ", OUT)
		_d.add_blast()
		return
	if _frames == 90:
		var img2: Image = root.get_texture().get_image()
		img2.save_png(OUT2)
		print("[预览] 加上爆炸 → ", OUT2)
		quit()
