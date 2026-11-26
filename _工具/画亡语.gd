extends SceneTree

# 大圣「亡语 = 消失」的画面验收（临时工具）。
#   godot --windowed --path <项目> --script "res://_工具/画亡语.gd"
# 出图：user://husk_01_死前.png / husk_02_死后.png
# 看的是：本体不画之后，血量数字 / 球名 / 队色光环 / 护盾有没有浮在空处

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画亡语_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://husk_%s.png" % name)
	print("[亡语] %-10s 图=%s" % [name, str(img.get_size())])


func _ball(path: String, at: Vector2):
	var b = load(path).new()
	b.world = main
	b.pos = at
	b.vel = Vector2.ZERO
	b.hp = b.max_hp
	b.alive = true
	b.on_spawn()
	return b


func _run() -> void:
	await process_frame
	root.size = Vector2i(1080, 1920)
	for _i in 6:
		await process_frame

	main._set_arena(820.0, false)
	main.start_battle.call_deferred()
	for _i in 120:
		await process_frame
		if main.state == "battle" and main.game_time > 0.2:
			break

	var mid: Vector2 = main.ARENA.get_center()
	var d = _ball("res://balls/dasheng.gd", mid + Vector2(-160, 0))
	d.contact_damage = 0.0
	d.team = 1                       # 给个队伍，好看队色光环会不会留在原地
	var foe = _ball("res://balls/steel_coil.gd", mid + Vector2(220, 0))
	foe.invulnerable = true
	foe.contact_damage = 0.0
	foe.team = 2
	main.balls = [d, foe]
	for b in main.balls:
		b.world = main

	for _i in 30:
		await process_frame
	await _shot("01_死前")

	main.damage(d, 99999.0, foe)
	for _i in 40:
		await process_frame
	print("[亡语] pending_death=%s alive=%s is_gone=%s 毛猴=%d"
		% [str(d.pending_death), str(d.alive), str(d.is_gone()), d.minions_left])
	await _shot("02_死后")

	quit()
