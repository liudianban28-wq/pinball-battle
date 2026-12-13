extends SceneTree

# ═══════════════════════════════════════════════════════════════
#  防空球自检
#     "...godot.exe" --headless --path "D:\我的项目\弹球对战" \
#         --script "res://_工具/仿真_防空.gd"
#
#  ⚠ 用沙盘存档，真名单一个字节都不碰
# ═══════════════════════════════════════════════════════════════

const ANTI := preload("res://balls/anti_air.gd")
const STONE := preload("res://balls/stone.gd")
const SANDBOX := "user://_仿真_防空_roster.json"

var main = null
var ok_n := 0
var bad_n := 0
var a = null          # 防空球
var e = null          # 沙包（敌人）
var pin := Vector2.ZERO


func _ok(cond: bool, msg: String) -> void:
	if cond:
		ok_n += 1
		print("  ✅ ", msg)
	else:
		bad_n += 1
		print("  ❌ ", msg)


func _initialize() -> void:
	var dst := ProjectSettings.globalize_path(SANDBOX)
	if FileAccess.file_exists(SANDBOX):
		DirAccess.remove_absolute(dst)
	var src := ProjectSettings.globalize_path("user://roster.json")
	if FileAccess.file_exists("user://roster.json"):
		DirAccess.copy_absolute(src, dst)
	main = load("res://main.tscn").instantiate()
	main.save_path = SANDBOX          # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _adv(frames: int) -> void:
	for _i in frames:
		main._physics_process(1.0 / 60.0)
		# ⚠ 敌人别写死坐标就不管：它会被 vel 带着漂。每帧钉回去
		if e != null and is_instance_valid(e) and e.alive:
			e.pos = pin
			e.vel = Vector2.ZERO


