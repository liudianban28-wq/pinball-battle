extends RefCounted

# ═══════════════════════════════════════════════════════════════
#  肉鸽模式 · 独立数据层
#
#  ⚠⚠⚠ 这个文件【只】读写 user://rogue.json，跟 main.gd 的 roster.json
#     完全两条路。肉鸽里改敌人血量 / 速度 / 场地，一个字节都流不回
#     名单模式 —— 用户 2026-12-05 明确要求两个模式的数据互相隔离。
#
#  一个关卡长这样：
#    {
#      "name": "第 1 关",
#      "arena": 460.0,                 # 场地边长
#      "enemies": [
#        {"type": "res://balls/sword.gd",
#         "hp": 100.0, "speed": 400.0, "radius": 42.0,   # 覆盖值，缺省 = 球自己的默认
#         "params": {}}                                  # 技能参数覆盖（后续开放）
#      ]
#    }
#
#  ⚠ 数值一律「存覆盖值」而不是「存整份参数」：球以后加新参数，
#    老存档不用迁移，没写的那项自动回落到球自己的默认值。
# ═══════════════════════════════════════════════════════════════

const PATH := "user://rogue.json"
const BAK := "user://rogue.bak.json"
const VERSION := 1

# ⚠⚠ 肉鸽的数值起点必须取【作者调好的那一套】（默认数值.gd = roster.json 快照），
#    不能取球脚本里写死的初始值。否则肉鸽里造出来的球跟用户在名单页调好的
#    那颗不是一个数，用户 2026-12-05 专门提过这件事。
const AD := preload("res://默认数值.gd")
const BB := preload("res://ball_base.gd")

# 新敌人默认带哪几项（跟球的 param_defs 同名的直接写，其余进 params）
const COVER_KEYS := ["hp", "speed", "radius", "mass"]

var levels: Array = []
var player_path := "res://balls/sword.gd"     # 出战球
var loaded_from_disk := false


# ═══════════════════════════════════════════════════════════════
#  存档
# ═══════════════════════════════════════════════════════════════

# 有存档就覆盖内存；没有 / 坏掉就用默认关卡（不写盘，等你真改了什么才落盘）
func load_save() -> bool:
	loaded_from_disk = false
	levels = _default_levels()
	player_path = "res://balls/sword.gd"

	if not FileAccess.file_exists(PATH):
		return false
	var txt := FileAccess.get_file_as_string(PATH)
	if txt.length() < 4:
		return false
	var data = JSON.parse_string(txt)
	if not (data is Dictionary):
		push_warning("[rogue] rogue.json 解析失败，改用默认关卡")
		return false

	var arr = data.get("levels", [])
	if arr is Array and arr.size() > 0:
		var clean: Array = []
		for e in arr:
			if e is Dictionary:
				clean.append(_sanitize_level(e))
		if clean.size() > 0:
			levels = clean

	var pp := str(data.get("player", ""))
	if pp != "" and ResourceLoader.exists(pp):
		player_path = pp
	loaded_from_disk = true
	return true


func save() -> void:
	# 第一次覆盖旧存档前留一份
	if not FileAccess.file_exists(BAK) and FileAccess.file_exists(PATH):
		var old := FileAccess.get_file_as_string(PATH)
		if old.length() > 2:
			var bf := FileAccess.open(BAK, FileAccess.WRITE)
			if bf != null:
				bf.store_string(old)
				bf.close()

	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		push_warning("[rogue] 存档写入失败：" + PATH)
		return
	f.store_string(JSON.stringify({
		"version": VERSION,
		"player": player_path,
		"levels": levels,
	}, "\t"))
	f.close()
	loaded_from_disk = true


func _sanitize_level(e: Dictionary) -> Dictionary:
	var enemies: Array = []
	var raw = e.get("enemies", [])
	if raw is Array:
		for en in raw:
			if en is Dictionary and str(en.get("type", "")) != "":
				enemies.append(_sanitize_enemy(en))
	return {
		"name": str(e.get("name", "未命名")),
		"arena": clampf(float(e.get("arena", 520.0)), 200.0, 2000.0),
		"enemies": enemies,
	}


func _sanitize_enemy(en: Dictionary) -> Dictionary:
	var out := {"type": str(en.get("type", ""))}
	for k in COVER_KEYS:
		if en.has(k):
			out[k] = float(en[k])
	var ps = en.get("params", {})
	out["params"] = ps if ps is Dictionary else {}
	return out


# ═══════════════════════════════════════════════════════════════
#  默认关卡（第一次打开这个模式时给你一套能打的）
# ═══════════════════════════════════════════════════════════════

# ⚠⚠ 用户 2026-12-05：「关卡你不要自做主张，空白留空我自己设计」
#    所以这里【不预置任何关卡】。第一次进来就是空的，关卡全由他在编辑器里建
func _default_levels() -> Array:
	return []


