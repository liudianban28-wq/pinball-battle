extends SceneTree

# ⚠ 一次性对比出图脚本：验证「螺旋间隔递增」。
#   同一个时刻、同一个 p 值序列，各出一张图，看外圈的螺线疏密。
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://_工具/画彩虹对比.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\rbc_*.png

var main = null
var g = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画彩虹对比_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	main.floats.clear()
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://rbc_%s.png" % name)
	print("[对比] %s" % name)


func _adv(sec: float) -> void:
	var dt := 1.0 / 60.0
	var n: int = int(round(sec / dt))
	for _i in n:
		if g._fx != null and is_instance_valid(g._fx):
			if g._fx.set_physics_process:
				g._fx.set_physics_process(false)
			g._fx._physics_process(dt)
		if g._rainbow_fx != null and is_instance_valid(g._rainbow_fx):
			g._rainbow_fx.set_physics_process(false)
			g._rainbow_fx._physics_process(dt)
		g.update(dt)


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

	main.set_physics_process(false)
	var mid: Vector2 = main.ARENA.get_center()
	g = load("res://balls/queen_of_light.gd").new()
	g.world = main
	g.team = 1
	g.pos = mid
	g.alive = true
	g.hp = g.max_hp
	g.on_spawn()
	g.ult_energy = 0.0
	g.beam_cd_t = 9999.0
	g.rainbow_cd_t = 9999.0
	main.balls = [g]

	for _i in 20:
		await process_frame

	# 拖尾拉长 → 螺线结构才看得出来（默认 0.32 太短，一眼看不出螺距）
	g.rainbow_trail = 0.62
	# p 值序列：0.6 = 越往外越挤（老毛病），1.0 = 等螺距，1.7 = 当前默认，2.6 = 很疏
	for pv in [0.60, 1.00, 1.70, 2.60]:
		g.rainbow_spiral_p = pv
		# 重置彩虹特效
		if g._rainbow_fx != null and is_instance_valid(g._rainbow_fx):
			g._rainbow_fx.queue_free()
		g._rainbow_fx = null
		g._fire_rainbow()
		# 推到刚好扩散完（spread_end = duration - fade = 2.2 - 0.45 = 1.75 秒）
		_adv(1.75)
		await _shot("p%03d" % int(round(pv * 100)))

	g.rainbow_spiral_p = 1.70
	quit()
