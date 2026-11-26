extends SceneTree

# 一次性预览：把激光球的贴图光柱画出来存成 PNG，肉眼确认比例/朝向/接缝
# 用法（Git Bash，必须 --windowed，headless 渲染不出东西）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画激光.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\laser_preview.png
#
# ⚠⚠ 这个预览必须【模拟 main.gd 的世界变换】（world_zoom ≠ 1 + world_off ≠ 0）。
#   2026-10-31 第一版预览里我是 1:1 画的，结果游戏里光柱整根飘到场地外都没发现 ——
#   draw_set_transform 是替换不是相乘，球要是忘了叠回世界变换，1:1 的画面永远看不出来。
#   所以这里固定 zoom=0.72 / off=(140,220)，跟真机差不多。

const CANNON := preload("res://balls/cannon.gd")
const OUT := "user://laser_preview.png"

const ZOOM := 0.72
const OFF := Vector2(150.0, 260.0)
const ARENA := Rect2(Vector2(60, 60), Vector2(820, 820))


# 假世界：只要提供 ARENA / world_off / world_zoom，球的绘制代码就能跑
class FakeWorld extends Node2D:
	var ARENA := Rect2(Vector2(0, 0), Vector2(820, 820))
	var world_off := Vector2.ZERO
	var world_zoom := 1.0
	var balls: Array = []


class Drawer extends Node2D:
	const C := preload("res://balls/cannon.gd")

	var list: Array = []
	var w = null
	var ref := Vector2(760, 1780)   # 屏幕坐标下的参考图案，用来验变换有没有复位

	func _init() -> void:
		w = FakeWorld.new()
		w.ARENA = Rect2(Vector2(60, 60), Vector2(820, 820))
		w.world_zoom = 0.72
		w.world_off = Vector2(150.0, 260.0)
		add_child(w)

		# 四条不同角度 / 不同粗细的光柱，摆在一张图里对比
		var spec := [
			{"pos": Vector2(250, 470), "deg": 0.0, "t": 1.5, "n": "水平 · 满粗"},
			{"pos": Vector2(250, 200), "deg": 34.0, "t": 1.5, "n": "斜 34°"},
			{"pos": Vector2(560, 840), "deg": -90.0, "t": 1.5, "n": "朝天"},
			{"pos": Vector2(700, 380), "deg": 172.0, "t": 0.6, "n": "开火早期（细）"},
		]
		for s in spec:
			var c = C.new()
			c.world = w
			c.pos = s["pos"]
			c.alive = true
			c.phase = 1                       # PH_FIRE
			c.phase_t = s["t"]
			c.fire_dir = Vector2(cos(deg_to_rad(s["deg"])), sin(deg_to_rad(s["deg"])))
			c.aim_dir = c.fire_dir
			list.append(c)

	func _draw() -> void:
		draw_rect(Rect2(0, 0, 1080, 1920), Color("#191722"))

		# ── 跟 main.gd 一样：先铺世界变换，画场地和球
		draw_set_transform(w.world_off, 0.0, Vector2(w.world_zoom, w.world_zoom))
		draw_rect(w.ARENA, Color("#232130"))
		draw_rect(w.ARENA, Color(0.85, 0.87, 0.92, 0.9), false, 3.0)

		for c in list:
			c.draw_under(self, null)
		for c in list:
			draw_circle(c.pos, c.radius, c.color)
			c.draw_extra(self, null)


		# ── 回到屏幕坐标；如果上面谁忘了复位，下面这个圆立刻会歪
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_arc(ref, 120.0, 0.0, TAU, 72, Color(0.30, 0.85, 0.45, 0.85), 3.0)
		draw_line(ref + Vector2(-180, 0), ref + Vector2(180, 0), Color(0.30, 0.85, 0.45, 0.85), 3.0)
		draw_line(ref + Vector2(0, -180), ref + Vector2(0, 180), Color(0.30, 0.85, 0.45, 0.85), 3.0)


var _d = null
var _frames := 0


func _initialize() -> void:
	_d = Drawer.new()
	root.add_child(_d)
	process_frame.connect(_tick)


func _tick() -> void:
	_frames += 1
	if _frames == 20:
		var img: Image = root.get_texture().get_image()
		img.save_png(OUT)
		print("[预览] 激光贴图 → ", ProjectSettings.globalize_path(OUT))
		quit()
