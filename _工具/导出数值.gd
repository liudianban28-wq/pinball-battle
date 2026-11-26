extends SceneTree
# 把一个 roster.json 里的【每一颗球的每一格参数】导成人看的 markdown
#   用法：
#     godot --headless --path <项目> --script "res://_工具/导出数值.gd" -- \
#        --roster="C:/Users/xxx/AppData/Roaming/Godot/app_userdata/弹球对战/roster.json" \
#        --out="D:/我的项目/弹球对战/_版本存档/v1.0.0/我的数值.md" \
#        --title="v1.0.0"
#
#   ⚠ 只读 roster，绝不写回。main 的 --script 保护会把存档切到临时文件，碰不到玩家的真存档。

const BB := preload("res://ball_base.gd")

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_导出数值_scratch.json"
	root.add_child(main)
	_run.call_deferred()


func _arg(key: String, def := "") -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + key + "="):
			return a.split("=", true, 1)[1]
	return def


func _run() -> void:
	await process_frame
	await process_frame

	var roster_path := _arg("roster")
	var out_path := _arg("out")
	var title := _arg("title", "当前数值")
	if roster_path == "" or out_path == "":
		print("[导出] 缺 --roster= 或 --out=")
		quit()
		return

	var txt := FileAccess.get_file_as_string(roster_path)
	var data = JSON.parse_string(txt)
	if typeof(data) != TYPE_DICTIONARY:
		print("[导出] roster 读不出来：", roster_path)
		quit()
		return

	var tpl: Dictionary = data.get("templates", {})
	var balls: Array = data.get("balls", [])
	var arena = data.get("arena", {})
	var tl := float(data.get("time_limit", 0.0))
	var matches: Array = data.get("matches", [])

	var md: Array = []
	md.append("# 弹球对战 · %s · 我的数值" % title)
	md.append("")
	md.append("> 从存档 `roster.json` 原样导出，一个数都没改。")
	md.append("> 存档里记的只有【你动过的球】和【最后用过的模板】，没动过的球用的是代码默认值。")
	md.append("")
	md.append("## 对局设置")
	md.append("")
	md.append("| 项目 | 值 |")
	md.append("|---|---|")
	md.append("| 场地边长 | %s |" % str(arena.get("side", "?")))
	md.append("| 场地自定义 | %s |" % ("是" if bool(arena.get("custom", false)) else "否"))
	md.append("| 单局时长 | %s 秒 |" % str(tl))
	md.append("| 历史战绩条数 | %d |" % matches.size())
	md.append("| 存档里的球数 | %d |" % balls.size())
	md.append("")

	# ── 当前名单
	md.append("## 当前名单")
	md.append("")
	if balls.is_empty():
		md.append("_（空）_")
	else:
		for rec in balls:
			var t := str(rec.get("type", "")).get_file().get_basename()
			md.append("- `%s`" % t)
	md.append("")

	# ── 每一颗球（模板里的最后值）
	md.append("## 每颗球调过的数值")
	md.append("")
	var keys: Array = tpl.keys()
	keys.sort()
	for k in keys:
		var scr: GDScript = load(str(k))
		if scr == null:
			md.append("### %s（脚本加载失败）" % str(k).get_file())
			md.append("")
			continue
		var b = scr.new()
		b.world = main
		var ps: Dictionary = tpl[k]
		BB.apply_saved_params(b, ps)
		md.append("### %s　`%s`" % [str(b.display_name), str(k).get_file()])
		md.append("")
		var groups: Dictionary = {}
		var order: Array = []
		for d in b.param_defs():
			var g := str(d.get("group", "其它"))
			if not groups.has(g):
				groups[g] = []
				order.append(g)
			groups[g].append(d)
		for g in order:
			md.append("**%s**" % g)
			md.append("")
			md.append("| 参数 | 值 | 键名 |")
			md.append("|---|---|---|")
			for d in groups[g]:
				var key := str(d["key"])
				var tv := str(d.get("type", "num"))
				var v = b.get(key)
				var vs := ""
				match tv:
					"bool":
						vs = "开" if bool(v) else "关"
					"color":
						var c: Color = v
						vs = "#%02x%02x%02x" % [int(round(c.r * 255.0)),
							int(round(c.g * 255.0)), int(round(c.b * 255.0))]
					"text":
						vs = str(v)
					_:
						vs = str(snappedf(float(v), 0.01))
				md.append("| %s | %s | `%s` |" % [str(d.get("label", key)), vs, key])
			md.append("")
		print("[导出] ", str(b.display_name if b else k))

	var out := FileAccess.open(out_path, FileAccess.WRITE)
	if out == null:
		print("[导出] 写不进去：", out_path)
		quit()
		return
	out.store_string("\n".join(md))
	out.close()
	print("[导出] 写好：", out_path, "（", md.size(), " 行）")
	quit()
