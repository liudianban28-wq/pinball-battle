extends SceneTree

# 太阳舞特效在【真场地】里的观感验收 + 坐标/裁剪自检。
# ⚠ 必须 --windowed（headless 渲染不出东西）。
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画太阳舞.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\sun_*.png

var main = null
var fx = null
var hero = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画太阳舞_roster.json"    # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String) -> void:
	main.floats.clear()            # 别让碰撞飘字糊在特效上
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://sun_%s.png" % name)
	print("[太阳舞] %-12s 图=%s" % [name, str(img.get_size())])


func _ball(path: String, at: Vector2):
	var b = load(path).new()
	b.world = main
	b.pos = at
	b.vel = Vector2.ZERO
	b.hp = b.max_hp
	b.alive = true
	b.on_spawn()
	return b


# 手动推特效的时钟（跟引擎帧率解耦，出图可复现）
func _adv(sec: float) -> void:
	var dt := 1.0 / 60.0
	var n: int = int(round(sec / dt))
	for _i in n:
		fx._process(dt)


func _run() -> void:
	await process_frame
	root.size = Vector2i(1080, 1920)
	for _i in 6:
		await process_frame

	main._set_arena(820.0, false)
	main.start_battle.call_deferred()
	for _i in 120:
		await process_frame
		if main.state == "battle" and main.game_time > 0.2:
			break
	print("[太阳舞] state=%s" % str(main.state))
	print("[太阳舞] view_size=%s world_off=%s world_zoom=%.3f arena_screen=%s" % [
		str(main.view_size), str(main.world_off), main.world_zoom, str(main.arena_screen)])

	# 摆一颗「施法者」+ 一颗陪练，都别死
	var mid: Vector2 = main.ARENA.get_center()
	hero = _ball("res://balls/steel_coil.gd", mid)
	var foe = _ball("res://balls/assassin.gd", mid + Vector2(190, 90))
	hero.invulnerable = true
	foe.invulnerable = true
	hero.contact_damage = 0.0
	foe.contact_damage = 0.0
	main.balls = [hero, foe]

	# 造特效
	fx = load("res://特效/sun_dance/sun_dance.gd").new()
	fx.host = main
	fx.follow = hero
	fx.quality = 2
	fx.max_radius = main.ARENA.size.x * main.world_zoom * 0.52
	fx.intensity = 1.0
	fx.core_radius_px = hero.radius * 0.85      # 核心比球小一圈，球边才露得出来
	fx.root_gap = 0.14                          # 刀锋从中心外 14% 处才开始亮
	fx.thickness = 0.0032
	main.add_child(fx)
	await process_frame
	fx.set_process(false)          # 时钟由脚本手动推，出图才可复现

	# ── 坐标自检：中心 UV 必须落在场地正中
	fx.play()
	var sp: Vector2 = main.world_off + hero.pos * main.world_zoom
	var uv: Vector2 = sp / main.view_size
	var ar: Rect2 = main.arena_screen
	var auv := Rect2(ar.position / main.view_size, ar.size / main.view_size)
	print("[太阳舞] 施法者世界=%s → 屏幕=%s → UV=(%.3f, %.3f)" % [str(hero.pos), str(sp), uv.x, uv.y])
	print("[太阳舞] 场地 UV 矩形 = %s" % str(auv))
	var inside: bool = auv.has_point(uv)
	print("[太阳舞] 中心在场地内 = %s" % str(inside))

	# ① 第一组刚长出来
	_adv(0.10)
	await _shot("01_单组")

	# ② 三组齐出
	_adv(0.20)
	await _shot("02_三组")

	# ③ 转起来，看刀锋等不等宽
	_adv(0.55)
	await _shot("03_旋转")

	# ④ 亮金（暴怒）形态
	fx.stop()
	fx.enraged = true
	fx.play()
	_adv(0.35)
	await _shot("04_亮金")

	# ⑤ 贴着墙放：看场地裁剪是不是真的把光刃切在墙里
	fx.stop()
	fx.enraged = false
	fx.follow = null
	fx.fixed_pos = main.ARENA.position + Vector2(60, 60)
	fx.play()
	_adv(0.35)
	await _shot("05_贴角落")

	# ⑥ 追着球跑：把球挪到另一侧，中心必须跟着走
	fx.stop()
	fx.fixed_pos = Vector2.ZERO
	fx.follow = hero
	hero.pos = mid + Vector2(0, 240)
	fx.play()
	_adv(0.35)
	await _shot("06_跟随")
	print("[太阳舞] 跟随后的 UV = %s" % str((main.world_off + hero.pos * main.world_zoom) / main.view_size))

	# ⑦ 关掉场地裁剪做对照（应该能看到光刃糊出墙外）
	fx.stop()
	fx.clip_to_arena = false
	hero.pos = mid
	fx.play()
	_adv(0.35)
	await _shot("07_不裁剪对照")
	fx.clip_to_arena = true

	# ⑧ 三档质量对比（同一时刻，看流光/拖影/光雾差别）
	for q in [0, 1, 2]:
		fx.stop()
		fx.quality = q
		fx.play()
		_adv(0.35)
		await _shot("08_质量%d" % q)
	fx.quality = 2

	# ⑨ 空核心版：核心缩到最小、根部让位拉大 → 只看刀锋，球最清楚
	fx.stop()
	fx.core_radius_px = hero.radius * 0.30
	fx.root_gap = 0.22
	fx.play()
	_adv(0.35)
	await _shot("09_空核心")
	fx.core_radius_px = hero.radius * 0.85
	fx.root_gap = 0.14

	# ⑩ 低血狂暴：彩与金全收掉，只剩太阳般的纯白光 + 更亮（2026-11-07 用户）
	#   和 04_亮金 对照着看：同一时刻、同一个球，只差 pure_mix / intensity
	fx.stop()
	fx.intensity = 0.72                       # 正常形态的基准亮度
	fx.enraged = false
	fx.pure_mix = 0.0
	fx.play()
	_adv(0.35)
	await _shot("10_平常彩虹")

	fx.stop()
	fx.enraged = true
	fx.pure_mix = 1.0
	fx.intensity = 0.72 * 1.35                # ult_lowhp_glow 默认 1.35
	fx.play()
	_adv(0.35)
	await _shot("11_濒死纯光")

	# ── 中途变白光（2026-11-07 用户：大于10血放出来、途中掉到10以下要当场变）
	#    这里只手改 fx 的三个字段，验的是「shader uniform 中途刷新真的会立刻生效」——
	#    球那边什么时候改字段，由 `仿真_女皇` ㉕ 节管。
	fx.stop()
	fx.intensity = 0.72
	fx.enraged = false
	fx.pure_mix = 0.0
	fx.play()
	_adv(0.30)
	await _shot("12_中途变脸前_彩色")
	fx.pure_mix = 1.0
	fx.enraged = true
	fx.intensity = 0.72 * 1.35
	_adv(0.10)
	await _shot("13_中途变脸后_纯光")

	fx.stop()
	fx.pure_mix = 0.0
	fx.enraged = false
	fx.intensity = 0.72

	fx.stop()
	print("[太阳舞] 收工")
	quit()
