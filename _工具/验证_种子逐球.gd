extends SceneTree

# 逐球验证「球自身的随机也被种子锁定」：
#   对 BALL_TYPES 里每一颗球，各跟一个木桩单挑，用同一个种子跑两遍，
#   逐帧比对血量 / 位置 / 速度 / 生死的指纹。
#
#   godot --headless --path <项目> --script "res://_工具/验证_种子逐球.gd"
#
# 只要某个球自己 new 了一个随机源、或者结果依赖对象 id / 遍历顺序，
# 这里就会当场分叉。跑完删掉本次新写出来的回放文件。

var main = null
var _replays_before := {}


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_验证_逐球_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _snap_replays() -> void:
	var d := DirAccess.open("user://replays")
	if d == null:
		return
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if not d.current_is_dir():
			_replays_before[f] = true
		f = d.get_next()
	d.list_dir_end()


func _clean_replays() -> void:
	var d := DirAccess.open("user://replays")
	if d == null:
		return
	var kill: Array = []
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if not d.current_is_dir() and not _replays_before.has(f):
			kill.append(f)
		f = d.get_next()
	d.list_dir_end()
	for ff in kill:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://replays/" + str(ff)))


func _fp() -> String:
	var s := PackedStringArray()
	s.append("%.6f" % float(main.game_time))
	s.append(str(main.death_count))
	for b in main.balls:
		s.append("%.4f|%.6f,%.6f|%.6f,%.6f|%s" % [
			float(b.hp), b.pos.x, b.pos.y, b.vel.x, b.vel.y,
			"1" if b.alive else "0"])
	return ";".join(s)


# 一颗球 + 一个木桩，同种子跑一遍，返回逐帧指纹
func _one_run(scr) -> Array:
	var a = scr.new()
	a.world = main
	a.team = 1
	a.on_spawn()

	var t = load("res://ball_base.gd").new()
	t.world = main
	t.team = 2
	t.radius = 50.0
	t.hp = 400.0
	t.max_hp = 400.0
	t.contact_damage = 0.6
	t.on_spawn()

	main.balls = [a, t]
	main.next_seed = 12345
	main.start_battle()

	var sig: Array = []
	var guard := 0
	while str(main.state) == "battle" and guard < 1500:
		main._physics_process(1.0 / 60.0)
		sig.append(_fp())
		guard += 1
	return sig


func _first_diff(a: Array, b: Array) -> int:
	var n: int = mini(a.size(), b.size())
	for i in n:
		if a[i] != b[i]:
			return i
	return -1 if a.size() == b.size() else n


func _run() -> void:
	await process_frame
	main._recalc_layout()
	_snap_replays()

	print("\n===== 逐球：同种子 12345 各跑两遍，逐帧对比 =====")
	var bad := 0
	for scr in main.BALL_TYPES:
		var nm: String = str(scr.new().display_name)
		var A := _one_run(scr)
		var B := _one_run(scr)
		var d: int = _first_diff(A, B)
		if d < 0:
			print("  ✅ %-6s %4d 帧一致（%.1f 秒）" % [nm, A.size(), float(A.size()) / 60.0])
		else:
			bad += 1
			print("  ❌ %-6s 第 %d 帧分叉" % [nm, d])
			print("        A: %s" % str(A[d]))
			print("        B: %s" % str(B[d]))

	print("\n———— 结论 ————")
	if bad == 0:
		print("全部 %d 个球：同种子逐帧完全一致 —— 球自身的随机确实同一把锁" % main.BALL_TYPES.size())
	else:
		print("%d / %d 个球对不上，见上面分叉帧" % [bad, main.BALL_TYPES.size()])

	_clean_replays()
	quit(0)
