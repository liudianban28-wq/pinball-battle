extends SceneTree
# 出图：海皇钉住人的那一段（戟血条 + 被钉的人 + 绿色回血飘字）
#   godot --windowed --path "D:\我的项目\弹球对战" --resolution 1080x1920 --script "res://_工具/拍海皇吸血.gd"
#
# ⚠ 这张图专门验收 2026-11-25 用户点名的两件事：
#   ① 「你妈的海皇回血的数字呢」→ 屏幕上要有绿色 +N
#   ② 「三叉戟有血条」→ 被钉的人头顶那根金→红的条

const TRIDENT := preload("res://balls/trident.gd")
const BB := preload("res://ball_base.gd")
const OUT := "res://_工具/_tmp/"

var main = null
var tri = null
var foe = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_拍海皇吸血.json"
	root.add_child(main)
	_run.call_deferred()


func _build(tri_at: Vector2, foe_at: Vector2, foe_atk: float) -> void:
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
	tri.pos = tri_at
	tri.travel_speed = 0.0
	tri.alive = true
	main.balls = [tri]
	tri.on_spawn()
	tri.hp = tri.max_hp
	tri.pin_drain_times = 3.0       # 一秒抽 3 次 → 绿字密一点，一眼看得见
	tri.pin_drain_dmg = 6.0
	tri.pin_leech = 1.0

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
	foe.contact_damage = foe_atk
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

	print("① 钉住 + 绿字（海皇残血，才看得出在回）")
	_build(Vector2(150, 410), Vector2(700, 410), 10.0)
	for _i in 300:
		await physics_frame
		if tri.mode == 3:                       # STUCK
			# 定了位置之后把海皇打成残血，绿字才跳得出来
			tri.hp = tri.max_hp * 0.32
			break
	# 等到「画面里正有一个绿色回血字」的那一刻再拍
	#   ⚠ 不能只判 floats.size() > 0 —— 被抽血的那位一直在冒【红】字，
	#     一帧就满足了，拍下去根本拍不到绿字（第一次就是这么白拍的）
	for _i in 200:
		await physics_frame
		var got_green := false
		for f in main.floats:
			if str(f.get("text", "")).begins_with("+"):
				got_green = true
				break
		if got_green and tri.mode == 3:
			break
	await _shot("海皇_吸血")

	print("② 戟被砸掉一截（血条变短，看得见在拉锯）")
	_build(Vector2(150, 410), Vector2(700, 410), 10.0)
	for _i in 300:
		await physics_frame
		if tri.mode == 3:
			break
	# ⚠ 改 pin_hp 没用：这一钉的上限在钉下去那一刻就定死了（pin_hp_max）。
	#   要演示「条子变短」，就直接把当前戟血打下去、并让平滑显示追过来；
	#   同时把「磨血/抽血/计时」全停掉，否则拍的时候它已经挣脱或收回了
	#   （上一版就是这么拍到一张「戟已经在飞回来」的图）
	tri.stuck_t = 60.0
	tri.pin_drain_times = 0.0
	tri.pin_hp_cur = tri.pin_hp_max * 0.32
	for _i in 45:
		await physics_frame
	await _shot("海皇_戟残")

	print("完")
	quit()
