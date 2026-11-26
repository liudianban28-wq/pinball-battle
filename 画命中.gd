extends SceneTree

# 一次性预览：复现「班尼球的多颗火球命中同一目标」这一瞬间。
#   场景 A（单发隔离测量）：只放 1 颗火球打中目标，在【判定点】画绿色十字，
#        用来精确量「爆炸白核」和「判定点」差多少像素。
#   场景 B（多发表达检查）：5 颗全中，看数量和节奏对不对得上。
# 用法（Git Bash，必须 --windowed，headless 渲染不出东西）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画命中.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\hit_*.png
#
# ⚠⚠ 必须模拟 main.gd 的世界变换（world_zoom ≠ 1 + world_off ≠ 0），
#   否则「忘了叠回世界变换」这类 bug 在预览里永远看不见。

const BANI := preload("res://balls/bani.gd")

const ZOOM := 1.2
const OFF := Vector2(26.0, 30.0)

const TGT := Vector2(350.0, 300.0)      # 目标球心（要在视野内，别摆到屏幕外去）
const TGT_R := 50.0                    # 目标球半径


class FakeWorld extends Node2D:
	var ARENA := Rect2(Vector2(0, 0), Vector2(820, 820))
	var world_off := Vector2.ZERO
	var world_zoom := 1.0
	var balls: Array = []
	var game_time := 0.0
	var floats: Array = []

	func damage(o, amt, src) -> bool:
		o.hp = maxf(0.0, o.hp - amt)
		return true

	func _fmt(v) -> String:
		return "%.1f" % v


class Target:
	var pos := Vector2.ZERO
	var radius := 50.0
	var hp := 1000.0
	var alive := true
	var team := 2
	var vel := Vector2.ZERO
	var color := Color("#e0a83c")

	func has_custom_body() -> bool:
		return false


class Drawer extends Node2D:
	const B := preload("res://balls/bani.gd")

	var bani = null
	var tgt = null
	var w = null
	var single := false      # 单发隔离测量
	var marker := Vector2.ZERO   # 绿色十字的位置（世界坐标）
	var show_marker := false

	func _init() -> void:
		w = FakeWorld.new()
		w.ARENA = Rect2(Vector2(0, 0), Vector2(820, 820))
		w.world_zoom = ZOOM
		w.world_off = OFF
		w.game_time = 1.0
		add_child(w)

		tgt = Target.new()
		tgt.pos = TGT

		bani = B.new()
		bani.world = w
		bani.pos = Vector2(90.0, 300.0)
		bani.alive = true
		bani.missile_size = 3.0
		bani.missile_count = 5
		w.balls = [bani, tgt]

		_place_fireballs(150.0)

	# 把火球摆在距目标球心 dist 的位置，朝向目标
	func _place_fireballs(dist: float, count: int = 5) -> void:
		bani.bolts.clear()
		var aim: Vector2 = (TGT - bani.pos).normalized()
		for k in count:
			var off: float = deg_to_rad(24.0) * (float(k) / maxf(float(count - 1), 1.0) - 0.5) * 2.0
			var d: Vector2 = aim.rotated(off)
			bani.bolts.append({
				"p": TGT - d * dist,
				"v": d * 800.0,
				"trav": 0.0,
				"ang": d.angle(),
				"dmg": 2.0,
				"tgt": tgt,
				"delay": 0.0,
				"sent": true,
				"turn": 3.0,
				"hold": 0.0,
				"age": 0.0,
			})

	# ── 并排对比：同一帧里，上面一个「爆炸第一帧」、下面一颗「飞行中的火球」。
	#    这是最直观的「大小一致」验图 —— 眼睛一比就知道对没对上。
	func _side_by_side() -> void:
		bani.bolts.clear()
		bani.booms.clear()
		bani.missile_size = 3.0
		# 上：爆炸帧 24（t = 0，就是命中那一瞬间）
		bani.booms.append({
			"p": Vector2(290.0, 300.0), "t": 0.0, "ang": 0.0, "fizzle": false,
		})
		# 下：一颗飞行中的火球，朝右，tgt = null 保证不会被判中
		bani.bolts.append({
			"p": Vector2(290.0, 560.0), "v": Vector2(800.0, 0.0), "trav": 0.0,
			"ang": 0.0, "dmg": 2.0, "tgt": null, "delay": 0.0, "sent": true,
			"turn": 3.0, "hold": 0.0, "age": 0.0,
		})

	func _draw() -> void:
		draw_rect(Rect2(0, 0, 540, 960), Color("#191722"))

		# ── 完全照抄 main.gd 的顺序：
		#    ① 铺世界变换 → 画场地和球体（都在这个变换下）
		#    ② 再铺一次 → 球自己的 draw_extra（球会自己叠一层含 world_off 的变换）
		draw_set_transform(w.world_off, 0.0, Vector2(w.world_zoom, w.world_zoom))
		draw_rect(w.ARENA, Color("#232130"))
		draw_rect(w.ARENA, Color(0.85, 0.87, 0.92, 0.5), false, 3.0)

		for b in w.balls:
			if b.has_custom_body():
				continue
			draw_circle(b.pos, b.radius, Color("#e0a83c"))
			draw_arc(b.pos, b.radius - 1.5, 0.0, TAU, 48, Color(0, 0, 0, 0.28), 3.0)

		draw_set_transform(w.world_off, 0.0, Vector2(w.world_zoom, w.world_zoom))
		bani.draw_extra(self, null)

		# ── 品红十字：画在【判定点】上，用来做像素级对齐测量
		#    ⚠ 不能用绿色：品红/绿压在金球上会被颜色混合吃掉一半，
		#    检出来的中心会偏（左半截压在金球上检不到）。
		#    品红 r/b 都高，压在金球上照样是 r,b 最高 → 检测稳。
		if show_marker:
			draw_set_transform(w.world_off, 0.0, Vector2(w.world_zoom, w.world_zoom))
			draw_line(marker + Vector2(-30, 0), marker + Vector2(30, 0), Color(1, 0, 1), 3.0)
			draw_line(marker + Vector2(0, -30), marker + Vector2(0, 30), Color(1, 0, 1), 3.0)

		# ── 屏幕坐标标尺：绿色方块画在【屏幕坐标】(100,100) 和 (400,800)，
		#    用来确认「图像像素 == 绘制坐标」（视口被缩放的话这里会暴露出来）
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_rect(Rect2(100, 100, 24, 24), Color(0, 1, 0))
		draw_rect(Rect2(400, 800, 24, 24), Color(0, 1, 0))

		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


