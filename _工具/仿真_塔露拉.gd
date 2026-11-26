extends SceneTree
# 塔露拉球自检
#   godot --headless --path <项目> --script "res://_工具/仿真_塔露拉.gd"
# 验：索敌开大、火雨永远水平向右、整排以球高为中线下压、
#     前段 5 颗/2s → 8.9s 后 13 颗/1.3s、命中掉血挂燃烧、不打队友、
#     飞出边界消失、禁技打断、重生清空、参数面板、音效

var main = null
var tal = null
var tg = null
var fails := 0
var total := 0


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


# 抠出一个函数的函数体（从 `func xxx(` 那一行到下一个行首 func 之前）。
# ⚠ 先把整行注释剔掉再返回：注释里提到函数名不算"调用"，
#   不然注释写给后人看的说明会把结构检查带偏
func _fn_body(src: String, sig: String) -> String:
	var i: int = src.find(sig)
	if i < 0:
		return ""
	var j: int = src.find("\nfunc ", i + sig.length())
	var raw: String = src.substr(i, (src.length() if j < 0 else j) - i)
	var keep: Array = []
	for ln in raw.split("\n"):
		if ln.strip_edges().begins_with("#"):
			continue
		keep.append(ln)
	return "\n".join(keep)


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_塔露拉_roster.json"
	root.add_child(main)
	_run.call_deferred()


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


func _setup(target_at: Vector2, extra: Array = [], prep := 0.0) -> void:
	tal = load("res://balls/talulah.gd").new()
	tal.world = main
	tal.team = 1
	tal.travel_speed = 0.0
	# ⚠ prep_len 要在 on_spawn 之前设：on_spawn 用它算 _prep_t
	#   测火雨时一律给 0，不然开局 10 秒里根本不放火
	tal.prep_len = prep
	# ⚠ 老测试全是按「开局裸奔」写的（吸伤 / 没盾吃满 / 没盾不反击）。
	#   2026-11-12 起默认开局自带 3 层盾，所以 setup 里统一按回 0，
	#   开局自带层数单独在 [㉘] 里测
	tal.sh_start = 0
	tal.on_spawn()
	tal.alive = true
	tal.hp = tal.max_hp
	tal.pos = Vector2(300, 500)

	tg = _plain(target_at, 2)
	tg.on_spawn()
	main.balls = [tal, tg]
	for e in extra:
		e.on_spawn()
		main.balls.append(e)


