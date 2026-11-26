extends SceneTree

# ═══════════════════════════════════════════════════════════════
#  混战性能采样器（调试工具，不影响游戏本身）
#
#  用法：
#    godot --windowed --path . --script "res://性能.gd" -- --windowed
#
#  做三件事：
#    1. 直接实例化 main.tscn，调 start_battle() 开一局
#    2. 关掉 vsync，逐帧量「这一帧到底花了多久」
#    3. 采 Performance 的 draw call / primitive 数量
#
#  ⚠ 只读，不改任何游戏逻辑与存档
# ═══════════════════════════════════════════════════════════════

const WARM_SEC := 1.0        # 开局头 1 秒丢掉（球还在散开）
const MEAS_SEC := 8.0        # 正式统计 8 秒——必须按【时长】算，不能按帧数：
                             # 关 vsync 时一秒能跑几百帧，按帧数采 600 帧只有 0.4 秒，
                             # 火路都还没烧满，测出来的负载是假的

var main_node
var frame := 0
var last_us := 0
var last_phys := 0
var t0_us := 0
var want_size := Vector2i.ZERO   # --size=1920x1080，不传就用工程里的 540×960
var mute_draw := false           # --mute-draw：整个场景不画，只量逻辑开销
var mute_mask := 0               # --mute=under,extra…：按类别屏蔽绘制层
var keep_vsync := false          # --vsync：不清 vsync，按用户真实条件（锁 60）测
var fx_hist: Array[int] = []     # 这一帧场上堆了多少特效元素

var frame_ms: Array[float] = []      # 每帧实际间隔
var draws: Array[int] = []
var prims: Array[int] = []
var steps: Array[int] = []           # 这一帧跑了几次物理步进
var samples: Array = []              # [耗时, drawcall, primitive, 物理步进次数]


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--size="):
			var s: PackedStringArray = a.split("=", true, 1)[1].split("x")
			if s.size() == 2:
				want_size = Vector2i(int(s[0]), int(s[1]))
		elif a == "--vsync":
			keep_vsync = true
		elif a == "--mute-draw":
			mute_draw = true
		elif a.begins_with("--mute="):
			# --mute=under,extra,text,float  按类别关掉某几层绘制
			var mask := 0
			for one in a.split("=", true, 1)[1].split(","):
				match one.strip_edges():
					"under": mask |= 1
					"body": mask |= 2
					"extra": mask |= 4
					"text": mask |= 8
					"float": mask |= 16
					"bg": mask |= 32
			mute_mask = mask

	if not keep_vsync:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var scene: PackedScene = load("res://main.tscn")
	main_node = scene.instantiate()
	root.add_child(main_node)


func _process(_delta: float) -> bool:
	frame += 1

	if frame == 1 and want_size != Vector2i.ZERO:
		# _ready 在 add_child 时就跑完了，这里直接压回我们要的尺寸
		DisplayServer.window_set_size(want_size)
		root.size = want_size

	if frame == 4:
		main_node.start_battle()
		if mute_draw:
			main_node.visible = false
		main_node.dbg_mute = mute_mask
		print("[perf] 开局：%d 个球  场地 %s  窗口 %s  渲染器 %s%s" % [
			main_node.balls.size(), str(main_node.ARENA.size),
			str(DisplayServer.window_get_size()),
			ProjectSettings.get_setting("rendering/renderer/rendering_method"),
			"   【不绘制，只量逻辑】" if mute_draw else ""])
		last_us = Time.get_ticks_usec()
		t0_us = last_us
		return false

	if frame > 4:
		var now: int = Time.get_ticks_usec()
		var dt: float = float(now - last_us) / 1000.0
		last_us = now

		var pf: int = Engine.get_physics_frames()
		var step_n: int = pf - last_phys
		last_phys = pf

		var el: float = float(now - t0_us) / 1000000.0

		if el > WARM_SEC:
			var dc: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			var pr: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
			frame_ms.append(dt)
			draws.append(dc)
			prims.append(pr)
			steps.append(step_n)
			fx_hist.append(_fx_count())
			samples.append([dt, dc, pr, step_n])

		if el > WARM_SEC + MEAS_SEC:
			_report()
			return true

	return false


func _fx_count() -> int:
	# 场上正在活着的特效元素总数（粗略）：各球自己攒的那些数组长度加起来
	var c: int = 0
	for b in main_node.balls:
		if not b.alive:
			continue
		for key in ["novas", "marks", "trails", "sparks", "debris", "shards", "marks_list"]:
			var v = b.get(key)
			if v != null and v is Array:
				c += (v as Array).size()
	c += main_node.floats.size()
	return c


