extends SceneTree

# 霰弹球外观出图（放大 2.8× 直接画本体，不吃血条/UI 干扰）
#   godot --windowed --path "D:\我的项目\弹球对战" --script "res://_工具/画霰弹.gd"
# 出图：user://sg_idle.png / sg_fire.png / sg_burst.png / sg_icon.png

const SG := preload("res://balls/shotgun.gd")

var main = null
var win := Vector2i(1080, 1920)


class IconBox extends Control:
	var ball = null
	var hook = null
	var title := ""

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.10, 0.09, 0.13))
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.45, 0.42, 0.52, 0.60), false, 2.0)
		if hook != null and ball != null:
			hook._draw_ball_icon(self, ball)
		if title != "":
			var f: Font = ThemeDB.fallback_font
			draw_string(f, Vector2(12, size.y - 14), title,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(0.88, 0.90, 0.94))


class BigBox extends Control:
	var ball = null
	var zoom := 2.4

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.13, 0.17, 0.22))
		# 场地底色参考：球是青绿的，别垫纯黑把轮廓吃掉
		draw_circle(size * 0.5, size.x * 0.47, Color(0.16, 0.21, 0.27))
		if ball != null:
			ball.pos = Vector2.ZERO
			ball.alive = true
			draw_set_transform(size * 0.5, 0.0, Vector2(zoom, zoom))
			ball.draw_extra(self, ThemeDB.fallback_font)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画霰弹_roster.json"    # ⚠ add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _big(tag: String, b) -> void:
	var bb := BigBox.new()
	bb.ball = b
	bb.position = Vector2(40.0, 40.0)
	bb.size = Vector2(660.0, 660.0)
	root.add_child(bb)
	bb.queue_redraw()
	for _i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	# 只留方框那一块：主界面 UI 别混进来
	var img: Image = root.get_texture().get_image()
	var box := Rect2i(Vector2i(40, 40), Vector2i(660, 660))
	img.get_region(box).save_png("user://%s.png" % tag)
	print("[霰弹] %s（2.2×）" % tag)
	bb.queue_free()


func _fake_pellets(b, spread: float) -> void:
	b.pellets.clear()
	var dir: Vector2 = b.aim_dir
	for i in 5:
		var t: float = float(i) / 4.0
		var a: float = dir.angle() + deg_to_rad(spread) * (t - 0.5)
		var v := Vector2(cos(a), sin(a))
		b.pellets.append({
			"pos": v * (b.radius * (2.25 + 0.55 * float(i % 3))),
			"dir": v,
			"trav": b.radius * 1.1,
		})


func _run() -> void:
	await process_frame
	root.size = win
	for _i in 8:
		await process_frame

	# ⚠ 主界面（右侧那排球库/参数面板）是 CanvasLayer，永远盖在普通 CanvasItem 上面。
	#   不关掉它，出图右半边就被面板糊住了
	main.visible = false
	for c in main.get_children():
		if c is CanvasLayer:
			c.visible = false

	var b = SG.new()
	b.team = 1
	b.alive = true
	b.pos = Vector2.ZERO
	b.aim_dir = Vector2.RIGHT
	b.burst_left = 0
	b.volley_count = 0
	b.cool_t = b.fire_interval * 0.5      # 冷却读一半
	b.muzzle = 0.0
	b.pellets.clear()
	await _big("sg_idle", b)

	# 开火瞬间：枪口爆闪 + 一发弹丸刚出膛
	b.muzzle = b.MUZZLE_LIFE * 0.60
	b.cool_t = b.fire_interval
	b.burst_left = 3
	_fake_pellets(b, 30.0)
	await _big("sg_fire", b)

	# 连喷中段：火焰弱一点、弹丸铺满扇面
	b.muzzle = b.MUZZLE_LIFE * 0.30
	b.burst_left = 1
	_fake_pellets(b, 46.0)
	await _big("sg_burst", b)

	# 球库图标
	b.burst_left = 0
	b.muzzle = 0.0
	b.pellets.clear()
	b.cool_t = b.fire_interval * 0.5
	var ib := IconBox.new()
	var icon_ball = SG.new()
	icon_ball.pos = Vector2.ZERO
	icon_ball.aim_dir = Vector2.RIGHT
	icon_ball.cool_t = icon_ball.fire_interval * 0.5
	ib.ball = icon_ball
	ib.hook = main
	ib.title = "霰弹球（球库图标）"
	ib.position = Vector2(60.0, 60.0)
	ib.size = Vector2(320.0, 320.0)
	root.add_child(ib)
	ib.queue_redraw()
	for _i in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("user://sg_icon.png")
	print("[霰弹] 完成")
	quit()