func _run() -> void:
	await process_frame
	for _i in 4:
		await process_frame
	main._set_arena(820.0, false)
	main.state = "battle"

	print("\n[⓪] 基本属性")
	tal = load("res://balls/talulah.gd").new()
	_check(tal.display_name == "塔露拉球", "球名 = %s" % tal.display_name)
	_check(tal.radius > 30.0 and tal.radius < 70.0, "半径 %.0f" % tal.radius)
	_check(tal.max_hp >= 150.0, "血量 %.0f" % tal.max_hp)
	# ⚠ 2026-11-12 起球体走立绘贴图（res://balls/art/talulah/body.png），
	#   has_custom_body() 变成 true，这句的老断言反过来写
	_check(tal.has_custom_body(), "球身走贴图（has_custom_body = true）")
	_check(absf(tal.phase2_at - 8.9) < 0.01, "加压时刻 %.1f 秒" % tal.phase2_at)
	tal = null

	print("\n[①] 索敌 + 开大")
	_setup(Vector2(620, 500))
	_check(tal._target == null, "刚开打还没索敌")
	_tick(2)
	_check(tal._target == tg, "2 帧内锁到近处敌人")
	_check(tal._burst_t > 0.0, "锁到人之后开了大招（还剩 %.1f 秒）" % tal._burst_t)
	_tick(1)
	_check(tal._shots.size() > 0, "立刻铺出第一排（在场火球 %d 颗）" % tal._shots.size())

	print("\n[②] 火雨永远水平从左往右")
	var worst := 0.0
	for s in tal._shots:
		worst = maxf(worst, absf(Vector2(s["dir"]).angle()))
	_check(worst < 0.001, "所有火球方向都是 (1,0)，最大偏角 %.4f rad" % worst)
	# 刚铺出来那一刻就该贴着场地左边缘
	var x0 := 1e9
	for s in tal._shots:
		x0 = minf(x0, Vector2(s["pos"]).x)
	_check(x0 < 30.0, "从场地最左边出发（x = %.0f）" % x0)
	_tick(30)
	var x1 := 1e9
	for s in tal._shots:
		x1 = minf(x1, Vector2(s["pos"]).x)
	_check(x1 > x0 + 100.0, "一路向右推进（x %.0f → %.0f）" % [x0, x1])

	# 敌人跑到斜下方，方向依旧只能是水平的
	_setup(Vector2(700, 300))
	tal._wave_cd = 0.0
	_tick(1)
	var worst2 := 0.0
	for s in tal._shots:
		worst2 = maxf(worst2, absf(Vector2(s["dir"]).angle()))
	_check(worst2 < 0.001, "敌人斜着放，火雨照样水平（最大偏角 %.4f rad）" % worst2)

	print("\n[③] 整排纵向排开，中间那颗和球同高")
	_setup(Vector2(620, 500))
	tal.wave_n_a = 5
	tal._wave_cd = 0.0
	_tick(1)
	_check(tal._shots.size() == 5, "前段一排 %d 颗" % tal._shots.size())
	var lo := 1e9
	var hi := -1e9
	for s in tal._shots:
		lo = minf(lo, Vector2(s["pos"]).y)
		hi = maxf(hi, Vector2(s["pos"]).y)
	var span: float = hi - lo
	var want: float = tal.wave_spacing * 4.0
	_check(absf(span - want) < 2.0, "纵向排开 %.0f px（5 颗 × 间距 %.0f）" % [span, tal.wave_spacing])
	var mid: Vector2 = tal._shots[2]["pos"]
	_check(absf(mid.y - tal.pos.y) < 0.5,
		"中间那颗 y=%.0f，塔露拉 y=%.0f（齐平）" % [mid.y, tal.pos.y])
	# 球换个高度，整排跟着走
	tal.pos.y = 620.0
	tal._shots.clear()
	tal._wave_cd = 0.0
	_tick(1)
	if tal._shots.size() == 5:
		var mid2: Vector2 = tal._shots[2]["pos"]
		_check(absf(mid2.y - 620.0) < 0.5, "球挪到 y=620，中线跟着到 %.0f" % mid2.y)
	else:
		_check(false, "挪高度后火球数量不对（%d）" % tal._shots.size())

	print("\n[④] 前段：5 颗 / 每 2 秒一排")
	_setup(Vector2(620, 500))
	tal.wave_n_a = 5
	tal.wave_gap_a = 2.0
	tal._wave_cd = 0.0
	_tick(1)
	_check(tal._shots.size() == 5, "放出一排 %d 颗（应为 5）" % tal._shots.size())
	_check(absf(tal._wave_cd - 2.0) < 0.06, "下一排间隔 %.2f 秒（应为 2.0）" % tal._wave_cd)

	print("\n[⑤] 8.9 秒后加压：13 颗 / 每 1.3 秒一排")
	_setup(Vector2(620, 500))
	tal.burst_len = 20.0
	tal.phase2_at = 0.5          # 缩到 0.5 秒方便测
	tal._wave_cd = 0.0
	_tick(1)
	_check(tal._shots.size() == 5, "加压前 %d 颗（应为 5）" % tal._shots.size())
	tal._shots.clear()
	_tick(45)                    # 0.75 秒，已过加压点
	_check(tal._burst_elapsed >= 0.5, "已下火雨 %.2f 秒" % tal._burst_elapsed)
	tal._wave_cd = 0.0
	_tick(1)
	_check(tal._shots.size() == 13, "加压后 %d 颗（应为 13）" % tal._shots.size())
	_check(absf(tal._wave_cd - 1.3) < 0.06, "排间隔 %.2f 秒（应为 1.3）" % tal._wave_cd)
	# 13 颗时也不能越界生成
	var bad := 0
	for s in tal._shots:
		if not main.ARENA.has_point(Vector2(s["pos"])):
			bad += 1
	_check(bad == 0, "场外不多生成（越界 %d 颗）" % bad)

	print("\n[⑥] 命中掉血 + 挂燃烧")
	_setup(Vector2(620, 500))
	tal.wave_gap_a = 0.9
	var hp0: float = tg.hp
	_tick(90)                    # 1.5 秒
	_check(tg.hp < hp0, "目标掉血（%.0f → %.0f）" % [hp0, tg.hp])
	_check(tg.burn_stacks > 0, "命中挂上燃烧（%d 层）" % tg.burn_stacks)
	_check(tal.skill_hit > 0, "技能命中计数 = %d" % tal.skill_hit)

	print("\n[⑦] 不打队友、不打自己")
	var mate = _plain(Vector2(500, 620), 1, 3000.0)
	_setup(Vector2(620, 500), [mate])
	var mate0: float = mate.hp
	var self0: float = tal.hp
	for _i in 150:
		main._physics_process(1.0 / 60.0)
	_check(mate.hp >= mate0 - 0.01, "队友没挨火球（%.0f → %.0f）" % [mate0, mate.hp])
	_check(tal.hp >= self0 - 0.01, "自己没挨火球（%.0f → %.0f）" % [self0, tal.hp])

	print("\n[⑧] 飞出边界要消失，不会堆着")
	_setup(Vector2(620, 500))
	tal._wave_cd = 0.0
	tal.wave_gap_a = 99.0
	_tick(5)
	var n0: int = tal._shots.size()
	_tick(180)                   # 3 秒，早该扫出右墙了
	_check(n0 > 0, "先放出了一排（%d 颗）" % n0)
	_check(tal._shots.size() == 0, "扫出边界后全部清掉（剩 %d 颗）" % tal._shots.size())

	print("\n[⑨] 禁技要能打断大招")
	_setup(Vector2(620, 500))
	tal.wave_gap_a = 0.4
	_tick(30)
	var had_burst: bool = tal._burst_t > 0.0
	var burst_left: float = tal._burst_t
	tal.silence(3.0)
	_tick(2)
	_check(had_burst, "封技前本来在开大（剩 %.1f 秒）" % burst_left)
	_check(tal._burst_t == 0.0, "被封技当场收招（剩 %.1f 秒）" % tal._burst_t)
	var n_sil: int = tal._shots.size()
	_tick(60)
	_check(tal._shots.size() <= n_sil, "封技期间不再补新火球（%d → %d）" % [n_sil, tal._shots.size()])
	tal.unsilence()
	_tick(60)
	_check(tal._burst_t > 0.0, "解禁后重新开大（剩 %.1f 秒）" % tal._burst_t)

	print("\n[⑩] 重生清空上一把的弹幕")
	_setup(Vector2(620, 500))
	_tick(60)
	var before: int = tal._shots.size()
	tal.on_spawn()
	_check(before > 0, "重生前场上有 %d 颗" % before)
	_check(tal._shots.size() == 0, "重生后清空（%d 颗）" % tal._shots.size())
	_check(tal._wave_cd == 0.0, "冷却也归零")
	_check(tal._burst_elapsed == 0.0, "大招计时也归零")

	print("\n[⑪] 大招节奏：连下 burst_len 秒，然后歇 burst_cd 秒")
	_setup(Vector2(620, 500))
	tal.burst_len = 1.2
	tal.burst_cd = 0.8
	tal.wave_gap_a = 0.3
	_tick(2)
	_check(tal._burst_t > 0.0, "开大了（%.1f 秒）" % tal._burst_t)
	_tick(90)                    # 1.5 秒 > burst_len
	_check(tal._burst_t == 0.0, "到时自动收招（剩 %.1f 秒）" % tal._burst_t)
	_check(tal._rest_t > 0.0, "进入冷却（剩 %.1f 秒）" % tal._rest_t)
	_tick(60)                    # 1 秒 > burst_cd
	_check(tal._burst_t > 0.0, "冷却结束自动再开（剩 %.1f 秒）" % tal._burst_t)

	print("\n[⑫] 参数面板")
	var keys: Array = []
	for p in tal.param_defs():
		keys.append(str(p.get("key", "")))
	for k in ["prep_len", "phase2_at", "wave_n_a", "wave_gap_a", "wave_n_b", "wave_gap_b",
			"wave_spacing", "fire_damage", "fire_speed",
			"sh_gain", "sh_max", "sh_cut", "sh_radius_k",
			"slash_dmg", "slash_burn", "slash_len", "slash_swing",
			"slash_sori", "sori_in", "magma_h",
			"atk_on", "atk_range", "atk_cd", "atk_dmg", "atk_dur", "atk_burn",
			"burn_add", "burn_dmg", "burn_cap", "burn_life"]:
		_check(k in keys, "面板有 %s" % k)

	print("\n[⑬] 音效（2026-11-12 五个全换新）")
	var s_cast = main._sfx_stream("talulah_cast")
	var s_hit = main._sfx_stream("talulah_hit")
	var s_over = main._sfx_stream("talulah_overload")
	var s_slash = main._sfx_stream("talulah_slash")
	var s_parry = main._sfx_stream("talulah_parry")
	for k in ["talulah_cast", "talulah_hit", "talulah_overload", "talulah_slash", "talulah_parry"]:
		_check(main.SFX_KEYS.has(k), "SFX_KEYS 里登记了 %s" % k)
	_check(s_cast != null, "施法音效能加载（%s）" % ("null" if s_cast == null else "%.2fs" % s_cast.get_length()))
	_check(s_hit != null, "命中音效能加载（%s）" % ("null" if s_hit == null else "%.2fs" % s_hit.get_length()))
	_check(s_over != null, "加压音效能加载（%s）" % ("null" if s_over == null else "%.2fs" % s_over.get_length()))
	_check(s_slash != null, "近身斩音效能加载（%s）" % ("null" if s_slash == null else "%.2fs" % s_slash.get_length()))
	_check(s_parry != null, "弹反音效能加载（%s）" % ("null" if s_parry == null else "%.2fs" % s_parry.get_length()))
	# 火雨施法与音效必须同帧：素材开头的静音已经裁掉，不能超过 30ms
	if s_cast != null:
		_check(s_cast.get_length() > 3.0 and s_cast.get_length() < 8.0,
			"施法音效 %.2f 秒（裁过开头静音）" % s_cast.get_length())
	if s_over != null:
		var def = load("res://balls/talulah.gd").new()
		_check(s_over.get_length() >= 8.5, "加压音效 %.1f 秒（加压段 %.1f 秒）"
			% [s_over.get_length(), float(def.burst_len) - float(def.phase2_at)])

	# ── 台词（用户 2026-11-12：「我是利剑，也是火焰」开大火雨同一帧念）
	print("\n[⑬b] 台词语音")
	# ⚠ 2026-11-12 踩过：代码拼 "talulah_line%d" 拼出 talulah_line1，表里没有
	#   → 静默跳过，用户听着是「一直没声音」。所以这里拿 _start_burst 真正用的
	#   那个常量 LINE_SFX 去查，拼错当场红
	_check(main.SFX_KEYS.has(tal.LINE_SFX), "SFX_KEYS 里有开大实际用的 key %s" % tal.LINE_SFX)
	var s_line = main._sfx_stream(tal.LINE_SFX)
	_check(s_line != null, "台词语音能加载（%s）"
		% ("null" if s_line == null else "%.2fs" % s_line.get_length()))
	if s_line != null:
		# ⚠ 2026-11-12 踩过两次：
		#   ① key 拼成 talulah_line1，表里没有 → 静默无声
		#   ② ffmpeg 的 afade 用了原始时间轴（atrim 后没 asetpts），
		#      淡出从 2.26s 就开始，把「也是火焰」整段淡成静音 —— 只听得到前半句
		#   所以这里不光看长度，还要看【末尾还有没有声音】
		_check(s_line.get_length() >= 2.3,
			"台词长度 %.2f 秒（整句「我是利剑，也是火焰」约 2.4s，短了就是被裁了）"
			% s_line.get_length())
		if s_line is AudioStreamWAV:
			var wav := s_line as AudioStreamWAV
			var data: PackedByteArray = wav.data
			var total: int = data.size() / 2
			var tail_from: int = maxi(0, total - int(wav.mix_rate * 0.5))
			var acc := 0.0
			var cnt := 0
			var bi: int = tail_from * 2
			while bi + 1 < data.size():
				var v: int = int(data[bi]) | (int(data[bi + 1]) << 8)
				if v >= 32768:
					v -= 65536
				var f: float = float(v) / 32768.0
				acc += f * f
				cnt += 1
				bi += 2
			var tail_rms: float = sqrt(acc / maxf(1.0, float(cnt)))
			_check(tail_rms > 0.02,
				"末尾 0.5 秒还有声音（RMS %.3f）—— 防「后半句被淡出吃掉」" % tail_rms)
	# 连开两次大招：每次都该查得到音轨（不再轮流，也不会第二次才响）
	_setup(Vector2(1600, 1600))
	for step in 2:
		tal._start_burst()
		_check(main._sfx_stream(tal.LINE_SFX) != null, "第 %d 次开大查得到台词音轨" % (step + 1))
	# 错的素材（「利剑也是火焰。」那条截断版）不该还挂在表里
	_check(not main.SFX_KEYS.has("talulah_line2"), "没有残留的 talulah_line2")

	print("\n[⑭] 火焰护盾：每 3 秒攒一层、有上限")
	_setup(Vector2(620, 500))
	tal.sh_gain = 3.0
	tal.sh_max = 6
	_check(tal._sh_layers == 0, "开局 0 层")
	_tick(185)                   # 3.08 秒（留出一帧的浮点余量）
	_check(tal._sh_layers == 1, "3 秒攒到 %d 层（应为 1）" % tal._sh_layers)
	_tick(185)                   # 再 3 秒
	_check(tal._sh_layers == 2, "6 秒攒到 %d 层（应为 2）" % tal._sh_layers)
	tal.sh_gain = 0.2
	_tick(120)                   # 2 秒理论上 10 层，但封顶 6
	_check(tal._sh_layers == 6, "封顶在 %d 层（应为 6）" % tal._sh_layers)
	_check(tal.shield_up(), "shield_up() 跟着层数走")

	print("\n[⑮] 每层吸收 60% 伤害，且消耗一层")
	_setup(Vector2(620, 500))
	tal.sh_gain = 999.0
	tal._sh_layers = 1
	tal.hp = 1000.0
	tal.max_hp = 1000.0
	# ⚠ 这一段只测「吸伤比例」，必须把反击回血关掉：
	#   否则回刀砍掉 45 血、按一比一奶回来 45，40 点伤害当场被补满，测不出吸伤
	tal.slash_heal = 0.0
	main.damage(tal, 100.0, tg)
	_check(absf(tal.hp - 960.0) < 0.05, "100 伤害只掉 40（1000 → %.2f）" % tal.hp)
	_check(tal._sh_layers == 0, "用完掉一层（剩 %d）" % tal._sh_layers)

	print("\n[⑯] 没盾就照单全收")
	_setup(Vector2(620, 500))
	tal.sh_gain = 999.0
	tal.hp = 1000.0
	tal.max_hp = 1000.0
	main.damage(tal, 100.0, null)
	_check(absf(tal.hp - 900.0) < 0.05, "没盾吃满（1000 → %.2f）" % tal.hp)

	print("\n[⑰] 只有盾在才反击；没盾什么都不干")
	_setup(Vector2(620, 500))
	tal.sh_gain = 999.0
	tal.slash_dmg = 45.0
	tal.slash_burn = 1
	tal._sh_layers = 0
	var t0: float = tg.hp
	main.damage(tal, 30.0, tg)
	_check(absf(tg.hp - t0) < 0.01, "没盾不回刀（敌人血一动不动）")
	_check(tg.burn_stacks == 0, "没盾不挂灼烧（%d 层）" % tg.burn_stacks)
	_check(tal._slash_t == 0.0, "没盾连动画都不放（%.2f）" % tal._slash_t)

	tal._sh_layers = 1
	t0 = tg.hp
	main.damage(tal, 30.0, tg)
	_check(absf((t0 - tg.hp) - 45.0) < 0.6,
		"有盾立刻回 45（%.0f → %.0f）" % [t0, tg.hp])
	_check(tg.burn_stacks >= 1, "有盾挂上灼烧 %d 层" % tg.burn_stacks)
	_check(tal._slash_t > 0.0, "挥砍动画启动了（%.2f）" % tal._slash_t)
	_check(tal._sh_layers == 0, "这一刀也把盾用掉了（剩 %d 层）" % tal._sh_layers)

	print("\n[⑱] 回刀无视距离")
	_setup(Vector2(800, 790))     # 对角，离塔露拉 ~570px
	tal.sh_gain = 999.0
	tal._sh_layers = 1
	var far: float = tal.pos.distance_to(tg.pos)
	var d0: float = tg.hp
	main.damage(tal, 10.0, tg)
	_check(tg.hp < d0 - 40.0, "距离 %.0f px 也照样挨 %.0f 伤害" % [far, d0 - tg.hp])

	print("\n[⑲] 灼烧的伤害和层数上限可调")
	_setup(Vector2(620, 500))
	tg.clear_burn()
	tg.add_burn(5, 1.5, 3.0, tal, 3)
	_check(tg.burn_stacks == 3, "层数被封顶在 3（实际 %d）" % tg.burn_stacks)
	_check(absf(tg.burn_power - 1.5) < 0.001, "每跳伤害 %.2f" % tg.burn_power)
	# 火雨命中时挂的灼烧要读面板参数，不能写死
	_setup(Vector2(620, 500))
	tal.burn_dmg = 2.0
	tal.burn_cap = 4
	tal.wave_gap_a = 0.5
	tal.fire_damage = 0.0
	_tick(240)                   # 4 秒，够火球扫到人
	_check(tg.burn_stacks > 0, "火雨命中了（%d 层）" % tg.burn_stacks)
	_check(absf(tg.burn_power - 2.0) < 0.001, "用的是面板伤害 %.2f" % tg.burn_power)
	_check(tg.burn_stacks <= 4, "层数不超面板上限（%d ≤ 4）" % tg.burn_stacks)

	print("\n[⑳] 开局蓄力 10 秒才放第一个大")
	_setup(Vector2(620, 500), [], 10.0)
	_tick(534)                   # 8.9 秒
	_check(tal._burst_t == 0.0, "9 秒时还没放大（_burst_t = %.1f）" % tal._burst_t)
	_check(tal._shots.is_empty(), "9 秒时场上没有火雨")
	_check(tal._prep_t > 0.0, "还在蓄力（剩 %.1f 秒）" % tal._prep_t)
	_tick(120)                   # 再 2 秒 → 第 11 秒
	_check(tal._burst_t > 0.0, "蓄力完就放大（剩 %.1f 秒）" % tal._burst_t)

	print("\n[㉑] 之后每轮冷却 15 秒")
	_setup(Vector2(620, 500))
	tal.burst_len = 1.0
	tal.burst_cd = 15.0
	tal.wave_gap_a = 5.0
	_tick(2)
	_check(tal._burst_t > 0.0, "先开一轮（%.1f 秒）" % tal._burst_t)
	tal._burst_t = 0.001
	_tick(3)
	_check(tal._rest_t > 14.0, "收招后进 15 秒冷却（剩 %.1f 秒）" % tal._rest_t)
	_check(tal._burst_t == 0.0, "冷却期间不放大")

	print("\n[㉒] 近身斩：贴近才出刀，一次一刀")
	# 蓄力设 100 秒：把大招完全冻住，只看近身斩
	_setup(Vector2(800, 500), [], 100.0)
	_tick(90)
	_check(tal._atk_t == 0.0, "离得远（500 px）就不出刀")

	_setup(Vector2(420, 500), [], 100.0)
	tal.atk_burn = 0
	_tick(2)
	_check(tal._atk_t > 0.0, "贴近（120 px）就出刀（剩 %.2f）" % tal._atk_t)
	_check(tal._atk_kind >= 0 and tal._atk_kind <= 2, "花式是三种之一（%d）" % tal._atk_kind)
	tal.atk_cd = 1.5
	_tick(20)                    # 0.33 秒，第一刀早该收完
	_check(tal._atk_t == 0.0, "一刀打完就收招，不是连段")
	_check(tal._atk_cd_t > 0.0, "间隔没到就不再出刀（剩 %.2f 秒）" % tal._atk_cd_t)

	_setup(Vector2(420, 500), [], 100.0)
	tal.atk_on = false
	_tick(60)
	_check(tal._atk_t == 0.0, "关掉开关就一刀不出")

	print("\n[㉓] 三种花式：出伤、距离完全一样")
	var dmgs: Array = []
	for k in 3:
		_setup(Vector2(420, 500), [], 100.0)
		tal.atk_burn = 0
		tal.atk_dmg = 33.0
		tg.hp = 4000.0
		var hp_before: float = tg.hp
		# 绕过随机，直接摆好这一刀
		tal._atk_kind = k
		tal._atk_t = 1.0
		tal._atk_done = false
		tal._atk_face = (tg.pos - tal.pos).angle()
		tal._atk_cd_t = 5.0
		_tick(30)
		dmgs.append(hp_before - tg.hp)
	_check(absf(float(dmgs[0]) - 33.0) < 0.01 and absf(float(dmgs[1]) - 33.0) < 0.01
		and absf(float(dmgs[2]) - 33.0) < 0.01,
		"横斩 / V 字斩 / 刺 都是 33（实际 %.0f / %.0f / %.0f）"
		% [dmgs[0], dmgs[1], dmgs[2]])

	_setup(Vector2(560, 500), [], 100.0)
	tg.hp = 4000.0
	var hp1: float = tg.hp
	tal._atk_kind = 1
	tal._atk_t = 1.0
	tal._atk_done = false
	tal._atk_face = (tg.pos - tal.pos).angle()
	tal._atk_cd_t = 5.0
	_tick(30)
	_check(absf(tg.hp - hp1) < 0.01, "超出 %.0f px 就一点血都不掉" % tal.atk_range)

	print("\n[㉔] 花式会随机换")
	var seen := {}
	for _i in 60:
		_setup(Vector2(420, 500), [], 100.0)
		tal._start_melee()
		seen[tal._atk_kind] = true
	_check(seen.size() >= 2, "60 次里出过 %d 种花式" % seen.size())

	print("\n[㉕] 加压提示音就在加压那一刻响（只响一次）")
	_setup(Vector2(620, 500))
	tal.phase2_at = 2.0
	tal.burst_len = 6.0
	tal.wave_gap_a = 5.0
	tal.wave_gap_b = 5.0
	_tick(30)                    # 0.5 秒
	_check(not tal._overload_played, "加压前没播")
	_tick(120)                   # 累计 2.5 秒
	_check(tal._overload_played, "过了 2 秒就播了")
	tal._overload_played = false
	tal._burst_elapsed = 0.0
	tal.phase2_at = 3.0
	_tick(60)                    # 回到 1 秒
	_check(not tal._overload_played, "下一轮重新计（第一轮播过不影响第二轮）")

	print("\n[㉖] 敌人脚下的岩浆喷发")
	for t in ["fx_magma_column_v1", "fx_magma_head_v1", "fx_magma_crater_v1", "fx_magma_ember_v1"]:
		_check(ResourceLoader.exists("res://fx/magma/%s.png" % t), "贴图在：%s" % t)
	_setup(Vector2(420, 500))
	tal.sh_gain = 999.0
	tal._sh_layers = 2
	tal.atk_on = false           # 关掉近身斩：它也会在敌人脚下点一把火，会干扰计数
	main.damage(tal, 30.0, tg)
	_check(tal._strikes.size() == 1, "弹反后在敌人脚下生成喷发（%d 个）" % tal._strikes.size())
	if tal._strikes.size() > 0:
		_check(int(tal._strikes[0].get("kind", 0)) == 1, "弹反用的是岩浆（kind 1）")
		_check(absf(float(tal._strikes[0]["life"]) - 0.92) < 0.01,
			"喷发时长 %.2f 秒（规格 0.92）" % float(tal._strikes[0]["life"]))
		_check(tal._strikes[0].has("seed"), "带 seed（飞溅方向靠它散开）")
	_tick(30)                    # 0.5 秒：正好到「掐灭」结束
	_check(tal._strikes.size() == 1, "0.5 秒时还在（余烬段）")
	_tick(30)                    # 再 0.5 秒，超过 0.92
	_check(tal._strikes.is_empty(), "0.92 秒后自己清掉")

	# ⚠ 近身斩收尾【必须】还是老的火舌，用户明确要求这里不许换成岩浆
	_setup(Vector2(420, 500), [], 100.0)
	tal._atk_kind = 0
	tal._atk_face = (tg.pos - tal.pos).angle()
	tal._spawn_slash_fx()
	_check(tal._strikes.size() == 1, "近身斩收尾点了一把火")
	if tal._strikes.size() > 0:
		_check(int(tal._strikes[0].get("kind", 0)) == 0, "近身斩用的是老火舌（kind 0），不是岩浆")
		_check(absf(float(tal._strikes[0]["life"]) - 0.45) < 0.01,
			"老火舌时长 %.2f 秒" % float(tal._strikes[0]["life"]))

	print("\n[㉗] 反击回血：这一刀真打掉多少，就回自己多少（一比一）")

	# ① 有盾弹反 → 回血量必须等于【对面真被扣掉的血】
	_setup(Vector2(420, 500))
	tal.sh_gain = 999.0
	tal._sh_layers = 2
	tal.atk_on = false
	tal.hp = tal.max_hp - 100.0   # ⚠ 别写死 400：max_hp 才 240，超上限时 heal() 会算出负数
	var ht0: float = tal.heal_total
	var gh0: float = tg.hp
	main.damage(tal, 30.0, tg)
	var dealt: float = gh0 - tg.hp
	var healed: float = tal.heal_total - ht0
	_check(dealt > 0.0, "这一刀确实砍掉血了（%.1f）" % dealt)
	_check(absf(healed - dealt) < 0.01,
		"回血 %.1f = 砍掉 %.1f（一比一）" % [healed, dealt])

	# ② 只按真实战果，不按名义 slash_dmg：对面只剩 5 血时只回 5
	_setup(Vector2(420, 500))
	tal.sh_gain = 999.0
	tal._sh_layers = 2
	tal.atk_on = false
	tal.hp = tal.max_hp - 100.0   # ⚠ 别写死 400：max_hp 才 240，超上限时 heal() 会算出负数
	tg.hp = 5.0
	ht0 = tal.heal_total
	main.damage(tal, 30.0, tg)
	_check(absf((tal.heal_total - ht0) - 5.0) < 0.01,
		"对面只剩 5 血 → 只回 %.1f（不是按一刀 45 虚报）" % (tal.heal_total - ht0))

	# ③ 没盾：不反击、也不回血
	_setup(Vector2(420, 500))
	tal._sh_layers = 0
	tal.atk_on = false
	tal.hp = tal.max_hp - 100.0   # ⚠ 别写死 400：max_hp 才 240，超上限时 heal() 会算出负数
	ht0 = tal.heal_total
	main.damage(tal, 30.0, tg)
	_check(absf(tal.heal_total - ht0) < 0.001, "没盾挨打不回血")

	# ④ 比例参数生效：调成 0 就只砍不回
	_setup(Vector2(420, 500))
	tal.sh_gain = 999.0
	tal._sh_layers = 2
	tal.atk_on = false
	tal.hp = tal.max_hp - 100.0   # ⚠ 别写死 400：max_hp 才 240，超上限时 heal() 会算出负数
	tal.slash_heal = 0.0
	ht0 = tal.heal_total
	gh0 = tg.hp
	main.damage(tal, 30.0, tg)
	_check(tg.hp < gh0, "slash_heal = 0 时照样砍")
	_check(absf(tal.heal_total - ht0) < 0.001, "slash_heal = 0 时一点不回")

	# ⑤ 满血时不会顶破上限
	_setup(Vector2(420, 500))
	tal.sh_gain = 999.0
	tal._sh_layers = 2
	tal.atk_on = false
	tal.hp = tal.max_hp
	main.damage(tal, 30.0, tg)
	_check(tal.hp <= tal.max_hp + 0.001, "回血不顶破上限（%.1f / %.1f）" % [tal.hp, tal.max_hp])

	# ⑥ 近身斩不回血（用户要的是「反击」回血，主动进攻不算）
	_setup(Vector2(420, 500))
	tal.atk_on = false
	tal.hp = tal.max_hp - 100.0   # ⚠ 别写死 400：max_hp 才 240，超上限时 heal() 会算出负数
	tal._target = tg
	ht0 = tal.heal_total
	gh0 = tg.hp
	tal._melee_hit()
	_check(tg.hp < gh0, "近身斩照样出伤")
	_check(absf(tal.heal_total - ht0) < 0.001, "近身斩不回血（只有弹反回）")

	# ⑦ 致命一击 + 弹反回血 → 能把自己奶回来活下来（链路自然结果，写死成规矩）
	_setup(Vector2(420, 500))
	tal.sh_gain = 999.0
	tal._sh_layers = 2
	tal.atk_on = false
	tal.hp = 1.0
	main.damage(tal, 30.0, tg)
	_check(tal.alive, "挨了必死的一下，靠弹反回血活下来了")
	_check(tal.hp > 0.0, "血量 %.1f（> 0）" % tal.hp)

	print("\n[㉘] 开局自带三层护盾（2026-11-12 用户新增）")
	# ① 默认就是 3 层
	_setup(Vector2(620, 500))
	tal.sh_start = 3
	tal.on_spawn()
	_check(tal._sh_layers == 3, "开局 3 层（实 %d）" % tal._sh_layers)
	_check(tal.shield_up(), "shield_up() 立刻为真（有盾就能弹反）")
	# ② 开局那三层是【真盾】：吃伤害照样按比例挡
	tal.sh_gain = 999.0
	tal.hp = 1000.0
	tal.max_hp = 1000.0
	tal.slash_heal = 0.0          # 关掉弹反回血，免得补满看不出吸伤
	tal.atk_on = false
	main.damage(tal, 100.0, tg)
	_check(absf(tal.hp - 960.0) < 0.05, "第一层挡下四成（1000 → %.2f）" % tal.hp)
	_check(tal._sh_layers == 2, "用掉一层（剩 %d）" % tal._sh_layers)
	# ⚠ 2026-11-13 起「掉一层就进 1 秒冷却」，中间得把冷却走完才算下一次挨打
	tal.update(tal.counter_cd + 0.05)
	main.damage(tal, 100.0, tg)
	tal.update(tal.counter_cd + 0.05)
	main.damage(tal, 100.0, tg)
	_check(tal._sh_layers == 0, "三层正好被三次打光（剩 %d）" % tal._sh_layers)
	# ③ 开局的白送层数不影响「每 sh_gain 秒攒一层」的节奏：
	#    计时从 0 起，3 秒之前不该冒出第 4 层
	_setup(Vector2(700, 500))
	tal.sh_start = 3
	tal.sh_max = 6
	tal.sh_gain = 3.0
	tal.prep_len = 999.0          # 别让火雨干扰（火球打人也会掉盾）
	tal.on_spawn()
	_tick(120)                    # 2 秒
	_check(tal._sh_layers == 3, "2 秒时还是 3 层（实 %d）" % tal._sh_layers)
	_tick(70)                     # 累计 3.17 秒
	_check(tal._sh_layers == 4, "3 秒后攒到第 4 层（实 %d）" % tal._sh_layers)
	# ④ 可以被 sh_max 夹住，也能调成 0
	_setup(Vector2(700, 500))
	tal.sh_max = 6
	tal.sh_start = 99
	tal.on_spawn()
	_check(tal._sh_layers == 6, "sh_start 超上限时夹到 sh_max=6（实 %d）" % tal._sh_layers)
	_setup(Vector2(700, 500))
	tal.sh_start = 0
	tal.on_spawn()
	_check(tal._sh_layers == 0, "sh_start = 0 → 开场裸奔（实 %d）" % tal._sh_layers)
	# ⑤ 面板里有这一项
	var has_key := false
	for d in tal.param_defs():
		if str(d["key"]) == "sh_start":
			has_key = true
			_check(str(d["group"]) == "护盾", "面板分组 = %s" % str(d["group"]))
	_check(has_key, "面板里有 sh_start")

	# ═══════════════════════════════════════════════════════════
	print("\n[㉙] 近身斩触发距离（2026-11-12 用户报「莫名其妙不会近身斩」）")
	# atk_range 判的是【球心距】：存档里被调成 50，而两球半径和就 92+50=142，
	# 阈值比这还小 → 一刀都出不来。现在 _melee_reach() 给这个物理下限兜底
	_setup(Vector2(300, 500))
	tal.atk_range = 50.0
	tal.atk_on = true
	tal._target = tg
	# 贴住：球心距 = 两个半径和 + 4（再近就穿上去了）
	tg.pos = tal.pos + Vector2(tal.radius + tg.radius + 4.0, 0.0)
	_check(tal._melee_reach() >= tal.radius + tg.radius + 11.9,
		"atk_range=50 时阈值兜到贴脸（%.1f）" % tal._melee_reach())
	tal._atk_cd_t = 0.0
	tal._slash_t = 0.0
	tal._atk_t = 0.0
	for _i in 4:
		tal._update_melee(1.0 / 60.0)
	_check(tal._atk_t > 0.0, "贴脸时真的出刀了")

	# 隔远了照样一刀不出（兜底只管下限，不是无脑砍）
	_setup(Vector2(300, 500))
	tal.atk_range = 50.0
	tal.atk_on = true
	tal._target = tg
	tg.pos = tal.pos + Vector2(400.0, 0.0)
	tal._atk_cd_t = 0.0
	tal._atk_t = 0.0
	for _i in 4:
		tal._update_melee(1.0 / 60.0)
	_check(tal._atk_t <= 0.0, "隔 400 远不出刀")

	# 面板文案要写清楚这是球心距，别再让人以为"50 = 贴到 50 像素"
	var atk_lbl := ""
	for d in tal.param_defs():
		if str(d["key"]) == "atk_range":
			atk_lbl = str(d["label"])
	_check(atk_lbl.find("球心距") >= 0, "面板标明球心距：%s" % atk_lbl)

	# ═══════════════════════════════════════════════════════════
	print("\n[㉚] 反伤 1 秒限制（用户 2026-11-12：「反伤盾那个，1秒内只能用一次」）")
	_setup(Vector2(420, 500))
	tal.sh_gain = 999.0
	tal.atk_on = false
	tal.slash_burn = 0            # 关灼烧：不然 update 里烧血，后面「血量没变」全错
	tal._sh_layers = 5
	_check(absf(tal.counter_cd - 1.0) < 0.001, "默认冷却 1.0 秒（实 %.2f）" % tal.counter_cd)

	var d_hp0: float = tg.hp
	main.damage(tal, 20.0, tg)
	var d_hp1: float = tg.hp
	_check(d_hp1 < d_hp0, "第 1 下反击生效（%.1f → %.1f）" % [d_hp0, d_hp1])
	_check(tal._counter_cd_t > 0.9, "反击后冷却开始走（剩 %.2f 秒）" % tal._counter_cd_t)

	# 冷却里连挨两下：盾【不许】再掉层，一刀也不还
	# （用户 2026-11-13：以前是「照样掉层、只是不还刀」，一秒内能把三层打光）
	var d_lay: int = tal._sh_layers
	main.damage(tal, 20.0, tg)
	_check(tal._sh_layers == d_lay, "冷却里【不掉层】（保持 %d）" % tal._sh_layers)
	_check(absf(tg.hp - d_hp1) < 0.001, "冷却里不回刀（对面还是 %.1f）" % tg.hp)

	tal.update(0.5)
	d_lay = tal._sh_layers
	main.damage(tal, 20.0, tg)
	_check(absf(tg.hp - d_hp1) < 0.001, "0.5 秒时还是不给刀")
	_check(tal._sh_layers == d_lay, "0.5 秒那下也不掉层（还是 %d）" % tal._sh_layers)

	# 免伤口径：第一下打折，冷却里改由「盾碎余波」接管（余波单独在 [㉙] 测）
	# ⚠ 测完要把冷却值放回去，不然会污染下面「过了 1 秒恢复反击」那条
	var cd_keep: float = tal._counter_cd_t
	# ⚠ 单测「盾本身的折扣」时要把余波临时关掉：damage_mult 是 minf(盾, 余波)，
	#   余波还在的时候永远取更小的那个，看不出来盾自己算得对不对
	var guard_keep: float = tal._guard_t
	tal._guard_t = 0.0
	tal._counter_cd_t = 0.0
	_check(absf(tal.damage_mult() - (1.0 - tal.sh_cut)) < 0.01,
		"首次受伤有减伤（×%.2f）" % tal.damage_mult())
	tal._counter_cd_t = 1.0
	_check(absf(tal.damage_mult() - 1.0) < 0.001, "冷却中盾不再减伤（×1.00）")
	tal._counter_cd_t = cd_keep
	tal._guard_t = guard_keep

	# 走过 1 秒 → 恢复
	tal.update(0.6)
	main.damage(tal, 20.0, tg)
	_check(tg.hp < d_hp1 - 0.001, "过了 1 秒恢复反击（%.1f → %.1f）" % [d_hp1, tg.hp])

	# 没盾的时候：冷却与否都不还刀（老规矩，别被冷却掩盖掉）
	_setup(Vector2(420, 500))
	tal.sh_gain = 999.0
	tal.atk_on = false
	tal.slash_burn = 0
	tal._sh_layers = 0
	var d_hp2: float = tg.hp
	main.damage(tal, 20.0, tg)
	_check(absf(tg.hp - d_hp2) < 0.001, "没盾时不管冷却都不还刀")

	# 用户报的核心场景：三层盾，1 秒内被连打 5 下 → 只能掉 1 层
	# （放在最后：_setup 会重建球，前面的流程别被它打断）
	_setup(Vector2(420, 500))
	tal.sh_gain = 999.0
	tal.atk_on = false
	tal.slash_burn = 0
	tal._sh_layers = 3
	tal._counter_cd_t = 0.0
	for _i in 5:
		main.damage(tal, 10.0, tg)
	_check(tal._sh_layers == 2,
		"1 秒内连挨 5 下只掉 1 层（3 → %d）" % tal._sh_layers)

	# 走过冷却，再挨一下 → 才会掉第 2 层
	tal.update(maxf(tal.counter_cd, 0.0) + 0.05)
	main.damage(tal, 10.0, tg)
	_check(tal._sh_layers == 1, "冷却走完再挨一下才掉第 2 层（2 → %d）" % tal._sh_layers)

	# 面板里有这一项
	var cd_lbl := ""
	for d in tal.param_defs():
		if str(d["key"]) == "counter_cd":
			cd_lbl = str(d["label"])
	_check(cd_lbl.find("反伤") >= 0, "面板里有反伤冷却：%s" % cd_lbl)

	# ═══════════════════════════════════════════════════════════
	print("\n[㉛] 盾只画在战场上（用户 2026-11-12：库里的不该显示盾）")
	# ⚠ 2026-11-13 用户又截图：「打完一遍后库里的球还是有盾」。
	#   原因是图鉴/球库的图标会【优先复用名单里的真实球实例】画（codex.gd 的 _ball_of）：
	#     for x in players(): if x 的脚本 == s: b = x
	#   打完一局那颗球 world 还在、_sh_layers 还有剩 → 盾就进图标了。
	#   所以判据不能只靠 world，必须让「图标路径（draw_extra）根本不画盾」。
	var src: String = FileAccess.get_file_as_string("res://balls/talulah.gd")
	_check(src.length() > 5000, "能读到 talulah.gd 源码")
	var body_extra: String = _fn_body(src, "func draw_extra(")
	var body_shield: String = _fn_body(src, "func draw_shield(")
	_check(body_extra != "", "draw_extra 函数体解析出来了")
	_check(body_shield != "", "draw_shield 函数体解析出来了")
	_check(body_extra.find("_draw_shield_fire") < 0,
		"draw_extra 里【不】画盾（图标路径走它，盾就进不了库/图鉴）")
	_check(body_shield.find("_draw_shield_fire") >= 0,
		"draw_shield 里画盾（只有 main._draw_world 调它，天然只在战场）")

	# ⚠ 2026-11-24 图鉴重做：卡片逻辑从 main.gd 搬到了 codex.gd，
	#   检查点跟着搬（「复用名单实球」这件事没变，盾能溜进图标的通路还在）
	var src_codex: String = FileAccess.get_file_as_string("res://codex.gd")
	var body_codex: String = _fn_body(src_codex, "func _ball_of(")
	_check(body_codex.find("players()") >= 0,
		"图鉴详情确实会复用名单实球（这就是盾能溜进图标的通路，记着别再改回去）")

	# ═══════════════════════════════════════════════════════════
	#  [㉙] 盾碎余波：吸掉一层之后 3 秒内免伤从 90% 线性降到 0
	#     用户 2026-11-15：「盾不是会吸收0.9的伤害吗，加一个：盾吸收后塔露拉获得
	#     一个免伤90％持续衰减至0的效果，这个效果持续3秒，期间免伤从90降到零」
	# ═══════════════════════════════════════════════════════════
	print("\n[㉙] 盾碎余波：吸掉一层后 3 秒免伤从 90%% 降到 0")
	_setup(Vector2(900, 500), [], 999.0)      # prep 拉长，别让火雨插进来
	tal.sh_max = 6
	tal.sh_cut = 0.90
	tal.sh_gain = 99.0                        # 测的过程里别自己攒回层
	tal.sh_guard_on = true
	tal.sh_guard_sec = 3.0
	tal.sh_guard_cut = 0.90
	tal._sh_layers = 3
	tal._sh_t = 0.0
	tal._guard_t = 0.0
	tal._counter_cd_t = 0.0

	_check(tal._guard_t == 0.0, "开局没有余波")
	main.damage(tal, 100.0, tg)
	_check(absf(tal._guard_t - 3.0) < 0.001, "吸掉一层 → 余波计时 = %.2f 秒" % tal._guard_t)
	_check(tal._sh_layers == 2, "盾从 3 层变 2 层（实 %d）" % tal._sh_layers)
	# 刚吸完这一下：盾进了冷却不挡，全靠余波 → 只剩一成
	_check(absf(tal.damage_mult() - 0.10) < 0.01,
		"余波刚起来时只吃 %.0f%%（冷却里也没被盾顶掉）" % (tal.damage_mult() * 100.0))

	# ── 线性衰减：把层清掉，单独看余波（有层的话 minf 会被盾抢走，看不出曲线）
	tal._sh_layers = 0
	tal.update(1.5)
	_check(absf(tal._guard_t - 1.5) < 0.03, "1.5 秒后余波剩 %.2f 秒" % tal._guard_t)
	_check(absf(tal.damage_mult() - 0.55) < 0.03,
		"1.5 秒时只吃 %.0f%%（免伤掉到 45%% 附近）" % (tal.damage_mult() * 100.0))

	tal.update(1.6)
	_check(tal._guard_t == 0.0, "3 秒过后余波清零")
	_check(absf(tal.damage_mult() - 1.0) < 0.001,
		"余波结束、又没盾 → 吃满（×%.2f）" % tal.damage_mult())

	# ── 不连乘：盾挡九成 + 余波九成，同时满值也只取更强的那个
	#   连乘会变成 0.1 × 0.1 = 0.01，等于凭空无敌
	tal._sh_layers = 2
	tal._counter_cd_t = 0.0
	tal._guard_t = 3.0
	var both: float = tal.damage_mult()
	_check(both > 0.099 and both < 0.101,
		"盾 + 余波同时满值取更强那个（×%.3f；连乘会变 0.010）" % both)

	# ── 开关 / 起手为 0 → 根本不进余波
	tal.sh_guard_on = false
	tal._guard_t = 0.0
	tal._counter_cd_t = 0.0
	tal._sh_layers = 3
	main.damage(tal, 100.0, tg)
	_check(tal._guard_t == 0.0, "sh_guard_on = false → 不进余波")
	tal.sh_guard_on = true
	tal.sh_guard_cut = 0.0
	tal._counter_cd_t = 0.0
	tal._sh_layers = 3
	main.damage(tal, 100.0, tg)
	_check(tal._guard_t == 0.0, "起手免伤 0%% → 不进余波（不白跑一趟计时）")

	# ── 连吸两层是【刷新到满】，不是叠加成 3.4 / 6 秒
	tal.sh_guard_cut = 0.90
	tal._guard_t = 0.4
	tal._counter_cd_t = 0.0
	tal._sh_layers = 3
	tal._sh_flash = 0.0
	main.damage(tal, 100.0, tg)
	_check(absf(tal._guard_t - 3.0) < 0.001,
		"再吸一层刷新回 %.2f 秒（不是 0.4 + 3）" % tal._guard_t)

	# ── 端到端：满余波时同一记 100 只掉一成血
	tal.hp = 1000.0
	tal.max_hp = 1000.0
	tal._sh_layers = 0
	tal._counter_cd_t = 0.0
	tal._guard_t = 3.0
	var hp_a: float = tal.hp
	main.damage(tal, 100.0, tg)
	_check(absf((hp_a - tal.hp) - 10.0) < 0.5,
		"满余波挨 100 只掉 %.1f 血（该 10）" % (hp_a - tal.hp))

	# ── 只有余波没有层时，shield_up() 也得为真
	#   main._draw_world 只对 shield_up() 的球调 draw_shield，
	#   不然盾掉光之后那圈金色护体光根本没机会画出来
	tal._sh_layers = 0
	tal._guard_t = 1.0
	_check(tal.shield_up(), "只有余波时 shield_up() 仍为真（否则画不出来）")
	tal._guard_t = 0.0
	_check(not tal.shield_up(), "余波也没了 → shield_up() 为假")

	# ── 右侧数据栏的胶囊：直接写此刻还剩多少免伤
	tal._guard_t = 3.0
	tal.sh_guard_cut = 0.90
	var tag0 := ""
	for t in tal.hud_buffs():
		if String(t[0]).begins_with("免伤"):
			tag0 = String(t[0])
	_check(tag0 == "免伤 90%", "满余波时胶囊写「免伤 90%%」（实 %s）" % tag0)
	tal._guard_t = 1.5
	var tag1 := ""
	for t in tal.hud_buffs():
		if String(t[0]).begins_with("免伤"):
			tag1 = String(t[0])
	_check(tag1 == "免伤 45%", "余波掉一半时写「免伤 45%%」（实 %s）" % tag1)
	tal._guard_t = 0.0
	var tag2 := ""
	for t in tal.hud_buffs():
		if String(t[0]).begins_with("免伤"):
			tag2 = String(t[0])
	_check(tag2 == "", "余波结束后胶囊消失（实「%s」）" % tag2)

	# ═══════════════════════════════════════════════════════════
	#  层数语义不变：有层 = 有盾（main 靠 shield_up() 决定要不要调 draw_shield）
	var lib_tal = load("res://balls/talulah.gd").new()
	lib_tal.sh_start = 3
	lib_tal.on_spawn()
	_check(lib_tal.shield_up(), "有层数时 shield_up() 为真（main 才会调 draw_shield）")
	lib_tal._sh_layers = 0
	_check(not lib_tal.shield_up(), "没层数时 shield_up() 为假")
	lib_tal = null

	# ═══════════════════════════════════════════════════════════
	print("\n" + ("✅ 塔露拉球自检全绿：%d/%d" % [total, total] if fails == 0
		else "❌ 有 %d 项没过（共 %d 项）" % [fails, total]))
	quit()