# 造一条敌人配置：从【作者默认数值表】抄一份进来当起点。
# 之后编辑器里改的就是这份副本，跟球本体 / 名单模式没有关系
#   ⚠ 作者表里没有这颗球（新加的球还没导出过）才退回球自己的初始值
func _mk(path: String) -> Dictionary:
	var d := {"type": path, "params": {}}
	var tpl := {}
	if AD.TEMPLATES.has(path):
		tpl = (AD.TEMPLATES[path] as Dictionary).duplicate()
	else:
		var b = _instantiate(path)
		if b != null:
			tpl = {"hp": float(b.max_hp), "speed": float(b.travel_speed),
					"radius": float(b.radius), "mass": float(b.mass)}

	d["hp"] = float(tpl.get("hp", 100.0))
	d["speed"] = float(tpl.get("speed", tpl.get("travel_speed", 400.0)))
	d["radius"] = float(tpl.get("radius", 40.0))
	d["mass"] = float(tpl.get("mass", 50.0))

	# 其余参数（技能 CD、伤害、颜色、名字……）也一起抄进 params，
	# 这样肉鸽里的球手感和名单里那颗完全一致
	var extra: Dictionary = tpl.duplicate()
	for k in ["hp", "speed", "travel_speed", "radius", "mass"]:
		extra.erase(k)
	d["params"] = extra
	return d


# 把作者调好的那一套灌进一颗球
func _apply_author(b, path: String) -> void:
	if not AD.TEMPLATES.has(path):
		return
	var ps = AD.TEMPLATES[path]
	if ps is Dictionary:
		BB.apply_saved_params(b, ps)


# ═══════════════════════════════════════════════════════════════
#  关卡增删
# ═══════════════════════════════════════════════════════════════

func add_level() -> int:
	levels.append({
		"name": "第 %d 关" % (levels.size() + 1),
		"arena": 520.0,
		"enemies": [_mk("res://balls/sword.gd")],
	})
	return levels.size() - 1


func remove_level(i: int) -> void:
	if i >= 0 and i < levels.size():
		levels.remove_at(i)


func add_enemy(li: int, path: String = "res://balls/sword.gd") -> int:
	if li < 0 or li >= levels.size():
		return -1
	levels[li]["enemies"].append(_mk(path))
	return levels[li]["enemies"].size() - 1


func remove_enemy(li: int, ei: int) -> void:
	if li < 0 or li >= levels.size():
		return
	var arr: Array = levels[li]["enemies"]
	if ei >= 0 and ei < arr.size():
		arr.remove_at(ei)


# 换种类：保留血量的百分比，其余覆盖值回到新球的默认 ——
# 换个球还留着上一颗的速度/半径，出来的是个四不像
func set_enemy_type(li: int, ei: int, path: String) -> void:
	if li < 0 or li >= levels.size():
		return
	var arr: Array = levels[li]["enemies"]
	if ei < 0 or ei >= arr.size():
		return
	var old: Dictionary = arr[ei]
	var b = _instantiate(path)
	var fresh := {"type": path, "params": {}}
	if b != null:
		fresh["hp"] = float(b.max_hp)
		fresh["speed"] = float(b.travel_speed)
		fresh["radius"] = float(b.radius)
		fresh["mass"] = float(b.mass)
	arr[ei] = fresh


# ═══════════════════════════════════════════════════════════════
#  造球
# ═══════════════════════════════════════════════════════════════

func _instantiate(path: String):
	if path == "" or not ResourceLoader.exists(path):
		return null
	var scr = load(path)
	if scr == null:
		return null
	return scr.new()


# 按关卡配置造一颗敌人的球（还没上战场，只是有数值的实例）
#   ⚠ 顺序是「先灌作者默认值 → 再用关卡覆盖值盖上去」：
#     没被单独改过的项，敌人跟用户在名单页调好的那颗完全一致；
#     编辑器里单独改过的那几项才不一样
func make_enemy(entry: Dictionary):
	var path := str(entry.get("type", ""))
	var b = _instantiate(path)
	if b == null:
		return null
	_apply_author(b, path)

	# 关卡自己的覆盖值盖在最上面。
	# ⚠ 核心四项必须【显式赋值】，不能走 apply_saved_params：
	#   它按 param_defs 的类型转，不认 "speed" 这个入口名（实测会漏掉，
	#   表现就是编辑器里把速度改成 777，进战斗还是作者那套速度）
	if entry.has("speed") and "travel_speed" in b:
		b.travel_speed = float(entry["speed"])
	if entry.has("radius") and "radius" in b:
		b.radius = float(entry["radius"])
	if entry.has("mass") and "mass" in b:
		b.mass = float(entry["mass"])
	if entry.has("hp") and "max_hp" in b:
		b.max_hp = float(entry["hp"])
		b.hp = b.max_hp

	# 其余技能参数（CD / 伤害 / 颜色 / 名字……）
	var ps = entry.get("params", {})
	if ps is Dictionary and not (ps as Dictionary).is_empty():
		BB.apply_saved_params(b, ps)
	return b


# 出战球（玩家操控的那颗）
#   ⚠ 也要灌作者默认值 —— 以前直接 new 一颗，用的是球脚本里写死的初始值，
#     跟用户在名单页调好的那颗不是一个数
func make_player():
	var b = _instantiate(player_path)
	if b != null:
		_apply_author(b, player_path)
	return b


# ═══════════════════════════════════════════════════════════════
#  显示用
# ═══════════════════════════════════════════════════════════════

# 某条敌人配置在界面上的名字（造一个实例问它 display_name，便宜且永远同步）
func enemy_name(entry: Dictionary) -> String:
	var b = _instantiate(str(entry.get("type", "")))
	if b == null:
		return "未知球"
	return str(b.display_name)


func level_enemy_count(li: int) -> int:
	if li < 0 or li >= levels.size():
		return 0
	return (levels[li]["enemies"] as Array).size()