var _d = null
var _frames := 0


func _initialize() -> void:
	_d = Drawer.new()
	root.add_child(_d)
	# ⚠ 必须用 frame_post_draw（渲染完成之后），
	#   用 process_frame 拿到的是上一帧的画面，而且 CanvasItem 不重绘就会一直是旧的。
	RenderingServer.frame_post_draw.connect(_tick)


func _tick() -> void:
	_frames += 1
	match _frames:
		2:
			# ── 场景 C1：单颗火球【还在飞】，离目标 150px（没打中）
			_d.single = true
			_d.show_marker = false
			_d._place_fireballs(150.0, 1)
			_d.queue_redraw()
		3:
			_shot("C_飞行中")
		5:
			# ── 场景 C2：同一颗火球【刚命中】，爆炸的第 24 帧
			_d._place_fireballs(60.0, 1)
			print("[C] missile_size = %.2f  MSL_SOLID=%.2f  BOOM_SOLID=%.2f" % [
				_d.bani.missile_size, _d.bani.MSL_SOLID, _d.bani.BOOM_SOLID])
			print("[C] 火球可见 √面积 = %.1f 世界像素   爆炸起始 = %.1f   爆炸终值 = %.1f" % [
				_d.bani.bolt_solid_px(), _d.bani.boom_solid_px(true),
				_d.bani.boom_solid_px(false)])
			print("[C] 起始缩放 s0 = %.4f   单帧宽 = %.0f 世界像素" % [
				_d.bani.boom_start_scale(), _d.bani.BOOM_FW * _d.bani.boom_start_scale()])
			_d.bani._update_bolts(1.0 / 60.0)
			print("[C] 单发命中：爆炸数 = ", _d.bani.booms.size())
			if _d.bani.booms.size() > 0:
				_d.marker = _d.bani.booms[0]["p"]
				_d.show_marker = true
				print("[C] 判定点 = ", _d.marker)
				print("[C] 命中当帧 t = %.2f   有没有 delay 字段 = %s" % [
					float(_d.bani.booms[0].get("t", -1.0)),
					str(_d.bani.booms[0].has("delay"))])
			_d.queue_redraw()
		6:
			_shot("C_爆炸起始")
		7:
			# ── 场景 D：火球 / 爆炸并排，直接目视比大小
			_d.show_marker = false
			_d._side_by_side()
			_d.queue_redraw()
		8:
			_shot("D_并排对比")
			# ── 场景 B：5 颗全中
			_d.single = false
			_d.bani.booms.clear()          # 清掉场景 D 留下的那一炸
			_d._place_fireballs(60.0, 5)
			_d.bani._update_bolts(1.0 / 60.0)
			print("[B] 5 发命中：爆炸数 = ", _d.bani.booms.size())
			for m in _d.bani.booms:
				print("   落点 = ", m["p"], "   t = ", m.get("t", -1.0))
			_d.queue_redraw()
		9:
			_shot("B_命中当帧")
		11:
			# 推进 0.12 秒：爆炸已经在播了
			_d.bani._update_fx(0.12)
			_d.queue_redraw()
		12:
			_shot("B_命中后012")
		14:
			# 再推进 0.3 秒：五声都该播完了
			_d.bani._update_fx(0.30)
			_d.queue_redraw()
		15:
			_shot("B_命中后042")
			quit()


func _shot(tag: String) -> void:
	var img: Image = root.get_texture().get_image()
	var path: String = "user://hit_%s.png" % tag
	img.save_png(path)
	print("[预览] 截图 → ", ProjectSettings.globalize_path(path))
