extends SceneTree

# 焰苇球回归自检：火路叠灼烧、爆炸按层数放大伤害与半径、
# ⚠ 爆炸后【不再清层】（2026-11-07 用户要求加强）、层数只由自然衰减归零、
# 撞人触发与冷却、范围判定、禁技拦截、参数兜底。
#
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_焰苇.gd"
#
# ⚠ 只造球、不走 main.start_battle()，不写用户真存档。

var fails := 0
var total := 0
var main = null
var f = null


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_焰苇_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


# 木桩：没有技能、不会动的球
func _plain(at: Vector2, team_i: int, r := 50.0, h := 400.0):
	var b = load("res://ball_base.gd").new()
	b.world = main
	b.pos = at
	b.team = team_i
	b.radius = r
	b.hp = h
	b.max_hp = h
	return b


# 造一颗干净的焰苇（不走开局流程，状态全清）
func _fresh() -> void:
	f = load("res://balls/fire.gd").new()
	f.world = main
	f.on_spawn()
	f.alive = true
	f.hp = f.max_hp
	f.pos = Vector2(400, 400)
	f.vel = Vector2.ZERO
	main.balls = [f]


func _run() -> void:
	await process_frame

	# ═══════════ ① 默认数值 ═══════════
	print("\n[①] 默认数值")
	_fresh()
	_check(f.display_name == "焰苇球", "球名 = 焰苇球")
	_check(absf(f.radius - 50.0) < 0.001 and absf(f.hp - 92.0) < 0.001, "半径 50 / 血量 92")
	_check(absf(f.contact_damage - 0.5) < 0.001, "本体碰撞伤害 0.5")
	_check(int(round(f.burn_max)) == 3 and absf(f.blast_dmg - 2.5) < 0.001
		and absf(f.blast_dmg_per - 1.0) < 0.001 and absf(f.blast_r - 90.0) < 0.001
		and absf(f.blast_r_per - 30.0) < 0.001 and absf(f.blast_cd - 0.8) < 0.001,
		"默认：3 层上限 / 伤害 2.5+1.0×层 / 半径 90+30×层 / 间隔 0.8")

	# ═══════════ ② 火路叠层 ═══════════
	print("\n[②] 火路：踩上去叠层，最多叠到上限")
	_fresh()
	var bait = _plain(Vector2(400, 400), 2)
	var far = _plain(Vector2(1300, 400), 2)
	main.balls = [f, bait, far]
	f.trail = [{"a": Vector2(240, 400), "b": Vector2(560, 400), "t": 0.0}]
	f._fire_t = 0.0
	f._tick_fire(0.3, 1.0)
	_check(bait.burn_stacks == 1, "踩一次火 → 1 层（实 %d）" % bait.burn_stacks)
	_check(far.burn_stacks == 0, "火路外的球不叠层（实 %d）" % far.burn_stacks)
	f._tick_fire(0.3, 1.0)
	f._tick_fire(0.3, 1.0)
	_check(bait.burn_stacks == 3, "连踩三次 → 3 层（实 %d）" % bait.burn_stacks)
	f._tick_fire(0.3, 1.0)
	_check(bait.burn_stacks == 3, "继续踩还是 3 层（burn_max 封顶）")

	# ═══════════ ③ 爆炸伤害与半径按层数放大 ═══════════
	print("\n[③] 爆炸：伤害与半径按层数放大")
	bait.hp = bait.max_hp
	f.blasts.clear()
	f.cd = 0.0
	var hp0: float = bait.hp
	f._blast(3, bait.pos)
	_check(absf((hp0 - bait.hp) - 5.5) < 0.001,
		"3 层 → 一发 5.5 伤害（实 %.2f）" % (hp0 - bait.hp))
	var r_used: float = 0.0
	if f.blasts.size() == 1:
		r_used = float(f.blasts[0]["r"])
	_check(f.blasts.size() == 1 and absf(r_used - 180.0) < 0.001,
		"3 层 → 半径 180（实 %.0f）" % r_used)

	# ═══════════ ④ ⚠ 本次改动：爆炸后不清层 ═══════════
	print("\n[④] ⚠ 爆炸后不再清层")
	_check(bait.burn_stacks == 3, "炸完 3 层原样留着（实 %d）" % bait.burn_stacks)
	_check(absf(bait.burn_power - 0.1) < 0.001 and absf(bait.burn_keep - 3.5) < 0.001,
		"层数的「每次掉血 / 能烧多久」没被抹掉")
	_check(bait.burn_decay_t > 0.0, "衰减计时还在跑（%.2f 秒）" % bait.burn_decay_t)

	# 同一层数还能接着炸
	f.cd = 0.0
	hp0 = bait.hp
	f._blast(3, bait.pos)
	_check(absf((hp0 - bait.hp) - 5.5) < 0.001,
		"同一层数再炸一次照样 5.5（实 %.2f）" % (hp0 - bait.hp))
	_check(bait.burn_stacks == 3 and f.blasts.size() == 2, "再炸完层数仍是 3、特效 2 条")

	# ═══════════ ⑤ 撞人触发与冷却 ═══════════
	print("\n[⑤] 撞人触发与冷却")
	f.cd = 0.0
	var n0: int = f.blasts.size()
	f.on_contact(bait)
	_check(f.blasts.size() == n0 + 1, "撞上带层的球就炸（层数仍是 3）")
	f.on_contact(bait)
	_check(f.blasts.size() == n0 + 1, "冷却内再撞不重复炸（间隔 0.8）")
	_check(bait.burn_stacks == 3, "撞完层数还在（不会再被冲掉）")

	# ═══════════ ⑤b 内置 0.8 秒硬下限 ═══════════
	# 用户 2026-11-13：「焰苇球的碰撞爆炸弄一个内置cd，0.8s」
	# 参数面板只能把它调久，调不到 0.8 以下 —— 存档里留着的旧值也要被兜住
	print("\n[⑤b] 碰撞爆炸内置 0.8 秒 CD")
	_check(absf(f.blast_cd - 0.8) < 0.001, "默认间隔 0.8 秒")
	_check(absf(f.BLAST_CD_BUILTIN - 0.8) < 0.001, "内置常量 BLAST_CD_BUILTIN = 0.8")

	# 模拟「老存档里 blast_cd = 0.05」：直接写小值，看炸完的冷却还是不是 0.8
	f.blast_cd = 0.05
	f.cd = 0.0
	var m0: int = f.blasts.size()
	f.on_contact(bait)
	_check(f.blasts.size() == m0 + 1, "参数写成 0.05 也照样能炸第一次")
	_check(absf(f.cd - 0.8) < 0.001, "炸完冷却 = 0.80（硬下限兜住参数，实 %.2f）" % f.cd)

	# 冷却走 0.78 秒：还不许炸
	var walked := 0.0
	while walked < 0.779:
		f.cd = maxf(0.0, f.cd - 0.01)
		walked += 0.01
	_check(f.cd > 0.0, "走了 0.78 秒还在冷却（剩 %.2f）" % f.cd)
	f.on_contact(bait)
	_check(f.blasts.size() == m0 + 1, "0.78 秒时撞上去不炸")

	# 冷却走完：立刻能炸
	f.cd = 0.0
	f.on_contact(bait)
	_check(f.blasts.size() == m0 + 2, "冷却走完再撞就炸")

	# 参数往大调：应当按参数走（只能变久，不能变短）
	f.blast_cd = 2.0
	f.cd = 0.0
	f.on_contact(bait)
	_check(absf(f.cd - 2.0) < 0.001, "参数调大到 2.0 就按 2.0 走（实 %.2f）" % f.cd)
	f.blast_cd = 0.8

	# 面板下限也锁在 0.8
	var cd_min := -1.0
	var cd_label := ""
	for it in f.param_defs():
		if str(it.get("key", "")) == "blast_cd":
			cd_min = float(it["min"])
			cd_label = str(it["label"])
	_check(absf(cd_min - 0.8) < 0.001, "面板最小值锁在 0.8（实 %.2f）" % cd_min)
	_check(cd_label.find("0.8") >= 0, "面板标题写明内置 0.8 秒：%s" % cd_label)

	# 图鉴也同步说明了
	var has_cd_note := false
	for p in f.codex_points():
		if str(p).find("0.8") >= 0:
			has_cd_note = true
	_check(has_cd_note, "图鉴要点里写了 0.8 秒冷却")

	# 实战口径：贴脸每帧都撞，连撞 3 秒 —— 0.8 秒一刀，最多炸 4 下
	# （t=0 / 0.8 / 1.6 / 2.4 各一次；以前 0.1 秒一刀能炸 30 下）
	f.blast_cd = 0.8
	f.cd = 0.0
	var n_before: int = f.blasts.size()
	var t := 0.0
	while t < 3.0:
		f.on_contact(bait)
		f.cd = maxf(0.0, f.cd - 1.0 / 60.0)
		t += 1.0 / 60.0
	var fired: int = f.blasts.size() - n_before
	_check(fired >= 3 and fired <= 4,
		"贴脸猛撞 3 秒共炸 %d 下（0.8 秒一刀，应在 3~4）" % fired)

	# ═══════════ ⑥ 波及范围 ═══════════
	print("\n[⑥] 波及范围：范围内不清层、范围外不受影响")
	var near = _plain(bait.pos + Vector2(40, 0), 2)
	var out = _plain(bait.pos + Vector2(900, 0), 2)
	near.add_burn(2, 0.1, 3.5, f, 3)
	out.add_burn(2, 0.1, 3.5, f, 3)
	main.balls = [f, bait, near, out]
	f.cd = 0.0
	f._blast(3, bait.pos)          # 半径 180，near 距 40 在范围内
	_check(near.burn_stacks == 2, "被波及的另一个敌人层数也不清（实 %d）" % near.burn_stacks)
	_check(near.hp < near.max_hp, "范围内的敌人吃到爆炸伤害")
	_check(absf(out.hp - out.max_hp) < 0.001 and out.burn_stacks == 2,
		"范围外：不掉血、也不清层")

	# ═══════════ ⑦ 禁技拦截 ═══════════
	print("\n[⑦] 被压制（禁技）期间撞上来不炸")
	f.cd = 0.0
	bait.burn_stacks = 3
	f.silence(1.0)
	n0 = f.blasts.size()
	f.on_contact(bait)
	_check(f.blasts.size() == n0, "禁技期间撞带层的人不炸")
	f.unsilence()
	f.cd = 0.0
	f.on_contact(bait)
	_check(f.blasts.size() == n0 + 1, "解封后立刻能炸")

	# ═══════════ ⑧ 层数仍会自然退掉 ═══════════
	print("\n[⑧] 层数只由自然衰减归零")
	_fresh()
	var b2 = _plain(Vector2(400, 400), 2)
	main.balls = [f, b2]
	b2.add_burn(2, 0.1, 0.2, f, 3)
	_check(b2.burn_stacks == 2, "先有 2 层")
	# ⚠ 这里直接推球自己的 update，不走 main 的碰撞：
	#   一走碰撞就会触发爆炸，虽然不清层，但血量掉得没必要
	for _i in 30:
		b2.update(1.0 / 60.0)
	_check(b2.burn_stacks == 0, "两层各烧 0.2 秒后自己退到 0（实 %d）" % b2.burn_stacks)

	# ═══════════ ⑨ 参数兜底 ═══════════
	print("\n[⑨] 参数兜底：每层加伤调 0")
	_fresh()
	bait = _plain(Vector2(400, 400), 2)
	main.balls = [f, bait]
	bait.add_burn(3, 0.1, 3.5, f, 3)
	f.blast_dmg_per = 0.0
	f.cd = 0.0
	hp0 = bait.hp
	f._blast(3, bait.pos)
	_check(absf((hp0 - bait.hp) - 2.5) < 0.001,
		"每层加成调 0 → 3 层也只打 2.5（实 %.2f）" % (hp0 - bait.hp))
	_check(bait.burn_stacks == 3, "调成 0 也照样不清层")

	# 收尾
	print("")
	if fails == 0:
		print("✅ 焰苇球自检全绿：%d/%d" % [total - fails, total])
	else:
		print("❌ 焰苇球自检失败 %d 条（共 %d 条）" % [fails, total])
	quit(0 if fails == 0 else 1)
