extends SceneTree

# 球库图标验收（临时工具）：把几颗球放在 220×220 的格子里，走 main._draw_ball_icon
#   也就是球库 / 名单 / 图鉴三处共用的那套画法
#   godot --windowed --path <项目> --script "res://_工具/画球图标.gd"
# 出图：user://ico_check.png

const ANTI := preload("res://balls/anti_air.gd")
const CAGE := preload("res://balls/cage.gd")
const STONE := preload("res://balls/stone.gd")
const SWORD := preload("res://balls/sword.gd")
const SONIC := preload("res://balls/sonic.gd")

var main = null


class IconBox extends Control:
	var ball = null
	var hook = null
	var title := ""

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.10, 0.11))
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.42, 0.48, 0.50, 0.55), false, 2.0)
		if hook != null and ball != null:
			hook._draw_ball_icon(self, ball)
		if title != "":
			var f: Font = ThemeDB.fallback_font
			draw_string(f, Vector2(10, size.y - 12), title,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.86, 0.90, 0.92))


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画球图标_roster.json"     # ⚠ add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	root.size = Vector2i(1420, 420)
	main.visible = false
	for c in main.get_children():
		if c is CanvasLayer:
			c.visible = false
	for _i in 6:
		await process_frame

	var list: Array = [
		[ANTI.new(), "防空球"],
		[CAGE.new(), "囚笼球"],
		[STONE.new(), "石头球"],
		[SWORD.new(), "圣剑球"],
		[SONIC.new(), "音速球"],
	]
	var x := 40.0
	for item in list:
		var ball = item[0]
		ball.pos = Vector2.ZERO
		var box := IconBox.new()
		box.ball = ball
		box.hook = main
		box.title = String(item[1])
		box.position = Vector2(x, 40.0)
		box.size = Vector2(300.0, 300.0)
		root.add_child(box)
		box.queue_redraw()
		x += 330.0

	for _i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://ico_check.png")
	print("[图标] -> %s" % str(img.get_size()))
	quit()
