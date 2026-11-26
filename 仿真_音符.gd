extends SceneTree

# 音符球无头仿真：验证「波每折返一遍就扣一遍血」
# 用法（Git Bash）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --headless --path "D:\我的项目\弹球对战" --script "res://仿真_音符.gd"
# 这里两个球都不动，只跑 update（波的计算全在 update 里），所以不需要抄物理

const MUSIC := preload("res://balls/music.gd")
const ARENA := Rect2(0, 0, 1400, 1400)


# 靶子：不动、血厚、记录自己被禁锢了几次
class Dummy extends "res://ball_base.gd":
	var stun_calls := 0
	func _init() -> void:
		display_name = "木桩"
		radius = 60.0
		hp = 999999.0
		max_hp = 999999.0
		mass = 40.0
		travel_speed = 0.0
		contact_damage = 0.0
	func stays_still() -> bool:
		return false
	func speed_now() -> float:
		return 0.0
	func apply_stun(dur: float, dir: Vector2) -> void:
		stun_calls += 1
		super.apply_stun(dur, dir)


class Harness extends RefCounted:
	var balls: Array = []
	var ARENA := Rect2(0, 0, 1400, 1400)
	var hits := {}
	var game_time := 0.0
	var state := "battle"
	var trace := false
	var death_count := 0   # 本局已经死了几个（同步自 main.gd，给死亡顺位编号）

	func damage(target, amount: float, source = null) -> bool:
		# ⚠ 同步自 main.gd：返回 bool，球脚本靠它判断「这一下到底有没有打到人」
		if not target.alive:
			return false
		if amount <= 0.0:
			return false
		if source != null and source != target and source.is_ally(target):
			return false
		# ⚠ 同步自 main.gd：输出端加伤（班尼球的阵法）。要在 raw 之前乘，
		#   这样对方记的等效抗伤也是「加了成之后本该打多少」
		if source != null and source != target:
			var om: float = source.out_damage_mult()
			if om > 1.0:
				# 同步自 main.gd：把「加成多打出来的那一截」记到给加成的人头上
				var plain: float = amount
				amount = _q(amount * om)
				var bonus: float = amount - plain
				var granter = source.buff_src
				if bonus > 0.0 and granter != null and granter != target and granter != source:
					granter.buff_dealt = _q(float(granter.buff_dealt) + bonus)
		# ⚠ 同步自 main.gd：无敌期（激光开火 / 耄耋扑击）挨的打不掉血，
		#   但等效抗伤照记 —— 这一下是实打实挨上的，口径跟普通抗伤一致
		if target.immune_now():
			target.dmg_absorbed = _q(target.dmg_absorbed + minf(amount, target.hp))
			return false
		var raw: float = amount
		# ⚠ 同步自 main.gd：挨打额度（光之女皇球开太阳舞时整段最多吃 N 点）
		if target.has_method("damage_cap"):
			var cap_amt: float = target.damage_cap(amount)
			if cap_amt < amount:
				amount = maxf(cap_amt, 0.0)
				if amount <= 0.0:
					target.dmg_absorbed = _q(target.dmg_absorbed + minf(raw, target.hp))
					return false
		var mult: float = target.damage_mult()
		if mult < 1.0:
			amount = _q(amount * clampf(mult, 0.0, 1.0))
			if amount <= 0.0:
				amount = 0.01
		target.dmg_absorbed = _q(target.dmg_absorbed + minf(raw, target.hp))
		target.dmg_taken = _q(target.dmg_taken + amount)
		if source != null:
			source.dmg_dealt = _q(source.dmg_dealt + amount)
			source.dmg_raw_dealt = _q(source.dmg_raw_dealt + raw)
		var hp_floor: float = 0.0
		if target.has_method("hp_floor"):
			hp_floor = maxf(target.hp_floor(), 0.0)
		target.hp = _q(maxf(hp_floor, maxf(0.0, target.hp - amount)))
		hits[target] = hits.get(target, 0.0) + amount
		if target.hp <= 0.0:
			target.alive = false
			target.death_order = death_count + 1
			death_count += 1
			if source != null and source != target:
				source.kills += 1
		return true

	func _q(v: float) -> float:
		return roundf(v * 100.0) / 100.0


func _run(w, seconds: float) -> void:
	var dt := 1.0 / 60.0
	var n: int = int(seconds / dt)
	for _i in n:
		w.game_time += dt
		for b in w.balls:
			if not b.alive:
				continue
			b.contacts_now = {}
			b.update(dt)


