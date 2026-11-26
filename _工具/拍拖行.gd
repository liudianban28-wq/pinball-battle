extends SceneTree
# 出图：插中人之后「顶着人飞到墙边」的三连拍
#   godot --windowed --path "D:\我的项目\弹球对战" --resolution 1080x1920 --script "res://_工具/拍拖行.gd"
#
# ⚠ 这张图专门验收 2026-11-25：「海王插到人应该顺着三叉戟的速度插到墙面，
#   我看你现在做的像是碰到球直接瞬移到墙上去了」
#   三张图的【离墙距离】应该是一路缩小的，而不是第一张就已经贴墙。

const TRIDENT := preload("res://balls/trident.gd")
const BB := preload("res://ball_base.gd")
const OUT := "res://_工具/_tmp/"

var main = null
var tri = null
var foe = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_拍拖行.json"
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var img: Image = get_root().get_texture().get_image()
	img.save_png(OUT + name + ".png")
	print("  拍下 %s  （离墙 %.0f）" % [name, _gap()])


func _gap() -> float:
	var a: Rect2 = main.ARENA
	return minf(minf(foe.pos.x - a.position.x - foe.radius, a.end.x - foe.pos.x - foe.radius),
		minf(foe.pos.y - a.position.y - foe.radius, a.end.y - foe.pos.y - foe.radius))


func _run() -> void:
	for _i in 30:
		await process_frame

	for b in main.balls:
		b.alive = false
	main.balls = []
	main.state = "battle"
	if main.ui != null and is_instance_valid(main.ui):
		main.ui.visible = false
	main.game_time = 0.0
	main.time_limit = 0.0
	main.over_time = 0.0

	tri = TRIDENT.new()
	tri.world = main
	tri.team = 1
	tri.pos = Vector2(150, 410)
	tri.travel_speed = 0.0
	tri.alive = true
	main.balls = [tri]
	tri.on_spawn()
	tri.hp = tri.max_hp

	foe = BB.new()
	foe.display_name = "靶子"
	foe.world = main
	foe.team = 2
	foe.pos = Vector2(470, 410)
	foe.radius = 55.0
	foe.color = Color("#c0392b")
	foe.hp = 9999.0
	foe.max_hp = 9999.0
	foe.travel_speed = 0.0
	foe.mass = 10.0
	foe.contact_damage = 0.0
	foe.alive = true
	foe.on_spawn()
	main.balls.append(foe)

	# 等它掷出去、扎中人、进入拖行
	for _i in 400:
		await physics_frame
		if tri.drag_hit != null:
			break
	if tri.drag_hit == null:
		print("没进拖行（戟没扎到人）—— 检查摆位")
		quit()
		return

	# ⚠ 实拍原速是 2100px/s，一帧走 35px，200 多像素的拖行 6 帧就完了，
	#   连拍根本抓不到中间过程。这里只把【镜头】放慢：进拖行后把 throw_speed
	#   调小，让同一段位移摊到几十帧上（对局里不会这么做，这是拍图专用）
	tri.throw_speed = 200.0

	# 三连拍：中间各隔 3 帧，看得出人被一路顶过去
	await _shot("拖行_1")
	for _i in 6:
		await physics_frame
	await _shot("拖行_2")
	for _i in 8:
		await physics_frame
	await _shot("拖行_3")
	for _i in 200:
		await physics_frame
		if tri.drag_hit == null:
			break
	for _i in 4:
		await physics_frame
	await _shot("拖行_4_到墙")

	print("完")
	quit()
