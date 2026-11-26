extends SceneTree

# 场地观感验收：把对战场地本身截出来看质感。
# 用真机竖屏 1080×1920 截（这才是实际看到的样子），三张：空场 / 实战 / 大场地。
# 用法（Git Bash，必须 --windowed，headless 渲染不出东西）：
#   "/d/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe" \
#       --windowed --path "D:\我的项目\弹球对战" --script "res://画场地.gd"
# 出图：%APPDATA%\Godot\app_userdata\弹球对战\arena_*.png
#
# ⚠ main._set_arena() 结尾会调 _open_setup()，也就是「换场地会退出对战」。
#   所以每换一次场地都得重新 start_battle，否则截出来的是名单页。

var main = null


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://_画场地_roster.json"     # ⚠ 必须在 add_child 之前
	root.add_child(main)
	_run.call_deferred()


func _shot(name: String):
	main.queue_redraw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("user://arena_%s.png" % name)
	print("[场地] %-8s 视口=%s 图=%s 边=%d 缩放=%.2f" % [
		name, str(root.get_texture().get_size()), str(img.get_size()),
		int(main.arena_side), main.world_zoom])


func _battle(side: float) -> void:
	main._set_arena(side, false)       # 会退出对战并重算版面
	main.start_battle.call_deferred()
	for _i in 90:
		await process_frame
		if main.state == "battle" and main.game_time > 0.2:
			return
	print("[场地] ⚠ 没进入对战（state=%s）" % str(main.state))


func _run() -> void:
	await process_frame
	root.size = Vector2i(1080, 1920)      # 真机竖屏
	for _i in 6:
		await process_frame

	# ① 竖屏空场：只看场地本身
	await _battle(820.0)
	var keep: Array = main.balls
	main.balls = []
	for _i in 4:
		await process_frame
	await _shot("empty")

	# ② 竖屏实战：球压在场地上，看整体层次
	main.balls = keep
	for _i in 14:
		await process_frame
	await _shot("battle")

	# ③ 大场地 1400：确认线宽 / 角标 / 网格都跟着等比放大
	await _battle(1400.0)
	for _i in 8:
		await process_frame
	await _shot("big")

	# ④ 桌面宽屏（左边场地 + 右边数据栏）
	root.size = Vector2i(2134, 1334)
	for _i in 8:
		await process_frame
	await _battle(820.0)
	for _i in 8:
		await process_frame
	await _shot("wide")

	quit()
