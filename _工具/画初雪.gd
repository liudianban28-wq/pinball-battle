extends SceneTree

# 初雪球外观 + 冰霜圈出图
#   godot --windowed --path "D:\我的项目\弹球对战" --script "res://_工具/画初雪.gd"
# 出图：user://xq_idle.png / xq_nova_a.png / xq_nova_b.png / xq_nova_c.png

const SNOW := preload("res://balls/first_snow.gd")

var main = null
var win := Vector2i(1080, 1080)


class BigBox extends Control:
	var ball = null
	var zoom := 1.0
	var box := 700.0

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.10, 0.13, 0.18))
		draw_circle(size * 0.5, size.x * 0.47, Color(0.13, 0.18, 0.24))
		if ball != null:
			ball.pos = Vector2.ZERO
			ball.alive = true
			draw_set_transform(size * 0.5, 0.0, Vector2(zoom, zoom))
			ball.draw_under(self, ThemeDB.fallback_font)
			ball.draw_extra(self, ThemeDB.fallback_font)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画初雪_roster.json"    # ⚠ add_child 之前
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
	print("[初雪] %s（%.1f×）" % [tag, zoom])
	bb.queue_free()


func _run() -> void:
	await process_frame
	root.size = win
	for _i in 8:
		await process_frame

	# ⚠ 主界面是 CanvasLayer，永远盖在普通 CanvasItem 上
	main.visible = false
	for c in main.get_children():
		if c is CanvasLayer:
			c.visible = false

	var b = SNOW.new()
	b.team = 1
	b.alive = true
	b.pos = Vector2.ZERO
	b.radius = 90.0
	b.novas.clear()
	b.marks.clear()

	# ① 本体（外观特写）
	await _shot("xq_idle", b, 2.4)

	# ② 冰霜圈三阶段：把 r/t 直接摆进去，不跑逻辑
	b.radius = 62.0
	var fr: float = b.frost_radius()
	b.marks = [{"p": Vector2.ZERO, "r": fr, "t": 0.55, "seed": 1.7}]
	b.novas = [{"r": fr, "t": 0.05, "seed": 2.3}]
	await _shot("xq_nova_a", b, 1.0)

	b.marks[0]["t"] = 0.30
	b.novas = [{"r": fr, "t": 0.40, "seed": 2.3}]
	await _shot("xq_nova_b", b, 1.0)

	b.marks[0]["t"] = 0.10
	b.novas = [{"r": fr, "t": 0.80, "seed": 2.3}]
	await _shot("xq_nova_c", b, 1.0)

	print("[初雪] 完成")
	quit(0)
