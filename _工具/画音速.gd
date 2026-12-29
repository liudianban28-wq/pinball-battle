extends SceneTree

# 音速球外观出图（2026-12-14 重做后）
#   godot --windowed --path "D:\我的项目\弹球对战" --script "res://_工具/画音速.gd"
# 出图：user://sn_idle.png / sn_charge.png / sn_dash.png / sn_rest.png

const SONIC := preload("res://balls/sonic.gd")

var main = null
var win := Vector2i(1080, 1080)


class BigBox extends Control:
	var ball = null
	var zoom := 1.0
	var bg := Color(0.09, 0.12, 0.15)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), bg)
		draw_circle(size * 0.5, size.x * 0.47, Color(0.11, 0.16, 0.20))
		if ball != null:
			ball.pos = Vector2.ZERO
			ball.alive = true
			draw_set_transform(size * 0.5, 0.0, Vector2(zoom, zoom))
			ball.draw_under(self, ThemeDB.fallback_font)
			ball.draw_extra(self, ThemeDB.fallback_font)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画音速_roster.json"    # ⚠ add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(tag: String, b, zoom: float) -> void:
	var bb := BigBox.new()
	bb.ball = b
	bb.zoom = zoom
	bb.position = Vector2(40.0, 40.0)
	bb.size = Vector2(1000.0, 1000.0)
	root.add_child(bb)
	bb.queue_redraw()
	for _i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	bb.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.get_region(Rect2i(Vector2i(40, 40), Vector2i(1000, 1000))).save_png("user://%s.png" % tag)
	print("[音速] %s（%.1f×）" % [tag, zoom])
	bb.queue_free()


# 手搓一条拖尾：球朝右上冲，尾巴往左下拖
func _mk_trail(b, dir: Vector2) -> void:
	b.trail.clear()
	var n := 26
	for i in n:
		var f: float = float(i) / float(n - 1)
		var back: Vector2 = -dir
		var perp: Vector2 = Vector2(-dir.y, dir.x)
		var p: Vector2 = back * (b.radius * 9.0 * f) + perp * (sin(f * 3.1) * b.radius * 1.1)
		b.trail.append({"p": p, "a": 1.0 - f * 0.92})


func _run() -> void:
	await process_frame
	root.size = win
	for _i in 8:
		await process_frame

	main.visible = false
	for c in main.get_children():
		if c is CanvasLayer:
			c.visible = false

	var b = SONIC.new()
	b.team = 1
	b.alive = true
	b.pos = Vector2.ZERO
	b.swirl_t = 0.9

	# ① 本体特写（蓄力刚起，进度环几乎空的）
	b.phase = b.PH_CHARGE
	b.phase_t = 0.0
	await _shot("sn_idle", b, 3.4)

	# ② 蓄力快满：聚焦环收到最里面
	b.phase_t = b.cur_interval() * 0.93
	await _shot("sn_charge", b, 1.0)

	# ③ 冲刺中：拖尾 + 楔形速度线 + 音障锥 + 起步音爆
	var dir := Vector2(1.0, -0.38).normalized()
	b.phase = b.PH_DASH
	b.phase_t = 0.06
	b.dash_dir = dir
	b.vel = dir * 2000.0
	_mk_trail(b, dir)
	b.booms = [{"p": -dir * 135.0, "t": 0.10, "dir": dir}]
	await _shot("sn_dash", b, 0.86)

	# ④ 喘气：原地停住，环往里收
	b.phase = b.PH_REST
	b.phase_t = b.rest_time * 0.45
	b.vel = Vector2.ZERO
	b.booms = []
	await _shot("sn_rest", b, 1.0)

	print("[音速] 完成")
	quit(0)
