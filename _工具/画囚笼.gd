extends SceneTree

# 囚笼球出图：一颗囚笼球 + 三颗沙包 → 拍「笼子关着人」「刚砸下来的瞬间」两张
#   "...godot.exe" --windowed --path "D:\我的项目\弹球对战" \
#       --script "res://_工具/画囚笼.gd"
# 出图：user://cage_hold.png / user://cage_slam.png / user://cage_full.png

const CAGE := preload("res://balls/cage.gd")

var main = null
var win := Vector2i(1080, 1920)
var a = null
var foes: Array = []


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画囚笼_roster.json"   # ⚠ add_child 之前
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
	print("[囚笼] %s -> %s" % [tag, str(img.get_size())])
	main.set_physics_process(true)


func _afield():
	return a.field_ref.get_ref()


func _run() -> void:
	await process_frame
	root.size = win
	for _i in 8:
		await process_frame

	a = CAGE.new()
	a.team = 1
	foes = [a]
	for i in 3:
		var b = CAGE.new()
		b.team = 2
		b.cage_count = 0.0         # 沙包不砸笼，画面里只留囚笼球自己的笼子
		b.max_hp = 9999.0
		b.hp = 9999.0
		foes.append(b)
	main.balls = foes
	main.start_battle()
	await process_frame

	var ar: Rect2 = main.ARENA
	var side: float = ar.size.x
	a.pos = Vector2(side * 0.20, side * 0.20)
	a.travel_speed = 0.0
	a.shake_amp = 0.0              # 出图别抖，不然截图糊
	a.wall_damage = 0.0            # 也不打伤害，免得沙包被打死画面空掉
	a.wall_heal = 0.0

	# 一只大笼罩住一颗沙包，另外两只散开当背景
	var c1 := Vector2(side * 0.50, side * 0.42)
	var c2 := Vector2(side * 0.20, side * 0.76)
	var c3 := Vector2(side * 0.80, side * 0.18)
	var f = _afield()
	f.cages.clear()
	f.add_cage(c1, side * 0.21, 0.0, 60.0)
	f.add_cage(c2, side * 0.15, 0.0, 60.0)
	f.add_cage(c3, side * 0.13, 0.0, 60.0)

	foes[1].pos = c1
	foes[1].vel = Vector2(280.0, 0.0)
	foes[1].travel_speed = 280.0
	# 另外两颗放在笼子【外面】，用来对比「空笼」和「关着人的笼」
	foes[2].pos = c2 + Vector2(side * 0.30, 0.0)
	foes[2].vel = Vector2(-200.0, 60.0)
	foes[2].travel_speed = 220.0
	foes[3].pos = c3 + Vector2(0.0, side * 0.24)
	foes[3].vel = Vector2(0.0, -200.0)
	foes[3].travel_speed = 220.0

	# 让被关住那颗撞几下内壁，笼子会亮起警示红
	for _i in 90:
		await process_frame
	await _shot("cage_hold")

	# ── 砸落瞬间：再来一只，正在往下掉
	f.add_cage(Vector2(side * 0.68, side * 0.62), side * 0.17, 0.30, 60.0)
	for _i in 8:
		await process_frame
	await _shot("cage_slam")

	# ── 全景
	for _i in 24:
		await process_frame
	await _shot("cage_full")

	# ── 多球同场：第二颗囚笼球也砸几轮，检查会不会叠成一坨
	var b2 = CAGE.new()
	b2.team = 1
	b2.cage_count = 3.0
	b2.cage_min_radius = 70.0
	b2.cage_max_radius = 100.0
	b2.spawn_interval = 0.2
	b2.cage_lifetime = 60.0
	b2.slam_time = 0.0
	b2.shake_amp = 0.0
	b2.travel_speed = 0.0
	main.balls.append(b2)
	b2.world = main
	b2.pos = Vector2(side * 0.86, side * 0.86)
	main.contact_props.append(b2.make_contact_prop(main.ARENA))
	var fb = b2.field_ref.get_ref()
	for round_i in 3:
		a._slam(f)
		b2._slam(fb)
		for _i in 6:
			await process_frame
	for _i in 20:
		await process_frame
	print("[囚笼] 两球共 %d 只（a %d + b2 %d）" % [f.cages.size() + fb.cages.size(), f.cages.size(), fb.cages.size()])
	await _shot("cage_multi")

	print("[囚笼] 完成，笼子 %d 只" % f.cages.size())
	quit()
