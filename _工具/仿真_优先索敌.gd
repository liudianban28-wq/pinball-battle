extends SceneTree
# 「优先索敌」整合自检（2026-11-25）
#   验的是：海皇把每个球钉住之后，那个球的寻敌到底有没有把戟当第一目标，
#   以及它们在「第一目标是一把戟」的状态下跑几秒会不会崩。
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_优先索敌.gd"
#
# ⚠ 只写 user://_仿真_优先索敌_roster.json，不碰玩家真存档

const TRIDENT := preload("res://balls/trident.gd")
const BB := preload("res://ball_base.gd")
const SAVE := "user://_仿真_优先索敌_roster.json"

# 有自己「寻敌函数」的那一批（见 ball_base.pin_foe 的注释）
# 第三项 = 那个寻敌函数吃不吃参数（只有法战球的 _nearest_foe(dist) 吃）
const CASES := [
	["res://balls/mage_knight.gd", "_nearest_foe", true],
	["res://balls/shotgun.gd", "_nearest", false],
	["res://balls/sonic.gd", "_nearest", false],
	["res://balls/sword.gd", "_nearest", false],
	["res://balls/maodie.gd", "_nearest", false],
	["res://balls/dasheng.gd", "_nearest_foe", false],
	# 第四项 = 它得挂在谁身上（召唤物离开主人会自己 _die_now，测不出来）
	["res://balls/fufu_servant.gd", "_nearest_foe", false, "res://balls/fufu.gd"],
]

var main = null
var fails := 0
var total := 0


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = SAVE
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	for _i in 10:
		await physics_frame

	for c in CASES:
		var path: String = str(c[0])
		var fn: String = str(c[1])
		var scr: GDScript = load(path)
		if scr == null:
			_check(false, "%s 载入失败" % path)
			continue

		# 造一颗海皇 + 一颗待测球，直接把「钉住」摆好（不走掷戟，省时间也更准）
		for b in main.balls:
			b.alive = false
		main.balls = []
		main.state = "battle"
		main.game_time = 0.0
		main.time_limit = 0.0

		var tri = TRIDENT.new()
		tri.world = main
		tri.team = 1
		tri.pos = Vector2(200, 400)
		tri.travel_speed = 0.0
		tri.alive = true
		main.balls.append(tri)
		tri.on_spawn()
		tri.hp = tri.max_hp
		tri.pin_hp = 500.0          # 别中途被砸断，整段都保持「钉着」

		# 召唤物：先把主人造出来（不然它下一帧就自己消失）
		var master = null
		if c.size() >= 4:
			var mscr: GDScript = load(str(c[3]))
			master = mscr.new()
			master.world = main
			master.team = 2
			master.pos = Vector2(700, 1200)
			master.travel_speed = 0.0
			master.alive = true
			main.balls.append(master)
			master.on_spawn()

		var ball = scr.new()
		ball.world = main
		ball.team = 2
		ball.pos = Vector2(700, 400)
		ball.travel_speed = 0.0
		ball.alive = true
		if master != null and ball.has_method("setup_from"):
			ball.setup_from(master)
		main.balls.append(ball)
		ball.on_spawn()
		ball.hp = 99999.0
		ball.max_hp = 99999.0

		# ⚠ 再补一颗「凑数的参赛者」：水侍那种召唤物 is_minion=true，
		#   players() 会把它滤掉 → 场上只剩海皇一个「参赛者」→ main 当场判胜负、
		#   顺手 _purge_minions 把它清场，于是测出个假的「被钉住却没假目标」
		#   （第一次就是这么红的）。放一颗真球在那儿，对局才不会提前结束
		var extra = BB.new()
		extra.world = main
		extra.team = 3
		extra.pos = Vector2(300, 1100)
		extra.travel_speed = 0.0
		extra.alive = true
		extra.hp = 99999.0
		extra.max_hp = 99999.0
		main.balls.append(extra)
		extra.on_spawn()

		# 手动钉一次：跟 trident._tick_throw 命中时那一段完全一样
		tri.thrust_hit = ball
		var d: Vector2 = Vector2.RIGHT
		var tip: Vector2 = tri._pin_to_wall(ball, d)
		tri._lodge(tip, 30.0, true)
		tri.spear_dir = d
		tri.spear_pos = tip - d * tri._tip_len()
		tri.mode = 3                # STUCK
		tri.mode_t = 0.0

		# 跑几帧，让 update 把假目标的位置同步出去
		for _i in 6:
			await physics_frame

		var pf = ball.pin_foe()
		_check(pf != null, "%s：被钉住后拿到了「戟」这个假目标" % str(ball.display_name))
		if pf != null:
			var takes_arg: bool = bool(c[2])
			var got = ball.call(fn, 1.0e9) if takes_arg else ball.call(fn)
			_check(got == pf, "%s：%s 的第一目标就是那把戟" % [str(ball.display_name), fn])
			# 假目标该贴在戟身上
			var tip2: Vector2 = tri.spear_pos + tri.spear_dir * tri._tip_len()
			_check(pf.pos.distance_to(tip2) < 140.0,
				"%s：假目标贴在戟身上（离戟尖 %.0f）" % [
					str(ball.display_name), pf.pos.distance_to(tip2)])

		# 让它带着「第一目标是戟」跑 1.5 秒：这一段是查崩不崩的
		for _i in 90:
			await physics_frame

		_check(ball.pin_foe() != null, "%s：1.5 秒后仍然钉着、目标还在" % str(ball.display_name))
		_check(is_instance_valid(ball) and ball.alive, "%s：没有被自己搞崩" % str(ball.display_name))

	print("")
	if fails == 0:
		print("全部 %d 项通过" % total)
	else:
		print("❌ %d / %d 项失败" % [fails, total])
	quit()
