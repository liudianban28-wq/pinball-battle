extends SceneTree
# 出图：三叉戟球的三个姿态（待机 / 旋转 / 刺出钉墙）
#   godot --windowed --path "D:\我的项目\弹球对战" --script "res://_工具/拍三叉戟.gd"

const TRIDENT := preload("res://balls/trident.gd")
const BB := preload("res://ball_base.gd")
const OUT := "res://_工具/_tmp/"

var main = null
var tri = null
var foe = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_拍三叉戟.json"
	root.add_child(main)
	_run.call_deferred()


func _build(tri_at: Vector2, foe_at: Vector2) -> void:
	for b in main.balls:
		b.alive = false
	main.balls = []
	main.state = "battle"
	# ⚠ 名单页那套 Control 是 start_battle() 里才 visible=false 的，直接改 state 不会关，
	#   不关的话截到的是名单页（上一次就白拍了）
	if main.ui != null and is_instance_valid(main.ui):
		main.ui.visible = false
	main.game_time = 0.0
	main.time_limit = 0.0
	main.over_time = 0.0

	tri = TRIDENT.new()
	tri.world = main
	tri.team = 1
	tri.pos = tri_at
	tri.travel_speed = 0.0
	tri.alive = true
	main.balls = [tri]
	tri.on_spawn()
	tri.hp = tri.max_hp

	foe = BB.new()
	foe.display_name = "靶子"
	foe.world = main
	foe.team = 2
	foe.pos = foe_at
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


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var img: Image = get_root().get_texture().get_image()
	img.save_png(OUT + name + ".png")
	print("  拍下 ", name)


func _run() -> void:
	for _i in 30:
		await process_frame

	print("① 待机")
	_build(Vector2(410, 500), Vector2(1100, 500))    # 敌人在射程外，只站着
	tri.cd_spin = 99.0
	tri.cd_throw = 99.0
	for _i in 20:
		await physics_frame
	await _shot("三叉戟_待机")

	print("② 旋转")
	_build(Vector2(410, 410), Vector2(560, 410))
	tri.cd_throw = 99.0        # 掷优先了，得封住它才肯转
	# 等它进旋转且转到中途
	for _i in 200:
		await physics_frame
		if tri.mode == 1 and tri.mode_t > 0.22:
			break
	await _shot("三叉戟_旋转")

	print("⑥ 旋转中段定格（把戟摆进画面看残影）")
	_build(Vector2(410, 410), Vector2(640, 400))
	tri.cd_throw = 99.0
	for _i in 200:
		await physics_frame
		if tri.mode == 1:
			break
	# 定格：把 spin_time 拉长 8 倍，进度 k 保持不变，这样多等两帧也几乎不转
	tri.spin_time *= 8.0
	tri.mode_t = tri.spin_time * 0.55
	tri.spin_angle = 1.05
	tri.spear_dir = Vector2.UP.rotated(1.05)   # 摆姿势时方向和角度要一起改，不然戟和残影会分家
	for _i in 2:
		await process_frame
	await _shot("三叉戟_扇面")

	print("③ 掷出飞行中")
	_build(Vector2(150, 410), Vector2(900, 410))
	for _i in 300:
		await physics_frame
		if tri.mode == 2 and tri.fly_dist > 260.0:   # THROW
			break
	await _shot("三叉戟_飞行")

	print("④ 扎中人钉墙")
	_build(Vector2(150, 410), Vector2(700, 410))
	for _i in 300:
		await physics_frame
		if tri.mode == 3 and tri.stuck_t > 0.4:      # STUCK
			break
	await _shot("三叉戟_钉墙")

	print("⑤ 飞回来")
	_build(Vector2(150, 410), Vector2(700, 410))
	for _i in 400:
		await physics_frame
		if tri.mode == 4 and tri.spear_back_t > 0.12:  # BACK
			break
	await _shot("三叉戟_收回")

	print("完")
	quit()
