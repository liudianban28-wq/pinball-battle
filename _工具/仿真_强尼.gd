extends SceneTree

# 强尼球自检（临时工具）
#   godot --headless --path <项目> --script "res://_工具/仿真_强尼.gd"
# 验：能不能索敌、能不能开枪、子弹有没有命中、禁技有没有停火、法战球能不能格挡
#
# ⚠ 参数的「真值」不在这个文件里，也不在 johnny.gd 的初始值里 ——
#   是 user://roster.json 的 templates["res://balls/johnny.gd"]，也就是
#   你在参数页里手调、存盘后真正在用的那套。每次 _setup() 都会按它铺一遍，
#   所以你在游戏里把弹夹改成 18 发 / 换弹 6 秒，这里自动跟着走，不用改代码。

var main = null
var jn = null
var tg = null
var fails := 0
var total := 0
var real_cfg := {}     # 从真存档读到的强尼配置（读不到就是空表，退回代码默认值）


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_强尼_roster.json"
	root.add_child(main)
	real_cfg = _load_real_cfg()
	_run.call_deferred()


# 读你真存的那套参数。
# ⚠ 只读不写：本自检自己的存盘指到 _仿真_强尼_roster.json，绝不碰真存档
func _load_real_cfg() -> Dictionary:
	var f := FileAccess.open("user://roster.json", FileAccess.READ)
	if f == null:
		push_warning("读不到 user://roster.json —— 自检退回 johnny.gd 里的初始值，")
		push_warning("跑出来的数字不代表你正在用的参数，先去游戏里存一次盘")
		return {}
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if not (data is Dictionary):
		return {}
	var tps = (data as Dictionary).get("templates", {})
	if not (tps is Dictionary):
		return {}
	var d = (tps as Dictionary).get("res://balls/johnny.gd", {})
	return d if d is Dictionary else {}


func _plain(at: Vector2, team_i: int, h := 4000.0):
	var b = load("res://ball_base.gd").new()
	b.world = main
	b.pos = at
	b.team = team_i
	b.radius = 50.0
	b.hp = h
	b.max_hp = h
	b.mass = 50.0
	b.travel_speed = 0.0
	b.contact_damage = 0.0
	return b


func _tick(n: int) -> void:
	for _i in n:
		main._physics_process(1.0 / 60.0)


func _setup(dist: float) -> void:
	jn = load("res://balls/johnny.gd").new()
	jn.world = main
	jn.team = 1
	jn.travel_speed = 0.0
	jn.on_spawn()
	if not real_cfg.is_empty():
		# 走 main 自己的读档通道：类型转换、on_param_changed 联动、
		# max_hp 跟 hp 同步这些都不用重写一遍
		main._apply_saved(jn, real_cfg)
		jn.on_spawn()          # 让 _ammo 按真存档里的 mag_size 重填
	jn.alive = true
	jn.hp = jn.max_hp
	jn.pos = Vector2(300, 400)

	tg = _plain(Vector2(300 + dist, 400), 2)
	tg.on_spawn()

	main.balls = [jn, tg]
	main.next_seed = 7
	main.start_battle()

	jn.pos = Vector2(300, 400)
	jn.vel = Vector2.ZERO
	jn.travel_speed = 0.0
	jn.on_spawn()
	jn.alive = true
	tg.pos = Vector2(300 + dist, 400)
	tg.vel = Vector2.ZERO
	tg.travel_speed = 0.0
	tg.hp = tg.max_hp


