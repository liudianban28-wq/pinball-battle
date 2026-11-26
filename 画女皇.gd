extends SceneTree

# 光之女皇球观感验收 + 太阳舞在真场地里的最终样子。
# ⚠ 必须 --windowed。
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画女皇.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\queen_*.png

var main = null
var g = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画女皇_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	main.floats.clear()
	main.queue_redraw()
	# ⚠ 只等一次 frame_post_draw 有可能抢到【上一帧】的纹理：
	#   main 的 physics 已经被停了，不会自己 queue_redraw，
	#   这时候信号可能在重绘真正发生之前就发出来（2026-11-07 出图出成了名单页）
	await RenderingServer.frame_post_draw
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://queen_%s.png" % name)
	var uiv: String = "nil"
	if main.ui != null:
		uiv = "vis=%s childs=%d" % [str(main.ui.visible), main.ui.get_child_count()]
	print("[女皇] %-12s state=%s ui[%s] fx=%s"
		% [name, str(main.state), uiv,
			"on" if (g._arrow_fx != null and is_instance_valid(g._arrow_fx)) else "nil"])


func _adv(sec: float) -> void:
	var dt := 1.0 / 60.0
	var n: int = int(round(sec / dt))
	for _i in n:
		if g._fx != null and is_instance_valid(g._fx):
			if g._fx.is_processing():
				g._fx.set_process(false)
			g._fx._process(dt)
		# 永恒彩虹的特效节点也得手动推（main 的 physics 停了，不会自己跑）
		if g._rainbow_fx != null and is_instance_valid(g._rainbow_fx):
			if g._rainbow_fx.is_processing():
				g._rainbow_fx.set_process(false)
			g._rainbow_fx._process(dt)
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

	var mid: Vector2 = main.ARENA.get_center()
	# ⚠ 必须掐掉主循环：main._physics_process 每帧也会调 g.update()，
	#   跟脚本手动推帧叠在一起 → 光矢的传导进度瞬间跑满，出图全是「全亮」那一帧
	main.set_physics_process(false)
	g = load("res://balls/queen_of_light.gd").new()
	g.world = main
	g.team = 1
	g.pos = mid
	g.alive = true
	g.hp = g.max_hp
	g.on_spawn()
	g.ult_energy = 0.0                   # 别自己开大，画面由脚本摆
	g.beam_cd_t = 9999.0                 # 也别自己放光矢

	var foe = load("res://balls/assassin.gd").new()
	foe.world = main
	foe.team = 2
	foe.pos = mid + Vector2(210, -120)
	foe.alive = true
	foe.hp = foe.max_hp
	foe.on_spawn()

	var foe2 = load("res://balls/steel_coil.gd").new()
	foe2.world = main
	foe2.team = 2
	foe2.pos = mid + Vector2(-190, 170)
	foe2.alive = true
	foe2.hp = foe2.max_hp
	foe2.on_spawn()

	main.balls = [g, foe, foe2]

	# ① 只有球本身（看本体外观）
	for _i in 30:
		await process_frame
	await _shot("01_球体")

	# ② 施法：手动引爆（光影同步看「慢速伸出」的效果）
	g._cast()
	if g._fx != null:
		g._fx.set_process(false)
	_adv(0.16)
	await _shot("02_一根半长")

	_adv(0.30)
	await _shot("03_第二组")

	_adv(0.55)
	await _shot("04_三组全开")

	# ③ 亮金形态
	g._drop_fx()
	g.golden = 1.0
	g._cast()
	if g._fx != null:
		g._fx.set_process(false)
	_adv(0.70)
	await _shot("05_亮金")
	g.golden = 0.0

	# ④ 贴着墙放：确认光刃被场地裁住
	g._drop_fx()
	g.pos = main.ARENA.position + Vector2(120, 130)
	g._cast()
	if g._fx != null:
		g._fx.set_process(false)
	_adv(0.70)
	await _shot("06_贴角落")
	g.pos = mid

	# ⑤ 光矢：起手（一头亮）→ 传导中 → 全亮
	g._drop_fx()
	g.ult_energy = 0.0
	g.beam_cd_t = 9999.0
	seed(20261107)                       # 固定方向，出图可复现
	g._fire_beams()
	_adv(0.05)
	await _shot("07_光矢起手")
	_adv(0.24)                           # 起手 0.12 秒 + 传了一半左右
	await _shot("08_光矢传导中")
	_adv(0.32)                           # 传导 0.38 秒走完 → 整条点亮（进入停留期）
	await _shot("09_光矢全亮")

	# ⑤-b 连续帧扫一遍：确认【任何一帧】都不会再出现「横着来一道白光」
	#    （2026-11-07 用户报的 bug 根因是传导头 head 没做横向裁剪）
	g.beam_cd_t = 9999.0
	g._beams.clear()
	seed(20261107)
	g._fire_beams()
	for fi in 10:
		_adv(0.055)
		await _shot("扫_%02d" % fi)

	# ⑥-b 永恒彩虹（技能三）：螺旋向外扩张
	g._drop_fx()
	g.ult_energy = 0.0
	g.beam_cd_t = 9999.0
	g.rainbow_cd_t = 9999.0
	g._fire_rainbow()
	_adv(0.30)
	await _shot("11_彩虹初开")
	_adv(0.35)
	await _shot("12_彩虹展开")
	_adv(0.40)
	await _shot("13_彩虹全开")
	_adv(0.70)
	await _shot("14_彩虹淡出")

	# ⑥ 大招能量条（攒到 62% 的样子）
	g.ult_energy = g.ult_need * 0.62
	await _shot("10_能量条")
	g.ult_energy = 0.0

	# ⑦ 濒死（血量 < 10）：光矢 / 彩虹都要变成太阳般的纯白光（2026-11-07 用户）
	#    和 07~09 / 11~13 对照着看：同一套招，只差一个 hp
	g.hp = 9.0
	g.ult_lowhp = 10.0
	g.ult_lowhp_glow = 1.35
	g._drop_fx()
	g._beams.clear()
	g.beam_cd_t = 9999.0
	seed(20261107)
	g._fire_beams()
	_adv(0.05)
	# ⚠ 掉到阈值以下会【震一下】（边沿触发）。出图要静止画面，而且 main 的 physics
	#   在这套出图脚本里是停的（震动不会自己衰减），不手动走完的话后面三张图
	#   会一直歪着几像素。
	for _i in 20:
		main._tick_shake(1.0 / 60.0)
	await _shot("20_濒死光矢起手")
	_adv(0.56)                            # 传到全亮
	await _shot("21_濒死光矢全亮")

	g.beam_cd_t = 9999.0
	g._beams.clear()
	g.rainbow_cd_t = 9999.0
	g._fire_rainbow()
	# ⚠ 这里【不要】手写 pure_mix：让球自己的 update() 去推，
	#   否则测验的是「我手填的值」而不是「hp<阈值 就会变纯光」这条规则。
	# 推进到和 13_彩虹全开 同一进度（0.30+0.35+0.40 = 1.05s），两张图才能对照着看。
	_adv(1.05)
	await _shot("22_濒死彩虹")
	g._rainbow_fx.stop()
	g._beams.clear()
	g.hp = g.max_hp

	g._drop_fx()
	g._beams.clear()
	print("[女皇] 目标血量：剑客 %.1f / 钢卷 %.1f" % [foe.hp, foe2.hp])
	print("[女皇] 命中记账 %d 次 / 发动 %d 次" % [g.skill_hit, g.skill_cast])
	quit()
