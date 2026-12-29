extends SceneTree

# 雪球外观出图（2026-12-17）
#   godot --windowed --path "D:\我的项目\弹球对战" --script "res://_工具/画雪球.gd"
# 出图：user://xb_look.png（雪球滚大并卷住一颗小球的样子）

const SNOW := preload("res://balls/snowball.gd")
const BASE := preload("res://ball_base.gd")

var main = null
var win := Vector2i(1080, 1080)


class BigBox extends Control:
	var ball = null
	var victim = null
	var extra: Array = []

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.10, 0.13, 0.18))
		draw_circle(size * 0.5, size.x * 0.46, Color(0.13, 0.18, 0.24))
		if ball != null:
			ball.draw_extra(self, ThemeDB.fallback_font)
		for eb in extra:
			eb.draw_extra(self, ThemeDB.fallback_font)


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画雪球_roster.json"
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	root.size = win
	for _i in 8:
		await process_frame
	main.visible = false
	for c in main.get_children():
		if c is CanvasLayer:
			c.visible = false

	var b = SNOW.new()
	b.alive = true
	b.base_r = 150.0
	b.radius = 150.0
	b.roll_dist = 1200.0
	b.radius_gain = 2.0
	b.rolled = 520.0
	b._last_dir = Vector2(1.0, -0.28).normalized()
	b.vel = b._last_dir * 200.0
	b.radius = b.base_r * (1.0 + b.radius_gain * b.rolled / b.roll_dist)
	b.flash = 0.0
	# 模拟滚一段路，让贴图雪尘在身后拉出尾巴（静止照也能看出「向前滚」）
	b.pos = Vector2(500.0, 540.0) - b._last_dir * 46.0 * 8.0
	for _f in 46:
		b.pos += b._last_dir * 8.0
		b._spawn_trail_puff()
		b._tick_puffs(1.0 / 60.0)
	b.pos = Vector2(500.0, 540.0)

	var v = BASE.new()
	v.alive = true
	v.radius = 62.0
	v.color = Color("#d86a4a")
	v.pos = b.pos + Vector2(52.0, -22.0)
	b.held = [{"v": v}]   # 让它被画成雪球里的虚像（main 里被卷球的实体会跳过不画）

	# 右侧三颗：表面雪纹顺行进方向（右）平移 0 / 70 / 140px 的对照，展示「向前流」
	var extra: Array = []
	for i in 3:
		var eb = SNOW.new()
		eb.alive = true
		eb.base_r = 150.0
		eb.radius = 150.0
		eb.rolled = 520.0
		eb._flow = Vector2(70.0 * float(i + 1), 0.0)   # 表面雪纹往前（右）流了 70/140/210px 的对照
		eb._last_dir = b._last_dir
		eb.pos = Vector2(790.0, 230.0 + 300.0 * float(i))
		extra.append(eb)

	var box := BigBox.new()
	box.ball = b
	box.victim = v
	box.extra = extra
	box.position = Vector2(0.0, 0.0)
	box.size = Vector2(1080.0, 1080.0)
	root.add_child(box)
	box.queue_redraw()
	for _i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	box.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://xb_look.png")
	print("[雪球] 出图 user://xb_look.png")
	quit(0)