func _run() -> void:
	await process_frame
	main._recalc_layout()

	print("\n[⓪] 自检用的是你真存的那套参数吗")
	_setup(300.0)
	if real_cfg.is_empty():
		_check(false, "没读到 user://roster.json，下面所有数字只是代码默认值")
	else:
		print("   弹夹 %d 发 / 换弹 %.1fs / 每发 %.2f 伤 / 间隔 %.2fs" %
			[jn.mag_size, jn.reload_time, jn.shot_damage, jn.fire_interval])
		print("   手炮 %.1f%% 概率 %.2f 伤 / 脆弱 ×%.2f 持续 %.1fs" %
			[jn.cannon_chance * 100.0, jn.cannon_damage, jn.brittle_amp, jn.brittle_dur])
		print("   爆炸 %.1f 伤 × %.0f 半径 / 破片 %d 片 × %.2f 伤" %
			[jn.blast_damage, jn.blast_radius, jn.frag_count, jn.frag_damage])
		_check(jn.mag_size == int(real_cfg.get("mag_size", -1)), "弹夹数对上了存档")
		_check(is_equal_approx(jn.reload_time, float(real_cfg.get("reload_time", -1.0))), "换弹时间对上了存档")
		_check(is_equal_approx(jn.shot_damage, float(real_cfg.get("shot_damage", -1.0))), "每发伤害对上了存档")
		# 脆弱是这一版新换的（原来是流血），老存档里还没这个键 —— 别判失败，提示一句
		if real_cfg.has("brittle_amp"):
			_check(is_equal_approx(jn.brittle_amp, float(real_cfg["brittle_amp"])), "脆弱倍率对上了存档")
		else:
			print("   存档里还没有 brittle_amp（旧的 bleed_rate/bleed_dur 已作废），本次用默认 ×%.2f"
				% jn.brittle_amp)
	# 球身是一张贴图（帽子），丢文件的话会静默退回实心圆 —— 这里盯一眼
	_check(jn.has_custom_body(), "球身帽子贴图加载到了")

	print("\n[①] 索敌 + 开火 + 命中")
	_setup(300.0)
	var hp0: float = tg.hp
	_tick(60)
	_check(jn._target == tg, "锁到了最近的对手")
	_check(not jn.pellets.is_empty() or tg.hp < hp0, "开枪了（在场子弹 %d 发）" % jn.pellets.size())
	_tick(60)
	_check(tg.hp < hp0, "子弹打中对手（掉了 %.1f 血）" % (hp0 - tg.hp))

	print("\n[②] 双持 = 左右轮流（不是一起射）")
	_setup(300.0)
	jn.dual = true
	jn._cd = 0.0
	jn.pellets.clear()
	jn._side = 0
	_tick(1)
	_check(jn.pellets.size() == 1, "一次只出一发（实际 %d）" % jn.pellets.size())
	var h0: int = jn.pellets[0]["hand"] if not jn.pellets.is_empty() else -1
	jn._cd = 0.0
	jn.pellets.clear()
	_tick(1)
	var h1: int = jn.pellets[0]["hand"] if not jn.pellets.is_empty() else -1
	jn._cd = 0.0
	jn.pellets.clear()
	_tick(1)
	var h2: int = jn.pellets[0]["hand"] if not jn.pellets.is_empty() else -1
	_check(h0 == 0 and h1 == 1 and h2 == 0, "左右左右（%d → %d → %d）" % [h0, h1, h2])

	print("\n[③] 单持只有一把枪")
	_setup(300.0)
	jn.dual = false
	jn._side = 0
	for _k in 3:
		jn._cd = 0.0
		jn.pellets.clear()
		_tick(1)
		_check(jn.pellets[0]["hand"] == 0 if not jn.pellets.is_empty() else false,
			"单持永远 0 号枪")

	print("\n[④] 禁技 = 停火")
	_setup(300.0)
	jn.silence(2.0)
	jn.pellets.clear()
	jn._cd = 0.0
	_tick(30)
	_check(jn.pellets.is_empty(), "禁技期间一发都不打")
	jn.unsilence()
	_tick(60)
	_check(not jn.pellets.is_empty() or tg.hp < tg.max_hp, "解禁后恢复开火")

	print("\n[⑤] 射程外不打")
	_setup(1200.0)
	jn.fire_range = 400.0
	jn.pellets.clear()
	jn._cd = 0.0
	_tick(30)
	_check(jn._target == null, "超出索敌距离不锁人")
	_check(jn.pellets.is_empty(), "也就不开枪")

	print("\n[⑥] 友军不打 / 尸体不打")
	_setup(300.0)
	tg.team = 1
	jn.pellets.clear()
	jn._cd = 0.0
	_tick(30)
	_check(jn._target == null, "同队不索敌")
	tg.team = 2
	tg.alive = false
	jn._cd = 0.0
	_tick(10)
	_check(jn._target == null, "死球不索敌")

	print("\n[⑦] 子弹进得了 ammo_list（法战球能格挡）")
	_setup(300.0)
	jn._cd = 0.0
	_tick(2)
	var am: Array = jn.ammo_list()
	_check(not am.is_empty(), "ammo_list 报出 %d 发" % am.size())
	if not am.is_empty():
		_check(am[0].has("pos") and am[0].has("vel"), "键名 pos/vel 符合基类约定")

	print("\n[⑧] 子弹不会跑到场地外 / 不会无限飞")
	# ⚠ 别想着把目标摆到墙外去测：main 每帧 _bounce_walls 会把球夹回场内，
	#   那种摆法测的是夹取，不是子弹。这里改成盯住子弹本身的位置
	_setup(300.0)
	jn._cd = 0.0
	_tick(2)
	_check(not jn.pellets.is_empty(), "先打出去了 %d 发" % jn.pellets.size())
	jn.fire_range = 0.0        # ⚠ 停火：不然两秒里它会一直补枪，永远"还剩一发"
	var escaped := 0
	for _i in 120:
		_tick(1)
		for p in jn.pellets:
			if not main.ARENA.has_point(p["pos"]):
				escaped += 1
	_check(escaped == 0, "过程中没有一发跑到场地外（越界 %d 次）" % escaped)
	_check(jn.pellets.is_empty(), "该消失的都消失了（剩 %d 发）" % jn.pellets.size())

	print("\n[⑨] 贴脸也打得中（枪比手臂长，枪口会顶到对手背后去）")
	# ⚠ 枪口离球心 ~180px，对手贴到 120px 时子弹若照旧从枪口生成，
	#   是生成在对手【背后】再往前飞，一发都打不中。这里就是盯这个
	_setup(120.0)
	# ⚠ 别用「在场子弹数」判断有没有开火：子弹速度一快（你现在是 3000px/s，
	#   一帧走 50px），贴脸这发从出膛到命中同一帧就走完了，采样永远是 0 发。
	#   看弹药扣没扣才不受飞行速度影响
	var am0: int = jn._ammo[0] + jn._ammo[1]
	jn._cd = 0.0
	_tick(2)
	var am1: int = jn._ammo[0] + jn._ammo[1]
	_check(am1 < am0, "近身也开得出枪（扣了 %d 发）" % (am0 - am1))
	jn.fire_range = 0.0
	_tick(20)
	_check(tg.hp < tg.max_hp, "贴脸打中了（掉了 %.2f 血）" % (tg.max_hp - tg.hp))

	print("\n[⑩] 弹夹：轮流扣弹 / 打空换弹 / 另一把顶上 / 补满")
	_setup(300.0)
	var n: int = jn.mag_size   # 按你真存的弹夹数测，不写死 3 发
	jn.fire_interval = 0.05
	jn.cannon_chance = 0.0     # 这一项只测弹夹，别混手炮
	jn.on_spawn()              # 让 _ammo 按新的 mag_size 重填
	_check(jn._ammo[0] == n and jn._ammo[1] == n, "开局两把各 %d 发" % n)
	for _i in 3:
		jn._fire()
	_check(jn._ammo[0] == n - 2 and jn._ammo[1] == n - 1,
		"左右轮流扣弹（0 号 %d 发 / 1 号 %d 发）" % [jn._ammo[0], jn._ammo[1]])
	var guard := 0
	while jn._ammo[0] > 0 and guard < n * 4:
		jn._fire()
		guard += 1
	_check(jn._ammo[0] == 0, "0 号打空了")
	_check(jn._reload[0] >= 0.0, "打空当场开始换弹")
	_check(jn._ready_hand() == 1, "0 号换弹时换 1 号顶上")
	var before1: int = jn._ammo[1]
	jn._fire()
	_check(jn._ammo[1] < before1, "换弹期间另一把照常开火（1 号 %d → %d）" % [before1, jn._ammo[1]])
	jn.fire_range = 0.0        # 停火，纯等换弹
	jn._cd = 999.0
	for _i in int(ceil(jn.reload_time * 60.0)) + 24:
		_tick(1)
	_check(jn._reload[0] < 0.0 and jn._ammo[0] == n,
		"%.1f 秒后换弹走完补满（%d 发）" % [jn.reload_time, jn._ammo[0]])

	print("\n[⑪] 手炮：直击 + 挂【脆弱】（挨打 ×%.2f，到期自己消失）" % jn.brittle_amp)
	_setup(300.0)
	jn.cannon_chance = 1.0     # 必出（你真存的才 3%，测不出来）
	jn._cd = 0.0
	_tick(1)                   # ⚠ 只打一发就停手：手炮要飞 6 帧才到人身上，
	jn.fire_range = 0.0        #   连打几十帧会打出一串手炮，数字对不上
	jn._cd = 999.0
	_tick(30)
	_check(tg.hp < tg.max_hp, "手炮直击打掉了 %.2f 血" % (tg.max_hp - tg.hp))
	_check(tg.is_brittle() and is_equal_approx(tg.brittle_mult, jn.brittle_amp),
		"目标挂上脆弱（×%.2f，剩 %.1f 秒，跟你存的 %.1f 秒一致）" %
		[tg.brittle_mult, tg.brittle_t, jn.brittle_dur])
	jn.pellets.clear()
	# 脆弱【自己不掉血】：晾 0.5 秒血不能变
	var hp_b: float = tg.hp
	_tick(30)
	_check(absf(tg.hp - hp_b) < 0.001, "它自己不掉血（0.5 秒后差 %.4f），脆弱不是 DoT" % absf(tg.hp - hp_b))
	# 挨打才放大：拿一个已知的 10 点戳它，应该只掉 10 × amp
	main.damage(tg, 10.0, jn)
	_check(absf((hp_b - tg.hp) - 10.0 * jn.brittle_amp) < 0.02,
		"挨 10 点实际掉 %.2f（= 10 × %.2f）" % [hp_b - tg.hp, jn.brittle_amp])
	# 到期：再戳 10 点就应该回到原价
	_tick(int(ceil((jn.brittle_dur + 0.5) * 60.0)))
	_check(tg.brittle_t <= 0.0 and is_equal_approx(tg.brittle_mult, 1.0), "脆弱到期自己消了")
	var hp_c: float = tg.hp
	main.damage(tg, 10.0, jn)
	_check(absf((hp_c - tg.hp) - 10.0) < 0.02, "到期后挨 10 点只掉 %.2f（恢复原价）" % (hp_c - tg.hp))

	print("\n[⑫] 手炮贯穿一人 → 撞墙炸")
	_setup(300.0)
	jn.cannon_chance = 1.0
	jn._cd = 0.0
	_tick(1)
	jn.fire_range = 0.0
	jn._cd = 99.0
	_tick(10)                  # 手炮要飞几帧才到人身上，先让它飞到位
	_check(tg.hp < tg.max_hp, "第一个人吃到直击（掉 %.1f）" % (tg.max_hp - tg.hp))
	# ⚠ 爆炸特效只活 0.42 秒，等 60 帧再看一定已经过期 —— 边飞边采样
	var saw_blast := false
	for _i in 60:
		_tick(1)
		if not jn.blasts.is_empty():
			saw_blast = true
	_check(saw_blast, "贯穿后撞墙炸了")

	print("\n[⑬] 手炮贯穿一人 → 撞第二个人炸（范围伤 + 破片）")
	_setup(200.0)
	var far = _plain(Vector2(300.0 + 420.0, 400.0), 2)
	far.on_spawn()
	main.balls = [jn, tg, far]
	jn.cannon_chance = 1.0
	jn._cd = 0.0
	_tick(1)
	jn.fire_range = 0.0
	jn._cd = 99.0
	# 边飞边采样：爆炸（0.42s）和破片（300px/720px/s ≈ 0.4s）都是一闪就没的
	var saw_boom := false
	var frag_n := 0
	for _i in 40:
		_tick(1)
		if not jn.blasts.is_empty():
			saw_boom = true
		for p in jn.pellets:
			if bool(p["frag"]):
				frag_n += 1
				break
	_check(tg.hp < tg.max_hp, "近的那个被贯穿（掉 %.1f）" % (tg.max_hp - tg.hp))
	_check(saw_boom, "在第二个人身上炸开")
	_check(far.hp < far.max_hp, "远的那个被炸到（掉 %.1f）" % (far.max_hp - far.hp))
	_check(frag_n > 0, "炸出了破片")

	print("\n[⑭] 手炮没穿人就撞墙 → 哑火，不炸")
	_setup(300.0)
	jn.cannon_chance = 0.0
	jn.fire_range = 0.0
	jn._cd = 99.0
	jn.pellets.clear()
	jn.blasts.clear()
	tg.pos = Vector2(300.0, 760.0)      # 把靶子挪开，别挡在枪口前面
	jn.pellets.append({
		"pos": Vector2(300.0, 400.0), "dir": Vector2.RIGHT, "trav": 0.0,
		"ang": 0.0, "t": 0.0, "from": Vector2(300.0, 400.0), "hand": 0,
		"axis": Vector2.RIGHT,
		"cannon": true, "pierced": false, "frag": false, "hits": [],
	})
	for _i in 90:
		_tick(1)
	_check(jn.pellets.is_empty(), "手炮弹飞完全程后消失")
	_check(jn.blasts.is_empty(), "没穿人撞墙不炸（爆炸 %d 处）" % jn.blasts.size())

	print("\n[⑮] 长跑 30 秒：弹不会无限堆、弹药不会负数、不炸场")
	_setup(400.0)
	jn.cannon_chance = 0.35    # 你真存的是 3%，这里拉高，多凑几发爆炸 + 破片
	var near2 = _plain(Vector2(560.0, 300.0), 2)
	near2.on_spawn()
	main.balls = [jn, tg, near2]
	var max_pel := 0
	var bad_ammo := 0
	var reloads := 0
	var was_reloading := [false, false]
	for _i in 1800:            # 30 秒
		_tick(1)
		max_pel = maxi(max_pel, jn.pellets.size())
		for h in 2:
			if jn._ammo[h] < 0:
				bad_ammo += 1
			var now: bool = jn._reload[h] >= 0.0
			if now and not bool(was_reloading[h]):
				reloads += 1
			was_reloading[h] = now
	_check(bad_ammo == 0, "弹药没有出现过负数")
	_check(max_pel < 400, "在场弹数量有上限（峰值 %d 发）" % max_pel)
	_check(reloads >= 2, "30 秒里换过 %d 次弹" % reloads)
	_check(jn.pellets.size() < 400, "跑完没炸场（剩 %d 发）" % jn.pellets.size())

	print("\n[⑯] 每发伤害按真存档生效，且能填到 1 以下（参数面板的步长调细了）")
	# 参数面板会把输入 snappedf 到 step 网格上：step=1.0 时填 0.5 会被吸成 1
	# 先后打两发：一发用你真存的 shot_damage，一发手填 0.5
	for dm in [jn.shot_damage if not real_cfg.is_empty() else 9.0, 0.5]:
		_setup(300.0)
		jn.cannon_chance = 0.0
		jn.shot_damage = float(dm)
		jn._cd = 0.0
		_tick(1)
		# ⚠ 停火只能用 _cd 拉长，【不能】把 fire_range 设成 0：
		#   普通子弹的射程就是 fire_range，设 0 会让它在枪口就消失，压根飞不到人身上
		jn._cd = 999.0
		_tick(20)
		var lost: float = tg.max_hp - tg.hp
		_check(absf(lost - float(dm)) < 0.02,
			"填 %.2f 就扣了 %.2f" % [float(dm), lost])

	print("\n[⑰] 转身有角速度上限（不能立刻 180° 锁头）")
	_setup(300.0)
	jn.fire_interval = 0.2
	jn._aim = Vector2.RIGHT
	jn.turn_speed = 180.0            # 180°/s → 转半圈整整 1 秒
	jn.fire_range = 2000.0
	jn.cannon_chance = 0.0
	jn._cd = 0.0
	tg.pos = jn.pos + Vector2(-300.0, 0.0)    # 把对手挪到正后方
	jn.pellets.clear()
	_tick(1)
	_check(jn._aim.x > 0.5, "第 1 帧没翻过去（瞄准 x=%.2f，还是朝右）" % jn._aim.x)
	_check(jn.pellets.is_empty(), "没转到位就一发都不打")
	var a0: float = jn._aim.angle()
	_tick(6)                          # 0.1 秒
	var turned: float = rad_to_deg(absf(angle_difference(a0, jn._aim.angle())))
	_check(turned > 12.0 and turned < 24.0,
		"0.1 秒只转了 %.1f°（上限 180°/s，应约 18°）" % turned)
	var hp_b2: float = tg.hp
	_tick(90)                         # 1.5 秒：转完剩下的 + 打几发
	_check(tg.hp < hp_b2, "转过去之后恢复正常开火（掉了 %.2f）" % (hp_b2 - tg.hp))

	print("\n[⑱] 优先锁「近 + 转得少」的，不锁背后贴脸的")
	_setup(400.0)                     # 正前方 400
	var back = _plain(jn.pos + Vector2(-200.0, 0.0), 2)   # 背后 200（更近）
	back.on_spawn()
	main.balls = [jn, tg, back]
	jn._aim = Vector2.RIGHT
	jn.fire_range = 2000.0
	jn._cd = 999.0
	_tick(1)
	_check(jn._target == tg, "背后 200px 的那颗不锁，先锁正前方 400px 的")
	_setup(120.0)
	var far2 = _plain(jn.pos + Vector2(520.0, 0.0), 2)
	far2.on_spawn()
	main.balls = [jn, tg, far2]
	jn._aim = Vector2.RIGHT
	jn.fire_range = 2000.0
	jn._cd = 999.0
	_tick(1)
	_check(jn._target == tg, "都在正前方时先锁近的（120 优先于 520）")

	print("\n[⑲] 转身速度能在参数面板里调")
	var has_ts := false
	for def in jn.param_defs():
		if str(def.get("key", "")) == "turn_speed":
			has_ts = true
			_check(float(def.get("step", 99.0)) <= 10.0,
				"步长 %.0f°/秒（细到能填 180）" % float(def.get("step", 99.0)))
			_check(float(def.get("max", 0.0)) >= 720.0,
				"上限 %.0f°/秒（够转到完全跟不上）" % float(def.get("max", 0.0)))
	_check(has_ts, "面板里有 turn_speed 这一项")
	_setup(300.0)
	tg.pos = jn.pos + Vector2(-300.0, 0.0)
	jn._aim = Vector2.RIGHT
	jn.turn_speed = 0.0               # 0 = 老手感
	jn._cd = 999.0
	_tick(1)
	_check(jn._aim.x < -0.9, "填 0 = 瞬间锁头（瞄准 x=%.2f）" % jn._aim.x)

	print("\n[⑳] 一把打完回名单，所有 debuff 必须清干净（上一版的 bug）")
	_setup(300.0)
	tg.add_burn(3, 1.0, 5.0, jn)
	tg.add_slow(0.4, 5.0, 9, jn)
	tg.apply_stun(2.0, Vector2.RIGHT)
	tg.silence(2.0)
	tg.freeze_t = 2.0
	tg.launched_t = 2.0
	tg.add_brittle(jn.brittle_amp, 9.0, jn)
	print("   挂上：烧 %d 层 / 减速 %d 层 / 禁锢 %.1f / 禁技 %.1f / 冻 %.1f / 击退 %.1f / 脆弱 ×%.2f" % [
		tg.burn_stacks, tg.slows.size(), tg.stun_t, tg.silence_t, tg.freeze_t,
		tg.launched_t, tg.brittle_mult])
	_check(tg.burn_stacks > 0 and not tg.slows.is_empty() and tg.is_brittle(), "身上确实挂满了 debuff")
	main._restore_roster()
	print("   清理：烧 %d 层 / 减速 %d 层 / 禁锢 %.1f / 禁技 %.1f / 冻 %.1f / 击退 %.1f / 脆弱 ×%.2f" % [
		tg.burn_stacks, tg.slows.size(), tg.stun_t, tg.silence_t, tg.freeze_t,
		tg.launched_t, tg.brittle_mult])
	_check(tg.burn_stacks == 0 and tg.burn_dot_t <= 0.0, "灼烧清干净（不会烧到下一把）")
	_check(tg.slows.is_empty(), "减速层清干净")
	_check(tg.stun_t <= 0.0 and tg.stun_dir == Vector2.ZERO and tg.stun_keep == Vector2.ZERO, "禁锢清了")
	_check(tg.silence_t <= 0.0, "禁技清了")
	_check(tg.freeze_t <= 0.0 and tg.freeze_keep == Vector2.ZERO, "冻结清了")
	_check(tg.launched_t <= 0.0, "击退清了")
	_check(not tg.is_brittle() and is_equal_approx(tg.brittle_mult, 1.0), "脆弱清了")
	_check(is_equal_approx(tg.hp, tg.max_hp), "血量回到配置值")

	print("\n[㉑] 双持交替的射速 = 单枪的 2 倍（只剩一把要明显变慢）")
	var cnt := {}
	for mode in ["双枪", "只有一把"]:
		_setup(600.0)
		jn.turn_speed = 0.0
		jn.cannon_chance = 0.0     # 手炮会变调/变音，但计数只看开火次数，纯粹省事
		jn.fire_interval = 0.20
		jn.mag_size = 500          # 一秒内打不完，别让换弹插进来
		jn.reload_time = 99.0
		jn.dual = true
		jn.on_spawn()              # 按新 mag_size 重填两把枪
		if mode == "只有一把":
			jn._ammo[1] = 0
			jn._reload[1] = 0.0    # 1 号一直在换弹（99 秒），等于"这把枪当前没有子弹"
		var c0: int = jn.skill_cast
		_tick(120)                 # 整整 2 秒（单枪 0.4 秒一发，1 秒只有 2 发，分辨率太差）
		cnt[mode] = jn.skill_cast - c0
	print("   2 秒里打出：双枪 %d 发 / 只有一把 %d 发（面板每发间隔 = %.2f 秒）" % [
		cnt["双枪"], cnt["只有一把"], jn.fire_interval])
	_check(int(cnt["双枪"]) >= 9 and int(cnt["双枪"]) <= 11,
		"双枪交替 2 秒打了 %d 发（应 10 发上下，节奏就是面板上填的数）" % cnt["双枪"])
	_check(int(cnt["只有一把"]) >= 4 and int(cnt["只有一把"]) <= 6,
		"只剩一把时 2 秒打了 %d 发（间隔翻倍，应 5 发上下）" % cnt["只有一把"])
	_check(float(cnt["双枪"]) >= float(cnt["只有一把"]) * 1.7,
		"双枪射速是单把的 %.2f 倍（应该接近 2）" %
		(float(cnt["双枪"]) / maxf(float(cnt["只有一把"]), 1.0)))

	print("\n[㉒] 停火 / 换弹之后不能把「欠的时间」攒成一梭子倾泻")
	# ⚠ 这是真踩过的坑：两把枪都在换弹的几秒里，update 每帧 `_cd -= dt`，
	#   _cd 会被减到 -3 左右；开火时若只做 minf(_cd,0)+gap，负数保留下来
	#   → 接下来每帧都能开火，6 发弹夹在 3 帧内打光（用户报的"一梭子一次性射完"）
	_setup(600.0)
	jn.turn_speed = 0.0
	jn.cannon_chance = 0.0
	jn.fire_interval = 0.2
	jn.mag_size = 500
	jn.reload_time = 99.0
	jn.on_spawn()
	jn.fire_range = 0.0        # 停火 3 秒：_cd 会被一路减到 -3
	jn._cd = 0.0
	_tick(180)
	print("   停火 3 秒后 _cd = %.2f（欠了一大截，这就是隐患来源）" % jn._cd)
	jn.fire_range = 2000.0
	var gaps2: Array = []
	var last2: int = jn.skill_cast
	var prev2 := -1
	for f in 60:
		_tick(1)
		if jn.skill_cast != last2:
			if prev2 >= 0:
				gaps2.append(f - prev2)
			prev2 = f
			last2 = jn.skill_cast
	print("   恢复开火后的间隔（帧）：", gaps2)
	_check(gaps2.size() >= 2, "恢复后正常开火（打出 %d 发以上）" % (gaps2.size() + 1))
	_check(not gaps2.is_empty() and int(gaps2[0]) >= 10,
		"紧接着的第二发没有贴脸（间隔 %d 帧，应 ≥10）" %
		(int(gaps2[0]) if not gaps2.is_empty() else -1))
	var no_dump := true
	var min_gap := 999
	for g in gaps2:
		min_gap = mini(min_gap, int(g))
		if int(g) < 10:
			no_dump = false
	_check(no_dump, "整个恢复段没有一帧一发（最小间隔 %d 帧）" % min_gap)

	print("")
	if fails == 0:
		print("✅ 强尼球自检全绿：%d/%d" % [total - fails, total])
	else:
		print("❌ 强尼球自检失败 %d 条（共 %d 条）" % [fails, total])
	quit()
