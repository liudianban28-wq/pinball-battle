extends SceneTree

# 一次性预览：法战球「屏障斩」的摆位 / 造型 / 格挡火花验收。
#   场景 1（四向）：四个法战球，屏障分别朝 右 / 下 / 左 / 上，全部定格；
#        并且画一圈【虚线参考圆】= 真正的生效半径 barrier_radius_now()。
#        月牙的中线要正好压在这圈参考圆上 —— 这就是「贴图 = 生效范围」的证据。
#   场景 2（形成中）：单球朝右，形成段刚跑到一半
#   场景 3（定格 + 火花第 0 帧）
#   场景 4（定格 + 火花中段）
#   场景 5（散场）
# 用法（Git Bash，必须 --windowed，headless 渲染不出东西）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画屏障.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\br_*.png
#
# ⚠⚠ 必须模拟 main.gd 的世界变换（world_zoom ≠ 1 + world_off ≠ 0），
#   否则「忘了叠回世界变换」这类 bug 在预览里永远看不见。

const MK := preload("res://balls/mage_knight.gd")

const ZOOM := 0.62
const OFF := Vector2(16.0, 16.0)
const ARENA_SIDE := 820.0


class FakeWorld extends Node2D:
	var ARENA := Rect2(Vector2.ZERO, Vector2(820, 820))
	var world_off := Vector2.ZERO
	var world_zoom := 1.0
	var balls: Array = []
	var game_time := 1.0

	func damage(_o, _amt, _src) -> bool:
		return true


class Drawer extends Node2D:
	const M := preload("res://balls/mage_knight.gd")

	var w = null
	var balls: Array = []
	var show_ruler := true      # 画生效半径参考圆

	func _init() -> void:
		w = FakeWorld.new()
		w.ARENA = Rect2(Vector2.ZERO, Vector2(ARENA_SIDE, ARENA_SIDE))
		w.world_zoom = ZOOM
		w.world_off = OFF
		add_child(w)

	func setup(positions: Array, angs: Array) -> void:
		balls.clear()
		for i in positions.size():
			var m = M.new()
			m.world = w
			m.pos = positions[i]
			m.alive = true
			m.barrier_ang = angs[i]
			balls.append(m)
		w.balls = balls

	func fx(i: int, t: float) -> void:
		balls[i].fx_t = t
		balls[i].barrier_t = 2.0

	func add_spark(i: int, t: float) -> void:
		var m = balls[i]
		var at: Vector2 = m.pos + Vector2(cos(m.barrier_ang), sin(m.barrier_ang)) * m.barrier_radius_now()
		m.sparks.append({"p": at, "t": t, "ang": m.barrier_ang})

	func _draw() -> void:
		draw_rect(Rect2(0, 0, 540, 960), Color("#191722"))

		# ── 完全照抄 main.gd 的顺序：
		#    ① 铺世界变换 → 画场地 / 球体 / 参考圆
		#    ② 再铺一次 → 球自己的 draw_extra（球会自己叠一层含 world_off 的变换）
		draw_set_transform(w.world_off, 0.0, Vector2(w.world_zoom, w.world_zoom))
		draw_rect(w.ARENA, Color("#232130"))
		draw_rect(w.ARENA, Color(0.85, 0.87, 0.92, 0.5), false, 3.0)

		for b in balls:
			if show_ruler:
				# 生效半径的参考圆（虚线，绿色），只画屏障那一半，别糊住视野
				var half: float = deg_to_rad(b.barrier_arc) * 0.5
				var rr: float = b.barrier_radius_now()
				var seg := 24
				for k in seg:
					var a0: float = b.barrier_ang - half + (2.0 * half) * float(k) / float(seg)
					var a1: float = b.barrier_ang - half + (2.0 * half) * float(k + 0.6) / float(seg)
					draw_arc(b.pos, rr, a0, a1, 5, Color(0.15, 0.95, 0.45, 0.55), 2.0)
			# 屏障朝向指示线（品红，避开金色法阵）
			var d: Vector2 = Vector2(cos(b.barrier_ang), sin(b.barrier_ang))
			draw_line(b.pos, b.pos + d * (b.radius + 14.0), Color(1, 0, 1, 0.85), 3.0)
			draw_circle(b.pos, b.radius, Color(0.13, 0.10, 0.28))

		draw_set_transform(w.world_off, 0.0, Vector2(w.world_zoom, w.world_zoom))
		for b in balls:
			b.draw_extra(self, null)

		# ── 屏幕坐标标尺：绿方块在屏幕 (100,100)，确认「图像像素 == 绘制坐标」
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_rect(Rect2(100, 100, 24, 24), Color(0, 1, 0))


var _d = null
var _frames := 0


func _initialize() -> void:
	_d = Drawer.new()
	root.add_child(_d)
	# ⚠ 必须用 frame_post_draw（渲染完成之后）。
	#   用 process_frame 拿到的是上一帧的画面，而且 CanvasItem 不重绘就会一直是旧的。
	RenderingServer.frame_post_draw.connect(_tick)


func _tick() -> void:
	_frames += 1
	match _frames:
		2:
			_d.setup(
				[Vector2(190, 190), Vector2(630, 190), Vector2(190, 630), Vector2(630, 630)],
				[0.0, PI * 0.5, PI, -PI * 0.5])
			for i in 4:
				_d.fx(i, 1.0)
			var m = _d.balls[0]
			print("[四向] 屏障大小 = %.2f  生效半径 = %.1f  张角 = %.0f°  形成段 %.2f 秒  散场段 %.2f 秒" % [
				m.barrier_scale, m.barrier_radius_now(), m.barrier_arc,
				float(m.FX_FORM) / m.FX_FORM_FPS,
				float(m.FX_END - m.FX_FORM) / m.FX_FADE_FPS])
			_d.queue_redraw()
		3:
			_shot("四向")
		5:
			# ── 形成中：70fps 下 0.10 秒 ≈ 帧 7
			_d.setup([Vector2(410, 410)], [0.0])
			_d.fx(0, 0.10)
			_d.queue_redraw()
		6:
			_shot("形成中")
		8:
			# ── 定格 + 火花第 0 帧
			_d.setup([Vector2(410, 410)], [0.0])
			_d.fx(0, 1.0)
			_d.add_spark(0, 0.0)
			_d.queue_redraw()
		9:
			_shot("定格火花起")
		11:
			# ── 定格 + 火花中段
			_d.balls[0].sparks.clear()
			_d.add_spark(0, 0.10)
			_d.queue_redraw()
		12:
			_shot("定格火花中")
		14:
			# ── 散场
			_d.setup([Vector2(410, 410)], [0.0])
			_d.fx(0, 2.0 + 0.7)
			_d.queue_redraw()
		15:
			_shot("散场")
		17:
			# ── 流动感：同一定格帧、不同 game_time，三张对比看粒子有没有在动
			_d.setup([Vector2(410, 410)], [0.0])
			_d.fx(0, 1.0)
			_d.w.game_time = 0.0
			print("[流动] gain = %.2f" % _d.balls[0]._flow_gain())
			_d.queue_redraw()
		18:
			_shot("流动A")
		19:
			_d.w.game_time = 0.45
			_d.queue_redraw()
		20:
			_shot("流动B")
		21:
			_d.w.game_time = 0.90
			_d.queue_redraw()
		22:
			_shot("流动C")
		24:
			quit()


func _shot(tag: String) -> void:
	var img: Image = root.get_texture().get_image()
	img.save_png("user://br_%s.png" % tag)
	print("[shot] br_%s.png" % tag)
