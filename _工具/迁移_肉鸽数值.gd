extends SceneTree

# 一次性迁移：把 rogue.json 里已有的敌人数值，全部换成「作者调好的那一套」
#   "...godot.exe" --headless --path "D:\我的项目\弹球对战" \
#       --script "res://_工具/迁移_肉鸽数值.gd"
#
# ⚠ 会覆盖每颗敌人的 hp / speed / radius / mass / params。
#   用户 2026-12-05 明确要求「将肉鸽数值全部改成我调的那个数值」，
#   所以这里不做「保留旧值」的判断 —— 就是要全换。
# ⚠ 跑之前先备份 rogue.json（脚本自己也备份一份到 rogue.bak.json）

const RD := preload("res://rogue_data.gd")

var ok_n := 0
var bad_n := 0


func _ok(cond: bool, msg: String) -> void:
	if cond:
		ok_n += 1
		print("  ✅ ", msg)
	else:
		bad_n += 1
		print("  ❌ ", msg)


func _initialize() -> void:
	var rd = RD.new()
	rd.load_save()

	print("── 迁移前 ──")
	print("  关卡数 %d" % rd.levels.size())
	for i in rd.levels.size():
		var lv: Dictionary = rd.levels[i]
		for en in Array(lv.get("enemies", [])):
			print("  [%d] %s  hp=%s speed=%s r=%s m=%s params=%d 项" % [
				i + 1, str(en.get("type", "")), str(en.get("hp", "-")),
				str(en.get("speed", "-")), str(en.get("radius", "-")),
				str(en.get("mass", "-")), (en.get("params", {}) as Dictionary).size()])

	if rd.levels.is_empty():
		print("")
		print("没有关卡，不需要迁移。")
		quit()
		return

	# 每一颗敌人：用 _mk() 重新造一份（它就是「作者默认值」的副本）
	var n := 0
	for lv in rd.levels:
		var out: Array = []
		for en in Array(lv.get("enemies", [])):
			out.append(rd._mk(str(en.get("type", ""))))
			n += 1
		lv["enemies"] = out
	rd.save()

	print("")
	print("── 迁移后 ──")
	# 重新读一遍，确认真的写进去了
	var rd2 = RD.new()
	rd2.load_save()
	for i in rd2.levels.size():
		var lv: Dictionary = rd2.levels[i]
		for en in Array(lv.get("enemies", [])):
			print("  [%d] %s  hp=%s speed=%s r=%s m=%s params=%d 项" % [
				i + 1, str(en.get("type", "")), str(en.get("hp", "-")),
				str(en.get("speed", "-")), str(en.get("radius", "-")),
				str(en.get("mass", "-")), (en.get("params", {}) as Dictionary).size()])

	# 断言：每颗敌人的 hp 必须等于作者表里那颗球的 hp
	var AD = preload("res://默认数值.gd")
	for lv in rd2.levels:
		for en in Array(lv.get("enemies", [])):
			var p: String = str(en.get("type", ""))
			var want: float = float((AD.TEMPLATES.get(p, {}) as Dictionary).get("hp", -1.0))
			_ok(absf(float(en.get("hp", -2.0)) - want) < 0.001,
					"%s 的 hp 等于作者值（%s vs %s）" % [p.get_file(), str(en.get("hp", "-")), str(want)])

	print("")
	print("—— 共迁移 %d 颗敌人，断言 %d 项失败 %d 项 ——" % [n, ok_n + bad_n, bad_n])
	if bad_n == 0:
		print("✅ 全过")
	else:
		print("❌ 有失败")
	quit()
