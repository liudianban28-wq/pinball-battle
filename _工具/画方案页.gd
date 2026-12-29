extends SceneTree

# 数值方案条出图（临时工具）
#   godot --windowed --path <项目> --script "res://_工具/画方案页.gd"
# 出图：user://fa_01_方案条.png（三套方案 + 名字行）

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画方案_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(tag: String) -> void:
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://fa_%s.png" % tag)
	print("[方案] %s 图=%s" % [tag, str(img.get_size())])


func _run() -> void:
	await process_frame
	root.size = Vector2i(1080, 1920)
	for _i in 6:
		await process_frame

	var b = load("res://balls/sonic.gd").new()
	b.world = main
	b.alive = true
	b.hp = b.max_hp
	b.pos = main.ARENA.get_center()
	b.on_spawn()
	main.balls = [b]
	main.presets.clear()

	var path := "res://balls/sonic.gd"
	# 三套强度：标准 / 狂暴 / 豆腐（名字也各不一样）
	var mk := func(nm: String, r: float, hp: float, spd: float, dmg: float) -> Dictionary:
		var ps: Dictionary = main._params_of(b, false)
		ps["display_name"] = nm
		ps["radius"] = r
		ps["hp"] = hp
		ps["dash_speed"] = spd
		ps["dash_damage"] = dmg
		return {"name": nm.substr(nm.find("·") + 1) if nm.find("·") >= 0 else nm, "params": ps}

	main.presets[path] = {"active": "狂暴", "items": [
		mk.call("音速球", 80.0, 500.0, 900.0, 6.0),
		mk.call("音速球·狂暴", 110.0, 1200.0, 1800.0, 14.0),
		mk.call("音速球·豆腐", 68.0, 260.0, 620.0, 3.0),
	]}
	# 切到「狂暴」，让球名和数值都对上
	main._preset_apply(b, 0, path, 1)
	for _i in 12:
		await process_frame
	await _shot("01_方案条")

	print("[方案] 当前球名=%s 半径=%.0f 血量=%.0f 方案=%s" %
		[b.display_name, b.radius, b.max_hp, main._preset_active(path)])
	quit()
