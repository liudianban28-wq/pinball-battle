extends SceneTree

# 对局记录 / 对局码 出图验收（临时工具）
#   godot --windowed --path <项目> --script "res://_工具/画记录页.gd"
# 出图：user://pz_01_设置栏.png（种子框 + 提示 + 记录按钮）
#       user://pz_02_记录页.png（人员 / 胜败 / Rating / 种子）
#       user://pz_03_结算码.png（结算页的对局码那一行）

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画记录_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(tag: String) -> void:
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://pz_%s.png" % tag)
	print("[记录] %s 图=%s" % [tag, str(img.get_size())])


func _mk(path: String):
	var b = load(path).new()
	b.world = main
	b.alive = true
	b.hp = b.max_hp
	b.pos = main.ARENA.get_center()
	return b


func _run() -> void:
	await process_frame
	root.size = Vector2i(1080, 1920)
	for _i in 6:
		await process_frame

	# ── ① 名单页：种子框 + 说明 + 记录按钮
	main.balls = [_mk("res://balls/sonic.gd"), _mk("res://balls/stone.gd")]
	main._open_setup()
	for _i in 10:
		await process_frame
	for _i in 3:
		for sb in main._scroll_boxes:
			sb.scroll_vertical = 100000
		await process_frame
	for _i in 8:
		await process_frame
	await _shot("01_设置栏")

	# ── ② 记录页：塞三条不同形态的记录（1v1 散人 / 2v2 队伍 / 三方乱斗）
	main.match_history = [
		{
			"seed": 640881, "code": "640881@大圣球,宇宙球,班尼", "dur": 63.2,
			"winner": "大圣球", "time": "2026-12-13T21:04:12", "replay": "replay_0-0-8.json",
			"players": [
				{"name": "大圣球", "team": 0, "rating": 1.874, "win": true, "alive": true},
				{"name": "宇宙球", "team": 0, "rating": 0.962, "win": false, "alive": false},
				{"name": "班尼", "team": 0, "rating": 0.611, "win": false, "alive": false},
			],
		},
		{
			"seed": 512330, "code": "512330@剑客:1,焰苇球:1,光之女皇球:2,钢卷球:2", "dur": 41.7,
			"winner": "队伍 2", "time": "2026-12-14T09:31:58", "replay": "replay_0-0-9.json",
			"players": [
				{"name": "剑客", "team": 1, "rating": 0.734, "win": false, "alive": false},
				{"name": "焰苇球", "team": 1, "rating": 0.508, "win": false, "alive": false},
				{"name": "光之女皇球", "team": 2, "rating": 1.902, "win": true, "alive": true},
				{"name": "钢卷球", "team": 2, "rating": 1.228, "win": true, "alive": true},
			],
		},
		{
			"seed": 778899, "code": "778899@音速球,石头球", "dur": 31.4,
			"winner": "音速球", "time": "2026-12-14T17:20:33", "replay": "replay_0-0-10.json",
			"players": [
				{"name": "音速球", "team": 0, "rating": 1.842, "win": true, "alive": true},
				{"name": "石头球", "team": 0, "rating": 0.917, "win": false, "alive": false},
			],
		},
	]
	# 六人乱斗那条：专门验「一行塞不下要断行」
	main.match_history.append({
		"seed": 204417, "code": "204417@音速球,石头球,大圣球,宇宙球,班尼,剑客", "dur": 88.0,
		"winner": "宇宙球", "time": "2026-12-12T19:02:41", "replay": "replay_0-0-11.json",
		"players": [
			{"name": "音速球", "team": 0, "rating": 1.104, "win": false, "alive": false},
			{"name": "石头球", "team": 0, "rating": 0.882, "win": false, "alive": false},
			{"name": "大圣球", "team": 0, "rating": 1.417, "win": false, "alive": false},
			{"name": "宇宙球", "team": 0, "rating": 1.933, "win": true, "alive": true},
			{"name": "班尼", "team": 0, "rating": 0.706, "win": false, "alive": false},
			{"name": "剑客", "team": 0, "rating": 0.951, "win": false, "alive": false},
		],
	})
	main._open_records()
	for _i in 12:
		await process_frame
	await _shot("02_记录页")

	# ── ③ 结算页：真打一局短时限，让对局码那一行自己生成
	main._open_setup()
	main.time_limit = 2.0
	main._parse_seed_code("778899@音速球,石头球")
	main.start_battle()
	for i in 200:
		main._physics_process(1.0 / 60.0)
	print("[记录] 结算 state=%s winner=%s code=%s" %
		[main.state, main.winner_name, main._seed_code()])
	main.set_physics_process(false)      # ⚠ 出图前关掉双驱动
	main._show_result()
	for _i in 10:
		await process_frame
	await _shot("03_结算码")

	quit()
