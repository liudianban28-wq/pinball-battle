extends SceneTree

# 球专属音乐的接线自检：素材在不在、谁死了放哪首、谁赢了放哪首、
# 同一首不重头再来、开新一局要停掉上一首、网页嵌入模式不出声。
#
#   godot --headless --path <项目> --script "res://_工具/仿真_音乐.gd"
#
# ⚠ 只造球、跑真实 main._physics_process；不写用户真存档，跑完删掉本次产生的回放。

var fails := 0
var total := 0
var main = null
var _replays_before := {}


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_仿真_音乐_roster.json"     # ⚠ 必须在 add_child 之前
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


func _plain(team_i: int):
	var b = load("res://ball_base.gd").new()
	b.world = main
	b.team = team_i
	b.radius = 50.0
	b.hp = 400.0
	b.max_hp = 400.0
	b.mass = 50.0
	b.travel_speed = 0.0
	b.contact_damage = 0.0
	b.on_spawn()
	b.alive = true
	return b


# 摆一颗曼巴 + 一颗普通球，正常开局
func _setup() -> Array:
	var mm = load("res://balls/mamba.gd").new()
	mm.world = main
	mm.team = 1
	mm.travel_speed = 0.0
	mm.on_spawn()
	mm.alive = true
	mm.hp = mm.max_hp
	var tg = _plain(2)
	main.balls = [mm, tg]
	main.next_seed = 11
	main.start_battle()
	mm.pos = Vector2(300, 400)
	mm.vel = Vector2.ZERO
	mm._charges = 0
	tg.pos = Vector2(700, 400)
	tg.vel = Vector2.ZERO
	return [mm, tg]


func _tick(n: int) -> void:
	for _i in n:
		main._physics_process(1.0 / 60.0)


func _run() -> void:
	await process_frame
	main._recalc_layout()
	_snap_replays()

	# ═══════════ ① 素材与登记 ═══════════
	print("\n[①] 素材在不在、登记对不对")
	for k in ["mamba_death", "mamba_win"]:
		var path: String = main.MUSIC_DIR + str(main.MUSIC_KEYS.get(k, ""))
		_check(ResourceLoader.exists(path), "素材存在：%s" % path)
		var st = main._music_stream(k)
		_check(st != null, "能 load 成 AudioStream：%s（%.2fs）"
			% [k, st.get_length() if st != null else 0.0])
	var mm = load("res://balls/mamba.gd").new()
	mm.on_spawn()
	_check(mm.death_music() == "mamba_death", "曼巴阵亡曲 = %s" % mm.death_music())
	_check(mm.win_music() == "mamba_win", "曼巴获胜曲 = %s" % mm.win_music())
	var plain = load("res://ball_base.gd").new()
	plain.on_spawn()
	_check(plain.death_music() == "" and plain.win_music() == "",
		"普通球默认没有专属音乐（空字符串）")

	# ═══════════ ② 曼巴阵亡 → 放阵亡曲 ═══════════
	print("\n[②] 曼巴球被打死 → 放阵亡曲")
	var r = _setup()
	mm = r[0]
	var tg = r[1]
	_tick(1)
	main.damage(mm, 9999.0, tg)
	_check(not mm.alive, "曼巴确实死了")
	_check(main._music_key == "mamba_death", "当前曲目 = %s" % main._music_key)
	var pl = main._music_player
	_check(pl != null and pl.playing, "音乐通道正在播")
	var ln: float = pl.stream.get_length() if (pl != null and pl.stream != null) else 0.0
	_check(pl != null and pl.stream == main._music_stream("mamba_death"),
		"播的确实是阵亡曲那个 stream")
	_check(ln > 4.0, "长度合理（%.2fs）" % ln)
	# 对手活到最后一局结束 → 不能放庆祝曲把阵亡曲顶掉
	_tick(3)
	_check(main.state == "over", "对局收尾了（胜方=%s）" % main.winner_name)
	_check(main._music_key == "mamba_death", "收尾后仍是阵亡曲（没被庆祝曲顶掉）：%s" % main._music_key)

	# ═══════════ ③ 曼巴活到最后 → 放庆祝曲 ═══════════
	print("\n[③] 曼巴球活到最后 → 放庆祝曲")
	r = _setup()
	mm = r[0]
	tg = r[1]
	_tick(1)
	main.damage(tg, 9999.0, mm)
	_check(main._music_key == "", "对手死的那一下还不该有音乐（%s）" % main._music_key)
	_tick(3)
	_check(main.state == "over", "对局收尾了（胜方=%s）" % main.winner_name)
	_check(main._music_key == "mamba_win", "当前曲目 = %s" % main._music_key)
	pl = main._music_player
	ln = pl.stream.get_length() if (pl != null and pl.stream != null) else 0.0
	_check(pl != null and pl.stream == main._music_stream("mamba_win"),
		"播的确实是庆祝曲那个 stream")
	_check(ln > 5.0, "长度合理（%.2fs）" % ln)
	# 再跑 20 帧：曲子不许被中途掐掉，也不许换个曲目
	_tick(20)
	_check(main._music_key == "mamba_win" and pl.playing,
		"跑 20 帧后仍在放同一首（%s）" % main._music_key)

	# ═══════════ ④ 开新一局：上一首必须停 ═══════════
	print("\n[④] 开新一局 → 音乐停、收尾闸门复位")
	r = _setup()
	tg = r[1]
	_check(main._music_key == "", "开局后当前曲目清空（%s）" % main._music_key)
	_check(main._music_player == null or not main._music_player.playing, "播放器已停")
	_check(not main._end_music_done, "收尾音乐闸门复位")

	# ═══════════ ⑤ 网页嵌入模式不出声 ═══════════
	print("\n[⑤] embed_mode（网页回放）不出声")
	r = _setup()
	mm = r[0]
	tg = r[1]
	main.embed_mode = true
	main.damage(mm, 9999.0, tg)
	_check(main._music_key == "", "嵌入模式下曼巴死了也不放（%s）" % main._music_key)
	main.embed_mode = false

	# ═══════════ ⑥ 同一首不重头再来 ═══════════
	# ⚠ headless 的假音频驱动不推进播放位置，量不到「放到第几秒」。
	#   改用 volume_db 当探针：play_music 每次真正播放都会把音量重置成 MUSIC_VOL_DB，
	#   被闸门挡掉的那次就不会动它 —— 能干净地区分「跳过」和「重新播」
	print("\n[⑥] 同一首正在放 → 直接跳过，不从头再来")
	main.play_music("mamba_win")
	pl = main._music_player
	pl.volume_db = -99.0
	main.play_music("mamba_win")
	_check(absf(pl.volume_db + 99.0) < 0.01,
		"同一首：被闸门挡掉，没重新 play（volume_db 还是 %.0f）" % pl.volume_db)
	main.play_music("mamba_death")
	_check(main._music_key == "mamba_death"
		and absf(pl.volume_db - float(main.MUSIC_VOL_DB)) < 0.01,
		"换一首：真的重新开始了（volume_db 回 %.1f）" % pl.volume_db)
	main.stop_music()
	_check(not pl.playing, "stop_music 能停")

	print("")
	if fails == 0:
		print("✅ 音乐接线自检全绿：%d/%d" % [total - fails, total])
	else:
		print("❌ 音乐接线自检失败 %d 条（共 %d 条）" % [fails, total])
	_clean_replays()
	quit(0 if fails == 0 else 1)
