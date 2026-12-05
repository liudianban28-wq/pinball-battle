extends SceneTree

# 魔术球三版花纹【动效】出图（逐帧）
# 静态图看不出「挥动」，这里直接把 game_time 一帧一帧往前推，录成序列帧。
# ⚠ 必须 --windowed：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://_工具/画魔术动画.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\magic_anim_00.png ...

const FRAMES := 36
const FPS := 15.0

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画魔术动画_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _ball(at: Vector2, rad: float):
	var b = load("res://balls/magician.gd").new()
	b.world = main
	b.pos = at
	b.vel = Vector2.ZERO
	b.hp = b.max_hp
	b.alive = true
	b.invulnerable = true
	b.contact_damage = 0.0
	b.radius = rad            # 只是画面放大，判定不变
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

	var a = _ball(mid + Vector2(-240, -60), 110.0)
	a.pattern_kind = 0
	var b = _ball(mid + Vector2(0, -60), 110.0)
	b.pattern_kind = 1
	var cc = _ball(mid + Vector2(240, -60), 110.0)
	cc.pattern_kind = 2
	var real = _ball(mid + Vector2(0, 300), 43.0)
	real.pattern_kind = 0
	main.balls = [a, b, cc, real]
	main.dbg_mute = 8
	main.set_physics_process(false)
	for _i in 4:
		await process_frame

	# ⚠ 物理已停，game_time 不会自己走 —— 手动喂时间，花纹就动起来了
	for f in FRAMES:
		var t: float = float(f) / FPS
		main.game_time = t
		main.floats.clear()
		main.queue_redraw()
		await RenderingServer.frame_post_draw
		main.queue_redraw()
		await RenderingServer.frame_post_draw
		var img: Image = root.get_texture().get_image()
		img.save_png("user://magic_anim_%02d.png" % f)
	print("[魔术动画] %d 帧 @ %.0ffps" % [FRAMES, FPS])
	quit()
