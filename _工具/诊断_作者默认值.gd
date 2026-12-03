extends SceneTree

# 模拟「别人第一次打开」：save_path 指向一个不存在的文件
# → _load_roster() 失败 → 应当走 _apply_author_defaults()

var m = null
var lines: Array[String] = []

func _initialize() -> void:
	var da := DirAccess.open("user://")
	if da != null and da.file_exists("_diag_missing_roster.json"):
		da.remove("_diag_missing_roster.json")
	m = load("res://main.tscn").instantiate()
	m.save_path = "user://_diag_missing_roster.json"
	root.add_child(m)
	_run.call_deferred()

func _log(s: String) -> void:
	lines.append(s)

func _run() -> void:
	await process_frame
	await process_frame

	var adv = load("res://默认数值.gd")
	_log("默认数值.gd 模板数 = %d" % adv.TEMPLATES.size())
	_log("main.templates 数 = %d" % m.templates.size())
	_log("time_limit = %.2f（作者 0.00）" % m.time_limit)
	_log("arena_side = %.2f（作者 820.00）" % m.arena_side)
	_log("balls 数 = %d" % m.balls.size())
	_log("")

	var ok := 0
	var bad := 0
	for b in m.balls:
		var scr = b.get_script()
		var key: String = scr.resource_path if scr is Script else ""
		var t: Dictionary = adv.TEMPLATES.get(key, {})
		if t.is_empty():
			_log("  [无模板] %s" % key)
			continue
		var name_s: String = str(t.get("display_name", key))
		var want_hp := float(t.get("hp", b.max_hp))
		var want_r := float(t.get("radius", b.radius))
		var want_m := float(t.get("mass", b.mass))
		var dh := absf(b.max_hp - want_hp)
		var dr := absf(b.radius - want_r)
		var dm := absf(b.mass - want_m)
		var good := dh < 0.02 and dr < 0.02 and dm < 0.02
		if good:
			ok += 1
		else:
			bad += 1
		_log("  %s %-8s hp %.1f/%.1f  r %.1f/%.1f  m %.1f/%.1f"
			% ["✅" if good else "❌", name_s, b.max_hp, want_hp, b.radius, want_r, b.mass, want_m])

	_log("")
	_log("比对结果：一致 %d 个 / 不一致 %d 个" % [ok, bad])

	var f := FileAccess.open("user://_diag_author.txt", FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(lines))
		f.close()

	# 只打少量，避免 headless 输出阻塞
	print("[DIAG] 模板=%d balls=%d 一致=%d 不一致=%d" % [m.templates.size(), m.balls.size(), ok, bad])
	for s in lines:
		if s.begins_with("❌") or s.begins_with("  ❌"):
			print("[DIAG] ", s)
	quit()
