extends SceneTree

# 2026-12-03 用户三条改动的实证：
#   ① 沉默期间 cd 冻结（不清空、也不偷偷往下读）
#   ② 大圣进入亡语（pending_death）时，魔术球依然能复制它本体
#   ③ 电弧特效时长 = 封技时长（独立参数已删）
#
# 跑法：
#   godot --headless --path <项目> --script "res://_工具/仿真_封技冻结.gd"

const QOL := preload("res://balls/queen_of_light.gd")
const MAGIC := preload("res://balls/magician.gd")
const MUSIC := preload("res://balls/music.gd")
const SWORD := preload("res://balls/sword.gd")
const SNOW := preload("res://balls/first_snow.gd")
const MAODIE := preload("res://balls/maodie.gd")
const SHOTGUN := preload("res://balls/shotgun.gd")
const BANI := preload("res://balls/bani.gd")
const TALULAH := preload("res://balls/talulah.gd")
const DASHENG := preload("res://balls/dasheng.gd")
const MK := preload("res://balls/mage_knight.gd")
const JOHNNY := preload("res://balls/johnny.gd")
const STONE := preload("res://balls/stone.gd")

var pass_n := 0
var fail_n := 0


func _initialize() -> void:
	_run.call_deferred()


func ok(cond: bool, what: String) -> void:
	if cond:
		pass_n += 1
		print("  ✅ ", what)
	else:
		fail_n += 1
		print("  ❌ ", what)


func _mk(scr, main, team: int) -> Object:
	var b = scr.new()
	b.world = main
	b.team = team
	b.pos = Vector2(300, 400)
	b.vel = Vector2(60, 0)
	b.on_spawn()
	return b


