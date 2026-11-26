extends SceneTree

# URL 回放模式（网页端嵌入）回归
#
# 覆盖：
#   ① query 解析：replay / seed / a / b / time / field
#   ② seed=0 或空 → next_seed 不动（保持随机）
#   ③ 按显示名造球（「钢卷」和「钢卷球」都认），造不出兜底补两方
#   ④ replay=1 时：跳过菜单、直接开打、不建退出按钮、种子生效
#   ⑤ 打完之后：不弹结算面板（result_ui 保持 null），只有画面上的「XX 胜」
#   ⑥ 禁输入：_unhandled_input 直接被吞（窗口模式不变）
#   ⑦ 不是 replay=1 时 embed_mode 保持 false（桌面版行为一个字节不变）
#
# 用法：
#   timeout 300 ".../godot.windows.opt.tools.64.exe" --headless \
#       --path "D:\我的项目\弹球对战" --script "res://_工具/仿真_嵌入.gd"

const SAVE := "user://_仿真_嵌入_roster.json"
const DT := 1.0 / 60.0

var fails := 0
var total := 0
var main = null


func _check(cond: bool, label: String) -> void:
	total += 1
	if not cond:
		fails += 1
	print("%s %s" % ["✅" if cond else "❌", label])


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = SAVE          # ⚠ 必须在 add_child 之前
	main.trace = false
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	main.set_physics_process(false)     # 只用手动推帧
	print("=== URL 回放模式 · 嵌入回归 ===")

	# ── ① 普通启动（没有 replay=1）：不能进回放模式
	main._apply_embed_query({})
	_check(not main.embed_mode, "没有 replay=1 时不进回放模式（桌面版照旧）")

	# ── ② 完整参数
	main._apply_embed_query({
		"replay": "1", "seed": "424242", "a": "大圣球", "b": "钢卷球",
		"time": "6", "field": "900",
	})
	_check(main.embed_mode, "replay=1 → 进回放模式")
	_check(main.next_seed == 424242, "种子解析（next_seed = %d）" % main.next_seed)
	_check(is_equal_approx(main.time_limit, 6.0), "时长解析（%.1f 秒）" % main.time_limit)
	_check(is_equal_approx(main.arena_side, 900.0), "场地解析（%.0f）" % main.arena_side)
	_check(main.embed_a == "大圣球" and main.embed_b == "钢卷球", "a / b 名字记下了")

	# ── ③ 造名单：按名字挑球
	main.ARENA = Rect2(Vector2.ZERO, Vector2(main.arena_side, main.arena_side))
	main._build_embed_roster()
	_check(main.balls.size() == 2, "名单凑够两方（%d）" % main.balls.size())
	_check(main.balls[0].display_name == "大圣球", "A 位是大圣球（%s）" % main.balls[0].display_name)
	_check(main.balls[1].display_name == "钢卷", "B 位是钢卷（%s）" % main.balls[1].display_name)
	_check(main.balls[0].team == 0 and main.balls[1].team == 0, "两边都是散人（互相打）")

	# 名字写不全也认
	var by_short = main._make_ball_by_name("钢卷")
	_check(by_short != null and by_short.display_name == "钢卷", "「钢卷」这种省略「球」的写法也认")
	_check(main._make_ball_by_name("不存在的球") == null, "不存在的名字返回 null")

	# 查无此球 → 兜底补两方，不许白屏
	main.embed_a = "不存在的球"
	main.embed_b = ""
	main._build_embed_roster()
	_check(main.balls.size() == 2, "名字对不上也兜底凑两方（%d）" % main.balls.size())

	# ── ④ 重新按正确参数开一场
	main._apply_embed_query({
		"replay": "1", "seed": "424242", "a": "大圣球", "b": "钢卷球",
		"time": "6", "field": "900",
	})
	main.ARENA = Rect2(Vector2.ZERO, Vector2(main.arena_side, main.arena_side))
	main._build_embed_roster()
	main.start_battle()
	_check(main.state == "battle", "replay 模式直接进战斗（state = %s）" % main.state)
	_check(main.ui == null, "没有任何菜单 UI（ui = null）")
	_check(main.exit_btn == null, "没有退出按钮（exit_btn = null）")
	_check(main.battle_seed == 424242, "种子真的用上了（battle_seed = %d）" % main.battle_seed)

	# ── ⑥ 禁输入：扔一个 F11 进去，窗口模式不许变
	var prev_mode = main.get_window().mode
	var ev := InputEventKey.new()
	ev.keycode = KEY_F11
	ev.pressed = true
	main._unhandled_input(ev)
	_check(main.get_window().mode == prev_mode, "F11 被吞了（窗口模式没变）")

	# ── ⑤ 推帧到结束
	var guard := 0
	while main.state == "battle" and guard < 60 * 20:
		main._physics_process(DT)
		guard += 1
	_check(main.state == "over", "对局正常结束（%.0f 帧）" % float(guard))
	# over 之后再多推几帧（结算面板本该在 1.2 秒后才弹）
	for i in 120:
		main._physics_process(DT)
	_check(main.result_ui == null, "回放模式不弹结算面板（result_ui = null）")
	_check(main.winner_name != "", "胜方算出来了（%s）" % main.winner_name)

	# ── ② 再验 seed=0 / 空 → 保持随机
	var m2 = load("res://main.tscn").instantiate()
	m2.save_path = SAVE + ".2"
	m2.trace = false
	root.add_child(m2)
	await process_frame
	m2._apply_embed_query({"replay": "1", "seed": "0", "a": "大圣球", "b": "钢卷球"})
	_check(m2.embed_mode and m2.next_seed == -1, "seed=0 → next_seed 保持 -1（随机）")
	m2._apply_embed_query({"replay": "1", "seed": "", "a": "大圣球", "b": "钢卷球"})
	_check(m2.next_seed == -1, "seed 为空 → 还是随机")

	print("\n—— 共 %d 项，失败 %d 项 ——" % [total, fails])
	print("✅ 全过" if fails == 0 else "❌ 有失败项")
	quit(fails)
