extends RefCounted
# 测试取值：自检 / 基准 / 出图脚本要用的球参数，一律从【玩家真实存档】里读。
#
#   godot ... --script "res://_工具/xxx.gd"
#
# 为什么要有这个文件（2026-11-13 的事故）：
#   以前测试脚本都是 `Scr.new()` 直接造球，拿到的是**脚本里的代码默认值**。
#   于是「性能基准量的是几套默认参数」「截图出的是默认外观」「自检断言的是默认数值」——
#   跟玩家调好的那一套完全不是一回事。最严重的一次：拿默认值当成了玩家的设定，
#   把塔露拉的血量按 240 报出去，玩家当场炸了。
#   **规矩（玩家 2026-11-13 亲自下的）：测试用的数值，一律直接调用他调好的数值。**
#
# 三条纪律：
#   ① 只读 `user://roster.json`，**绝不写**。要写一律另开 save_path。
#   ② 参数灌入复用 `ball_base.apply_saved_params()`，跟游戏读档是同一段代码。
#   ③ 存档里没有的球（新加的球还没进名单）才退回脚本默认值，并在输出里说明。

const BALL_BASE := preload("res://ball_base.gd")
const SAVE := "user://roster.json"

static var _onfield: Dictionary = {}
static var _tpl: Dictionary = {}
static var _read := false
static var _ok := false


static func _load() -> void:
	if _read:
		return
	_read = true
	if not FileAccess.file_exists(SAVE):
		print("[测试取值] ⚠ 没有找到 %s，只能用脚本默认值（结果不代表玩家实际配置）" % SAVE)
		return
	var txt := FileAccess.get_file_as_string(SAVE)
	var d = JSON.parse_string(txt)
	if typeof(d) != TYPE_DICTIONARY:
		print("[测试取值] ⚠ 存档解析失败，只能用脚本默认值")
		return
	_ok = true
	# 上场名单：带 team，最接近「玩家真实在打的那一套」
	for e in (d.get("balls", []) as Array):
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var t: String = str(e.get("type", ""))
		var ps = e.get("params", {})
		if t != "" and typeof(ps) == TYPE_DICTIONARY:
			_onfield[t] = ps
	# 模板：每种球最后用过的参数（不带 team），名单里没上的球用这个
	var tp = d.get("templates", {})
	if typeof(tp) == TYPE_DICTIONARY:
		for k in tp:
			var ps2 = tp[k]
			if typeof(ps2) == TYPE_DICTIONARY:
				_tpl[str(k)] = ps2


# 玩家存档的基本信息，测试头部打出来，别人一看就知道「这组数是什么配置跑的」
static func info() -> String:
	_load()
	if not _ok:
		return "⚠ 未读到玩家存档，用的代码默认值"
	return "玩家存档：上场 %d 种球 ｜ 模板 %d 种" % [_onfield.size(), _tpl.size()]


# 某种球「玩家调好的参数」：优先取上场名单里的，其次取模板里的，都没有就回空
static func params_of(script_path: String) -> Dictionary:
	_load()
	if _onfield.has(script_path):
		return _onfield[script_path]
	if _tpl.has(script_path):
		return _tpl[script_path]
	return {}


static func has_user_params(script_path: String) -> bool:
	return not params_of(script_path).is_empty()


# 按玩家参数造一颗球（**不自带 on_spawn**，调用方按原来的顺序自己调）。
#   scr 可以是 preload 进来的脚本，也可以传路径字符串
static func spawn(scr):
	var path := ""
	var s = scr
	if typeof(scr) == TYPE_STRING:
		path = scr
		s = load(path)
	elif scr is Script:
		path = scr.resource_path
	var b = s.new()
	var ps := params_of(path)
	if not ps.is_empty():
		BALL_BASE.apply_saved_params(b, ps)
	return b


# 一次性把 22 种球的参数打出来，便于核对「测试确实用的是玩家的数」
static func dump(names_only := true) -> void:
	_load()
	var keys := _tpl.keys()
	keys.sort()
	for k in keys:
		var ps: Dictionary = _tpl[k]
		if names_only:
			print("   %-24s hp=%-7s radius=%-6s" % [
				str(k).get_file(), ps.get("hp", "-"), ps.get("radius", "-")])
		else:
			print("   %s -> %s" % [k, ps])
