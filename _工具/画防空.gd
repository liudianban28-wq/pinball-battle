extends SceneTree

# 防空球出图：造一颗防空球 + 三个敌人 → 卡在「警报期」拍一张、卡在「爆炸瞬间」拍一张
#   "...godot.exe" --windowed --path "D:\我的项目\弹球对战" \
#       --script "res://_工具/画防空.gd"
# 出图：user://aa_warn.png / user://aa_bomb.png

const ANTI := preload("res://balls/anti_air.gd")

var main = null
var win := Vector2i(1080, 1920)
var aa = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画防空_roster.json"   # ⚠ add_child 之前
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
	print("[防空] %s -> %s" % [tag, str(img.get_size())])
	main.set_physics_process(true)


func _run() -> void:
	await process_frame
	root.size = win
	for _i in 8:
		await process_frame

	aa = ANTI.new()
	aa.team = 1
	aa.radius = 62.0
	var foes: Array = [aa]
	for i in 3:
		var b = main.BALL_TYPES[i].new()
		b.team = 2
		b.max_hp = 9999.0
		b.hp = 9999.0
		foes.append(b)
	main.balls = foes
	main.start_battle()
	await process_frame

	# 摆位：防空球站上边，敌人散在场地里（都钉住别乱跑）
	aa.pos = Vector2(main.ARENA.size.x * 0.5, main.ARENA.size.y * 0.14)
	for f in 3:
		var b = foes[1 + f]
		b.pos = Vector2(main.ARENA.size.x * (0.30 + 0.20 * f), main.ARENA.size.y * 0.62)
		b.travel_speed = 0.0

	aa.on_spawn()
	aa.interval = 0.8
	aa.warn_time = 6.0                # 警报拉长，好卡在中间拍
	aa.waves = 3.0
	aa.shells = 4.0
	aa.wave_gap = 0.5
	aa.shell_gap = 0.10
	aa.lead_time = 0.55
	aa.zone_min = 520.0
	aa.zone_max = 520.0
	aa.blast_r = 110.0
	aa.shell_damage = 0.0             # 出图不打伤害，免得敌人死光影响画面
	aa.shake_amp = 0.0                # 出图别抖，不然截图糊

	# ── 警报期
	for i in 240:
		await process_frame
		if aa.phase == 1 and aa.phase_t > 1.6:
			break
	print("  phase=%d zone=%s hw=%.0f" % [aa.phase, str(aa.zone_c), aa.zone_hw])
	await _shot("aa_warn")

	# 缩短警报，进轰炸
	aa.warn_time = 0.1
	for i in 240:
		await process_frame
		if aa.phase == 2 and not aa.booms.is_empty():
			break
	for i in 4:
		await process_frame
	await _shot("aa_bomb")

	# 再补一张炸到一半的
	for i in 20:
		await process_frame
	await _shot("aa_bomb2")

	print("[防空] 完成，zone_c=%s" % str(aa.zone_c))
	quit()
