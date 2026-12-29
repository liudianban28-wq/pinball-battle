extends SceneTree

# 石头球外观出图（2026-12-14 重做后）
#   godot --windowed --path "D:\我的项目\弹球对战" --script "res://_工具/画石头.gd"
# 出图：user://st_idle.png / st_rocks.png / st_burst1.png / st_burst2.png

const STONE := preload("res://balls/stone.gd")

var main = null
var win := Vector2i(1080, 1080)


class BigBox extends Control:
	var ball = null
	var zoom := 1.0
	var bg := Color(0.10, 0.12, 0.15)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), bg)
		draw_circle(size * 0.5, size.x * 0.47, Color(0.13, 0.16, 0.20))
		if ball != null:
			ball.pos = Vector2.ZERO
			ball.alive = true
			draw_set_transform(size * 0.5, 0.0, Vector2(zoom, zoom))
			ball.draw_under(self, ThemeDB.fallback_font)
			ball.draw_extra(self, ThemeDB.fallback_font)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画石头_roster.json"    # ⚠ add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(tag: String, b, zoom: float) -> void:
	var bb := BigBox.new()
	bb.ball = b
	bb.zoom = zoom
	bb.position = Vector2(40.0, 40.0)
	bb.size = Vector2(1000.0, 1000.0)
	root.add_child(bb)
	bb.queue_redraw()
	for _i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	bb.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.get_region(Rect2i(Vector2i(40, 40), Vector2i(1000, 1000))).save_png("user://%s.png" % tag)
	print("[石头] %s（%.1f×）" % [tag, zoom])
	bb.queue_free()


# 手搓一团爆裂特效（不跑 _blast，免得要 world）
func _mk_burst(org: Vector2, tt: float, br: float) -> Dictionary:
	var shards: Array = []
	for i in 10:
		var a: float = TAU * float(i) / 10.0 + 0.13
		var sp: float = br * (3.0 + 3.4 * float(i % 4) / 3.0)
		# 手动积到 tt 时刻的位移（阻尼积分太麻烦，直接按衰减近似）
		var d: float = sp * tt * (1.0 - 0.45 * tt)
		shards.append({
			"p": Vector2(cos(a), sin(a)) * d,
			"v": Vector2(cos(a), sin(a)) * sp,
			"spin": a * 2.3,
			"sz": br * (0.10 + 0.09 * float(i % 3) / 2.0),
		})
	return {"p": org, "t": tt, "shards": shards}


func _run() -> void:
	await process_frame
	root.size = win
	for _i in 8:
		await process_frame

	# ⚠ 主界面是 CanvasLayer，永远盖在普通 CanvasItem 上
	main.visible = false
	for c in main.get_children():
		if c is CanvasLayer:
			c.visible = false

	var b = STONE.new()
	b.team = 1
	b.alive = true
	b.pos = Vector2.ZERO
	b.radius = 70.0
	b.max_hp = 200.0
	b.hp = 200.0
	b.rocks.clear()
	b.bursts.clear()
	b.burst_flash = 0.0

	# ① 本体特写（静止，无减速环干扰）
	b.slow_t = 0.0
	b.slow_time = 3.0
	await _shot("st_idle", b, 2.6)

	# ② 甩完一轮巨石：8 块在不同角度、不同飞行距离
	var rr: float = b.rock_radius()
	b.slow_t = 1.1
	for i in 8:
		var a: float = TAU * float(i) / 8.0 + 0.08
		var dist: float = 150.0 + 60.0 * float(i % 3)
		b.rocks.append({
			"pos": Vector2(cos(a), sin(a)) * dist,
			"dir": Vector2(cos(a), sin(a)),
			"vel": Vector2(cos(a), sin(a)) * 700.0,
			"spin": a * 1.7,
			"trav": dist,
			"rid": i,
		})
	await _shot("st_rocks", b, 1.0)

	# ③ 爆裂早期（泥土帧刚铺开 + 白闪）
	b.rocks.clear()
	b.bursts = [_mk_burst(Vector2(210.0, 120.0), 0.10, 60.0)]
	await _shot("st_burst1", b, 1.0)

	# ④ 爆裂后段（碎石飞远，冲击波变淡）
	b.bursts = [_mk_burst(Vector2(210.0, 120.0), 0.28, 60.0)]
	await _shot("st_burst2", b, 1.0)

	print("[石头] 完成")
	quit(0)
