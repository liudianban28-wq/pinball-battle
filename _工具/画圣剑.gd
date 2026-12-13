extends SceneTree

# 圣剑球出图：二阶段挥砍（冷刃光 + 火花）/ 剑刺光锥 / 天降巨剑
#   godot --windowed --path "D:\我的项目\弹球对战" --script "res://_工具/画圣剑.gd"
# 出图：user://sw_swing.png / user://sw_poke.png / user://sw_sky.png

const SWORD := preload("res://balls/sword.gd")
const STONE := preload("res://balls/stone.gd")

var main = null
var sw = null
var win := Vector2i(1080, 1920)


class BigBox extends Control:
	var ball = null
	var zoom := 2.2
	var show_under := true

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.13, 0.16, 0.21))
		draw_circle(size * 0.5, size.x * 0.47, Color(0.17, 0.21, 0.27))
		if ball == null:
			return
		ball.alive = true
		draw_set_transform(size * 0.5, 0.0, Vector2(zoom, zoom))
		if show_under:
			ball.draw_under(self, ThemeDB.fallback_font)
		ball.draw_extra(self, ThemeDB.fallback_font)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画圣剑_roster.json"    # ⚠ add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _big(tag: String) -> void:
	var bb := BigBox.new()
	bb.ball = sw
	bb.position = Vector2(40.0, 40.0)
	bb.size = Vector2(620.0, 620.0)
	root.add_child(bb)
	bb.queue_redraw()
	for _i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("user://%s.png" % tag)
	print("[圣剑] %s" % tag)
	bb.queue_free()


func _run() -> void:
	await process_frame
	root.size = win
	for _i in 6:
		await process_frame

	sw = SWORD.new()
	sw.world = main
	sw.team = 1
	sw.alive = true
	sw.hp = 4000.0
	sw.max_hp = 4000.0
	sw.travel_speed = 0.0
	var s = STONE.new()
	s.team = 2
	s.hp = 9000.0
	s.max_hp = 9000.0
	s.travel_speed = 0.0
	main.balls = [sw, s]
	main.start_battle()
	await process_frame
	main.set_physics_process(false)

	sw.pos = Vector2.ZERO
	sw.vel = Vector2.ZERO
	sw._enter_phase2()
	sw.sky_every = 0.0
	sw.sky_root_time = 0.0
	sw.p2_swing_damage = 1.8
	sw.p2_swing_range = 210.0
	sw.p2_swing_deg = 110.0
	sw.poke_range = 260.0
	sw.poke_width = 24.0
	s.pos = Vector2(0.0, 400.0)      # 只在朝向计算里用

	# ① 二阶段挥砍：残影停在刚挥出去那一刻
	sw.slashes.clear()
	sw.thrusts.clear()
	sw.face = Vector2.RIGHT
	sw._swing(true)
	sw.slashes[0]["t"] = 0.045
	sw.swing_anim = 0.18
	await _big("sw_swing")

	# ② 剑刺：光锥冲到 70% 那一帧
	sw.slashes.clear()
	sw.thrusts.clear()
	sw.face = Vector2.RIGHT
	sw._thrust()
	sw.thrusts[0]["t"] = 0.16        # 0.16/0.30 ≈ 53%，越过 45% 的「冲出去」段
	await _big("sw_poke")

	# ③ 天降巨剑：下落中段
	sw.thrusts.clear()
	sw.face = Vector2.UP
	sw.sky_target = Vector2(0.0, 60.0)
	sw.sky_pending = false
	sw.sky_drop = 0.55
	sw.glow = 1.0
	await _big("sw_sky")

	print("[圣剑] 完成")
	quit()
