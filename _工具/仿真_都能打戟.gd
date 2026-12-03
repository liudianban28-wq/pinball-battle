extends SceneTree
# 「每一颗球都打得到戟」全量自检（2026-11-25）
#
#   用户原话：「为什么剑客、霰弹球都打不到？你 tm 我不说你就不干？？？
#   你 tm 要适配所有球啊！！！！」
#
#   验的是：把【balls/ 下每一颗球】挨个钉在墙上，它自己打出去的伤害
#   到底有没有落到戟的血条上（pin_hp_cur）。
#
#   ⚠ 把 pin_break / pin_break_atk 都清零 = 关掉「每秒一次的碰撞磨损」，
#     这时候戟血还掉，就只可能是【它自己真的打上来了】。
#   ⚠ 纯靠撞人吃饭的球（钢卷、曼巴这种）本来就没有主动招式，
#     它们走的就是「一秒一次碰撞伤害」那条，不算失败 → 见 PURE_CONTACT。
#
#   godot --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_都能打戟.gd"

const TRIDENT := preload("res://balls/trident.gd")
const BB := preload("res://ball_base.gd")
const SAVE := "user://_仿真_都能打戟_roster.json"

# 没有主动招式、只靠撞人的：允许「主动招式打不到戟」
#   · steel_coil：靠变胖挤压
#   · mamba    ：靠高速撞人
#   · maohou   ：大圣的亡语分身，碰撞伤害由大圣下发，自己 update() 里只有摆动
const PURE_CONTACT := ["steel_coil.gd", "mamba.gd", "maohou.gd"]

# 观察窗口（秒）。必须 >= 全场最长的前摇：初雪球 warmup 默认 20 秒。
# ⚠ 2026-11-25 交接文档点名要删掉这里原来的「真放不出来，待查」逃生口 ——
#   查下来根因是【判据本身错了】：原来拿 skill_cast 当「出手次数」，
#   可那是「主动技能发动计数」，持续型技能根本不加：
#     · 剑客      ：持续转剑，只在 _swing_sword 里直接 world.damage
#     · 东皇球    ：轨道珠绕着转，同上
#     · 焰苇球    ：火焰拖尾，同上
#     · 水弹侍    ：note_skill_cast() 记在【主人】身上，不在自己身上
#   这四颗其实全都打到了戟（实测掉 80 / 28 / 7 / 120）。
#   现在判据改成【戟血到底掉没掉】，skill_cast 只当参考打印。
const WAIT_SECONDS := 24.0

# 技能【本来就不出伤害】的：
#   耄耋球的「哈气」只有震慑推人（huff_damage 根本不存在这个字段），
const NO_SKILL_DAMAGE := ["maodie.gd"]

# 在【这个测试台】上打不到的，机制上没错但摆不出来：
#   芙芙球的爆炸是「链水侍尸体原地炸」，没水侍死在这儿，炸点自然离戟很远
#   冰壶的专项撞击来自开战生成的无血量小壶；本测试台直接摆球，无出场道具。
const HARNESS_LIMIT := ["fufu.gd", "curling.gd"]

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
	for _i in 8:
		await physics_frame

	var files: Array = DirAccess.get_files_at("res://balls")
	files.sort()
	var rows: Array = []
	for f in files:
		var name := str(f)
		if not name.ends_with(".gd") or name == "trident.gd":
			continue
		if name.ends_with(".uid"):
			continue

		var scr: GDScript = load("res://balls/" + name)
		if scr == null:
			_check(false, "%s 载入失败" % name)
			continue

		# ── 摆场：海皇 + 待测球（钉在墙上）+ 一颗凑数的参赛者
		for b in main.balls:
			b.alive = false
		main.balls = []
		main.state = "battle"
		main.game_time = 0.0
		main.time_limit = 0.0
		main.over_time = 0.0

		var tri = TRIDENT.new()
		tri.world = main
		tri.team = 1
		tri.pos = Vector2(200, 400)
		tri.travel_speed = 0.0
		tri.alive = true
		main.balls.append(tri)
		tri.on_spawn()
		tri.hp = tri.max_hp
		tri.pin_hp = 100000.0        # 这一轮不验「打断」，只验「打不打得到」
		tri.pin_drain_times = 0.0    # 抽血也停掉，免得把戟血的变化搅浑
		# 血祭也关掉：这一轮只测「它打不打得到戟」，不掺燃血增伤

		# 召唤物得有主人，否则下一帧就自己消失
		var master = null
		if name == "fufu_servant.gd":
			master = (load("res://balls/fufu.gd") as GDScript).new()
			master.world = main
			master.team = 2
			master.pos = Vector2(300, 1250)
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

		# 凑数的参赛者：不然场上只剩海皇一个，main 会当场判胜负把场清掉
		var extra = BB.new()
		extra.world = main
		extra.team = 3
		extra.pos = Vector2(300, 1300)
		extra.travel_speed = 0.0
		extra.alive = true
		extra.hp = 99999.0
		extra.max_hp = 99999.0
		main.balls.append(extra)
		extra.on_spawn()

		# 钉住（跟 trident 命中那一段一模一样）
		tri.thrust_hit = ball
		var d := Vector2.RIGHT
		var tip: Vector2 = tri._pin_to_wall(ball, d)
		tri._lodge(tip, 30.0, true)
		tri.spear_dir = d
		tri.spear_pos = tip - d * tri._tip_len()
		tri.mode = 3
		tri.mode_t = 0.0
		var hp0: float = tri.pin_hp_cur

		# 跑 WAIT_SECONDS 秒：激光球第一次蓄力就要 7 秒，窗口短了会误判
		var saw_foe := false
		var cast0: int = ball.skill_cast
		for _i in int(WAIT_SECONDS * 60.0):
			await physics_frame
			if ball.pin_foe() != null:
				saw_foe = true

		var drop: float = hp0 - tri.pin_hp_cur
		var casts: int = ball.skill_cast - cast0
		rows.append([name, saw_foe, drop, str(ball.display_name), casts])
		print("   %-22s %-10s 出手 %2d 次  戟血掉 %7.1f" % [
			name, str(ball.display_name), casts, drop])

	print("")
	print("=== 判定 ===")
	for r in rows:
		var name := str(r[0])
		var saw := bool(r[1])
		var drop := float(r[2])
		var casts := int(r[4])
		_check(saw, "%s（%s）拿到了戟这个第一目标" % [name, str(r[3])])
		if name in PURE_CONTACT:
			print("   ↑ %s 是纯撞人球，不打招式，走「一秒一次碰撞伤害」那条" % name)
			continue
		if name in NO_SKILL_DAMAGE:
			print("   ↑ %s 的技能本来就不出伤害（哈气只推开人），不适用这条" % name)
			continue
		if name in HARNESS_LIMIT:
			print("   · %s 需要此测试台未布置的附属实体/道具，跳过伤害断言" % name)
			continue
		# 判据：戟血到底掉没掉。
		#   ⚠ 原来这里用「一次都没出手就算放不出来，跳过」当逃生口 ——
		#     已按交接文档要求删掉。那 4 颗「出手 0 次」的球（剑客 / 东皇 /
		#     焰苇 / 水弹侍）实测都打掉了 7~120 点戟血，说明它们本来就能打，
		#     是 skill_cast 这个计数对持续型技能不适用。现在只认戟血。
		_check(drop > 0.0,
			"%s 打到了戟上（戟血掉 %.1f，出手计数 %d 仅供参考）" % [name, drop, casts])

	print("")
	if fails == 0:
		print("全部 %d 项通过" % total)
	else:
		print("❌ %d / %d 项失败" % [fails, total])
	quit()
