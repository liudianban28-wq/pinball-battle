extends SceneTree

# 法战球回归自检：不开窗口，直接造球手动推帧。
# 验的是「两个攻击模组各自的触发条件 / 互相排斥 / 刺拳四招的判定形状 /
#         屏障的几何判定 / 四种名单内弹体被拦 / 名单外不拦」，不看像素。
#
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_法战.gd"
#
# ⚠ 只造球、不走 main.start_battle()，所以整个脚本一条存档都不写。
#   但 save_path 还是照样改掉 —— 万一将来有人往这里面加了场景加载，
#   也不至于顺手把用户的真存档写掉。
#
# ⚠ 2026-10-31 改过触发口径：屏障斩不再「有人贴脸就砍」，
#   改成「名单里的可阻挡物靠近并进入 trigger_range 才挥」。
#   旧的 near_range 参数已删除，任何断言都不许再引用它。

var fails := 0
var total := 0
var main = null
var mage = null
var MV: Array = []          # 刺拳四招的数据表（直接取脚本常量，别在这里抄一份）


func _mark(cond: bool) -> String:
	return "✅" if cond else "❌"


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % [_mark(cond), label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_法战_roster.json"   # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


# 一帧：跟 main.gd 的 _physics_process 保持同样顺序 ——
# 先把所有球的加伤标记清零，再让球自己去写
func _tick(dt: float) -> void:
	main.game_time += dt
	for b in main.balls:
		b.dmg_bonus = 0.0
		b.buff_src = null
	mage.update(dt)


func _tick_many(n: int) -> void:
	for _i in n:
		_tick(1.0 / 60.0)


# 造一个「白板靶子」：没有任何特殊行为，血量就是血量，方便断言精确数值
func _plain(at: Vector2, team_i: int):
	var b = load("res://ball_base.gd").new()
	b.world = main
	b.pos = at
	b.team = team_i
	return b


# 造一颗「朝法战球飞来」的班尼火球（只是数据，不会自己动 —— 我们不推 bani.update）
func _threat_ball(bolt_pos: Vector2, bolt_vel: Vector2, team_i: int):
	var b = load("res://balls/bani.gd").new()
	b.world = main
	b.team = team_i
	b.pos = Vector2(90.0, 400.0)          # 球本体丢在远处，别掺和判定
	b.on_spawn()
	b.bolts.clear()
	b.booms.clear()
	b.bolts.append({
		"p": bolt_pos, "v": bolt_vel, "trav": 0.0, "ang": 0.0,
		"dmg": 2.0, "tgt": null, "delay": 0.0, "sent": true,
		"turn": 3.0, "hold": 0.0, "age": 0.0,
	})
	return b


# 在「相对球心的某个角度 / 距离」放一个靶子，然后用某一招打它一次，返回剩余血量
func _swing_at(mi: int, ang_deg: float, dist: float) -> float:
	var t = _plain(mage.pos + Vector2(dist, 0.0).rotated(deg_to_rad(ang_deg)), 2)
	main.balls = [t]
	mage._strike_damage({"mi": mi, "t": 0.0, "ang": 0.0, "hit": false}, MV[mi])
	return t.hp


func _run() -> void:
	await process_frame

	# ═══════════ ① 基础 ═══════════
	mage = load("res://balls/mage_knight.gd").new()
	mage.world = main
	mage.team = 1
	mage.pos = Vector2(400, 400)
	mage.vel = Vector2.ZERO
	main.balls = [mage]
	mage.on_spawn()
	MV = mage.get_script().get_script_constant_map()["MOVES"]

	_check(mage.display_name == "法战球", "球名 = %s" % mage.display_name)
	_check(mage.has_method("barrier_hit") and mage.has_method("barrier_up"),
		"屏障对外提供 barrier_hit / barrier_up（main 靠这两个接口拦弹）")
	_check(is_equal_approx(mage.cd_t, 0.0), "开局冷却已好（第一下就能挥）")
	_check(not mage.barrier_up(), "开局没有屏障")
	_check(mage.get("near_range") == null,
		"near_range 参数已经删干净了（屏障不再靠「有人贴脸」触发）")
	_check(MV.size() == 4, "刺拳四招的数据表齐了（%d 招）" % MV.size())

	# ═══════════ ② 没威胁、敌人又远 → 什么都别干 ═══════════
	var far = _plain(Vector2(3000, 3000), 2)
	main.balls = [mage, far]
	_tick_many(30)
	_check(mage.swings == 0, "没有任何威胁、敌人又在远处：不挥剑（挥了 %d 次）" % mage.swings)
	_check(mage.combos == 0 and mage.punching == 0, "也不出拳（出拳 %d 套）" % mage.combos)

	# ═══════════ ③ 敌人靠近 → 发动连续刺拳，而且不立屏障 ═══════════
	mage.on_spawn()
	mage.pos = Vector2(400, 400)
	# ⚠ 站得够近：四招里最矮的是回旋斩（reach 64×1.5 + 球半径），远了它会打空
	var foe = _plain(mage.pos + Vector2(120.0, 0.0), 2)
	main.balls = [mage, foe]
	_tick(1.0 / 60.0)
	_check(mage.combos == 1, "敌人进入 punch_range → 发动一套连续刺拳")
	_check(mage.punching == mage.punch_count,
		"这一套排了 %d 拳（punch_count）" % mage.punching)
	_check(mage.swings == 0 and not mage.barrier_up(),
		"敌人只是靠近，屏障斩【不】触发（挥了 %d 次）" % mage.swings)

	# ═══════════ ④ 一套打满 punch_count 拳 ═══════════
	var cast0: int = mage.skill_cast
	var hp0: float = foe.hp
	_tick_many(60)                                   # 1 秒：一套 6 拳早打完了
	_check(mage.skill_cast == cast0 + mage.punch_count,
		"一套正好打出 %d 拳（记了 %d 次发动）" % [mage.punch_count, mage.skill_cast - cast0])
	_check(absf(hp0 - foe.hp - mage.punch_damage * mage.punch_count) < 0.001,
		"6 拳各吃一次 punch_damage（%.1f → %.1f）" % [hp0, foe.hp])
	_check(mage.combos == 1, "1 秒内只打一套（两套之间要停 %.1f 秒）" % mage.punch_combo_gap)

	# 命中帧必须落在招式播完之前，否则永远打不到
	for i in MV.size():
		_check(mage.strike_impact_time(MV[i]) < mage.strike_life(MV[i]),
			"招式 %d 的命中帧在播完之前（%.3f < %.3f 秒）" % [
				i, mage.strike_impact_time(MV[i]), mage.strike_life(MV[i])])

	# ═══════════ ⑤ 招式序列：随机、不连着重样、四招都出得来 ═══════════
	mage.strikes.clear()
	var seq: Array = []
	for _i in 60:
		mage._throw_strike()
	for s in mage.strikes:
		seq.append(int(s["mi"]))
	_check(seq.size() == 60, "每次出拳都记一条招式（%d 条）" % seq.size())
	var repeat := 0
	for i in range(1, seq.size()):
		if seq[i] == seq[i - 1]:
			repeat += 1
	_check(repeat == 0, "连着两下不会是同一招（重复 %d 次）" % repeat)
	var seen := {}
	for mi in seq:
		seen[mi] = true
	_check(seen.size() == MV.size(), "四招都会出（出现过 %d 种）" % seen.size())

	# ═══════════ ⑥ 四招各自的判定形状 ═══════════
	mage.on_spawn()
	mage.pos = Vector2(400, 400)
	mage.punch_scale = 1.5
	# 够到距离直接从数据表读，别在这里抄死数字（改数据不用改断言）
	var r_th: float = float(MV[0]["reach"]) * mage.punch_scale
	var r_up: float = float(MV[1]["reach"]) * mage.punch_scale
	var r_sp: float = float(MV[2]["reach"]) * mage.punch_scale
	var r_fl: float = float(MV[3]["reach"]) * mage.punch_scale

	# 突刺：窄、长（半角 14°）
	_check(_swing_at(0, 0.0, r_th * 0.9) < 100.0,
		"突刺：正前方 %.0f 打得到（够到 %.0f）" % [r_th * 0.9, r_th])
	_check(_swing_at(0, 40.0, r_th * 0.9) == 100.0, "突刺：偏 40° 打不到（半角只有 14°）")
	_check(_swing_at(0, 0.0, r_th + 150.0) == 100.0,
		"突刺：超出够到距离（%.0f）打不到" % r_th)

	# 上勾：短、宽（半角 42°）
	_check(_swing_at(1, 20.0, r_up * 0.9) < 100.0, "上勾：偏 20° 也打得到（半角 42°，宽）")
	_check(_swing_at(1, 70.0, r_up * 0.9) == 100.0, "上勾：偏 70° 打不到")
	_check(_swing_at(1, 0.0, r_up + 150.0) == 100.0,
		"上勾：超出够到距离（%.0f）打不到" % r_up)

	# 回旋斩：全向（半角 180°），但是四招里够得最近的
	_check(_swing_at(2, 170.0, r_sp * 0.9) < 100.0, "回旋斩：身后 170° 也扫得到（全向）")
	_check(_swing_at(2, 180.0, r_sp * 0.9) < 100.0, "回旋斩：正后方 180° 照样扫得到")
	_check(_swing_at(2, 0.0, r_sp + 150.0) == 100.0,
		"回旋斩：超出够到距离（%.0f）打不到" % r_sp)

	# 连刺：中距、偏窄（半角 30°）
	_check(_swing_at(3, 15.0, r_fl * 0.9) < 100.0, "连刺：偏 15° 打得到")
	_check(_swing_at(3, 55.0, r_fl * 0.9) == 100.0, "连刺：偏 55° 打不到")

	# 友方不吃刺拳（无友伤）
	var mate = _plain(mage.pos + Vector2(120.0, 0.0), 1)
	main.balls = [mate]
	mage._strike_damage({"mi": 0, "t": 0.0, "ang": 0.0, "hit": false}, MV[0])
	_check(is_equal_approx(mate.hp, 100.0), "同队的队友不挨拳（无友伤）")

	# ═══════════ ⑦ 每拳伤害 / 命中率记账 ═══════════
	var t1 = _plain(mage.pos + Vector2(120.0, 0.0), 2)
	var t2 = _plain(mage.pos + Vector2(150.0, 0.0), 2)
	main.balls = [t1, t2]
	var hit0: int = mage.skill_hit
	mage._strike_damage({"mi": 0, "t": 0.0, "ang": 0.0, "hit": false}, MV[0])
	_check(is_equal_approx(t1.hp, 100.0 - mage.punch_damage),
		"每拳伤害 = punch_damage（%.1f）" % mage.punch_damage)
	_check(mage.skill_hit == hit0 + 1,
		"一拳扫到两个人也只记一次命中（%d → %d）" % [hit0, mage.skill_hit])

	# ═══════════ ⑧ 命中反馈：打击特效落在目标身上，parry / hit-spark 混用 ═══════════
	mage.hits.clear()
	var tgt = _plain(mage.pos + Vector2(130.0, 0.0), 2)
	main.balls = [tgt]
	mage._strike_damage({"mi": 0, "t": 0.0, "ang": 0.0, "hit": false}, MV[0])
	_check(mage.hits.size() == 1, "打中就爆一朵打击特效")
	if mage.hits.size() == 1:
		_check((mage.hits[0]["p"] as Vector2).is_equal_approx(tgt.pos),
			"打击特效就落在被打的那个球身上")
	# 打空不该有特效
	mage.hits.clear()
	main.balls = [far]
	mage._strike_damage({"mi": 0, "t": 0.0, "ang": 0.0, "hit": false}, MV[0])
	_check(mage.hits.is_empty(), "打空了不爆特效")
	# 两种素材是混着放的
	mage.hits.clear()
	for _i in 80:
		mage._spawn_impact(mage.pos, 0.0)
	var has_parry := false
	var has_spark := false
	for h in mage.hits:
		if bool(h["parry"]):
			has_parry = true
		else:
			has_spark = true
	_check(has_parry and has_spark, "parry 和 hit-spark 两种打击特效都会用到")
	mage.hits.clear()

	# ═══════════ ⑨ punch_scale 绑定判定范围（一个旋钮管两边） ═══════════
	mage.punch_scale = 1.5
	var r15: float = float(MV[0]["reach"]) * mage.punch_scale
	_check(_swing_at(0, 0.0, 300.0) == 100.0,
		"punch_scale 1.5：300 距离的敌人够不到（够到 %.0f）" % r15)
	mage.punch_scale = 3.0
	_check(_swing_at(0, 0.0, 300.0) < 100.0,
		"punch_scale 调到 3.0：同样的距离就打得到了（贴图也一起放大）")
	mage.punch_scale = 1.5

	# ═══════════ ⑩ 互斥 A：屏障在场时打不出拳 ═══════════
	mage.on_spawn()
	mage.pos = Vector2(400, 400)
	var foe_a = _plain(mage.pos + Vector2(160.0, 0.0), 2)
	main.balls = [mage, foe_a]
	mage.barrier_t = 5.0
	mage.barrier_ang = 0.0
	var cast_a: int = mage.skill_cast                   # skill_cast 是累计值，取基线
	_tick_many(30)
	_check(mage.combos == 0 and mage.skill_cast == cast_a,
		"屏障在场 → 敌人贴到脸上也不出拳（%d 套 / 多打了 %d 拳）" % [
			mage.combos, mage.skill_cast - cast_a])

	# ═══════════ ⑪ 连斩期间来了可阻挡物 → 立刻收招切屏障斩 ═══════════
	mage.on_spawn()
	mage.pos = Vector2(400, 400)
	var foe_b = _plain(mage.pos + Vector2(160.0, 0.0), 2)
	main.balls = [mage, foe_b]
	_tick(1.0 / 60.0)                                  # 先让连斩开起来
	_check(mage.punching > 0, "连斩已经开起来了（还剩 %d 拳）" % mage.punching)
	# 连斩进行中，才有东西朝她飞过来
	var threat_b = _threat_ball(mage.pos + Vector2(60.0, 0.0), Vector2(-500.0, 0.0), 3)
	main.balls = [mage, foe_b, threat_b]
	var cast_b: int = mage.skill_cast
	_tick(1.0 / 60.0)
	_check(mage.swings == 1, "连斩期间有可阻挡物来袭 → 立刻斩出屏障斩（挥了 %d 次）" % mage.swings)
	_check(mage.punching == 0, "这一套拳当场收掉（还剩 %d 拳）" % mage.punching)
	_check(mage.barrier_up(), "屏障立起来了（还剩 %.2f 秒）" % mage.barrier_t)
	_check(mage.skill_cast - cast_b == 1, "只多记了一次发动（收招不额外记账）")

	# 屏障期间哪怕敌人还贴着，也不能再连斩
	var cast_b2: int = mage.skill_cast
	_tick_many(60)
	_check(mage.combos == 1 and mage.skill_cast == cast_b2,
		"屏障斩期间不能连斩（多打了 %d 拳）" % (mage.skill_cast - cast_b2))
	_check(mage.barrier_up(), "1 秒后屏障还立着")

	# ═══════════ ⑪b 屏障在冷却时，连斩不会被打断（挡不住就别断） ═══════════
	mage.on_spawn()
	mage.pos = Vector2(400, 400)
	var foe_b2 = _plain(mage.pos + Vector2(160.0, 0.0), 2)
	main.balls = [mage, foe_b2]
	mage.cd_t = 5.0                                    # 屏障还在冷却
	_tick(1.0 / 60.0)
	var punch_before: int = mage.punching
	var threat_b2 = _threat_ball(mage.pos + Vector2(60.0, 0.0), Vector2(-500.0, 0.0), 3)
	main.balls = [mage, foe_b2, threat_b2]
	_tick_many(20)
	_check(mage.punching > 0 and mage.punching < punch_before,
		"屏障冷却中 → 连斩照打不受影响（%d 拳 → 还剩 %d 拳）" % [punch_before, mage.punching])
	_check(mage.swings == 0, "冷却没好的时候不会去挥屏障（挥了 %d 次）" % mage.swings)

	# ═══════════ ⑫ 可阻挡物进入格挡范围 → 屏障斩 + 扇形命中 ═══════════
	mage.on_spawn()
	mage.pos = Vector2(400, 400)
	var foe_c = _plain(mage.pos + Vector2(200.0, 0.0), 2)
	var threat_c = _threat_ball(mage.pos + Vector2(60.0, 0.0), Vector2(-500.0, 0.0), 3)
	main.balls = [mage, foe_c, threat_c]
	var hp_c: float = foe_c.hp
	_tick(1.0 / 60.0)
	_check(mage.swings == 1, "可阻挡物飞进格挡范围 → 挥出屏障斩")
	_check(mage.combos == 0, "同一帧不会既挥剑又出拳（屏障斩优先）")
	_check(mage.barrier_up(), "屏障立起来了（还剩 %.2f 秒）" % mage.barrier_t)
	_check(absf(wrapf(mage.barrier_ang, -PI, PI)) < 0.001,
		"屏障朝【来袭那一发】的方向（%.1f°，火球在正右方）" % rad_to_deg(mage.barrier_ang))
	_check(foe_c.hp < hp_c, "扇形里的敌人吃到斩击（%.1f → %.1f）" % [hp_c, foe_c.hp])
	_check(is_equal_approx(hp_c - foe_c.hp, mage.slash_damage),
		"斩击伤害 = slash_damage（%.1f）" % mage.slash_damage)
	_check(mage.cd_t > 7.0, "冷却开始走了（%.1f 秒）" % mage.cd_t)

	# ═══════════ ⑬ 屏障还在 / 冷却没走完 → 都挥不出第二下 ═══════════
	var sw0: int = mage.swings
	_tick_many(118)                                    # 屏障还在（不到 2 秒）
	_check(mage.barrier_up(), "1.97 秒时屏障还立着")
	_check(mage.swings == sw0, "屏障还在期间再有东西飞来也挥不出第二下")
	_tick_many(8)
	_check(not mage.barrier_up(), "屏障 2 秒后自己消失")
	_tick_many(60)
	_check(mage.swings == sw0, "冷却期间（还剩 %.1f 秒）照样挥不出来" % mage.cd_t)

	# ═══════════ ⑭ 扇形命中：身后不吃、友方不吃、超距不吃 ═══════════
	mage.cd_t = 0.0
	mage.barrier_t = 0.0
	mage.combo_t = 999.0                               # 别让刺拳模组掺进来
	var front = _plain(mage.pos + Vector2(200.0, 0.0), 2)
	var back = _plain(mage.pos + Vector2(-200.0, 0.0), 2)
	var mate2 = _plain(mage.pos + Vector2(180.0, 18.0), 1)     # 同队
	main.balls = [mage, front, back, mate2]
	mage._hit_fan(0.0)
	_check(front.hp < 100.0, "身前（0°）的敌人被斩中")
	_check(is_equal_approx(back.hp, 100.0), "身后（180°）的敌人不挨打")
	_check(is_equal_approx(mate2.hp, 100.0), "同队的队友不挨打（无友伤）")

	var too_far = _plain(mage.pos + Vector2(mage.swing_range + 120.0, 0.0), 2)
	main.balls = [mage, too_far]
	mage._hit_fan(0.0)
	_check(is_equal_approx(too_far.hp, 100.0), "超出 swing_range 的敌人不挨打")

	# ═══════════ ⑮ 屏障几何：只在「扇形内 + 半径上」挡 ═══════════
	main.balls = [mage]
	mage.barrier_t = 2.0
	mage.barrier_ang = 0.0
	mage.prev_pos = mage.pos                 # 别让前几组残留的位移掺进来
	var p: Vector2 = mage.pos
	var hit = main.barrier_block(p + Vector2(200, 0), p + Vector2(40, 0))
	_check(hit != null, "从外往里飞、正对着屏障 → 被挡住")
	if hit != null:
		_check(absf(hit.distance_to(p) - mage.barrier_radius_now()) < 1.5,
			"挡在屏障弧上（离球心 %.1f，配置 %.1f）" % [
				hit.distance_to(p), mage.barrier_radius_now()])
	_check(main.barrier_block(p + Vector2(-40, 0), p + Vector2(-200, 0)) == null,
		"反方向（背面）不挡")
	_check(main.barrier_block(p + Vector2(0, -200), p + Vector2(0, -40)) == null,
		"正上方 90° 不挡（张角 %.0f° = ±%.0f°）" % [mage.barrier_arc, mage.barrier_arc * 0.5])
	_check(main.barrier_block(p + Vector2(200, 40), p + Vector2(60, 12)) != null,
		"偏 11° 仍然在扇形里 → 挡")

	# ── 2026-10-31 「漏子弹」修复：起点已经落在屏障内侧也要挡
	#   线段的「进入点」在过去，两个根都落在 [0,1] 之外，老写法判不出来 → 眼睁睁挨打
	var rr: float = mage.barrier_radius_now()
	var inside_hit = main.barrier_block(
		p + Vector2(rr * 0.5, 0), p + Vector2(rr * 0.2, 0))
	_check(inside_hit != null, "起点已经在屏障内侧、还朝球心飞 → 照样挡住（老写法会漏）")
	if inside_hit != null:
		_check((inside_hit as Vector2).is_equal_approx(p + Vector2(rr * 0.5, 0)),
			"挡在它自己所在的那一点（弹体进圈的位置）")
	# 同一个位置，但角度在张角缺口外 → 不该挡（那是从缺口绕进来的）
	_check(main.barrier_block(p + Vector2(0, rr * 0.5), p + Vector2(0, rr * 0.2)) == null,
		"内侧、但在张角缺口（90°）外 → 不挡")
	# 已经在圈内、正在【往外】飞的：不该再被吃一次
	_check(main.barrier_block(p + Vector2(rr * 0.5, 0), p + Vector2(rr * 1.2, 0)) == null,
		"已经在圈内、往外飞 → 不再拦（不然会在屏障外壁莫名其妙炸）")
	# 从外往里但方向背离 → 不拦
	_check(main.barrier_block(p + Vector2(rr * 2.0, 0), p + Vector2(rr * 3.0, 0)) == null,
		"线段朝外背离球心 → 不拦")

	# ── 球自己前冲把屏障推过去，弹体「被动」进圈也要挡
	#   用户原话：「包括慢的，自己迎着子弹就会受到伤害」
	mage.prev_pos = p + Vector2(20.0, 0)          # 上一帧自己还在右边 20px（= 朝左迎着冲）
	var rr3: float = mage.barrier_radius_now()
	_check(main.barrier_block(p + Vector2(rr3 + 10.0, 0), p + Vector2(rr3 + 2.0, 0)) != null,
		"自己往子弹上冲、把它「包」进屏障里 → 也算挡住（当前圆心算是圈外）")
	mage.prev_pos = p

	mage.barrier_t = 0.0
	_check(main.barrier_block(p + Vector2(200, 0), p + Vector2(40, 0)) == null,
		"屏障没了就挡不住")

	# ═══════════ ⑯ 生效半径 = 贴图大小（一个旋钮管两边） ═══════════
	var r0: float = float(mage.get_script().get_script_constant_map()["FX_R0"])
	_check(is_equal_approx(mage.barrier_radius_now(), r0 * mage.barrier_scale),
		"生效半径 = 贴图基准半径 %.1f × 屏障大小 %.1f = %.1f（绑定）" % [
			r0, mage.barrier_scale, mage.barrier_radius_now()])
	var r_before: float = mage.barrier_radius_now()
	mage.barrier_scale = 4.0
	_check(mage.barrier_radius_now() > r_before * 1.3,
		"把「屏障大小」调大 → 生效半径跟着变大（%.1f → %.1f）" % [
			r_before, mage.barrier_radius_now()])
	_check(is_equal_approx(mage.fan_reach(), maxf(mage.swing_range, mage.barrier_radius_now())),
		"斩击够到距离跟着屏障走（%.1f）" % mage.fan_reach())
	mage.barrier_scale = 2.8

	# ═══════════ ⑰ 屏障会转向最近的威胁 ═══════════
	main.balls = [mage]
	mage.barrier_t = 2.0
	mage.barrier_ang = 0.0
	var below = _plain(mage.pos + Vector2(0.0, 300.0), 2)     # 正下方 90°
	main.balls = [mage, below]
	_tick_many(30)                                             # 0.5 秒，300°/s 足够转 90°
	_check(absf(wrapf(mage.barrier_ang - PI * 0.5, -PI, PI)) < 0.06,
		"屏障自动转向最近的敌人（%.1f°，应该在 90°）" % rad_to_deg(mage.barrier_ang))
	below.pos = mage.pos + Vector2(-300.0, 0.0)                # 换到正左
	_tick_many(40)
	_check(absf(wrapf(absf(mage.barrier_ang) - PI, -PI, PI)) < 0.06,
		"敌人换位置 → 屏障继续跟过去（%.1f°，应该在 ±180°）" % rad_to_deg(mage.barrier_ang))
	mage.barrier_t = 0.0

	# ═══════════ ⑱ 挡下东西会迸火花，且做了节流 ═══════════
	main.balls = [mage]
	mage.sparks.clear()
	mage.spark_gate = 0.0
	mage.barrier_t = 2.0
	mage.barrier_ang = 0.0
	main.barrier_block(p + Vector2(200, 0), p + Vector2(40, 0))
	_check(mage.sparks.size() == 1, "挡下一发 → 迸一朵火花")
	main.barrier_block(p + Vector2(200, 0), p + Vector2(40, 0))
	_check(mage.sparks.size() == 1, "同一瞬间再挡一下不叠加（节流 0.07 秒）")
	_tick_many(6)                                              # 0.1 秒 > 节流时间
	main.barrier_block(p + Vector2(200, 0), p + Vector2(40, 0))
	_check(mage.sparks.size() == 2, "过了节流时间再挡 → 又迸一朵")
	_check(mage.sparks[0]["p"] is Vector2, "火花记的是屏障上的命中点（给绘制用）")
	mage.barrier_t = 0.0
	mage.sparks.clear()
	mage.spark_gate = 0.0

	# ═══════════ ⑲ 屏障持续期间的流动感强度（三段渐变） ═══════════
	main.balls = [mage]
	mage.fx_t = -1.0
	_check(is_equal_approx(mage._flow_gain(), 0.0), "没在播特效 → 流动感 0")
	mage.fx_t = 0.10                                   # 形成段中间
	var g_form: float = mage._flow_gain()
	_check(g_form > 0.0 and g_form < 1.0, "形成段：流动感渐入（%.2f）" % g_form)
	mage.fx_t = 1.0                                    # 定格期间
	_check(is_equal_approx(mage._flow_gain(), 1.0), "定格期间：流动感满值（1.00）")
	mage.fx_t = mage._hold_until() + 0.9               # 散场段中间
	var g_fade: float = mage._flow_gain()
	_check(g_fade > 0.0 and g_fade < 1.0, "散场段：流动感渐出（%.2f）" % g_fade)
	mage.fx_t = 1.0
	mage.flow_strength = 0.0
	_check(is_equal_approx(mage._flow_gain(), 0.0), "流动感强度调 0 → 完全关掉")
	mage.flow_strength = 1.0
	mage.fx_t = -1.0

	# ═══════════ ⑳ 班尼火球：撞上屏障就炸在屏障上 ═══════════
	var bani = load("res://balls/bani.gd").new()
	bani.world = main
	bani.team = 3
	bani.pos = Vector2(90.0, 400.0)
	bani.on_spawn()
	main.balls = [mage, bani]
	mage.pos = Vector2(400, 400)
	mage.hp = 90.0
	mage.alive = true
	mage.barrier_t = 2.0
	mage.barrier_ang = PI                     # 屏障朝左 = 迎着火球来的方向

	var hp_before: float = mage.hp
	bani.bolts.clear()
	bani.booms.clear()
	bani.bolts.append({
		"p": Vector2(150, 400), "v": Vector2(500, 0), "trav": 0.0, "ang": 0.0,
		"dmg": 2.0, "tgt": null, "delay": 0.0, "sent": true,
		"turn": 3.0, "hold": 0.0, "age": 0.0,
	})
	for _i in 40:
		bani._update_bolts(1.0 / 60.0)
		if bani.bolts.is_empty():
			break
	_check(bani.bolts.is_empty(), "火球撞上屏障就没了（不穿过去）")
	_check(bani.booms.size() > 0, "在屏障上炸了一下（%d 次爆炸）" % bani.booms.size())
	if bani.booms.size() > 0:
		var bp: Vector2 = bani.booms[0]["p"]
		_check(absf(bp.distance_to(mage.pos) - mage.barrier_radius_now()) < 3.0,
			"炸点就在屏障弧上（离球心 %.1f）" % bp.distance_to(mage.pos))
	_check(is_equal_approx(mage.hp, hp_before), "法战球一点血都没掉（%.1f）" % mage.hp)

	# 屏障撤掉 → 同一发火球就打得中了
	mage.barrier_t = 0.0
	bani.bolts.clear()
	bani.booms.clear()
	bani.bolts.append({
		"p": Vector2(150, 400), "v": Vector2(500, 0), "trav": 0.0, "ang": 0.0,
		"dmg": 2.0, "tgt": null, "delay": 0.0, "sent": true,
		"turn": 3.0, "hold": 0.0, "age": 0.0,
	})
	for _i in 60:
		bani._update_bolts(1.0 / 60.0)
		if bani.bolts.is_empty():
			break
	_check(mage.hp < hp_before, "没屏障时同一发火球打得到（%.1f）" % mage.hp)

	# ═══════════ ㉑ 霰弹：撞上屏障就被吃掉 ═══════════
	var sg = load("res://balls/shotgun.gd").new()
	sg.world = main
	sg.team = 3
	sg.pos = Vector2(90.0, 400.0)
	sg.pellet_range_mult = 20.0
	main.balls = [mage, sg]
	mage.hp = 90.0
	mage.barrier_t = 2.0
	mage.barrier_ang = PI
	sg.pellets.clear()
	sg.pellets.append({"pos": Vector2(150, 400), "dir": Vector2(1, 0), "trav": 0.0, "sid": 0})
	for _i in 60:
		sg._update_pellets(1.0 / 60.0)
		if sg.pellets.is_empty():
			break
	_check(sg.pellets.is_empty(), "霰弹撞上屏障就没了（不穿过去）")
	_check(is_equal_approx(mage.hp, 90.0), "法战球没掉血（%.1f）" % mage.hp)

	# ── ㉑b 实战压测：真·霰弹连喷 3 轮，一发都不许漏
	#   ⚠ 霰弹 pellet_speed=2000（一帧 33px），贴脸开火时弹丸会【直接生成在屏障圈内侧】，
	#     老写法线段求交算不出（进入点在过去）→ 全漏。这条就是锁这个回归的。
	for near in [380.0, 120.0]:
		mage.pos = Vector2(500, 400)
		var sg2 = load("res://balls/shotgun.gd").new()
		sg2.world = main
		sg2.team = 3
		sg2.pos = Vector2(500.0 - near, 400)
		sg2.pellet_range_mult = 20.0
		main.balls = [mage, sg2]
		mage.hp = 90.0
		mage.barrier_t = 999.0
		mage.barrier_ang = PI                  # 屏障朝左，正对着霰弹
		var fired := 0
		for _v in 3:
			sg2.pellets.clear()
			sg2._fire_once()
			fired += sg2.pellets.size()
			for _i in 60:
				sg2._update_pellets(1.0 / 60.0)
				if sg2.pellets.is_empty():
					break
		_check(is_equal_approx(mage.hp, 90.0),
			"霰弹在 %.0f 距离连喷 3 轮（%d 颗）→ 屏障一颗都没漏（掉血 %.1f）" % [
				near, fired, 90.0 - mage.hp])

	# ── ㉑c 慢子弹 + 迎着冲：用户说的「包括慢的，自己迎着子弹就会受到伤害」
	#   火球 500 px/s、球自己 480 px/s（都是 8px/帧），两人对开也就 16px/帧。
	#   球往前冲会把屏障圆心一起推过去，弹体上一帧还在圈外、这帧就进圈里了。
	mage.on_spawn()
	mage.pos = Vector2(500, 400)
	mage.prev_pos = mage.pos
	mage.vel = Vector2(-480.0, 0.0)            # 朝子弹冲过去
	mage.hp = 90.0
	mage.barrier_t = 999.0
	mage.barrier_ang = PI                      # 屏障朝左，正对着火球
	var bani2 = load("res://balls/bani.gd").new()
	bani2.world = main
	bani2.team = 3
	bani2.pos = Vector2(60.0, 400.0)
	bani2.on_spawn()
	bani2.bolts.clear()
	bani2.booms.clear()
	bani2.bolts.append({
		"p": Vector2(300, 400), "v": Vector2(500, 0), "trav": 0.0, "ang": 0.0,
		"dmg": 2.0, "tgt": null, "delay": 0.0, "sent": true,
		"turn": 3.0, "hold": 0.0, "age": 0.0,
	})
	main.balls = [mage, bani2]
	for _i in 60:
		main.game_time += 1.0 / 60.0
		for b in main.balls:
			b.dmg_bonus = 0.0
			b.buff_src = null
		mage.update(1.0 / 60.0)
		bani2._update_bolts(1.0 / 60.0)
		if bani2.bolts.is_empty():
			break
	_check(bani2.bolts.is_empty(), "球自己迎着火球冲过去 → 火球照样在屏障上炸掉")
	_check(is_equal_approx(mage.hp, 90.0), "迎上去也不掉血（%.1f）" % mage.hp)
	_check(bani2.booms.size() > 0, "而且确实炸了一下（%d 次）" % bani2.booms.size())
	mage.vel = Vector2.ZERO

	# ═══════════ ㉒ 巨石：砸在屏障上就炸开 ═══════════
	var st = load("res://balls/stone.gd").new()
	st.world = main
	st.team = 3
	st.pos = Vector2(90.0, 400.0)
	main.balls = [mage, st]
	mage.hp = 90.0
	mage.barrier_t = 2.0
	mage.barrier_ang = PI
	st.rocks.clear()
	st.rocks.append({"pos": Vector2(150, 400), "dir": Vector2(1, 0), "trav": 0.0, "spin": 0.0})
	for _i in 60:
		st._update_rocks(1.0 / 60.0)
		if st.rocks.is_empty():
			break
	_check(st.rocks.is_empty(), "巨石砸在屏障上就炸掉（不穿过去）")
	# 只该吃爆裂溅射，不该吃「直接命中」的那一份
	_check(mage.hp > 90.0 - st.rock_damage,
		"只吃到爆裂溅射（%.1f），没吃直接命中（直接命中 %.1f）" % [mage.hp, st.rock_damage])

	# ═══════════ ㉓ 激光：碰到屏障就断 ═══════════
	var cn = load("res://balls/cannon.gd").new()
	cn.world = main
	cn.team = 3
	cn.pos = Vector2(100.0, 400.0)
	cn.aim_dir = Vector2(1, 0)
	main.balls = [mage, cn]
	mage.pos = Vector2(500, 400)
	mage.barrier_t = 2.0
	mage.barrier_ang = PI                     # 屏障朝左
	var limit: Vector2 = cn._beam_limit()
	var cut: float = cn.pos.distance_to(limit)
	var full_reach: float = cn.pos.distance_to(cn._beam_end(0.0))
	_check(cut < full_reach - 100.0,
		"激光被屏障截断（打到 %.0f，本来能打到 %.0f）" % [cut, full_reach])
	var near_b = _plain(Vector2(350, 400), 2)
	var far_b = _plain(Vector2(600, 400), 2)
	_check(cn._in_beam(near_b, cut), "屏障前面的目标照样挨打")
	_check(not cn._in_beam(far_b, cut), "屏障后面的目标打不到（激光停在墙上）")
	mage.barrier_t = 0.0
	_check(is_equal_approx(cn.pos.distance_to(cn._beam_limit()), full_reach),
		"屏障撤掉 → 激光恢复打满全程")

	# ═══════════ ㉔ 名单以外的弹体不问屏障 ═══════════
	main.balls = [far]
	_check(main.barrier_block(Vector2(0, 0), Vector2(800, 0)) == null,
		"场上没法战球 → 屏障不拦任何东西")
	mage.alive = false
	mage.barrier_t = 2.0
	main.balls = [mage]
	_check(main.barrier_block(Vector2(600, 400), Vector2(300, 400)) == null,
		"法战球死了 → 屏障不再拦（不会留一堵幽灵墙）")
	mage.alive = true
	mage.barrier_t = 0.0

	# 源码级：只允许这四种弹体问屏障，加新的必须改这条断言
	var who: Array = []
	var d := DirAccess.open("res://balls")
	if d != null:
		for f in d.get_files():
			if not f.ends_with(".gd"):
				continue
			var txt := FileAccess.get_file_as_string("res://balls/" + f)
			if txt.contains("world.barrier_block("):
				who.append(f)
	who.sort()
	# 2026-11-06：大圣的棒子飞过来也要被屏障挡（dasheng.gd 加入名单）
	# 2026-11-07：女皇的永恒彩虹也算弹药（queen_of_light.gd 加入名单）
	# 2026-11-11：强尼的子弹/手炮撞屏障算撞墙（手炮穿透后撞屏障照样炸）
	# 2026-11-12：塔露拉的火雨也是弹药，撞屏障就地烧掉（talulah.gd 加入名单）
	# 芙芙的水侍弹一直在名单里 —— 这条断言当初写漏了它，2026-11-15 补上
	_check(who == ["bani.gd", "cannon.gd", "cosmos.gd", "dasheng.gd",
			"fufu_servant.gd", "johnny.gd", "queen_of_light.gd", "shotgun.gd",
			"stone.gd", "talulah.gd"],
		"名单内只有这十种弹体会问屏障：%s" % str(who))

	# ═══════════ ㉕ damage() 的两条守卫（曾经被误删过，锁死） ═══════════
	var dead = _plain(Vector2(100, 100), 2)
	dead.alive = false
	_check(not main.damage(dead, 10.0, mage), "damage() 拦住「打已经死了的目标」")
	_check(is_equal_approx(dead.hp, 100.0), "死球的血量一点没动")
	var living = _plain(Vector2(100, 100), 2)
	_check(not main.damage(living, -5.0, mage), "damage() 拦住负伤害")
	_check(is_equal_approx(living.hp, 100.0), "负伤害不会变成回血")

	# ═══════════ ㉖ 屏障斩生效期间自带免伤（2026-11-01 用户拍板） ═══════════
	print("\n[㉖] 屏障斩生效期间免伤 50%")
	var foe6 = _plain(Vector2(600, 400), 2)
	main.balls = [mage, foe6]
	mage.barrier_dr = 0.5

	mage.barrier_t = 0.0
	mage.hp = mage.max_hp
	mage.dmg_absorbed = 0.0
	_check(is_equal_approx(mage.damage_mult(), 1.0),
		"没有屏障时不减伤（damage_mult = %.2f）" % mage.damage_mult())
	main.damage(mage, 10.0, foe6)
	_check(is_equal_approx(mage.max_hp - mage.hp, 10.0),
		"没有屏障时挨 10 点掉 10 点（实 %.2f）" % (mage.max_hp - mage.hp))

	# 立起屏障：免伤 50%
	mage.barrier_t = 2.0
	_check(is_equal_approx(mage.damage_mult(), 0.5),
		"屏障在场时 damage_mult = 0.50（免伤 50%%，实 %.2f）" % mage.damage_mult())
	mage.hp = mage.max_hp
	mage.dmg_absorbed = 0.0
	main.damage(mage, 10.0, foe6)
	_check(is_equal_approx(mage.max_hp - mage.hp, 5.0),
		"屏障在场时挨 10 点只掉 5 点（实 %.2f）" % (mage.max_hp - mage.hp))
	_check(is_equal_approx(mage.dmg_absorbed, 10.0),
		"等效抗伤照记减伤前的 10（实 %.2f）" % mage.dmg_absorbed)

	# 屏障一收，免伤立刻没了
	mage.barrier_t = 0.0
	mage.hp = mage.max_hp
	main.damage(mage, 10.0, foe6)
	_check(is_equal_approx(mage.max_hp - mage.hp, 10.0),
		"屏障一收立刻恢复满额（实 %.2f）" % (mage.max_hp - mage.hp))

	# 免伤比例可以自己调
	mage.barrier_dr = 0.8
	mage.barrier_t = 2.0
	mage.hp = mage.max_hp
	main.damage(mage, 10.0, foe6)
	_check(is_equal_approx(mage.max_hp - mage.hp, 2.0),
		"免伤比例调成 80%% 时挨 10 点只掉 2 点（实 %.2f）" % (mage.max_hp - mage.hp))
	mage.barrier_dr = 0.5
	mage.barrier_t = 0.0

	# ═══════════ ㉗ 格挡扩展：激光光柱 + 大圣飞行中的棒子（2026-11-06 用户拍板） ═══════════
	print("\n[㉗] 格挡扩展：激光 + 大圣的棒子")
	mage.on_spawn()
	mage.team = 1
	mage.pos = Vector2(400, 400)
	mage.cd_t = 0.0
	mage.barrier_t = 0.0
	mage.combo_t = 999.0

	# ── 激光球：光柱正对着我开火
	var gun = load("res://balls/cannon.gd").new()
	gun.world = main
	gun.team = 2
	gun.pos = Vector2(100, 400)
	gun.on_spawn()
	gun.aim_dir = Vector2.RIGHT
	gun.laser_damage = 2.0
	gun.phase = 1                                     # PH_FIRE
	gun.phase_t = gun.fire_time * 0.5                   # 中段，光柱最粗
	main.balls = [mage, gun]
	_check(gun.beam_threat(mage.pos) != null, "光柱照着我 → beam_threat 认出威胁")
	_check(gun.beam_threat(Vector2(400, 1400)) == null,
		"光柱横向离我 1000 → 不算威胁")
	gun.phase = 0                                       # PH_CHARGE
	_check(gun.beam_threat(mage.pos) == null, "没在开火状态 → 不算威胁")
	gun.phase = 1
	_check(mage._scan_threat() != null, "法战扫威胁时把激光算进来（以前漏的正是它）")

	var sw_laser: int = mage.swings
	mage.cd_t = 0.0
	_tick(1.0 / 60.0)
	_check(mage.swings == sw_laser + 1, "面对激光 → 真的挥出屏障斩")
	_check(mage.barrier_up(), "面对激光 → 屏障立起来了")
	_check(absf(wrapf(absf(mage.barrier_ang) - PI, -PI, PI)) < 0.06,
		"屏障朝炮口那边举（%.1f°，应该在 ±180°）" % rad_to_deg(mage.barrier_ang))
	var far_d: float = gun.pos.distance_to(gun._beam_end(0.0))
	var cut_d: float = gun.pos.distance_to(gun._beam_limit())
	_check(cut_d < far_d - 100.0,
		"光柱被屏障截断（打到 %.0f，本来能打到 %.0f）" % [cut_d, far_d])
	mage.barrier_t = 0.0
	mage.cd_t = 0.0

	# ── ⚠ 2026-12-13 用户报的 bug：「格挡激光时盾要始终朝向激光，现在走着走着就
	#    背对或者侧对着了」。病根：beam_threat 以前只返回光柱上的【垂足】，
	#    球偏在光柱旁边时那个点永远在【垂直方向】上，法战照着它举盾 = 横着挡光柱
	var th2 = gun.beam_threat(Vector2(400, 450))       # 横向偏 50，还在威胁范围内
	_check(th2 != null, "偏在光柱旁边（横偏 50）也算威胁")
	_check(th2 != null and Vector2(th2["aim"]).distance_to(gun.pos) < 1.0,
		"威胁里带上了炮口位置（定朝向用），不是只给垂足")
	mage.pos = Vector2(400, 450)
	mage.travel_speed = 0.0
	mage.vel = Vector2.ZERO
	mage.barrier_t = 3.0
	mage.barrier_ang = 0.0            # 故意摆成背对，看它能不能自己转过去
	gun.fire_time = 30.0              # 别让光柱中途熄了
	gun.phase_t = 1.0
	for _i in 60:                     # 1 秒；跟踪 300°/s，够转半圈
		_tick(1.0 / 60.0)
	var want_ang: float = (gun.pos - mage.pos).angle()
	_check(absf(wrapf(mage.barrier_ang - want_ang, -PI, PI)) < 0.06,
		"人偏在光柱旁边时盾也正对炮口（%.1f° / 该 %.1f°）"
			% [rad_to_deg(mage.barrier_ang), rad_to_deg(want_ang)])
	var foot_ang: float = (Vector2(400, 400) - mage.pos).angle()    # 老算法会指的方向
	_check(absf(wrapf(foot_ang - want_ang, -PI, PI)) > 0.5,
		"老的垂足方向和炮口方向差 %.0f°，所以这条确实在验修复"
			% rad_to_deg(absf(wrapf(foot_ang - want_ang, -PI, PI))))
	gun.fire_time = 3.0
	mage.barrier_t = 0.0
	mage.cd_t = 0.0
	mage.pos = Vector2(400, 400)

	# ── 大圣的棒子：还在【飞】的算可阻挡物
	var DS = load("res://balls/dasheng.gd")
	var dh = DS.new()
	dh.world = main
	dh.team = 2
	dh.pos = Vector2(100, 400)
	dh.on_spawn()
	dh.staffs.clear()
	var fly := {
		"pos": mage.pos + Vector2(160, 0), "vel": Vector2(-600, 0),
		"ang": 0.0, "spin": 0.0, "state": DS.PH_FLY, "t": 0.0, "tick": 0.0,
	}
	dh.staffs.append(fly)
	main.balls = [mage, dh]
	_check(dh.flying_staffs().size() == 1, "飞着的棒子在 flying_staffs() 里")
	_check(mage._scan_threat() != null, "飞过来的棒子算可阻挡物")
	var sw_staff: int = mage.swings
	mage.cd_t = 0.0
	mage.barrier_t = 0.0
	mage.barrier_ang = 0.0
	_tick(1.0 / 60.0)
	_check(mage.swings == sw_staff + 1, "棒子飞过来 → 挥出屏障斩")
	_check(mage.barrier_up(), "棒子飞过来 → 屏障立起来")
	mage.barrier_t = 0.0
	mage.cd_t = 0.0

	# ── 落地开始转圈的棒子 → 不再算可阻挡物
	dh.staffs[0]["state"] = DS.PH_SPIN
	_check(dh.flying_staffs().is_empty(), "转圈的棒子不算「飞着」")
	_check(mage._scan_threat() == null, "棒子停下来转圈 → 法战不再当它要挡")

	# ── 飞着的棒子撞上屏障 → 棒子当场消失
	mage.pos = Vector2(400, 400)
	mage.barrier_t = 5.0
	mage.barrier_ang = 0.0                              # 朝正右，迎着从右边飞来的棒子
	var br: float = mage.barrier_radius_now()
	dh.staffs.clear()
	dh.staffs.append({
		"pos": mage.pos + Vector2(br + 120.0, 0), "vel": Vector2(-900, 0),
		"ang": 0.0, "spin": 0.0, "state": DS.PH_FLY, "t": 0.0, "tick": 0.0,
	})
	for _i in 40:
		dh._update_staffs(1.0 / 60.0)
		if dh.staffs.is_empty():
			break
	_check(dh.staffs.is_empty(), "棒子撞屏障 → 当场消失（还剩 %d 根）" % dh.staffs.size())

	# 对照：屏障朝着反方向 → 挡不住，棒子照常飞过去
	mage.barrier_ang = PI
	dh.staffs.clear()
	dh.staffs.append({
		"pos": mage.pos + Vector2(br + 120.0, 0), "vel": Vector2(-900, 0),
		"ang": 0.0, "spin": 0.0, "state": DS.PH_FLY, "t": 0.0, "tick": 0.0,
	})
	for _i in 40:
		dh._update_staffs(1.0 / 60.0)
	_check(not dh.staffs.is_empty(), "屏障朝反方向 → 棒子不被挡（还剩 %d 根）" % dh.staffs.size())
	mage.barrier_t = 0.0
	dh.staffs.clear()

	# ═══════════ ㉘ 弹药类统一入口（2026-11-07 用户拍板） ═══════════
	# 用户原话：「法战球可抵挡的技能类型都属于弹药类，把以前就可以格挡的
	#   都归属到弹药类，包括女皇的永恒彩虹也属于弹药」
	# 做法：基类 `ammo_list()` 扫老字段把以前能挡的全归进来，法战只认这一个入口。
	var base_ball = load("res://ball_base.gd").new()
	base_ball.world = main
	_check(base_ball.has_method("ammo_list") and base_ball.ammo_list().is_empty(),
		"基类有 ammo_list()，空球身上没有弹药")

	# ① 四个老字段名（bolts / pellets / rocks / bombs）都归到弹药类
	# ⚠ 必须用真的球：基类身上没有这些字段，`set()` 到不存在的属性上会静默失败
	var cases := [
		["res://balls/bani.gd", "bolts", {"p": Vector2(500, 400), "v": Vector2(-400, 0)}, "火球"],
		["res://balls/shotgun.gd", "pellets", {"pos": Vector2(500, 400), "dir": Vector2(-400, 0)}, "霰弹"],
		["res://balls/stone.gd", "rocks", {"pos": Vector2(500, 400), "dir": Vector2(-400, 0)}, "巨石"],
		["res://balls/cosmos.gd", "bombs", {"p": Vector2(500, 400), "dir": Vector2(-400, 0)}, "奇点弹"],
	]
	for c in cases:
		var holder = load(str(c[0])).new()
		holder.world = main
		holder.set(str(c[1]), [c[2]])
		var lst: Array = holder.ammo_list()
		var ok: bool = lst.size() == 1 and str(lst[0].get("kind")) == str(c[3]) \
			and Vector2(lst[0].get("pos")) == Vector2(500, 400) \
			and lst[0].has("vel") and int(lst[0].get("id")) == 0
		_check(ok, "`%s` 归到弹药类，类型名 = %s" % [c[1], c[3]])

	# ② 法战只认 ammo_list：一颗只带一发火球的班尼球就该被认成威胁
	var probe = load("res://balls/bani.gd").new()
	probe.world = main
	probe.team = 3
	probe.pos = Vector2(900, 900)
	probe.bolts.clear()
	mage.on_spawn()
	mage.pos = Vector2(400, 400)
	mage.barrier_t = 0.0
	mage.cd_t = 0.0
	main.balls = [mage, probe]
	var bd: float = mage.trigger_range * 0.5
	_check(mage._scan_threat() == null, "身上没有弹药 → 不算威胁")
	probe.bolts.append({"p": mage.pos + Vector2(bd, 0), "v": Vector2(-400, 0), "trav": 0.0,
		"ang": 0.0, "dmg": 2.0, "tgt": null, "delay": 0.0, "sent": true,
		"turn": 3.0, "hold": 0.0, "age": 0.0})
	_check(mage._scan_threat() != null, "朝我飞来的火球（走 ammo_list）→ 算威胁")
	_tick(1.0 / 60.0)
	_check(mage.barrier_up(), "靠 ammo_list 就能触发屏障斩（不再靠硬记字段名）")

	# ③ 大圣：只有还在飞的棒子进弹药类
	main.balls = [dh]
	dh.staffs.clear()
	dh.staffs.append({"pos": Vector2(600, 400), "vel": Vector2(-900, 0), "ang": 0.0,
		"spin": 0.0, "state": DS.PH_FLY, "t": 0.0, "tick": 0.0})
	_check(dh.ammo_list().size() == 1 and str(dh.ammo_list()[0]["kind"]) == "金箍棒",
		"大圣飞着的棒子归到弹药类（金箍棒）")
	dh.staffs[0]["state"] = DS.PH_SPIN
	_check(dh.ammo_list().is_empty(), "落地转圈的棒子不进弹药类")
	dh.staffs.clear()

	# ④ 女皇的永恒彩虹也算弹药：能进 ammo_list，也能被屏障挡住
	var q = load("res://balls/queen_of_light.gd").new()
	q.world = main
	q.team = 2
	q.pos = Vector2(400, 400)
	q.on_spawn()
	main.balls = [q]
	q.rainbow_stagger = 0.0
	_check(q.ammo_list().is_empty(), "彩虹没放的时候没有弹药")
	q._fire_rainbow()
	# 特效节点归 main 管，物理帧不会自己跑 → 手动推一帧让 13 颗星出发
	for _qi in 2:
		if q._rainbow_fx != null and is_instance_valid(q._rainbow_fx):
			if q._rainbow_fx.is_physics_processing():
				q._rainbow_fx.set_physics_process(false)
			q._rainbow_fx._physics_process(1.0 / 60.0)
	var qa: Array = q.ammo_list()
	_check(qa.size() == int(q._rainbow_fx.star_count) and str(qa[0]["kind"]) == "流星",
		"彩虹 13 颗流星全部归到弹药类（%d 颗）" % qa.size())
	_check(not qa[0].has("vel"),
		"流星不给 vel（绕圈飞的东西没有「朝你冲」的方向，只按距离判）")

	# 法战认得出这是威胁
	mage.on_spawn()
	mage.pos = q.pos + Vector2(q.radius + 60.0, 0)
	mage.barrier_t = 0.0
	mage.cd_t = 0.0
	main.balls = [mage, q]
	_check(mage._scan_threat() != null, "女皇在放彩虹 → 法战认得出有流星要挡")
	_tick(1.0 / 60.0)
	_check(mage.barrier_up(), "流星进入格挡范围 → 屏障立起来")

	# 流星撞屏障 → 那颗流星当场消失，而且【不掉血】
	var q_foe = _plain(mage.pos + Vector2(0, 260), 3)
	q_foe.hp = 400.0
	q_foe.max_hp = 400.0
	main.balls = [mage, q, q_foe]
	mage.barrier_t = 5.0
	# 挑一颗活着的流星：把「上一帧位置」摆到它外侧、法战摆在它内侧 → 这一帧
	# 的线段是从外朝法战飞过去的（barrier_hit 只拦「往里飞」的，反向直接放行）
	var qi: int = -1
	for _i in q._rainbow_fx.star_count:
		if q._rainbow_fx.star_is_alive(_i):
			qi = _i
			break
	_check(qi >= 0, "有活着的流星可以拿来试挡")
	var q_hp0: float = q_foe.hp
	q.rainbow_damage = 2.0
	if qi >= 0:
		var q_sp: Vector2 = q._rainbow_fx.star_world_pos(qi)
		var q_r: float = mage.barrier_radius_now()
		mage.pos = q_sp + Vector2(-q_r * 0.25, 0.0)
		mage.barrier_ang = 0.0
		q._rb_prev.clear()
		q._rb_prev[qi] = q_sp + Vector2(q_r * 2.0, 0.0)
		q._rainbow_hit()
	_check(qi >= 0 and not q._rainbow_fx.star_is_alive(qi), "流星撞屏障 → 那颗流星当场消失")
	_check(is_equal_approx(q_foe.hp, q_hp0), "被挡下来的流星不掉血（%.1f → %.1f）"
		% [q_hp0, q_foe.hp])

	# 对照：没屏障 → 同一颗流星照样活得好好的（只是没碰到人）
	mage.barrier_t = 0.0
	var q2: int = -1
	for _i in q._rainbow_fx.star_count:
		if q._rainbow_fx.star_is_alive(_i):
			q2 = _i
			break
	if q2 >= 0:
		q._rb_prev.clear()
		q._rb_prev[q2] = mage.pos
		q._rainbow_hit()
		_check(q._rainbow_fx.star_is_alive(q2), "屏障撤掉 → 流星不会被凭空吃掉")
	if q._rainbow_fx != null and is_instance_valid(q._rainbow_fx):
		q._rainbow_fx.stop()

	# ═══════════ ㉘ 屏障能转向（用户 2026-12-13：「格挡盾不会转向，斩出来只朝一个方向」）═══════════
	#   病根：interrupt_skill() 里多写了一行 `barrier_track = 0.0`，把【参数】打成 0，
	#   被沉默/压制一次就永久不转，还顺着存档写回去了
	print("\n[㉘] 屏障转向：压制之后照样能转")
	mage.on_spawn()
	mage.team = 1
	mage.pos = Vector2(400, 400)
	mage.barrier_track = 300.0
	mage.combo_t = 999.0
	var foe7 = _plain(Vector2(400, 150), 2)          # 正上方
	foe7.hp = 9999.0
	foe7.max_hp = 9999.0
	foe7.travel_speed = 0.0
	main.balls = [mage, foe7]

	# ① 先吃一次压制 —— 以前这一下就把参数清零了
	mage.interrupt_skill()
	_check(is_equal_approx(mage.barrier_track, 300.0),
		"压制一次之后「跟随转向速度」参数还在（实 %.0f，以前会被打成 0）" % mage.barrier_track)

	# ② 立盾，朝右（错的），看它会不会自己转到正上方
	mage.barrier_t = 3.0
	mage.barrier_ang = 0.0
	for _i in 60:
		_tick(1.0 / 60.0)
	_check(absf(wrapf(mage.barrier_ang - (-PI * 0.5), -PI, PI)) < 0.06,
		"盾从 0° 转到正上方（实 %.1f°，该 -90°）" % rad_to_deg(mage.barrier_ang))

	# ③ 目标换到正左方 → 继续跟着转（不是只在斩出去那一下对一次）
	foe7.pos = Vector2(60, 400)
	for _i in 60:
		_tick(1.0 / 60.0)
	_check(absf(wrapf(mage.barrier_ang - PI, -PI, PI)) < 0.06,
		"敌人跑到正左方 → 盾跟着转过去（实 %.1f°，该 ±180°）" % rad_to_deg(mage.barrier_ang))

	# ④ 参数填 0 才是「真的不转」——这是玩家自己的选择，不能被代码偷偷做掉
	mage.barrier_track = 0.0
	mage.barrier_ang = 0.0
	foe7.pos = Vector2(400, 150)
	for _i in 30:
		_tick(1.0 / 60.0)
	_check(absf(wrapf(mage.barrier_ang, -PI, PI)) < 0.01,
		"参数填 0 时才真的固定不动（实 %.1f°）" % rad_to_deg(mage.barrier_ang))
	mage.barrier_t = 0.0

	print("")
	if fails == 0:
		print("✅ 法战球自检全绿：%d/%d" % [total - fails, total])
	else:
		print("❌ 法战球自检失败 %d 条（共 %d 条）" % [fails, total])
	quit(0 if fails == 0 else 1)