func _run() -> void:
	await process_frame
	await process_frame

	print("\n── ① 造球 ──")
	a = ANTI.new()
	a.team = 1
	e = STONE.new()
	e.team = 2
	e.max_hp = 99999.0
	e.hp = 99999.0
	e.travel_speed = 0.0
	main.balls = [a, e]
	main.start_battle()
	await process_frame

	_ok(a != null and is_instance_valid(a) and a.alive, "防空球造出来了")
	_ok(String(a.display_name) == "防空球", "名字 = 防空球（实际 %s）" % a.display_name)
	_ok(absf(float(a.radius) - 62.0) < 0.01, "半径 62")
	_ok(float(a.max_hp) == 150.0, "满血 150")
	_ok(a.phase == 0, "开局是 IDLE")

	print("\n── ② 防空区落点与尺寸 ──")
	a.interval = 1.0
	a.warn_time = 0.6
	a.zone_min = 200.0
	a.zone_max = 200.0
	a.blast_r = 95.0
	a.shell_damage = 7.0
	a.waves = 2.0
	a.shells = 2.0
	a.wave_gap = 0.2
	a.shell_gap = 0.1
	a.lead_time = 0.15
	a.shake_amp = 5.0
	a.on_spawn()

	_adv(70)                          # 1.15 秒 > interval
	_ok(a.phase == 1, "推过 interval 后进入警报期（实际 %d）" % a.phase)
	_ok(absf(a.zone_hw - 100.0) < 0.01, "区半宽 = 100（实际 %.1f）" % a.zone_hw)
	_ok(absf(a.zone_hh - 100.0) < 0.01, "区半高 = 100（实际 %.1f）" % a.zone_hh)

	var ar: Rect2 = main.ARENA
	var x0: float = a.zone_c.x - a.zone_hw
	var x1: float = a.zone_c.x + a.zone_hw
	var y0: float = a.zone_c.y - a.zone_hh
	var y1: float = a.zone_c.y + a.zone_hh
	_ok(x0 >= ar.position.x - 0.5 and x1 <= ar.position.x + ar.size.x + 0.5, "区左右没出场")
	_ok(y0 >= ar.position.y - 0.5 and y1 <= ar.position.y + ar.size.y + 0.5, "区上下没出场")
	_ok(a.skill_cast == 1, "开一次区 = skill_cast 1（实际 %d）" % a.skill_cast)

	var c1: Vector2 = a.zone_c

	print("\n── ②b 边长在 [最短, 最长] 里随机 ──")
	a.zone_min = 120.0
	a.zone_max = 400.0
	var sizes: Array = []
	var inrange := true
	for _k in 4:
		a.interrupt_skill()
		a.interval = 0.2
		_adv(30)
		var ww: float = a.zone_w
		var hh: float = a.zone_h
		sizes.append(Vector2(ww, hh))
		if ww < 119.5 or ww > 400.5 or hh < 119.5 or hh > 400.5:
			inrange = false
	_ok(inrange, "四次开区长宽都在 [120,400]：%s" % str(sizes))
	var uniq := {}
	for v in sizes:
		uniq[str(v)] = true
	_ok(uniq.size() >= 2, "四次里出过 %d 种不同尺寸（真随机）" % uniq.size())
	a.zone_min = 200.0
	a.zone_max = 200.0

	print("\n── ③ 尺寸超场地要夹住 ──")
	a.on_spawn()
	a.interval = 0.5
	a.zone_min = 99999.0
	a.zone_max = 99999.0
	_adv(35)
	_ok(a.zone_hw <= ar.size.x * 0.47 + 0.5, "超宽请求被夹到 %.0f（场地 %.0f）" % [a.zone_hw, ar.size.x])
	a.zone_min = 200.0
	a.zone_max = 200.0
	_ok(c1 != a.zone_c, "两次开区中心不一样（随机位置生效）")

	print("\n── ④ 轰炸：轮数 / 发数 / 伤害 / 抖动 ──")
	a.on_spawn()
	a.interval = 0.5
	a.warn_time = 0.4
	a.waves = 3.0
	a.shells = 3.0
	a.zone_min = 120.0
	a.zone_max = 120.0
	a.blast_r = 100.0
	a.shell_damage = 6.0
	a.shake_amp = 5.0

	var cast0: int = a.skill_cast
	var hit0: int = a.skill_hit
	_adv(40)                          # 0.67 秒：进警报
	_ok(a.phase == 1, "警报期（实际 %d）" % a.phase)
	pin = a.zone_c                   # 沙包站进区中心
	e.pos = pin
	var hp0: float = e.hp
	var shakes := 0
	var bombs_seen := 0

	# 推到整个轰炸结束（最多 12 秒）
	for f in 720:
		main._physics_process(1.0 / 60.0)
		if e != null and is_instance_valid(e) and e.alive:
			e.pos = pin
			e.vel = Vector2.ZERO
		if a.phase == 2:
			bombs_seen = maxi(bombs_seen, a.bombs.size())
		if main.shake_t > 0.0:
			shakes += 1
		if a.phase == 0 and f > 60:
			break

	_ok(a.skill_cast == cast0 + 1, "这一轮只记一次发起（%d → %d）" % [cast0, a.skill_cast])
	_ok(bombs_seen > 0, "轰炸期出现过落点标记（最多同时 %d 个）" % bombs_seen)
	_ok(e.hp < hp0 - 1.0, "区内沙包掉血 %.1f（%.0f → %.0f）" % [hp0 - e.hp, hp0, e.hp])
	_ok(a.skill_hit == hit0 + 1, "炸到人了 → skill_hit +1（%d → %d）" % [hit0, a.skill_hit])
	_ok(shakes > 0, "屏幕抖过（抖动帧 %d）" % shakes)
	_ok(a.phase == 0, "炸完回到 IDLE（实际 %d）" % a.phase)
	_ok(a.bombs.is_empty(), "落点标记清空了")
	print("    沙包掉了 %.1f 血，理论 3轮×3发×6 = 54" % (hp0 - e.hp))

	print("\n── ⑤ 队友不吃炮火 ──")
	var ally = STONE.new()
	ally.team = 1
	ally.max_hp = 99999.0
	ally.hp = 99999.0
	ally.travel_speed = 0.0
	main.balls.append(ally)
	a.on_spawn()
	a.interval = 0.3
	a.warn_time = 0.3
	a.waves = 2.0
	a.shells = 2.0
	a.shell_damage = 9.0
	_adv(30)
	var apin: Vector2 = a.zone_c
	ally.pos = apin
	var ahp: float = ally.hp
	e.pos = Vector2(10.0, 10.0)
	for f in 480:
		main._physics_process(1.0 / 60.0)
		ally.pos = apin
		ally.vel = Vector2.ZERO
		e.pos = Vector2(10.0, 10.0)
		e.vel = Vector2.ZERO
		if a.phase == 0 and f > 60:
			break
	_ok(absf(ally.hp - ahp) < 0.001, "队友站区内一点血没掉（%.0f）" % ally.hp)
	main.balls.erase(ally)

	print("\n── ⑥ 冻结时整套流程暂停 ──")
	a.on_spawn()
	a.interval = 99.0
	a.freeze_t = 3.0
	a.cool_t = 0.0
	_adv(60)
	_ok(a.cool_t < 0.05, "冻着 1 秒 cool_t 没走（实际 %.2f）" % a.cool_t)
	a.freeze_t = 0.0

	print("\n── ⑦ 被封技要收干净 ──")
	a.on_spawn()
	a.interval = 0.3
	a.warn_time = 0.2
	a.waves = 5.0
	a.shells = 4.0
	a.shell_gap = 0.4
	_adv(40)
	_ok(a.phase == 2, "进轰炸了（实际 %d）" % a.phase)
	a.interrupt_skill()
	_ok(a.phase == 0, "封技后回 IDLE")
	_ok(a.bombs.is_empty(), "空中的落点标记清空")
	_ok(a.booms.is_empty(), "爆炸特效清空")

	print("\n── ⑧ 没炸到人就不算命中 ──")
	a.on_spawn()
	a.interval = 0.3
	a.warn_time = 0.2
	a.waves = 1.0
	a.shells = 1.0
	a.shell_gap = 0.1
	a.shell_damage = 5.0
	a.zone_min = 100.0
	a.zone_max = 100.0
	var hit1: int = a.skill_hit
	# 沙包挪到场地另一头，区里没人
	e.pos = Vector2(10.0, 10.0)
	for f in 300:
		main._physics_process(1.0 / 60.0)
		e.pos = Vector2(10.0, 10.0)
		e.vel = Vector2.ZERO
		if a.phase == 0 and f > 40:
			break
	_ok(a.skill_hit == hit1, "没打中人 → skill_hit 不动（%d）" % a.skill_hit)

	print("\n── ⑨ 沉默：只压蓄力（不清空），已在跑的空袭不受影响 ──")
	# ① 蓄力中吃沉默
	a.interrupt_skill()
	a.on_spawn()
	a.interval = 3.0
	_adv(60)
	var prog: float = a.cool_t
	_ok(prog > 0.8, "先攒了 %.2fs 蓄力" % prog)
	a.silence(1.0)
	_ok(absf(a.cool_t - prog) < 0.001, "吃沉默【不清空】蓄力（%.2f → %.2f）" % [prog, a.cool_t])
	_adv(30)
	_ok(absf(a.cool_t - prog) < 0.001, "沉默期间蓄力不增长（仍是 %.2f）" % a.cool_t)
	_adv(50)
	_ok(a.cool_t > prog, "沉默结束后从原进度继续攒（%.2f → %.2f）" % [prog, a.cool_t])

	# ② 轰炸中吃沉默 → 照常打完
	a.interrupt_skill()
	a.on_spawn()
	a.interval = 0.2
	a.warn_time = 0.2
	a.waves = 4.0
	a.shells = 3.0
	a.shell_gap = 0.2
	a.wave_gap = 0.3
	a.shell_damage = 5.0
	_adv(30)
	_ok(a.phase == 2, "进轰炸（实际 %d）" % a.phase)
	pin = a.zone_c
	e.pos = pin
	var hp_sil: float = e.hp
	a.silence(2.0)
	_ok(a.phase == 2, "吃沉默【不终止】轰炸（实际 %d）" % a.phase)
	_adv(60)
	_ok(a.phase == 2, "沉默中轰炸仍在继续（实际 %d）" % a.phase)
	_ok(e.hp < hp_sil, "沉默中炮火照样造成伤害（-%.1f）" % (hp_sil - e.hp))

	print("\n── ⑩ 随机必须走战局 RNG（新实例不能摇出同一块）──")
	var b1 = ANTI.new()
	var b2 = ANTI.new()
	b1.team = 1
	b2.team = 1
	b1.zone_min = 300.0
	b1.zone_max = 300.0
	b2.zone_min = 300.0
	b2.zone_max = 300.0
	b1.world = main
	b2.world = main
	b1.on_spawn()
	b2.on_spawn()
	b1._open_zone()
	b2._open_zone()
	_ok(b1.zone_c != b2.zone_c, "两个【新实例】开区位置不同：%s vs %s"
		% [str(b1.zone_c.round()), str(b2.zone_c.round())])
	b1.interrupt_skill()
	b2.interrupt_skill()

	print("\n── ⑪ 魔术师变身超时不许打断脱手空袭 ──")
	var mm = preload("res://entities/mimic.gd").new()
	_ok(not b1.holds_form(), "空闲时 holds_form = false")
	_ok(not mm._form_busy(b1), "空闲时魔术师判定「不忙」")
	_ok(not mm._form_busy(e), "没有 holds_form 的球（石头球）永远算「不忙」")
	b1._open_zone()
	_ok(b1.holds_form(), "警报中 holds_form = true（不许换回魔术师）")
	_ok(mm._form_busy(b1), "警报中魔术师判定「忙」→ 超时也不 end_form")
	b1._begin_bomb()
	_ok(b1.holds_form(), "轰炸中 holds_form = true")
	b1._close_raid()
	_ok(not b1.holds_form(), "炸完回空闲 → 放魔术师走")

	print("\n── ⑫ 换场地：防空区与爆炸半径等比缩放 ──")
	# 用户 2026-12-10：参数是在【中档场地 820】上调好的，换场地要按边长比例放缩
	_ok(absf(a.arena_scale() - 1.0) < 0.001, "820 场地上缩放系数 = 1.0（实际 %.3f）" % a.arena_scale())

	var K_BIG: float = 1400.0 / 820.0
	main.ARENA = Rect2(Vector2.ZERO, Vector2(1400.0, 1400.0))
	a.unsilence()                     # ⑨ 段封过技，这里得先解开
	a.silence_t = 0.0
	a.zone_min = 200.0
	a.zone_max = 200.0
	a.blast_r = 100.0
	a.interval = 0.2
	a.warn_time = 0.6
	a.interrupt_skill()
	a.cool_t = 0.0
	_adv(20)
	_ok(a.phase == 1, "大场（1400）上开得出区（phase %d）" % a.phase)
	_ok(absf(a.zone_hw - 200.0 * K_BIG * 0.5) < 1.0,
		"防空区等比例放大：半宽 %.1f（应为 %.1f）" % [a.zone_hw, 200.0 * K_BIG * 0.5])
	_ok(absf(a.blast_eff() - 100.0 * K_BIG) < 0.5,
		"爆炸半径跟着放大：%.1f（应为 %.1f）" % [a.blast_eff(), 100.0 * K_BIG])

	var K_SMALL: float = 560.0 / 820.0
	main.ARENA = Rect2(Vector2.ZERO, Vector2(560.0, 560.0))
	a.interrupt_skill()
	a.cool_t = 0.0
	_adv(20)
	_ok(a.phase == 1, "小场（560）上开得出区（phase %d）" % a.phase)
	_ok(absf(a.zone_hw - 200.0 * K_SMALL * 0.5) < 1.0,
		"防空区等比例缩小：半宽 %.1f（应为 %.1f）" % [a.zone_hw, 200.0 * K_SMALL * 0.5])
	_ok(absf(a.blast_eff() - 100.0 * K_SMALL) < 0.5,
		"爆炸半径跟着缩小：%.1f（应为 %.1f）" % [a.blast_eff(), 100.0 * K_SMALL])
	# 时间类参数跟场地毫无关系，一个都不许被缩放碰到
	_ok(absf(a.interval - 0.2) < 0.001 and absf(a.warn_time - 0.6) < 0.001,
		"间隔 / 警报时长没被缩放动过")

	# 场地还原，免得影响后面（若以后再加测试）
	main.ARENA = Rect2(Vector2.ZERO, Vector2(820.0, 820.0))

	print("\n════════ 防空球：%d 过 / %d 挂 ════════\n" % [ok_n, bad_n])
	quit()
