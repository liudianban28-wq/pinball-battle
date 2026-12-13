extends SceneTree
# 数值库自检：保存 → 列表 → 启用 → 数值回填，一条龙。
# ⚠ save_path 必须在 add_child 之前设，否则会写真实存档。

var _ok := 0
var _bad := 0

func _ok_(cond: bool, msg: String) -> void:
	if cond:
		_ok += 1
		print("  ✅ ", msg)
	else:
		_bad += 1
		print("  ❌ ", msg)


func _init() -> void:
	var main = load("res://main.tscn").instantiate()
	main.save_path = "user://_datatest.json"
	get_root().add_child.call_deferred(main)
	_run.call_deferred(main)


func _run(main) -> void:
	await process_frame
	await process_frame
	print("[TEST] 场景就绪 balls=", main.balls.size(), " templates=", main.templates.size())

	# 记一套基准
	var bt := "res://balls/mage_knight.gd"
	var before: float = float(main.templates.get(bt, {}).get("barrier_track", -1.0))
	print("[TEST] barrier_track 当前 = ", before)

	# 打开页面
	main._open_data_library()
	await process_frame
	print("[TEST] 数据页构建完成")
	_ok_(main._loadout_hint != null, "页面控件建立（提示条存在）")

	# 保存一版
	main._loadout_save()
	await process_frame
	var files: Array = main._loadout_files()
	print("[TEST] 版本文件：", files)
	_ok_(files.size() >= 1, "保存后至少有一个版本")

	# 落地的内容能读回
	var p: String = main.LOADOUT_DIR.path_join(str(files[0]))
	var txt := FileAccess.get_file_as_string(p)
	var d = JSON.parse_string(txt)
	_ok_(typeof(d) == TYPE_DICTIONARY, "版本文件是合法 JSON")
	if typeof(d) == TYPE_DICTIONARY:
		_ok_(typeof(d.get("templates", null)) == TYPE_DICTIONARY, "里面带 templates")
		_ok_((d.get("templates", {}) as Dictionary).size() == main.templates.size(),
			"模板套数一致 %d" % (d.get("templates", {}) as Dictionary).size())

	# 改坏再启用，看能不能拉回来
	main.templates[bt]["barrier_track"] = 1.0
	main._loadout_apply(d)
	await process_frame
	var after: float = float(main.templates.get(bt, {}).get("barrier_track", -1.0))
	_ok_(absf(after - before) < 0.01, "启用后 barrier_track 回到 %0.1f（实际 %0.1f）" % [before, after])

	# 剪贴板往返
	DisplayServer.clipboard_set(txt)
	main._loadout_paste()
	await process_frame
	var n2: int = main._loadout_files().size()
	_ok_(n2 > files.size(), "粘贴后多出一个版本（%d → %d）" % [files.size(), n2])

	print("\n[RESULT] ok=%d bad=%d" % [_ok, _bad])
	quit(0 if _bad == 0 else 1)
