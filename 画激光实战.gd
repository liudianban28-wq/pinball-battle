extends SceneTree

# 实战预览：把整局跑起来，然后把激光球摆到固定位置、强行让它开火，
# 截一张「只有一根光柱」的干净图，专门验三件事：
#   ① 起点是不是炮口（不是球心、也不是飘到别处）
#   ② 末端爆点是不是正好落在场地白边上
#   ③ 粗细和球 / 伤害范围的比例
# 用法（Git Bash，必须 --windowed）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画激光实战.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\laser_ingame.png

const OUT := "user://laser_ingame.png"

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画激光_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	main._recalc_layout()
	main.start_battle.call_deferred()
	# ⚠ 必须等「真的开打」再布置场面：start_battle 是延迟执行的，
	#   它会对每个球调 on_spawn() 把相位清零。以前只等两帧，运气不好就被它覆盖，
	#   截出来的是蓄力状态、根本没有光柱。
	for _i in 60:
		await process_frame
		if main.state == "battle" and main.game_time > 0.25:
			break

	# ── 把场面收拾干净：只留激光球（开火）和一个陪跑的球
	var cn = null
	var other = null
	for b in main.balls:
		if str(b.display_name) == "激光球":
			cn = b
		elif other == null:
			other = b
	if cn == null or other == null:
		print("[实战] 名单里没有激光球，放弃")
		quit()
		return

	main.balls = [cn, other]
	cn.alive = true
	cn.hp = cn.max_hp
	cn.pos = Vector2(620.0, 260.0)
	other.alive = true
	other.hp = other.max_hp
	other.pos = Vector2(760.0, 700.0)

	# 强行开火，朝左下打（会撞到左墙），锁定目标清空免得它自己拐弯
	cn.phase = 1                       # PH_FIRE
	cn.phase_t = 1.2                   # 开火中段，粗细接近满值
	cn.fire_dir = Vector2(-1.0, 0.55).normalized()
	cn.aim_dir = cn.fire_dir
	cn.fire_target = null
	cn.tick_t = 0.0

	var endp: Vector2 = cn._beam_end(0.0)
	print("[实战] 球位=%s  方向=%s  炮口=%s  落点=%s  宽=%.0f  缩放=%.2f  偏移=%s" % [
		str(cn.pos), str(cn.aim_dir), str(cn.pos + cn.aim_dir * cn.radius * 1.72),
		str(endp), float(cn._cur_width()), main.world_zoom, str(main.world_off)])

	# ⚠ 光布置一次不够：延迟执行的 start_battle 会把球重新摆位、相位清零，
	#   所以连推 40 帧，每帧都把状态按回去，最后那帧画出来才是开火状态
	for _i in 40:
		cn.alive = true
		cn.phase = 1
		cn.phase_t = 1.2
		cn.pos = Vector2(620.0, 260.0)
		cn.fire_dir = Vector2(-1.0, 0.55).normalized()
		cn.aim_dir = cn.fire_dir
		cn.fire_target = null
		await process_frame
	print("[实战] 截图前 phase=%d 状态=%s 对局=%.2fs" % [int(cn.phase), main.state, main.game_time])
	var tex_img: Image = root.get_texture().get_image()
	print("[实战] 视口=%s  截图=%s" % [str(root.get_texture().get_size()), str(tex_img.get_size())])
	tex_img.save_png(OUT)
	print("[预览] 实战截图 → ", ProjectSettings.globalize_path(OUT))
	quit()