# 摆一局：音符球在 src，木桩在 dst，跑 secs 秒
# 返回 {每波命中次数的分布, 总命中次数, 扣掉的血, 禁锢次数}
func _trial(src: Vector2, dst: Vector2, secs: float, reach: float = 700.0) -> Dictionary:
	var w := Harness.new()
	var m = MUSIC.new()
	m.pos = src
	m.team = 1
	m.travel_speed = 0.0
	m.contact_damage = 0.0
	m.vel = Vector2.ZERO
	var d := Dummy.new()
	d.pos = dst
	d.team = 2
	d.vel = Vector2.ZERO
	w.balls = [m, d]
	m.world = w
	d.world = w
	m.on_spawn()
	d.on_spawn()

	# 放快一点，30 秒里能攒出足够多道波来比较
	m.wave_interval = 2.0
	m.wave_interval_step = 0.1
	m.wave_interval_min = 1.0
	m.wave_reach = reach
	m.cool_t = 2.0     # on_spawn 里按旧的间隔设过 cool_t，这里补一下

	var per_wave: Array = []      # 每道波最终扫了它几次
	var wave_id := 0
	var dt := 1.0 / 60.0
	var frames: int = int(secs / dt)
	for _i in frames:
		_run(w, dt)
		# 给每道波贴个编号，好把「同一道波」的命中数归到一起
		for wv in m.waves:
			if not wv.has("_sim_id"):
				wv["_sim_id"] = wave_id
				wave_id += 1
				per_wave.append(0)
			var cur: int = int(wv["hit"].get(d, 0))
			var idx: int = int(wv["_sim_id"])
			if cur > int(per_wave[idx]):
				per_wave[idx] = cur

	var total_hits := 0
	for v in per_wave:
		total_hits += int(v)

	return {
		"per_wave": per_wave,
		"total_hits": total_hits,
		"dealt": w.hits.get(d, 0.0),
		"stuns": d.stun_calls,
		"waves": wave_id,
		# ⚠ 期望值必须从球实例读，不能写死。以前这里是 * 2.0，
		#   一改 music.gd 的 wave_damage 仿真就满屏假报警
		"dmg_per_hit": float(m.wave_damage),
	}


func _hist(per_wave: Array) -> String:
	var cnt := {}
	for v in per_wave:
		var k: int = int(v)
		cnt[k] = int(cnt.get(k, 0)) + 1
	var keys: Array = cnt.keys()
	keys.sort()
	var out: Array = []
	for k in keys:
		out.append("%d次×%d道" % [k, cnt[k]])
	return "  ".join(out)


func _report(tag: String, r: Dictionary) -> void:
	var per: float = float(r["dmg_per_hit"])
	var expect: float = float(r["total_hits"]) * per
	print("  %s" % tag)
	print("    放波 %d 道，命中合计 %d 次 → 分布 %s"
		% [r["waves"], r["total_hits"], _hist(r["per_wave"])])
	print("    每道波的命中序列 %s" % str(r["per_wave"]))
	print("    实际扣血 %.1f  /  按次数应扣 %.1f（%.1f × %d）   %s"
		% [r["dealt"], expect, per, int(r["total_hits"]),
			"✅ 对得上" if absf(float(r["dealt"]) - expect) < 0.01 else "❌ 对不上"])
	print("    被禁锢 %d 次（每道波最多 1 次）   %s"
		% [r["stuns"], "✅" if int(r["stuns"]) <= int(r["waves"]) else "❌ 定太多次"])


func _init() -> void:
	print("=== 音符球 · 波折返命中次数 ===")
	print("（期望值现读 music.gd 的 wave_damage，一道波扫几次就该有几个它）")

	print("\n[1] 木桩在波源边上，默认波程 700（只够走半场）")
	_report("波源(300,300)  木桩(430,360)", _trial(Vector2(300, 300), Vector2(430, 360), 30.0))

	print("\n[2] 木桩在场地中央，默认波程 700")
	_report("波源(300,300)  木桩(700,700)", _trial(Vector2(300, 300), Vector2(700, 700), 30.0))

	print("\n[3] 波程拉满 2000：波兜满全场再折返，看次数是否跟着涨")
	_report("波源(300,300)  木桩(430,360)",
		_trial(Vector2(300, 300), Vector2(430, 360), 30.0, 2000.0))
	_report("波源(300,300)  木桩(700,700)",
		_trial(Vector2(300, 300), Vector2(700, 700), 30.0, 2000.0))
	_report("波源(300,300)  木桩(1320,1320)",
		_trial(Vector2(300, 300), Vector2(1320, 1320), 30.0, 2000.0))

	print("\n[4] 波源贴墙、木桩贴同一面墙（近距离来回弹，次数最多）")
	_report("波源(120,700)  木桩(120,1320)", _trial(Vector2(120, 700), Vector2(120, 1320), 30.0, 2000.0))

	print("\n[5] 木桩紧贴波源（同一位置附近，看会不会漏算）")
	_report("波源(700,700)  木桩(760,700)", _trial(Vector2(700, 700), Vector2(760, 700), 20.0, 2000.0))
	quit()