func _report() -> void:
	var n: int = frame_ms.size()
	frame_ms.sort()
	draws.sort()
	prims.sort()

	var sum := 0.0
	for v in frame_ms:
		sum += v
	var mean: float = sum / float(n)
	var p50: float = frame_ms[int(n * 0.50)]
	var p95: float = frame_ms[int(n * 0.95)]
	var worst: float = frame_ms[n - 1]

	var slow := 0       # 超过 20ms（低于 50fps）的帧
	var very_slow := 0  # 超过 33ms（掉到 30fps 以下）的帧
	for v in frame_ms:
		if v > 20.0:
			slow += 1
		if v > 33.0:
			very_slow += 1

	var psum := 0
	for v in prims:
		psum += v

	print("")
	print("════════ 混战性能 ════════")
	print("采样 %d 帧 / %d 个球 / 窗口 %s" % [
		n, main_node.balls.size(), str(DisplayServer.window_get_size())])
	print("帧间隔   平均 %.2f ms   中位 %.2f   95%% %.2f   最差 %.2f" %
		[mean, p50, p95, worst])
	print("           推算 %.1f fps（按平均）" % (1000.0 / maxf(mean, 0.01)))
	print("慢帧     >20ms %d 帧（%.1f%%）   >33ms %d 帧（%.1f%%）" %
		[slow, 100.0 * float(slow) / float(n), very_slow, 100.0 * float(very_slow) / float(n)])
	print("draw     call 中位 %d / 峰值 %d" % [draws[n / 2], draws[n - 1]])
	print("primitive 中位 %d / 峰值 %d  平均 %.0f" %
		[prims[n / 2], prims[n - 1], float(psum) / float(n)])

	# ── 慢帧归因：把最慢的几帧拎出来，看它们身上带了什么
	var idx: Array = []
	for i in n:
		idx.append([float(samples[i][0]), i])
	idx.sort_custom(func(a, b): return a[0] > b[0])

	print("")
	print("最慢的 8 帧（耗时 / drawcall / primitive / 物理步进）：")
	for k in 8:
		var i: int = int(idx[k][1])
		print("   #%d  %6.2f ms   draw %4d   prim %5d   物理 %d 步  %s" % [
			i, samples[i][0], samples[i][1], samples[i][2], samples[i][3],
			("⚠ 掉帧" if float(samples[i][0]) > 16.7 else "")])

	# ── 掉帧帧 vs 正常帧：绘制量差多少？
	var bad_dc := 0.0
	var bad_n := 0
	var ok_dc := 0.0
	var ok_n := 0
	var bad_steps := 0
	for i in n:
		if float(samples[i][0]) > 16.7:
			bad_dc += float(samples[i][1])
			bad_steps += int(samples[i][3])
			bad_n += 1
		else:
			ok_dc += float(samples[i][1])
			ok_n += 1
	print("")
	print("掉帧帧（>16.7ms）%d 帧：平均 drawcall %.0f，平均物理 %.2f 步" %
		[bad_n, (bad_dc / float(maxi(bad_n, 1))), float(bad_steps) / float(maxi(bad_n, 1))])
	print("正常帧            %d 帧：平均 drawcall %.0f" %
		[ok_n, (ok_dc / float(maxi(ok_n, 1)))])

	# 物理步进次数分布：>1 说明这一帧补跑了物理，耗时天然翻倍
	var step_hist := {}
	for s in steps:
		step_hist[s] = int(step_hist.get(s, 0)) + 1
	print("物理步进分布 %s" % str(step_hist))

	var fx_sorted: Array = fx_hist.duplicate()
	fx_sorted.sort()
	print("特效元素 中位 %d / 峰值 %d" % [fx_sorted[n / 2], fx_sorted[n - 1]])

	# 每个球各自攒了多少段特效——找出谁最贵
	var who := ""
	for b in main_node.balls:
		if not b.alive:
			continue
		var bits := ""
		for key in ["trail", "blasts", "novas", "marks", "petals", "waves", "rings", "slashes"]:
			var v = b.get(key)
			if v != null and v is Array and (v as Array).size() > 0:
				bits += "%s=%d " % [key, (v as Array).size()]
		if bits != "":
			who += "%s[%s]  " % [b.display_name, bits]
	print("特效明细  %s" % who.strip_edges())

	print("════════════════════════")
	print("__PERF_DONE__")
