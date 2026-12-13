extends SceneTree

# 龙卷球出图：普通形态特写 / 强化形态特写 / 球库图标
#   godot --windowed --path "D:\我的项目\弹球对战" --script "res://_工具/画龙卷.gd"
# 出图：user://tw_body.png / user://tw_vortex.png / user://tw_icon.png

const TORNADO := preload("res://balls/tornado.gd")
const STONE := preload("res://balls/stone.gd")

var main = null
var win := Vector2i(1080, 1920)
var a = null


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


# 放大 4 倍直接画本体（不受血条/飘字/UI 干扰，看得清细节）
class BigBox extends Control:
	var ball = null
	var zoom := 4.0

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.13, 0.17, 0.22))
		# 场地底色参考：龙卷在深色地面上，别用纯黑看
		draw_circle(size * 0.5, size.x * 0.48, Color(0.16, 0.21, 0.27))
		if ball != null:
			ball.pos = Vector2.ZERO
			ball.alive = true
			draw_set_transform(size * 0.5, 0.0, Vector2(zoom, zoom))
			ball.draw_extra(self, ThemeDB.fallback_font)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _big(tag: String, b) -> void:
	var bb := BigBox.new()
	bb.ball = b
	bb.position = Vector2(30.0, 30.0)
	bb.size = Vector2(600.0, 600.0)
	root.add_child(bb)
	bb.queue_redraw()
	for _i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("user://%s.png" % tag)
	print("[龙卷] %s（4×）" % tag)


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画龙卷_roster.json"    # ⚠ add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(tag: String) -> Image:
	main.set_physics_process(false)
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://%s.png" % tag)
	print("[龙卷] %s -> %s" % [tag, str(img.get_size())])
	main.set_physics_process(true)
	return img


func _crop(img: Image, tag: String) -> void:
	var scr: Vector2 = main.world_off + a.pos * main.world_zoom
	var half: float = 330.0
	var box := Rect2i(Vector2i(scr - Vector2(half, half)), Vector2i(int(half * 2.0), int(half * 2.0)))
	box = box.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	if box.size.x > 8 and box.size.y > 8:
		var crop: Image = img.get_region(box)
		crop.save_png("user://%s.png" % tag)
		print("[龙卷] %s -> %s（球心屏幕 %.0f,%.0f）" % [tag, str(crop.get_size()), scr.x, scr.y])


func _run() -> void:
	await process_frame
	root.size = win
	for _i in 8:
		await process_frame

	a = TORNADO.new()
	a.team = 1
	a.max_hp = 9999.0
	a.hp = 9999.0
	var s = STONE.new()
	s.team = 2
	s.max_hp = 9999.0
	s.hp = 9999.0
	s.travel_speed = 0.0
	main.balls = [a, s]
	main.start_battle()
	await process_frame

	var side: float = main.ARENA.size.x
	a.pos = Vector2(side * 0.45, side * 0.45)
	a.travel_speed = 0.0
	a.vel = Vector2.ZERO
	s.pos = Vector2(side * 0.80, side * 0.22)
	s.vel = Vector2.ZERO

	# 平静状态（不吸气、不呼气）
	a.blow = -1.0
	a.spin_ang = 0.0
	for _i in 20:
		await process_frame
	var img1: Image = await _shot("tw_body")
	_crop(img1, "tw_body_crop")

	# 吸气到 60%：高瘦 + 涡眼变亮
	a.blow = 0.28
	for _i in 2:
		await process_frame
	main.set_physics_process(false)
	var img2: Image = await _shot("tw_suck")
	_crop(img2, "tw_suck_crop")
	main.set_physics_process(true)
	a.blow = -1.0

	# 强化形态：本体缩一半 + 大龙卷
	a._enter_vortex()
	for _i in 25:
		await process_frame
	var img3: Image = await _shot("tw_vortex")
	_crop(img3, "tw_vortex_crop")

	# ── 放大看本体（普通 / 吸气 / 强化）──
	a._leave_vortex()
	a.blow = -1.0
	a.spin_ang = 0.0
	await _big("tw_big_plain", a)
	a.blow = 0.28
	await _big("tw_big_suck", a)
	a.blow = -1.0
	a._enter_vortex()
	for _i in 20:
		await process_frame
	await _big("tw_big_vortex", a)

	# 球库图标
	var ib := IconBox.new()
	var icon_ball = TORNADO.new()
	icon_ball.pos = Vector2.ZERO
	ib.ball = icon_ball
	ib.hook = main
	ib.title = "龙卷球（球库图标）"
	ib.position = Vector2(60.0, 60.0)
	ib.size = Vector2(320.0, 320.0)
	root.add_child(ib)
	ib.queue_redraw()
	for _i in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("user://tw_icon.png")
	print("[龙卷] 完成")
	quit()
