extends SceneTree

# 音符球出图：一张战场全景（看音符多彩 + 波）、一张本体特写（黑胶盘面）、
# 一张球库图标（跟球库/名单/图鉴三处共用的那套画法对一下）
#   godot --windowed --path "D:\我的项目\弹球对战" --script "res://_工具/画音符.gd"
# 出图：user://note_wave.png / user://note_body.png / user://note_icon.png

const MUSIC := preload("res://balls/music.gd")
const STONE := preload("res://balls/stone.gd")

var main = null
var win := Vector2i(1080, 1920)
var a = null                    # 主角：音符球
var foes: Array = []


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


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画音符_roster.json"    # ⚠ add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(tag: String) -> void:
	main.set_physics_process(false)
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://%s.png" % tag)
	print("[音符] %s -> %s" % [tag, str(img.get_size())])
	main.set_physics_process(true)


func _run() -> void:
	await process_frame
	root.size = win
	for _i in 8:
		await process_frame

	a = MUSIC.new()
	a.team = 1
	a.max_hp = 9999.0
	a.hp = 9999.0
	# ⚠ 参数必须在 start_battle 之前设：on_spawn 里 cool_t = wave_interval，
	#   开完战再改，第一波还是得等 6 秒才出（第一次出图就栽在这儿，画面里一个音符都没有）
	a.wave_interval = 0.6
	a.wave_interval_step = 0.0
	a.wave_interval_min = 0.6
	a.note_count = 14.0
	a.wave_life = 6.0
	a.wave_reach = 900.0
	foes = [a]
	# 两颗沙包：一颗近一颗远，让波扫到、音符铺开
	for i in 2:
		var s = STONE.new()
		s.team = 2
		s.max_hp = 9999.0
		s.hp = 9999.0
		s.travel_speed = 0.0
		foes.append(s)
	main.balls = foes
	main.start_battle()
	await process_frame

	var ar: Rect2 = main.ARENA
	var side: float = ar.size.x
	a.pos = Vector2(side * 0.42, side * 0.40)
	a.travel_speed = 0.0
	a.cool_t = 0.0
	foes[1].pos = Vector2(side * 0.72, side * 0.30)
	foes[1].vel = Vector2.ZERO
	foes[2].pos = Vector2(side * 0.30, side * 0.72)
	foes[2].vel = Vector2.ZERO

	# 等一波荡开、音符铺满
	#   ⚠ 波是 150 单位/秒 往外走的，等 40 帧它才刚出球体（半径 62）——
	#     第一次出图就是等太短，波被自己的盘面盖住，画面里一个音符都没有
	for _i in 150:
		await process_frame
	await _shot("note_wave")
	print("[音符] 在途波数 %d，音符数 %.0f" % [a.waves.size(), a.note_count])

	# ── 波前特写：球心右上一点，能同时看到球和音符
	var wscr: Vector2 = main.world_off + (a.pos + Vector2(120.0, -90.0)) * main.world_zoom
	var wide := Rect2i(Vector2i(wscr - Vector2(400.0, 400.0)), Vector2i(800, 800))
	var imw: Image = root.get_texture().get_image()
	wide = wide.intersection(Rect2i(Vector2i.ZERO, imw.get_size()))
	if wide.size.x > 8 and wide.size.y > 8:
		imw.get_region(wide).save_png("user://note_front.png")
		print("[音符] note_front -> %s" % str(wide.size))

	# ── 本体特写：把球心换算到屏幕坐标，裁一块 620×620
	var scr: Vector2 = main.world_off + a.pos * main.world_zoom
	var half: float = 310.0
	var box := Rect2i(Vector2i(scr - Vector2(half, half)), Vector2i(int(half * 2.0), int(half * 2.0)))
	var img: Image = root.get_texture().get_image()
	var lim := Rect2i(Vector2i.ZERO, img.get_size())
	box = box.intersection(lim)
	if box.size.x > 8 and box.size.y > 8:
		var crop: Image = img.get_region(box)
		crop.save_png("user://note_body.png")
		print("[音符] note_body -> %s（球心屏幕 %.0f,%.0f）" % [str(crop.get_size()), scr.x, scr.y])

	# ── 球库图标：300 格子走 main._draw_ball_icon，跟球库里看到的一模一样
	var icon_ball = MUSIC.new()
	icon_ball.pos = Vector2.ZERO
	var ib := IconBox.new()
	ib.ball = icon_ball
	ib.hook = main
	ib.title = "音符球（球库图标）"
	ib.position = Vector2(60.0, 60.0)
	ib.size = Vector2(300.0, 300.0)
	root.add_child(ib)
	ib.queue_redraw()
	var ib2 := IconBox.new()
	var st = STONE.new()
	st.pos = Vector2.ZERO
	ib2.ball = st
	ib2.hook = main
	ib2.title = "石头球（对照）"
	ib2.position = Vector2(400.0, 60.0)
	ib2.size = Vector2(300.0, 300.0)
	root.add_child(ib2)
	ib2.queue_redraw()
	for _i in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img2: Image = root.get_texture().get_image()
	img2.save_png("user://note_icon.png")
	print("[音符] note_icon -> %s" % str(img2.get_size()))

	print("[音符] 完成")
	quit()
