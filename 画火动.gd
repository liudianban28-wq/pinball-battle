extends SceneTree

# 一次性预览（会动）：把火路连拍成一串 PNG，用来判断「火是不是自己在原地烧」。
# 用法（Git Bash，必须 --windowed，headless 渲染不出东西）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画火动.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\anim_00.png … anim_15.png
#
# 判断标准：把这一串帧连起来看，亮点应该待在原地只是明暗呼吸；
# 如果亮点成片地沿着火路往前滑，就是「毛毛虫跟着球爬」的老毛病又回来了。

const N := 16          # 连拍多少帧
const STEP := 0.55     # 每帧 spin 前进多少

var _d = null
var _f := 0


class Drawer extends Node2D:
	const FIRE2 := preload("res://balls/fire.gd")

	var f

	func _init() -> void:
		f = FIRE2.new()
		f.alive = true
		f.pos = Vector2(560, 860)
		# 用用户存档里的实际参数，不然看的不是他那一版
		f.ring_r = 90.0
		f.ring_w = 10.0
		f.fire_radius = 40.0
		f.fire_life = 4.0
		f.spin = 0.0
		f.on_spawn()

		# 一条铺满全长的火路：段长抄游戏里的 26 px，年龄从头到尾递增到接近不灭，
		# 这样能同时看到「刚烧出来的新火」和「马上要灭的旧火」
		var prev := Vector2(90, 1560)
		for i in 60:
			var nxt: Vector2 = prev + Vector2(26.0, sin(float(i) * 0.32) * 30.0 - 6.0)
			f.trail.append({"a": prev, "b": nxt, "t": float(i) * 0.066})
			prev = nxt

	func _draw() -> void:
		draw_rect(Rect2(0, 0, 1080, 1920), Color("#12100f"))
		f.draw_under(self, null)
		draw_circle(f.pos, f.radius, f.color)
		f.draw_extra(self, null)


func _initialize() -> void:
	_d = Drawer.new()
	root.add_child(_d)
	_f = 0
	process_frame.connect(_tick)


func _tick() -> void:
	_f += 1
	if _f <= 4:
		return
	if _f == 5:
		_d.queue_redraw()
		return

	# 这一帧抓的是「上一帧 dispin 画完的样子」，抓完再推进相位
	var idx: int = _f - 6
	if idx >= N:
		print("[动图] 连拍 %d 帧完毕" % N)
		quit()
		return
	var img: Image = root.get_texture().get_image()
	img.save_png("user://anim_%02d.png" % idx)
	_d.f.spin = float(idx + 1) * STEP
	_d.queue_redraw()