func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	await process_frame

	print("── ① 沉默期间冷却冻结 ──")

	# 光之女皇：三个冷却一个都不许被清空
	var q = _mk(QOL, main, 1)
	q.beam_cd_t = 1.20
	q.rainbow_cd_t = 0.70
	q.ult_cd_t = 0.30
	q.silence(3.0)
	ok(absf(q.beam_cd_t - 1.20) < 0.0001, "光女 · 封技那一刻光矢冷却不变（%.2f）" % q.beam_cd_t)
	ok(absf(q.rainbow_cd_t - 0.70) < 0.0001, "光女 · 彩虹冷却不变（%.2f）" % q.rainbow_cd_t)
	ok(absf(q.ult_cd_t - 0.30) < 0.0001, "光女 · 太阳舞内置冷却不变（%.2f）" % q.ult_cd_t)
	q.update(1.0)
	ok(absf(q.beam_cd_t - 1.20) < 0.0001, "光女 · 沉默 1 秒后冷却原地不动（%.2f）" % q.beam_cd_t)
	q.unsilence()
	q.update(0.5)
	ok(q.beam_cd_t < 1.20, "光女 · 解封后冷却接着往下读（%.2f）" % q.beam_cd_t)

	# 魔术球自己
	var m = _mk(MAGIC, main, 1)
	m._cd = 2.50
	m.morph_left = 5.00
	m.silence(2.0)
	ok(absf(m._cd - 2.50) < 0.0001, "魔术球 · 暗丝冷却不被清空（%.2f）" % m._cd)
	ok(absf(m.morph_left - 5.00) < 0.0001, "魔术球 · 变身计时不被清空（%.2f）" % m.morph_left)
	m.update(1.0)
	ok(absf(m._cd - 2.50) < 0.0001, "魔术球 · 沉默 1 秒后暗丝冷却不动（%.2f）" % m._cd)

	# 其它走「收招即重置」的球，统一验证 interrupt_skill 不再写满
	var cases := [
		["音符球 cool_t", _mk(MUSIC, main, 1), "cool_t", 2.20],
		["剑客 atk_t", _mk(SWORD, main, 1), "atk_t", 1.10],
		["初雪 frost_t", _mk(SNOW, main, 1), "frost_t", 1.30],
		["耄耋 huff_t", _mk(MAODIE, main, 1), "huff_t", 1.40],
		["霰弹 cool_t", _mk(SHOTGUN, main, 1), "cool_t", 0.90],
		["班尼 sigil_t", _mk(BANI, main, 1), "sigil_t", 0.80],
		["塔露拉 _wave_cd", _mk(TALULAH, main, 1), "_wave_cd", 0.60],
		["法战 cd_t", _mk(MK, main, 1), "cd_t", 0.55],
		["强尼 _cd", _mk(JOHNNY, main, 1), "_cd", 1.70],
	]
	for c in cases:
		var b = c[1]
		var key: String = c[2]
		var before: float = c[3]
		b.set(key, before)
		b.silence(3.0)
		ok(absf(float(b.get(key)) - before) < 0.0001, "%s 封技后保持 %.2f（实为 %.2f）" % [c[0], before, float(b.get(key))])

	# 法战 / 强尼：沉默期间不许偷偷读
	var mk = _mk(MK, main, 1)
	mk.cd_t = 1.00
	mk.silence(3.0)
	mk.update(1.0)
	ok(absf(mk.cd_t - 1.00) < 0.0001, "法战 · 沉默期间 cd 不往前读（%.2f）" % mk.cd_t)

	var jn = _mk(JOHNNY, main, 1)
	jn._cd = 1.00
	jn.silence(3.0)
	jn.update(1.0)
	ok(absf(jn._cd - 1.00) < 0.0001, "强尼 · 沉默期间 cd 不往前读（%.2f）" % jn._cd)

	print("── ② 大圣进入亡语时魔术球照样能变它 ──")

	var ds = _mk(DASHENG, main, 2)
	ds.pending_death = true          # 本体 0 血、正在放毛猴、等毛猴全灭才结算
	ok(ds.is_gone(), "大圣此刻 is_gone() = true（老写法就是被这一句挡掉的）")
	var m2 = _mk(MAGIC, main, 1)
	main.balls = [m2, ds]
	main.mimic.forms.clear()
	main.mimic.requests.clear()
	main.mimic.request(m2)
	main.mimic.tick(main, 0.016)
	ok(main.mimic.forms.size() == 1, "魔术球真的变身了（forms = %d）" % main.mimic.forms.size())
	var got_script = null
	for f in main.mimic.forms:
		got_script = f.get_script()
	ok(got_script == DASHENG, "变成的就是大圣本体（不是毛猴、也不是变不了）")

	print("── ③ 电弧时长跟封技时长一致 ──")

	var keys: Array = []
	for d in MAGIC.new().param_defs():
		keys.append(d["key"])
	ok(not keys.has("shock_duration"), "参数页里已经没有独立的「电弧反馈时长」")
	ok(keys.has("silence_duration"), "封技时长还在，电弧跟着它走")

	var m3 = _mk(MAGIC, main, 1)
	m3.silence_duration = 4.0
	m3.thread_interval = 0.1
	m3.aim_spread = 0.0
	var foe = _mk(QOL, main, 2)
	foe.pos = Vector2(400, 400)
	foe.travel_speed = 0.0
	main.balls = [m3, foe]
	m3.on_battle_reset()
	m3._cd = 0.0
	m3.update(0.05)
	m3.update(0.2)
	ok(absf(foe.silence_t - 4.0) < 0.15, "命中的封技时长 = 4.00 秒（实为 %.2f）" % foe.silence_t)

	print("── ④ 石头球被沉默后不许站死 ──")
	# 老 bug：_burst() 一开头就 return，而「回到满速、重新减速」写在 return 之后，
	# 于是 slow_t 停在末尾 / run_speed 卡在 0 —— 沉默一下就永久站死，解封也滚不起来
	var st = _mk(STONE, main, 1)
	st.slow_time = 0.5
	st.on_battle_reset()
	st.silence(3.0)
	for _i in 50:                       # 0.83s：够了减速一整轮（0.5s）+ 重新起速
		st.update(1.0 / 60.0)
	ok(st.run_speed > 1.0, "沉默期间照常滚（run_speed = %.1f，老代码这里会是 0）" % st.run_speed)
	ok(st.burst_count == 0, "沉默期间一块石头都不许甩（burst_count = %d）" % st.burst_count)
	ok(st._wanted_speed() > 1.0, "_wanted_speed 不为 0（为 0 的话 main 会把 vel 锁死）")
	st.unsilence()
	var fired := false
	for _i in 120:
		st.update(1.0 / 60.0)
		if st.burst_count > 0:
			fired = true
			break
	ok(fired, "解封后恢复甩石头（burst_count = %d）" % st.burst_count)

	print("")
	print("—— 共 %d 项，失败 %d 项 ——" % [pass_n + fail_n, fail_n])
	if fail_n == 0:
		print("✅ 全过")
	quit()
