extends SceneTree

# 一次性预览：把初雪的冰霜圈画出来存成 PNG，用来确认真实观感。
# 用法（Git Bash，必须 --windowed，headless 渲染不出东西）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画雪.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\snow_preview.png
#
# 这张图上要看三件事：
#   1) 左上那颗暖机后的初雪——身上【不该】再有那个常驻的范围圆；
#   2) 三个不同扩散阶段的冰霜圈——边缘应该是起伏的，不是标准圆；
#   3) 底下那块霜痕——同样不该是规整的圆。

const OUT := "user://snow_preview.png"

var _d = null
var _f := 0


# 假的战场：draw_extra 里要靠 world.game_time 判断蓄势期过没过
class FakeWorld extends RefCounted:
	var game_time := 99.0


class Drawer extends Node2D:
	const SNOW := preload("res://balls/first_snow.gd")

	var ready_ball
	var shots: Array = []
	var mark

	func _init() -> void:
		# ① 暖机后的初雪（game_time 已经远超蓄势）
		ready_ball = _mk(Vector2(240, 240))

		# ② 三个不同扩散阶段的冰霜（k 不同 = 荡出去的不同时刻）
		for item in [
			[Vector2(540, 760), 0.16],
			[Vector2(540, 1340), 0.52],
			[Vector2(540, 1880), 0.86],
		]:
			var s = _mk(item[0])
			var fr: float = s.frost_radius()
			s.novas.append({"r": fr, "t": item[1] * s.NOVA_LIFE, "seed": float(item[1]) * 6.28})
			shots.append(s)

		# ③ 地上残留的霜痕（单独看它的边缘）
		mark = _mk(Vector2(880, 240))
		mark.marks.append({"p": Vector2(880, 240), "r": mark.frost_radius(), "t": 0.35, "seed": 1.1})

	func _mk(p: Vector2):
		var s = SNOW.new()
		s.alive = true
		s.pos = p
		s.on_spawn()
		s.world = FakeWorld.new()      # 蓄势期已经过了
		return s

	func _draw() -> void:
		draw_rect(Rect2(0, 0, 1080, 1920), Color("#0e1418"))
		for s in shots:
			s.draw_under(self, null)
		mark.draw_under(self, null)
		# 本体画在冰霜之上（游戏里 main.gd 就是先 draw_under 再画球再 draw_extra）
		for s in shots:
			draw_circle(s.pos, s.radius, s.color)
			s.draw_extra(self, null)
		draw_circle(mark.pos, mark.radius, mark.color)
		mark.draw_extra(self, null)
		draw_circle(ready_ball.pos, ready_ball.radius, ready_ball.color)
		ready_ball.draw_extra(self, null)


func _initialize() -> void:
	_d = Drawer.new()
	root.add_child(_d)
	process_frame.connect(_tick)


func _tick() -> void:
	_f += 1
	if _f == 40:
		var img: Image = root.get_texture().get_image()
		img.save_png(OUT)
		print("[预览] 初雪冰霜 → ", OUT)
		quit()
