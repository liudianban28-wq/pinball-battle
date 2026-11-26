extends SceneTree

# 一次性预览：把班尼球的小火球贴图按几个角度画出来存成 PNG，
# 肉眼确认「朝向对不对 / 弹头是不是在旋转支点上 / 烘出来的火焰色 / 跟球体的比例」。
# 用法（Git Bash，必须 --windowed，headless 渲染不出东西）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画导弹.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\missile_preview.png
#
# ⚠⚠ 这个预览必须【模拟 main.gd 的世界变换】（world_zoom ≠ 1 + world_off ≠ 0）。
#   1:1 画的预览永远看不出「忘了叠回世界变换」这种 bug —— 2026-10-31 在激光球上栽过一次。
#   末尾那个绿色参考圆就是用来验复位的：它一歪，说明有谁画完没把变换改回去。
# ⚠ 视口实测只有 540×960，别按 1080×1920 铺画布。

const BANI := preload("res://balls/bani.gd")
const OUT := "user://missile_preview.png"

const ZOOM := 1.35
const OFF := Vector2(26.0, 30.0)


class FakeWorld extends Node2D:
	var ARENA := Rect2(Vector2(0, 0), Vector2(820, 820))
	var world_off := Vector2.ZERO
	var world_zoom := 1.0
	var balls: Array = []
	var game_time := 0.0


class Drawer extends Node2D:
	const B := preload("res://balls/bani.gd")

	var list: Array = []
	var w = null
	var ref := Vector2(460, 880)

	func _init() -> void:
		w = FakeWorld.new()
		w.ARENA = Rect2(Vector2(0, 0), Vector2(820, 820))
		w.world_zoom = 1.35
		w.world_off = Vector2(26.0, 30.0)
		w.game_time = 1.0
		add_child(w)

		var spec := [
			{"pos": Vector2(120, 110), "deg": 0.0, "n": 5, "boom": false},
			{"pos": Vector2(400, 300), "deg": -90.0, "n": 5, "boom": false},
			{"pos": Vector2(400, 560), "deg": 180.0, "n": 5, "boom": true},
		]
		for s in spec:
			var b = B.new()
			b.world = w
			b.pos = s["pos"]
			b.alive = true
			var base: float = deg_to_rad(s["deg"])
			b.bolts.clear()
			# 几颗独立的火球，各自带一点侧偏 → 整群划出不同的弧
			var n: int = int(s["n"])
			for k in n:
				var off: float = deg_to_rad(28.0) * (float(k) / float(maxi(n - 1, 1)) - 0.5) * 2.0
				var d: Vector2 = Vector2(cos(base + off), sin(base + off))
				var dist: float = 110.0 + 42.0 * float(k)
				b.bolts.append({
					"p": Vector2(s["pos"]) + d * dist,
					"v": d * 800.0,
					"trav": dist,
					"ang": d.angle(),
					"dmg": 14.0,
					"tgt": null,
					"delay": 0.0,
					"sent": true,
				})
			if bool(s["boom"]):
				for j in 3:
					b.booms.append({"p": Vector2(s["pos"]) + Vector2(0, 250 + 95 * j),
						"t": 0.03 + 0.12 * j, "ang": base})
			list.append(b)

	func _draw() -> void:
		draw_rect(Rect2(0, 0, 540, 960), Color("#191722"))

		# ── 跟 main.gd 一样：先铺世界变换，再画场地和球
		draw_set_transform(w.world_off, 0.0, Vector2(w.world_zoom, w.world_zoom))
		draw_rect(w.ARENA, Color("#232130"))
		draw_rect(w.ARENA, Color(0.85, 0.87, 0.92, 0.5), false, 3.0)

		for b in list:
			b.draw_under(self, null)
		for b in list:
			draw_circle(b.pos, b.radius, Color("#3f9c78"))
			b.draw_extra(self, null)

		# ── 回到屏幕坐标；上面谁忘了复位，这个绿圆立刻会歪
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_arc(ref, 60.0, 0.0, TAU, 72, Color(0.30, 0.85, 0.45, 0.85), 3.0)
		draw_line(ref + Vector2(-80, 0), ref + Vector2(80, 0), Color(0.30, 0.85, 0.45, 0.85), 3.0)
		draw_line(ref + Vector2(0, -80), ref + Vector2(0, 80), Color(0.30, 0.85, 0.45, 0.85), 3.0)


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
		print("[预览] 小火球贴图 → ", ProjectSettings.globalize_path(OUT))
		quit()
