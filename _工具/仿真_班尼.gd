extends SceneTree

# 班尼球回归自检：不开窗口，直接造三个球手动推帧。
# 验的是「砸地动画 → 成阵、阵钉在原地、重叠就叠加、没有数量上限、
# 脉冲火打人、动画期间脉冲停摆、死了阵散」，不看像素。
#
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_班尼.gd"
#
# ⚠ 只造球、不走 main.start_battle()，所以整个脚本一条存档都不写。
#   但 save_path 还是照样改掉 —— 万一将来有人往这里面加了场景加载，
#   也不至于顺手把用户的真存档写掉。

var fails := 0
var total := 0
var main = null
var bani = null
var ally = null
var foe = null


func _mark(cond: bool) -> String:
	return "✅" if cond else "❌"


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % [_mark(cond), label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_班尼_roster.json"   # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


# 一帧：跟 main.gd 的 _physics_process 保持同样顺序 ——
# 先把所有球的加伤标记清零，再让班尼球自己去写。
# ⚠ 顺序反了会测出假阳性（清零把刚写上的加成抹掉，看着像「加伤没生效」）
func _tick(dt: float) -> void:
	main.game_time += dt
	for b in main.balls:
		b.dmg_bonus = 0.0
		# ⚠ 和 main.gd 一样，加成来源每帧也要清 —— 不清就测不出「走出阵外
		#   还在继续替班尼记账」这种 bug
		b.buff_src = null
	bani.update(dt)


func _tick_many(n: int) -> void:
	for _i in n:
		_tick(1.0 / 60.0)


func _run() -> void:
	await process_frame

	# ── 搭台：班尼 + 队友在同一队，敌人在另一队，三个人挤在一起
	bani = load("res://balls/bani.gd").new()
	ally = load("res://balls/steel_coil.gd").new()
	foe = load("res://balls/steel_coil.gd").new()
	main.balls = [bani, ally, foe]
	for b in main.balls:
		b.world = main
	bani.team = 1
	ally.team = 1
	foe.team = 2

	bani.pos = Vector2(400, 400)
	ally.pos = Vector2(430, 400)
	foe.pos = Vector2(4000, 4000)     # 先放远，别一开始就被脉冲打到
	main.game_time = 0.0
	bani.on_spawn()

	_check(bani.display_name == "班尼球", "球名 = %s" % bani.display_name)
	_check(bani.has_custom_body(), "球体自己画（砸地要动位置，main 画不了）")
	_check(bani.sigils.is_empty(), "开局：地上一个阵都没有")

	# ═══════════ ① 砸地动画：先起手，落地才成阵 ═══════════
	bani.pulse_interval = 0.2          # 正常情况下 0.2 秒就该发一发
	bani.pulse_t = 0.0
	var guard := 0
	while float(main.game_time) < bani.sigil_first + 0.01 and guard < 300:
		_tick(1.0 / 60.0)
		guard += 1
	_check(bani.slamming(), "到点了先起手砸地（动画开始）")
	_check(bani.sigils.is_empty(), "动画还没落地，地上没有阵")
	var pulse0: float = bani.pulse_t
	var bolts0: int = bani.bolts.size()
	_tick_many(5)
	_check(absf(bani.pulse_t - pulse0) < 0.000001,
		"砸地动画期间脉冲停摆（pulse_t 停在 %.2f）" % bani.pulse_t)
	_check(bani.bolts.size() == bolts0, "动画期间不出脉冲火")

	guard = 0
	while bani.slamming() and guard < 400:
		_tick(1.0 / 60.0)
		guard += 1
	_check(not bani.slamming(), "砸地动画会自己放完（%.2f 秒）" % bani.slam_time)
	_check(bani.sigils.size() == 1, "落地那一刻才生成阵（地上 %d 个）" % bani.sigils.size())
	if bani.sigils.size() > 0:
		var sp: Vector2 = bani.sigils[0]["p"]
		_check(sp.distance_to(bani.pos) < 1.0, "阵砸在自己脚下")

	# 动画放完之后脉冲恢复（有索敌，得先有个敌人在射程里）
	foe.pos = bani.pos + Vector2(300, 0)
	var cast0: int = bani.skill_cast
	_tick_many(30)
	_check(bani.skill_cast > cast0, "动画结束，脉冲照常放（发射 %d 次）" % (bani.skill_cast - cast0))
	foe.pos = Vector2(4000, 4000)

	# ═══════════ ② 钉在原地：球跑开了，阵不跟着走 ═══════════
	var kept: Vector2 = bani.sigils[0]["p"]
	bani.pos = Vector2(80, 80)
	_tick_many(10)
	if bani.sigils.size() > 0:
		var sp2: Vector2 = bani.sigils[0]["p"]
		_check(sp2.distance_to(kept) < 0.001, "球跑开了，阵还钉在原地")
	_check(bani.sigils.size() >= 1, "阵不会因为球走开就消失")
	bani.pos = Vector2(400, 400)

	# ═══════════ ③ 没有数量上限：砸得快、留得久，地上就叠一片 ═══════════
	bani.sigil_interval = 0.5
	bani.slam_time = 0.1               # 动画放快些，好在这点时间里多砸几个
	bani.sigil_life = 600.0
	bani.sigil_t = 0.0
	bani.pulse_interval = 9999.0       # 这一段别让脉冲掺和
	bani.heal_interval = 9999.0
	bani.pos = Vector2(400, 400)
	_tick_many(60 * 7)                 # 7 秒
	var n: int = bani.sigils.size()
	_check(n >= 8, "法阵没有数量上限（7 秒砸出 %d 个）" % n)
	_check(bani._count_in(ally) == n, "队友站在全部 %d 个阵里（重叠）" % n)

	# ═══════════ ④ 重叠就叠加：加伤 ═══════════
	bani.sigil_interval = 9999.0       # 冻住数量，好核对倍数
	_tick(1.0 / 60.0)
	var want_buff: float = bani.buff * float(n)
	_check(absf(ally.dmg_bonus - want_buff) < 0.0001,
		"%d 个阵叠出 %+.0f%% 加伤（应 %+.0f%%）" % [n, ally.dmg_bonus * 100.0, want_buff * 100.0])
	_check(absf(bani.dmg_bonus - want_buff) < 0.0001, "自己也算友方，一样叠")
	# 加伤要盖上来源戳，否则主循环归因不出「谁给的加成」
	_check(ally.buff_src == bani, "被加成的球记住加成是班尼给的")

	# ═══════════ ④-2 余韵：走出阵外还能留 buff_linger 秒 ═══════════
	#   用户 2026-10-31：「让班尼球的增上变成：友方单位哪怕离开了也会吃到5秒的增幅」
	#   ⚠ 这里不能用「tick 一帧看 dmg_bonus」来测，main/harness 每帧都清零重刷，
	#     所以只要还在余韵里，每帧都该被重新写上 —— 正是要看它「还没断」
	var was_buff: float = ally.dmg_bonus
	ally.pos = Vector2(4000, 4000)          # 一脚踩出所有阵
	_tick(1.0 / 60.0)
	_check(absf(ally.dmg_bonus - was_buff) < 0.0001,
		"走出阵外 → 加成还在（留 %.0f 秒）" % bani.buff_linger)
	_check(ally.buff_src == bani, "余韵期间来源戳还指着班尼（增伤照样记它头上）")

	# 余韵走到一半：还剩 2 秒左右，加成必须还在
	var half: int = int(maxf(bani.buff_linger - 2.0, 0.0) * 60.0)
	_tick_many(half)
	_check(absf(ally.dmg_bonus - was_buff) < 0.0001,
		"余韵过了 %.1f 秒，加成还没断" % (float(half) / 60.0))

	# 把 5 秒走完就该断了
	_tick_many(60 * 3)
	_check(ally.dmg_bonus == 0.0, "余韵到点，加成一刀断干净")
	_check(ally.buff_src == null, "余韵断了，来源戳也跟着清掉（不能继续替班尼记账）")
	_check(not bani.linger.has(ally), "余韵记录从字典里删掉，不占内存")

	# 重新进阵 → 余韵立刻回满，加成恢复
	ally.pos = Vector2(430, 400)
	_tick(1.0 / 60.0)
	_check(absf(ally.dmg_bonus - was_buff) < 0.0001, "重新进阵，加成马上恢复")
	ally.pos = Vector2(4000, 4000)
	_tick(1.0 / 60.0)

	# buff_linger 设成 0 = 回到「一出去就断」的老行为
	bani.buff_linger = 0.0
	_tick(1.0 / 60.0)
	_check(ally.dmg_bonus == 0.0, "buff_linger=0 时一出去就断（老行为还能选）")
	bani.buff_linger = 5.0
	ally.pos = Vector2(430, 400)
	_tick(1.0 / 60.0)

	# ═══════════ ⑤ 重叠就叠加：回血 ═══════════
	bani.heal_interval = 1.0
	bani.heal_t = 0.0
	bani.heal_done = 0.0
	ally.hp = 20.0
	var before: float = ally.hp
	var ticks := 0
	while ally.hp <= before + 0.0001 and ticks < 300:
		_tick(1.0 / 60.0)
		ticks += 1
	var gained: float = ally.hp - before
	var want_heal: float = bani.heal_amount * float(n)
	_check(absf(gained - want_heal) < 0.11,
		"回血也按重叠数叠加：回了 %.1f（应 %.1f）" % [gained, want_heal])
	# 奶量记在【奶人的班尼】身上，不是记在被奶的队友身上
	_check(bani.heal_done >= gained - 0.11,
		"奶量记在班尼的 heal_done 上（%.1f）" % bani.heal_done)
	_check(absf(float(ally.heal_done)) < 0.000001, "被奶的队友不会把这个算成自己的产出")

	# ═══════════ ⑥ 索敌：全图锁，跟耄耋球的 _nearest() 一个口径 ═══════════
	# ⚠ 敌人站得比枪口近时，一发会在【同一帧】就命中并被移除，
	#   所以不能拿「bolts 里有没有东西」当观测点 —— 盯 skill_cast 和枪口方向。
	bani.heal_interval = 9999.0
	bani.bolts.clear()
	bani.flashes.clear()
	bani.vel = Vector2.ZERO
	bani.slam_time = 0.1
	bani.sigil_interval = 9999.0
	bani.sigil_t = 0.0
	bani.pulse_interval = 0.3
	bani.pulse_t = 0.0
	ally.pos = bani.pos + Vector2(110, 0)      # 队友挂在右边
	foe.hp = foe.max_hp
	foe.alive = true
	foe.death_order = 0

	# ── 800 px 外的敌人也必须锁得上（射程只管飞多远，不管锁不锁）
	foe.pos = bani.pos + Vector2(-800, 0)
	bani.face = Vector2.RIGHT                  # 脸朝着右边（反方向）
	var cast_before: int = bani.skill_cast
	var hp_foe: float = foe.hp
	guard = 0
	while bani.skill_cast == cast_before and guard < 200:
		_tick(1.0 / 60.0)
		guard += 1
	_check(bani.skill_cast > cast_before, "800 px 外的敌人也锁得上（全图索敌）")
	_check(not bani.flashes.is_empty(), "开火有枪口脉冲光环（脉冲特效）")
	if not bani.flashes.is_empty():
		var fd: Vector2 = bani.flashes[0]["dir"]
		_check(fd.x < -0.9, "800 px 外的敌人也朝它打（方向 %.2f, %.2f）" % [fd.x, fd.y])
	_check(absf(foe.hp - hp_foe) < 0.0001, "够不着就是打空 —— 一路飞到射程尽头炸掉")

	# ── 近处：打中要带上阵里的加伤，队友挡在路上也不挨打
	#    用户 2026-10-31：「应该是一个球对应一个伤害」→ 一颗火球 = 一份伤害
	bani.missile_count = 1
	bani.bolts.clear()
	foe.hp = foe.max_hp
	foe.pos = bani.pos + Vector2(200, 0)
	ally.pos = bani.pos + Vector2(110, 0)
	var hp_ally: float = ally.hp
	var hit_before: int = bani.skill_hit
	var cast2: int = bani.skill_cast
	bani.pulse_t = bani.pulse_interval
	guard = 0
	while bani.skill_cast == cast2 and guard < 200:
		_tick(1.0 / 60.0)
		guard += 1
	bani.pulse_interval = 9999.0               # 只留这一轮，别让后面的轮次掺进伤害里
	# ⚠ 盯到打中那一帧就停：命中点的爆炸只活 0.47 秒，tick 过头就查不到了
	guard = 0
	while bani.skill_hit == hit_before and guard < 300:
		_tick(1.0 / 60.0)
		guard += 1
	var hit_boom := 0
	for mb in bani.booms:
		if not bool(mb.get("fizzle", false)):
			hit_boom += 1
	_check(hit_boom >= 1, "打中会在命中点炸开（%d 处爆炸）" % hit_boom)
	_tick_many(20)                             # 让它跑完
	var want_dmg: float = bani.pulse_damage * (1.0 + want_buff)
	var dealt: float = foe.max_hp - foe.hp
	_check(absf(dealt - want_dmg) < 0.6,
		"一颗火球打中 %.1f 点（%.0f 基础 × 加伤，应 %.1f）" % [dealt, bani.pulse_damage, want_dmg])
	_check(absf(ally.hp - hp_ally) < 0.0001, "火球穿过队友不打自己人")
	_check(bani.skill_hit - hit_before == 1, "一颗记一次命中（+%d）" % (bani.skill_hit - hit_before))

	# ── 一轮放几颗：每颗都是独立的弹体、独立的伤害、独立的弧线
	#    用户 2026-10-31：「一个是一个个火球从身上冒出来，然后各自带着弧度冲向敌人」
	bani.bolts.clear()
	bani.missile_count = 5
	# ⚠ 阵里叠着加伤，一颗就是 63 点，目标血量不够会被打死，
	#   后面几颗就没人可打了 —— 这里把血量拉满，测「5 颗全中」
	foe.alive = true
	foe.hp = 99999.0
	foe.pos = bani.pos + Vector2(200, 0)
	var hp0: float = foe.hp
	var cast3: int = bani.skill_cast
	var hit3: int = bani.skill_hit
	bani.pulse_interval = 0.3
	bani.pulse_t = 0.3
	guard = 0
	while bani.skill_cast == cast3 and guard < 200:
		_tick(1.0 / 60.0)
		guard += 1
	bani.pulse_interval = 9999.0
	_check(bani.bolts.size() == 5, "一轮放出 5 颗火球（实 %d）" % bani.bolts.size())
	# 逐个冒出来：出场那一刻只有第一颗已经出发，其余还在球身上等着
	var sent_now := 0
	var waiting := 0
	var dmg_ok := true
	for b in bani.bolts:
		if bool(b.get("sent", false)):
			sent_now += 1
		else:
			waiting += 1
		if absf(float(b["dmg"]) - bani.pulse_damage) > 0.0001:
			dmg_ok = false
	_check(sent_now == 1 and waiting == 4,
		"一颗一颗冒出来（已出发 %d 颗，还等着 %d 颗）" % [sent_now, waiting])
	_check(dmg_ok, "每颗都是完整的一份伤害（%.1f，不平分）" % bani.pulse_damage)
	_tick_many(60)
	var dealt3: float = hp0 - foe.hp
	_check(absf(dealt3 - want_dmg * 5.0) < 1.5,
		"5 颗全中就是 5 份伤害（%.1f，应 %.1f）" % [dealt3, want_dmg * 5.0])
	_check(bani.skill_hit - hit3 == 5, "5 颗各自记一次命中（+%d）" % (bani.skill_hit - hit3))
	_check(bani.skill_cast - cast3 == 5, "命中率分母按颗记（+%d）" % (bani.skill_cast - cast3))

	# ── 命中表达回归（2026-10-31 用户投诉：「命中前后火球样子数量不一致」
	#    「命中判断的动画也有点偏离」）
	#    ① 5 颗全中 → 5 声爆炸都要响（以前 delay 归零那一帧把爆炸整个丢了，只炸 1 声）
	#    ② 爆炸必须【正好】落在判定点上（以前又叠了一层随机散开，看着像「炸歪了」）
	#    ③ 命中后火球不立刻消失 —— 先在命中点等着，爆炸接上（数量前后对得上）
	bani.bolts.clear()
	bani.booms.clear()
	bani.pulse_range = 800.0
	bani.missile_count = 5
	bani.missile_curve = 26.0
	foe.alive = true
	foe.hp = 999999.0
	foe.pos = bani.pos + Vector2(200, 0)
	ally.pos = bani.pos + Vector2(-300, 0)      # 队友挪开，别挡在弹道上
	var castH5: int = bani.skill_cast
	var hitH5: int = bani.skill_hit
	bani.pulse_interval = 0.3
	bani.pulse_t = 0.3
	guard = 0
	while bani.skill_cast < castH5 + 5 and guard < 300:
		_tick(1.0 / 60.0)
		guard += 1
	bani.pulse_interval = 9999.0
	guard = 0
	while bani.skill_hit < hitH5 + 5 and guard < 600:
		_tick(1.0 / 60.0)
		guard += 1
	_check(bani.skill_hit - hitH5 == 5, "5 颗全中同一目标（命中 +%d）" % (bani.skill_hit - hitH5))
	_check(bani.booms.size() == 5, "5 声爆炸都在（实 %d 声）" % bani.booms.size())
	# ③ 命中即炸：火球一个都不剩，全换成了爆炸 —— 5 颗火球对 5 个爆炸，一一对应。
	#    ⚠ 用户 2026-10-31 拍板的口径：「碰到敌人就爆炸」，不要排队、不要等待、
	#      不要「火球留在原地等爆炸接上」那一套。所以命中当帧 bolts 必须是空的。
	_check(bani.bolts.size() == 0 and bani.booms.size() == 5,
		"命中当帧火球全换成爆炸（火球 %d + 爆炸 %d）" % [
			bani.bolts.size(), bani.booms.size()])
	# ① 爆炸【不许排队】：booms 里不能再有 delay 这个字段（有 = 说明又加回了排队逻辑）
	#    ⚠ 这里不能断言 t == 0：这条测试是等 5 颗全都命中之后才检查的，
	#      最先命中的那几颗早就播了几帧了。单发那条测试才管「命中当帧 t 必须是 0」。
	var lateH := 0
	for mb in bani.booms:
		if mb.has("delay"):
			lateH += 1
	_check(lateH == 0, "爆炸不带任何排队延迟字段（带 delay 的 %d 个）" % lateH)

	# ①b 逐帧盯 60 帧，数一数【真的播出来】的有几声 —— 5 声一声都不能少
	var seenH := {}
	for _fH in 60:
		_tick(1.0 / 60.0)
		for mb in bani.booms:
			var kH: String = "%.1f,%.1f" % [float(mb["p"].x), float(mb["p"].y)]
			seenH[kH] = true
	_check(seenH.size() == 5, "5 声爆炸全都真的播出来了（%d 声）" % seenH.size())
	_check(bani.booms.size() == 0, "播完就清干净、不越攒越多（还剩 %d 声）" % bani.booms.size())

	# ② 单发精确测量：爆炸落点必须【正好】是火球头那一帧走到的判定点，一点都不许挪
	#    （以前叠了最多 17 px 的随机散开，看着就是「炸歪了」）
	bani.bolts.clear()
	bani.booms.clear()
	bani.missile_count = 1
	bani.missile_curve = 0.0
	foe.alive = true
	foe.hp = 999999.0
	foe.pos = bani.pos + Vector2(200, 0)
	var brH: float = maxf(bani.radius * bani.BOLT_R, 16.0)
	var startH: Vector2 = foe.pos - Vector2(foe.radius + brH + 6.0, 0)
	bani.bolts.append({
		"p": startH, "v": Vector2(500.0, 0.0), "trav": 0.0, "ang": 0.0,
		"dmg": 1.0, "tgt": foe, "delay": 0.0, "sent": true,
		"turn": 3.0, "hold": 0.0, "age": 0.0,
	})
	bani._update_bolts(1.0 / 60.0)
	var expectH: Vector2 = startH + Vector2(500.0 / 60.0, 0.0)   # 这一帧火球头走到哪
	_check(bani.booms.size() == 1, "单发打出 1 声爆炸（实 %d）" % bani.booms.size())
	if bani.booms.size() == 1:
		var gotH: Vector2 = bani.booms[0]["p"]
		_check(gotH.distance_to(expectH) < 0.01,
			"爆炸正好落在判定点上（差 %.3f px）" % gotH.distance_to(expectH))
		# 命中那一帧爆炸就必须是 t=0（当场炸），不许带 delay 排队
		_check(float(bani.booms[0].get("t", -1.0)) == 0.0 and not bani.booms[0].has("delay"),
			"命中当帧爆炸立刻从 t=0 开始播（t=%.2f，带 delay=%s）" % [
				float(bani.booms[0].get("t", -1.0)), str(bani.booms[0].has("delay"))])
	# 锚点锁死：爆炸的白核必须压在命中点上，锚点是「主爆团的最亮连通块中心」
	_check(absf(bani.BOOM_AX - 103.5) < 0.01 and absf(bani.BOOM_AY - 95.0) < 0.01,
		"爆炸锚点锁死 = 白核质心 (%.1f, %.1f)" % [bani.BOOM_AX, bani.BOOM_AY])
	# 爆炸必须用**单独一张**单体爆炸图，绝不能再用 002 那张（混着火球拖尾）
	_check(bani.BOOM_SHEET != bani.MSL_SHEET,
		"爆炸用的是单独一张图（%s）" % bani.BOOM_SHEET.get_file())
	# 火球锚点 = 亮核重心（命中点、火球白核、爆炸白核三者同一个点）
	_check(bani.MSL_HEAD.distance_to(Vector2(8.5, 16.0)) < 0.01,
		"火球锚点 = 亮核重心 (%.1f, %.1f)" % [bani.MSL_HEAD.x, bani.MSL_HEAD.y])
	bani.pulse_range = 240.0
	bani.missile_count = 5
	bani.missile_curve = 30.0
	ally.pos = bani.pos + Vector2(110, 0)

	# ── 每颗的出膛角度必须各不相同（正负都有），整群才划得出不同的弧
	bani.bolts.clear()
	bani.pulse_range = 800.0
	bani.missile_count = 6
	foe.alive = true
	foe.hp = foe.max_hp
	foe.pos = bani.pos + Vector2(500, 0)
	var cast5: int = bani.skill_cast
	bani.pulse_interval = 0.3
	bani.pulse_t = 0.3
	guard = 0
	while bani.skill_cast == cast5 and guard < 200:
		_tick(1.0 / 60.0)
		guard += 1
	bani.pulse_interval = 9999.0
	var aim_ang: float = (foe.pos - bani.pos).angle()
	var offs: Array = []
	for b in bani.bolts:
		var bv: Vector2 = b["v"]
		offs.append(rad_to_deg(wrapf(bv.angle() - aim_ang, -PI, PI)))
	var has_pos := false
	var has_neg := false
	var min_off := 999.0
	var max_off := -999.0
	for o in offs:
		var f: float = float(o)
		if f > 1.0:
			has_pos = true
		if f < -1.0:
			has_neg = true
		min_off = minf(min_off, f)
		max_off = maxf(max_off, f)
	_check(offs.size() == 6, "6 颗各自出膛")
	_check(has_pos and has_neg,
		"出膛方向有正有负，整群才划出不同的弧（%.0f° ~ %.0f°）" % [min_off, max_off])
	_check(max_off <= absf(bani.missile_curve) + 1.0,
		"偏角不超过参数上限 %.0f°" % absf(bani.missile_curve))
	bani.pulse_range = 240.0
	bani.missile_count = 5

	# ── 拐回来：出膛甩出去那一下必须自己收正，不然就成了「歪着飞出去」
	#    ⚠ 目标得放够远，不然观察期里就打中了，bolts 一空这条就白测
	#    ⚠ 出膛后有 0.06 秒的「先甩一会儿」，观察窗要够长才看得到它拐回来
	bani.bolts.clear()
	bani.pulse_range = 800.0
	bani.missile_count = 1
	foe.alive = true
	foe.hp = foe.max_hp
	foe.pos = bani.pos + Vector2(500, 0)
	var cast4: int = bani.skill_cast
	bani.pulse_interval = 0.3
	bani.pulse_t = 0.3
	guard = 0
	while bani.skill_cast == cast4 and guard < 200:
		_tick(1.0 / 60.0)
		guard += 1
	bani.pulse_interval = 9999.0
	if not bani.bolts.is_empty():
		var fv: Vector2 = bani.bolts[0]["v"]
		var first_off: float = absf(wrapf(fv.angle()
			- (foe.pos - bani.pos).angle(), -PI, PI))
		_tick_many(24)
		if not bani.bolts.is_empty():
			var lv: Vector2 = bani.bolts[0]["v"]
			var lp: Vector2 = bani.bolts[0]["p"]
			var later_off: float = absf(wrapf(lv.angle()
				- (foe.pos - lp).angle(), -PI, PI))
			_check(later_off < first_off,
				"出膛甩出去之后会拐回来（偏差 %.1f° → %.1f°）" % [
					rad_to_deg(first_off), rad_to_deg(later_off)])
	bani.pulse_range = 240.0
	bani.missile_count = 5
	bani.missile_curve = 30.0

	# ═══════════ ⑥-2 每颗火球都走自己的弧 ═══════════
	#    用户 2026-10-31：「尽量使每颗火球走不同的弧线，看起来多变灵活」
	#    分层采样保证出膛角两两不重样；每颗还各带一个自己的转向率，弯法也不同
	bani.bolts.clear()
	bani.pulse_range = 800.0
	bani.missile_count = 6
	foe.alive = true
	foe.hp = foe.max_hp
	foe.pos = bani.pos + Vector2(500, 0)
	var cast6: int = bani.skill_cast
	bani.pulse_interval = 0.3
	bani.pulse_t = 0.3
	guard = 0
	while bani.skill_cast == cast6 and guard < 200:
		_tick(1.0 / 60.0)
		guard += 1
	bani.pulse_interval = 9999.0
	_check(bani.bolts.size() == 6, "6 颗各自出膛（实 %d）" % bani.bolts.size())
	var aim6: float = (foe.pos - bani.pos).angle()
	var angs6: Array = []
	var turns6: Array = []
	for b in bani.bolts:
		var bv6: Vector2 = b["v"]
		angs6.append(rad_to_deg(wrapf(bv6.angle() - aim6, -PI, PI)))
		turns6.append(float(b["turn"]))
	# 两两之间的最小间隔
	var min_gap := 999.0
	for i in range(angs6.size()):
		for j in range(i + 1, angs6.size()):
			min_gap = minf(min_gap, absf(float(angs6[i]) - float(angs6[j])))
	_check(min_gap > 1.0,
		"6 颗的出膛角两两不重样（最小间隔 %.2f°）" % min_gap)
	# 转向率也要各不相同（不然弧的弯法还是一样）
	var uniq_turns := {}
	for tv in turns6:
		uniq_turns[tv] = true
	_check(uniq_turns.size() == turns6.size(),
		"每颗的转向率各不相同（%d 种 / %d 颗）" % [uniq_turns.size(), turns6.size()])
	# 每一颗都要有自己的偏角，不能全是 0（全是 0 就不是弧了）
	var zero_cnt := 0
	for av in angs6:
		if absf(float(av)) < 0.5:
			zero_cnt += 1
	_check(zero_cnt == 0, "没有哪颗是走直线的（走直线的 %d 颗）" % zero_cnt)

	# ═══════════ ⑥-3 命中瞬间大小必须对得上 ═══════════
	#    用户 2026-10-31：「即将爆炸时的特效大小与发射出来的大小不一样」
	#    ⚠⚠ 口径必须两边一致：都是「可见部分的 √面积」，见 bani.gd 的 MSL_SOLID 注释。
	#       MSL_SOLID 13.7（火球 alpha>96 √面积）、BOOM_SOLID 52.8（爆炸帧9 alpha>96 √面积）
	#       历史上用错过两次：整团实心框 148 → 爆炸 0.53 倍；白核长轴 48.7 → 1.69 倍
	_check(bani.MSL_SOLID > 10.0 and bani.MSL_SOLID < 20.0,
		"火球口径 = 可见 √面积 13.7（实 %.1f）" % bani.MSL_SOLID)
	_check(bani.BOOM_SOLID > 45.0 and bani.BOOM_SOLID < 60.0,
		"爆炸口径 = 可见 √面积 52.8（实 %.1f）" % bani.BOOM_SOLID)
	for ms_test in [1.0, 2.0, 3.0]:
		bani.missile_size = ms_test
		var bp: float = bani.bolt_solid_px()
		_check(absf(bani.boom_solid_px(false) - bp) > 0.0,
			"missile_size=%.1f 时爆炸能涨开（终 %.1f px > 起 %.1f px）" % [
				ms_test, bani.boom_solid_px(false), bani.boom_solid_px(true)])
	# 起始缩放必须让爆炸第一帧和火球【一样大】（0.5px 容差 = 数值误差）
	_check(absf(bani.boom_solid_px(true) - bani.bolt_solid_px()) < 0.5,
		"命中瞬间爆炸和火球一样大（爆炸 %.1f px / 火球 %.1f px）" % [
			bani.boom_solid_px(true), bani.bolt_solid_px()])
	_check(bani.boom_solid_px(false) > bani.boom_solid_px(true),
		"爆炸是涨开的，不是缩回去（终 %.1f px > 起 %.1f px）" % [
			bani.boom_solid_px(false), bani.boom_solid_px(true)])
	_check(bani.boom_solid_px(true) < bani.boom_solid_px(false),
		"打空的那一炸比打中的小（看得出是没打中）")
	bani.missile_size = 1.0

	# ═══════════ ⑥-4 追不上就不硬改弹道 ═══════════
	#    用户 2026-10-31：「如果敌人拐弯到火球弧度转不过来，不要硬改弹道，
	#    而是尽量索敌，大不了到射程最远出爆炸」
	bani.bolts.clear()
	bani.pulse_range = 300.0
	bani.pulse_speed = 300.0
	bani.missile_count = 1
	foe.alive = true
	foe.hp = foe.max_hp
	foe.pos = bani.pos + Vector2(200, 0)
	bani.pulse_interval = 0.3
	bani.pulse_t = 0.3
	cast2 = bani.skill_cast
	guard = 0
	while bani.skill_cast == cast2 and guard < 200:
		_tick(1.0 / 60.0)
		guard += 1
	bani.pulse_interval = 9999.0
	# 让敌人绕到火球的正后方
	_tick_many(4)
	var hp_foe3: float = foe.hp
	if not bani.bolts.is_empty():
		var mbp: Vector2 = bani.bolts[0]["p"]
		foe.pos = mbp - Vector2(140, 0)
	# 逐帧盯：每帧转角不得超过「转向率 × dt」——不许硬掰弹道
	var max_step := 0.0
	var last_ang := 0.0
	guard = 0
	while not bani.bolts.is_empty() and guard < 400:
		if not bani.bolts.is_empty():
			var ba: float = float(bani.bolts[0]["ang"])
			if guard > 0:
				max_step = maxf(max_step, absf(wrapf(ba - last_ang, -PI, PI)))
			last_ang = ba
		_tick(1.0 / 60.0)
		guard += 1
	var lim: float = bani.MISSILE_TURN * 1.4 * (1.0 / 60.0)
	_check(max_step <= lim + 0.0001,
		"弹道每帧只按角速度上限转，不硬改（最大 %.5f rad/帧，限 %.5f）" % [max_step, lim])
	_check(max_step < 0.0001,
		"目标绕到正后方就不追了 —— 一根筋往那边绕过去（转角 %.5f）" % max_step)
	_check(absf(foe.hp - hp_foe3) < 0.0001, "追不上就不硬追，不会瞬移打中")
	var fizz3 := 0
	for m3 in bani.booms:
		if bool(m3.get("fizzle", false)):
			fizz3 += 1
	_check(fizz3 >= 1, "追不上就到射程尽头炸掉（%d 处爆炸）" % fizz3)

	# ═══════════ ⑥-4b 撞墙就炸 ═══════════
	#    用户 2026-10-31：「若弧度转不过来撞到墙上就直接爆炸」
	#    ⚠ 以前没这条：火球会一路飞出场外还在飞，跑满射程才消失 —— 画面上等于白飞。
	#    这里手工塞一颗「贴着墙往外飞」的火球，推一帧看它有没有当场炸在墙上。
	bani.bolts.clear()
	bani.booms.clear()
	foe.alive = false                      # 没有目标，排除「打空」分支干扰
	var wallX: float = bani.world.ARENA.position.x + bani.world.ARENA.size.x
	bani.bolts.append({
		"p": Vector2(wallX - 3.0, 400.0), "v": Vector2(800.0, 0.0), "trav": 0.0,
		"ang": 0.0, "dmg": 1.0, "tgt": null, "delay": 0.0, "sent": true,
		"turn": 3.0, "hold": 0.0, "age": 0.0,
	})
	bani._update_bolts(1.0 / 60.0)
	_check(bani.bolts.is_empty(), "撞墙的火球当场没了（剩 %d 颗）" % bani.bolts.size())
	_check(bani.booms.size() == 1, "撞墙炸出 1 声（实 %d 声）" % bani.booms.size())
	if bani.booms.size() == 1:
		var wp: Vector2 = bani.booms[0]["p"]
		_check(absf(wp.x - wallX) < 0.01,
			"爆点贴在墙根上（x=%.1f，墙在 %.1f）" % [wp.x, wallX])
		_check(bool(bani.booms[0].get("fizzle", false)),
			"撞墙那一炸按「打空」处理（不涨、不记命中）")
	foe.alive = true

	# ── 正常追踪的时候：要真的在转，但也不能超速（转角上限之内）
	bani.bolts.clear()
	bani.pulse_range = 800.0
	bani.pulse_speed = 800.0
	bani.missile_count = 1
	foe.alive = true
	foe.hp = foe.max_hp
	foe.pos = bani.pos + Vector2(500, 0)
	bani.pulse_interval = 0.3
	bani.pulse_t = 0.3
	cast2 = bani.skill_cast
	guard = 0
	while bani.skill_cast == cast2 and guard < 200:
		_tick(1.0 / 60.0)
		guard += 1
	bani.pulse_interval = 9999.0
	var turned := 0.0
	last_ang = 0.0
	guard = 0
	while not bani.bolts.is_empty() and guard < 40:
		if not bani.bolts.is_empty():
			var ba2: float = float(bani.bolts[0]["ang"])
			if guard > 0:
				turned = maxf(turned, absf(wrapf(ba2 - last_ang, -PI, PI)))
			last_ang = ba2
		_tick(1.0 / 60.0)
		guard += 1
	_check(turned > 0.0, "正常追人时确实在拐弯（最大 %.5f rad/帧）" % turned)
	_check(turned <= lim + 0.0001,
		"拐弯也不超速（%.5f ≤ %.5f rad/帧）" % [turned, lim])
	bani.pulse_speed = 800.0
	bani.pulse_range = 240.0
	bani.missile_count = 5

	# ── 场上一个敌人都没有时，才允许不开火
	bani.bolts.clear()
	foe.alive = false
	bani.pulse_interval = 0.3
	bani.pulse_t = 0.0
	cast2 = bani.skill_cast
	_tick_many(90)
	_check(bani.skill_cast == cast2, "场上没有敌人才不开火")
	_check(bani.bolts.is_empty(), "没敌人时没有弹在空中")
	foe.alive = true
	foe.hp = foe.max_hp
	foe.death_order = 0

	# ── 弹飞到射程尽头自己散（先关掉发射，只观察飞行中的那一发）
	# ⚠ 判定按球体边缘算，所以「刚好 pulse_range」其实还打得到（要减掉目标半径）。
	#   想验证「够不着」就得放到 pulse_range + 目标半径 之外。
	bani.bolts.clear()
	bani.pulse_speed = 300.0                   # 放慢，好观察它在飞
	foe.pos = bani.pos + Vector2(bani.pulse_range + 300.0, 0)
	bani.pulse_interval = 0.3
	bani.pulse_t = bani.pulse_interval
	cast2 = bani.skill_cast
	guard = 0
	while bani.skill_cast == cast2 and guard < 200:
		_tick(1.0 / 60.0)
		guard += 1
	_check(not bani.bolts.is_empty(), "这一发飞在半路上")
	bani.pulse_interval = 9999.0               # 别再补新的，只留这一发
	var hp_foe2: float = foe.hp
	# ⚠ 逐帧盯到它自己散掉 —— 散掉的那一帧它会放一炸，
	#   所以不能一口气 tick 完再查（爆炸只活 0.47 秒，早过期了）
	guard = 0
	while not bani.bolts.is_empty() and guard < 400:
		_tick(1.0 / 60.0)
		guard += 1
	_check(bani.bolts.is_empty(), "脉冲飞到射程尽头自己散掉")
	_check(absf(foe.hp - hp_foe2) < 0.0001, "射程外打不到")
	# ⚠ 用户 2026-10-31：「火球在尽头发出爆炸然后消失的特效，而不是现在的直接消失」
	var fizz2 := 0
	for m2 in bani.booms:
		if bool(m2.get("fizzle", false)):
			fizz2 += 1
	_check(fizz2 >= 1, "飞到射程尽头会炸一下再消失（%d 处爆炸）" % fizz2)
	bani.pulse_speed = 800.0
	bani.pulse_interval = 0.3

	# ═══════════ ⑦ 球一死，阵跟着散 ═══════════
	foe.pos = Vector2(4000, 4000)
	_check(bani.sigils.size() > 0, "死之前地上还有阵（%d 个）" % bani.sigils.size())
	bani.alive = false
	_tick(1.0 / 60.0)
	_check(bani.sigils.is_empty(), "球一死，它布下的阵立刻散掉")
	_check(ally.dmg_bonus == 0.0, "人死了，加伤也跟着没了")

	# ═══════════ ⑧ 参数面板：该给的旋钮一个不少，还要能填小数 ═══════════
	var defs := {}
	for d in bani.param_defs():
		defs[str(d.get("key", ""))] = d
	for k in ["sigil_first", "sigil_interval", "sigil_radius", "sigil_life",
			"heal_interval", "heal_amount", "buff", "buff_linger", "slam_time",
			"pulse_interval", "pulse_damage", "pulse_range", "pulse_speed",
			"missile_count", "missile_curve", "missile_size"]:
		_check(defs.has(k), "参数面板里有 %s" % k)
	_check(not defs.has("sigil_max"), "数量上限那个参数已经删掉")
	_check(not defs.has("buff_stack"), "叠加开关已经删掉（现在恒定叠加）")

	# 余韵那个旋钮的默认值必须是 5 秒（用户原话「哪怕离开了也会吃到5秒」）
	_check(absf(float(bani.buff_linger) - 5.0) < 0.0001,
		"离阵余韵默认 5 秒（实 %.1f）" % bani.buff_linger)
	_check(int(defs.get("buff_linger", {}).get("min", -1)) == 0,
		"余韵能调到 0（想关掉也行）")

	# 0.8 这种小数必须能填进去：步长得比 0.5 细
	var ha_step: float = float(defs.get("heal_amount", {}).get("step", 1.0))
	_check(ha_step <= 0.1, "回血步长 %.2f，填 0.8 不会被吃成 1" % ha_step)
	_check(absf(snappedf(0.8, ha_step) - 0.8) < 0.0001, "0.8 吸附之后还是 0.8")

	print("\n—— 共 %d 条，失败 %d 条 ——" % [total, fails])
	if fails == 0:
		print("全部通过")
	else:
		print("⚠ 有 %d 条没过" % fails)

	bani = null
	ally = null
	foe = null
	quit()
