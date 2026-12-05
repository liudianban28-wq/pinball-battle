extends SceneTree

# 肉鸽模式数据层：存档读写 + 与 roster.json 的隔离
#   godot --headless --path <项目> --script "res://_工具/仿真_肉鸽.gd"
# ⚠ 跑完会把 rogue.json 原样还原，不留测试脏数据

const RD := preload("res://rogue_data.gd")
const ROSTER := "user://roster.json"
const ROGUE := "user://rogue.json"

var pass_n := 0
var fail_n := 0


func ok(cond: bool, what: String) -> void:
	if cond:
		pass_n += 1
		print("  ✅ ", what)
	else:
		fail_n += 1
		print("  ❌ ", what)


func _initialize() -> void:
	_run.call_deferred()


func _md5(p: String) -> String:
	if not FileAccess.file_exists(p):
		return "-"
	return FileAccess.get_md5(p)


func _run() -> void:
	# 先把用户真实的 rogue.json 记下来并从盘上拿走，
	# 跑的是「第一次进来」那条路；跑完原样还回去
	var rogue_backup := ""
	if FileAccess.file_exists(ROGUE):
		rogue_backup = FileAccess.get_file_as_string(ROGUE)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(ROGUE))
	var had_rogue := rogue_backup != ""

	var roster_before := _md5(ROSTER)

	print("── ① 默认留空 ──")
	var d = RD.new()
	var existed := d.load_save()
	ok(d.levels.is_empty(), "第一次进来关卡是空的（用户 2026-12-05：留空自己设计）")
	ok(not existed, "没有存档 → 用默认值（不落盘）")
	ok(d.player_path != "", "有默认出战球：%s" % d.player_path)

	var i0: int = d.add_level()
	ok(i0 == 0, "编辑器能建出第 1 关（下标 %d）" % i0)
	ok(d.level_enemy_count(0) == 1, "新建关卡默认带 1 个敌人（实为 %d）" % d.level_enemy_count(0))

	print("── ② 敌人覆盖值只写进 rogue.json ──")
	d.set_enemy_type(0, 0, "res://balls/fire.gd")
	d.levels[0]["enemies"][0]["hp"] = 12.5
	d.levels[0]["enemies"][0]["speed"] = 777.0
	d.levels[0]["enemies"][0]["radius"] = 33.0
	d.levels[0]["arena"] = 700.0
	d.add_level()
	d.save()

	var d2 = RD.new()
	ok(d2.load_save(), "存档能读回来")
	ok(d2.levels.size() == 2, "关卡数存住了（%d）" % d2.levels.size())
	ok(is_equal_approx(float(d2.levels[0]["arena"]), 700.0), "场景大小存住了（%s）" % str(d2.levels[0]["arena"]))
	var e0: Dictionary = d2.levels[0]["enemies"][0]
	ok(str(e0["type"]) == "res://balls/fire.gd", "敌人种类存住了（%s）" % str(e0["type"]))
	ok(is_equal_approx(float(e0["hp"]), 12.5), "敌人血量存住了（%s）" % str(e0["hp"]))

	print("── ③ make_enemy 真的按覆盖值造球 ──")
	var b = d2.make_enemy(e0)
	ok(b != null, "造出了球")
	if b != null:
		ok(is_equal_approx(b.max_hp, 12.5), "血量 12.5（实为 %.2f）" % b.max_hp)
		ok(is_equal_approx(b.hp, 12.5), "当前血量也是 12.5（实为 %.2f）" % b.hp)
		ok(is_equal_approx(b.travel_speed, 777.0), "速度 777（实为 %.0f）" % b.travel_speed)
		ok(is_equal_approx(b.radius, 33.0), "半径 33（实为 %.0f）" % b.radius)
		ok(str(b.display_name) == "焰苇球", "种类是焰苇球（实为 %s）" % str(b.display_name))

	print("── ④ 与 roster.json 完全隔离 ──")
	var roster_after := _md5(ROSTER)
	ok(roster_before == roster_after,
		"roster.json 一个字节都没动（%s → %s）" % [roster_before, roster_after])
	ok(ROGUE != ROSTER, "两个存档是不同文件")

	# 收尾：把用户原来的 rogue.json 还回去
	if had_rogue:
		var f := FileAccess.open(ROGUE, FileAccess.WRITE)
		if f != null:
			f.store_string(rogue_backup)
			f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(ROGUE))
	print("（已还原 rogue.json）")

	print("")
	print("—— 共 %d 项，失败 %d 项 ——" % [pass_n + fail_n, fail_n])
	if fail_n == 0:
		print("✅ 全过")
	quit()
