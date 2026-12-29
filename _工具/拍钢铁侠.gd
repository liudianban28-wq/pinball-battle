extends SceneTree
# 出图：钢铁侠球射击外观（激光弹 / 枪口闪光 / 命中火花 / 浮游装置 + 光束）
#   godot --windowed --path "D:\我的项目\弹球对战" --resolution 1080x1920 --script "res://_工具/拍钢铁侠.gd"

const IRON := preload("res://balls/ironman.gd")
const BB := preload("res://ball_base.gd")
const OUT := "res://_工具/_tmp/"

var main = null
var iron = null
var foe = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_拍钢铁侠.json"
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

	iron = IRON.new()
	iron.world = main
	iron.team = 1
	iron.pos = Vector2(360, 470)
	iron.travel_speed = 0.0
	iron.alive = true
	iron.on_spawn()
	iron.hp = 99999.0
	iron.max_hp = 99999.0
	iron.laser_interval = 99.0
	iron.laser_lead = 0.0
	iron.laser_aim_jitter = 0.0
	iron.laser_hit_charge_min = 0.0
	iron.laser_hit_charge_max = 0.0
	iron.charge_rate = 0.0
	iron.drone_life = 99.0
	main.balls = [iron]
	iron.on_spawn()

	foe = BB.new()
	foe.display_name = "靶子"
	foe.world = main
	foe.team = 2
	foe.pos = Vector2(760, 470)
	foe.radius = 55.0
	foe.color = Color("#c0392b")
	foe.hp = 99999.0
	foe.max_hp = 99999.0
	foe.travel_speed = 0.0
	foe.mass = 10.0
	foe.alive = true
	foe.on_spawn()
	main.balls.append(foe)


func _shot(shot_name: String) -> void:
	await process_frame
	await process_frame
	var img: Image = get_root().get_texture().get_image()
	img.save_png(OUT + shot_name + ".png")
	print("  拍下 ", shot_name)


func _wait(n: int) -> void:
	for _i in n:
		await physics_frame


func _run() -> void:
	for _i in 30:
		await process_frame

	_build()
	await _wait(4)

	# ⓪ 球体外观 + 球面双蓄力环（条① 118/150 已过速射刻度；条② 430/1000）
	iron._bar1 = 118.0
	iron._bar2 = 430.0
	await _wait(2)
	await _shot("钢铁侠_蓄力环")
	iron._bar1 = 0.0
	iron._bar2 = 0.0

	# ① 出膛瞬间：枪口闪光 + 激光弹头
	iron._fire_lasers()
	await _wait(2)
	await _shot("钢铁侠_出膛")

	# ② 激光飞行中段
	await _wait(6)
	await _shot("钢铁侠_激光飞行")

	# ③ 命中火花
	await _wait(9)
	await _shot("钢铁侠_命中")

	# ④ 浮游释放：爆点 + 装置弹出
	await _wait(30)
	iron._bar1 = 140.0
	iron._deploy_drones()
	await _wait(5)
	await _shot("钢铁侠_释放")

	# ⑤ 浮游锁定 + 光束 + 持续灼烧火花
	await _wait(55)
	await _shot("钢铁侠_浮游光束")

	# ⑥ 追踪导弹：蓄力条① 到 100 从背后甩出 → 蛇形转弯追向目标
	iron._clear_drones()
	iron._sparks.clear()
	iron._flashes.clear()
	iron._bar1 = 0.0
	iron._bar2 = 0.0
	iron.pos = Vector2(600, 660)
	iron._front = Vector2.RIGHT
	iron._vis_front = Vector2.RIGHT
	foe.pos = Vector2(1040, 660)
	iron.missile_count = 5.0
	iron._fire_missiles()
	await _wait(2)
	await _shot("钢铁侠_导弹0")
	await _wait(7)
	await _shot("钢铁侠_导弹1")
	await _wait(14)
	await _shot("钢铁侠_导弹2")

	# ⑦ 导弹命中爆炸（035 爆炸图集）
	for _i in 120:
		if not iron._booms.is_empty():
			break
		await _wait(1)
	await _shot("钢铁侠_爆炸1")
	await _wait(7)
	await _shot("钢铁侠_爆炸2")
	await _wait(12)
	await _shot("钢铁侠_爆炸3")

	print("完")
	quit()
