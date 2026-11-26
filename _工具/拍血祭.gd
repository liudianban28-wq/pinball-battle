extends SceneTree
# 出图：血祭——出招那一刻从球身炸开的一圈血雾
#   godot --windowed --path "D:\我的项目\弹球对战" --resolution 1080x1920 --script "res://_工具/拍血祭.gd"

const TRIDENT := preload("res://balls/trident.gd")
const BB := preload("res://ball_base.gd")
const OUT := "res://_工具/_tmp/"

var main = null
var tri = null
var foe = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_拍血祭.json"
	root.add_child(main)
	_run.call_deferred()


func _build() -> void:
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
	tri.pos = Vector2(370, 400)
	tri.travel_speed = 0.0
	tri.alive = true
	main.balls = [tri]
	tri.on_spawn()
	tri.hp = tri.max_hp
	tri.cd_throw = 99.0        # 只让它用旋
	tri.ult_need = 0.5         # 决战技快点放，好拍到起手那圈血雾
	tri.ult_cost = 14.0
	tri.ult_time = 6.0
	tri.pin_drain_times = 0.0

	foe = BB.new()
	foe.display_name = "靶子"
	foe.world = main
	foe.team = 2
	foe.pos = Vector2(520, 400)
	foe.radius = 55.0
	foe.color = Color("#c0392b")
	foe.hp = 9999.0
	foe.max_hp = 9999.0
	foe.travel_speed = 0.0
	foe.mass = 10.0
	foe.alive = true
	foe.on_spawn()
	main.balls.append(foe)


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var img: Image = get_root().get_texture().get_image()
	img.save_png(OUT + name + ".png")
	print("  拍下 ", name)


func _run() -> void:
	for _i in 30:
		await process_frame

	_build()
	# 直接放一次决战技（脱手计时在仿真里不好等，出图只要那圈血雾）
	tri._begin_ult()
	# 等它淡入满（0.3 秒）再拍，否则拍到的是刚起手那一帧的 20% 透明度
	for _i in 26:
		await physics_frame
	await _shot("血祭_起手")

	# 再等一会儿看雾散开
	for _i in 8:
		await physics_frame
	await _shot("血祭_扩散")

	print("完")
	quit()
