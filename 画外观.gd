extends SceneTree

# 宇宙球新外观验收（2026-11-01 重做的那一版）
# ⚠ 必须 --windowed（headless 渲染不出东西）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画外观.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\look_*.png
#
# 只看画面，不验机制 —— 机制由 _工具/仿真_宇宙.gd 管。

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画外观_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://look_%s.png" % name)
	print("[外观] %-12s 图=%s" % [name, str(img.get_size())])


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

	# 摆场：一颗宇宙球（放大当特写）+ 一颗普通球（钢卷，默认纯色圆）当对照
	var cos = _ball("res://balls/cosmos.gd", mid + Vector2(-140, 60))
	cos.invulnerable = true
	cos.contact_damage = 0.0
	cos.bomb_cd = 9999.0          # 别自己发弹，画面由脚本摆
	cos.charge_t = 0.0
	cos.dot_time = 9999.0
	cos.shield_charges = 0
	cos.shield_max = 0
	cos.radius = 105.0            # 只是画面放大，判定不变
	var plain = _ball("res://balls/steel_coil.gd", mid + Vector2(180, 60))
	plain.invulnerable = true
	plain.contact_damage = 0.0
	plain.radius = 105.0
	main.balls = [cos, plain]

	# ① 本体对照：左边新外观，右边默认纯色圆
	for _i in 6:
		await process_frame
	main.floats.clear()
	await _shot("body")

	# ② 蓄力中：球心那圈紫环收到七成
	cos.charge_time = 1.6
	cos.charge_t = 9999.0 - 1.6 * 0.30
	for _i in 3:
		await process_frame
	cos.charge_t = 9999.0 - 1.6 * 0.30
	main.floats.clear()
	await _shot("charge")

	# ③ 奇点：黑洞（视界 + 吸积盘 + 旋臂）
	cos.charge_t = 0.0
	cos.dots.append({"p": mid + Vector2(60, -140), "t": 0.5, "tick": 9999.0})
	for _i in 4:
		await process_frame
	main.floats.clear()
	await _shot("dot")

	# ④ 炸弹：飞在半空的那颗
	cos.dots.clear()
	cos.bombs.append({"p": mid + Vector2(140, -120), "dir": Vector2.RIGHT, "trav": 0.0})
	for _i in 4:
		await process_frame
	main.floats.clear()
	await _shot("bomb")

	# ⑤ 护盾：六边形力场
	cos.bombs.clear()
	cos.shield_charges = 5
	cos.shield_max = 5
	for _i in 4:
		await process_frame
	main.floats.clear()
	await _shot("shield")

	# ⑥ 全景：一颗普通尺寸的宇宙球 + 奇点 + 炸弹同时在场
	cos.shield_charges = 0
	cos.shield_max = 0
	cos.radius = 62.0
	plain.radius = 62.0
	cos.pos = mid + Vector2(-230, 40)
	plain.pos = mid + Vector2(230, 40)
	cos.dots.append({"p": mid + Vector2(20, -160), "t": 0.5, "tick": 9999.0})
	cos.bombs.append({"p": mid + Vector2(-60, -190), "dir": Vector2.RIGHT, "trav": 0.0})
	for _i in 5:
		await process_frame
	main.floats.clear()
	await _shot("wide")

	# ⑦ 队友盾：宇宙球和队友同队，两人身上都有盾
	#    队友的盾半径 = 队友原本半径 × 1.65
	cos.dots.clear()
	cos.bombs.clear()
	cos.team = 1
	plain.team = 1
	cos.pos = mid + Vector2(-190, 40)
	plain.pos = mid + Vector2(190, 40)
	cos.grant_shield(3)
	plain.grant_shield(3, 1.65)
	for _i in 5:
		await process_frame
	main.floats.clear()
	await _shot("ally")

	quit()
