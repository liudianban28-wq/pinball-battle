extends SceneTree

# 强尼球外观验收（临时工具）
#   godot --windowed --path <项目> --script "res://_工具/画强尼.gd"
# 出图（user://）：
#   johnny_01_开枪.png    实战视角 · 开火峰值
#   johnny_02_待机.png    实战视角 · 待机
#   johnny_03_球库.png    名单页球库图标
#   johnny_04_特写待机.png 3 倍镜头 · 待机（看双枪间距 / 外张角）
#   johnny_05_特写开火.png 3 倍镜头 · 开火峰值（看枪口焰 / 后坐位移）

const ZOOM_IN := 3.0

var main = null
var jn = null
var tg = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画强尼_roster.json"
	root.add_child(main)
	_run.call_deferred()


func _shot(tag: String) -> void:
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://johnny_%s.png" % tag)
	print("[强尼] %-12s 图=%s" % [tag, str(img.get_size())])


func _ball(path: String, at: Vector2, team_i: int):
	var b = load(path).new()
	b.world = main
	b.pos = at
	b.vel = Vector2.ZERO
	b.team = team_i
	b.hp = b.max_hp
	b.alive = true
	b.on_spawn()
	return b


# 把镜头拉到球身上（3 倍），只看枪不看场地
func _zoom_on(target_pos: Vector2) -> void:
	main.world_zoom = ZOOM_IN
	main.world_off = Vector2(600, 600) - target_pos * ZOOM_IN


# 还原成正常的实战视角
func _unzoom() -> void:
	main.world_zoom = main.arena_screen.size.x / main.ARENA.size.x
	main.world_off = main.arena_screen.position - main.ARENA.position * main.world_zoom


func _run() -> void:
	await process_frame
	root.size = Vector2i(1200, 1200)
	for _i in 6:
		await process_frame

	main._set_arena(820.0, false)
	main.start_battle.call_deferred()
	for _i in 120:
		await process_frame
		if main.state == "battle":
			break

	var c: Vector2 = main.ARENA.get_center()
	jn = _ball("res://balls/johnny.gd", c + Vector2(-190, 0), 1)
	tg = _ball("res://balls/steel_coil.gd", c + Vector2(210, 40), 2)
	tg.invulnerable = true
	main.balls = [jn, tg]
	for b in main.balls:
		b.world = main

	# 待机（枪口正对目标、还没开枪）
	jn._cd = 99.0
	for _i in 8:
		await process_frame
	await _shot("02_待机")

	# 开枪：等到枪口焰起来那一两帧
	# ⚠ 别指望"等它自己开枪"再截：枪口焰只亮 0.11s，等到的往往是已经回正的那一帧。
	#   直接手动触发一次开火，下一帧就截，才能拍到峰值
	jn._cd = 0.0
	jn._fire()
	# ⚠ 手动打完这一发就把索敌关掉：3 倍镜头重绘一帧就要几十毫秒，等着的这几帧里
	#   它自己会再开一枪（另一只手），截出来就变成"双枪齐射"了
	jn.fire_range = 0.0
	jn._cd = 99.0
	# ⚠ 枪口焰只亮 0.11s，而 queue_redraw → frame_post_draw 中间会过好几帧，
	#   等它自然衰减再截一定拍空。所以截图前把 flash/smoke 计时器每帧按住不放
	# ⚠ 只按住"真的开了那一把"的计时器：两把都按住会拍出双枪齐射的假象
	var act := [jn._flash[0] >= 0.0, jn._flash[1] >= 0.0]
	for _i in 4:
		for h in 2:
			if act[h]:
				jn._flash[h] = 0.02
				jn._smoke[h] = 0.12
		await process_frame
	for h in 2:
		if act[h]:
			jn._flash[h] = 0.02
			jn._smoke[h] = 0.12
	await _shot("01_开枪")

	# 特写：同一次开火，3 倍镜头看枪口焰贴不贴、枪身退了多远
	# ⚠ 3 倍镜头重绘一帧要几十毫秒，焰（0.11s）会在拍到之前烧完，所以这里连着几帧
	#   把 flash/smoke/recoil 三个计时器都按住，让他们停在"峰值那一帧"
	_zoom_on(jn.pos)
	for _i in 5:
		for h in 2:
			if act[h]:
				jn._flash[h] = 0.02
				jn._smoke[h] = 0.12
		jn._recoil[0 if act[0] else 1] = 0.01
		await process_frame
	await _shot("05_特写开火")

	# 特写待机：让两只手都回正（_recoil 拉到 9s），焰和烟都关掉
	for h in 2:
		jn._recoil[h] = 9.0
		jn._flash[h] = -1.0
		jn._smoke[h] = -1.0
	jn._case.clear()
	jn._spark.clear()
	await _shot("04_特写待机")

	# 换弹：把 0 号枪的换弹进度钉在 55%，看压暗 + 进度环
	jn._ammo[0] = 0
	jn._reload[0] = 0.0
	for _i in 3:
		jn._reload[0] = jn.reload_time * 0.55
		jn._flash[0] = -1.0
		jn._smoke[0] = -1.0
		await process_frame
	await _shot("06_换弹")
	jn._reload[0] = -1.0
	jn._ammo[0] = jn.mag_size

	# 后面两张是"弹/炸"的演出图：先把球钉死，不然镜头跟着它飘，炸点会跑到面板后面去
	jn.travel_speed = 0.0
	jn.vel = Vector2.ZERO
	jn.pos = c + Vector2(-140.0, 0.0)
	tg.pos = c + Vector2(230.0, 60.0)
	_unzoom()

	# 手炮弹在飞：必出手炮，打完把弹停在半路
	jn.cannon_chance = 1.0
	jn.fire_range = 720.0
	jn._cd = 0.0
	jn._fire()
	jn.fire_range = 0.0
	jn._cd = 99.0
	for _i in 3:
		jn.pos = c + Vector2(-140.0, 0.0)
		jn.vel = Vector2.ZERO
		await process_frame
	await _shot("07_手炮弹")

	# 爆炸：直接在球右边炸一发，把特效计时钉在最炸的那一帧
	jn.blasts.clear()
	jn.pellets.clear()
	jn._blast(jn.pos + Vector2(150.0, 30.0))
	for _i in 4:
		for bl in jn.blasts:
			bl["t"] = 0.09
		jn.pos = c + Vector2(-140.0, 0.0)
		jn.vel = Vector2.ZERO
		await process_frame
	await _shot("08_爆炸")
	jn.blasts.clear()

	# 球库图标：打开名单页，滚到球库那一屏
	_unzoom()
	jn._cd = 99.0
	main._open_setup()
	for _i in 60:
		await process_frame
	main.ui.visible = true
	for _i in 20:
		await process_frame
	await _shot("03_球库")

	quit()
