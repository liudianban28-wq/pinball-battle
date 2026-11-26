extends SceneTree

# 一次性预览：法战球「连续刺拳」的摆位 / 朝向 / 大小 / 打击特效验收。
#   ①~④ 每一招单独一张，全部朝右，配三样参考：
#        品红射线 = 这一拳的判定中轴        绿虚线弧 = 够到距离 reach × punch_scale
#        黄色射线 = ±半角边界              青色十字 = 球心（锚点「手」应该正好压在这儿）
#   ⑤ 四招同屏朝外，看整体观感
#   ⑥ 命中特效落在目标身上（parry / hit-spark 各一）
#   ⑦ 连击叠打（三招同时在播），看会不会糊成一团
#
# 用法（Git Bash，必须 --windowed，headless 渲染不出东西）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画刺拳.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\pn_*.png
#
# ⚠⚠ 必须模拟 main.gd 的世界变换（world_zoom ≠ 1 + world_off ≠ 0），
#   否则「忘了叠回世界变换」这类 bug 在预览里永远看不见。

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
	var guides: Array = []       # 每颗球的判定参考（reach / half / ang），仅绘制用
	var targets: Array = []      # 画成灰圆的靶子
	var show_guides := true

	func _init() -> void:
		w = FakeWorld.new()
		w.ARENA = Rect2(Vector2.ZERO, Vector2(ARENA_SIDE, ARENA_SIDE))
		w.world_zoom = ZOOM
		w.world_off = OFF
		add_child(w)

	# items 每一项：{pos, ang, mi?, t?, reach?, half?}
	func setup(items: Array, tgts: Array = []) -> void:
		balls.clear()
		guides.clear()
		targets = tgts
		for it in items:
			var m = M.new()
			m.world = w
			m.pos = it["pos"]
			m.alive = true
			var ang: float = float(it.get("ang", 0.0))
			m.aim_ang = ang
			if it.has("mi"):
				var mi: int = int(it["mi"])
				var mv: Array = m.get_script().get_script_constant_map()["MOVES"]
				var tt: float = float(it.get("t", m.strike_impact_time(mv[mi])))
				m.strikes.append({"mi": mi, "t": tt, "ang": ang, "hit": true})
				var off: float = 0.0 if bool(mv[mi].get("center", false)) else m.radius
				guides.append({
					"pos": m.pos, "ang": ang,
					# ⚠ 朝前放的招从【球面】往外算，整圈扫的招从【球心】算
					"reach": off + float(mv[mi]["reach"]) * m.punch_scale,
					"half": deg_to_rad(float(mv[mi]["half"])),
					"name": str(mv[mi]["sheet"]).get_file(),
					"mi": mi,
				})
			balls.append(m)
		w.balls = balls

	func push_impact(i: int, at: Vector2, t: float, parry: bool) -> void:
		balls[i].hits.append({"p": at, "t": t, "ang": 0.0, "parry": parry})

	func _draw() -> void:
		draw_rect(Rect2(0, 0, 540, 960), Color("#191722"))

		# ── 完全照抄 main.gd 的顺序：
		#    ① 铺世界变换 → 画场地 / 参考线 / 靶子
		#    ② 再铺一次 → 球自己的 draw_extra（球会自己叠一层含 world_off 的变换）
		draw_set_transform(w.world_off, 0.0, Vector2(w.world_zoom, w.world_zoom))
		draw_rect(w.ARENA, Color("#232130"))
		draw_rect(w.ARENA, Color(0.85, 0.87, 0.92, 0.5), false, 3.0)

		for t in targets:
			draw_circle(t, 46.0, Color(0.42, 0.44, 0.52, 0.55))

		if show_guides:
			for g in guides:
				var p: Vector2 = g["pos"]
				var a: float = g["ang"]
				var reach: float = g["reach"]
				var half: float = g["half"]
				# 够到距离（绿色虚线弧）
				var span: float = half * 2.0
				if span >= PI - 0.001:
					span = TAU
				var seg := 28
				for k in seg:
					var a0: float = a - span * 0.5 + span * float(k) / float(seg)
					var a1: float = a - span * 0.5 + span * float(k + 0.62) / float(seg)
					draw_arc(p, reach, a0, a1, 5, Color(0.15, 0.95, 0.45, 0.55), 2.0)
				# 判定中轴（品红，避开金色法阵）
				draw_line(p, p + Vector2(cos(a), sin(a)) * (reach + 26.0), Color(1, 0, 1, 0.85), 2.6)
				# ±半角边界（黄）
				if half < PI - 0.001:
					for s in [-1.0, 1.0]:
						var aa: float = a + half * s
						draw_line(p, p + Vector2(cos(aa), sin(aa)) * reach, Color(1, 0.85, 0.15, 0.55), 1.6)
						draw_line(p, p + Vector2(cos(aa), sin(aa)) * (reach + 26.0), Color(1, 0.85, 0.15, 0.55), 1.6)
				# 球心十字（青）
				draw_line(p - Vector2(7, 0), p + Vector2(7, 0), Color(0.2, 1, 1, 0.9), 1.6)
				draw_line(p - Vector2(0, 7), p + Vector2(0, 7), Color(0.2, 1, 1, 0.9), 1.6)

		for b in balls:
			draw_circle(b.pos, b.radius, Color(0.13, 0.10, 0.28))

		draw_set_transform(w.world_off, 0.0, Vector2(w.world_zoom, w.world_zoom))
		for b in balls:
			b.draw_extra(self, null)

		# ── 屏幕坐标标尺：绿方块在屏幕 (100,100)，确认「图像像素 == 绘制坐标」
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_rect(Rect2(100, 100, 24, 24), Color(0, 1, 0))


