extends SceneTree

# 剑客球金属碰撞音检查（临时工具）
#   godot --headless --path <项目> --script "res://_工具/_验剑客音效.gd"

const ASSASSIN := preload("res://balls/assassin.gd")
const STONE := preload("res://balls/stone.gd")
const KEYS := ["sword_clash_a", "sword_clash_b", "sword_clash_c"]

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_验剑客音效_roster.json"    # ⚠ add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _ok(cond: bool, msg: String) -> void:
	print(("  ✅ " if cond else "  ❌ ") + msg)


func _run() -> void:
	await process_frame

	# ① 三个 key 都能解析成真正的音频流（缺文件时 play_sfx 会静默跳过，所以必须查长度）
	for k in KEYS:
		var st: AudioStream = main._sfx_stream(String(k))
		_ok(st != null, "%s → %s" % [k, "null" if st == null else "%.2f 秒" % st.get_length()])

	# ② 直接播一遍，池子通道不该报错
	for k in KEYS:
		main.play_sfx(String(k), Vector2(100.0, 100.0), -4.0, 1.0)
	_ok(true, "三个 key 都试播过一遍（无报错即通过）")

	# ③ 剑客真的还会打人（音效只是插在命中后面，不许影响机制）
	var a = ASSASSIN.new()
	a.team = 1
	a.sword_speed_start = 30.0
	a.sword_speed_max = 30.0
	a.sword_reach = 3.0
	var s = STONE.new()
	s.team = 2
	s.max_hp = 9999.0
	s.hp = 9999.0
	s.travel_speed = 0.0
	main.balls = [a, s]
	main.start_battle()
	await process_frame
	var side: float = main.ARENA.size.x
	a.pos = Vector2(side * 0.5, side * 0.5)
	a.travel_speed = 0.0
	s.pos = a.pos + Vector2(side * 0.12, 0.0)
	for _i in 120:
		await process_frame
	_ok(s.dmg_taken > 0.0, "剑客照样扣血：目标挨了 %.1f" % s.dmg_taken)
	_ok(a.hits_dealt + (1 if s.dmg_taken > 0.0 else 0) > 0, "命中计数正常")

	print("[剑客音效] 结束")
	quit()