var _d = null
var _frames := 0
var C := Vector2(410, 410)      # 单球场景的球心


func _initialize() -> void:
	_d = Drawer.new()
	root.add_child(_d)
	# ⚠ 必须用 frame_post_draw（渲染完成之后）。
	#   用 process_frame 拿到的是上一帧的画面，而且 CanvasItem 不重绘就会一直是旧的。
	RenderingServer.frame_post_draw.connect(_tick)


func _one(tag: String, mi: int, ang: float = 0.0) -> void:
	_d.setup([{"pos": C, "ang": ang, "mi": mi}])
	var g: Dictionary = _d.guides[0]
	print("[%s] %s  够到 %.1f  半角 %.1f°" % [
		tag, g["name"], g["reach"], rad_to_deg(g["half"])])
	_d.queue_redraw()


func _tick() -> void:
	_frames += 1
	match _frames:
		2:
			_one("突刺", 0)
		3:
			_shot("1突刺")
		5:
			_one("上勾", 1)
		6:
			_shot("2上勾")
		8:
			_one("回旋斩", 2)
		9:
			_shot("3回旋斩")
		11:
			_one("连刺", 3)
		12:
			_shot("4连刺")
		14:
			# ── 四招同屏，各朝一个方向
			_d.setup([
				{"pos": Vector2(250, 230), "ang": PI, "mi": 0},
				{"pos": Vector2(570, 230), "ang": 0.0, "mi": 1},
				{"pos": Vector2(250, 600), "ang": -PI * 0.5, "mi": 2},
				{"pos": Vector2(570, 600), "ang": PI * 0.5, "mi": 3},
			])
			_d.show_guides = false
			_d.queue_redraw()
		15:
			_shot("5四招同屏")
		17:
			# ── 命中特效：左 parry（对称爆开），右 hit-spark（带方向）
			var tgt_a := C + Vector2(150.0, -40.0)
			var tgt_b := C + Vector2(-150.0, 40.0)
			_d.show_guides = false
			_d.setup([{"pos": C, "ang": 0.0, "mi": 0}], [tgt_a, tgt_b])
			_d.push_impact(0, tgt_a, 0.12, false)
			_d.push_impact(0, tgt_b, 0.10, true)
			_d.queue_redraw()
		18:
			_shot("6命中特效")
		20:
			# ── 连击叠打：同一个人同时三招在播（punch_gap=0.13 时就是这样叠的）
			var m = _d.balls[0] if _d.balls.size() > 0 else null
			_d.show_guides = false
			_d.setup([{"pos": C, "ang": 0.0, "mi": 0, "t": 0.038}])
			var mm = _d.balls[0]
			mm.strikes.append({"mi": 2, "t": 0.055, "ang": 0.0, "hit": true})
			mm.strikes.append({"mi": 3, "t": 0.10, "ang": 0.0, "hit": true})
			mm.lunge = Vector2(9.0, 0.0)
			_d.queue_redraw()
		21:
			_shot("7连击叠打")
		23:
			quit()


func _shot(tag: String) -> void:
	var img: Image = root.get_texture().get_image()
	img.save_png("user://pn_%s.png" % tag)
	print("[shot] pn_%s.png  (%d×%d)" % [tag, img.get_width(), img.get_height()])
